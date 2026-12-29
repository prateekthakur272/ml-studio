//! The project's `mlstudio.yaml`: what the app takes from it (the pinned interpreter, the sandbox, dataset
//! names) and how it tells the person when the file cannot be used. A broken manifest stops what depends on it
//! with the line of the mistake; it is never replaced by defaults, because a defaulted sandbox would be a
//! different sandbox than the one the file says.
//!
//! A manifest can also ask for things that run or expose something: a program as the project's Python, network
//! access, extra readable folders (`Grants`). A project from someone else's repository must not get those just by
//! being opened, so they are used only after the person approved exactly them (`gate`).

use std::path::Path;

use projectfile::{Grants, Manifest, ParseError};
use serde::Serialize;
use studio_core::{AppError, Core, ErrorCode, InterpreterChoice};
use ts_rs::TS;

use crate::{App, AppState};

type Reply<T> = Result<T, AppError>;

fn describe(e: &ParseError) -> AppError {
    AppError::new(
        ErrorCode::InvalidRequest,
        format!("{}: {e}", projectfile::FILE),
    )
}

/// The manifest of the project at `root`: `None` when there is none, an error when it cannot be used.
pub(crate) fn load(root: &Path) -> Reply<Option<Manifest>> {
    projectfile::load(root).map_err(|e| describe(&e))
}

/// The interpreter the manifest pins (`python.interpreter`), as a full path.
pub(crate) fn pinned_interpreter(root: &Path) -> Reply<Option<InterpreterChoice>> {
    Ok(load(root)?
        .and_then(|m| m.interpreter(root))
        .map(|path| InterpreterChoice {
            path: path.display().to_string(),
            kind: "custom".into(),
        }))
}

fn untrusted(grants: &Grants) -> AppError {
    AppError::new(
        ErrorCode::Untrusted,
        format!(
            "{} asks for permissions you have not approved: {}. Review them in the notice at the top of the project.",
            projectfile::FILE,
            describe_grants(grants)
        ),
    )
}

/// What a manifest asks for, in words.
pub(crate) fn describe_grants(grants: &Grants) -> String {
    let mut parts = vec![];
    if let Some(i) = &grants.interpreter {
        parts.push(format!("run {i} as the project's Python"));
    }
    if grants.network {
        parts.push("network access for notebooks".to_string());
    }
    if !grants.readable.is_empty() {
        parts.push(format!("let notebooks read {}", grants.readable.join(", ")));
    }
    if !grants.datasets.is_empty() {
        parts.push(format!(
            "read the datasets at {}",
            grants.datasets.join(", ")
        ));
    }
    parts.join("; ")
}

/// The manifest, but only when what it asks for is approved for this project. A manifest that asks for nothing
/// is always usable; one that asks for something needs the person's approval of exactly that.
pub(crate) async fn gate(core: &Core, project_id: &str, root: &Path) -> Reply<Option<Manifest>> {
    let Some(manifest) = load(root)? else {
        return Ok(None);
    };
    let grants = manifest.grants();
    if grants.is_empty()
        || core
            .manifest_trust
            .is_trusted(project_id, &grants.fingerprint())
            .await?
    {
        Ok(Some(manifest))
    } else {
        Err(untrusted(&grants))
    }
}

/// The interpreter the project uses: the one its (approved) manifest pins, else the one chosen in the app.
pub(crate) async fn effective_interpreter(
    state: &AppState,
    project_id: &str,
) -> Reply<Option<InterpreterChoice>> {
    let project = state.core.projects.get(project_id).await?;
    let root = Path::new(&project.root_path);
    if let Some(path) = gate(&state.core, project_id, root)
        .await?
        .and_then(|m| m.interpreter(root))
    {
        return Ok(Some(InterpreterChoice {
            path: path.display().to_string(),
            kind: "custom".into(),
        }));
    }
    state.core.interpreters.get(project_id).await
}

/// Refuses to change what the manifest decides: the app does not rewrite the person's file.
pub(crate) async fn refuse_if_pinned(state: &AppState, project_id: &str) -> Reply<()> {
    let project = state.core.projects.get(project_id).await?;
    if pinned_interpreter(Path::new(&project.root_path))?.is_some() {
        return Err(AppError::invalid(format!(
            "The interpreter is set in {} (python.interpreter). Edit the file to change it.",
            projectfile::FILE
        )));
    }
    Ok(())
}

