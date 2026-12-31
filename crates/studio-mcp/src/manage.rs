//! The server's state and the commands the app gives it (`mcp_*`): on or off, the token, the questions waiting, what was
//! allowed for good, who is connected and what was asked.

use std::collections::{HashMap, HashSet, VecDeque};
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, MutexGuard};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::Deserialize;
use serde_json::{json, Value};
use studio_host::deps::studio_core::AppError;
use studio_host::App;
use tokio::sync::{oneshot, Notify};

use crate::approvals::{summarise, Decision, Pending, Waiting};
use crate::config::{self, Config, DEFAULT_PORT};

/// How long an agent's call waits for the person.
pub const ANSWER_WAIT: Duration = Duration::from_secs(120);
const LOG_KEPT: usize = 50;
/// A client that asked within this time counts as connected.
const CONNECTED: Duration = Duration::from_secs(90);

pub(crate) struct Session {
    pub client: String,
    pub last_seen: i64,
}

#[derive(Clone)]
struct Entry {
    at: i64,
    tool: String,
    project: Option<String>,
    client: String,
    outcome: &'static str,
}

struct Running {
    port: u16,
    stop: Arc<Notify>,
}

#[derive(Default)]
struct State {
    config: Config,
    running: Option<Running>,
    next: u64,
    waiting: HashMap<u64, Waiting>,
    session_allowed: HashSet<(String, String)>,
    sessions: HashMap<String, Session>,
    log: VecDeque<Entry>,
    /// Why the server could not start, if it could not.
    problem: Option<String>,
}

struct Inner {
    app: App,
    dir: PathBuf,
    wait: Duration,
    state: Mutex<State>,
}

/// The server of one app. Cheap to clone; clones are the same server.
#[derive(Clone)]
pub struct Mcp {
    inner: Arc<Inner>,
}

pub(crate) fn now() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

impl Mcp {
    /// `dir` is the app's own folder (where `mcp.json` lives). The server does not run until it is started.
    pub fn new(app: App, dir: &Path) -> Mcp {
        Mcp::with_wait(app, dir, ANSWER_WAIT)
    }

    pub fn with_wait(app: App, dir: &Path, wait: Duration) -> Mcp {
        let state = State {
            config: Config::load(dir),
            ..State::default()
        };
        Mcp {
            inner: Arc::new(Inner {
                app,
                dir: dir.to_path_buf(),
                wait,
                state: Mutex::new(state),
            }),
        }
    }

    pub(crate) fn app(&self) -> &App {
        &self.inner.app
    }

