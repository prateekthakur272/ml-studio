//! Keeping workers: one process per (role, project) for the shared services, one per (project, key) for
//! the per-model ones (inference), with the rules the old Go binder had (D-043):
//! a limit, least-recently-used eviction of idle ones (a busy one is never evicted), an idle reaper, and
//! restarts with a back-off that stops after repeated crashes.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use serde::Serialize;
use supervisor::Supervisor;
use tokio::sync::Mutex as AsyncMutex;
use ts_rs::TS;

use crate::error::{Result, WorkerError};
use crate::launch::{launch, Role, Worker, WorkerSpec};

#[derive(Debug, Clone)]
pub struct PoolConfig {
    /// Time without a call after which an idle worker is stopped.
    pub idle: HashMap<Role, Duration>,
    /// How many workers a per-key role may have at once.
    pub max_keyed: HashMap<Role, usize>,
    pub backoff: Vec<Duration>,
    pub max_crashes: usize,
    pub crash_window: Duration,
}

impl Default for PoolConfig {
    fn default() -> Self {
        let hour = Duration::from_secs(3600);
        Self {
            idle: HashMap::from([
                (Role::Manager, 10 * Duration::from_secs(60)),
                (Role::Inspector, 10 * Duration::from_secs(60)),
                (Role::Datasets, 10 * Duration::from_secs(60)),
                (Role::Tables, 10 * Duration::from_secs(60)),
                (Role::Camera, 10 * Duration::from_secs(60)),
                (Role::Inference, 10 * Duration::from_secs(60)),
                // A task keeps running with no one watching.
                (Role::Tasks, 4 * hour),
            ]),
            max_keyed: HashMap::from([(Role::Inference, 3)]),
            backoff: vec![
                Duration::ZERO,
                Duration::from_secs(1),
                Duration::from_secs(5),
            ],
            max_crashes: 3,
            crash_window: Duration::from_secs(60),
        }
    }
}

impl Role {
    pub fn per_key(self) -> bool {
        matches!(self, Role::Inference)
    }
}

type Key = (Role, String, Option<String>);

struct Slot {
    /// Starting is done once, by whoever gets here first; the others wait on the lock.
    worker: AsyncMutex<Option<Arc<Worker>>>,
    active: Mutex<usize>,
    last_used: Mutex<Instant>,
    crashes: Mutex<Vec<Instant>>,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct WorkerStatus {
    pub role: Role,
    pub project_id: String,
    pub key: Option<String>,
    pub process_id: Option<String>,
    pub running: bool,
    pub active_calls: u32,
    /// `confined (sandbox-exec)`, or why the service is not confined.
    pub sandbox: String,
}

/// A worker in use. While it exists the worker is never evicted or reaped.
pub struct Lease {
    pub worker: Arc<Worker>,
    slot: Arc<Slot>,
}

impl Drop for Lease {
    fn drop(&mut self) {
        *self.slot.active.lock().unwrap() -= 1;
        *self.slot.last_used.lock().unwrap() = Instant::now();
    }
}

#[derive(Clone)]
pub struct WorkerPool {
    supervisor: Supervisor,
    config: Arc<PoolConfig>,
    slots: Arc<Mutex<HashMap<Key, Arc<Slot>>>>,
    closed: Arc<Mutex<bool>>,
}

impl WorkerPool {
    pub fn new(supervisor: Supervisor, config: PoolConfig) -> Self {
        let pool = Self {
            supervisor,
            config: Arc::new(config),
            slots: Arc::new(Mutex::new(HashMap::new())),
            closed: Arc::new(Mutex::new(false)),
        };
        pool.start_reaper();
        pool
    }

    /// The worker for `spec` (and `key`, for per-key roles: a model path, a notebook path), started if needed.
    pub async fn get(&self, spec: &WorkerSpec, key: Option<&str>) -> Result<Lease> {
        if *self.closed.lock().unwrap() {
            return Err(WorkerError::Closed);
        }
        if spec.role.per_key() != key.is_some() {
            return Err(WorkerError::Invalid(format!(
                "{} {} a key",
                spec.role.name(),
                if spec.role.per_key() {
                    "needs"
                } else {
                    "takes no"
                }
            )));
        }
        let id = (spec.role, spec.project_id.clone(), key.map(String::from));
        let (slot, evicted) = {
            let mut slots = self.slots.lock().unwrap();
            let mut evicted = None;
            let slot = match slots.get(&id) {
                Some(slot) => slot.clone(),
                None => {
                    if let Some(max) = self
                        .config
                        .max_keyed
                        .get(&spec.role)
                        .filter(|_| spec.role.per_key())
                    {
                        let same: Vec<Key> =
                            slots.keys().filter(|k| k.0 == spec.role).cloned().collect();
                        if same.len() >= *max {
                            // Least recently used among the ones nobody is using.
                            let victim = same
                                .iter()
                                .filter(|k| *slots[*k].active.lock().unwrap() == 0)
                                .min_by_key(|k| *slots[*k].last_used.lock().unwrap())
                                .cloned();
                            match victim {
                                Some(k) => evicted = slots.remove(&k),
                                None => return Err(WorkerError::Busy(same.len())),
                            }
                        }
                    }
                    let slot = Arc::new(Slot {
                        worker: AsyncMutex::new(None),
                        active: Mutex::new(0),
                        last_used: Mutex::new(Instant::now()),
                        crashes: Mutex::new(vec![]),
                    });
                    slots.insert(id.clone(), slot.clone());
                    slot
                }
            };
            // Counted before starting, so it cannot be evicted or reaped while it comes up.
            *slot.active.lock().unwrap() += 1;
            (slot, evicted)
        };
        if let Some(old) = evicted {
            if let Some(worker) = old.worker.lock().await.take() {
                worker.stop();
            }
        }
        match self.ensure(&slot, spec).await {
            Ok(worker) => Ok(Lease { worker, slot }),
            Err(error) => {
                *slot.active.lock().unwrap() -= 1;
                Err(error)
            }
        }
    }