/// The sandbox for notebook kernels as the service takes it, from the manifest's `sandbox` section. The default
/// is no network, and the project folder is the only place a kernel can write. (An older
/// `.mlstudio/sandbox.json` is no longer read: it was a second way for a project to open the network, with no
/// approval step.)
pub(crate) fn sandbox_json(manifest: Option<&Manifest>, root: &Path) -> String {
    let section = manifest.and_then(|m| m.sandbox.as_ref());
    let network = section.is_some_and(|s| s.network);
    let readable: Vec<String> = section
        .map(|s| {
            s.readable
                .iter()
                .map(|p| projectfile::resolve(root, p).display().to_string())
                .collect()
        })
        .unwrap_or_default();
    serde_json::json!({ "network": network, "readable": readable, "writable": [root.display().to_string()] })
        .to_string()
}

/// The sandbox of the project at `root`: refused when its manifest asks for something not yet approved.
pub(crate) async fn sandbox_for(core: &Core, project_id: &str, root: &Path) -> Reply<String> {
    Ok(sandbox_json(
        gate(core, project_id, root).await?.as_ref(),
        root,
    ))
}

/// Approves exactly the requests whose fingerprint the person saw. If the file changed since they looked, nothing
/// is approved and they are told to look again.
pub(crate) async fn approve(
    core: &Core,
    project_id: &str,
    root: &Path,
    fingerprint: &str,
) -> Reply<()> {
    let Some(manifest) = load(root)? else {
        return Err(AppError::invalid(format!(
            "There is no {} to approve.",
            projectfile::FILE
        )));
    };
    let grants = manifest.grants();
    if grants.is_empty() {
        return Err(AppError::invalid("This manifest asks for no permissions."));
    }
    if grants.fingerprint() != fingerprint {
        return Err(AppError::new(
            ErrorCode::Conflict,
            format!(
                "{} changed since you reviewed it. Review it again.",
                projectfile::FILE
            ),
        ));
    }
    core.manifest_trust.trust(project_id, fingerprint).await
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ManifestStatus {
    pub file: String,
    /// What the file says, when it can be used.
    pub manifest: Option<Manifest>,
    /// Why it cannot be used, with line and column.
    pub problem: Option<ParseError>,
    /// What it asks the app to allow (`None` when it asks for nothing).
    pub grants: Option<Grants>,
    /// The fingerprint of `grants`, to send back when approving them.
    pub fingerprint: Option<String>,
    /// It asks for something the person has not approved: the services that depend on it will not start.
    pub needs_approval: bool,
}

/// What `mlstudio.yaml` says now (read again every time, so a hand edit shows at once).
pub async fn project_manifest(app: &App, project_id: String) -> Reply<ManifestStatus> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    let root = Path::new(&project.root_path);
    let file = root.join(projectfile::FILE).display().to_string();
    let plain = |manifest, problem| ManifestStatus {
        file: file.clone(),
        manifest,
        problem,
        grants: None,
        fingerprint: None,
        needs_approval: false,
    };
    Ok(match projectfile::load(root) {
        Err(problem) => plain(None, Some(problem)),
        Ok(None) => plain(None, None),
        Ok(Some(manifest)) => {
            let grants = manifest.grants();
            if grants.is_empty() {
                plain(Some(manifest), None)
            } else {
                let fingerprint = grants.fingerprint();
                let trusted = state
                    .core
                    .manifest_trust
                    .is_trusted(&project_id, &fingerprint)
                    .await?;
                ManifestStatus {
                    file,
                    manifest: Some(manifest),
                    problem: None,
                    grants: Some(grants),
                    fingerprint: Some(fingerprint),
                    needs_approval: !trusted,
                }
            }
        }
    })
}

/// Approves what the manifest asks for, as the person saw it (the fingerprint they were shown).
pub async fn manifest_trust(app: &App, project_id: String, fingerprint: String) -> Reply<()> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    approve(
        &state.core,
        &project_id,
        Path::new(&project.root_path),
        &fingerprint,
    )
    .await
}

