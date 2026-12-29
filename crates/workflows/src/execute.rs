use std::collections::HashMap;

use async_trait::async_trait;
use serde_json::Value;
use tokio_util::sync::CancellationToken;

use crate::model::{
    order, resolve, Step, StepState, StepStatus, Workflow, WorkflowState, WorkflowStatus,
};

/// How a step's run ended.
#[derive(Debug, Clone, PartialEq)]
pub struct StepOutcome {
    pub status: StepStatus,
    pub run_id: Option<String>,
    pub output: Option<String>,
    pub error: Option<String>,
}

/// Starts the real work of a step and waits for its end. Implemented by the app.
#[async_trait]
pub trait StepRunner: Send + Sync {
    /// `config` has its references resolved. When `cancel` is triggered the runner must stop its run and
    /// return `Cancelled`. `started` is called with the run's id as soon as there is one.
    async fn run(
        &self,
        step: &Step,
        config: Value,
        cancel: &CancellationToken,
        started: &(dyn Fn(&str) + Send + Sync),
    ) -> StepOutcome;
}

fn finish(steps: &[StepState], cancelled: bool) -> WorkflowStatus {
    if cancelled || steps.iter().any(|s| s.status == StepStatus::Cancelled) {
        WorkflowStatus::Cancelled
    } else if steps.iter().any(|s| s.status == StepStatus::Failed) {
        WorkflowStatus::Failed
    } else {
        WorkflowStatus::Completed
    }
}

/// Runs the steps one at a time in dependency order. After a step that does not complete, or a cancel,
/// the remaining steps are skipped. `changed` is called with every new state, the last one included.
pub async fn execute(
    workflow: &Workflow,
    runner: &dyn StepRunner,
    cancel: &CancellationToken,
    changed: &(dyn Fn(&WorkflowState) + Send + Sync),
) -> WorkflowState {
    let mut state = WorkflowState {
        status: WorkflowStatus::Running,
        steps: workflow
            .steps
            .iter()
            .map(|s| StepState {
                id: s.id.clone(),
                status: StepStatus::Pending,
                run_id: None,
                output: None,
                error: None,
            })
            .collect(),
    };
    let Ok(sequence) = order(workflow) else {
        for s in &mut state.steps {
            s.status = StepStatus::Skipped;
            s.error = Some("The steps wait for each other in a circle.".into());
        }
        state.status = WorkflowStatus::Failed;
        changed(&state);
        return state;
    };
    changed(&state);
    let mut outputs: HashMap<String, String> = HashMap::new();
    let mut stopped = false;
    for &i in &sequence {
        let step = &workflow.steps[i];
        if stopped || cancel.is_cancelled() {
            stopped = true;
            state.steps[i].status = StepStatus::Skipped;
            continue;
        }
        let config = match resolve(&step.config, &outputs) {
            Ok(c) => c,
            Err(e) => {
                state.steps[i].status = StepStatus::Failed;
                state.steps[i].error = Some(e);
                stopped = true;
                changed(&state);
                continue;
            }
        };
        state.steps[i].status = StepStatus::Running;
        changed(&state);
        // The run id is told while the step is running, so the screen can link to it at once.
        let seen = std::sync::Mutex::new(None::<String>);
        let outcome = runner
            .run(step, config, cancel, &|id| {
                *seen.lock().expect("lock") = Some(id.to_string());
            })
            .await;
        let s = &mut state.steps[i];
        s.status = outcome.status;
        s.run_id = outcome.run_id.or(seen.into_inner().expect("lock"));
        s.output = outcome.output.clone();
        s.error = outcome.error;
        if outcome.status == StepStatus::Completed {
            if let Some(out) = outcome.output {
                outputs.insert(step.id.clone(), out);
            }
        } else {
            stopped = true;
        }
        changed(&state);
    }
    state.status = finish(&state.steps, cancel.is_cancelled());
    changed(&state);
    state
}
