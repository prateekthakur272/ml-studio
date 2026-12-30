//! What a project's services may touch. Every service of a project runs in the project's sandbox: it can read the
//! project's folder, the folders its manifest names, and what the person has allowed (a model in Downloads, a dataset
//! on another disk); it can write only where its job needs; and it has no network (a notebook gets the network only if
//! the approved manifest says so). Everything else in the user's home folder is hidden from it.
//!
//! A file or folder outside the project becomes readable by the person's say-so (`access_grant`); a command that is
//! given such a path before that is refused with `NeedsAccess`, which the screen answers with a question.

use std::path::{Path, PathBuf};

use sandbox::Policy;
use serde_json::json;
use studio_core::{AccessGrant, AppError, Core, ErrorCode};
use workers::Role;

use crate::App;

type Reply<T> = Result<T, AppError>;

/// Files that sit beside a model and are read with it (labels, tokenizers, settings). Allowed with the model.
const SIDECARS: &[&str] = &[
    "labels.txt",
    "classes.txt",
    "tokenizer.json",
    "tokenizer_config.json",
    "config.json",
    "vocab.txt",
    "special_tokens_map.json",
    "generation_config.json",
    "preprocessor_config.json",
];

/// A path as it really is: symbolic links followed, `.` and `..` folded. For a path that does not exist yet, its
/// nearest existing parent is resolved and the rest is kept.
pub(crate) fn canonical(path: &Path) -> PathBuf {
    if let Ok(done) = path.canonicalize() {
        return done;
    }
    let mut rest = vec![];
    let mut at = path.to_path_buf();
    while let Some(name) = at.file_name().map(|n| n.to_os_string()) {
        rest.push(name);
        at.pop();
        if let Ok(parent) = at.canonicalize() {
            return rest.iter().rev().fold(parent, |p, n| p.join(n));
        }
    }
    path.to_path_buf()
}

/// Too broad to grant: the whole disk, the home folder, or a folder that contains it.
pub(crate) fn too_broad(path: &Path) -> bool {
    if path.parent().is_none() {
        return true;
    }
    std::env::var_os("HOME")
        .map(PathBuf::from)
        .map(|h| canonical(&h))
        .is_some_and(|home| home.starts_with(path))
}

pub(crate) fn sidecars(file: &Path) -> Vec<PathBuf> {
    let Some(dir) = file.parent() else {
        return vec![];
    };
    SIDECARS
        .iter()
        .map(|n| dir.join(n))
        .filter(|p| p.is_file())
        .collect()
}

/// Everything the project may read besides its own folder: what its (approved) manifest names, and what the person
/// allowed, with the files that sit beside an allowed file.
pub(crate) async fn extra_readable(
    core: &Core,
    project_id: &str,
    root: &Path,
) -> Reply<Vec<PathBuf>> {
    let mut found: Vec<PathBuf> = vec![];
    if let Some(manifest) = crate::manifest::gate(core, project_id, root).await? {
        if let Some(sandbox) = manifest.sandbox {
            found.extend(
                sandbox
                    .readable
                    .iter()
                    .map(|p| canonical(&projectfile::resolve(root, p))),
            );
        }
    }
    // Datasets mounted here, and the ones the approved project file names: read-only places outside the project.
    found.extend(
        crate::mounts::effective(core, project_id, root)
            .await?
            .into_values()
            .map(|p| canonical(&p)),
    );
    // The folders of sample data (`mounts.dir` in `projectspec.json`), read-only places a notebook can use by name.
    found.extend(
        crate::mounts::effective_directories(core, project_id, root)
            .await?
            .into_values()
            .map(|p| canonical(&p)),
    );
    for grant in core.access.list(project_id).await? {
        let path = canonical(Path::new(&grant.path));
        if path.is_file() {
            found.extend(sidecars(&path));
        }
        found.push(path);
    }
    Ok(found)
}

