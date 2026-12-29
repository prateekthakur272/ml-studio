use crate::*;

async fn core() -> Core {
    Core::in_memory().await.unwrap()
}

fn code<T: std::fmt::Debug>(r: Result<T>) -> ErrorCode {
    r.unwrap_err().code
}

#[tokio::test]
async fn a_new_project_makes_its_folder_and_is_listed() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().join("my project");
    let project = core
        .projects
        .create("  Faces  ", root.to_str().unwrap())
        .await
        .unwrap();
    assert_eq!(project.name, "Faces");
    assert!(root.join(".mlstudio").is_dir());
    let listed = core.projects.list().await.unwrap();
    assert_eq!(listed, vec![project]);
}

#[tokio::test]
async fn a_folder_cannot_be_made_a_project_twice() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().to_str().unwrap();
    core.projects.create("a", root).await.unwrap();
    assert_eq!(
        code(core.projects.create("b", root).await),
        ErrorCode::AlreadyExists
    );
}

#[tokio::test]
async fn names_and_paths_are_checked() {
    let core = core().await;
    for bad in ["", "   ", "two\nlines", &"x".repeat(121)] {
        assert_eq!(
            code(core.projects.create(bad, "/tmp/x").await),
            ErrorCode::InvalidRequest
        );
    }
    assert_eq!(
        code(core.projects.create("a", "relative/dir").await),
        ErrorCode::InvalidRequest
    );
    assert_eq!(
        code(core.projects.create("a", "/tmp/../etc/x").await),
        ErrorCode::InvalidRequest
    );
}

#[tokio::test]
async fn opening_an_existing_folder_registers_it_once() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let root = dir.path().to_str().unwrap();
    let first = core.projects.open(root).await.unwrap();
    let again = core.projects.open(root).await.unwrap();
    assert_eq!(first.id, again.id);
    assert_eq!(core.projects.list().await.unwrap().len(), 1);
    assert!(dir.path().join(".mlstudio").is_dir());
}

#[tokio::test]
async fn opening_something_that_is_not_a_folder_fails() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("f.txt");
    std::fs::write(&file, "x").unwrap();
    assert_eq!(
        code(core.projects.open(file.to_str().unwrap()).await),
        ErrorCode::InvalidRequest
    );
    let missing = dir.path().join("none");
    assert_eq!(
        code(core.projects.open(missing.to_str().unwrap()).await),
        ErrorCode::NotFound
    );
}

#[tokio::test]
async fn recent_projects_come_first() {
    let core = core().await;
    let (a, b) = (tempfile::tempdir().unwrap(), tempfile::tempdir().unwrap());
    let first = core
        .projects
        .open(a.path().to_str().unwrap())
        .await
        .unwrap();
    let second = core
        .projects
        .open(b.path().to_str().unwrap())
        .await
        .unwrap();
    std::thread::sleep(std::time::Duration::from_millis(5));
    core.projects.touch(&first.id).await.unwrap();
    let ids: Vec<_> = core
        .projects
        .list()
        .await
        .unwrap()
        .into_iter()
        .map(|p| p.id)
        .collect();
    assert_eq!(ids, vec![first.id, second.id]);
}

#[tokio::test]
async fn rename_and_remove_keep_the_folder() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let project = core
        .projects
        .open(dir.path().to_str().unwrap())
        .await
        .unwrap();
    let renamed = core.projects.rename(&project.id, "New").await.unwrap();
    assert_eq!(renamed.name, "New");
    assert_eq!(
        code(core.projects.rename("nope", "x").await),
        ErrorCode::NotFound
    );
    core.projects.remove(&project.id).await.unwrap();
    assert!(core.projects.list().await.unwrap().is_empty());
    assert!(dir.path().join(".mlstudio").is_dir());
}

#[tokio::test]
async fn settings_default_then_persist_and_validate() {
    let core = core().await;
    assert_eq!(core.settings.get().await.unwrap(), AppSettings::default());
    let mut changed = AppSettings {
        theme: Theme::Dark,
        editor_font_size: 16,
        ..Default::default()
    };
    core.settings.set(&changed).await.unwrap();
    assert_eq!(core.settings.get().await.unwrap(), changed);
    changed.editor_font_size = 3;
    assert_eq!(
        code(core.settings.set(&changed).await),
        ErrorCode::InvalidRequest
    );
    // the rejected value was not stored
    assert_eq!(core.settings.get().await.unwrap().editor_font_size, 16);
}

