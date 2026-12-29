use std::collections::HashMap;
use std::sync::Mutex;

use async_trait::async_trait;
use serde_json::{json, Value};
use tokio_util::sync::CancellationToken;

use crate::*;

fn step(id: &str, kind: &str, needs: &[&str], config: Value) -> Step {
    Step {
        id: id.into(),
        kind: kind.into(),
        needs: needs.iter().map(|s| s.to_string()).collect(),
        config,
    }
}
fn wf(steps: Vec<Step>) -> Workflow {
    Workflow {
        name: "flow".into(),
        steps,
    }
}
fn pipeline() -> Workflow {
    wf(vec![
        step("train", "train", &[], json!({"dataset": "/d"})),
        step(
            "check",
            "evaluate",
            &["train"],
            json!({"model": {"from": "train"}, "dataset": "/d"}),
        ),
    ])
}

#[test]
fn a_good_pipeline_has_no_problems_and_runs_in_dependency_order() {
    assert!(validate(&pipeline()).is_empty());
    // Written in the wrong order: still ordered by what each needs.
    let mut w = pipeline();
    w.steps.reverse();
    assert_eq!(order(&w).unwrap(), vec![1, 0]);
    // Free steps keep their written order.
    let free = wf(vec![
        step("b", "train", &[], json!({})),
        step("a", "train", &[], json!({})),
    ]);
    assert_eq!(order(&free).unwrap(), vec![0, 1]);
}

#[test]
fn every_kind_of_mistake_is_named() {
    let p = |w: Workflow| validate(&w).join(" | ");
    assert!(p(wf(vec![])).contains("at least one step"));
    assert!(p(wf(vec![step("A B", "train", &[], json!({}))])).contains("lower case"));
    assert!(p(wf(vec![
        step("a", "train", &[], json!({})),
        step("a", "train", &[], json!({}))
    ]))
    .contains("Two steps"));
    assert!(p(wf(vec![step("a", "deploy", &[], json!({}))])).contains("train or evaluate"));
    assert!(p(wf(vec![step("a", "train", &[], json!([1]))])).contains("must be an object"));
    assert!(p(wf(vec![step("a", "train", &["zz"], json!({}))])).contains("does not exist"));
    assert!(p(wf(vec![step("a", "train", &["a"], json!({}))])).contains("needs itself"));
    assert!(p(wf(vec![
        step("a", "evaluate", &[], json!({"model": {"from": "b"}})),
        step("b", "train", &[], json!({}))
    ]))
    .contains("does not list it in needs"));
    assert!(p(wf(vec![
        step("a", "train", &["b"], json!({})),
        step("b", "train", &["a"], json!({}))
    ]))
    .contains("circle"));
    let mut named = pipeline();
    named.name = "../x".into();
    assert!(p(named).contains("name"));
    let many = wf((0..51)
        .map(|i| step(&format!("s{i}"), "train", &[], json!({})))
        .collect());
    assert!(p(many).contains("at most 50"));
}

#[test]
fn references_are_found_and_replaced_anywhere_in_the_settings() {
    let config = json!({"model": {"from": "t"}, "list": [{"from": "u"}], "nested": {"x": {"from": "t"}}, "plain": {"from": "t", "other": 1}});
    let mut refs = references(&config);
    refs.sort();
    assert_eq!(refs, vec!["t", "t", "u"]);
    let outputs = HashMap::from([
        ("t".to_string(), "/m.onnx".to_string()),
        ("u".to_string(), "/r.json".to_string()),
    ]);
    let done = resolve(&config, &outputs).unwrap();
    assert_eq!(done["model"], "/m.onnx");
    assert_eq!(done["list"][0], "/r.json");
    assert_eq!(done["nested"]["x"], "/m.onnx");
    assert_eq!(
        done["plain"],
        json!({"from": "t", "other": 1}),
        "an object with other keys is data, not a reference"
    );
    assert!(resolve(&json!({"a": {"from": "gone"}}), &outputs)
        .unwrap_err()
        .contains("gone"));
}