/// Takes the approval back and stops the project's services, so nothing keeps running with it.
pub async fn manifest_revoke(app: &App, project_id: String) -> Reply<()> {
    let state = app.state();
    state.core.manifest_trust.revoke(&project_id).await?;
    state.workers.stop_project(&project_id).await;
    state.devtools.stop_language_server(&project_id);
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write(dir: &Path, text: &str) {
        std::fs::write(dir.join(projectfile::FILE), text).unwrap();
    }

    fn parsed(json: &str) -> serde_json::Value {
        serde_json::from_str(json).unwrap()
    }

    #[test]
    fn the_interpreter_is_pinned_only_when_the_manifest_says_so_and_relative_paths_are_in_the_project(
    ) {
        let dir = tempfile::tempdir().unwrap();
        assert_eq!(pinned_interpreter(dir.path()).unwrap(), None);
        write(dir.path(), "version: 1\nname: x\n");
        assert_eq!(
            pinned_interpreter(dir.path()).unwrap(),
            None,
            "a manifest without python pins nothing"
        );
        write(
            dir.path(),
            "version: 1\nname: x\npython:\n  interpreter: .venv/bin/python\n",
        );
        let pinned = pinned_interpreter(dir.path()).unwrap().unwrap();
        assert_eq!(
            pinned.path,
            dir.path().join(".venv/bin/python").display().to_string()
        );
        assert_eq!(pinned.kind, "custom");
        write(
            dir.path(),
            "version: 1\nname: x\npython:\n  interpreter: /opt/py/bin/python\n",
        );
        assert_eq!(
            pinned_interpreter(dir.path()).unwrap().unwrap().path,
            "/opt/py/bin/python"
        );
        write(dir.path(), "version: 1\nname: x\npython: {interp: a}\n");
        assert!(pinned_interpreter(dir.path())
            .unwrap_err()
            .message
            .contains("interp"));
    }

    async fn setup() -> (Core, String, tempfile::TempDir) {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        (core, project.id, dir)
    }

    const ASKS: &str =
        "version: 1\nname: x\nsandbox:\n  network: true\n  readable: [data, /opt/shared]\n";

    #[tokio::test]
    async fn without_a_manifest_or_asking_for_nothing_the_sandbox_is_closed_and_needs_no_approval()
    {
        let (core, pid, dir) = setup().await;
        for text in [
            None,
            Some("version: 1\nname: x\n"),
            Some("version: 1\nname: x\nsandbox:\n  network: false\ndatasets:\n  d: data\n"),
        ] {
            if let Some(t) = text {
                write(dir.path(), t);
            }
            let v = parsed(&sandbox_for(&core, &pid, dir.path()).await.unwrap());
            assert_eq!(v["network"], false);
            assert_eq!(v["readable"], serde_json::json!([]));
            assert_eq!(
                v["writable"],
                serde_json::json!([dir.path().display().to_string()])
            );
        }
    }

    #[tokio::test]
    async fn a_manifest_that_asks_for_network_or_folders_is_refused_until_approved() {
        let (core, pid, dir) = setup().await;
        write(dir.path(), ASKS);
        let e = sandbox_for(&core, &pid, dir.path()).await.unwrap_err();
        assert_eq!(e.code, ErrorCode::Untrusted);
        assert!(
            e.message.contains("network access") && e.message.contains("/opt/shared, data"),
            "{}",
            e.message
        );
        let fp = load(dir.path()).unwrap().unwrap().grants().fingerprint();
        approve(&core, &pid, dir.path(), &fp).await.unwrap();
        let v = parsed(&sandbox_for(&core, &pid, dir.path()).await.unwrap());
        assert_eq!(v["network"], true);
        assert_eq!(
            v["readable"],
            serde_json::json!([dir.path().join("data").display().to_string(), "/opt/shared"])
        );
    }

    #[tokio::test]
    async fn an_approval_does_not_cover_a_file_that_later_asks_for_more() {
        let (core, pid, dir) = setup().await;
        write(dir.path(), ASKS);
        let fp = load(dir.path()).unwrap().unwrap().grants().fingerprint();
        approve(&core, &pid, dir.path(), &fp).await.unwrap();
        write(dir.path(), "version: 1\nname: x\nsandbox:\n  network: true\n  readable: [data, /opt/shared, /home/me/.ssh]\n");
        assert_eq!(
            sandbox_for(&core, &pid, dir.path()).await.unwrap_err().code,
            ErrorCode::Untrusted
        );
        write(dir.path(), "# edited\nversion: 1\nname: renamed\ndatasets:\n  d: data\nsandbox:\n  readable: [/opt/shared, data]\n  network: true\n");
        assert!(
            sandbox_for(&core, &pid, dir.path()).await.is_ok(),
            "only things that ask for nothing changed"
        );
    }

    #[tokio::test]
    async fn approving_a_file_that_changed_since_it_was_shown_approves_nothing() {
        let (core, pid, dir) = setup().await;
        write(dir.path(), ASKS);
        let shown = load(dir.path()).unwrap().unwrap().grants().fingerprint();
        write(
            dir.path(),
            "version: 1\nname: x\nsandbox:\n  network: true\n  readable: [/etc]\n",
        );
        assert_eq!(
            approve(&core, &pid, dir.path(), &shown)
                .await
                .unwrap_err()
                .code,
            ErrorCode::Conflict
        );
        assert_eq!(
            sandbox_for(&core, &pid, dir.path()).await.unwrap_err().code,
            ErrorCode::Untrusted
        );
        write(dir.path(), "version: 1\nname: x\n");
        assert!(approve(&core, &pid, dir.path(), &shown)
            .await
            .unwrap_err()
            .message
            .contains("no permissions"));
        std::fs::remove_file(dir.path().join(projectfile::FILE)).unwrap();
        assert!(approve(&core, &pid, dir.path(), &shown)
            .await
            .unwrap_err()
            .message
            .contains("no mlstudio.yaml"));
    }

    #[tokio::test]
    async fn a_pinned_interpreter_is_code_to_run_so_it_needs_approval_too() {
        let (core, pid, dir) = setup().await;
        write(
            dir.path(),
            "version: 1\nname: x\npython:\n  interpreter: bin/start.sh\n",
        );
        let e = gate(&core, &pid, dir.path()).await.unwrap_err();
        assert_eq!(e.code, ErrorCode::Untrusted);
        assert!(
            e.message
                .contains("run bin/start.sh as the project's Python"),
            "{}",
            e.message
        );
        let fp = load(dir.path()).unwrap().unwrap().grants().fingerprint();
        approve(&core, &pid, dir.path(), &fp).await.unwrap();
        assert!(gate(&core, &pid, dir.path()).await.unwrap().is_some());
        core.manifest_trust.revoke(&pid).await.unwrap();
        assert_eq!(
            gate(&core, &pid, dir.path()).await.unwrap_err().code,
            ErrorCode::Untrusted
        );
    }

    #[tokio::test]
    async fn an_older_sandbox_json_no_longer_opens_anything() {
        let (core, pid, dir) = setup().await;
        std::fs::create_dir_all(dir.path().join(".mlstudio")).unwrap();
        std::fs::write(
            dir.path().join(".mlstudio/sandbox.json"),
            r#"{"network": true, "readable": ["/opt/a"]}"#,
        )
        .unwrap();
        let v = parsed(&sandbox_for(&core, &pid, dir.path()).await.unwrap());
        assert_eq!(
            (v["network"].clone(), v["readable"].clone()),
            (serde_json::json!(false), serde_json::json!([]))
        );
    }

    #[tokio::test]
    async fn a_broken_manifest_stops_the_sandbox_with_its_line_instead_of_a_default() {
        let (core, pid, dir) = setup().await;
        write(
            dir.path(),
            "version: 1\nname: x\nsandbox:\n  netwrok: true\n",
        );
        let e = sandbox_for(&core, &pid, dir.path()).await.unwrap_err();
        assert_eq!(e.code, ErrorCode::InvalidRequest);
        assert!(
            e.message.contains("mlstudio.yaml")
                && e.message.contains("line 4")
                && e.message.contains("netwrok"),
            "{}",
            e.message
        );
    }
}
