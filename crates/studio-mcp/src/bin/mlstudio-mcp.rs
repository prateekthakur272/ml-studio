//! Lets an agent that starts programs (Claude Desktop, most editors) use the running ML Studio: reads JSON-RPC lines
//! on stdin, passes each to the app's server on this computer and writes the answer to stdout.
//!
//! `mlstudio-mcp [--data-dir <ML Studio's data folder>]` (or `ML_STUDIO_DATA`). It holds no state of its own: the app
//! must be running with Agents switched on.

use std::io::{BufRead, Write};
use std::path::PathBuf;
use std::time::Duration;

use studio_mcp::wire;

fn data_dir() -> PathBuf {
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        if arg == "--data-dir" {
            if let Some(dir) = args.next() {
                return PathBuf::from(dir);
            }
        }
    }
    if let Some(dir) = std::env::var_os("ML_STUDIO_DATA") {
        return PathBuf::from(dir);
    }
    let home = std::env::var_os("HOME")
        .or_else(|| std::env::var_os("USERPROFILE"))
        .map(PathBuf::from)
        .unwrap_or_default();
    home.join("Library/Application Support/io.github.prateekthakur272.mlstudio")
}

fn error(id: &serde_json::Value, message: &str) -> String {
    serde_json::json!({"jsonrpc": "2.0", "id": id, "error": {"code": -32000, "message": message}})
        .to_string()
}

fn main() {
    let file = data_dir().join("mcp.json");
    let stdin = std::io::stdin();
    let mut out = std::io::stdout();
    let mut session: Option<String> = None;
    for line in stdin.lock().lines() {
        let Ok(line) = line else { break };
        if line.trim().is_empty() {
            continue;
        }
        let id = serde_json::from_str::<serde_json::Value>(&line)
            .ok()
            .and_then(|v| v.get("id").cloned())
            .unwrap_or(serde_json::Value::Null);
        // Read each time: the app may have been started, or the token changed, since.
        let config: serde_json::Value = std::fs::read_to_string(&file)
            .ok()
            .and_then(|t| serde_json::from_str(&t).ok())
            .unwrap_or_default();
        let token = config["token"].as_str().unwrap_or("").to_string();
        let port = config["port"].as_u64().unwrap_or(0) as u16;
        if token.is_empty() || port == 0 {
            let _ = writeln!(out, "{}", error(&id, "ML Studio has not been set up for agents: open it, go to Settings > Agents and switch it on."));
            let _ = out.flush();
            continue;
        }
        let auth = format!("Bearer {token}");
        let mut headers = vec![("Authorization", auth.as_str())];
        let held = session.clone();
        if let Some(s) = &held {
            headers.push(("Mcp-Session-Id", s.as_str()));
        }
        match wire::post(port, &headers, &line, Duration::from_secs(600)) {
            Err(_) => {
                let _ = writeln!(out, "{}", error(&id, "ML Studio is not running, or Agents is switched off. Start it and switch Agents on in Settings."));
            }
            Ok(reply) => {
                if let Some(s) = reply.header("mcp-session-id") {
                    session = Some(s.to_string());
                }
                if reply.status == 404 && held.is_some() {
                    session = None;
                }
                if !reply.body.trim().is_empty() && reply.status < 300 {
                    let _ = writeln!(out, "{}", reply.body.trim());
                } else if reply.status >= 300 {
                    let _ = writeln!(
                        out,
                        "{}",
                        error(
                            &id,
                            &format!(
                                "ML Studio refused the request ({}): {}",
                                reply.status,
                                reply.body.trim()
                            )
                        )
                    );
                }
            }
        }
        let _ = out.flush();
    }
}