#[tokio::test]
async fn workspace_state_round_trips_and_is_removed_with_the_project() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let project = core
        .projects
        .open(dir.path().to_str().unwrap())
        .await
        .unwrap();
    assert_eq!(core.workspaces.load(&project.id).await.unwrap(), None);
    core.workspaces
        .save(&project.id, r#"{"left":260}"#)
        .await
        .unwrap();
    core.workspaces
        .save(&project.id, r#"{"left":300}"#)
        .await
        .unwrap();
    assert_eq!(
        core.workspaces.load(&project.id).await.unwrap().as_deref(),
        Some(r#"{"left":300}"#)
    );
    assert_eq!(
        code(core.workspaces.save(&project.id, "not json").await),
        ErrorCode::InvalidRequest
    );
    assert_eq!(
        code(core.workspaces.save("ghost", "{}").await),
        ErrorCode::NotFound
    );
    core.projects.remove(&project.id).await.unwrap();
    assert_eq!(core.workspaces.load(&project.id).await.unwrap(), None);
}

#[tokio::test]
async fn the_database_file_survives_a_restart() {
    let dir = tempfile::tempdir().unwrap();
    let file = dir.path().join("data").join("studio.db");
    let project_dir = tempfile::tempdir().unwrap();
    let id = {
        let core = Core::open(&file).await.unwrap();
        core.projects
            .open(project_dir.path().to_str().unwrap())
            .await
            .unwrap()
            .id
    };
    let core = Core::open(&file).await.unwrap();
    assert_eq!(core.projects.get(&id).await.unwrap().id, id);
}

#[test]
fn export_bindings() {
    // Writing the TypeScript types happens as ts-rs runs its generated tests;
    // this keeps `cargo test export_bindings` selecting something that exists.
}

#[tokio::test]
async fn process_records_are_kept_and_unfinished_ones_found() {
    use supervisor::*;
    let core = core().await;
    let make = |id: &str, state: ProcessState, project: &str, at: i64| ProcessInfo {
        id: id.into(),
        parent_id: None,
        pid: Some(1),
        pid_started_at: None,
        process_type: ProcessType::Cli,
        command: "x".into(),
        args: vec![],
        working_directory: None,
        environment_profile: None,
        owner_project_id: Some(project.into()),
        owner_job_id: None,
        backend: Backend::Local,
        state,
        exit_code: None,
        exit_reason: None,
        created_at: at,
        started_at: None,
        exited_at: None,
        interactive: false,
        log_path: None,
        usage: None,
        dropped_bytes: 0,
    };
    core.processes
        .upsert(&make("a", ProcessState::Running, "p1", 1))
        .await;
    core.processes
        .upsert(&make("b", ProcessState::Exited, "p1", 2))
        .await;
    core.processes
        .upsert(&make("c", ProcessState::Running, "p2", 3))
        .await;
    core.processes
        .upsert(&make("a", ProcessState::Cancelled, "p1", 1))
        .await;
    let unfinished: Vec<_> = core
        .processes
        .load_unfinished()
        .await
        .into_iter()
        .map(|i| i.id)
        .collect();
    assert_eq!(unfinished, vec!["c".to_string()]);
    let history: Vec<_> = core
        .processes
        .history("p1", 10)
        .await
        .unwrap()
        .into_iter()
        .map(|i| i.id)
        .collect();
    assert_eq!(history, vec!["b".to_string(), "a".to_string()]);
}

#[tokio::test]
async fn the_interpreter_choice_is_kept_per_project_and_follows_the_project() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let project = core
        .projects
        .open(dir.path().to_str().unwrap())
        .await
        .unwrap();
    assert_eq!(core.interpreters.get(&project.id).await.unwrap(), None);
    let choice = InterpreterChoice {
        path: "/p/.venv/bin/python".into(),
        kind: "venv".into(),
    };
    core.interpreters.set(&project.id, &choice).await.unwrap();
    let other = InterpreterChoice {
        path: "/x/python3".into(),
        kind: "system".into(),
    };
    core.interpreters.set(&project.id, &other).await.unwrap();
    assert_eq!(
        core.interpreters.get(&project.id).await.unwrap(),
        Some(other)
    );
    assert_eq!(
        code(core.interpreters.set("ghost", &choice).await),
        ErrorCode::NotFound
    );
    assert_eq!(
        code(
            core.interpreters
                .set(
                    &project.id,
                    &InterpreterChoice {
                        path: "".into(),
                        kind: "x".into()
                    }
                )
                .await
        ),
        ErrorCode::InvalidRequest
    );
    core.projects.remove(&project.id).await.unwrap();
    assert_eq!(core.interpreters.get(&project.id).await.unwrap(), None);
}

#[tokio::test]
async fn a_notebook_is_trusted_by_its_exact_content() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let project = core
        .projects
        .open(dir.path().to_str().unwrap())
        .await
        .unwrap();
    let t = &core.notebook_trust;
    assert!(!t.is_trusted(&project.id, "a.ipynb", b"{}").await.unwrap());
    assert!(!t.was_trusted(&project.id, "a.ipynb").await.unwrap());
    t.trust(&project.id, "a.ipynb", b"{}").await.unwrap();
    assert!(t.is_trusted(&project.id, "a.ipynb", b"{}").await.unwrap());
    assert!(
        !t.is_trusted(&project.id, "a.ipynb", b"{\"changed\":1}")
            .await
            .unwrap(),
        "changed content is not trusted"
    );
    assert!(
        !t.is_trusted(&project.id, "b.ipynb", b"{}").await.unwrap(),
        "another notebook is not trusted"
    );
    assert!(t.was_trusted(&project.id, "a.ipynb").await.unwrap());
    // Trusting again with the saved content replaces the old trust.
    t.trust(&project.id, "a.ipynb", b"{\"changed\":1}")
        .await
        .unwrap();
    assert!(t
        .is_trusted(&project.id, "a.ipynb", b"{\"changed\":1}")
        .await
        .unwrap());
    assert!(!t.is_trusted(&project.id, "a.ipynb", b"{}").await.unwrap());
    t.revoke(&project.id, "a.ipynb").await.unwrap();
    assert!(!t.was_trusted(&project.id, "a.ipynb").await.unwrap());
    assert_eq!(
        code(t.trust("ghost", "a.ipynb", b"{}").await),
        ErrorCode::NotFound
    );
    t.trust(&project.id, "a.ipynb", b"{}").await.unwrap();
    core.projects.remove(&project.id).await.unwrap();
    assert!(
        !t.was_trusted(&project.id, "a.ipynb").await.unwrap(),
        "trust goes with the project"
    );
}