/// Answers from a script, and remembers what it was asked.
struct Script {
    answers: Mutex<Vec<StepOutcome>>,
    asked: Mutex<Vec<(String, Value)>>,
    wait_for_cancel: bool,
}
fn done(output: &str) -> StepOutcome {
    StepOutcome {
        status: StepStatus::Completed,
        run_id: Some(format!("run-{output}")),
        output: Some(output.into()),
        error: None,
    }
}
fn failed(why: &str) -> StepOutcome {
    StepOutcome {
        status: StepStatus::Failed,
        run_id: Some("run-x".into()),
        output: None,
        error: Some(why.into()),
    }
}
#[async_trait]
impl StepRunner for Script {
    async fn run(
        &self,
        step: &Step,
        config: Value,
        cancel: &CancellationToken,
        started: &(dyn Fn(&str) + Send + Sync),
    ) -> StepOutcome {
        self.asked.lock().unwrap().push((step.id.clone(), config));
        started("early-id");
        if self.wait_for_cancel {
            cancel.cancelled().await;
            return StepOutcome {
                status: StepStatus::Cancelled,
                run_id: None,
                output: None,
                error: None,
            };
        }
        self.answers.lock().unwrap().remove(0)
    }
}
fn script(answers: Vec<StepOutcome>) -> Script {
    Script {
        answers: Mutex::new(answers),
        asked: Mutex::new(vec![]),
        wait_for_cancel: false,
    }
}

#[tokio::test]
async fn steps_run_in_order_and_a_later_step_gets_the_earlier_output() {
    let runner = script(vec![done("/models/m.onnx"), done("/r.json")]);
    let seen = Mutex::new(vec![]);
    let state = execute(&pipeline(), &runner, &CancellationToken::new(), &|s| {
        seen.lock().unwrap().push(s.clone())
    })
    .await;
    assert_eq!(state.status, WorkflowStatus::Completed);
    let asked = runner.asked.lock().unwrap();
    assert_eq!(asked[0].0, "train");
    assert_eq!(asked[1].1["model"], "/models/m.onnx");
    assert_eq!(state.steps[1].output.as_deref(), Some("/r.json"));
    let seen = seen.lock().unwrap();
    assert_eq!(seen.first().unwrap().steps[0].status, StepStatus::Pending);
    assert!(seen
        .iter()
        .any(|s| s.steps[0].status == StepStatus::Running && s.steps[0].run_id.is_none()));
    assert_eq!(seen.last().unwrap(), &state);
}

