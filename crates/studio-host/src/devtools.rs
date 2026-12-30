//! The language server (basedpyright) and the debugger (debugpy) of a project, both running on the project's
//! own Python. The host starts and supervises them and passes their JSON messages to and from the UI,
//! which holds the protocol logic. Thin commands over `crates/devtools`.

use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

use devtools::{Link, LinkError};
use files::Workspace;
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use supervisor::{ProcessType, SpawnRequest, StreamKind};
use tokio::sync::broadcast::error::RecvError;
use ts_rs::TS;
use workers::Role;

use crate::{App, Channel};

type Reply<T> = Result<T, AppError>;

#[derive(Default)]
pub struct DevtoolsState {
    lsp: Mutex<HashMap<String, Link>>,
    debug: Mutex<HashMap<String, Link>>,
}

impl DevtoolsState {
    /// The project's Python changed under its language server: it starts again when asked.
    pub fn stop_language_server(&self, project_id: &str) {
        if let Some(link) = self.lsp.lock().unwrap().remove(project_id) {
            link.stop();
        }
    }
}

fn map(error: LinkError) -> AppError {
    let code = match &error {
        LinkError::TooLarge(_) => ErrorCode::InvalidRequest,
        LinkError::Closed => ErrorCode::NotFound,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, error.to_string())
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(tag = "kind", rename_all = "camelCase")]
#[ts(export)]
pub enum ServerEvent {
    /// One JSON message from the server.
    Message { json: String },
    /// Text the debugged program printed.
    Output { stderr: bool, text: String },
    /// The server (or the program) has ended.
    Ended { code: Option<i32> },
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct LspStarted {
    /// The project's interpreter, which the server is told to use for imports.
    pub python: String,
    pub root: String,
}

fn bin_next_to(python: &Path, name: &str) -> PathBuf {
    let dir = python.parent().map(Path::to_path_buf).unwrap_or_default();
    if cfg!(windows) {
        dir.join(format!("{name}.exe"))
    } else {
        dir.join(name)
    }
}

/// Starts the project's language server and streams its messages to `events`. Asking again replaces it.
pub async fn lsp_start(
    app: &App,
    project_id: String,
    events: Channel<ServerEvent>,
) -> Reply<LspStarted> {
    let state = app.state();
    let (root, python) = crate::editor::python_of_making(app, &project_id).await?;
    let server = bin_next_to(&python, "basedpyright-langserver");
    if !server.is_file() {
        return Err(AppError::new(
            ErrorCode::ToolMissing,
            "The language server (basedpyright) is not installed in this project's Python. Reinstall the environment in Packages to add it.",
        ));
    }
    state.devtools.stop_language_server(&project_id);
    let mut request = SpawnRequest::new(ProcessType::Python, server.display().to_string())
        .args(["--stdio"])
        .cwd(&root)
        .env("PYTHONNOUSERSITE", "1");
    // The server asks the project's Python for its search paths, which runs code from the project's environment:
    // it reads the project and writes nothing.
    let policy = crate::access::policy_for(
        &state.core,
        &project_id,
        &root,
        Role::Inspector,
        Some(&python),
    )
    .await?;
    let note = crate::access::confine_spawn(&mut request, policy);
    tracing::info!(sandbox = %note, "language server");
    request.project_id = Some(project_id.clone());
    request.environment_profile = Some("language-server".into());
    request.grace = Duration::from_secs(2);
    let (link, mut messages) = devtools::start_stdio(&state.supervisor, request)
        .await
        .map_err(map)?;
    let id = link.process_id().map(String::from);
    state.devtools.lsp.lock().unwrap().insert(project_id, link);
    let supervisor = state.supervisor.clone();
    tokio::spawn(async move {
        while let Some(json) = messages.recv().await {
            if events.send(ServerEvent::Message { json }).is_err() {
                return;
            }
        }
        let code = match id {
            Some(id) => supervisor.wait(&id).await.ok().and_then(|i| i.exit_code),
            None => None,
        };
        let _ = events.send(ServerEvent::Ended { code });
    });
    Ok(LspStarted {
        python: python.display().to_string(),
        root: root.display().to_string(),
    })
}

pub async fn lsp_send(app: &App, project_id: String, message: String) -> Reply<()> {
    let state = app.state();
    let link = state.devtools.lsp.lock().unwrap().get(&project_id).cloned();
    match link {
        Some(link) => link.send(&message).await.map_err(map),
        None => Err(AppError::new(
            ErrorCode::NotFound,
            "The language server is not running.",
        )),
    }
}

pub async fn lsp_stop(app: &App, project_id: String) -> Reply<()> {
    let state = app.state();
    state.devtools.stop_language_server(&project_id);
    Ok(())
}

fn free_port() -> Reply<u16> {
    let listener = std::net::TcpListener::bind("127.0.0.1:0").map_err(|e| {
        AppError::new(ErrorCode::Io, "No free port for the debugger.").with_details(e)
    })?;
    listener
        .local_addr()
        .map(|a| a.port())
        .map_err(|e| AppError::new(ErrorCode::Io, "No free port for the debugger.").with_details(e))
}

/// Runs a Python file of the project under the debugger. The program is the user's own code, run
/// because they asked (like the terminal): it is not sandboxed. Messages of the debug adapter (DAP) and the
/// program's output stream to `events`.
pub async fn debug_start(
    app: &App,
    project_id: String,
    script: String,
    args: Vec<String>,
    events: Channel<ServerEvent>,
) -> Reply<String> {
    let state = app.state();
    let (root, python) = crate::editor::python_of_making(app, &project_id).await?;
    let workspace =
        Workspace::new(&root).map_err(|e| AppError::new(ErrorCode::NotFound, e.to_string()))?;
    let file = workspace
        .resolve(&script)
        .map_err(|e| AppError::invalid(e.to_string()))?;
    if !file.is_file() || file.extension().and_then(|e| e.to_str()) != Some("py") {
        return Err(AppError::invalid(
            "Only a Python file (.py) of the project can be debugged.",
        ));
    }
    if args.len() > 100 || args.iter().any(|a| a.contains('\0')) {
        return Err(AppError::invalid("Those arguments are not valid."));
    }
    if state
        .devtools
        .debug
        .lock()
        .unwrap()
        .contains_key(&project_id)
    {
        return Err(AppError::new(
            ErrorCode::AlreadyExists,
            "A debug session is already running for this project.",
        ));
    }
    // debugpy must be importable by this Python.
    let probe = SpawnRequest::new(ProcessType::Python, python.display().to_string())
        .args(["-I", "-c", "import debugpy"])
        .timeout(Duration::from_secs(20));
    let probe = runtime_manager::capture(&state.supervisor, probe)
        .await
        .map_err(|e| AppError::new(ErrorCode::Internal, e.to_string()))?;
    if !probe.success() {
        return Err(AppError::new(
            ErrorCode::ToolMissing,
            "The debugger (debugpy) is not installed in this project's Python. Reinstall the environment in Packages to add it.",
        ));
    }

    let port = free_port()?;
    let mut all = vec![
        "-m".to_string(),
        "debugpy".into(),
        "--listen".into(),
        format!("127.0.0.1:{port}"),
        "--wait-for-client".into(),
        file.display().to_string(),
    ];
    all.extend(args);
    let mut request = SpawnRequest::new(ProcessType::Python, python.display().to_string())
        .args(all)
        .cwd(&root)
        .env("PYTHONUNBUFFERED", "1")
        .env("PYTHONNOUSERSITE", "1");
    request.project_id = Some(project_id.clone());
    request.environment_profile = Some(format!("debug:{script}"));
    // The program being debugged is the project's own code: it runs as a notebook cell does (the project is its to
    // change, the network only if the approved manifest allows it) and may reach this computer's loopback, which
    // is how the debugger talks to it.
    let mut policy = crate::access::policy_for(
        &state.core,
        &project_id,
        &root,
        Role::Notebook,
        Some(&python),
    )
    .await?;
    policy.loopback = true;
    let note = crate::access::confine_spawn(&mut request, policy);
    tracing::info!(sandbox = %note, "debug session");
    let process = state
        .supervisor
        .spawn(request)
        .await
        .map_err(|e| AppError::new(ErrorCode::Internal, e.to_string()))?;
    let (link, mut messages) = match devtools::connect_tcp(port, Duration::from_secs(30)).await {
        Ok(pair) => pair,
        Err(error) => {
            let _ = state.supervisor.kill(&process);
            return Err(map(error));
        }
    };
    state
        .devtools
        .debug
        .lock()
        .unwrap()
        .insert(project_id.clone(), link);

    // The program's own output, for the debug console.
    let (replay, mut live) = state
        .supervisor
        .subscribe(&process)
        .map_err(|e| AppError::new(ErrorCode::Internal, e.to_string()))?;
    let out = events.clone();
    tokio::spawn(async move {
        let mut last = None;
        let mut send = |chunk: &supervisor::Chunk| {
            if last.is_some_and(|l| chunk.seq <= l) {
                return true;
            }
            last = Some(chunk.seq);
            out.send(ServerEvent::Output {
                stderr: chunk.stream == StreamKind::Stderr,
                text: String::from_utf8_lossy(&chunk.data).into_owned(),
            })
            .is_ok()
        };
        for chunk in &replay {
            if !send(chunk) {
                return;
            }
        }
        loop {
            match live.recv().await {
                Ok(chunk) => {
                    if !send(&chunk) {
                        return;
                    }
                }
                Err(RecvError::Lagged(_)) => continue,
                Err(RecvError::Closed) => return,
            }
        }
    });
    let supervisor = state.supervisor.clone();
    let id = process.clone();
    let adapter_events = events.clone();
    tokio::spawn(async move {
        while let Some(json) = messages.recv().await {
            if adapter_events.send(ServerEvent::Message { json }).is_err() {
                break;
            }
        }
        let code = supervisor.wait(&id).await.ok().and_then(|i| i.exit_code);
        let _ = adapter_events.send(ServerEvent::Ended { code });
    });
    Ok(process)
}

pub async fn debug_send(app: &App, project_id: String, message: String) -> Reply<()> {
    let state = app.state();
    let link = state
        .devtools
        .debug
        .lock()
        .unwrap()
        .get(&project_id)
        .cloned();
    match link {
        Some(link) => link.send(&message).await.map_err(map),
        None => Err(AppError::new(
            ErrorCode::NotFound,
            "There is no debug session.",
        )),
    }
}

/// Ends the session and the program with it.
pub async fn debug_stop(app: &App, project_id: String, process_id: Option<String>) -> Reply<()> {
    let state = app.state();
    state.devtools.debug.lock().unwrap().remove(&project_id);
    if let Some(id) = process_id {
        let _ = state.supervisor.stop_within(&id, Duration::from_secs(2));
    }
    Ok(())
}

/// Forgets a finished session so another can start.
pub async fn debug_forget(app: &App, project_id: String) -> Reply<()> {
    let state = app.state();
    state.devtools.debug.lock().unwrap().remove(&project_id);
    Ok(())
}

/// Real tools in the project sandbox. Need ML_STUDIO_TEST_TOOLS_PYTHON (a venv with basedpyright and debugpy). The
/// project and the places the program tries to reach are in the home folder, which the sandbox hides.
#[cfg(all(test, target_os = "macos"))]
mod real_sandbox {
    use super::*;
    use serde_json::{json, Value};
    use std::path::PathBuf;
    use tokio::sync::mpsc::Receiver;

