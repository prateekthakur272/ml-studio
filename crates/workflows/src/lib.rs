//! Workflows: definition, checks, order, execution and storage. See the README.

mod execute;
mod model;
pub mod store;
pub mod yaml;

pub use execute::{execute, StepOutcome, StepRunner};
pub use model::{
    order, references, resolve, validate, Step, StepState, StepStatus, Workflow, WorkflowState,
    WorkflowStatus,
};
pub use yaml::{from_yaml, to_yaml, YamlError};

#[cfg(test)]
mod tests;
