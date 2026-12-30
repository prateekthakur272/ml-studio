#![cfg(unix)]
//! Real interpreters and processes; uv is a stand-in script that records what it was asked.

use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::time::Duration;

use supervisor::{Config, Supervisor};
use tokio_util::sync::CancellationToken;

use crate::*;

fn sup() -> Supervisor {
    Supervisor::new(Config::default())
}

/// An interpreter that also works when reached through a link in another folder (some system
/// "python3" are launchers that only work from where they are).
fn real_python() -> PathBuf {
    static FOUND: std::sync::OnceLock<PathBuf> = std::sync::OnceLock::new();
    FOUND
        .get_or_init(|| {
            let scratch = tempfile::tempdir().unwrap();
            for candidate in [
                "/opt/homebrew/bin/python3.12",
                "/opt/homebrew/bin/python3.13",
                "/opt/homebrew/bin/python3",
                "/usr/local/bin/python3",
                "/usr/bin/python3.12",
                "/usr/bin/python3",
            ] {
                let path = Path::new(candidate);
                let link = scratch.path().join("python3");
                let _ = std::fs::remove_file(&link);
                if path.is_file()
                    && std::os::unix::fs::symlink(path, &link).is_ok()
                    && std::process::Command::new(&link)
                        .args(["-I", "-c", "import venv"])
                        .status()
                        .map(|s| s.success())
                        .unwrap_or(false)
                {
                    return PathBuf::from(candidate);
                }
            }
            panic!("no python3 that works through a link on this machine");
        })
        .clone()
}

async fn make_venv(at: &Path) {
    let status = std::process::Command::new(real_python())
        .args(["-m", "venv"])
        .arg(at)
        .status()
        .unwrap();
    assert!(status.success());
}

// -- probing --------------------------------------------------------------------

#[tokio::test]
async fn an_interpreter_is_asked_what_it_is_and_the_answer_is_kept() {
    let (sup, cache) = (sup(), ProbeCache::default());
    let python = real_python();
    let found = probe(&sup, &cache, &python, InterpreterKind::System, None)
        .await
        .unwrap();
    assert!(found.version.starts_with("3."), "{found:?}");
    assert_eq!(found.implementation, "CPython");
    assert!(found.label.starts_with("Python 3."));
    assert!(!found.is_venv);
    let started = sup.list().len();
    let again = probe(&sup, &cache, &python, InterpreterKind::Custom, Some("mine"))
        .await
        .unwrap();
    assert_eq!(
        sup.list().len(),
        started,
        "the second probe should come from the cache"
    );
    assert_eq!(again.kind, InterpreterKind::Custom);
}

#[tokio::test]
async fn a_virtual_environment_is_recognised() {
    let dir = tempfile::tempdir().unwrap();
    make_venv(&dir.path().join("v")).await;
    let found = probe(
        &sup(),
        &ProbeCache::default(),
        &venv_python(&dir.path().join("v")),
        InterpreterKind::Venv,
        Some(".venv"),
    )
    .await
    .unwrap();
    assert!(found.is_venv);
    assert!(found.label.ends_with("(.venv)"));
}

#[tokio::test]
async fn things_that_are_not_interpreters_are_refused() {
    let (sup, cache) = (sup(), ProbeCache::default());
    let dir = tempfile::tempdir().unwrap();
    assert!(matches!(
        probe(
            &sup,
            &cache,
            Path::new("python3"),
            InterpreterKind::System,
            None
        )
        .await,
        Err(RuntimeError::Invalid(_))
    ));
    assert!(matches!(
        probe(
            &sup,
            &cache,
            &dir.path().join("nope"),
            InterpreterKind::System,
            None
        )
        .await,
        Err(RuntimeError::NotFound(_))
    ));
    let liar = dir.path().join("python");
    std::fs::write(&liar, "#!/bin/sh\necho hello\n").unwrap();
    std::fs::set_permissions(&liar, std::fs::Permissions::from_mode(0o755)).unwrap();
    assert!(matches!(
        probe(&sup, &cache, &liar, InterpreterKind::Custom, None).await,
        Err(RuntimeError::Probe(_))
    ));
    let broken = dir.path().join("python3");
    std::fs::write(&broken, "#!/bin/sh\necho 'bad install' >&2\nexit 3\n").unwrap();
    std::fs::set_permissions(&broken, std::fs::Permissions::from_mode(0o755)).unwrap();
    let error = probe(&sup, &cache, &broken, InterpreterKind::Custom, None)
        .await
        .unwrap_err();
    assert!(error.to_string().contains("bad install"), "{error}");
}