async fn project_with_run(core: &Core) -> (String, tempfile::TempDir, Run) {
    let dir = tempfile::tempdir().unwrap();
    let project = core
        .projects
        .create("p", dir.path().to_str().unwrap())
        .await
        .unwrap();
    let run = core
        .runs
        .create(NewRun {
            id: "r1",
            project_id: &project.id,
            kind: "train",
            name: " first ",
            config: &serde_json::json!({"epochs": 3}),
            run_dir: "/x/runs/r1",
            resumed_from: None,
        })
        .await
        .unwrap();
    (project.id, dir, run)
}

#[tokio::test]
async fn a_run_collects_metrics_in_order_and_ends_once() {
    let core = core().await;
    let (pid, _dir, run) = project_with_run(&core).await;
    assert_eq!(run.name, "first");
    assert_eq!(run.status, "running");
    for epoch in 1..=3 {
        core.runs
            .append_metric(
                "r1",
                &serde_json::json!({"epoch": epoch, "loss": 1.0 / epoch as f64}),
            )
            .await
            .unwrap();
    }
    core.runs.set_progress("r1", 0.5).await.unwrap();
    let mid = core.runs.get("r1").await.unwrap();
    assert_eq!(mid.metrics.as_array().unwrap().len(), 3);
    assert_eq!(mid.metrics[2]["epoch"], 3);
    assert_eq!(mid.progress, 0.5);

    let first = core
        .runs
        .finish("r1", "cancelled", None, None, &serde_json::json!({}))
        .await
        .unwrap();
    let second = core
        .runs
        .finish("r1", "failed", None, Some("late"), &serde_json::json!({}))
        .await
        .unwrap();
    assert!(first && !second, "the first ending wins");
    let done = core.runs.get("r1").await.unwrap();
    assert_eq!(done.status, "cancelled");
    assert!(done.finished_at.is_some() && done.error.is_none());
    assert_eq!(core.runs.list(&pid).await.unwrap().len(), 1);
}

