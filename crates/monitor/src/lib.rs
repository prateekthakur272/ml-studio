//! Resource usage of the machine and of chosen process trees.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;

use serde::Serialize;
use sysinfo::{Disks, Pid, ProcessesToUpdate, System, MINIMUM_CPU_UPDATE_INTERVAL};
use ts_rs::TS;

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct DiskUse {
    pub mount: String,
    #[ts(type = "number")]
    pub total_bytes: u64,
    #[ts(type = "number")]
    pub free_bytes: u64,
}

/// A process and everything it started.
#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TreeUse {
    pub pid: u32,
    /// 100 is one fully used core.
    pub cpu_percent: f32,
    #[ts(type = "number")]
    pub memory_bytes: u64,
    pub processes: u32,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct GpuUse {
    pub name: String,
    pub utilization_percent: f32,
    #[ts(type = "number")]
    pub memory_used_bytes: u64,
    #[ts(type = "number")]
    pub memory_total_bytes: u64,
}

#[derive(Debug, Clone, Serialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Snapshot {
    /// 0 to 100, over all cores.
    pub cpu_percent: f32,
    pub cpu_count: u32,
    #[ts(type = "number")]
    pub memory_used_bytes: u64,
    #[ts(type = "number")]
    pub memory_total_bytes: u64,
    /// The disk the given path is on, when it could be found.
    pub disk: Option<DiskUse>,
    pub trees: Vec<TreeUse>,
    pub gpus: Vec<GpuUse>,
    /// Why there are no GPU numbers, in words for the person.
    pub gpu_note: Option<String>,
}

pub struct Monitor {
    system: System,
    disks: Disks,
}

impl Default for Monitor {
    fn default() -> Self {
        Self::new()
    }
}

impl Monitor {
    pub fn new() -> Self {
        let mut system = System::new();
        // CPU use is a difference between two readings: take the first one now.
        system.refresh_cpu_usage();
        system.refresh_memory();
        Self {
            system,
            disks: Disks::new_with_refreshed_list(),
        }
    }

    /// One reading. `roots` are the processes whose trees to report; `disk_path` picks the disk.
    /// Call it about once a second: the CPU numbers cover the time since the last call.
    pub fn sample(&mut self, roots: &[u32], disk_path: Option<&Path>) -> Snapshot {
        self.system.refresh_cpu_usage();
        self.system.refresh_memory();
        self.system.refresh_processes(ProcessesToUpdate::All, true);
        self.disks.refresh(true);
        let (gpus, gpu_note) = read_gpus();
        Snapshot {
            cpu_percent: self.system.global_cpu_usage(),
            cpu_count: self.system.cpus().len() as u32,
            memory_used_bytes: self.system.used_memory(),
            memory_total_bytes: self.system.total_memory(),
            disk: disk_path.and_then(|p| self.disk_of(p)),
            trees: roots.iter().filter_map(|&pid| self.tree(pid)).collect(),
            gpus,
            gpu_note,
        }
    }