    fn lock(&self) -> MutexGuard<'_, State> {
        self.inner.state.lock().unwrap_or_else(|e| e.into_inner())
    }

    fn changed(&self) {
        let _ = self.inner.app.emit("mcp://changed", self.status());
    }

    fn save(&self, state: &State) {
        if let Err(error) = state.config.save(&self.inner.dir) {
            tracing::warn!(%error, "cannot save the MCP settings");
        }
    }

    /// Starts the server when the person left it on.
    pub async fn start_if_enabled(&self) {
        let enabled = self.lock().config.enabled;
        if enabled {
            let _ = self.start().await;
        }
    }

    pub async fn start(&self) -> Result<u16, AppError> {
        if let Some(running) = &self.lock().running {
            return Ok(running.port);
        }
        let wanted = {
            let mut state = self.lock();
            if state.config.token.is_empty() {
                state.config.token = config::new_token();
            }
            if state.config.port == 0 {
                state.config.port = DEFAULT_PORT;
            }
            state.config.port
        };
        let listener = match tokio::net::TcpListener::bind(("127.0.0.1", wanted)).await {
            Ok(l) => l,
            Err(_) => tokio::net::TcpListener::bind(("127.0.0.1", 0))
                .await
                .map_err(|e| {
                    let message = format!("The server cannot listen on this computer: {e}");
                    self.lock().problem = Some(message.clone());
                    AppError::invalid(message)
                })?,
        };
        let port = listener.local_addr().map(|a| a.port()).unwrap_or(wanted);
        let stop = Arc::new(Notify::new());
        {
            let mut state = self.lock();
            state.config.enabled = true;
            state.config.port = port;
            state.problem = None;
            state.running = Some(Running {
                port,
                stop: stop.clone(),
            });
            self.save(&state);
        }
        tokio::spawn(crate::http::serve(self.clone(), listener, stop));
        self.changed();
        Ok(port)
    }

    /// Stops listening and drops what was waiting for an answer.
    pub async fn stop(&self) {
        self.shut(false);
    }

    /// Ends the server with the app, leaving it switched on for the next start.
    pub async fn shutdown(&self) {
        self.shut(true);
    }

    fn shut(&self, keep_enabled: bool) {
        let mut state = self.lock();
        if let Some(running) = state.running.take() {
            running.stop.notify_waiters();
            running.stop.notify_one();
        }
        for (_, waiting) in state.waiting.drain() {
            let _ = waiting.answer.send(Decision::Deny);
        }
        state.sessions.clear();
        if !keep_enabled {
            state.config.enabled = false;
            self.save(&state);
        }
        drop(state);
        if !keep_enabled {
            self.changed();
        }
    }

    pub fn token(&self) -> String {
        self.lock().config.token.clone()
    }

    pub fn port(&self) -> Option<u16> {
        self.lock().running.as_ref().map(|r| r.port)
    }

    /// What the Agents page shows.
    pub fn status(&self) -> Value {
        let state = self.lock();
        let now = now();
        let clients: Vec<Value> = state
            .sessions
            .values()
            .filter(|s| now - s.last_seen < CONNECTED.as_millis() as i64)
            .map(|s| json!({"name": s.client, "lastSeen": s.last_seen}))
            .collect();
        let always: Vec<Value> = state
            .config
            .always
            .iter()
            .flat_map(|(project, tools)| {
                tools
                    .iter()
                    .map(move |tool| json!({"project": project, "tool": tool}))
            })
            .collect();
        let pending: Vec<&Pending> = state.waiting.values().map(|w| &w.pending).collect();
        let log: Vec<Value> = state
            .log
            .iter()
            .rev()
            .map(|e| {
                json!({"at": e.at, "tool": e.tool, "project": e.project,
                       "client": e.client, "outcome": e.outcome})
            })
            .collect();
        json!({
            "enabled": state.running.is_some(),
            "port": state.running.as_ref().map(|r| r.port).unwrap_or(state.config.port),
            "url": state.running.as_ref().map(|r| format!("http://127.0.0.1:{}/mcp", r.port)),
            "token": state.config.token,
            "dataDir": self.inner.dir.display().to_string(),
            "problem": state.problem,
            "clients": clients,
            "pending": pending,
            "always": always,
            "log": log,
        })
    }

    pub fn rotate_token(&self) -> Value {
        {
            let mut state = self.lock();
            state.config.token = config::new_token();
            // What was connected had the old token and will be refused.
            state.sessions.clear();
            self.save(&state);
        }
        self.changed();
        self.status()
    }

    pub fn answer(&self, id: u64, decision: Decision) -> Result<(), AppError> {
        let mut state = self.lock();
        let waiting = state
            .waiting
            .remove(&id)
            .ok_or_else(|| AppError::not_found("That question has already been answered."))?;
        if let Some(project) = &waiting.pending.project {
            let key = (project.clone(), waiting.pending.tool.clone());
            match decision {
                Decision::Session => {
                    state.session_allowed.insert(key);
                }
                Decision::Always => {
                    state.config.always.entry(key.0).or_default().insert(key.1);
                    self.save(&state);
                }
                _ => {}
            }
        }
        let _ = waiting.answer.send(decision);
        drop(state);
        self.changed();
        Ok(())
    }

    pub fn revoke(&self, project: &str, tool: &str) {
        {
            let mut state = self.lock();
            if let Some(tools) = state.config.always.get_mut(project) {
                tools.remove(tool);
                if tools.is_empty() {
                    state.config.always.remove(project);
                }
            }
            state
                .session_allowed
                .remove(&(project.to_string(), tool.to_string()));
            self.save(&state);
        }
        self.changed();
    }

    /// The commands the app gives the server. `None` when the name is not one of them.
    pub async fn command(&self, name: &str, args: Value) -> Option<Result<Value, AppError>> {
        #[derive(Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct Set {
            enabled: bool,
        }
        #[derive(Deserialize)]
        struct Answer {
            id: u64,
            decision: Decision,
        }
        #[derive(Deserialize)]
        struct Revoke {
            project: String,
            tool: String,
        }
        let bad =
            |e: serde_json::Error| AppError::invalid(format!("The request is not valid: {e}"));
        Some(match name {
            "mcp_status" => Ok(self.status()),
            "mcp_set" => match serde_json::from_value::<Set>(args) {
                Err(e) => Err(bad(e)),
                Ok(set) => {
                    if set.enabled {
                        self.start().await.map(|_| self.status())
                    } else {
                        self.stop().await;
                        Ok(self.status())
                    }
                }
            },
            "mcp_token_rotate" => Ok(self.rotate_token()),
            "mcp_answer" => serde_json::from_value::<Answer>(args)
                .map_err(bad)
                .and_then(|a| self.answer(a.id, a.decision))
                .map(|_| self.status()),
            "mcp_revoke" => serde_json::from_value::<Revoke>(args)
                .map_err(bad)
                .map(|r| {
                    self.revoke(&r.project, &r.tool);
                    self.status()
                }),
            _ => return None,
        })
    }

    // ----- what the protocol layer uses -----

    pub(crate) fn token_matches(&self, given: &str) -> bool {
        let token = self.lock().config.token.clone();
        !token.is_empty() && config::same(&token, given)
    }

    pub(crate) fn new_session(&self, client: &str) -> String {
        let mut id = [0u8; 16];
        getrandom::fill(&mut id).expect("randomness");
        let id: String = id.iter().map(|b| format!("{b:02x}")).collect();
        self.lock().sessions.insert(
            id.clone(),
            Session {
                client: client.to_string(),
                last_seen: now(),
            },
        );
        self.changed();
        id
    }

    pub(crate) fn touch(&self, session: &str) -> Option<String> {
        let mut state = self.lock();
        let s = state.sessions.get_mut(session)?;
        s.last_seen = now();
        Some(s.client.clone())
    }

    pub(crate) fn end_session(&self, session: &str) {
        self.lock().sessions.remove(session);
        self.changed();
    }

    pub(crate) fn record(
        &self,
        tool: &str,
        project: &Option<String>,
        client: &str,
        outcome: &'static str,
    ) {
        {
            let mut state = self.lock();
            if state.log.len() == LOG_KEPT {
                state.log.pop_front();
            }
            state.log.push_back(Entry {
                at: now(),
                tool: tool.to_string(),
                project: project.clone(),
                client: client.to_string(),
                outcome,
            });
        }
        self.changed();
    }

    /// Whether an acting call may go ahead: allowed before, or the person says so now.
    pub(crate) async fn ask(
        &self,
        tool: &str,
        project: &Option<String>,
        args: &Value,
        client: &str,
    ) -> bool {
        let receiver = {
            let mut state = self.lock();
            if let Some(project) = project {
                let key = (project.clone(), tool.to_string());
                let always = state
                    .config
                    .always
                    .get(project)
                    .is_some_and(|t| t.contains(tool));
                if always || state.session_allowed.contains(&key) {
                    return true;
                }
            }
            state.next += 1;
            let id = state.next;
            let (answer, receiver) = oneshot::channel();
            let pending = Pending {
                id,
                tool: tool.to_string(),
                project: project.clone(),
                summary: summarise(args),
                client: client.to_string(),
                created_at: now(),
            };
            let _ = self.inner.app.emit("mcp://approval", &pending);
            state.waiting.insert(id, Waiting { pending, answer });
            (id, receiver)
        };
        self.changed();
        let (id, receiver) = receiver;
        let decision = tokio::time::timeout(self.inner.wait, receiver).await;
        match decision {
            Ok(Ok(Decision::Deny)) | Ok(Err(_)) => false,
            Ok(Ok(_)) => true,
            Err(_) => {
                // Nobody answered: the question goes away.
                self.lock().waiting.remove(&id);
                self.changed();
                false
            }
        }
    }
}