/// Whether `path` is inside the project or inside something it may read.
pub(crate) fn covers(root: &Path, extra: &[PathBuf], path: &Path) -> bool {
    let path = canonical(path);
    // A path that still has `..` in it could not be resolved (it goes through something that does not exist):
    // it is never taken as inside anything, because `starts_with` would be fooled by it.
    if path
        .components()
        .any(|c| matches!(c, std::path::Component::ParentDir))
    {
        return false;
    }
    path.starts_with(canonical(root)) || extra.iter().any(|e| path.starts_with(e))
}

/// The full paths in `paths` that the project may not read yet (relative paths are in the project: not listed).
pub(crate) async fn ungranted(
    core: &Core,
    project_id: &str,
    root: &Path,
    paths: &[String],
) -> Reply<Vec<String>> {
    let extra = extra_readable(core, project_id, root).await?;
    let mut out: Vec<String> = vec![];
    for p in paths {
        let path = Path::new(p);
        if path.is_absolute() && !covers(root, &extra, path) && !out.contains(p) {
            out.push(p.clone());
        }
    }
    Ok(out)
}

/// Refuses, with `NeedsAccess` and the paths, when the project cannot read one of them yet.
pub(crate) async fn require(core: &Core, project_id: &str, paths: &[String]) -> Reply<()> {
    let project = core.projects.get(project_id).await?;
    let missing = ungranted(core, project_id, Path::new(&project.root_path), paths).await?;
    if missing.is_empty() {
        return Ok(());
    }
    Err(AppError::new(
        ErrorCode::NeedsAccess,
        format!(
            "This project may not read {} yet. Allow it to continue.",
            missing.join(", ")
        ),
    )
    .with_details(json!({ "paths": missing })))
}

/// The sandbox of a service of this project. The project's folder is always readable; the rest is as the module
/// doc says. `project_python` is added where the service starts the project's own code (kernels, training).
pub(crate) async fn policy_for(
    core: &Core,
    project_id: &str,
    root: &Path,
    role: Role,
    project_python: Option<&Path>,
) -> Reply<Policy> {
    let root = canonical(root);
    let mut readable = vec![root.clone()];
    readable.extend(extra_readable(core, project_id, &root).await?);
    if let Some(python) = project_python {
        readable.extend(workers::python_roots(python));
    }
    let manifest = crate::manifest::gate(core, project_id, &root).await?;
    let network =
        role == Role::Notebook && manifest.and_then(|m| m.sandbox).is_some_and(|s| s.network);
    let (writable, protected) = match role {
        // A training writes its run folders (the app's history of the project, in the app's folder) and the models it
        // makes in the project, and nothing else.
        Role::Tasks => {
            let folders = [
                canonical(&core.files.runs_dir(project_id)),
                root.join("artifacts/models"),
            ];
            for f in &folders {
                let _ = std::fs::create_dir_all(f);
            }
            (folders.to_vec(), vec![])
        }
        // Cells run the project's own code: the project is theirs to change, except what the app keeps. The app's own
        // records (approvals, task work folders) are in the app's folder, which is not theirs at all. The run records
        // are the project's but are a result, not something to write by hand: they are read-only here, and the folder
        // exists beforehand so that it can be protected.
        Role::Notebook => {
            let records = root.join("runs");
            let _ = std::fs::create_dir_all(&records);
            (
                vec![root.clone()],
                vec![
                    records,
                    root.join(".venv"),
                    root.join("projectspec.json"),
                    // What the host's uv reads: code that runs here must not be able to point it at another package source or
                    // build step.
                    root.join("pyproject.toml"),
                    root.join("uv.toml"),
                    root.join("uv.lock"),
                ],
            )
        }
        _ => (vec![], vec![]),
    };
    Ok(Policy {
        writable,
        readable,
        protected,
        network,
        services: true,
        ..Policy::default()
    })
}

/// A private scratch folder for one confined process, under the app's own temporary folder. They are swept when
/// the app starts: no process of an earlier run is still using one.
pub(crate) fn scratch_root() -> PathBuf {
    std::env::temp_dir().join("mlstudio-scratch")
}

pub(crate) fn sweep_scratch() {
    let _ = std::fs::remove_dir_all(scratch_root());
}