    fn disk_of(&self, path: &Path) -> Option<DiskUse> {
        let path = path.canonicalize().unwrap_or_else(|_| path.to_path_buf());
        // Windows spells a canonical path `\\?\D:\x`, which no mount point is a prefix of.
        let plain = path
            .to_string_lossy()
            .trim_start_matches(r"\\?\")
            .to_string();
        let path = PathBuf::from(plain);
        // The disk whose mount point is the longest prefix of the path.
        self.disks
            .list()
            .iter()
            .filter(|d| path.starts_with(d.mount_point()))
            .max_by_key(|d| d.mount_point().as_os_str().len())
            .map(|d| DiskUse {
                mount: d.mount_point().display().to_string(),
                total_bytes: d.total_space(),
                free_bytes: d.available_space(),
            })
    }

    fn tree(&self, root: u32) -> Option<TreeUse> {
        let processes = self.system.processes();
        processes.get(&Pid::from_u32(root))?;
        let mut children: HashMap<Pid, Vec<Pid>> = HashMap::new();
        for (pid, process) in processes {
            if let Some(parent) = process.parent() {
                children.entry(parent).or_default().push(*pid);
            }
        }
        let mut seen = HashSet::new();
        let mut stack = vec![Pid::from_u32(root)];
        let (mut cpu, mut memory) = (0.0_f32, 0_u64);
        while let Some(pid) = stack.pop() {
            if !seen.insert(pid) {
                continue;
            }
            if let Some(process) = processes.get(&pid) {
                cpu += process.cpu_usage();
                memory += process.memory();
            }
            stack.extend(children.get(&pid).into_iter().flatten().copied());
        }
        Some(TreeUse {
            pid: root,
            cpu_percent: cpu,
            memory_bytes: memory,
            processes: seen.len() as u32,
        })
    }
}

/// Time a reading is worth waiting for before the first call's CPU number means something.
pub const FIRST_READING_WAIT: Duration = MINIMUM_CPU_UPDATE_INTERVAL;

const GPU_QUERY: &str = "name,utilization.gpu,memory.used,memory.total";

fn read_gpus() -> (Vec<GpuUse>, Option<String>) {
    let output = Command::new("nvidia-smi")
        .args([
            &format!("--query-gpu={GPU_QUERY}"),
            "--format=csv,noheader,nounits",
        ])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();
    match output {
        Ok(out) if out.status.success() => {
            let gpus = parse_nvidia_smi(&String::from_utf8_lossy(&out.stdout));
            if gpus.is_empty() {
                (gpus, Some("nvidia-smi reported no GPU.".into()))
            } else {
                (gpus, None)
            }
        }
        Ok(_) => (vec![], Some("nvidia-smi failed (no NVIDIA driver loaded?).".into())),
        Err(_) => (
            vec![],
            Some("GPU use is measured only for NVIDIA (nvidia-smi); it was not found on this machine.".into()),
        ),
    }
}

/// `nvidia-smi --query-gpu=name,utilization.gpu,memory.used,memory.total --format=csv,noheader,nounits`:
/// one line per GPU, memory in MiB.
pub fn parse_nvidia_smi(text: &str) -> Vec<GpuUse> {
    text.lines()
        .filter_map(|line| {
            let parts: Vec<&str> = line.split(',').map(str::trim).collect();
            let [name, util, used, total] = parts.as_slice() else {
                return None;
            };
            let mib = |s: &str| s.parse::<f64>().ok().map(|v| (v * 1024.0 * 1024.0) as u64);
            Some(GpuUse {
                name: (*name).to_string(),
                utilization_percent: util.parse().ok()?,
                memory_used_bytes: mib(used)?,
                memory_total_bytes: mib(total)?,
            })
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nvidia_smi_lines_are_read_and_odd_ones_skipped() {
        let text = "NVIDIA GeForce RTX 4090, 37, 2048, 24564\nsomething odd\nTesla T4, [N/A], 0, 15360\nTesla T4, 5, 10, 15360\n";
        let gpus = parse_nvidia_smi(text);
        assert_eq!(gpus.len(), 2);
        assert_eq!(gpus[0].name, "NVIDIA GeForce RTX 4090");
        assert_eq!(gpus[0].utilization_percent, 37.0);
        assert_eq!(gpus[0].memory_used_bytes, 2048 * 1024 * 1024);
        assert_eq!(gpus[1].memory_total_bytes, 15360 * 1024 * 1024);
    }

    #[test]
    fn the_machine_is_measured() {
        let mut monitor = Monitor::new();
        std::thread::sleep(FIRST_READING_WAIT);
        let snap = monitor.sample(&[], Some(&std::env::temp_dir()));
        assert!(snap.cpu_count >= 1);
        assert!(snap.memory_total_bytes > 0 && snap.memory_used_bytes <= snap.memory_total_bytes);
        assert!((0.0..=100.0).contains(&snap.cpu_percent));
        let disk = snap.disk.expect("the temp folder is on a disk");
        assert!(disk.total_bytes >= disk.free_bytes && disk.total_bytes > 0);
    }

    #[test]
    fn a_process_tree_counts_the_children_and_a_gone_process_is_absent() {
        // `sh` runs a child sleep: the tree has at least two processes and some memory.
        let mut parent = Command::new("sh")
            .args(["-c", "sleep 5 & wait"])
            .spawn()
            .unwrap();
        std::thread::sleep(Duration::from_millis(400));
        let mut monitor = Monitor::new();
        std::thread::sleep(FIRST_READING_WAIT);
        let snap = monitor.sample(&[parent.id(), 4_000_000], None);
        let _ = parent.kill();
        let _ = parent.wait();
        assert_eq!(snap.trees.len(), 1, "only the live process is reported");
        assert!(snap.trees[0].processes >= 2, "{:?}", snap.trees[0]);
        assert!(snap.trees[0].memory_bytes > 0);
    }
}
