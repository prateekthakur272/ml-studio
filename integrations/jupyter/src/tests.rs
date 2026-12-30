//! Against a real `ipykernel`: the Python of the runtime's own environment has it. Without one the real tests say so and
//! pass (set ML_STUDIO_TEST_KERNEL_PYTHON to use another).

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

use serde_json::{json, Value};
use supervisor::{Config, Supervisor};

use crate::*;

fn python() -> Option<PathBuf> {
    if let Some(chosen) = std::env::var_os("ML_STUDIO_TEST_KERNEL_PYTHON") {
        return Some(PathBuf::from(chosen));
    }
    let found = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../runtime/.venv/bin/python");
    found.exists().then_some(found)
}

/// The folders a Python needs to be read: its environment, and the installation under it.
fn python_roots(python: &Path) -> Vec<PathBuf> {
    let mut roots = vec![];
    if let Some(env) = python.parent().and_then(Path::parent) {
        roots.push(env.to_path_buf());
        if let Ok(config) = std::fs::read_to_string(env.join("pyvenv.cfg")) {
            for line in config.lines() {
                if let Some(("home", value)) =
                    line.split_once('=').map(|(k, v)| (k.trim(), v.trim()))
                {
                    if let Some(base) = Path::new(value).parent() {
                        roots.push(base.to_path_buf());
                    }
                }
            }
        }
    }
    if let Ok(real) = python.canonicalize() {
        if let Some(base) = real.parent().and_then(Path::parent) {
            roots.push(base.to_path_buf());
        }
    }
    roots
}

fn launch(python: &Path, project: &Path, network: bool) -> Launch {
    let project = project.canonicalize().unwrap();
    Launch {
        python: python.to_path_buf(),
        working_dir: project.clone(),
        env: BTreeMap::from([("MLSTUDIO_HELLO".to_string(), "from the app".to_string())]),
        policy: sandbox::Policy {
            readable: python_roots(python),
            writable: vec![project],
            network,
            ..sandbox::Policy::default()
        },
        project_id: Some("test".into()),
    }
}

fn jupyter() -> Jupyter {
    Jupyter::new(Supervisor::new(Config::default()))
}

async fn run(j: &Jupyter, path: &str, code: &str) -> Vec<Value> {
    let events = Arc::new(Mutex::new(vec![]));
    let sink = events.clone();
    j.execute(path, code, move |e| {
        sink.lock().unwrap().push(e);
        true
    })
    .await
    .unwrap();
    let got = events.lock().unwrap().clone();
    got
}

fn kinds(events: &[Value]) -> Vec<&str> {
    events.iter().map(|e| e["type"].as_str().unwrap()).collect()
}

fn text(events: &[Value]) -> String {
    events
        .iter()
        .filter(|e| e["type"] == "stream")
        .map(|e| e["text"].as_str().unwrap())
        .collect()
}

#[tokio::test]
async fn a_python_without_ipykernel_or_a_relative_one_is_refused_with_the_reason() {
    let e = check_python(Path::new("relative/python"))
        .await
        .unwrap_err();
    assert_eq!(e.kind, ErrorKind::Invalid);
    let e = check_python(Path::new("/no/such/python"))
        .await
        .unwrap_err();
    assert_eq!(e.kind, ErrorKind::Invalid);
    // A program that runs but has no ipykernel.
    let dir = tempfile::tempdir().unwrap();
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let fake = dir.path().join("python");
        std::fs::write(&fake, "#!/bin/sh\nexit 1\n").unwrap();
        std::fs::set_permissions(&fake, std::fs::Permissions::from_mode(0o755)).unwrap();
        let e = check_python(&fake).await.unwrap_err();
        assert_eq!(e.kind, ErrorKind::DependencyMissing, "{e}");
        assert!(e.message.contains("ipykernel"));
    }
}

#[test]
fn a_kernel_gets_a_small_environment_and_only_the_apps_names_may_be_added() {
    let home = Path::new("/tmp/mlk-home");
    let extra = BTreeMap::from([("MLSTUDIO_X".to_string(), "1".to_string())]);
    let env = kernel_environment(Path::new("/envs/p/bin/python"), home, &extra);
    assert_eq!(env["HOME"], "/tmp/mlk-home");
    assert_eq!(env["IPYTHONDIR"], "/tmp/mlk-home/ipython");
    assert!(env["PATH"].starts_with("/envs/p/bin:"));
    assert_eq!(env["MLSTUDIO_X"], "1");
    // Nothing of ours leaks in: no token, no secret the app was started with.
    assert!(
        !env.contains_key("MLSTUDIO_TOKEN")
            && !env
                .keys()
                .any(|k| k.contains("SECRET") || k.contains("KEY"))
    );
    assert!(check_env(&extra).is_ok());
    let e = check_env(&BTreeMap::from([("PATH".to_string(), "/x".to_string())])).unwrap_err();
    assert_eq!(e.kind, ErrorKind::Invalid);
}