// -- discovery -------------------------------------------------------------------

#[tokio::test]
async fn discovery_lists_project_environments_first_and_each_interpreter_once() {
    let project = tempfile::tempdir().unwrap();
    // The project's own environment is `.venv`; another folder with an environment is a plain venv.
    make_venv(&project_env_dir(project.path()).join(".venv")).await;
    make_venv(&project.path().join("venv")).await;
    // Two names for the one machine interpreter, and a folder that is not an interpreter.
    let bin = tempfile::tempdir().unwrap();
    std::os::unix::fs::symlink(real_python(), bin.path().join("python3")).unwrap();
    std::os::unix::fs::symlink(real_python(), bin.path().join("python")).unwrap();
    std::fs::write(bin.path().join("python3.x"), "x").unwrap();
    let sources = Sources {
        path_dirs: vec![bin.path().to_path_buf()],
        conda: false,
        uv_pythons: false,
    };
    let found = discover(&sup(), &ProbeCache::default(), project.path(), &sources).await;
    let kinds: Vec<_> = found.iter().map(|i| i.kind).collect();
    assert_eq!(
        kinds,
        vec![
            InterpreterKind::Uv,
            InterpreterKind::Venv,
            InterpreterKind::System
        ],
        "{found:?}"
    );
    assert!(found[0].label.contains("this project's environment"));
}

#[tokio::test]
async fn discovery_of_an_empty_project_finds_only_the_machine() {
    let project = tempfile::tempdir().unwrap();
    let bin = tempfile::tempdir().unwrap();
    let sources = Sources {
        path_dirs: vec![bin.path().to_path_buf()],
        conda: false,
        uv_pythons: false,
    };
    assert!(
        discover(&sup(), &ProbeCache::default(), project.path(), &sources)
            .await
            .is_empty()
    );
}

// -- requirement rules -------------------------------------------------------------

#[test]
fn only_package_names_with_versions_are_accepted() {
    for good in [
        "pandas",
        "pandas>=2",
        "numpy==1.26.*",
        "scikit-learn[extra]>=1.4,<2",
        "Pillow",
        "a.b_c-d",
    ] {
        assert!(validate_requirements(&[good.into()]).is_ok(), "{good}");
    }
    for bad in [
        "",
        "--index-url=http://evil",
        "pkg @ https://evil/x.zip",
        "git+https://github.com/x/y",
        "../local",
        "a b",
        "pkg; os_name=='nt'",
        "-e .",
        "/etc/passwd",
        "x\ny",
    ] {
        assert!(
            validate_requirements(&[bad.into()]).is_err(),
            "{bad:?} should be refused"
        );
    }
    assert!(validate_requirements(&[]).is_err());
    assert!(validate_requirements(&vec!["numpy".to_string(); 60]).is_err());
    assert!(validate_names(&["six".into(), "my_package.x".into()]).is_ok());
    assert!(validate_names(&["pandas>=2".into()]).is_err());
}

#[test]
fn names_are_compared_the_way_python_does() {
    assert_eq!(normalise("Scikit_Learn"), "scikit-learn");
    assert_eq!(normalise("a..b__c"), "a-b-c");
    assert_eq!(requirement_name("Foo_Bar[extra]>=1"), "foo-bar");
    assert_eq!(requirement_name("numpy"), "numpy");
}

#[test]
fn uvs_explanation_is_found_among_its_noise() {
    let err = "  x No solution found when resolving dependencies:\n  ╰─▶ Because nothing-here was not found in the package registry and you require nothing-here, we can conclude that your requirements are unsatisfiable.\nhint: x\n";
    assert!(explain(err, "").starts_with("Because nothing-here"));
    assert_eq!(explain("error: Failed to fetch\n", ""), "Failed to fetch");
    assert_eq!(explain("", ""), "uv gave no reason");
}

// -- the project's environment, with a stand-in for uv -------------------------------------

struct Fake {
    _dir: tempfile::TempDir,
    root: PathBuf,
    env: ProjectEnv,
    log: PathBuf,
    control: PathBuf,
}