#[tokio::test]
async fn a_completed_run_keeps_its_output_and_a_running_one_cannot_be_deleted() {
    let core = core().await;
    let (_pid, _dir, _run) = project_with_run(&core).await;
    assert_eq!(
        code(core.runs.delete("r1").await),
        ErrorCode::InvalidRequest
    );
    core.runs
        .finish(
            "r1",
            "completed",
            Some("/x/best.onnx"),
            None,
            &serde_json::json!({"acc": 0.9}),
        )
        .await
        .unwrap();
    let done = core.runs.get("r1").await.unwrap();
    assert_eq!(done.output.as_deref(), Some("/x/best.onnx"));
    assert_eq!(done.progress, 1.0);
    assert_eq!(done.details["acc"], 0.9);
    core.runs.delete("r1").await.unwrap();
    assert_eq!(code(core.runs.get("r1").await), ErrorCode::NotFound);
}

#[tokio::test]
async fn the_log_keeps_only_its_tail_and_interrupted_runs_fail_at_start() {
    let core = core().await;
    let (_pid, _dir, _run) = project_with_run(&core).await;
    for i in 0..2000 {
        core.runs
            .append_log("r1", &format!("line {i} é padding padding"))
            .await
            .unwrap();
    }
    let run = core.runs.get("r1").await.unwrap();
    assert!(run.log_tail.len() <= 16 * 1024);
    assert!(run.log_tail.ends_with("line 1999 é padding padding\n"));
    assert_eq!(core.runs.fail_interrupted().await.unwrap(), 1);
    let run = core.runs.get("r1").await.unwrap();
    assert_eq!(run.status, "failed");
    assert_eq!(core.runs.fail_interrupted().await.unwrap(), 0);
}

#[tokio::test]
async fn runs_are_checked_and_follow_their_project() {
    let core = core().await;
    let bad = core
        .runs
        .create(NewRun {
            id: "x",
            project_id: "nope",
            kind: "train",
            name: "n",
            config: &serde_json::json!({}),
            run_dir: "/x",
            resumed_from: None,
        })
        .await;
    assert_eq!(code(bad), ErrorCode::NotFound);
    let (pid, _dir, _run) = project_with_run(&core).await;
    let kind = core
        .runs
        .create(NewRun {
            id: "y",
            project_id: &pid,
            kind: "bogus",
            name: "n",
            config: &serde_json::json!({}),
            run_dir: "/x",
            resumed_from: None,
        })
        .await;
    assert_eq!(code(kind), ErrorCode::InvalidRequest);
    core.projects.remove(&pid).await.unwrap();
    assert_eq!(code(core.runs.get("r1").await), ErrorCode::NotFound);
}

#[tokio::test]
async fn a_workflow_run_keeps_its_latest_state_and_ends_once() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let project = core
        .projects
        .create("p", dir.path().to_str().unwrap())
        .await
        .unwrap();
    let def = serde_json::json!({"name": "flow", "steps": []});
    let run = core
        .workflow_runs
        .create(
            "w1",
            &project.id,
            "flow",
            &def,
            &serde_json::json!({"steps": 1}),
        )
        .await
        .unwrap();
    assert_eq!(run.status, "running");
    core.workflow_runs
        .update("w1", "running", &serde_json::json!({"steps": 2}))
        .await
        .unwrap();
    core.workflow_runs
        .update("w1", "failed", &serde_json::json!({"steps": 3}))
        .await
        .unwrap();
    core.workflow_runs
        .update("w1", "completed", &serde_json::json!({"steps": 4}))
        .await
        .unwrap();
    let done = core.workflow_runs.get("w1").await.unwrap();
    assert_eq!(
        (done.status.as_str(), done.state["steps"].as_i64()),
        ("failed", Some(3))
    );
    assert!(done.finished_at.is_some());
    assert_eq!(done.definition["name"], "flow");
    assert_eq!(core.workflow_runs.list(&project.id).await.unwrap().len(), 1);
}

