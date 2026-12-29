//! Keeping the registry across restarts. The supervisor knows only this
//! trait; `studio-core` implements it over SQLite.

use std::sync::Arc;

use async_trait::async_trait;
use tokio::sync::broadcast::error::RecvError;

use crate::supervisor::Supervisor;
use crate::types::ProcessInfo;

#[async_trait]
pub trait ProcessStore: Send + Sync {
    async fn upsert(&self, info: &ProcessInfo);
    /// Rows whose state was not terminal when the application last ran.
    async fn load_unfinished(&self) -> Vec<ProcessInfo>;
}

/// Writes every change to the store. A subscriber that fell behind rewrites
/// the whole registry, so nothing stays out of date.
pub(crate) fn keep(supervisor: &Supervisor, store: Arc<dyn ProcessStore>) {
    let mut events = supervisor.events();
    let supervisor = supervisor.clone();
    tokio::spawn(async move {
        loop {
            match events.recv().await {
                Ok(info) => store.upsert(&info).await,
                Err(RecvError::Lagged(_)) => {
                    for info in supervisor.list() {
                        store.upsert(&info).await;
                    }
                }
                Err(RecvError::Closed) => return,
            }
        }
    });
}