#[tokio::test]
async fn a_cell_runs_and_the_kernel_remembers_between_cells() {
    let Some(python) = python() else {
        eprintln!("no Python with ipykernel here: skipped");
        return;
    };
    let project = tempfile::tempdir().unwrap();
    let path = project.path().join("a.ipynb").display().to_string();
    let j = jupyter();
    let info = j
        .start(&path, launch(&python, project.path(), false))
        .await
        .unwrap();
    assert_eq!(info.state, "idle");
    assert!(info.python_version.starts_with("3."), "{info:?}");
    assert!(
        info.sandbox.starts_with("confined") || info.sandbox.starts_with("none"),
        "{}",
        info.sandbox
    );

    let events = run(&j, &path, "x = 6\nprint(x * 7)").await;
    assert_eq!(kinds(&events), ["input", "stream", "done"], "{events:?}");
    assert_eq!(text(&events), "42\n");
    assert_eq!(events.last().unwrap()["status"], "ok");
    // The kernel kept `x`, shows a result, and can read what the app sent it.
    let events = run(&j, &path, "import os\nx + 1, os.environ['MLSTUDIO_HELLO']").await;
    let result = events.iter().find(|e| e["type"] == "result").unwrap();
    assert_eq!(result["data"]["text/plain"], "(7, 'from the app')");
    // Starting again changes nothing: it is running.
    j.start(&path, launch(&python, project.path(), false))
        .await
        .unwrap();
    assert_eq!(
        run(&j, &path, "print(x)")
            .await
            .iter()
            .filter(|e| e["type"] == "stream")
            .count(),
        1
    );
    // A failing cell reports the error and says so.
    let events = run(&j, &path, "1 / 0").await;
    let error = events.iter().find(|e| e["type"] == "error").unwrap();
    assert_eq!(error["ename"], "ZeroDivisionError");
    assert_eq!(events.last().unwrap()["status"], "error");
    // And the kernel is still there afterwards.
    assert_eq!(text(&run(&j, &path, "print('still')").await), "still\n");
    // A display and the clear of an output are events too.
    let events = run(&j, &path, "from IPython.display import display, clear_output\ndisplay({'a': 1})\nclear_output(wait=True)").await;
    assert!(events.iter().any(|e| e["type"] == "display"), "{events:?}");
    assert!(
        events
            .iter()
            .any(|e| e["type"] == "clear" && e["wait"] == true),
        "{events:?}"
    );
    j.shutdown().await;
    assert_eq!(j.info(&path).state, "none");
}

#[tokio::test]
async fn a_long_cell_is_interrupted_and_a_restart_forgets_everything() {
    let Some(python) = python() else {
        eprintln!("no Python with ipykernel here: skipped");
        return;
    };
    let project = tempfile::tempdir().unwrap();
    let path = project.path().join("b.ipynb").display().to_string();
    let j = jupyter();
    j.start(&path, launch(&python, project.path(), false))
        .await
        .unwrap();
    run(&j, &path, "keep = 1").await;
    // One cell at a time.
    let (slow, other) = (j.clone(), j.clone());
    let p = path.clone();
    let running = tokio::spawn(async move {
        let events = Arc::new(Mutex::new(vec![]));
        let sink = events.clone();
        slow.execute(
            &p,
            "import time\nprint('start', flush=True)\ntime.sleep(60)",
            move |e| {
                sink.lock().unwrap().push(e);
                true
            },
        )
        .await
        .unwrap();
        let got = events.lock().unwrap().clone();
        got
    });
    tokio::time::sleep(std::time::Duration::from_millis(1500)).await;
    assert_eq!(j.info(&path).state, "busy");
    let busy = other.execute(&path, "1", |_| true).await.unwrap_err();
    assert_eq!(busy.kind, ErrorKind::Busy);
    j.interrupt(&path).await;
    let events = tokio::time::timeout(std::time::Duration::from_secs(20), running)
        .await
        .expect("the interrupt ended the cell")
        .unwrap();
    assert_eq!(events.last().unwrap()["status"], "aborted", "{events:?}");
    assert_eq!(j.info(&path).state, "idle");
    assert_eq!(
        text(&run(&j, &path, "print(keep)").await),
        "1\n",
        "an interrupt keeps the variables"
    );
    // A restart is a new kernel.
    let info = j.restart(&path, None).await.unwrap();
    assert_eq!(info.state, "idle");
    let events = run(&j, &path, "keep").await;
    assert_eq!(
        events.last().unwrap()["status"],
        "error",
        "keep is forgotten: {events:?}"
    );
    j.shutdown().await;
}

