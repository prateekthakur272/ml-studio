//! JSON-RPC 2.0 as the Model Context Protocol uses it: initialize, ping, tools/list and tools/call.

use serde_json::{json, Value};
use studio_host::deps::studio_core::AppError;

use crate::manage::Mcp;
use crate::tools::{self, Class, ToolDef};

const VERSIONS: &[&str] = &["2025-06-18", "2025-03-26", "2024-11-05"];
/// A result longer than this is cut and says so.
const RESULT_LIMIT: usize = 200_000;
/// Streamed items kept for a tool that streams.
const ITEMS_KEPT: usize = 2000;

fn reply(id: &Value, result: Value) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "result": result})
}

fn failure(id: &Value, code: i64, message: impl Into<String>) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "error": {"code": code, "message": message.into()}})
}

/// What a session is when it begins: the answer to `initialize`, and the client's name.
pub fn initialize(params: &Value) -> (Value, String) {
    let asked = params.get("protocolVersion").and_then(Value::as_str);
    let version = asked
        .filter(|v| VERSIONS.contains(v))
        .unwrap_or(VERSIONS[0]);
    let client = params
        .pointer("/clientInfo/name")
        .and_then(Value::as_str)
        .unwrap_or("an agent")
        .to_string();
    let result = json!({
        "protocolVersion": version,
        "capabilities": {"tools": {"listChanged": false}},
        "serverInfo": {"name": "ML Studio", "version": env!("CARGO_PKG_VERSION")},
        "instructions": "ML Studio is a desktop IDE for machine-learning engineering. Call help for where ML Studio's documentation is (links on GitHub: how the app is used, what a run's settings take). Then projects_list; a project's id is its folder's full path. Tools that only read work at once. Tools that change something or start work ask the person in the app and wait for the answer; if it is denied, say so and carry on with what you can read. Long runs return a run at once: poll run_get.",
    });
    (result, client)
}

/// Answers one message of a session. `None` for a notification, which has no answer.
pub async fn handle(mcp: &Mcp, client: &str, message: Value) -> Option<Value> {
    let id = message.get("id").cloned();
    let method = message.get("method").and_then(Value::as_str).unwrap_or("");
    let params = message.get("params").cloned().unwrap_or(Value::Null);
    let id = id?;
    Some(match method {
        "ping" => reply(&id, json!({})),
        "tools/list" => reply(&id, tools::list()),
        "tools/call" => reply(&id, call(mcp, client, &params).await),
        "" => failure(&id, -32600, "Not a request."),
        other => failure(&id, -32601, format!("There is no method {other}.")),
    })
}

fn project_of(args: &Value) -> Option<String> {
    args.get("projectId")
        .and_then(Value::as_str)
        .map(String::from)
}

/// The text of a tool result: JSON, cut when it is very long.
fn present(value: &Value) -> String {
    let text = serde_json::to_string_pretty(value).unwrap_or_default();
    if text.len() <= RESULT_LIMIT {
        return text;
    }
    let mut end = RESULT_LIMIT;
    while !text.is_char_boundary(end) {
        end -= 1;
    }
    format!(
        "{}\n… cut: the result is {} bytes; ask for less (a smaller page, one file).",
        &text[..end],
        text.len()
    )
}

fn failed(message: impl Into<String>) -> Value {
    json!({"content": [{"type": "text", "text": message.into()}], "isError": true})
}

fn errored(error: &AppError) -> Value {
    let mut text = error.message.clone();
    if let Some(details) = &error.details {
        text.push('\n');
        text.push_str(details);
    }
    if format!("{:?}", error.code) == "NeedsAccess" {
        text.push_str("\nML Studio does not let an agent grant itself access. Ask the person to allow it in the app.");
    }
    failed(text)
}

async fn call(mcp: &Mcp, client: &str, params: &Value) -> Value {
    let name = params.get("name").and_then(Value::as_str).unwrap_or("");
    let args = params
        .get("arguments")
        .cloned()
        .filter(|a| !a.is_null())
        .unwrap_or_else(|| json!({}));
    let Some(def) = tools::find(name) else {
        return failed(format!("There is no tool named {name}."));
    };
    let project = project_of(&args);
    if let Err(message) = check(&def, &args) {
        mcp.record(name, &project, client, "invalid");
        return failed(message);
    }
    if def.class == Class::Act && !mcp.ask(name, &project, &args, client).await {
        mcp.record(name, &project, client, "denied");
        return failed("The person did not allow this in ML Studio (denied, or no answer in time). Nothing was changed.");
    }
    let mapped = match def.map {
        Some(map) => match map(args) {
            Ok(v) => v,
            Err(message) => return failed(message),
        },
        None => args,
    };
    if def.command == tools::LOCAL {
        mcp.record(name, &project, client, "read");
        let value = tools::help(&mapped);
        return json!({"content": [{"type": "text", "text": present(&value)}], "structuredContent": value});
    }
    let items = std::sync::Arc::new(std::sync::Mutex::new(Vec::<Value>::new()));
    let sink: studio_host::api::Sink = {
        let items = items.clone();
        let stream = def.stream;
        std::sync::Arc::new(move |item| {
            if stream {
                let mut kept = items.lock().unwrap_or_else(|e| e.into_inner());
                if kept.len() < ITEMS_KEPT {
                    kept.push(item);
                }
            }
            true
        })
    };
    let outcome = studio_host::api::call(mcp.app(), def.command, mapped, sink).await;
    match outcome {
        None => failed(format!("The app has no command {}.", def.command)),
        Some(Err(error)) => {
            mcp.record(name, &project, client, "error");
            errored(&error)
        }
        Some(Ok(value)) => {
            mcp.record(
                name,
                &project,
                client,
                if def.class == Class::Act {
                    "allowed"
                } else {
                    "read"
                },
            );
            let value = if def.stream {
                let events = items.lock().unwrap_or_else(|e| e.into_inner()).clone();
                json!({"result": value, "events": events})
            } else {
                value
            };
            let mut out = json!({"content": [{"type": "text", "text": present(&value)}]});
            if value.is_object() && present(&value).len() <= RESULT_LIMIT {
                out["structuredContent"] = value;
            }
            out
        }
    }
}

/// The arguments against the tool's schema: the required ones are there, and no others.
fn check(def: &ToolDef, args: &Value) -> Result<(), String> {
    let Some(given) = args.as_object() else {
        return Err("The arguments must be an object.".into());
    };
    let properties = def.schema["properties"].as_object();
    for key in given.keys() {
        if !properties.is_some_and(|p| p.contains_key(key)) {
            return Err(format!("{} has no argument {key}.", def.name));
        }
    }
    for key in def.schema["required"].as_array().into_iter().flatten() {
        let key = key.as_str().unwrap_or("");
        if !given.contains_key(key) {
            return Err(format!("{} needs {key}.", def.name));
        }
    }
    Ok(())
}
