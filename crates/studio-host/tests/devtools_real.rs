//! The language server and the debugger, for real: basedpyright and debugpy installed in a Python
//! environment, driven through `devtools` exactly as the app drives them.
//!
//!   ML_STUDIO_TEST_TOOLS_PYTHON=<a venv's python with basedpyright and debugpy> cargo test --test devtools_real -- --ignored

use std::path::PathBuf;
use std::time::Duration;

use serde_json::{json, Value};
use supervisor::{Config, ProcessType, SpawnRequest, Supervisor};
use tokio::sync::mpsc::Receiver;

fn python() -> PathBuf {
    PathBuf::from(
        std::env::var("ML_STUDIO_TEST_TOOLS_PYTHON").expect("ML_STUDIO_TEST_TOOLS_PYTHON"),
    )
}

/// Reads messages until one matches, ignoring the rest; fails after `secs`.
async fn until(
    rx: &mut Receiver<String>,
    secs: u64,
    what: &str,
    test: impl Fn(&Value) -> bool,
) -> Value {
    let deadline = tokio::time::Instant::now() + Duration::from_secs(secs);
    loop {
        let left = deadline.saturating_duration_since(tokio::time::Instant::now());
        let message = tokio::time::timeout(left, rx.recv())
            .await
            .unwrap_or_else(|_| panic!("timed out waiting for {what}"))
            .unwrap_or_else(|| panic!("the link closed while waiting for {what}"));
        let value: Value = serde_json::from_str(&message).unwrap();
        if test(&value) {
            return value;
        }
    }
}

#[tokio::test]
#[ignore = "needs a Python environment with basedpyright"]
async fn the_language_server_answers_hover_and_reports_type_errors() {
    let python = python();
    let server = python.parent().unwrap().join("basedpyright-langserver");
    let project = tempfile::tempdir().unwrap();
    let file = project.path().join("m.py");
    let text = "def area(w: int, h: int) -> int:\n    \"\"\"Area of a rectangle.\"\"\"\n    return w * h\n\nx: int = \"not a number\"\nprint(area(2, 3))\n";
    std::fs::write(&file, text).unwrap();
    let root = std::fs::canonicalize(project.path()).unwrap();
    let uri = format!("file://{}", root.join("m.py").display());

    let supervisor = Supervisor::new(Config::default());
    let request = SpawnRequest::new(ProcessType::Python, server.display().to_string())
        .args(["--stdio"])
        .cwd(&root);
    let (link, mut rx) = devtools::start_stdio(&supervisor, request).await.unwrap();

    link.send(&json!({"jsonrpc":"2.0","id":1,"method":"initialize","params":{
        "processId": null, "rootUri": format!("file://{}", root.display()),
        "capabilities": {"textDocument": {"hover": {"contentFormat": ["markdown","plaintext"]}, "publishDiagnostics": {}}, "workspace": {"configuration": true}}
    }}).to_string()).await.unwrap();
    let init = until(&mut rx, 60, "initialize", |m| m["id"] == 1).await;
    assert!(
        !init["result"]["capabilities"]["hoverProvider"].is_null(),
        "{init}"
    );
    assert!(!init["result"]["capabilities"]["definitionProvider"].is_null());
    link.send(&json!({"jsonrpc":"2.0","method":"initialized","params":{}}).to_string())
        .await
        .unwrap();
    // The server asks for settings and registers capabilities: answer so it carries on.
    link.send(&json!({"jsonrpc":"2.0","method":"textDocument/didOpen","params":{"textDocument":{"uri":uri,"languageId":"python","version":1,"text":text}}}).to_string()).await.unwrap();

    let mut answered = false;
    let diagnostics = loop {
        let m = until(&mut rx, 60, "diagnostics", |m| {
            m["method"] == "textDocument/publishDiagnostics"
                || m.get("id").is_some() && m.get("method").is_some()
        })
        .await;
        if m.get("method").is_some() && m.get("id").is_some() {
            // A request from the server (workspace/configuration, client/registerCapability): reply with nothing.
            let reply = if m["method"] == "workspace/configuration" {
                json!({"jsonrpc":"2.0","id":m["id"],"result": m["params"]["items"].as_array().unwrap().iter().map(|_| json!({})).collect::<Vec<_>>()})
            } else {
                json!({"jsonrpc":"2.0","id":m["id"],"result":null})
            };
            link.send(&reply.to_string()).await.unwrap();
            answered = true;
            continue;
        }
        if m["params"]["uri"] == uri.as_str()
            && !m["params"]["diagnostics"].as_array().unwrap().is_empty()
        {
            break m;
        }
    };
    let _ = answered;
    let found = diagnostics["params"]["diagnostics"].as_array().unwrap();
    assert!(
        found.iter().any(|d| d["message"]
            .as_str()
            .unwrap_or("")
            .contains("not assignable to declared type")
            && d["range"]["start"]["line"] == 4),
        "{found:?}"
    );

    link.send(&json!({"jsonrpc":"2.0","id":2,"method":"textDocument/hover","params":{"textDocument":{"uri":uri},"position":{"line":5,"character":7}}}).to_string()).await.unwrap();
    let hover = until(&mut rx, 30, "hover", |m| m["id"] == 2).await;
    assert!(
        hover["result"]["contents"]["value"]
            .as_str()
            .unwrap()
            .contains("area"),
        "{hover}"
    );

    link.send(&json!({"jsonrpc":"2.0","id":3,"method":"textDocument/definition","params":{"textDocument":{"uri":uri},"position":{"line":5,"character":7}}}).to_string()).await.unwrap();
    let def = until(&mut rx, 30, "definition", |m| m["id"] == 3).await;
    let target = def["result"]
        .as_array()
        .map(|a| a[0].clone())
        .unwrap_or_else(|| def["result"].clone());
    assert_eq!(
        target["uri"].as_str().or(target["targetUri"].as_str()),
        Some(uri.as_str()),
        "{def}"
    );

    link.send(&json!({"jsonrpc":"2.0","id":4,"method":"shutdown"}).to_string())
        .await
        .unwrap();
    until(&mut rx, 30, "shutdown", |m| m["id"] == 4).await;
    link.send(&json!({"jsonrpc":"2.0","method":"exit"}).to_string())
        .await
        .unwrap();
    let id = link.process_id().unwrap().to_string();
    let ended = tokio::time::timeout(Duration::from_secs(15), supervisor.wait(&id))
        .await
        .expect("the server exits after `exit`")
        .unwrap();
    assert!(ended.state.is_terminal());
}

