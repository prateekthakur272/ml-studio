//! The server against a real app on a temporary folder, spoken to over HTTP as an agent would.

use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

use serde_json::{json, Value};
use studio_host::{App, Platform};
use studio_mcp::tools::{self, Class};
use studio_mcp::{wire, Mcp};

struct Quiet;
impl Platform for Quiet {
    fn emit(&self, _event: &str, _payload: Value) {}
    fn resource_dir(&self) -> Option<PathBuf> {
        None
    }
}

struct Rig {
    mcp: Mcp,
    port: u16,
    token: String,
    _dir: tempfile::TempDir,
    root: PathBuf,
    project: String,
    data: PathBuf,
}

async fn rig(wait: Duration) -> Rig {
    let dir = tempfile::tempdir().unwrap();
    let data = dir.path().join("data");
    std::fs::create_dir_all(&data).unwrap();
    let app = App::start(&data, Arc::new(Quiet)).await.unwrap();
    let location = dir.path().join("work");
    std::fs::create_dir_all(&location).unwrap();
    let made = studio_host::api::call(
        &app,
        "create_project",
        json!({"name": "demo", "location": location.display().to_string()}),
        Arc::new(|_| true),
    )
    .await
    .unwrap()
    .unwrap();
    let project = made["id"].as_str().unwrap().to_string();
    let root = PathBuf::from(made["rootPath"].as_str().unwrap());
    let mcp = Mcp::with_wait(app, &data, wait);
    let port = mcp.start().await.unwrap();
    let token = mcp.token();
    Rig {
        mcp,
        port,
        token,
        _dir: dir,
        root,
        project,
        data,
    }
}

fn send(port: u16, token: &str, session: Option<&str>, body: Value) -> wire::Reply {
    let auth = format!("Bearer {token}");
    let mut headers = vec![("Authorization", auth.as_str())];
    if let Some(s) = session {
        headers.push(("Mcp-Session-Id", s));
    }
    wire::post(port, &headers, &body.to_string(), Duration::from_secs(20)).unwrap()
}

async fn rpc(rig: &Rig, session: &str, body: Value) -> Value {
    let (port, token, session) = (rig.port, rig.token.clone(), session.to_string());
    let reply = tokio::task::spawn_blocking(move || send(port, &token, Some(&session), body))
        .await
        .unwrap();
    assert_eq!(reply.status, 200, "{}", reply.body);
    serde_json::from_str(&reply.body).unwrap()
}

async fn begin(rig: &Rig) -> String {
    let (port, token) = (rig.port, rig.token.clone());
    let reply = tokio::task::spawn_blocking(move || {
        send(
            port,
            &token,
            None,
            json!({"jsonrpc": "2.0", "id": 1, "method": "initialize",
                   "params": {"protocolVersion": "2025-06-18", "capabilities": {},
                              "clientInfo": {"name": "test-agent", "version": "1"}}}),
        )
    })
    .await
    .unwrap();
    assert_eq!(reply.status, 200);
    reply.header("mcp-session-id").unwrap().to_string()
}

fn call(id: u64, tool: &str, args: Value) -> Value {
    json!({"jsonrpc": "2.0", "id": id, "method": "tools/call",
           "params": {"name": tool, "arguments": args}})
}

fn text_of(answer: &Value) -> String {
    answer["result"]["content"][0]["text"]
        .as_str()
        .unwrap_or("")
        .to_string()
}