/// Runs a process the project starts itself (the debugger's program, the language server) inside `policy`.
/// Returns how it ended up: `confined (...)`, or why it is not (it then runs as before, and the caller may say so).
pub(crate) fn confine_spawn(request: &mut supervisor::SpawnRequest, mut policy: Policy) -> String {
    let work = scratch_root().join(uuid_like());
    if std::fs::create_dir_all(&work).is_err() {
        return "not confined: no private work folder could be made".into();
    }
    policy.work = work.clone();
    let wrapped = sandbox::wrap(&request.command, &request.args, &policy);
    if wrapped.confined {
        request.command = wrapped.program;
        request.args = wrapped.args;
        request.env.insert(sandbox::ENV_MARKER.into(), "1".into());
        request
            .env
            .insert("TMPDIR".into(), work.display().to_string());
    }
    wrapped.note
}

fn uuid_like() -> String {
    use std::sync::atomic::{AtomicU64, Ordering};
    static NEXT: AtomicU64 = AtomicU64::new(0);
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_nanos())
        .unwrap_or(0);
    format!(
        "{nanos:x}-{}-{}",
        std::process::id(),
        NEXT.fetch_add(1, Ordering::Relaxed)
    )
}

pub async fn access_check(app: &App, project_id: String, paths: Vec<String>) -> Reply<Vec<String>> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    ungranted(
        &state.core,
        &project_id,
        Path::new(&project.root_path),
        &paths,
    )
    .await
}

/// Lets the project read this file or folder (and, for a file, the labels and settings beside it).
pub async fn access_grant(app: &App, project_id: String, path: String) -> Reply<()> {
    let state = app.state();
    let found = canonical(Path::new(&path));
    if !Path::new(&path).is_absolute() || !found.exists() {
        return Err(AppError::invalid(
            "Only a file or folder that exists can be allowed, by its full path.",
        ));
    }
    if too_broad(&found) {
        return Err(AppError::invalid(
            "That is too broad: it would let the project read the whole disk or your whole home folder. Allow the model's or dataset's own folder.",
        ));
    }
    state
        .core
        .access
        .add(&project_id, &found.display().to_string())
        .await
}

pub async fn access_list(app: &App, project_id: String) -> Reply<Vec<AccessGrant>> {
    let state = app.state();
    state.core.access.list(&project_id).await
}