fn fake(runtime: &[&str]) -> Fake {
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().join("project");
    std::fs::create_dir_all(&root).unwrap();
    let log = dir.path().join("uv.log");
    let control = dir.path().join("control");
    std::fs::create_dir_all(&control).unwrap();
    let uv = dir.path().join("uv");
    std::fs::write(
        &uv,
        format!(
            r#"#!/bin/sh
echo "$@" >> {log}
env | grep '^UV_' | sort >> {log}
[ -f {control}/slow ] && sleep 30
if [ -f {control}/fail ]; then echo "error: Failed to fetch https://pypi.org/x" >&2; exit 2; fi
case "$*" in *--check*) [ -f {control}/stale ] && exit 1; exit 0;; esac
case "$1" in
  sync)
    venv="$UV_PROJECT_ENVIRONMENT"
    mkdir -p "$venv/bin"
    ln -sf {python} "$venv/bin/python"
    ;;
  pip)
    echo '[{{"name":"numpy","version":"2.0"}},{{"name":"six","version":"1.17"}},{{"name":"Pillow","version":"11"}},{{"name":"grpcio","version":"1.7"}}]'
    ;;
esac
exit 0
"#,
            log = log.display(),
            control = control.display(),
            python = real_python().display()
        ),
    )
    .unwrap();
    std::fs::set_permissions(&uv, std::fs::Permissions::from_mode(0o755)).unwrap();
    let env = ProjectEnv {
        root: root.clone(),
        uv,
        python_dir: dir.path().join("pythons"),
        runtime_requirements: runtime.iter().map(|s| s.to_string()).collect(),
        python_version: None,
    };
    Fake {
        _dir: dir,
        root,
        env,
        log,
        control,
    }
}

fn calls(f: &Fake) -> Vec<String> {
    std::fs::read_to_string(&f.log)
        .unwrap_or_default()
        .lines()
        .filter(|l| !l.starts_with("UV_"))
        .map(String::from)
        .collect()
}

async fn sync(f: &Fake) -> EnvState {
    f.env
        .sync(&sup(), &[], &CancellationToken::new(), |_| {})
        .await
        .unwrap()
}

#[tokio::test]
async fn creating_an_environment_writes_the_projects_files_and_runs_uv_without_touching_the_machine(
) {
    let f = fake(&["grpcio", "Pillow>=10"]);
    let mut said = vec![];
    let state = f
        .env
        .sync(
            &sup(),
            &["torch".to_string()],
            &CancellationToken::new(),
            |l| said.push(l.to_string()),
        )
        .await
        .unwrap();
    assert!(state.ready);
    assert_eq!(
        state.python.as_deref(),
        Some(f.env.python().to_str().unwrap())
    );
    let c = calls(&f);
    assert!(c[0].starts_with("python install 3.12 --no-bin"), "{c:?}");
    assert!(
        c[1].starts_with("sync --no-install-project --python 3.12 --project"),
        "{c:?}"
    );
    assert!(
        said.iter().any(|l| l.contains("Getting Python"))
            && said.iter().any(|l| l.contains("Setting up"))
    );
    let log = std::fs::read_to_string(&f.log).unwrap();
    assert!(log.contains(&format!(
        "UV_CONFIG_FILE={}",
        f.env.folder().join("uv.toml").display()
    )));
    assert!(log.contains(&format!(
        "UV_PROJECT_ENVIRONMENT={}",
        f.env.venv().display()
    )));
    assert!(log.contains("UV_PYTHON_PREFERENCE=only-managed"));
    assert!(log.contains(&format!(
        "UV_PYTHON_INSTALL_DIR={}",
        f.env.python_dir.display()
    )));
    assert!(
        log.contains(&format!(
            "UV_PYTHON_BIN_DIR={}",
            f.env.python_dir.join("bin").display()
        )),
        "no shims on the machine"
    );
    let toml = std::fs::read_to_string(f.env.folder().join("pyproject.toml")).unwrap();
    assert!(
        toml.contains("\"torch\"")
            && toml.contains("\"ipykernel\"")
            && toml.contains("\"grpcio\",")
    );
    // Pillow is part of the runtime block, not repeated among the project's own packages.
    assert_eq!(toml.to_lowercase().matches("pillow").count(), 1, "{toml}");
    assert!(f.env.folder().join("uv.toml").is_file());
}

