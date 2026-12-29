//! What the machine and this project's processes are using, for the Resources tab.

use std::path::Path;
use std::sync::{Arc, Mutex};

use monitor::{Monitor, Snapshot};
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;

use crate::App;

type Reply<T> = Result<T, AppError>;

/// One monitor for the whole app: CPU use is measured between two readings, so it must live between calls.
#[derive(Default)]
pub struct ResourceState {
    monitor: Mutex<Option<Monitor>>,
}

pub type SharedResources = Arc<ResourceState>;

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ProcessUse {
    pub process_id: String,
    /// What it is, in words: its type and the first words of its command.
    pub label: String,
    pub pid: u32,
    pub cpu_percent: f32,
    #[ts(type = "number")]
    pub memory_bytes: u64,
    /// With the programs it started (a training's helper processes).
    pub processes: u32,
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct ResourceReport {
    pub machine: Snapshot,
    pub processes: Vec<ProcessUse>,
}

fn label(info: &supervisor::ProcessInfo) -> String {
    let program = Path::new(&info.command)
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| info.command.clone());
    format!("{:?} · {program}", info.process_type)
}

/// A reading of the machine and of this project's running processes (with their children).
pub async fn resource_snapshot(app: &App, project_id: String) -> Reply<ResourceReport> {
    let state = app.state();
    let project = state.core.projects.get(&project_id).await?;
    let running: Vec<_> = state
        .supervisor
        .list()
        .into_iter()
        .filter(|p| p.owner_project_id.as_deref() == Some(project_id.as_str()))
        .filter(|p| !p.state.is_terminal())
        .filter(|p| p.pid.is_some())
        .collect();
    let pids: Vec<u32> = running.iter().filter_map(|p| p.pid).collect();
    let root = project.root_path.clone();
    // A reading talks to the operating system (and may run nvidia-smi): off the async threads.
    let machine_state = state.resources.clone();
    let (machine, trees) = tokio::task::spawn_blocking(move || {
        let mut guard = machine_state.monitor.lock().expect("monitor lock");
        let monitor = guard.get_or_insert_with(Monitor::new);
        let mut snap = monitor.sample(&pids, Some(Path::new(&root)));
        let trees = std::mem::take(&mut snap.trees);
        (snap, trees)
    })
    .await
    .map_err(|e| {
        AppError::new(ErrorCode::Internal, "The resource reading failed.").with_details(e)
    })?;
    let processes = running
        .iter()
        .filter_map(|info| {
            let tree = trees.iter().find(|t| Some(t.pid) == info.pid)?;
            Some(ProcessUse {
                process_id: info.id.to_string(),
                label: label(info),
                pid: tree.pid,
                cpu_percent: tree.cpu_percent,
                memory_bytes: tree.memory_bytes,
                processes: tree.processes,
            })
        })
        .collect();
    Ok(ResourceReport { machine, processes })
}
