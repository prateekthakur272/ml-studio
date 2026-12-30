//! Jupyter kernels, driven from here. One kernel per notebook: an `ipykernel` process that the supervisor starts and
//! watches (so it is a listed, stoppable process), confined by `crates/sandbox`, spoken to over ZeroMQ with the Jupyter
//! messaging protocol. The runtime keeps no kernel and no state: the host owns them through this crate.
//!
//! ```text
//! let jupyter = Jupyter::new(supervisor);
//! jupyter.start("/p/a.ipynb", launch).await?;
//! jupyter.execute("/p/a.ipynb", "print(6 * 7)", |event| { /* {"type":"stream",...} ... {"type":"done",...} */ true }).await?;
//! ```

mod error;
pub mod events;
mod kernel;
pub mod wire;

use std::collections::HashMap;
use std::sync::{Arc, Mutex};

use serde_json::Value;
use supervisor::Supervisor;

pub use error::{Error, ErrorKind, Result};
pub use kernel::{
    check_env, check_python, kernel_environment, Kernel, KernelInfo, Launch, ENV_PREFIX,
    MAX_CODE_BYTES, MAX_OUTPUT_BYTES, STARTUP,
};

/// The kernels of the notebooks, by the notebook's path.
#[derive(Clone)]
pub struct Jupyter {
    supervisor: Supervisor,
    kernels: Arc<Mutex<HashMap<String, Arc<Kernel>>>>,
}

impl Jupyter {
    pub fn new(supervisor: Supervisor) -> Self {
        Self {
            supervisor,
            kernels: Arc::default(),
        }
    }

    fn kernel(&self, path: &str) -> Arc<Kernel> {
        self.kernels
            .lock()
            .unwrap()
            .entry(path.to_string())
            .or_insert_with(|| Arc::new(Kernel::new(self.supervisor.clone())))
            .clone()
    }

    pub async fn start(&self, path: &str, launch: Launch) -> Result<KernelInfo> {
        let kernel = self.kernel(path);
        kernel.start(launch).await?;
        Ok(kernel.info())
    }

    /// Runs a cell; every event goes to `sink` (return `false` from it when nobody listens any more: the cell is interrupted).
    pub async fn execute(
        &self,
        path: &str,
        code: &str,
        sink: impl FnMut(Value) -> bool,
    ) -> Result<()> {
        self.kernel(path).execute(code, sink).await
    }

    pub async fn interrupt(&self, path: &str) -> KernelInfo {
        let kernel = self.kernel(path);
        kernel.interrupt();
        kernel.info()
    }

    /// A new kernel, which forgets every variable: with `launch`, or as the last one was started.
    pub async fn restart(&self, path: &str, launch: Option<Launch>) -> Result<KernelInfo> {
        let kernel = self.kernel(path);
        kernel.restart(launch).await?;
        Ok(kernel.info())
    }

    pub async fn stop(&self, path: &str) -> KernelInfo {
        let kernel = self.kernel(path);
        kernel.stop().await;
        kernel.info()
    }

    pub fn info(&self, path: &str) -> KernelInfo {
        self.kernel(path).info()
    }

    /// Stops every kernel (the app is closing).
    pub async fn shutdown(&self) {
        let all: Vec<Arc<Kernel>> = self.kernels.lock().unwrap().values().cloned().collect();
        for kernel in all {
            kernel.stop().await;
        }
    }
}

#[cfg(test)]
mod tests;
