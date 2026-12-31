//! What the server keeps between runs, in one JSON file in the app's own folder (never in a project): whether it is on,
//! its port, its token and what the person allowed for good.

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

pub const FILE: &str = "mcp.json";
pub const DEFAULT_PORT: u16 = 47619;

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", default)]
pub struct Config {
    pub enabled: bool,
    /// The port last used, so a client's setting stays valid.
    pub port: u16,
    pub token: String,
    /// Project id -> the acting tools the person allowed without asking again.
    pub always: BTreeMap<String, BTreeSet<String>>,
}

pub fn path(dir: &Path) -> PathBuf {
    dir.join(FILE)
}

impl Config {
    /// The file as it is; one that is missing or damaged is a fresh, switched-off configuration.
    pub fn load(dir: &Path) -> Config {
        std::fs::read_to_string(path(dir))
            .ok()
            .and_then(|text| serde_json::from_str(&text).ok())
            .unwrap_or_default()
    }

    /// Whole or not at all, readable by this user only (it holds the token).
    pub fn save(&self, dir: &Path) -> std::io::Result<()> {
        let target = path(dir);
        let part = dir.join(format!(".{FILE}.part"));
        std::fs::create_dir_all(dir)?;
        std::fs::write(
            &part,
            serde_json::to_vec_pretty(self).map_err(std::io::Error::other)?,
        )?;
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            std::fs::set_permissions(&part, std::fs::Permissions::from_mode(0o600))?;
        }
        std::fs::rename(part, target)
    }
}

/// 256 random bits as text.
pub fn new_token() -> String {
    let mut bytes = [0u8; 32];
    getrandom::fill(&mut bytes).expect("the system has no source of randomness");
    bytes.iter().map(|b| format!("{b:02x}")).collect()
}

/// Equal without telling how much of the start matched.
pub fn same(a: &str, b: &str) -> bool {
    a.len() == b.len()
        && a.bytes()
            .zip(b.bytes())
            .fold(0u8, |acc, (x, y)| acc | (x ^ y))
            == 0
}
