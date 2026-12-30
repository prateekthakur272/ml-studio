//! Workflows: definition, checks, order, execution and storage. See the README.

mod execute;
pub mod json;
mod model;
pub mod store;

pub use execute::{execute, StepOutcome, StepRunner};
pub use json::{from_json, to_json, FileError};
pub use model::{
    order, references, resolve, validate, Step, StepState, StepStatus, Workflow, WorkflowState,
    WorkflowStatus,
};

#[cfg(test)]
mod tests;
