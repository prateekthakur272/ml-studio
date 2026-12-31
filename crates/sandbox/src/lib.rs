//! Confining a command. See the README.

use std::path::{Path, PathBuf};
use std::process::Command;

use serde::Serialize;
use sha2::{Digest, Sha256};

/// Set in the environment of a confined process: its children are already inside the sandbox (a second one
/// cannot be applied on macOS), so they inherit it.
pub const ENV_MARKER: &str = "MLSTUDIO_CONFINED";

#[derive(Debug, Clone, Default, Serialize, PartialEq, Eq)]
pub struct Policy {
    /// A private folder the process may write (its scratch space and the socket it listens on).
    pub work: PathBuf,
    /// More folders it may change.
    pub writable: Vec<PathBuf>,
    /// Folders and files it may read, besides the system's and its own.
    pub readable: Vec<PathBuf>,
    /// Places inside the writable folders that it may still not change.
    pub protected: Vec<PathBuf>,
    pub network: bool,
    /// Unix sockets to its parent, without the rest of the network.
    pub local_sockets: bool,
    /// Connections to this computer itself (127.0.0.1) and nothing else: what a debugger's listener needs. On Linux
    /// the sandbox has no such middle ground, so there it shares the network.
    pub loopback: bool,
    /// System services (needed by GPU and machine-learning runtimes).
    pub services: bool,
}

