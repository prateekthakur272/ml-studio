//! The process supervisor (docs/rewrite/process-supervisor.md).

mod buffer;
mod error;
mod group;
mod recovery;
mod store;
mod supervisor;
mod types;
mod usage;

pub use error::{Result, SupervisorError};
pub use recovery::{reconcile, Reconciled};
pub use store::ProcessStore;
pub use supervisor::{now_millis, Config, Supervisor};
pub use types::*;

#[cfg(test)]
mod tests;