#[tokio::test]
#[ignore = "needs a Python environment with debugpy"]
async fn the_debugger_stops_at_a_breakpoint_shows_variables_and_runs_on() {
    let python = python();
    let project = tempfile::tempdir().unwrap();
    let script = std::fs::canonicalize(project.path())
        .unwrap()
        .join("prog.py");
    std::fs::write(&script, "def total(items):\n    result = 0\n    for n in items:\n        result += n\n    return result\n\nvalues = [1, 2, 3]\nanswer = total(values)\nprint('answer', answer)\n").unwrap();

    let port = {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        l.local_addr().unwrap().port()
    };
    let supervisor = Supervisor::new(Config::default());
    let request = SpawnRequest::new(ProcessType::Python, python.display().to_string())
        .args([
            "-m",
            "debugpy",
            "--listen",
            &format!("127.0.0.1:{port}"),
            "--wait-for-client",
            &script.display().to_string(),
        ])
        .cwd(script.parent().unwrap());
    let id = supervisor.spawn(request).await.unwrap();
    let (link, mut rx) = devtools::connect_tcp(port, Duration::from_secs(30))
        .await
        .unwrap();

    let mut seq = 0;
    let mut send = |command: &str, arguments: Value| {
        seq += 1;
        (
            seq,
            json!({"seq": seq, "type": "request", "command": command, "arguments": arguments})
                .to_string(),
        )
    };
    let (n, m) = send(
        "initialize",
        json!({"clientID":"mlstudio","adapterID":"python","linesStartAt1":true,"columnsStartAt1":true,"pathFormat":"path"}),
    );
    link.send(&m).await.unwrap();
    until(&mut rx, 30, "initialize response", |v| {
        v["type"] == "response" && v["request_seq"] == n
    })
    .await;
    let (n_attach, m) = send("attach", json!({"justMyCode": true}));
    link.send(&m).await.unwrap();
    until(&mut rx, 30, "the initialized event", |v| {
        v["event"] == "initialized"
    })
    .await;
    let (n, m) = send(
        "setBreakpoints",
        json!({"source":{"path": script.display().to_string()},"breakpoints":[{"line":4}]}),
    );
    link.send(&m).await.unwrap();
    let set = until(&mut rx, 30, "breakpoints", |v| v["request_seq"] == n).await;
    assert_eq!(set["body"]["breakpoints"][0]["verified"], true, "{set}");
    let (n, m) = send("configurationDone", json!({}));
    link.send(&m).await.unwrap();
    until(&mut rx, 30, "configurationDone", |v| v["request_seq"] == n).await;
    let _ = n_attach;

    let stopped = until(&mut rx, 30, "stopped at the breakpoint", |v| {
        v["event"] == "stopped"
    })
    .await;
    assert_eq!(stopped["body"]["reason"], "breakpoint", "{stopped}");
    let thread = stopped["body"]["threadId"].as_i64().unwrap();
    let (n, m) = send("stackTrace", json!({"threadId": thread}));
    link.send(&m).await.unwrap();
    let stack = until(&mut rx, 30, "stackTrace", |v| v["request_seq"] == n).await;
    let top = &stack["body"]["stackFrames"][0];
    assert_eq!(
        (top["name"].as_str(), top["line"].as_i64()),
        (Some("total"), Some(4)),
        "{stack}"
    );
    let (n, m) = send("scopes", json!({"frameId": top["id"]}));
    link.send(&m).await.unwrap();
    let scopes = until(&mut rx, 30, "scopes", |v| v["request_seq"] == n).await;
    let locals = scopes["body"]["scopes"][0]["variablesReference"]
        .as_i64()
        .unwrap();
    let (n, m) = send("variables", json!({"variablesReference": locals}));
    link.send(&m).await.unwrap();
    let vars = until(&mut rx, 30, "variables", |v| v["request_seq"] == n).await;
    let names: Vec<_> = vars["body"]["variables"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| {
            (
                v["name"].as_str().unwrap().to_string(),
                v["value"].as_str().unwrap().to_string(),
            )
        })
        .collect();
    assert!(
        names.contains(&("result".to_string(), "0".to_string())),
        "{names:?}"
    );
    assert!(names.iter().any(|(n, v)| n == "n" && v == "1"), "{names:?}");
    let (n, m) = send(
        "evaluate",
        json!({"expression":"result + 10","frameId": top["id"],"context":"watch"}),
    );
    link.send(&m).await.unwrap();
    let eval = until(&mut rx, 30, "evaluate", |v| v["request_seq"] == n).await;
    assert_eq!(eval["body"]["result"], "10", "{eval}");

    let (_, m) = send("next", json!({"threadId": thread}));
    link.send(&m).await.unwrap();
    let stepped = until(&mut rx, 30, "stopped after a step", |v| {
        v["event"] == "stopped"
    })
    .await;
    assert_eq!(stepped["body"]["reason"], "step");
    // Remove the breakpoint and run to the end.
    let (_, m) = send(
        "setBreakpoints",
        json!({"source":{"path": script.display().to_string()},"breakpoints":[]}),
    );
    link.send(&m).await.unwrap();
    let (_, m) = send("continue", json!({"threadId": thread}));
    link.send(&m).await.unwrap();
    until(&mut rx, 30, "the program to end", |v| {
        v["event"] == "terminated" || v["event"] == "exited"
    })
    .await;
    let (_, m) = send("disconnect", json!({"terminateDebuggee": false}));
    let _ = link.send(&m).await;
    let done = tokio::time::timeout(Duration::from_secs(20), supervisor.wait(&id))
        .await
        .expect("the program ends")
        .unwrap();
    assert_eq!(done.exit_code, Some(0), "{done:?}");
    let (replay, _) = supervisor.subscribe(&id).unwrap();
    let out: String = replay
        .iter()
        .map(|c| String::from_utf8_lossy(&c.data).into_owned())
        .collect();
    assert!(out.contains("answer 6"), "{out}");
}