/// Answers the next question that appears, the way the person's dialog would.
fn answer_next(mcp: &Mcp, decision: &'static str) -> tokio::task::JoinHandle<Value> {
    let mcp = mcp.clone();
    tokio::spawn(async move {
        for _ in 0..200 {
            let status = mcp.status();
            if let Some(first) = status["pending"].as_array().and_then(|p| p.first()) {
                let id = first["id"].clone();
                mcp.command("mcp_answer", json!({"id": id, "decision": decision}))
                    .await
                    .unwrap()
                    .unwrap();
                return first.clone();
            }
            tokio::time::sleep(Duration::from_millis(25)).await;
        }
        panic!("no question was asked");
    })
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_request_needs_the_token_and_to_come_from_this_computer() {
    let r = rig(Duration::from_secs(5)).await;
    let port = r.port;
    let body = json!({"jsonrpc": "2.0", "id": 1, "method": "ping"}).to_string();
    let none = wire::post(port, &[], &body, Duration::from_secs(5)).unwrap();
    assert_eq!(none.status, 401);
    let wrong = wire::post(
        port,
        &[("Authorization", "Bearer nope")],
        &body,
        Duration::from_secs(5),
    )
    .unwrap();
    assert_eq!(wrong.status, 401);
    let auth = format!("Bearer {}", r.token);
    let web = wire::post(
        port,
        &[("Authorization", &auth), ("Origin", "https://evil.example")],
        &body,
        Duration::from_secs(5),
    )
    .unwrap();
    assert_eq!(web.status, 403, "a web page cannot use it, token or not");
    let no_session = wire::post(
        port,
        &[("Authorization", &auth)],
        &body,
        Duration::from_secs(5),
    )
    .unwrap();
    assert_eq!(no_session.status, 404, "initialize comes first");
    r.mcp.stop().await;
}

#[tokio::test]
async fn it_lists_its_tools_and_reads_a_project() {
    let r = rig(Duration::from_secs(5)).await;
    let s = begin(&r).await;
    let list = rpc(
        &r,
        &s,
        json!({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}),
    )
    .await;
    let names: Vec<&str> = list["result"]["tools"]
        .as_array()
        .unwrap()
        .iter()
        .map(|t| t["name"].as_str().unwrap())
        .collect();
    assert!(names.contains(&"projects_list") && names.contains(&"run_start"));
    let projects = rpc(&r, &s, call(3, "projects_list", json!({}))).await;
    assert!(text_of(&projects).contains(&r.project), "{projects}");
    // Reading needs no question.
    std::fs::write(r.root.join("notes.md"), "hello agent").unwrap();
    let read = rpc(
        &r,
        &s,
        call(
            4,
            "files_read",
            json!({"projectId": r.project, "path": "notes.md"}),
        ),
    )
    .await;
    assert!(text_of(&read).contains("hello agent"), "{read}");
    assert!(r.mcp.status()["pending"].as_array().unwrap().is_empty());
    // A wrong argument is said, not guessed.
    let bad = rpc(
        &r,
        &s,
        call(5, "files_read", json!({"projectId": r.project, "oops": 1})),
    )
    .await;
    assert_eq!(bad["result"]["isError"], true);
    let unknown = rpc(&r, &s, call(6, "terminal_open", json!({}))).await;
    assert_eq!(unknown["result"]["isError"], true);
    r.mcp.stop().await;
}

#[tokio::test]
async fn writing_waits_for_the_person_and_a_no_changes_nothing() {
    let r = rig(Duration::from_secs(10)).await;
    let s = begin(&r).await;
    let target = r.root.join("train.py");
    let args = json!({"projectId": r.project, "path": "train.py", "text": "print(1)"});

    let denied = answer_next(&r.mcp, "deny");
    let answer = rpc(&r, &s, call(2, "files_write", args.clone())).await;
    let asked = denied.await.unwrap();
    assert_eq!(asked["tool"], "files_write");
    assert_eq!(answer["result"]["isError"], true);
    assert!(!target.exists(), "denied: nothing was written");

    let allowed = answer_next(&r.mcp, "once");
    let answer = rpc(&r, &s, call(3, "files_write", args.clone())).await;
    allowed.await.unwrap();
    assert_ne!(answer["result"]["isError"], true, "{answer}");
    assert_eq!(std::fs::read_to_string(&target).unwrap(), "print(1)");

    // Once is once: the next write asks again.
    let again = answer_next(&r.mcp, "deny");
    let answer = rpc(
        &r,
        &s,
        call(
            4,
            "files_write",
            json!({"projectId": r.project, "path": "train.py", "text": "x"}),
        ),
    )
    .await;
    again.await.unwrap();
    assert_eq!(answer["result"]["isError"], true);
    assert_eq!(std::fs::read_to_string(&target).unwrap(), "print(1)");
    r.mcp.stop().await;
}

#[tokio::test]
async fn always_is_kept_for_that_tool_in_that_project_and_can_be_taken_back() {
    let r = rig(Duration::from_secs(10)).await;
    let s = begin(&r).await;
    let first = answer_next(&r.mcp, "always");
    rpc(
        &r,
        &s,
        call(
            2,
            "files_create",
            json!({"projectId": r.project, "path": "a.txt", "directory": false}),
        ),
    )
    .await;
    first.await.unwrap();
    // No question now.
    let done = rpc(
        &r,
        &s,
        call(
            3,
            "files_create",
            json!({"projectId": r.project, "path": "b.txt", "directory": false}),
        ),
    )
    .await;
    assert_ne!(done["result"]["isError"], true, "{done}");
    assert!(r.root.join("b.txt").exists());
    assert_eq!(r.mcp.status()["always"][0]["tool"], "files_create");
    // Another tool still asks.
    let other = answer_next(&r.mcp, "deny");
    rpc(
        &r,
        &s,
        call(
            4,
            "files_delete",
            json!({"projectId": r.project, "path": "a.txt"}),
        ),
    )
    .await;
    other.await.unwrap();
    assert!(r.root.join("a.txt").exists());
    // Taking it back asks again.
    r.mcp.revoke(&r.project, "files_create");
    let asked = answer_next(&r.mcp, "deny");
    rpc(
        &r,
        &s,
        call(
            5,
            "files_create",
            json!({"projectId": r.project, "path": "c.txt", "directory": false}),
        ),
    )
    .await;
    asked.await.unwrap();
    assert!(!r.root.join("c.txt").exists());
    r.mcp.stop().await;
}

#[tokio::test]
async fn no_answer_in_time_is_a_no() {
    let r = rig(Duration::from_millis(300)).await;
    let s = begin(&r).await;
    let answer = rpc(
        &r,
        &s,
        call(
            2,
            "files_create",
            json!({"projectId": r.project, "path": "late.txt", "directory": false}),
        ),
    )
    .await;
    assert_eq!(answer["result"]["isError"], true);
    assert!(!r.root.join("late.txt").exists());
    assert!(r.mcp.status()["pending"].as_array().unwrap().is_empty());
    r.mcp.stop().await;
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn a_new_token_ends_the_old_one() {
    let r = rig(Duration::from_secs(5)).await;
    let old = r.token.clone();
    r.mcp.rotate_token();
    let body = json!({"jsonrpc": "2.0", "id": 1, "method": "ping"}).to_string();
    let auth = format!("Bearer {old}");
    let refused = wire::post(
        r.port,
        &[("Authorization", &auth)],
        &body,
        Duration::from_secs(5),
    )
    .unwrap();
    assert_eq!(refused.status, 401);
    r.mcp.stop().await;
}

#[test]
fn every_tool_is_a_command_the_host_has_and_acting_ones_are_marked() {
    // The tool table only names commands that exist; none of the ones that widen the sandbox are in it.
    let never = [
        "access_grant",
        "access_revoke",
        "manifest_trust",
        "manifest_revoke",
        "select_interpreter",
        "open_terminal",
        "attach_terminal",
        "terminal_input",
        "update_settings",
        "env_run",
        "stop_process",
        "kill_process",
        "project_preferences_set",
        "remove_project",
        "git_commit",
    ];
    let rt = tokio::runtime::Runtime::new().unwrap();
    let dir = tempfile::tempdir().unwrap();
    let app = rt
        .block_on(App::start(dir.path(), Arc::new(Quiet)))
        .unwrap();
    let mut seen = std::collections::HashSet::new();
    for def in tools::all() {
        assert!(seen.insert(def.name), "{} twice", def.name);
        assert!(
            !never.contains(&def.command),
            "{} is not for agents",
            def.command
        );
        if def.command == tools::LOCAL {
            continue;
        }
        // A value no command takes: the command answers that it is not valid, so it exists.
        let reply = rt.block_on(studio_host::api::call(
            &app,
            def.command,
            json!(7),
            Arc::new(|_| true),
        ));
        assert!(
            reply.is_some(),
            "{} names a command the host lacks ({})",
            def.name,
            def.command
        );
        assert_eq!(def.schema["type"], "object");
        if def.class == Class::Act {
            assert!(!def.description.is_empty());
        }
    }
    rt.block_on(app.shutdown());
}

#[tokio::test(flavor = "multi_thread", worker_threads = 2)]
async fn the_stdio_program_passes_an_agents_messages_to_the_running_app() {
    use std::io::{BufRead, BufReader, Write};
    use std::process::{Command, Stdio};
    let r = rig(Duration::from_secs(5)).await;
    let data = r.data.clone();
    let project = r.project.clone();
    let lines = tokio::task::spawn_blocking(move || {
        let mut child = Command::new(env!("CARGO_BIN_EXE_mlstudio-mcp"))
            .args(["--data-dir", data.to_str().unwrap()])
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .spawn()
            .unwrap();
        let mut stdin = child.stdin.take().unwrap();
        let mut out = BufReader::new(child.stdout.take().unwrap());
        let mut ask = |message: Value| -> Option<Value> {
            writeln!(stdin, "{message}").unwrap();
            stdin.flush().unwrap();
            message.get("id")?;
            let mut line = String::new();
            out.read_line(&mut line).unwrap();
            Some(serde_json::from_str(&line).unwrap())
        };
        let init = ask(json!({"jsonrpc": "2.0", "id": 1, "method": "initialize",
            "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "via-stdio"}}}))
        .unwrap();
        // A notification has no answer.
        assert!(ask(json!({"jsonrpc": "2.0", "method": "notifications/initialized"})).is_none());
        let list = ask(json!({"jsonrpc": "2.0", "id": 2, "method": "tools/list"})).unwrap();
        let projects = ask(call(3, "projects_list", json!({}))).unwrap();
        drop(stdin);
        let _ = child.wait();
        (init, list, projects, project)
    })
    .await
    .unwrap();
    let (init, list, projects, project) = lines;
    assert_eq!(init["result"]["serverInfo"]["name"], "ML Studio");
    assert!(list["result"]["tools"].as_array().unwrap().len() > 20);
    assert!(text_of(&projects).contains(&project), "{projects}");
    assert!(r.mcp.status()["clients"][0]["name"] == "via-stdio");
    r.mcp.stop().await;
}

#[test]
fn the_stdio_program_says_so_when_the_app_is_not_running() {
    use std::io::Write;
    use std::process::{Command, Stdio};
    let dir = tempfile::tempdir().unwrap();
    let mut child = Command::new(env!("CARGO_BIN_EXE_mlstudio-mcp"))
        .args(["--data-dir", dir.path().to_str().unwrap()])
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .spawn()
        .unwrap();
    writeln!(
        child.stdin.take().unwrap(),
        r#"{{"jsonrpc":"2.0","id":9,"method":"ping"}}"#
    )
    .unwrap();
    let out = child.wait_with_output().unwrap();
    let answer: Value = serde_json::from_slice(&out.stdout).unwrap();
    assert_eq!(answer["id"], 9);
    assert!(
        answer["error"]["message"]
            .as_str()
            .unwrap()
            .contains("Agents"),
        "{answer}"
    );
}

/// `contracts/mcp/tools.json` is what agents' authors read: the table, written out. Run with `UPDATE_CONTRACT=1` to
/// write it after a change to the table.
#[test]
fn the_published_tool_list_is_the_table() {
    let file =
        std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../contracts/mcp/tools.json");
    let now = serde_json::to_string_pretty(&tools::list()).unwrap() + "\n";
    if std::env::var_os("UPDATE_CONTRACT").is_some() {
        std::fs::write(&file, &now).unwrap();
    }
    let kept = std::fs::read_to_string(&file).unwrap_or_default();
    assert_eq!(
        kept, now,
        "run `UPDATE_CONTRACT=1 cargo test` in crates/studio-mcp"
    );
}

#[tokio::test]
async fn help_points_to_pages_that_exist_in_the_repository() {
    let r = rig(Duration::from_secs(5)).await;
    let s = begin(&r).await;
    let (port, token) = (r.port, r.token.clone());
    let all = tokio::task::spawn_blocking(move || {
        send(port, &token, Some(&s), call(2, "help", json!({})))
    })
    .await
    .unwrap();
    let all: Value = serde_json::from_str(&all.body).unwrap();
    let pages = all["result"]["structuredContent"]["pages"]
        .as_array()
        .unwrap();
    assert!(pages.len() >= 5);
    let repo = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    for (topic, _, path) in tools::TOPICS {
        assert!(
            repo.join(path).is_file(),
            "{topic}: {path} is not in the repository"
        );
    }
    let manual = pages.iter().find(|p| p["topic"] == "user-manual").unwrap();
    assert_eq!(
        manual["url"],
        "https://github.com/prateekthakur272/ml-studio/blob/main/docs/user-manual.md"
    );
    assert_eq!(
        manual["raw"],
        "https://raw.githubusercontent.com/prateekthakur272/ml-studio/main/docs/user-manual.md"
    );
    r.mcp.stop().await;
}