#[tokio::test]
async fn a_cell_whose_listener_goes_away_is_interrupted() {
    let Some(python) = python() else {
        eprintln!("no Python with ipykernel here: skipped");
        return;
    };
    let project = tempfile::tempdir().unwrap();
    let path = project.path().join("c.ipynb").display().to_string();
    let j = jupyter();
    j.start(&path, launch(&python, project.path(), false))
        .await
        .unwrap();
    // The first event is refused (the window closed): the cell is stopped, not left running for a minute.
    let started = std::time::Instant::now();
    j.execute(
        &path,
        "import time\nfor i in range(600):\n    print(i, flush=True)\n    time.sleep(0.1)",
        |_| false,
    )
    .await
    .unwrap();
    assert!(started.elapsed() < std::time::Duration::from_secs(30));
    assert_eq!(text(&run(&j, &path, "print('ok')").await), "ok\n");
    // Dropping the future does the same.
    let slow = j.execute(&path, "import time\ntime.sleep(60)", |_| true);
    let _ = tokio::time::timeout(std::time::Duration::from_millis(1500), slow).await;
    let events = tokio::time::timeout(
        std::time::Duration::from_secs(20),
        run(&j, &path, "print('after')"),
    )
    .await
    .expect("the abandoned cell was interrupted");
    assert_eq!(text(&events), "after\n", "{events:?}");
    j.shutdown().await;
}

#[tokio::test]
async fn too_much_output_is_cut_and_a_huge_cell_is_refused() {
    let Some(python) = python() else {
        eprintln!("no Python with ipykernel here: skipped");
        return;
    };
    let project = tempfile::tempdir().unwrap();
    let path = project.path().join("d.ipynb").display().to_string();
    let j = jupyter();
    j.start(&path, launch(&python, project.path(), false))
        .await
        .unwrap();
    let events = run(&j, &path, "print('x' * 1000000)\nprint('y' * 1000000, flush=True)\nfor i in range(12):\n    print('z' * 1000000)").await;
    assert_eq!(
        events.iter().filter(|e| e["type"] == "truncated").count(),
        1,
        "said once"
    );
    let total: usize = events.iter().map(|e| e.to_string().len()).sum();
    assert!(total < MAX_OUTPUT_BYTES + 3_000_000, "{total}");
    assert_eq!(events.last().unwrap()["type"], "done");
    let e = j
        .execute(&path, &"#".repeat(MAX_CODE_BYTES + 1), |_| true)
        .await
        .unwrap_err();
    assert_eq!(e.kind, ErrorKind::Invalid);
    j.shutdown().await;
}

#[tokio::test]
async fn a_kernel_that_dies_is_dead_and_a_notebook_that_never_started_says_so() {
    let Some(python) = python() else {
        eprintln!("no Python with ipykernel here: skipped");
        return;
    };
    let project = tempfile::tempdir().unwrap();
    let path = project.path().join("e.ipynb").display().to_string();
    let j = jupyter();
    // Not started: a cell reports a dead kernel rather than hanging.
    let events = run(&j, &path, "1").await;
    assert_eq!(events.last().unwrap()["status"], "dead");
    j.start(&path, launch(&python, project.path(), false))
        .await
        .unwrap();
    // The kernel kills itself.
    let events = run(&j, &path, "import os\nos._exit(1)").await;
    assert_eq!(events.last().unwrap()["status"], "dead", "{events:?}");
    let info = j.info(&path);
    assert_eq!(info.state, "dead");
    assert!(!info.problem.is_empty());
    // Starting it again brings it back.
    j.start(&path, launch(&python, project.path(), false))
        .await
        .unwrap();
    assert_eq!(text(&run(&j, &path, "print(1)").await), "1\n");
    j.shutdown().await;
}

#[tokio::test]
async fn a_python_that_is_missing_leaves_the_kernel_dead_with_the_reason() {
    let project = tempfile::tempdir().unwrap();
    let path = project.path().join("f.ipynb").display().to_string();
    let j = jupyter();
    let mut bad = launch(Path::new("/bin/sh"), project.path(), false);
    bad.python = PathBuf::from("/no/python");
    let e = j.start(&path, bad).await.unwrap_err();
    assert_eq!(e.kind, ErrorKind::Invalid);
    assert_eq!(j.info(&path).state, "none", "nothing was started");
    let _ = json!({});
}

#[tokio::test]
async fn a_confined_kernel_cannot_write_outside_its_project() {
    let Some(python) = python() else {
        eprintln!("no ipykernel Python here: skipped");
        return;
    };
    let dir = tempfile::tempdir().unwrap();
    let project = dir.path().join("project");
    let outside = dir.path().join("outside");
    std::fs::create_dir_all(&project).unwrap();
    std::fs::create_dir_all(&outside).unwrap();
    let j = jupyter();
    j.start("n.ipynb", launch(&python, &project, false))
        .await
        .unwrap();
    let code = |target: &Path| {
        format!(
            "try:\n    open({:?}, 'w').write('x'); print('wrote')\nexcept OSError as e:\n    print('refused')",
            target.join("f.txt").display().to_string()
        )
    };
    let inside = text(&run(&j, "n.ipynb", &code(&project.canonicalize().unwrap())).await);
    let outwards = text(&run(&j, "n.ipynb", &code(&outside.canonicalize().unwrap())).await);
    j.shutdown().await;
    if inside.contains("refused") && outwards.contains("refused") {
        eprintln!("this system does not confine processes (no sandbox here): skipped");
        return;
    }
    assert!(inside.contains("wrote"), "{inside}");
    assert!(outwards.contains("refused"), "{outwards}");
    assert!(!outside.join("f.txt").exists());
}