/// Takes the permission back and stops the project's services, so none keeps what it no longer may read.
pub async fn access_revoke(app: &App, project_id: String, path: String) -> Reply<()> {
    let state = app.state();
    state.core.access.remove(&project_id, &path).await?;
    state.workers.stop_project(&project_id).await;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    async fn setup() -> (Core, String, PathBuf, tempfile::TempDir) {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        (core, project.id, PathBuf::from(project.root_path), dir)
    }

    #[test]
    fn a_path_is_resolved_even_when_it_does_not_exist_yet() {
        let dir = tempfile::tempdir().unwrap();
        let real = dir.path().canonicalize().unwrap();
        assert_eq!(
            canonical(&dir.path().join("new/c.txt")),
            real.join("new/c.txt")
        );
        // `..` through something that does not exist cannot be resolved, and is never taken as inside the project.
        let tricky = dir.path().join("missing/../../escape");
        assert!(canonical(&tricky)
            .components()
            .any(|c| matches!(c, std::path::Component::ParentDir)));
        assert!(!covers(dir.path(), &[], &tricky));
        assert!(!covers(dir.path(), std::slice::from_ref(&real), &tricky));
        assert!(covers(dir.path(), &[], &dir.path().join("new/c.txt")));
        std::os::unix::fs::symlink(&real, dir.path().join("link")).unwrap_or(());
        assert_eq!(canonical(&dir.path().join("link/new")), real.join("new"));
    }

    #[test]
    fn the_disk_and_the_home_folder_are_too_broad_to_grant() {
        let home = canonical(Path::new(&std::env::var("HOME").unwrap()));
        assert!(too_broad(Path::new("/")));
        assert!(too_broad(&home));
        assert!(too_broad(home.parent().unwrap()));
        assert!(!too_broad(&home.join("Downloads")));
        assert!(!too_broad(Path::new("/opt/models")));
    }

    #[test]
    fn files_beside_a_model_come_with_it() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("m.onnx"), "").unwrap();
        std::fs::write(dir.path().join("labels.txt"), "").unwrap();
        std::fs::write(dir.path().join("secret.txt"), "").unwrap();
        let found = sidecars(&dir.path().join("m.onnx"));
        assert_eq!(found, vec![dir.path().join("labels.txt")]);
    }

    #[tokio::test]
    async fn the_project_its_manifest_folders_and_grants_are_readable_and_nothing_else() {
        let (core, pid, root, _dir) = setup().await;
        let outside = tempfile::tempdir().unwrap();
        let (data, model) = (outside.path().join("data"), outside.path().join("m.onnx"));
        std::fs::create_dir_all(data.join("faces")).unwrap();
        std::fs::write(&model, "").unwrap();
        let ask = |paths: Vec<String>| {
            let (core, pid, root) = (core.clone(), pid.clone(), root.clone());
            async move { ungranted(&core, &pid, &root, &paths).await.unwrap() }
        };
        let m = model.display().to_string();
        let f = data.join("faces").display().to_string();
        let inside = root.join("data/x.csv").display().to_string();
        assert_eq!(
            ask(vec![inside.clone(), "relative/x".into()]).await,
            Vec::<String>::new(),
            "the project's own folder"
        );
        assert_eq!(
            ask(vec![m.clone(), f.clone(), m.clone()]).await,
            vec![m.clone(), f.clone()],
            "each once"
        );
        core.access
            .add(&pid, &data.canonicalize().unwrap().display().to_string())
            .await
            .unwrap();
        assert_eq!(
            ask(vec![m.clone(), f.clone()]).await,
            vec![m.clone()],
            "a folder covers what is in it"
        );
        core.access
            .add(&pid, &model.canonicalize().unwrap().display().to_string())
            .await
            .unwrap();
        assert!(ask(vec![m.clone(), f]).await.is_empty());
        // A sibling of an allowed file is not allowed because of it.
        let sibling = outside.path().join("other.onnx").display().to_string();
        assert_eq!(ask(vec![sibling.clone()]).await, vec![sibling]);
    }

    #[tokio::test]
    async fn a_refusal_names_the_paths_for_the_screen_to_ask_about() {
        let (core, pid, _root, _dir) = setup().await;
        let e = require(&core, &pid, &["/nowhere/m.onnx".to_string()])
            .await
            .unwrap_err();
        assert_eq!(e.code, ErrorCode::NeedsAccess);
        assert!(e.message.contains("/nowhere/m.onnx"));
        let details: serde_json::Value =
            serde_json::from_str(e.details.as_deref().unwrap()).unwrap();
        assert_eq!(details["paths"], json!(["/nowhere/m.onnx"]));
        assert!(require(&core, &pid, &[]).await.is_ok());
    }

    #[tokio::test]
    async fn each_role_gets_only_what_its_job_needs() {
        let (core, pid, root, _dir) = setup().await;
        let policy = |role| {
            let (core, pid, root) = (core.clone(), pid.clone(), root.clone());
            async move { policy_for(&core, &pid, &root, role, None).await.unwrap() }
        };
        let real = canonical(&root);
        for role in [
            Role::Inspector,
            Role::Tables,
            Role::Datasets,
            Role::Inference,
        ] {
            let p = policy(role).await;
            assert!(
                p.writable.is_empty() && !p.network && p.readable.contains(&real),
                "{role:?}"
            );
        }
        let tasks = policy(Role::Tasks).await;
        assert_eq!(
            tasks.writable,
            vec![
                canonical(&core.files.runs_dir(&pid)),
                real.join("artifacts/models")
            ],
            "a training writes the run folders (in the app's folder) and models only"
        );
        assert!(real.join("artifacts/models").is_dir());
        let notebook = policy(Role::Notebook).await;
        assert!(
            notebook.protected.contains(&real.join("runs")),
            "a cell cannot rewrite the run records"
        );
        assert_eq!(notebook.writable, vec![real.clone()]);
        assert!(notebook.protected.contains(&real.join(".venv")));
        assert!(
            ["pyproject.toml", "uv.toml", "uv.lock"]
                .iter()
                .all(|f| notebook.protected.contains(&real.join(f))),
            "the files the host's uv reads cannot be changed by code in the sandbox"
        );
        assert!(
            notebook.protected.contains(&real.join("projectspec.json")),
            "a cell cannot rewrite its own permissions or what it has mounted (both are in the project file)"
        );
    }

    #[tokio::test]
    async fn the_network_is_only_for_notebooks_of_a_project_that_asked_and_was_approved() {
        let (core, pid, root, _dir) = setup().await;
        std::fs::write(
            root.join("projectspec.json"),
            "{\"version\": 1, \"name\": \"x\", \"sandbox\": {\"network\": true}}",
        )
        .unwrap();
        // Not approved yet: the project's services do not start at all.
        assert_eq!(
            policy_for(&core, &pid, &root, Role::Notebook, None)
                .await
                .unwrap_err()
                .code,
            ErrorCode::Untrusted
        );
        let fp = crate::manifest::load(&root)
            .unwrap()
            .unwrap()
            .grants()
            .fingerprint();
        crate::manifest::approve(&core, &pid, &root, &fp)
            .await
            .unwrap();
        assert!(
            policy_for(&core, &pid, &root, Role::Notebook, None)
                .await
                .unwrap()
                .network
        );
        for role in [Role::Inspector, Role::Tasks, Role::Inference, Role::Tables] {
            assert!(
                !policy_for(&core, &pid, &root, role, None)
                    .await
                    .unwrap()
                    .network,
                "{role:?}: services never get it"
            );
        }
    }

    #[tokio::test]
    async fn folders_the_approved_manifest_names_are_readable_too() {
        let (core, pid, root, _dir) = setup().await;
        let shared = tempfile::tempdir().unwrap();
        std::fs::write(
            root.join("projectspec.json"),
            format!(
                "{{\"version\": 1, \"name\": \"x\", \"sandbox\": {{\"readable\": [\"{}\"]}}}}",
                shared.path().display()
            ),
        )
        .unwrap();
        let fp = crate::manifest::load(&root)
            .unwrap()
            .unwrap()
            .grants()
            .fingerprint();
        crate::manifest::approve(&core, &pid, &root, &fp)
            .await
            .unwrap();
        let p = policy_for(&core, &pid, &root, Role::Inspector, None)
            .await
            .unwrap();
        assert!(p.readable.contains(&shared.path().canonicalize().unwrap()));
    }

    /// With a Python that has ipykernel (ML_STUDIO_TEST_KERNEL_PYTHON). The project and the places the cell tries to reach
    /// are in the home folder, which the sandbox hides.
    #[cfg(target_os = "macos")]
    #[tokio::test]
    #[ignore = "needs a Python with ipykernel: see the doc comment"]
    async fn a_notebook_cell_runs_in_the_project_sandbox() {
        let kernel_python = PathBuf::from(std::env::var("ML_STUDIO_TEST_KERNEL_PYTHON").unwrap());
        let home = PathBuf::from(std::env::var("HOME").unwrap());
        let in_home = |prefix: &str| {
            tempfile::Builder::new()
                .prefix(prefix)
                .tempdir_in(&home)
                .unwrap()
        };
        let (project_dir, secret_dir, other_dir) = (
            in_home(".mlstudio-nb-project-"),
            in_home(".mlstudio-nb-secret-"),
            in_home(".mlstudio-nb-other-"),
        );
        std::fs::write(secret_dir.path().join("key.txt"), "secret").unwrap();
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", project_dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = PathBuf::from(&project.root_path);
        std::os::unix::fs::symlink(
            kernel_python.parent().unwrap().parent().unwrap(),
            root.join(".venv"),
        )
        .unwrap();
        std::fs::write(
            root.join("projectspec.json"),
            "{\"version\": 1, \"name\": \"p\"}",
        )
        .unwrap();
        let notebook = root.join("n.ipynb");
        std::fs::write(&notebook, "{}").unwrap();
        let project_python = root.join(".venv/bin/python");

        let jupyter =
            jupyter::Jupyter::new(supervisor::Supervisor::new(supervisor::Config::default()));
        let key = notebook.display().to_string();
        let policy = policy_for(
            &core,
            &project.id,
            &root,
            Role::Notebook,
            Some(&project_python),
        )
        .await
        .unwrap();
        let started = jupyter
            .start(
                &key,
                jupyter::Launch {
                    python: project_python.clone(),
                    working_dir: root.clone(),
                    env: Default::default(),
                    policy,
                    project_id: Some(project.id.clone()),
                },
            )
            .await
            .unwrap();
        assert_eq!(started.state, "idle", "{started:?}");
        assert_eq!(started.sandbox, "confined", "{started:?}");

        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = listener.local_addr().unwrap().port();
        let code = format!(
            r#"
import json, socket, sys
out = {{"exe": sys.executable}}
def attempt(name, action):
    try:
        action()
        out[name] = "allowed"
    except Exception as e:
        out[name] = type(e).__name__
attempt("write_project", lambda: open("{made}", "w").write("x"))
attempt("read_home", lambda: open("{secret}").read())
attempt("write_home", lambda: open("{other}", "w").write("x"))
attempt("network", lambda: socket.create_connection(("127.0.0.1", {port}), 2))
attempt("write_venv", lambda: open("{venv}", "w").write("x"))
attempt("write_manifest", lambda: open("{manifest}", "w").write("x"))
print(json.dumps(out))
"#,
            made = root.join("made.txt").display(),
            secret = secret_dir.path().join("key.txt").display(),
            other = other_dir.path().join("new.txt").display(),
            venv = root.join(".venv/tampered").display(),
            manifest = root.join("projectspec.json").display(),
        );
        let mut printed = String::new();
        jupyter
            .execute(&key, &code, |v| {
                if v["type"] == "stream" {
                    printed.push_str(v["text"].as_str().unwrap_or(""));
                }
                true
            })
            .await
            .unwrap();
        let out: serde_json::Value =
            serde_json::from_str(printed.trim()).unwrap_or_else(|e| panic!("{e}: {printed:?}"));
        assert!(
            out["exe"].as_str().unwrap().contains(".venv"),
            "the kernel runs the project's Python: {out}"
        );
        assert_eq!(out["write_project"], "allowed", "{out}");
        assert!(root.join("made.txt").is_file());
        for refused in [
            "read_home",
            "write_home",
            "network",
            "write_venv",
            "write_manifest",
        ] {
            assert!(
                out[refused] != "allowed" && out[refused].is_string(),
                "{refused} must be refused: {out}"
            );
        }
        assert!(
            !other_dir.path().join("new.txt").exists() && !root.join(".venv/tampered").exists()
        );
        assert_eq!(
            std::fs::read_to_string(root.join("projectspec.json")).unwrap(),
            "{\"version\": 1, \"name\": \"p\"}"
        );
        drop(listener);
        jupyter.shutdown().await;
    }

    #[tokio::test]
    async fn cells_cannot_reach_the_apps_records_or_rewrite_the_project_file() {
        let dir = tempfile::tempdir().unwrap();
        let core = studio_core::Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = Path::new(&project.root_path);
        let policy = policy_for(&core, &project.id, root, Role::Notebook, None)
            .await
            .unwrap();
        let root = canonical(root);
        // Run history and approvals are in the app's folder, which a cell can neither read nor write.
        let app = canonical(core.files.app_dir());
        assert!(!policy
            .writable
            .iter()
            .any(|w| app.starts_with(w) || w.starts_with(&app)));
        assert!(!policy
            .readable
            .iter()
            .any(|r| app.starts_with(r) || r.starts_with(&app)));
        assert!(policy.protected.contains(&root.join("projectspec.json")));
        assert!(!root.join("registry").exists());
    }
}
