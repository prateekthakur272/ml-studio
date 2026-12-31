//! The person's answer to an acting call.

use serde::{Deserialize, Serialize};
use tokio::sync::oneshot;

/// A call waiting in the app for the person.
#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Pending {
    pub id: u64,
    pub tool: String,
    pub project: Option<String>,
    /// The arguments, shortened, as the dialog shows them.
    pub summary: String,
    pub client: String,
    pub created_at: i64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum Decision {
    Deny,
    /// This call only.
    Once,
    /// This tool in this project until the app closes.
    Session,
    /// This tool in this project, kept.
    Always,
}

pub(crate) struct Waiting {
    pub pending: Pending,
    pub answer: oneshot::Sender<Decision>,
}

/// The arguments as one short line (long values cut), for the dialog and the log.
pub(crate) fn summarise(args: &serde_json::Value) -> String {
    const LIMIT: usize = 600;
    let text = args.to_string();
    if text.chars().count() <= LIMIT {
        return text;
    }
    let cut: String = text.chars().take(LIMIT).collect();
    format!("{cut}… ({} characters)", text.chars().count())
}
