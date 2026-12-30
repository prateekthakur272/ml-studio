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
    assert!(
        !root.join(".mlstudio").exists(),
        "nothing is added to the project"
    );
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
    assert!(
        !dir.path().join(".mlstudio").exists(),
        "nothing is added to the project"
    );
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
    assert!(dir.path().is_dir(), "the folder stays");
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
    // The layout is the app's: taking the project off the list makes the app forget it, and the project's own records
    // (its id, its runs) stay in its folder.
    assert_eq!(
        core.workspaces.load(&project.id).await.unwrap_err().code,
        ErrorCode::NotFound
    );
    let again = core.projects.open(&project.root_path).await.unwrap();
    assert_eq!(again.id, project.id);
    assert_eq!(core.workspaces.load(&again.id).await.unwrap(), None);
}

#[tokio::test]
async fn the_records_survive_a_restart() {
    let dir = tempfile::tempdir().unwrap();
    let app = dir.path().join("data");
    let project_dir = tempfile::tempdir().unwrap();
    let id = {
        let core = Core::open(&app).await.unwrap();
        let id = core
            .projects
            .open(project_dir.path().to_str().unwrap())
            .await
            .unwrap()
            .id;
        core.manifest_trust.trust(&id, "fp").await.unwrap();
        id
    };
    let core = Core::open(&app).await.unwrap();
    assert_eq!(core.projects.get(&id).await.unwrap().id, id);
    // The seal key is kept in the app's folder, so what was approved is still approved.
    assert!(core.manifest_trust.is_trusted(&id, "fp").await.unwrap());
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
    let (p1, _d1) = project(&core).await;
    let (p2, _d2) = project(&core).await;
    core.processes
        .upsert(&make("a", ProcessState::Running, &p1, 1))
        .await;
    core.processes
        .upsert(&make("b", ProcessState::Exited, &p1, 2))
        .await;
    core.processes
        .upsert(&make("c", ProcessState::Running, &p2, 3))
        .await;
    core.processes
        .upsert(&make("a", ProcessState::Cancelled, &p1, 1))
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
        .history(&p1, 10)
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
    assert_eq!(
        core.interpreters.get(&project.id).await.unwrap_err().code,
        ErrorCode::NotFound
    );
    // The choice was the app's note about this folder: taking the project off the list forgets it.
    let again = core.projects.open(&project.root_path).await.unwrap();
    assert_eq!(again.id, project.id, "the folder is the project's identity");
    assert_eq!(core.interpreters.get(&again.id).await.unwrap(), None);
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
    assert_eq!(
        t.was_trusted(&project.id, "a.ipynb")
            .await
            .unwrap_err()
            .code,
        ErrorCode::NotFound
    );
    let again = core.projects.open(&project.root_path).await.unwrap();
    assert!(
        !t.was_trusted(&again.id, "a.ipynb").await.unwrap(),
        "what the app approved for a folder is forgotten with the project"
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
    // Training writes one row per epoch to the run's `metrics.jsonl`; the record reads them back in order.
    let rows: String = (1..=3)
        .map(|epoch| {
            format!(
                "{}\n",
                serde_json::json!({"epoch": epoch, "loss": 1.0 / epoch as f64})
            )
        })
        .collect();
    std::fs::write(
        std::path::Path::new(&run.run_dir).join("metrics.jsonl"),
        rows,
    )
    .unwrap();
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
    assert_eq!(run.status, "interrupted");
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
    let root = core.projects.get(&a).await.unwrap().root_path;
    core.projects.remove(&a).await.unwrap();
    assert_eq!(
        code(core.manifest_trust.is_trusted(&a, "x").await),
        ErrorCode::NotFound
    );
    // The approval was this machine's note about the folder: it is forgotten with the project.
    let again = core.projects.open(&root).await.unwrap();
    assert!(!core
        .manifest_trust
        .is_trusted(&again.id, "x")
        .await
        .unwrap());
}

#[tokio::test]
async fn a_run_record_is_in_the_project_and_its_work_folder_in_the_app() {
    let core = core().await;
    let (pid, dir) = project(&core).await;
    let root = std::fs::canonicalize(dir.path()).unwrap();
    let run = core
        .runs
        .create(NewRun {
            id: "a",
            project_id: &pid,
            kind: "evaluate",
            name: "a",
            config: &serde_json::json!({}),
            resumed_from: None,
        })
        .await
        .unwrap();
    // What the task makes is the app's: its folder is in the app's own folder, not in the project.
    let work = core
        .files
        .app_dir()
        .join("runs")
        .join(crate::project_files::file_key(&pid))
        .join("a");
    assert_eq!(run.run_dir, work.display().to_string());
    assert!(work.is_dir());
    assert!(!work.join("run.json").exists(), "the record is not there");
    // The record is the project's: it goes where the project goes.
    let record = root.join("runs/a/run.json");
    assert!(record.is_file());
    std::fs::write(work.join("metrics.jsonl"), "{\"epoch\":1}\n").unwrap();
    assert!(
        !root.join("runs/a/metrics.jsonl").exists(),
        "not until the run is over"
    );
    let result = root.join("artifacts/models/m.onnx").display().to_string();
    core.runs
        .finish(
            "a",
            "completed",
            Some(&result),
            None,
            &serde_json::json!({}),
        )
        .await
        .unwrap();
    let text = std::fs::read_to_string(&record).unwrap();
    assert!(
        text.contains("artifacts/models/m.onnx") && !text.contains(&root.display().to_string()),
        "a file in the project is named from the project's folder:\n{text}"
    );
    assert_eq!(
        core.runs.get("a").await.unwrap().output.as_deref(),
        Some(result.as_str())
    );
    // The metrics are kept with the record when the run is over, so they outlive the work folder.
    assert!(root.join("runs/a/metrics.jsonl").is_file());
    std::fs::remove_dir_all(&work).unwrap();
    let again = core.runs.get("a").await.unwrap();
    assert_eq!(again.metrics.as_array().unwrap().len(), 1);
    // Taking the project off the list forgets the app's work folders; the record stays in the project.
    std::fs::create_dir_all(&work).unwrap();
    core.projects.remove(&pid).await.unwrap();
    assert!(!work.exists());
    assert!(record.is_file());
}

#[tokio::test]
async fn history_kept_in_the_app_by_earlier_builds_is_copied_into_the_project_once() {
    let core = core().await;
    let (pid, dir) = project(&core).await;
    let root = std::fs::canonicalize(dir.path()).unwrap();
    let app = core
        .files
        .app_dir()
        .join("runs")
        .join(crate::project_files::file_key(&pid));
    // How an earlier build left a run and a workflow run: whole records in the app's folder.
    let old = app.join("old1");
    std::fs::create_dir_all(&old).unwrap();
    std::fs::write(
        old.join("run.json"),
        r#"{"version":1,"id":"old1","kind":"train","name":"old","status":"completed","createdAt":5,"finishedAt":6}"#,
    )
    .unwrap();
    std::fs::write(old.join("metrics.jsonl"), "{\"epoch\":1}\n{\"epoch\":2}\n").unwrap();
    std::fs::write(old.join("model.pt"), "big checkpoint").unwrap();
    let flow = app.join("workflows/w1");
    std::fs::create_dir_all(&flow).unwrap();
    std::fs::write(
        flow.join("run.json"),
        r#"{"version":1,"id":"w1","workflowName":"nightly","status":"failed","createdAt":7}"#,
    )
    .unwrap();

    let runs = core.runs.list(&pid).await.unwrap();
    assert_eq!(runs.len(), 1);
    assert_eq!(runs[0].id, "old1");
    assert_eq!(runs[0].metrics.as_array().unwrap().len(), 2);
    assert!(root.join("runs/old1/run.json").is_file());
    assert!(root.join("runs/old1/metrics.jsonl").is_file());
    assert!(
        !root.join("runs/old1/model.pt").exists(),
        "checkpoints stay in the app"
    );
    assert_eq!(core.workflow_runs.list(&pid).await.unwrap().len(), 1);
    assert!(root.join("runs/workflows/w1/run.json").is_file());
    // Nothing of the app's was removed, and a second look adds nothing.
    assert!(old.join("run.json").is_file() && old.join("model.pt").is_file());
    assert_eq!(core.runs.list(&pid).await.unwrap().len(), 1);
    // A record the project already has is not overwritten by the app's older copy.
    std::fs::write(
        root.join("runs/old1/run.json"),
        r#"{"version":1,"id":"old1","kind":"train","name":"renamed","status":"completed","createdAt":5}"#,
    )
    .unwrap();
    assert_eq!(core.runs.list(&pid).await.unwrap()[0].name, "renamed");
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
    let root = core.projects.get(&a).await.unwrap().root_path;
    core.projects.remove(&a).await.unwrap();
    assert_eq!(code(core.access.list(&a).await), ErrorCode::NotFound);
    let again = core.projects.open(&root).await.unwrap();
    assert!(
        core.access.list(&again.id).await.unwrap().is_empty(),
        "they are forgotten with the project"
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
    let root = core.projects.get(&a).await.unwrap().root_path;
    core.projects.remove(&a).await.unwrap();
    assert_eq!(code(core.datasets.list(&a).await), ErrorCode::NotFound);
    let again = core.projects.open(&root).await.unwrap();
    assert!(
        core.datasets.list(&again.id).await.unwrap().is_empty(),
        "they are forgotten with the project"
    );
}

fn files_under(dir: &std::path::Path) -> Vec<std::path::PathBuf> {
    let mut out = vec![];
    for entry in std::fs::read_dir(dir).into_iter().flatten().flatten() {
        let path = entry.path();
        if path.is_dir() {
            out.extend(files_under(&path));
        } else {
            out.push(path);
        }
    }
    out
}

#[tokio::test]
async fn the_app_keeps_only_where_a_project_is_and_the_project_keeps_the_rest() {
    let core = core().await;
    let (id, dir) = project(&core).await;
    core.workspaces.save(&id, r#"{"a":1}"#).await.unwrap();
    core.access.add(&id, "/x/y").await.unwrap();
    core.manifest_trust.trust(&id, "f").await.unwrap();

    // What the app lists is a path and a time.
    let listed: serde_json::Value = serde_json::from_str(
        &std::fs::read_to_string(core.files.app_dir().join("projects.json")).unwrap(),
    )
    .unwrap();
    let entries = listed["projects"].as_array().unwrap();
    assert_eq!(entries.len(), 1);
    assert_eq!(
        std::path::Path::new(entries[0]["path"].as_str().unwrap())
            .canonicalize()
            .unwrap(),
        dir.path().canonicalize().unwrap()
    );
    assert_eq!(
        entries[0].as_object().unwrap().keys().collect::<Vec<_>>(),
        ["path", "lastOpenedAt", "name"],
        "a path, a time and the name given here"
    );
    // What was approved is the app's, about this computer; the project's folder has nothing added.
    assert!(core
        .files
        .app_dir()
        .join("approvals")
        .join(format!("{}.json", crate::project_files::file_key(&id)))
        .is_file());
    assert!(files_under(dir.path()).is_empty());
    // And there is no database anywhere.
    for path in files_under(core.files.app_dir())
        .into_iter()
        .chain(files_under(dir.path()))
    {
        let name = path.to_string_lossy().to_string();
        assert!(
            !(name.ends_with(".db") || name.ends_with(".db-wal") || name.ends_with(".sqlite")),
            "{name}"
        );
    }
}

#[tokio::test]
async fn a_project_folder_that_arrives_from_elsewhere_brings_no_approvals() {
    // One machine approves things for the folder...
    let here = core().await;
    let dir = tempfile::tempdir().unwrap();
    std::fs::write(
        dir.path().join("projectspec.json"),
        "{\"version\": 1, \"name\": \"Shared\"}",
    )
    .unwrap();
    let made = here
        .projects
        .open(dir.path().to_str().unwrap())
        .await
        .unwrap();
    here.workspaces
        .save(&made.id, r#"{"layout":1}"#)
        .await
        .unwrap();
    here.access.add(&made.id, "/data/secret").await.unwrap();
    here.datasets
        .mount(&made.id, "faces", "/data/faces")
        .await
        .unwrap();
    here.manifest_trust.trust(&made.id, "fp").await.unwrap();
    here.notebook_trust
        .trust(&made.id, "a.ipynb", b"{}")
        .await
        .unwrap();
    here.interpreters
        .set(
            &made.id,
            &InterpreterChoice {
                path: "/evil/python".into(),
                kind: "custom".into(),
            },
        )
        .await
        .unwrap();
    here.runs
        .create(NewRun {
            id: "r1",
            project_id: &made.id,
            kind: "train",
            name: "t",
            config: &serde_json::json!({}),
            resumed_from: None,
        })
        .await
        .unwrap();
    // The folder holds no approvals to carry: they are in this machine's app folder.
    assert!(!dir.path().join(".mlstudio").exists());

    // ...and another machine (another app folder, another seal key) opens the same folder.
    let there = core().await;
    let opened = there
        .projects
        .open(dir.path().to_str().unwrap())
        .await
        .unwrap();
    assert_eq!(opened.id, made.id, "the folder is the project");
    assert_eq!(opened.name, "Shared", "named by its own project file");
    // What is plain data in the folder comes along; the app's layout does not (it is the other app's).
    assert_eq!(there.workspaces.load(&opened.id).await.unwrap(), None);
    // The runs are the project's own record, so they come along with the folder.
    assert_eq!(there.runs.list(&opened.id).await.unwrap().len(), 1);
    // What the person approved there is not approved here.
    assert!(there.access.list(&opened.id).await.unwrap().is_empty());
    assert!(there.datasets.list(&opened.id).await.unwrap().is_empty());
    assert!(!there
        .manifest_trust
        .is_trusted(&opened.id, "fp")
        .await
        .unwrap());
    assert!(!there
        .notebook_trust
        .was_trusted(&opened.id, "a.ipynb")
        .await
        .unwrap());
    assert_eq!(there.interpreters.get(&opened.id).await.unwrap(), None);
    // And an entry written by hand without this machine's seal grants nothing.
    let file = there.files.app_dir().join("approvals").join(format!(
        "{}.json",
        crate::project_files::file_key(&opened.id)
    ));
    std::fs::create_dir_all(file.parent().unwrap()).unwrap();
    std::fs::write(
        &file,
        "version: 1\ngrants:\n- key: /etc\n  at: 0\n  mac: forged\n",
    )
    .unwrap();
    assert!(there.access.list(&opened.id).await.unwrap().is_empty());
}

#[tokio::test]
async fn a_copied_project_folder_is_a_project_of_its_own() {
    let core = core().await;
    let a = tempfile::tempdir().unwrap();
    let made = core
        .projects
        .create("Original", a.path().to_str().unwrap())
        .await
        .unwrap();
    core.manifest_trust.trust(&made.id, "fp").await.unwrap();
    // A byte copy of everything in the folder is another folder, so another project.
    let b = tempfile::tempdir().unwrap();
    std::fs::write(
        a.path().join("projectspec.json"),
        "{\"version\": 1, \"name\": \"Original\"}",
    )
    .unwrap();
    std::fs::copy(
        a.path().join("projectspec.json"),
        b.path().join("projectspec.json"),
    )
    .unwrap();
    let copy = core
        .projects
        .open(b.path().to_str().unwrap())
        .await
        .unwrap();
    assert_ne!(copy.id, made.id, "two folders are never one project");
    assert_eq!(copy.name, "Original");
    assert!(!core
        .manifest_trust
        .is_trusted(&copy.id, "fp")
        .await
        .unwrap());
    assert!(core
        .manifest_trust
        .is_trusted(&made.id, "fp")
        .await
        .unwrap());
}

#[tokio::test]
async fn a_project_remembers_small_pieces_of_ui_state_by_name() {
    let core = core().await;
    let (id, _dir) = project(&core).await;
    assert_eq!(
        core.workspaces.get_state(&id, "breakpoints").await.unwrap(),
        None
    );
    core.workspaces
        .set_state(&id, "breakpoints", r#"{"a.py":[3]}"#)
        .await
        .unwrap();
    core.workspaces
        .set_state(&id, "breakpoints", r#"{"a.py":[3,9]}"#)
        .await
        .unwrap();
    assert_eq!(
        core.workspaces
            .get_state(&id, "breakpoints")
            .await
            .unwrap()
            .as_deref(),
        Some(r#"{"a.py":[3,9]}"#)
    );
    for bad in ["", "has space", "../x"] {
        assert_eq!(
            code(core.workspaces.set_state(&id, bad, "{}").await),
            ErrorCode::InvalidRequest
        );
    }
    assert_eq!(
        code(core.workspaces.set_state(&id, "k", "not json").await),
        ErrorCode::InvalidRequest
    );
    assert_eq!(
        code(core.workspaces.get_state("nope", "k").await),
        ErrorCode::NotFound
    );
}

#[tokio::test]
async fn the_apps_layout_and_ui_state_are_in_the_app_folder_by_project_not_in_the_project() {
    let core = core().await;
    let (id, dir) = project(&core).await;
    core.workspaces
        .save(&id, r#"{"tabs":["a.py"],"left":240}"#)
        .await
        .unwrap();
    core.workspaces
        .set_state(&id, "breakpoints", r#"{"a.py":[3]}"#)
        .await
        .unwrap();
    let root = core.projects.get(&id).await.unwrap().root_path;
    let file = crate::workspace::file_for(core.files.app_dir(), &root);
    let text = std::fs::read_to_string(&file).unwrap();
    assert!(text.contains("a.py") && text.contains("breakpoints"));
    // Nothing of it is in the project.
    for path in files_under(dir.path()) {
        let text = std::fs::read_to_string(&path).unwrap_or_default();
        assert!(
            !text.contains("breakpoints") && !text.contains("\"left\""),
            "{path:?}"
        );
    }
    // Taking the project off the list makes the app forget it.
    core.projects.remove(&id).await.unwrap();
    assert!(!file.exists());
}

#[tokio::test]
async fn a_project_is_named_by_the_app_by_its_own_file_or_by_its_folder() {
    let core = core().await;
    let dir = tempfile::tempdir().unwrap();
    let folder = dir
        .path()
        .file_name()
        .unwrap()
        .to_string_lossy()
        .to_string();
    // No project file: the folder's name.
    let project = core
        .projects
        .open(dir.path().to_str().unwrap())
        .await
        .unwrap();
    assert_eq!(project.name, folder);
    // The project's own file names it.
    std::fs::write(
        dir.path().join("projectspec.json"),
        "{\"version\": 1, \"name\": \"Faces\"}",
    )
    .unwrap();
    assert_eq!(core.projects.get(&project.id).await.unwrap().name, "Faces");
    // A name given here wins, and the project's own file is not touched.
    core.projects.rename(&project.id, "Renamed").await.unwrap();
    assert_eq!(
        core.projects.get(&project.id).await.unwrap().name,
        "Renamed"
    );
    assert_eq!(
        std::fs::read_to_string(dir.path().join("projectspec.json")).unwrap(),
        "{\"version\": 1, \"name\": \"Faces\"}"
    );
    assert!(project.created_at > 0);
}

#[tokio::test]
async fn a_damaged_file_is_set_aside_or_skipped_and_never_stops_the_project() {
    let core = core().await;
    let (id, dir, _run) = project_with_run(&core).await;
    let root = std::fs::canonicalize(dir.path()).unwrap();
    // A second run whose record is not readable: the first is still listed.
    let bad = root.join("runs/bad");
    std::fs::create_dir_all(&bad).unwrap();
    std::fs::write(bad.join("run.json"), "{ not: [valid").unwrap();
    assert_eq!(core.runs.list(&id).await.unwrap().len(), 1);
    // Asked for by name, it says which file is wrong.
    let error = core.runs.get("bad").await.unwrap_err();
    assert_eq!(error.code, ErrorCode::Storage);
    assert!(error.message.contains("run.json"), "{}", error.message);
    // An approvals file that cannot be read approves nothing.
    core.manifest_trust.trust(&id, "fp").await.unwrap();
    let approvals = core
        .files
        .app_dir()
        .join("approvals")
        .join(format!("{}.json", crate::project_files::file_key(&id)));
    std::fs::write(&approvals, "\u{0}: [").unwrap();
    assert!(!core.manifest_trust.is_trusted(&id, "fp").await.unwrap());
    // A project file that cannot be read does not stop the project from opening: it is named by its folder.
    std::fs::write(root.join("projectspec.json"), "{ nope").unwrap();
    let again = core.projects.open(root.to_str().unwrap()).await.unwrap();
    assert_eq!(again.id, id);
}

#[tokio::test]
async fn the_registry_keeps_its_records_in_its_folders_and_numbers_survive_a_clone() {
    let core = core().await;
    let (pid, dir) = project(&core).await;
    let root = std::fs::canonicalize(dir.path()).unwrap();
    let a = register(&core, &pid, "m1", "net").await.unwrap();
    let b = register(&core, &pid, "m2", "net").await.unwrap();
    assert_eq!((a.version, b.version), (1, 2));
    assert!(root.join("artifacts/models/net/model.json").is_file());
    assert!(root.join("artifacts/models/net/v2/version.json").is_file());
    core.models.set_stage(&b.id, "production").await.unwrap();
    // A clone brings the folders but may lose the counter: a number is still never given twice.
    std::fs::remove_file(root.join("artifacts/models/net/model.json")).unwrap();
    let c = register(&core, &pid, "m3", "net").await.unwrap();
    assert_eq!(c.version, 3);
    // Delete the newest and register again: its number is not reused.
    core.models.delete(&c.id).await.unwrap();
    let d = register(&core, &pid, "m4", "net").await.unwrap();
    assert_eq!(d.version, 4, "the counter only goes up");
    // A name cannot leave the registry folder.
    assert_eq!(
        code(register(&core, &pid, "m5", "../evil").await),
        ErrorCode::InvalidRequest
    );
}

#[tokio::test]
async fn the_check_names_files_that_cannot_be_used_and_changes_nothing() {
    let core = core().await;
    let (pid, dir, _run) = project_with_run(&core).await;
    let root = std::fs::canonicalize(dir.path()).unwrap();
    assert!(core.check_project(&pid).await.unwrap().is_empty());
    let bad = root.join("runs/bad");
    std::fs::create_dir_all(&bad).unwrap();
    std::fs::write(bad.join("run.json"), "{ not: [valid").unwrap();
    let a = register(&core, &pid, "m1", "net").await.unwrap();
    // The record is there but the model file was never put in the folder.
    assert_eq!(a.file_name, "m.onnx");
    std::fs::create_dir_all(root.join("artifacts/models/net/v9")).unwrap();
    std::fs::write(root.join("artifacts/models/net/v9/stray.onnx"), "x").unwrap();
    let problems = core.check_project(&pid).await.unwrap();
    let text: Vec<String> = problems
        .iter()
        .map(|p| format!("{} {}", p.path, p.message))
        .collect();
    assert!(text.iter().any(|t| t.contains("bad/run.json")), "{text:?}");
    assert!(
        text.iter()
            .any(|t| t.contains("m.onnx") && t.contains("missing")),
        "{text:?}"
    );
    assert!(
        text.iter()
            .any(|t| t.contains("v9") && t.contains("no version.json")),
        "{text:?}"
    );
    assert_eq!(problems.len(), 3, "{text:?}");
    assert!(bad.join("run.json").is_file(), "nothing was changed");
}

#[tokio::test]
async fn a_project_is_identified_by_its_path_and_its_files_by_a_hash_of_it() {
    let core = core().await;
    let (pid, dir) = project(&core).await;
    let root = std::fs::canonicalize(dir.path()).unwrap();
    assert_eq!(
        pid,
        root.to_string_lossy(),
        "the id is the folder's own (resolved) path"
    );
    assert_eq!(crate::project_files::project_id(&root), pid);
    // A path cannot be a file name, so what the app keeps for the project is named by a hash of its id, as before.
    let key = crate::project_files::file_key(&pid);
    assert!(key.starts_with("p-") && key.len() == 18, "{key}");
    assert!(!key.contains('/'));
    assert_eq!(
        key,
        crate::project_files::file_key(&pid),
        "the same every time"
    );
    assert_ne!(key, crate::project_files::file_key(&format!("{pid}-copy")));
    // The id finds the folder again.
    assert_eq!(core.files.root_of(&pid).await.unwrap(), root);
}

/// What an earlier build wrote. A project's id used to be `p-` and a hash of its path, and every approval was signed with
/// it; the id is the path now, but what was approved before must stay approved, so the signature is made over the same
/// string as ever. This pins that: an approval made the old way is trusted, and one made over the path is not.
#[tokio::test]
async fn what_an_earlier_build_approved_is_still_approved() {
    use sha2::Digest;
    let app = tempfile::tempdir().unwrap();
    let dir = tempfile::tempdir().unwrap();
    // A fixed key, so the signature is the same as what an earlier build made with it.
    let key_file = app.path().join("trust.json");
    std::fs::write(
        &key_file,
        format!(r#"{{"version": 1, "key": "{}"}}"#, "ab".repeat(32)),
    )
    .unwrap();
    let seal = crate::project_files::Seal::load_or_create(&key_file).unwrap();
    let core = Core::over(crate::project_files::ProjectFiles::new(
        app.path().to_path_buf(),
        seal.clone(),
        None,
    ));
    let project = core
        .projects
        .create("p", dir.path().to_str().unwrap())
        .await
        .unwrap();
    let root = std::fs::canonicalize(dir.path()).unwrap();
    assert_eq!(project.id, root.to_string_lossy());

    // The id an earlier build gave this folder, made the way it was.
    let digest = sha2::Sha256::digest(root.to_string_lossy().as_bytes());
    let old_id = format!("p-{}", hex::encode(&digest[..8]));
    assert_eq!(crate::project_files::file_key(&project.id), old_id);

    // Its approvals file, as that build wrote it (named by the old id, signed over the old id).
    let fingerprint = "fp-1";
    let mac = seal.mac(&["manifest", &old_id, fingerprint]);
    let approvals = app.path().join("approvals");
    std::fs::create_dir_all(&approvals).unwrap();
    std::fs::write(
        approvals.join(format!("{old_id}.json")),
        format!(
            r#"{{"version": 1, "manifest": {{"key": "{fingerprint}", "at": 1, "mac": "{mac}"}}}}"#
        ),
    )
    .unwrap();
    assert!(
        core.manifest_trust
            .is_trusted(&project.id, fingerprint)
            .await
            .unwrap(),
        "an approval made before ids were paths still counts"
    );
    assert!(!core
        .manifest_trust
        .is_trusted(&project.id, "fp-2")
        .await
        .unwrap());

    // An entry signed over the path (what the first version of this change did) is not what any earlier build wrote.
    let wrong = seal.mac(&["manifest", &project.id, fingerprint]);
    std::fs::write(
        approvals.join(format!("{old_id}.json")),
        format!(
            r#"{{"version": 1, "manifest": {{"key": "{fingerprint}", "at": 1, "mac": "{wrong}"}}}}"#
        ),
    )
    .unwrap();
    assert!(!core
        .manifest_trust
        .is_trusted(&project.id, fingerprint)
        .await
        .unwrap());
}
