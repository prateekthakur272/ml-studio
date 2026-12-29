use std::collections::{HashMap, HashSet};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use ts_rs::TS;

pub const MAX_STEPS: usize = 50;
pub const KINDS: [&str; 2] = ["train", "evaluate"];

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Step {
    /// Lower case letters, digits, `-` and `_`; unique in the workflow.
    pub id: String,
    /// `train` or `evaluate`.
    pub kind: String,
    #[serde(default)]
    pub needs: Vec<String>,
    /// The settings of the run this step starts (what the run form takes).
    #[ts(type = "Record<string, unknown>")]
    pub config: Value,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct Workflow {
    pub name: String,
    pub steps: Vec<Step>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum StepStatus {
    Pending,
    Running,
    Completed,
    Failed,
    Cancelled,
    /// Not run, because an earlier step did not complete or the workflow was cancelled.
    Skipped,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct StepState {
    pub id: String,
    pub status: StepStatus,
    /// The run this step started (shown in Experiments).
    pub run_id: Option<String>,
    pub output: Option<String>,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
#[ts(export)]
pub enum WorkflowStatus {
    Running,
    Completed,
    Failed,
    Cancelled,
}

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct WorkflowState {
    pub status: WorkflowStatus,
    pub steps: Vec<StepState>,
}

pub fn valid_name(name: &str) -> bool {
    let t = name.trim();
    !t.is_empty()
        && t.len() <= 60
        && t == name
        && name
            .chars()
            .all(|c| c.is_ascii_alphanumeric() || matches!(c, ' ' | '_' | '-'))
}

fn valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 40
        && id
            .chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-' || c == '_')
}

/// The step ids a value refers to with `{"from": "<id>"}`, anywhere inside it.
pub fn references(value: &Value) -> Vec<String> {
    match value {
        Value::Object(map) => {
            if let (1, Some(Value::String(id))) = (map.len(), map.get("from")) {
                return vec![id.clone()];
            }
            map.values().flat_map(references).collect()
        }
        Value::Array(items) => items.iter().flat_map(references).collect(),
        _ => vec![],
    }
}

/// Every problem with the workflow, in words for the person; empty when it can be saved and run.
pub fn validate(workflow: &Workflow) -> Vec<String> {
    let mut problems = vec![];
    if !valid_name(&workflow.name) {
        problems.push("The name is 1 to 60 letters, digits, spaces, - or _.".into());
    }
    if workflow.steps.is_empty() {
        problems.push("A workflow needs at least one step.".into());
    }
    if workflow.steps.len() > MAX_STEPS {
        problems.push(format!("A workflow has at most {MAX_STEPS} steps."));
    }
    let mut seen = HashSet::new();
    for step in &workflow.steps {
        if !valid_id(&step.id) {
            problems.push(format!(
                "Step \"{}\": the id is 1 to 40 lower case letters, digits, - or _.",
                step.id
            ));
        } else if !seen.insert(step.id.as_str()) {
            problems.push(format!("Two steps are called \"{}\".", step.id));
        }
        if !KINDS.contains(&step.kind.as_str()) {
            problems.push(format!(
                "Step \"{}\": the kind must be train or evaluate.",
                step.id
            ));
        }
        if !step.config.is_object() {
            problems.push(format!(
                "Step \"{}\": the settings must be an object.",
                step.id
            ));
        }
    }
    let ids: HashSet<&str> = workflow.steps.iter().map(|s| s.id.as_str()).collect();
    for step in &workflow.steps {
        for need in &step.needs {
            if need == &step.id {
                problems.push(format!("Step \"{}\" needs itself.", step.id));
            } else if !ids.contains(need.as_str()) {
                problems.push(format!(
                    "Step \"{}\" needs \"{need}\", which does not exist.",
                    step.id
                ));
            }
        }
        for reference in references(&step.config) {
            if !step.needs.contains(&reference) {
                problems.push(format!(
                    "Step \"{}\" uses the output of \"{reference}\" but does not list it in needs.",
                    step.id
                ));
            }
        }
    }
    if problems.is_empty() && order(workflow).is_err() {
        problems.push("The steps wait for each other in a circle.".into());
    }
    problems
}

/// Indexes of the steps in an order that runs every step after the ones it needs; steps that are free to
/// run keep the order they were written in. `Err` carries the steps that wait in a circle.
pub fn order(workflow: &Workflow) -> Result<Vec<usize>, Vec<String>> {
    let index: HashMap<&str, usize> = workflow
        .steps
        .iter()
        .enumerate()
        .map(|(i, s)| (s.id.as_str(), i))
        .collect();
    let mut done = vec![false; workflow.steps.len()];
    let mut result = Vec::with_capacity(done.len());
    while result.len() < done.len() {
        let next = workflow.steps.iter().enumerate().find(|(i, s)| {
            !done[*i]
                && s.needs
                    .iter()
                    .all(|n| index.get(n.as_str()).is_none_or(|&j| done[j]))
        });
        match next {
            Some((i, _)) => {
                done[i] = true;
                result.push(i);
            }
            None => {
                return Err(workflow
                    .steps
                    .iter()
                    .enumerate()
                    .filter(|(i, _)| !done[*i])
                    .map(|(_, s)| s.id.clone())
                    .collect());
            }
        }
    }
    Ok(result)
}

/// The step's settings with every `{"from": id}` replaced by that step's output.
pub fn resolve(config: &Value, outputs: &HashMap<String, String>) -> Result<Value, String> {
    match config {
        Value::Object(map) => {
            if let (1, Some(Value::String(id))) = (map.len(), map.get("from")) {
                return outputs
                    .get(id)
                    .map(|o| Value::String(o.clone()))
                    .ok_or_else(|| format!("Step \"{id}\" made no output to use."));
            }
            map.iter()
                .map(|(k, v)| Ok((k.clone(), resolve(v, outputs)?)))
                .collect::<Result<_, String>>()
                .map(Value::Object)
        }
        Value::Array(items) => items
            .iter()
            .map(|v| resolve(v, outputs))
            .collect::<Result<_, _>>()
            .map(Value::Array),
        other => Ok(other.clone()),
    }
}
