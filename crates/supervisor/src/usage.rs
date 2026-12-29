//! CPU and memory of each running process and its children.

use std::collections::HashMap;

use sysinfo::{Pid, ProcessesToUpdate, System};

use crate::supervisor::Inner;
use crate::types::{ProcessState, ResourceUsage};

pub(crate) fn sample(inner: &Inner, system: &mut System) {
    let entries: Vec<_> = inner.entries.read().unwrap().values().cloned().collect();
    let running: Vec<_> = entries
        .iter()
        .filter(|e| {
            let info = e.info.lock().unwrap();
            matches!(info.state, ProcessState::Running | ProcessState::Stopping)
                && info.pid.is_some()
        })
        .collect();
    if running.is_empty() {
        return;
    }
    system.refresh_processes(ProcessesToUpdate::All, true);
    let mut children: HashMap<Pid, Vec<Pid>> = HashMap::new();
    for (pid, process) in system.processes() {
        if let Some(parent) = process.parent() {
            children.entry(parent).or_default().push(*pid);
        }
    }
    for entry in running {
        let Some(root) = entry.info.lock().unwrap().pid else {
            continue;
        };
        let mut usage = ResourceUsage::default();
        let mut stack = vec![Pid::from_u32(root)];
        while let Some(pid) = stack.pop() {
            if let Some(process) = system.process(pid) {
                usage.cpu_percent += process.cpu_usage();
                usage.memory_bytes += process.memory() as f64;
                usage.process_count += 1;
            }
            if let Some(kids) = children.get(&pid) {
                stack.extend(kids.iter().copied());
            }
        }
        entry.info.lock().unwrap().usage = Some(usage);
    }
}
