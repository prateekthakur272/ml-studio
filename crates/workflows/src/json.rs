//! A workflow as JSON. The file's name is the workflow's name, so the file holds only the steps:
//!
//! ```json
//! { "steps": {
//!     "train": { "kind": "train", "with": { "dataset": "faces", "epochs": 10 } },
//!     "check": { "kind": "evaluate", "needs": ["train"],
//!                "with": { "model": { "from": "train" }, "dataset": "faces" } } } }
//! ```
//!
//! Unknown keys are errors with their line, not ignored.

use std::fmt;

use serde::de::{MapAccess, Visitor};
use serde::ser::SerializeMap;
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use serde_json::Value;
use ts_rs::TS;

use crate::model::{Step, Workflow};

#[derive(Debug, Clone, Serialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct FileError {
    pub message: String,
    #[ts(type = "number | null")]
    pub line: Option<usize>,
    #[ts(type = "number | null")]
    pub column: Option<usize>,
}

impl fmt::Display for FileError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match (self.line, self.column) {
            (Some(l), Some(c)) => write!(f, "line {l}, column {c}: {}", self.message),
            _ => f.write_str(&self.message),
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct StepFile {
    kind: String,
    #[serde(default)]
    needs: Vec<String>,
    #[serde(default, rename = "with")]
    settings: Option<Value>,
}

/// Steps in the order they are written (a map would sort them).
struct Steps(Vec<(String, StepFile)>);

impl<'de> Deserialize<'de> for Steps {
    fn deserialize<D: Deserializer<'de>>(d: D) -> Result<Self, D::Error> {
        struct V;
        impl<'de> Visitor<'de> for V {
            type Value = Steps;
            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("a map of step ids to steps")
            }
            fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<Steps, A::Error> {
                let mut steps: Vec<(String, StepFile)> = Vec::new();
                while let Some(id) = map.next_key::<String>()? {
                    if steps.iter().any(|(seen, _)| seen == &id) {
                        return Err(serde::de::Error::custom(format!(
                            "two steps are called \"{id}\""
                        )));
                    }
                    steps.push((id, map.next_value()?));
                }
                Ok(Steps(steps))
            }
        }
        d.deserialize_map(V)
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct File {
    steps: Steps,
}

fn error(e: &serde_json::Error) -> FileError {
    let message = e.to_string();
    let message = message
        .split(" at line ")
        .next()
        .unwrap_or(&message)
        .to_string();
    let known = e.line() > 0;
    FileError {
        message,
        line: known.then(|| e.line()),
        column: known.then(|| e.column()),
    }
}

/// The workflow called `name` from the text of its file. The result is only parsed: `validate` checks it.
pub fn from_json(name: &str, text: &str) -> Result<Workflow, FileError> {
    let file: File = serde_json::from_str(text).map_err(|e| error(&e))?;
    Ok(Workflow {
        name: name.to_string(),
        steps: file
            .steps
            .0
            .into_iter()
            .map(|(id, s)| Step {
                id,
                kind: s.kind,
                needs: s.needs,
                config: s
                    .settings
                    .unwrap_or_else(|| Value::Object(Default::default())),
            })
            .collect(),
    })
}

struct Out<'a>(&'a Workflow);
struct StepOut<'a>(&'a Step);

impl Serialize for StepOut<'_> {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        let step = self.0;
        let mut map = s.serialize_map(None)?;
        map.serialize_entry("kind", &step.kind)?;
        if !step.needs.is_empty() {
            map.serialize_entry("needs", &step.needs)?;
        }
        map.serialize_entry("with", &step.config)?;
        map.end()
    }
}

struct StepsOut<'a>(&'a [Step]);
impl Serialize for StepsOut<'_> {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        let mut map = s.serialize_map(Some(self.0.len()))?;
        for step in self.0 {
            map.serialize_entry(&step.id, &StepOut(step))?;
        }
        map.end()
    }
}

impl Serialize for Out<'_> {
    fn serialize<S: Serializer>(&self, s: S) -> Result<S::Ok, S::Error> {
        let mut map = s.serialize_map(Some(1))?;
        map.serialize_entry("steps", &StepsOut(&self.0.steps))?;
        map.end()
    }
}

pub fn to_json(workflow: &Workflow) -> String {
    let mut text = serde_json::to_string_pretty(&Out(workflow)).unwrap_or_default();
    text.push('\n');
    text
}