impl Policy {
    /// A hash of exactly this policy (paths as given, sorted): equal policies have equal fingerprints.
    pub fn fingerprint(&self) -> String {
        let mut sorted = self.clone();
        for list in [
            &mut sorted.writable,
            &mut sorted.readable,
            &mut sorted.protected,
        ] {
            list.sort();
            list.dedup();
        }
        Sha256::digest(
            serde_json::to_string(&sorted)
                .unwrap_or_default()
                .as_bytes(),
        )
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Wrapped {
    pub program: String,
    pub args: Vec<String>,
    pub confined: bool,
    /// Why it is not confined, or how it is.
    pub note: String,
}

fn resolve(path: &Path) -> Option<PathBuf> {
    path.canonicalize().ok()
}

fn existing(paths: &[PathBuf]) -> Vec<PathBuf> {
    let mut found: Vec<PathBuf> = paths.iter().filter_map(|p| resolve(p)).collect();
    found.sort();
    found.dedup();
    found
}

const MACOS_PROFILE: &str = r#"(version 1)
(allow default)
(deny appleevent-send)
(deny signal)
(allow signal (target same-sandbox))
(deny file-write*)
(allow file-write* (subpath (param "WORK")) (subpath "/dev")%WRITABLE%)
(deny file-read-data (subpath (param "HOME")) (subpath "/Volumes"))
"#;

/// The only places CoreML writes that it cannot be told to move: the model it builds before compiling it, and the
/// folder Apple's compiler works in. Both are in the user's temporary folder whatever TMPDIR says. Only these names
/// are opened, so the rest of that folder stays closed. The names before `NSIRD_` are the runtime's process names.
const MACOS_COREML: &str = r#"(allow file-write*
  (regex #"^/private/var/folders/[^/]+/[^/]+/T/onnxruntime-")
  (regex #"^/private/var/folders/[^/]+/[^/]+/T/TemporaryItems$")
  (regex #"^/private/var/folders/[^/]+/[^/]+/T/TemporaryItems/NSIRD_(python[0-9.]*|mlstudio-service)_"))
"#;

fn macos(program: &str, args: &[String], policy: &Policy, work: &Path) -> Wrapped {
    let writable = existing(&policy.writable);
    let readable = existing(&policy.readable);
    let protected = existing(&policy.protected);
    let home = std::env::var_os("HOME")
        .map(PathBuf::from)
        .and_then(|h| resolve(&h))
        .unwrap_or_default();
    let mut options = vec![
        "-D".to_string(),
        format!("WORK={}", work.display()),
        "-D".into(),
        format!("HOME={}", home.display()),
    ];
    let mut extra_write = String::new();
    for (n, path) in writable.iter().enumerate() {
        extra_write.push_str(&format!(" (subpath (param \"W{n}\"))"));
        options.extend(["-D".into(), format!("W{n}={}", path.display())]);
    }
    let mut profile = MACOS_PROFILE.replace("%WRITABLE%", &extra_write);
    if !policy.network {
        profile.push_str("(deny network*)\n");
        if policy.local_sockets {
            profile.push_str("(allow network* (local unix-socket) (remote unix-socket))\n");
        }
        if policy.loopback {
            // Separate rules, not one with two conditions: filters inside a rule are alternatives, and an
            // outgoing connection to anywhere has an unspecified local address that would match.
            profile.push_str("(allow network-bind (local ip \"localhost:*\"))\n");
            profile.push_str("(allow network-inbound (local ip \"localhost:*\"))\n");
            profile.push_str("(allow network-outbound (remote ip \"localhost:*\"))\n");
        }
    }
    if policy.services {
        profile.push_str(MACOS_COREML);
    } else {
        profile.push_str("(deny mach-lookup)\n");
    }
    profile.push_str("(allow file-read-data (subpath (param \"WORK\"))");
    for n in 0..writable.len() {
        profile.push_str(&format!(" (subpath (param \"W{n}\"))"));
    }
    for (n, path) in readable.iter().enumerate() {
        profile.push_str(&format!(" (subpath (param \"R{n}\"))"));
        options.extend(["-D".into(), format!("R{n}={}", path.display())]);
    }
    profile.push_str(")\n");
    // Last, so that it wins over every allowance above.
    for (n, path) in protected.iter().enumerate() {
        profile.push_str(&format!("(deny file-write* (subpath (param \"P{n}\")))\n"));
        options.extend(["-D".into(), format!("P{n}={}", path.display())]);
    }
    let mut all = vec!["-p".to_string(), profile];
    all.extend(options);
    all.push(program.to_string());
    all.extend(args.iter().cloned());
    Wrapped {
        program: "/usr/bin/sandbox-exec".into(),
        args: all,
        confined: true,
        note: "confined (sandbox-exec)".into(),
    }
}

fn linux(program: &str, args: &[String], policy: &Policy, work: &Path) -> Option<Wrapped> {
    let bwrap = which("bwrap")?;
    let mut base = vec![
        "--unshare-all".to_string(),
        "--die-with-parent".into(),
        "--ro-bind".into(),
        "/".into(),
        "/".into(),
    ];
    if policy.network || policy.loopback {
        base.insert(1, "--share-net".into());
    }
    // Some distributions forbid unprivileged namespaces: find out before relying on it.
    let mut probe = Command::new(&bwrap);
    probe.args(&base).arg("true");
    if !probe.output().map(|o| o.status.success()).unwrap_or(false) {
        return None;
    }
    let mut all = base;
    all.extend([
        "--dev".into(),
        "/dev".into(),
        "--proc".into(),
        "/proc".into(),
        "--tmpfs".into(),
        "/tmp".into(),
    ]);
    if let Some(home) = std::env::var_os("HOME")
        .map(PathBuf::from)
        .and_then(|h| resolve(&h))
    {
        all.extend(["--tmpfs".into(), home.display().to_string()]);
    }
    for path in existing(&policy.readable) {
        all.extend([
            "--ro-bind".into(),
            path.display().to_string(),
            path.display().to_string(),
        ]);
    }
    for path in existing(&policy.writable) {
        all.extend([
            "--bind".into(),
            path.display().to_string(),
            path.display().to_string(),
        ]);
    }
    for path in existing(&policy.protected) {
        all.extend([
            "--ro-bind".into(),
            path.display().to_string(),
            path.display().to_string(),
        ]);
    }
    all.extend([
        "--bind".into(),
        work.display().to_string(),
        work.display().to_string(),
        "--chdir".into(),
        work.display().to_string(),
    ]);
    all.push(program.to_string());
    all.extend(args.iter().cloned());
    Some(Wrapped {
        program: bwrap.display().to_string(),
        args: all,
        confined: true,
        note: "confined (bubblewrap)".into(),
    })
}

fn which(name: &str) -> Option<PathBuf> {
    std::env::var_os("PATH").and_then(|p| {
        std::env::split_paths(&p)
            .map(|d| d.join(name))
            .find(|f| f.is_file())
    })
}

/// The command to run instead of `program args`, so that it runs inside `policy`. Where no sandbox can be
/// made, the command comes back unchanged with `confined` false and the reason in `note`.
pub fn wrap(program: &str, args: &[String], policy: &Policy) -> Wrapped {
    let unconfined = |note: &str| Wrapped {
        program: program.to_string(),
        args: args.to_vec(),
        confined: false,
        note: note.into(),
    };
    let Some(work) = resolve(&policy.work) else {
        return unconfined("not confined: the private work folder does not exist");
    };
    if cfg!(target_os = "macos") {
        if !Path::new("/usr/bin/sandbox-exec").is_file() {
            return unconfined("not confined: sandbox-exec is not available on this Mac");
        }
        return macos(program, args, policy, &work);
    }
    if cfg!(target_os = "linux") {
        return linux(program, args, policy, &work).unwrap_or_else(|| {
            unconfined("not confined: bubblewrap (bwrap) is not installed or not allowed here")
        });
    }
    unconfined("not confined: this system has no sandbox support in ML Studio yet")
}

#[cfg(test)]
mod tests;
