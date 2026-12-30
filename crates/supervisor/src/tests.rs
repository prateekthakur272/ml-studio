#![cfg(unix)]
//! Real processes: nothing here is mocked.

use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use async_trait::async_trait;

use crate::*;

fn sup() -> Supervisor {
    Supervisor::new(Config::default())
}

fn sh(script: &str) -> SpawnRequest {
    SpawnRequest::new(ProcessType::Cli, "/bin/sh").args(["-c", script])
}

async fn text(sup: &Supervisor, id: &str) -> String {
    let (replay, _) = sup.subscribe(id).unwrap();
    String::from_utf8_lossy(
        &replay
            .iter()
            .flat_map(|c| c.data.clone())
            .collect::<Vec<_>>(),
    )
    .into_owned()
}

async fn text_of(sup: &Supervisor, id: &str, stream: StreamKind) -> String {
    let (replay, _) = sup.subscribe(id).unwrap();
    String::from_utf8_lossy(
        &replay
            .iter()
            .filter(|c| c.stream == stream)
            .flat_map(|c| c.data.clone())
            .collect::<Vec<_>>(),
    )
    .into_owned()
}

fn alive(pid: u32) -> bool {
    use nix::sys::signal::kill;
    use nix::unistd::Pid;
    kill(Pid::from_raw(pid as i32), None).is_ok()
}