#[tokio::test]
async fn interrupted_workflow_runs_fail_at_start_and_follow_their_project() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let project = core
        .projects
        .create("p", dir.path().to_str().unwrap())
        .await
        .unwrap();
    let none = serde_json::json!({});
    core.workflow_runs
        .create("w1", &project.id, "f", &none, &none)
        .await
        .unwrap();
    assert_eq!(core.workflow_runs.fail_interrupted().await.unwrap(), 1);
    assert_eq!(core.workflow_runs.get("w1").await.unwrap().status, "failed");
    assert_eq!(
        code(
            core.workflow_runs
                .create("w2", "nope", "f", &none, &none)
                .await
        ),
        ErrorCode::NotFound
    );
    core.projects.remove(&project.id).await.unwrap();
    assert_eq!(
        code(core.workflow_runs.get("w1").await),
        ErrorCode::NotFound
    );
}

async fn register(core: &Core, pid: &str, id: &str, name: &str) -> Result<ModelVersion> {
    core.models
        .create(NewVersion {
            id,
            project_id: pid,
            name,
            file_name: "m.onnx",
            sha256: "abc",
            size_bytes: 5,
            tags: &["fast".to_string()],
            notes: "first",
            source_run_id: Some("r1"),
            metrics: &serde_json::json!({"val_acc": 0.9}),
        })
        .await
}

async fn project(core: &Core) -> (String, tempfile::TempDir) {
    let dir = tempfile::tempdir().unwrap();
    let p = core
        .projects
        .create("p", dir.path().to_str().unwrap())
        .await
        .unwrap();
    (p.id, dir)
}

#[tokio::test]
async fn versions_are_numbered_per_name_and_numbers_are_never_reused() {
    let core = core().await;
    let (pid, _d) = project(&core).await;
    assert_eq!(register(&core, &pid, "a1", "cls").await.unwrap().version, 1);
    assert_eq!(register(&core, &pid, "a2", "cls").await.unwrap().version, 2);
    assert_eq!(
        register(&core, &pid, "b1", "other").await.unwrap().version,
        1
    );
    core.models.delete("a2").await.unwrap();
    // Version 2 was deleted: its number is not given to the next file.
    assert_eq!(register(&core, &pid, "a3", "cls").await.unwrap().version, 3);
    let listed = core.models.list(&pid).await.unwrap();
    assert_eq!(
        listed
            .iter()
            .map(|m| (m.name.as_str(), m.version))
            .collect::<Vec<_>>(),
        vec![("cls", 3), ("cls", 1), ("other", 1)]
    );
    let first = &listed[1];
    assert_eq!(
        (
            first.tags.clone(),
            first.notes.as_str(),
            first.source_run_id.as_deref()
        ),
        (vec!["fast".to_string()], "first", Some("r1"))
    );
    assert_eq!(first.metrics["val_acc"], 0.9);
    assert_eq!(first.stage, "none");
}

#[tokio::test]
async fn only_one_version_of_a_name_is_in_production() {
    let core = core().await;
    let (pid, _d) = project(&core).await;
    register(&core, &pid, "a1", "cls").await.unwrap();
    register(&core, &pid, "a2", "cls").await.unwrap();
    register(&core, &pid, "b1", "other").await.unwrap();
    core.models.set_stage("a1", "production").await.unwrap();
    core.models.set_stage("b1", "production").await.unwrap();
    core.models.set_stage("a2", "production").await.unwrap();
    assert_eq!(core.models.get("a1").await.unwrap().stage, "archived");
    assert_eq!(core.models.get("a2").await.unwrap().stage, "production");
    assert_eq!(
        core.models.get("b1").await.unwrap().stage,
        "production",
        "another name is untouched"
    );
    assert_eq!(
        code(core.models.set_stage("a2", "live").await),
        ErrorCode::InvalidRequest
    );
    assert_eq!(
        code(core.models.delete("a2").await),
        ErrorCode::InvalidRequest
    );
    core.models.set_stage("a2", "staging").await.unwrap();
    core.models.delete("a2").await.unwrap();
}

#[tokio::test]
async fn tags_and_notes_are_checked_and_updated() {
    let core = core().await;
    let (pid, _d) = project(&core).await;
    register(&core, &pid, "a1", "cls").await.unwrap();
    let ok = core
        .models
        .update("a1", &["v2".into(), "edge.device".into()], "better")
        .await
        .unwrap();
    assert_eq!(
        (ok.tags, ok.notes),
        (
            vec!["v2".to_string(), "edge.device".to_string()],
            "better".to_string()
        )
    );
    for bad in [
        vec!["has space".to_string()],
        vec!["".to_string()],
        vec!["a".to_string(), "a".to_string()],
        (0..11).map(|i| format!("t{i}")).collect(),
    ] {
        assert_eq!(
            code(core.models.update("a1", &bad, "").await),
            ErrorCode::InvalidRequest,
            "{bad:?}"
        );
    }
    assert_eq!(
        code(core.models.update("a1", &[], &"x".repeat(4001)).await),
        ErrorCode::InvalidRequest
    );
    assert_eq!(
        code(core.models.update("nope", &[], "").await),
        ErrorCode::NotFound
    );
}