    async fn until(
        rx: &mut Receiver<String>,
        secs: u64,
        what: &str,
        test: impl Fn(&Value) -> bool,
    ) -> Value {
        let deadline = tokio::time::Instant::now() + Duration::from_secs(secs);
        loop {
            let left = deadline.saturating_duration_since(tokio::time::Instant::now());
            let message = tokio::time::timeout(left, rx.recv())
                .await
                .unwrap_or_else(|_| panic!("timed out waiting for {what}"))
                .unwrap_or_else(|| panic!("the link closed while waiting for {what}"));
            let value: Value = serde_json::from_str(&message).unwrap();
            if test(&value) {
                return value;
            }
        }
    }

    struct Setup {
        core: studio_core::Core,
        project_id: String,
        root: PathBuf,
        python: PathBuf,
        _dir: tempfile::TempDir,
    }

    async fn setup() -> Setup {
        let tools = PathBuf::from(std::env::var("ML_STUDIO_TEST_TOOLS_PYTHON").unwrap());
        let home = PathBuf::from(std::env::var("HOME").unwrap());
        let dir = tempfile::Builder::new()
            .prefix(".mlstudio-real-devtools-")
            .tempdir_in(home)
            .unwrap();
        let core = studio_core::Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = PathBuf::from(&project.root_path);
        std::os::unix::fs::symlink(
            tools.parent().unwrap().parent().unwrap(),
            root.join(".venv"),
        )
        .unwrap();
        let python = root.join(".venv/bin/python");
        Setup {
            core,
            project_id: project.id,
            root,
            python,
            _dir: dir,
        }
    }

