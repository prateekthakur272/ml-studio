//! Python workers on a project's own interpreter: starting them, keeping them (pools), and
//! talking to them over the interfaces in contracts/ (docs/rewrite/python-runtime.md).

mod error;
mod launch;
mod pool;

/// Generated from contracts/proto at build time.
#[allow(clippy::all, clippy::pedantic, clippy::result_large_err)]
pub mod proto {
    pub mod runtime {
        pub mod v1 {
            tonic::include_proto!("mlstudio.runtime.v1");
        }
    }
    pub mod binder {
        pub mod v1 {
            tonic::include_proto!("mlstudio.binder.v1");
        }
    }
}

pub use error::{Result, WorkerError};
#[cfg(unix)]
pub use launch::connect_socket;
pub use launch::{launch, python_roots, Auth, Role, Worker, WorkerSpec, TOKEN_HEADER};
pub use pool::{Lease, PoolConfig, WorkerPool, WorkerStatus};

#[cfg(test)]
mod tests;