#[tokio::test]
async fn a_second_sync_does_not_download_python_again() {
    let f = fake(&["grpcio"]);
    sync(&f).await;
    sync(&f).await;
    let installs = calls(&f)
        .iter()
        .filter(|c| c.starts_with("python install"))
        .count();
    assert_eq!(installs, 1);
}

#[tokio::test]
async fn extras_must_be_from_the_fixed_list() {
    let f = fake(&[]);
    let error = f
        .env
        .sync(
            &sup(),
            &["requests".into()],
            &CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap_err();
    assert!(matches!(error, RuntimeError::Invalid(_)));
    assert!(
        calls(&f).is_empty(),
        "uv must not be run for a refused request"
    );
}

#[tokio::test]
async fn the_runtime_block_is_rewritten_and_the_projects_own_lines_kept() {
    let f = fake(&["grpcio", "protobuf"]);
    sync(&f).await;
    let file = f.env.folder().join("pyproject.toml");
    let text = std::fs::read_to_string(&file).unwrap();
    assert_eq!(text.matches("# >>> ML Studio runtime").count(), 1);
    // The user adds a line, and something damages the block.
    let edited = text.replace("    \"grpcio\",\n", "").replace(
        "# <<< end of ML Studio runtime\n",
        "# <<< end of ML Studio runtime\n    \"mine>=1\",\n",
    );
    std::fs::write(&file, edited).unwrap();
    sync(&f).await;
    let after = std::fs::read_to_string(&file).unwrap();
    assert!(after.contains("\"grpcio\"") && after.contains("\"mine>=1\""));
    assert_eq!(after.matches("# >>> ML Studio runtime").count(), 1);
    assert!(f.env.direct().contains(&"mine".to_string()));
    assert!(!f.env.direct().contains(&"grpcio".to_string()));
}

#[tokio::test]
async fn a_project_made_before_gets_the_block_and_an_unreadable_file_is_reported() {
    let f = fake(&["grpcio"]);
    std::fs::create_dir_all(f.env.folder()).unwrap();
    let file = f.env.folder().join("pyproject.toml");
    std::fs::write(
        &file,
        "[project]\nname = \"x\"\nversion = \"0\"\ndependencies = [\n    \"pandas\",\n]\n",
    )
    .unwrap();
    sync(&f).await;
    let text = std::fs::read_to_string(&file).unwrap();
    assert!(text.contains("\"grpcio\"") && text.contains("\"pandas\""));

    let g = fake(&["grpcio"]);
    std::fs::create_dir_all(g.env.folder()).unwrap();
    std::fs::write(
        g.env.folder().join("pyproject.toml"),
        "[project]\nname = \"x\"\ndependencies = [\"a\"]\n",
    )
    .unwrap();
    let error = g
        .env
        .sync(&sup(), &[], &CancellationToken::new(), |_| {})
        .await
        .unwrap_err();
    assert!(error.to_string().contains("one per line"), "{error}");
}

#[tokio::test]
async fn the_package_list_marks_what_the_project_asked_for_and_what_is_ml_studios_own() {
    let f = fake(&["grpcio", "Pillow"]);
    let state = sync(&f).await;
    let by_name = |n: &str| state.packages.iter().find(|p| p.name == n).unwrap().clone();
    assert!(by_name("numpy").direct && !by_name("numpy").locked);
    assert!(!by_name("six").direct);
    assert!(by_name("grpcio").locked && !by_name("grpcio").direct);
    assert!(by_name("Pillow").locked);
    // Direct ones first.
    assert!(state.packages[0].direct);
}

#[tokio::test]
async fn without_an_environment_the_state_says_so_and_changes_are_refused() {
    let f = fake(&["grpcio"]);
    let state = f.env.state(&sup()).await.unwrap();
    assert_eq!((state.ready, state.packages.len()), (false, 0));
    let add = f
        .env
        .add(
            &sup(),
            &["pandas".into()],
            &CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap_err();
    assert!(add.to_string().contains("no Python environment yet"));
}

#[tokio::test]
async fn adding_and_removing_packages_runs_uv_with_checked_names() {
    let f = fake(&["grpcio"]);
    sync(&f).await;
    f.env
        .add(
            &sup(),
            &["pandas>=2".into(), "scipy".into()],
            &CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap();
    f.env
        .remove(&sup(), &["scipy".into()], &CancellationToken::new(), |_| {})
        .await
        .unwrap();
    let c = calls(&f);
    assert!(
        c.iter()
            .any(|l| l.starts_with("add --no-install-project --project")
                && l.ends_with("pandas>=2 scipy")),
        "{c:?}"
    );
    assert!(
        c.iter()
            .any(|l| l.starts_with("remove --no-install-project --project") && l.ends_with("scipy")),
        "{c:?}"
    );
    let before = calls(&f).len();
    for bad in ["--index-url=http://evil", "git+https://x/y", "a b"] {
        assert!(f
            .env
            .add(&sup(), &[bad.into()], &CancellationToken::new(), |_| {})
            .await
            .is_err());
    }
    assert_eq!(
        calls(&f).len(),
        before,
        "refused requests must not reach uv"
    );
}

#[tokio::test]
async fn ml_studios_own_libraries_and_the_kernel_cannot_be_removed() {
    let f = fake(&["grpcio", "numpy"]);
    sync(&f).await;
    for name in ["grpcio", "GRPCIO", "numpy"] {
        let e = f
            .env
            .remove(&sup(), &[name.into()], &CancellationToken::new(), |_| {})
            .await
            .unwrap_err();
        assert!(
            e.to_string().contains("ML Studio's own runtime"),
            "{name}: {e}"
        );
    }
    let e = f
        .env
        .remove(
            &sup(),
            &["IPyKernel".into()],
            &CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap_err();
    assert!(e.to_string().contains("stays"), "{e}");
    assert!(!calls(&f).iter().any(|l| l.starts_with("remove")));
}

#[tokio::test]
async fn llama_cpp_python_is_added_with_the_index_of_its_built_wheels() {
    let f = fake(&["grpcio"]);
    sync(&f).await;
    f.env
        .add(
            &sup(),
            &["llama-cpp-python".into()],
            &CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap();
    let add = calls(&f)
        .into_iter()
        .find(|l| l.starts_with("add"))
        .unwrap();
    assert!(
        add.contains("--index https://abetlen.github.io/llama-cpp-python/whl/"),
        "{add}"
    );
}

#[tokio::test]
async fn a_failing_uv_is_explained_in_its_own_words() {
    let f = fake(&["grpcio"]);
    std::fs::write(f.control.join("fail"), "").unwrap();
    let e = f
        .env
        .sync(&sup(), &[], &CancellationToken::new(), |_| {})
        .await
        .unwrap_err();
    assert!(matches!(e, RuntimeError::Failed(_)));
    assert!(e.to_string().contains("Failed to fetch"), "{e}");
}

#[tokio::test]
async fn a_missing_uv_says_where_to_get_it() {
    let mut f = fake(&[]);
    f.env.uv = f.root.join("no-uv");
    let e = f
        .env
        .sync(&sup(), &[], &CancellationToken::new(), |_| {})
        .await
        .unwrap_err();
    assert!(matches!(e, RuntimeError::ToolMissing(_)));
    assert!(e.to_string().contains("docs.astral.sh/uv"));
}

#[tokio::test]
async fn cancelling_stops_uv_and_says_so() {
    let f = fake(&["grpcio"]);
    std::fs::write(f.control.join("slow"), "").unwrap();
    let cancel = CancellationToken::new();
    let stopper = cancel.clone();
    tokio::spawn(async move {
        tokio::time::sleep(Duration::from_millis(400)).await;
        stopper.cancel();
    });
    let started = std::time::Instant::now();
    let supervisor = sup();
    let e = f
        .env
        .sync(&supervisor, &[], &cancel, |_| {})
        .await
        .unwrap_err();
    assert!(matches!(e, RuntimeError::Cancelled), "{e}");
    assert!(started.elapsed() < Duration::from_secs(10));
    assert!(supervisor
        .list()
        .iter()
        .all(|p| p.state.is_terminal() || p.state == supervisor::ProcessState::Stopping));
}

#[tokio::test]
async fn progress_lines_reach_the_caller_as_they_come() {
    let f = fake(&["grpcio"]);
    let mut lines = vec![];
    f.env
        .sync(&sup(), &[], &CancellationToken::new(), |l| {
            lines.push(l.to_string())
        })
        .await
        .unwrap();
    assert!(lines.len() >= 2);
}

/// Needs the real `uv` and the network (or uv's cache): `cargo test -- --ignored`.
#[tokio::test]
#[ignore = "needs uv and network access"]
async fn real_uv_makes_adds_and_removes_in_a_working_environment() {
    let uv = find_tool(
        "uv",
        &std::env::split_paths(&std::env::var_os("PATH").unwrap()).collect::<Vec<_>>(),
    )
    .expect("uv on PATH");
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().join("project");
    std::fs::create_dir_all(&root).unwrap();
    let env = ProjectEnv {
        root: root.clone(),
        uv,
        python_dir: dir.path().join("pythons"),
        runtime_requirements: vec!["six".into()],
        python_version: None,
    };
    let sup = sup();
    let state = env
        .sync(&sup, &[], &CancellationToken::new(), |_| {})
        .await
        .unwrap();
    assert!(state.ready);
    let six = state.packages.iter().find(|p| p.name == "six").unwrap();
    assert!(six.locked && !six.direct);
    // The interpreter is inside the project, on a Python uv downloaded into our folder.
    let python = PathBuf::from(state.python.unwrap());
    assert!(python.starts_with(&root));
    let me = probe(
        &sup,
        &ProbeCache::default(),
        &python,
        InterpreterKind::Uv,
        None,
    )
    .await
    .unwrap();
    assert!(me.is_venv && me.version.starts_with("3.12"), "{me:?}");
    assert!(me.base_prefix.contains("pythons"), "{me:?}");
    let state = env
        .add(&sup, &["tomli".into()], &CancellationToken::new(), |_| {})
        .await
        .unwrap();
    assert!(state.packages.iter().any(|p| p.name == "tomli" && p.direct));
    let state = env
        .remove(&sup, &["tomli".into()], &CancellationToken::new(), |_| {})
        .await
        .unwrap();
    assert!(!state.packages.iter().any(|p| p.name == "tomli"));
    let bad = env
        .add(
            &sup,
            &["definitely-not-a-package-xyz-123".into()],
            &CancellationToken::new(),
            |_| {},
        )
        .await
        .unwrap_err();
    assert!(
        bad.to_string().contains("definitely-not-a-package"),
        "{bad}"
    );
}

// -- Ruff ---------------------------------------------------------------------------------------

#[test]
fn ruffs_json_becomes_diagnostics_with_the_right_severity() {
    let json = r#"[
      {"code": "F401", "message": "`os` imported but unused", "location": {"row": 1, "column": 8},
       "end_location": {"row": 1, "column": 10}, "fix": {"applicability": "safe"}, "filename": "a.py"},
      {"code": null, "message": "SyntaxError: Expected an expression", "location": {"row": 3, "column": 5},
       "end_location": {"row": 3, "column": 6}, "fix": null, "filename": "a.py"},
      {"code": "invalid-syntax", "message": "Expected a parameter", "location": {"row": 1, "column": 7},
       "end_location": {"row": 1, "column": 8}, "fix": null, "filename": "a.py"}
    ]"#;
    let found = parse_diagnostics(json).unwrap();
    assert_eq!(found.len(), 3);
    assert_eq!(
        (found[2].code.as_str(), found[2].severity),
        ("", Severity::Error)
    );
    assert_eq!(
        (
            found[0].code.as_str(),
            found[0].severity,
            found[0].fixable,
            found[0].line,
            found[0].column
        ),
        ("F401", Severity::Warning, true, 1, 8)
    );
    assert_eq!(
        (found[1].code.as_str(), found[1].severity, found[1].fixable),
        ("", Severity::Error, false)
    );
    assert!(parse_diagnostics("").unwrap().is_empty());
    assert!(parse_diagnostics("not json").is_err());
}

#[tokio::test]
async fn names_that_could_be_options_or_leave_the_project_never_reach_ruff() {
    let dir = tempfile::tempdir().unwrap();
    let sup = sup();
    for bad in ["", "--config=evil.toml", "../x.py", "/etc/x.py", "a\0b.py"] {
        let e = ruff_lint(&sup, &real_python(), dir.path(), bad, "x = 1\n")
            .await
            .unwrap_err();
        assert!(matches!(e, RuntimeError::Invalid(_)), "{bad:?}: {e}");
    }
    assert!(sup.list().is_empty(), "nothing was started");
}

#[tokio::test]
async fn a_python_without_ruff_says_how_to_get_it() {
    let dir = tempfile::tempdir().unwrap();
    // The machine's own Python has no ruff module in an isolated run.
    let e = ruff_lint(&sup(), &real_python(), dir.path(), "a.py", "x = 1\n").await;
    if let Err(e) = e {
        assert!(matches!(e, RuntimeError::ToolMissing(_)), "{e}");
        assert!(e.to_string().contains("Packages"));
    }
}

/// Needs a Python that has ruff: `ML_STUDIO_TEST_PYTHON=<such python> cargo test -- --ignored`.
#[tokio::test]
#[ignore = "needs a Python with ruff installed"]
async fn real_ruff_finds_problems_in_unsaved_text_and_formats_it() {
    let python =
        PathBuf::from(std::env::var("ML_STUDIO_TEST_PYTHON").expect("ML_STUDIO_TEST_PYTHON"));
    let dir = tempfile::tempdir().unwrap();
    let sup = sup();
    let found = ruff_lint(&sup, &python, dir.path(), "a.py", "import os\nx = 1\n")
        .await
        .unwrap();
    assert!(
        found
            .iter()
            .any(|d| d.code == "F401" && d.line == 1 && d.fixable),
        "{found:?}"
    );
    let broken = ruff_lint(&sup, &python, dir.path(), "a.py", "def f(:\n")
        .await
        .unwrap();
    assert!(
        broken.iter().any(|d| d.severity == Severity::Error),
        "{broken:?}"
    );
    let formatted = ruff_format(&sup, &python, dir.path(), "a.py", "x   =  [1,2 ,3]\n")
        .await
        .unwrap();
    assert_eq!(formatted, "x = [1, 2, 3]\n");
    let refused = ruff_format(&sup, &python, dir.path(), "a.py", "def f(:\n")
        .await
        .unwrap_err();
    assert!(
        refused.to_string().contains("cannot be formatted"),
        "{refused}"
    );
    // The project's own settings apply.
    std::fs::write(
        dir.path().join("pyproject.toml"),
        "[tool.ruff.lint]\nignore = [\"F401\"]\n",
    )
    .unwrap();
    let ignored = ruff_lint(&sup, &python, dir.path(), "a.py", "import os\n")
        .await
        .unwrap();
    assert!(ignored.is_empty(), "{ignored:?}");
}

#[test]
fn the_project_asks_for_its_python_version() {
    let f = fake(&[]);
    let mut env = f.env.clone();
    env.python_version = Some("3.11".into());
    env.write_files(&[]).unwrap();
    let text = std::fs::read_to_string(env.folder().join("pyproject.toml")).unwrap();
    assert!(
        text.contains("requires-python = \">=3.11,<3.12\""),
        "{text}"
    );
    assert_eq!(env.wanted_python(), "3.11");
    assert_eq!(
        f.env.wanted_python(),
        crate::PYTHON_VERSION,
        "none asked for: the app's default"
    );
}

#[tokio::test]
async fn declared_packages_are_installed_only_when_the_environment_is_behind_the_project_file() {
    let f = fake(&["grpcio"]);
    let cancel = CancellationToken::new();
    // No environment yet: nothing to bring up to date (making one is `sync`'s job).
    assert!(!f
        .env
        .install_declared(&sup(), &cancel, |_| {})
        .await
        .unwrap());
    sync(&f).await;
    let before = std::fs::read_to_string(f.env.folder().join("pyproject.toml")).unwrap();
    let installs = || {
        calls(&f)
            .iter()
            .filter(|c| c.starts_with("sync") && !c.contains("--check"))
            .count()
    };
    let made = installs();

    // Up to date: checked, nothing run, the file untouched.
    assert!(!f
        .env
        .install_declared(&sup(), &cancel, |_| {})
        .await
        .unwrap());
    assert_eq!(installs(), made);

    // Behind: it syncs, says so, and leaves the person's file as it was.
    std::fs::write(f.control.join("stale"), "").unwrap();
    let mut said = vec![];
    assert!(f
        .env
        .install_declared(&sup(), &cancel, |l| said.push(l.to_string()))
        .await
        .unwrap());
    assert_eq!(installs(), made + 1);
    assert!(said.iter().any(|l| l.contains("Installing")));
    assert_eq!(
        std::fs::read_to_string(f.env.folder().join("pyproject.toml")).unwrap(),
        before
    );
}