#[tokio::test]
async fn versions_follow_their_project() {
    let core = core().await;
    assert_eq!(
        code(register(&core, "nope", "a1", "cls").await),
        ErrorCode::NotFound
    );
    let (pid, _d) = project(&core).await;
    register(&core, &pid, "a1", "cls").await.unwrap();
    core.projects.remove(&pid).await.unwrap();
    assert_eq!(code(core.models.get("a1").await), ErrorCode::NotFound);
}

#[tokio::test]
async fn an_approval_covers_only_the_fingerprint_that_was_approved() {
    let core = core().await;
    let (pid, _d) = project(&core).await;
    assert!(!core.manifest_trust.is_trusted(&pid, "abc").await.unwrap());
    core.manifest_trust.trust(&pid, "abc").await.unwrap();
    assert!(core.manifest_trust.is_trusted(&pid, "abc").await.unwrap());
    assert!(
        !core.manifest_trust.is_trusted(&pid, "abd").await.unwrap(),
        "a different request is not approved"
    );
    core.manifest_trust.trust(&pid, "new").await.unwrap();
    assert!(
        !core.manifest_trust.is_trusted(&pid, "abc").await.unwrap(),
        "approving a new one replaces the old"
    );
    core.manifest_trust.revoke(&pid).await.unwrap();
    assert!(!core.manifest_trust.is_trusted(&pid, "new").await.unwrap());
}

#[tokio::test]
async fn approvals_are_per_project_and_go_with_it() {
    let core = core().await;
    let (a, _da) = project(&core).await;
    let dir = tempfile::tempdir().unwrap();
    let b = core
        .projects
        .create("other", dir.path().to_str().unwrap())
        .await
        .unwrap()
        .id;
    core.manifest_trust.trust(&a, "x").await.unwrap();
    assert!(!core.manifest_trust.is_trusted(&b, "x").await.unwrap());
    assert_eq!(
        code(core.manifest_trust.trust("nope", "x").await),
        ErrorCode::NotFound
    );
    core.projects.remove(&a).await.unwrap();
    assert!(!core.manifest_trust.is_trusted(&a, "x").await.unwrap());
}

#[tokio::test]
async fn run_paths_follow_a_moved_folder_and_only_that_folder() {
    let core = core().await;
    let (pid, _d) = project(&core).await;
    let make = |id: &'static str, dir: &'static str| {
        let (core, pid) = (core.clone(), pid.clone());
        async move {
            core.runs
                .create(NewRun {
                    id,
                    project_id: &pid,
                    kind: "evaluate",
                    name: id,
                    config: &serde_json::json!({}),
                    run_dir: dir,
                    resumed_from: None,
                })
                .await
                .unwrap();
        }
    };
    make("a", "/p/.mlstudio/runs/a").await;
    make("b", "/p/.mlstudio/runs-other/b").await;
    make("c", "/p/runs/c").await;
    let result = "/p/.mlstudio/runs/a/result.json";
    core.runs
        .finish("a", "completed", Some(result), None, &serde_json::json!({}))
        .await
        .unwrap();
    core.runs
        .finish(
            "b",
            "completed",
            Some("/p/models/m.onnx"),
            None,
            &serde_json::json!({}),
        )
        .await
        .unwrap();
    let changed = core
        .runs
        .rebase_paths(&pid, "/p/.mlstudio/runs", "/p/runs")
        .await
        .unwrap();
    assert_eq!(changed, 2, "the folder and the result inside it");
    let a = core.runs.get("a").await.unwrap();
    assert_eq!(
        (a.run_dir.as_str(), a.output.as_deref()),
        ("/p/runs/a", Some("/p/runs/a/result.json"))
    );
    assert_eq!(
        core.runs.get("b").await.unwrap().run_dir,
        "/p/.mlstudio/runs-other/b",
        "a sibling with the same start is not touched"
    );
    assert_eq!(
        core.runs.get("b").await.unwrap().output.as_deref(),
        Some("/p/models/m.onnx")
    );
    assert_eq!(core.runs.get("c").await.unwrap().run_dir, "/p/runs/c");
    assert_eq!(
        core.runs
            .rebase_paths(&pid, "/p/.mlstudio/runs", "/p/runs")
            .await
            .unwrap(),
        0,
        "done once"
    );
    assert_eq!(
        core.runs
            .rebase_paths("other-project", "/p/runs", "/q")
            .await
            .unwrap(),
        0
    );
}

