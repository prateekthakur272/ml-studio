//! Terminals and the process list: thin commands over the supervisor. The UI
//! never names a program: a terminal is always the user's shell, started in the
//! project folder.

use base64::Engine;
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use supervisor::{Io, ProcessInfo, ProcessType, SpawnRequest, SupervisorError};
use tokio::sync::broadcast::error::RecvError;
use ts_rs::TS;

use crate::{App, AppState, Channel};

type Reply<T> = Result<T, AppError>;

/// What a terminal's channel carries.
#[derive(Clone, Serialize, TS)]
#[serde(tag = "kind", rename_all = "camelCase")]
#[ts(export)]
pub enum TerminalEvent {
    /// Output, base64 (it may not be valid UTF-8 at chunk edges).
    Data {
        seq: f64,
        data: String,
    },
    /// Output was skipped because the reader fell behind.
    Skipped {
        chunks: f64,
    },
    Exit {
        code: Option<i32>,
    },
}

fn map(error: SupervisorError) -> AppError {
    let code = match &error {
        SupervisorError::NotFound(_) => ErrorCode::NotFound,
        SupervisorError::Invalid(_) => ErrorCode::InvalidRequest,
        _ => ErrorCode::Internal,
    };
    AppError::new(code, error.to_string())
}

/// The shell a person would get: their login shell where there is one.
fn default_shell() -> (String, Vec<String>) {
    #[cfg(windows)]
    {
        ("powershell.exe".into(), vec!["-NoLogo".into()])
    }
    #[cfg(not(windows))]
    {
        let shell = std::env::var("SHELL")
            .ok()
            .filter(|s| std::path::Path::new(s).is_file());
        (shell.unwrap_or_else(|| "/bin/sh".into()), vec!["-l".into()])
    }
}

pub async fn open_terminal(
    app: &App,
    project_id: String,
    rows: u16,
    cols: u16,
    output: Channel<TerminalEvent>,
) -> Reply<String> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    let (shell, args) = default_shell();
    let mut request = SpawnRequest::new(ProcessType::Shell, shell)
        .args(args)
        .cwd(&project.root_path)
        .io(Io::Pty {
            rows: rows.clamp(2, 500),
            cols: cols.clamp(2, 1000),
        });
    request.project_id = Some(project_id);
    request.environment_profile = Some("login-shell".into());
    // A shell is the user's own: keep their whole login environment.
    request.inherit = std::env::vars().map(|(k, _)| k).collect();
    request.reap_children = false;
    let id = state.supervisor.spawn(request).await.map_err(map)?;
    attach(state, &id, output)?;
    Ok(id)
}

/// Sends a terminal's output (what it kept, then what follows) to a channel.
/// Closing the channel never stops the process.
pub async fn attach_terminal(app: &App, id: String, output: Channel<TerminalEvent>) -> Reply<()> {
    let state = app.state();
    attach(state, &id, output)
}

fn attach(state: &AppState, id: &str, output: Channel<TerminalEvent>) -> Reply<()> {
    let (replay, mut live) = state.supervisor.subscribe(id).map_err(map)?;
    let supervisor = state.supervisor.clone();
    let id = id.to_string();
    let engine = base64::engine::general_purpose::STANDARD;
    tokio::spawn(async move {
        let mut last = None;
        for chunk in replay {
            last = Some(chunk.seq);
            if output
                .send(TerminalEvent::Data {
                    seq: chunk.seq as f64,
                    data: engine.encode(&chunk.data),
                })
                .is_err()
            {
                return;
            }
        }
        loop {
            match live.recv().await {
                Ok(chunk) => {
                    // Already sent in the replay.
                    if last.is_some_and(|l| chunk.seq <= l) {
                        continue;
                    }
                    last = Some(chunk.seq);
                    if output
                        .send(TerminalEvent::Data {
                            seq: chunk.seq as f64,
                            data: engine.encode(&chunk.data),
                        })
                        .is_err()
                    {
                        return;
                    }
                }
                Err(RecvError::Lagged(n)) => {
                    if output
                        .send(TerminalEvent::Skipped { chunks: n as f64 })
                        .is_err()
                    {
                        return;
                    }
                }
                Err(RecvError::Closed) => break,
            }
            if supervisor
                .get(&id)
                .map(|i| i.state.is_terminal())
                .unwrap_or(true)
            {
                // Drain what is left, then report the end.
                while let Ok(chunk) = live.try_recv() {
                    if last.is_none_or(|l| chunk.seq > l) {
                        last = Some(chunk.seq);
                        let _ = output.send(TerminalEvent::Data {
                            seq: chunk.seq as f64,
                            data: engine.encode(&chunk.data),
                        });
                    }
                }
                break;
            }
        }
        let code = supervisor.wait(&id).await.ok().and_then(|i| i.exit_code);
        let _ = output.send(TerminalEvent::Exit { code });
    });
    Ok(())
}

pub async fn terminal_input(app: &App, id: String, data: String) -> Reply<()> {
    let state = app.state();
    if data.len() > 64 * 1024 {
        return Err(AppError::invalid("That is too much to send at once."));
    }
    state
        .supervisor
        .write_stdin(&id, data.as_bytes())
        .await
        .map_err(map)
}

pub async fn terminal_resize(app: &App, id: String, rows: u16, cols: u16) -> Reply<()> {
    let state = app.state();
    state
        .supervisor
        .resize(&id, rows.clamp(2, 500), cols.clamp(2, 1000))
        .map_err(map)
}

/// Processes of a project that the supervisor knows now.
pub fn list_processes(app: &App, project_id: String) -> Vec<ProcessInfo> {
    let state = app.state();
    state
        .supervisor
        .list()
        .into_iter()
        .filter(|p| p.owner_project_id.as_deref() == Some(project_id.as_str()))
        .collect()
}

pub async fn process_history(
    app: &App,
    project_id: String,
    limit: Option<u32>,
) -> Reply<Vec<ProcessInfo>> {
    let state = app.state();
    state
        .core
        .processes
        .history(&project_id, limit.unwrap_or(100))
        .await
}

pub async fn stop_process(app: &App, id: String) -> Reply<()> {
    let state = app.state();
    state.supervisor.stop(&id).map_err(map)
}

pub async fn kill_process(app: &App, id: String) -> Reply<()> {
    let state = app.state();
    state.supervisor.kill(&id).map_err(map)
}