#[tokio::test]
async fn a_failed_step_skips_the_rest_and_the_workflow_fails() {
    let runner = script(vec![failed("needs torch")]);
    let state = execute(&pipeline(), &runner, &CancellationToken::new(), &|_| {}).await;
    assert_eq!(state.status, WorkflowStatus::Failed);
    assert_eq!(state.steps[0].status, StepStatus::Failed);
    assert_eq!(state.steps[0].error.as_deref(), Some("needs torch"));
    assert_eq!(state.steps[1].status, StepStatus::Skipped);
    assert_eq!(runner.asked.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn a_step_with_no_output_fails_the_step_that_needs_it() {
    let no_output = StepOutcome {
        status: StepStatus::Completed,
        run_id: None,
        output: None,
        error: None,
    };
    let runner = script(vec![no_output]);
    let state = execute(&pipeline(), &runner, &CancellationToken::new(), &|_| {}).await;
    assert_eq!(state.steps[1].status, StepStatus::Failed);
    assert!(state.steps[1]
        .error
        .as_deref()
        .unwrap()
        .contains("made no output"));
    assert_eq!(state.status, WorkflowStatus::Failed);
}

#[tokio::test]
async fn cancelling_stops_the_running_step_and_skips_the_rest() {
    let runner = Script {
        answers: Mutex::new(vec![]),
        asked: Mutex::new(vec![]),
        wait_for_cancel: true,
    };
    let cancel = CancellationToken::new();
    let trigger = cancel.clone();
    tokio::spawn(async move {
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        trigger.cancel();
    });
    let state = execute(&pipeline(), &runner, &cancel, &|_| {}).await;
    assert_eq!(state.status, WorkflowStatus::Cancelled);
    assert_eq!(state.steps[0].status, StepStatus::Cancelled);
    assert_eq!(
        state.steps[0].run_id.as_deref(),
        Some("early-id"),
        "the run told early is kept"
    );
    assert_eq!(state.steps[1].status, StepStatus::Skipped);
}

#[tokio::test]
async fn cancelled_before_the_start_runs_nothing() {
    let runner = script(vec![]);
    let cancel = CancellationToken::new();
    cancel.cancel();
    let state = execute(&pipeline(), &runner, &cancel, &|_| {}).await;
    assert_eq!(state.status, WorkflowStatus::Cancelled);
    assert!(state.steps.iter().all(|s| s.status == StepStatus::Skipped));
    assert!(runner.asked.lock().unwrap().is_empty());
}

#[test]
fn a_workflow_is_written_as_readable_yaml_and_reads_back_the_same_in_order() {
    let w = wf(vec![
        step(
            "zeta",
            "train",
            &[],
            json!({"dataset": "faces", "epochs": 3, "augment": {"flip": true}, "lr": 0.001}),
        ),
        step(
            "alpha",
            "evaluate",
            &["zeta"],
            json!({"model": {"from": "zeta"}, "dataset": "faces"}),
        ),
    ]);
    let text = to_yaml(&w);
    assert!(text.contains("zeta:\n    kind: train"), "{text}");
    assert!(
        text.contains("needs:\n    - zeta") || text.contains("needs:\n      - zeta"),
        "{text}"
    );
    let back = from_yaml("flow", &text).unwrap();
    assert_eq!(
        back, w,
        "steps keep the order they were written in, not alphabetical"
    );
}

#[test]
fn a_hand_written_file_is_read_and_a_step_without_settings_is_allowed() {
    let text = "# my pipeline\nsteps:\n  fit:\n    kind: train   # the long one\n    with: {dataset: data/faces, epochs: 5}\n  look:\n    kind: evaluate\n    needs: [fit]\n    with:\n      model: {from: fit}\n      dataset: data/faces\n  empty:\n    kind: train\n";
    let w = from_yaml("mine", text).unwrap();
    assert_eq!(
        w.steps.iter().map(|s| s.id.as_str()).collect::<Vec<_>>(),
        vec!["fit", "look", "empty"]
    );
    assert_eq!(w.steps[1].config["model"], json!({"from": "fit"}));
    assert_eq!(w.steps[2].config, json!({}));
}

#[test]
fn mistakes_in_a_file_say_which_line() {
    let typo = from_yaml("w", "steps:\n  a:\n    kind: train\n    nedes: [b]\n").unwrap_err();
    assert!(typo.message.contains("nedes"), "{typo}");
    assert_eq!(typo.line, Some(4));
    let no_kind = from_yaml("w", "steps:\n  a:\n    with: {}\n").unwrap_err();
    assert!(no_kind.message.contains("kind"), "{no_kind}");
    let dup = from_yaml(
        "w",
        "steps:\n  a:\n    kind: train\n  a:\n    kind: train\n",
    )
    .unwrap_err();
    assert!(dup.message.contains("two steps are called"), "{dup}");
    assert!(from_yaml("w", "steps: [1]\n").is_err());
    assert!(from_yaml("w", "extra: 1\nsteps: {}\n")
        .unwrap_err()
        .message
        .contains("extra"));
    assert!(from_yaml("w", "steps:\n  a: {kind: train\n")
        .unwrap_err()
        .line
        .is_some());
}

#[test]
fn workflows_are_saved_listed_loaded_and_deleted_as_yaml_files() {
    let dir = tempfile::tempdir().unwrap();
    let folder = dir.path().join("workflows");
    assert!(store::list(&folder).workflows.is_empty());
    store::save(&folder, &pipeline()).unwrap();
    let mut other = pipeline();
    other.name = "Another one".into();
    store::save(&folder, &other).unwrap();
    assert!(folder.join("flow.yaml").is_file());
    let listing = store::list(&folder);
    assert_eq!(
        listing
            .workflows
            .iter()
            .map(|w| w.name.as_str())
            .collect::<Vec<_>>(),
        vec!["Another one", "flow"]
    );
    assert!(listing.problems.is_empty());
    assert_eq!(store::load(&folder, "flow").unwrap(), pipeline());
    let mut changed = pipeline();
    changed.steps[0].config = json!({"dataset": "/other"});
    store::save(&folder, &changed).unwrap();
    assert_eq!(
        store::load(&folder, "flow").unwrap().steps[0].config["dataset"],
        "/other"
    );
    assert!(std::fs::read_dir(&folder).unwrap().all(|e| !e
        .unwrap()
        .file_name()
        .to_string_lossy()
        .ends_with(".part")));
    store::delete(&folder, "flow").unwrap();
    store::delete(&folder, "flow").unwrap();
    assert!(store::load(&folder, "flow")
        .unwrap_err()
        .contains("no workflow"));
}

#[test]
fn broken_files_are_listed_with_their_reason_and_line_not_hidden() {
    let dir = tempfile::tempdir().unwrap();
    store::save(dir.path(), &pipeline()).unwrap();
    std::fs::write(
        dir.path().join("typo.yaml"),
        "steps:\n  a:\n    kind: train\n    nedes: []\n",
    )
    .unwrap();
    std::fs::write(
        dir.path().join("circle.yaml"),
        "steps:\n  a: {kind: train, needs: [b]}\n  b: {kind: train, needs: [a]}\n",
    )
    .unwrap();
    std::fs::write(
        dir.path().join("bad/name.yaml".replace('/', "_")),
        "steps: {}\n",
    )
    .unwrap();
    std::fs::write(dir.path().join("notes.txt"), "not a workflow").unwrap();
    let listing = store::list(dir.path());
    assert_eq!(listing.workflows.len(), 1);
    let by_file = |f: &str| {
        listing
            .problems
            .iter()
            .find(|p| p.file == f)
            .unwrap_or_else(|| panic!("{f}: {:?}", listing.problems))
    };
    assert!(by_file("typo.yaml").message.contains("nedes") && by_file("typo.yaml").line == Some(4));
    assert!(by_file("circle.yaml").message.contains("circle"));
    assert!(by_file("bad_name.yaml")
        .message
        .contains("at least one step"));
    assert_eq!(listing.problems.len(), 3);
}

#[test]
fn the_store_refuses_bad_workflows_and_names_that_leave_the_folder() {
    let dir = tempfile::tempdir().unwrap();
    let mut bad = pipeline();
    bad.steps[1].needs.clear();
    assert!(store::save(dir.path(), &bad)
        .unwrap_err()
        .contains("does not list it"));
    assert!(store::load(dir.path(), "../secret").is_err());
    assert!(store::delete(dir.path(), "a/b").is_err());
    let mut named = pipeline();
    named.name = "a/b".into();
    assert!(store::save(dir.path(), &named).is_err());
    assert!(std::fs::read_dir(dir.path()).unwrap().next().is_none());
}

#[test]
fn json_workflows_of_the_earlier_version_move_to_yaml_without_losing_anything() {
    let dir = tempfile::tempdir().unwrap();
    let (old, new) = (dir.path().join("old"), dir.path().join("new"));
    std::fs::create_dir_all(&old).unwrap();
    let w = pipeline();
    std::fs::write(
        old.join("flow.workflow.json"),
        serde_json::to_string_pretty(&w).unwrap(),
    )
    .unwrap();
    let mut twin = pipeline();
    twin.name = "twin".into();
    std::fs::write(
        old.join("twin.workflow.json"),
        serde_json::to_string(&twin).unwrap(),
    )
    .unwrap();
    store::save(&new, &twin).unwrap();
    std::fs::write(old.join("broken.workflow.json"), "{nope").unwrap();
    assert_eq!(store::migrate_json(&old, &new), vec!["flow".to_string()]);
    assert_eq!(store::load(&new, "flow").unwrap(), w);
    assert!(
        !old.join("flow.workflow.json").exists(),
        "removed once the YAML is written"
    );
    assert!(
        old.join("twin.workflow.json").exists(),
        "a twin already in YAML is left alone"
    );
    assert!(
        old.join("broken.workflow.json").exists(),
        "an unreadable file is left alone"
    );
    assert!(store::migrate_json(&old, &new).is_empty());
    assert!(store::migrate_json(&dir.path().join("none"), &new).is_empty());
}