    async fn ensure(&self, slot: &Arc<Slot>, spec: &WorkerSpec) -> Result<Arc<Worker>> {
        let mut current = slot.worker.lock().await;
        if let Some(worker) = current.as_ref() {
            let wanted = spec
                .sandbox
                .as_ref()
                .map(sandbox::Policy::fingerprint)
                .unwrap_or_default();
            if worker.alive() && worker.policy_fingerprint == wanted {
                return Ok(worker.clone());
            }
            if worker.alive() {
                // The project's permissions changed since it started. If others are using it, it starts again
                // under the new ones when it is idle; if nobody is, it starts again now (not a crash).
                if *slot.active.lock().unwrap() > 1 {
                    return Err(WorkerError::PolicyChanged(format!(
                        "This project's permissions changed while its {} service was busy. Try again when it has finished.",
                        spec.role.name()
                    )));
                }
                worker.stop();
            } else {
                // It ended without being asked: that is a crash.
                slot.crashes.lock().unwrap().push(Instant::now());
            }
            *current = None;
        }
        let delay = {
            let mut crashes = slot.crashes.lock().unwrap();
            let now = Instant::now();
            crashes.retain(|t| now.duration_since(*t) < self.config.crash_window);
            if crashes.len() >= self.config.max_crashes {
                return Err(WorkerError::CrashLoop(format!(
                    "The {} service stopped {} times in a minute and is left alone. Try again in a moment.",
                    spec.role.name(),
                    crashes.len()
                )));
            }
            self.config
                .backoff
                .get(crashes.len().saturating_sub(1))
                .copied()
                .unwrap_or(Duration::ZERO)
        };
        if !delay.is_zero() && !slot.crashes.lock().unwrap().is_empty() {
            tokio::time::sleep(delay).await;
        }
        match launch(&self.supervisor, spec).await {
            Ok(worker) => {
                let worker = Arc::new(worker);
                *current = Some(worker.clone());
                Ok(worker)
            }
            Err(error) => {
                slot.crashes.lock().unwrap().push(Instant::now());
                Err(error)
            }
        }
    }

    /// The supervisor its workers run under, for a worker a caller starts and stops itself.
    pub fn supervisor(&self) -> &Supervisor {
        &self.supervisor
    }

    pub fn status(&self) -> Vec<WorkerStatus> {
        let slots = self.slots.lock().unwrap();
        let mut all: Vec<WorkerStatus> = slots
            .iter()
            .map(|(key, slot)| {
                let worker = slot.worker.try_lock().ok().and_then(|w| w.clone());
                WorkerStatus {
                    role: key.0,
                    project_id: key.1.clone(),
                    key: key.2.clone(),
                    process_id: worker.as_ref().map(|w| w.process_id.clone()),
                    running: worker.as_ref().is_some_and(|w| w.alive()),
                    active_calls: *slot.active.lock().unwrap() as u32,
                    sandbox: worker
                        .as_ref()
                        .map(|w| w.sandbox.clone())
                        .unwrap_or_default(),
                }
            })
            .collect();
        all.sort_by(|a, b| (a.role.name(), &a.key).cmp(&(b.role.name(), &b.key)));
        all
    }

    /// Stops a project's workers (its interpreter or packages changed, or it was closed).
    pub async fn stop_project(&self, project_id: &str) {
        let doomed: Vec<Arc<Slot>> = {
            let mut slots = self.slots.lock().unwrap();
            let keys: Vec<Key> = slots
                .keys()
                .filter(|k| k.1 == project_id)
                .cloned()
                .collect();
            keys.into_iter().filter_map(|k| slots.remove(&k)).collect()
        };
        for slot in doomed {
            if let Some(worker) = slot.worker.lock().await.take() {
                worker.stop();
            }
        }
    }

    /// Stops everything and refuses new work.
    pub async fn shutdown(&self) {
        *self.closed.lock().unwrap() = true;
        let all: Vec<Arc<Slot>> = self.slots.lock().unwrap().drain().map(|(_, s)| s).collect();
        for slot in all {
            if let Some(worker) = slot.worker.lock().await.take() {
                worker.stop();
            }
        }
    }

    fn start_reaper(&self) {
        let weak = Arc::downgrade(&self.slots);
        let config = self.config.clone();
        tokio::spawn(async move {
            let shortest = config
                .idle
                .values()
                .min()
                .copied()
                .unwrap_or(Duration::from_secs(60));
            let tick = (shortest / 4).clamp(Duration::from_millis(50), Duration::from_secs(30));
            loop {
                tokio::time::sleep(tick).await;
                let Some(slots) = weak.upgrade() else { return };
                let stale: Vec<(Key, Arc<Slot>)> = {
                    let mut map = slots.lock().unwrap();
                    let keys: Vec<Key> = map
                        .iter()
                        .filter(|(key, slot)| {
                            let limit = config.idle.get(&key.0).copied().unwrap_or(shortest);
                            *slot.active.lock().unwrap() == 0
                                && slot.last_used.lock().unwrap().elapsed() >= limit
                        })
                        .map(|(k, _)| k.clone())
                        .collect();
                    keys.into_iter()
                        .filter_map(|k| map.remove(&k).map(|s| (k, s)))
                        .collect()
                };
                for (key, slot) in stale {
                    tracing::info!(role = key.0.name(), "stopping an idle worker");
                    if let Some(worker) = slot.worker.lock().await.take() {
                        worker.stop();
                    }
                }
            }
        });
    }
}