async fn gone(pid: u32) -> bool {
    for _ in 0..40 {
        if !alive(pid) {
            return true;
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    false
}

async fn first_number(sup: &Supervisor, id: &str) -> u32 {
    for _ in 0..100 {
        if let Some(n) = text(sup, id)
            .await
            .split_whitespace()
            .next()
            .and_then(|t| t.parse().ok())
        {
            return n;
        }
        tokio::time::sleep(Duration::from_millis(30)).await;
    }
    panic!("no number was printed");
}

#[tokio::test]
async fn a_process_runs_and_its_states_are_published_in_order() {
    let sup = sup();
    let mut events = sup.events();
    let id = sup.spawn(sh("echo hi")).await.unwrap();
    let done = sup.wait(&id).await.unwrap();
    assert_eq!(done.state, ProcessState::Exited);
    assert_eq!(done.exit_code, Some(0));
    assert_eq!(done.exit_reason, Some(ExitReason::Normal));
    assert!(done.pid.is_some() && done.started_at.is_some() && done.exited_at.is_some());
    assert_eq!(text(&sup, &id).await, "hi\n");
    let mut states = vec![];
    while let Ok(row) = events.try_recv() {
        if row.id == id {
            states.push(row.state);
        }
    }
    assert_eq!(
        states,
        vec![
            ProcessState::Created,
            ProcessState::Starting,
            ProcessState::Running,
            ProcessState::Exited
        ]
    );
}

#[tokio::test]
async fn exit_codes_and_streams_are_kept_apart() {
    let sup = sup();
    let id = sup
        .spawn(sh("echo out; echo err >&2; exit 7"))
        .await
        .unwrap();
    let done = sup.wait(&id).await.unwrap();
    assert_eq!(
        (done.state, done.exit_code),
        (ProcessState::Exited, Some(7))
    );
    assert_eq!(text_of(&sup, &id, StreamKind::Stdout).await, "out\n");
    assert_eq!(text_of(&sup, &id, StreamKind::Stderr).await, "err\n");
}

#[tokio::test]
async fn standard_input_reaches_the_process_and_can_be_closed() {
    let sup = sup();
    let id = sup
        .spawn(SpawnRequest::new(ProcessType::Cli, "/bin/cat"))
        .await
        .unwrap();
    sup.write_stdin(&id, b"abc\n").await.unwrap();
    sup.close_stdin(&id).await.unwrap();
    assert_eq!(sup.wait(&id).await.unwrap().state, ProcessState::Exited);
    assert_eq!(text(&sup, &id).await, "abc\n");
    assert!(matches!(
        sup.write_stdin(&id, b"x").await,
        Err(SupervisorError::NotRunning)
    ));
}

#[tokio::test]
async fn arguments_are_never_interpreted_by_a_shell() {
    let sup = sup();
    let id = sup
        .spawn(
            SpawnRequest::new(ProcessType::Cli, "/bin/echo")
                .args(["a; touch /tmp/never $HOME `x`"]),
        )
        .await
        .unwrap();
    sup.wait(&id).await.unwrap();
    assert_eq!(text(&sup, &id).await, "a; touch /tmp/never $HOME `x`\n");
}

#[tokio::test]
async fn the_environment_is_scrubbed_and_extended() {
    std::env::set_var("MLS_HOST_SECRET", "leak");
    let sup = sup();
    let id = sup
        .spawn(SpawnRequest::new(ProcessType::Cli, "/usr/bin/env").env("MLS_INJECTED", "yes"))
        .await
        .unwrap();
    sup.wait(&id).await.unwrap();
    let out = text(&sup, &id).await;
    assert!(out.contains("MLS_INJECTED=yes"));
    assert!(!out.contains("MLS_HOST_SECRET"));
}

#[tokio::test]
async fn the_working_directory_is_used() {
    let dir = tempfile::tempdir().unwrap();
    let want = std::fs::canonicalize(dir.path()).unwrap();
    let sup = sup();
    let id = sup.spawn(sh("pwd").cwd(dir.path())).await.unwrap();
    sup.wait(&id).await.unwrap();
    assert_eq!(text(&sup, &id).await.trim(), want.to_str().unwrap());
}

#[tokio::test]
async fn a_process_that_cannot_start_is_recorded_as_failed() {
    let sup = sup();
    let error = sup
        .spawn(SpawnRequest::new(ProcessType::Cli, "/no/such/program"))
        .await
        .unwrap_err();
    assert!(matches!(error, SupervisorError::Spawn(_)));
    let failed = sup
        .list()
        .into_iter()
        .find(|i| i.state == ProcessState::Failed)
        .unwrap();
    assert!(matches!(
        failed.exit_reason,
        Some(ExitReason::StartFailed { .. })
    ));
    assert!(failed.pid.is_none());
}

#[tokio::test]
async fn bad_requests_are_refused_before_anything_starts() {
    let sup = sup();
    for request in [
        SpawnRequest::new(ProcessType::Cli, ""),
        SpawnRequest::new(ProcessType::Cli, "/bin/echo").args(["a\0b"]),
        SpawnRequest::new(ProcessType::Cli, "/bin/echo").cwd("/definitely/not/here"),
        SpawnRequest::new(ProcessType::Cli, "/bin/echo").env("A=B", "x"),
    ] {
        assert!(matches!(
            sup.spawn(request).await,
            Err(SupervisorError::Invalid(_))
        ));
    }
    assert!(sup.list().is_empty());
}

#[tokio::test]
async fn stopping_ends_the_whole_tree_not_just_the_parent() {
    let sup = sup();
    let id = sup.spawn(sh("sleep 300 & echo $!; wait")).await.unwrap();
    let child = first_number(&sup, &id).await;
    assert!(alive(child));
    sup.stop(&id).unwrap();
    let done = sup.wait(&id).await.unwrap();
    assert_eq!(done.state, ProcessState::Cancelled);
    assert_eq!(done.exit_reason, Some(ExitReason::Requested));
    assert!(gone(child).await, "the grandchild was left running");
}

#[cfg(unix)]
#[tokio::test]
async fn an_interrupt_reaches_the_program_without_ending_it() {
    let sup = sup();
    // Prints when it gets SIGINT and keeps going; a finished or unknown process cannot be interrupted.
    let id = sup
        .spawn(sh(
            "trap 'echo got-interrupt' INT; echo ready; while true; do sleep 0.1; done",
        ))
        .await
        .unwrap();
    for _ in 0..100 {
        if text(&sup, &id).await.contains("ready") {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    sup.interrupt(&id).unwrap();
    for _ in 0..100 {
        if text(&sup, &id).await.contains("got-interrupt") {
            break;
        }
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    }
    assert!(text(&sup, &id).await.contains("got-interrupt"));
    assert!(sup.interrupt("nope").is_err());
    sup.stop(&id).unwrap();
    sup.wait(&id).await.unwrap();
    assert!(
        sup.interrupt(&id).is_err(),
        "a finished process cannot be interrupted"
    );
}

#[tokio::test]
async fn a_process_that_ignores_the_gentle_signal_is_killed_after_the_grace_period() {
    let sup = sup();
    let id = sup
        .spawn(sh("trap '' TERM; sleep 300 & wait").grace(Duration::from_millis(300)))
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(200)).await;
    let started = Instant::now();
    sup.stop(&id).unwrap();
    let done = sup.wait(&id).await.unwrap();
    assert_eq!(done.state, ProcessState::Cancelled);
    assert!(started.elapsed() < Duration::from_secs(4));
}

#[tokio::test]
async fn a_timeout_cancels_and_says_so() {
    let sup = sup();
    let id = sup
        .spawn(sh("sleep 300").timeout(Duration::from_millis(250)))
        .await
        .unwrap();
    let done = sup.wait(&id).await.unwrap();
    assert_eq!(
        (done.state, done.exit_reason),
        (ProcessState::Cancelled, Some(ExitReason::TimedOut))
    );
}

#[tokio::test]
async fn dying_to_a_signal_nobody_sent_is_a_crash() {
    let sup = sup();
    let id = sup.spawn(sh("kill -9 $$")).await.unwrap();
    let done = sup.wait(&id).await.unwrap();
    assert_eq!(done.state, ProcessState::Crashed);
    assert_eq!(done.exit_reason, Some(ExitReason::Signal { number: 9 }));
    assert_eq!(done.exit_code, None);
}

#[tokio::test]
async fn children_left_behind_by_a_finished_process_are_cleaned_up() {
    let sup = sup();
    let id = sup.spawn(sh("sleep 300 & echo $!")).await.unwrap();
    sup.wait(&id).await.unwrap();
    let child = first_number(&sup, &id).await;
    assert!(gone(child).await);
}

#[tokio::test]
async fn endless_output_stays_within_the_buffer_and_never_blocks_the_process() {
    let sup = Supervisor::new(Config {
        output_bytes: 64 * 1024,
        ..Config::default()
    });
    let id = sup
        .spawn(SpawnRequest::new(ProcessType::Cli, "/usr/bin/yes"))
        .await
        .unwrap();
    // A subscriber that never reads.
    let (_replay, _stalled) = sup.subscribe(&id).unwrap();
    tokio::time::sleep(Duration::from_millis(600)).await;
    let info = sup.get(&id).unwrap();
    assert_eq!(info.state, ProcessState::Running);
    assert!(info.dropped_bytes > 0, "output should have been dropped");
    let (replay, _) = sup.subscribe(&id).unwrap();
    let kept: usize = replay.iter().map(|c| c.data.len()).sum();
    assert!(kept <= 64 * 1024 + 8 * 1024, "kept {kept} bytes");
    sup.stop(&id).unwrap();
    assert_eq!(sup.wait(&id).await.unwrap().state, ProcessState::Cancelled);
}

#[tokio::test]
async fn a_late_subscriber_gets_what_it_missed_then_what_follows() {
    let sup = sup();
    let id = sup
        .spawn(sh("echo one; sleep 0.4; echo two"))
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(200)).await;
    let (replay, mut live) = sup.subscribe(&id).unwrap();
    assert_eq!(String::from_utf8_lossy(&replay[0].data), "one\n");
    let next = tokio::time::timeout(Duration::from_secs(3), live.recv())
        .await
        .unwrap()
        .unwrap();
    assert_eq!(String::from_utf8_lossy(&next.data), "two\n");
    assert_eq!(next.seq, replay.last().unwrap().seq + 1);
}

#[tokio::test]
async fn output_is_also_written_to_the_log_file() {
    let dir = tempfile::tempdir().unwrap();
    let log = dir.path().join("logs").join("p.log");
    let sup = sup();
    let mut request = sh("echo logged");
    request.log_path = Some(log.clone());
    let id = sup.spawn(request).await.unwrap();
    sup.wait(&id).await.unwrap();
    assert_eq!(std::fs::read_to_string(log).unwrap(), "logged\n");
}

#[tokio::test]
async fn a_terminal_runs_an_interactive_shell() {
    let sup = sup();
    let request =
        SpawnRequest::new(ProcessType::Shell, "/bin/sh").io(Io::Pty { rows: 24, cols: 80 });
    let id = sup.spawn(request).await.unwrap();
    assert!(sup.get(&id).unwrap().interactive);
    sup.write_stdin(&id, b"echo pty-$((6*7))\n").await.unwrap();
    let mut seen = String::new();
    for _ in 0..100 {
        seen = text(&sup, &id).await;
        if seen.contains("pty-42") {
            break;
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    assert!(seen.contains("pty-42"), "got {seen:?}");
    sup.resize(&id, 40, 120).unwrap();
    sup.write_stdin(&id, b"stty size\n").await.unwrap();
    for _ in 0..100 {
        seen = text(&sup, &id).await;
        if seen.contains("40 120") {
            break;
        }
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
    assert!(
        seen.contains("40 120"),
        "the terminal was not resized: {seen:?}"
    );
    sup.stop(&id).unwrap();
    assert_eq!(sup.wait(&id).await.unwrap().state, ProcessState::Cancelled);
}

#[tokio::test]
async fn resizing_a_plain_process_is_refused() {
    let sup = sup();
    let id = sup.spawn(sh("sleep 5")).await.unwrap();
    assert!(matches!(
        sup.resize(&id, 10, 10),
        Err(SupervisorError::Unsupported(_))
    ));
    sup.kill(&id).unwrap();
    sup.wait(&id).await.unwrap();
}

#[tokio::test]
async fn shutdown_stops_everything() {
    let sup = sup();
    let a = sup.spawn(sh("sleep 300")).await.unwrap();
    let b = sup
        .spawn(sh("trap '' TERM; sleep 300 & wait"))
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(200)).await;
    sup.shutdown(Duration::from_secs(2)).await;
    for id in [a, b] {
        assert!(sup.get(&id).unwrap().state.is_terminal());
    }
}

#[tokio::test]
async fn unknown_ids_are_reported() {
    let sup = sup();
    assert!(matches!(sup.get("nope"), Err(SupervisorError::NotFound(_))));
    assert!(matches!(
        sup.stop("nope"),
        Err(SupervisorError::NotFound(_))
    ));
}

#[test]
fn the_state_table_refuses_nonsense() {
    use ProcessState::*;
    assert!(
        Created.can_become(Starting) && Starting.can_become(Running) && Running.can_become(Exited)
    );
    for terminal in [Exited, Failed, Cancelled, Crashed] {
        for next in [Created, Starting, Running, Stopping, Exited] {
            assert!(!terminal.can_become(next), "{terminal:?} -> {next:?}");
        }
    }
    assert!(!Created.can_become(Running));
    assert!(!Running.can_become(Starting));
    assert!(Exited.is_terminal() && !Stopping.is_terminal());
}

// -- the registry across restarts ---------------------------------------------

#[derive(Default)]
struct MemoryStore(Mutex<std::collections::HashMap<String, ProcessInfo>>);

#[async_trait]
impl ProcessStore for MemoryStore {
    async fn upsert(&self, info: &ProcessInfo) {
        self.0.lock().unwrap().insert(info.id.clone(), info.clone());
    }
    async fn load_unfinished(&self) -> Vec<ProcessInfo> {
        self.0
            .lock()
            .unwrap()
            .values()
            .filter(|i| !i.state.is_terminal())
            .cloned()
            .collect()
    }
}

#[tokio::test]
async fn every_state_change_reaches_the_store() {
    let store = Arc::new(MemoryStore::default());
    let sup = Supervisor::with_store(Config::default(), store.clone());
    let id = sup.spawn(sh("echo x")).await.unwrap();
    sup.wait(&id).await.unwrap();
    for _ in 0..50 {
        if store.0.lock().unwrap().get(&id).map(|i| i.state) == Some(ProcessState::Exited) {
            return;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    panic!("the store did not get the final state");
}

#[tokio::test]
async fn after_a_restart_a_dead_process_is_a_crash_and_a_live_one_is_adopted() {
    let store = Arc::new(MemoryStore::default());
    // The previous run's processes: one still alive in a group of its own, one gone.
    let live = tokio::process::Command::new("/bin/sleep")
        .arg("300")
        .process_group(0)
        .spawn()
        .unwrap();
    let live_pid = live.id().unwrap();
    // This test is the parent, so it collects the process when it ends (after a
    // real restart, the system does that).
    let mut live = live;
    tokio::spawn(async move {
        let _ = live.wait().await;
    });
    let base = |id: &str, pid: u32, at: Option<f64>| ProcessInfo {
        id: id.into(),
        parent_id: None,
        pid: Some(pid),
        pid_started_at: at,
        process_type: ProcessType::Training,
        command: "x".into(),
        args: vec![],
        working_directory: None,
        environment_profile: None,
        owner_project_id: None,
        owner_job_id: None,
        backend: Backend::Local,
        state: ProcessState::Running,
        exit_code: None,
        exit_reason: None,
        created_at: 1,
        started_at: Some(1),
        exited_at: None,
        interactive: false,
        log_path: None,
        usage: None,
        dropped_bytes: 0,
    };
    let started = crate::supervisor::process_start_time(live_pid);
    store.upsert(&base("live", live_pid, started)).await;
    store.upsert(&base("dead", 999_999, Some(1.0))).await;
    // A pid that is alive but is not the same process (wrong start time).
    store.upsert(&base("reused", live_pid, Some(5.0))).await;

    let sup = Supervisor::with_store(Config::default(), store.clone());
    let mut found = reconcile(&sup, store.as_ref()).await;
    found.sort_by(|a, b| a.id.cmp(&b.id));
    assert_eq!(
        found,
        vec![
            Reconciled {
                id: "dead".into(),
                still_running: false
            },
            Reconciled {
                id: "live".into(),
                still_running: true
            },
            Reconciled {
                id: "reused".into(),
                still_running: false
            },
        ]
    );
    let dead = sup.get("dead").unwrap();
    assert_eq!(
        (dead.state, dead.exit_reason),
        (ProcessState::Crashed, Some(ExitReason::HostRestarted))
    );
    assert_eq!(sup.get("reused").unwrap().state, ProcessState::Crashed);
    assert_eq!(sup.get("live").unwrap().state, ProcessState::Unknown);
    assert!(alive(live_pid));

    // The adopted process can still be stopped.
    sup.stop("live").unwrap();
    let ended = tokio::time::timeout(Duration::from_secs(5), sup.wait("live"))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(ended.state, ProcessState::Cancelled);
    assert!(gone(live_pid).await);
}

#[tokio::test]
async fn waiting_after_the_process_has_ended_returns_at_once() {
    let sup = sup();
    let id = sup.spawn(sh("true")).await.unwrap();
    tokio::time::sleep(Duration::from_millis(500)).await;
    let done = tokio::time::timeout(Duration::from_secs(1), sup.wait(&id))
        .await
        .unwrap()
        .unwrap();
    assert_eq!(done.state, ProcessState::Exited);
}

#[tokio::test]
async fn stopping_works_from_a_thread_that_has_no_runtime() {
    // A desktop shell runs some commands on its main thread, which has no async runtime: stop, stop_within and
    // kill must not need the caller to have one.
    let sup = sup();
    let id = sup.spawn(sh("sleep 30")).await.unwrap();
    let other = sup.spawn(sh("sleep 30")).await.unwrap();
    let third = sup.spawn(sh("trap '' TERM; sleep 30")).await.unwrap();
    let (s, a, b, c) = (sup.clone(), id.clone(), other.clone(), third.clone());
    std::thread::spawn(move || {
        assert!(
            tokio::runtime::Handle::try_current().is_err(),
            "this thread has no runtime"
        );
        s.stop(&a).unwrap();
        s.stop_within(&b, Duration::from_secs(1)).unwrap();
        s.stop_within(&c, Duration::from_millis(300)).unwrap();
    })
    .join()
    .expect("stopping from a thread without a runtime must not panic");
    for process in [&id, &other, &third] {
        let info = sup.wait(process).await.unwrap();
        assert!(info.state.is_terminal(), "{process}: {:?}", info.state);
    }
}