    #[tokio::test]
    #[ignore = "needs a Python environment with basedpyright"]
    async fn the_language_server_works_inside_the_project_sandbox() {
        let s = setup().await;
        let text = "x: int = \"not a number\"\n";
        std::fs::write(s.root.join("m.py"), text).unwrap();
        let server = s.python.parent().unwrap().join("basedpyright-langserver");
        let mut request = SpawnRequest::new(ProcessType::Python, server.display().to_string())
            .args(["--stdio"])
            .cwd(&s.root);
        let policy = crate::access::policy_for(
            &s.core,
            &s.project_id,
            &s.root,
            Role::Inspector,
            Some(&s.python),
        )
        .await
        .unwrap();
        assert!(policy.writable.is_empty() && !policy.network);
        assert_eq!(
            crate::access::confine_spawn(&mut request, policy),
            "confined (sandbox-exec)"
        );
        assert_eq!(request.command, "/usr/bin/sandbox-exec");
        let supervisor = supervisor::Supervisor::new(supervisor::Config::default());
        let (link, mut rx) = ::devtools::start_stdio(&supervisor, request).await.unwrap();
        let uri = format!("file://{}", s.root.join("m.py").display());
        link.send(&json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{"processId":null,"rootUri":format!("file://{}", s.root.display()),
            "capabilities":{"textDocument":{"publishDiagnostics":{}},"workspace":{"configuration":true}}}}).to_string()).await.unwrap();
        let init = until(&mut rx, 60, "initialize", |m| m["id"] == 1).await;
        assert!(
            !init["result"]["capabilities"]["hoverProvider"].is_null(),
            "{init}"
        );
        link.send(&json!({"jsonrpc":"2.0","method":"initialized","params":{}}).to_string())
            .await
            .unwrap();
        link.send(&json!({"jsonrpc":"2.0","method":"textDocument/didOpen","params":{"textDocument":{"uri":uri,"languageId":"python","version":1,"text":text}}}).to_string()).await.unwrap();
        loop {
            let m = until(&mut rx, 60, "diagnostics", |m| {
                m["method"] == "textDocument/publishDiagnostics"
                    || (m.get("id").is_some() && m.get("method").is_some())
            })
            .await;
            if m.get("method").is_some() && m.get("id").is_some() {
                let reply = if m["method"] == "workspace/configuration" {
                    json!({"jsonrpc":"2.0","id":m["id"],"result": m["params"]["items"].as_array().unwrap().iter().map(|_| json!({})).collect::<Vec<_>>()})
                } else {
                    json!({"jsonrpc":"2.0","id":m["id"],"result":null})
                };
                link.send(&reply.to_string()).await.unwrap();
                continue;
            }
            if m["params"]["uri"] == uri.as_str()
                && !m["params"]["diagnostics"].as_array().unwrap().is_empty()
            {
                break;
            }
        }
        link.stop();
    }

    #[tokio::test]
    #[ignore = "needs a Python environment with debugpy"]
    async fn a_program_run_by_the_debugger_is_confined_and_the_debugger_still_reaches_it() {
        let s = setup().await;
        let home = PathBuf::from(std::env::var("HOME").unwrap());
        let outside = tempfile::Builder::new()
            .prefix(".mlstudio-real-outside-")
            .tempdir_in(home)
            .unwrap();
        let script = s.root.join("prog.py");
        std::fs::write(
            &script,
            format!(
                "import json, socket\nout = {{}}\ndef attempt(name, action):\n    try:\n        action()\n        out[name] = 'allowed'\n    except Exception as e:\n        out[name] = type(e).__name__\n\
                 attempt('write_project', lambda: open({made:?}, 'w').write('x'))\n\
                 attempt('write_home', lambda: open({other:?}, 'w').write('x'))\n\
                 attempt('network', lambda: socket.create_connection(('93.184.216.34', 80), 2))\n\
                 print('RESULT ' + json.dumps(out))\n",
                made = s.root.join("made.txt").display().to_string(),
                other = outside.path().join("new.txt").display().to_string(),
            ),
        )
        .unwrap();
        let port = free_port().unwrap();
        let mut request = SpawnRequest::new(ProcessType::Python, s.python.display().to_string())
            .args([
                "-m",
                "debugpy",
                "--listen",
                &format!("127.0.0.1:{port}"),
                "--wait-for-client",
                &script.display().to_string(),
            ])
            .cwd(&s.root)
            .env("PYTHONUNBUFFERED", "1");
        let mut policy = crate::access::policy_for(
            &s.core,
            &s.project_id,
            &s.root,
            Role::Notebook,
            Some(&s.python),
        )
        .await
        .unwrap();
        policy.loopback = true;
        assert_eq!(
            crate::access::confine_spawn(&mut request, policy),
            "confined (sandbox-exec)"
        );
        let supervisor = supervisor::Supervisor::new(supervisor::Config::default());
        let process = supervisor.spawn(request).await.unwrap();
        let (link, mut rx) = ::devtools::connect_tcp(port, Duration::from_secs(30))
            .await
            .expect("the debugger reaches its program over loopback");
        let mut seq = 0;
        let mut ask = |command: &str, arguments: Value| {
            seq += 1;
            json!({"seq": seq, "type": "request", "command": command, "arguments": arguments})
                .to_string()
        };
        link.send(&ask("initialize", json!({"adapterID": "python", "clientID": "test", "linesStartAt1": true, "columnsStartAt1": true, "pathFormat": "path"}))).await.unwrap();
        until(&mut rx, 30, "initialize", |m| {
            m["command"] == "initialize" && m["type"] == "response"
        })
        .await;
        link.send(&ask("attach", json!({"justMyCode": true})))
            .await
            .unwrap();
        until(&mut rx, 30, "the initialized event", |m| {
            m["event"] == "initialized"
        })
        .await;
        link.send(&ask("configurationDone", json!({})))
            .await
            .unwrap();
        until(&mut rx, 30, "configurationDone", |m| {
            m["command"] == "configurationDone" && m["type"] == "response"
        })
        .await;
        let mut printed = String::new();
        loop {
            let m = until(&mut rx, 60, "the program's output", |m| {
                m["event"] == "output" || m["event"] == "terminated"
            })
            .await;
            if m["event"] == "terminated" {
                break;
            }
            printed.push_str(m["body"]["output"].as_str().unwrap_or(""));
        }
        let _ = supervisor.wait(&process).await;
        let (replay, _) = supervisor.subscribe(&process).unwrap();
        let own: String = replay
            .iter()
            .map(|c| String::from_utf8_lossy(&c.data).into_owned())
            .collect();
        printed.push_str(&own);
        let line = printed
            .lines()
            .find_map(|l| l.trim().strip_prefix("RESULT "))
            .unwrap_or_else(|| panic!("no result in {printed:?}"));
        let out: Value = serde_json::from_str(line).unwrap();
        assert_eq!(out["write_project"], "allowed", "{out}");
        assert!(
            out["write_home"] != "allowed" && out["network"] != "allowed",
            "{out}"
        );
        assert!(s.root.join("made.txt").is_file() && !outside.path().join("new.txt").exists());
        let _ = supervisor.stop_within(&process, Duration::from_secs(2));
    }
}
