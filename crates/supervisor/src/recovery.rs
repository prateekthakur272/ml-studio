//! After a restart: what became of the processes the last run left behind.
//!
//! A row that was not finished is either still alive (the same process: its pid
//! and its OS start time both match) or gone. Alive ones are kept in the list
//! as UNKNOWN, can be stopped, and are noticed when they end; gone ones were
//! CRASHED with the host.

use std::sync::atomic::AtomicU8;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use tokio::sync::watch;

use crate::buffer::OutputBuffer;
use crate::group::Group;
use crate::store::ProcessStore;
use crate::supervisor::{now_millis, Entry, Input, Supervisor};
use crate::types::*;

#[derive(Debug, Clone, PartialEq)]
pub struct Reconciled {
    pub id: ProcessId,
    pub still_running: bool,
}

/// True when `info` still describes a live process.
pub fn is_same_process(info: &ProcessInfo) -> bool {
    let (Some(pid), Some(started)) = (info.pid, info.pid_started_at) else {
        return false;
    };
    let mut system = sysinfo::System::new();
    let pid = sysinfo::Pid::from_u32(pid);
    system.refresh_processes(sysinfo::ProcessesToUpdate::Some(&[pid]), true);
    system
        .process(pid)
        // A zombie has ended; it only waits to be collected.
        .map(|p| {
            p.status() != sysinfo::ProcessStatus::Zombie
                && (p.start_time() as f64 - started).abs() <= 2.0
        })
        .unwrap_or(false)
}

pub async fn reconcile(supervisor: &Supervisor, store: &dyn ProcessStore) -> Vec<Reconciled> {
    let mut result = Vec::new();
    for mut info in store.load_unfinished().await {
        let alive = is_same_process(&info);
        let entry = Arc::new(Entry {
            info: Mutex::new(info.clone()),
            output: Arc::new(OutputBuffer::new(0)),
            input: Input::None,
            stop: AtomicU8::new(0),
            group: Mutex::new(info.pid.filter(|_| alive).map(Group::of)),
            finished: watch::channel(!alive).0,
            grace: Duration::from_secs(5),
            log: None,
        });
        let row = if alive {
            entry.transition(ProcessState::Unknown, |i| {
                i.exit_reason = Some(ExitReason::HostRestarted)
            })
        } else {
            // Its state was running or stopping; the table allows the move to
            // Unknown, and from there to Crashed.
            entry.transition(ProcessState::Unknown, |_| {});
            entry.transition(ProcessState::Crashed, |i| {
                i.exit_reason = Some(ExitReason::HostRestarted);
                i.exited_at = Some(now_millis());
            })
        };
        info = entry.info.lock().unwrap().clone();
        if let Some(row) = row {
            supervisor.publish(row);
        }
        supervisor
            .inner
            .entries
            .write()
            .unwrap()
            .insert(info.id.clone(), entry.clone());
        if alive {
            watch_orphan(supervisor.clone(), entry);
        }
        result.push(Reconciled {
            id: info.id,
            still_running: alive,
        });
    }
    result
}

/// Notices when an adopted process ends.
fn watch_orphan(supervisor: Supervisor, entry: Arc<Entry>) {
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(Duration::from_millis(300)).await;
            let info = entry.info.lock().unwrap().clone();
            if is_same_process(&info) {
                continue;
            }
            let requested = entry.stop.load(std::sync::atomic::Ordering::SeqCst) != 0;
            let next = if requested {
                ProcessState::Cancelled
            } else {
                ProcessState::Crashed
            };
            if let Some(row) = entry.transition(next, |i| {
                i.exit_reason = Some(if requested {
                    ExitReason::Requested
                } else {
                    ExitReason::HostRestarted
                });
                i.exited_at = Some(now_millis());
            }) {
                supervisor.publish(row);
            }
            let _ = entry.finished.send_replace(true);
            return;
        }
    });
}