#[tokio::test]
async fn permissions_to_read_outside_the_project_are_kept_per_project() {
    let core = core().await;
    let (a, _da) = project(&core).await;
    let dir = tempfile::tempdir().unwrap();
    let b = core
        .projects
        .create("other", dir.path().to_str().unwrap())
        .await
        .unwrap()
        .id;
    core.access.add(&a, "/data/faces").await.unwrap();
    core.access.add(&a, "/data/faces").await.unwrap();
    core.access.add(&a, "/models/m.onnx").await.unwrap();
    let listed: Vec<_> = core
        .access
        .list(&a)
        .await
        .unwrap()
        .into_iter()
        .map(|g| g.path)
        .collect();
    assert_eq!(listed, vec!["/data/faces", "/models/m.onnx"], "once each");
    assert!(
        core.access.list(&b).await.unwrap().is_empty(),
        "another project has none"
    );
    core.access.remove(&a, "/data/faces").await.unwrap();
    assert_eq!(core.access.list(&a).await.unwrap().len(), 1);
    for bad in ["", "relative/path", "/with\0nul"] {
        assert_eq!(
            code(core.access.add(&a, bad).await),
            ErrorCode::InvalidRequest,
            "{bad:?}"
        );
    }
    assert_eq!(
        code(core.access.add("nope", "/x").await),
        ErrorCode::NotFound
    );
    core.projects.remove(&a).await.unwrap();
    assert!(
        core.access.list(&a).await.unwrap().is_empty(),
        "they go with the project"
    );
}

#[tokio::test]
async fn datasets_are_mounted_by_name_per_project_and_mounting_again_moves_them() {
    let core = core().await;
    let (a, _da) = project(&core).await;
    let dir = tempfile::tempdir().unwrap();
    let b = core
        .projects
        .create("other", dir.path().to_str().unwrap())
        .await
        .unwrap()
        .id;
    core.datasets
        .mount(&a, "faces", "/data/faces")
        .await
        .unwrap();
    core.datasets.mount(&a, "Cars", "/data/cars").await.unwrap();
    core.datasets
        .mount(&b, "faces", "/elsewhere/faces")
        .await
        .unwrap();
    let listed: Vec<_> = core
        .datasets
        .list(&a)
        .await
        .unwrap()
        .into_iter()
        .map(|m| (m.name, m.path))
        .collect();
    assert_eq!(
        listed,
        vec![
            ("Cars".into(), "/data/cars".into()),
            ("faces".into(), "/data/faces".into())
        ],
        "by name, per project"
    );
    core.datasets
        .mount(&a, "faces", "/new/place")
        .await
        .unwrap();
    assert_eq!(
        core.datasets
            .list(&a)
            .await
            .unwrap()
            .iter()
            .find(|m| m.name == "faces")
            .unwrap()
            .path,
        "/new/place"
    );
    assert_eq!(
        core.datasets.list(&b).await.unwrap()[0].path,
        "/elsewhere/faces",
        "the other project is untouched"
    );
    core.datasets.unmount(&a, "faces").await.unwrap();
    assert_eq!(core.datasets.list(&a).await.unwrap().len(), 1);
    for bad in ["", "has space", "a/b", "..", &"x".repeat(41)] {
        assert_eq!(
            code(core.datasets.mount(&a, bad, "/x").await),
            ErrorCode::InvalidRequest,
            "{bad:?}"
        );
    }
    for bad in ["", "relative/path", "/a\0b"] {
        assert_eq!(
            code(core.datasets.mount(&a, "ok", bad).await),
            ErrorCode::InvalidRequest,
            "{bad:?}"
        );
    }
    assert_eq!(
        code(core.datasets.mount("nope", "ok", "/x").await),
        ErrorCode::NotFound
    );
    core.projects.remove(&a).await.unwrap();
    assert!(
        core.datasets.list(&a).await.unwrap().is_empty(),
        "they go with the project"
    );
}
