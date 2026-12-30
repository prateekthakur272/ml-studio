//! Which Python interpreter each project uses. Only the choice is stored (path and kind): what the
//! interpreter is gets asked of it each time, because it may have changed or gone.

use serde::{Deserialize, Serialize};
use ts_rs::TS;

use crate::error::{AppError, Result};
use crate::files::now;
use crate::project_files::{file_key, ProjectFiles, Sealed};

#[derive(Debug, Clone, Serialize, Deserialize, TS, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct InterpreterChoice {
    pub path: String,
    pub kind: String,
}

#[derive(Clone)]
pub struct Interpreters {
    files: ProjectFiles,
}

impl Interpreters {
    pub fn new(files: ProjectFiles) -> Self {
        Self { files }
    }

    pub async fn get(&self, project_id: &str) -> Result<Option<InterpreterChoice>> {
        let approvals = self.files.approvals(project_id).await?;
        // A choice that came with the folder (not made here) is not used: it would run a program the person never picked.
        Ok(approvals.interpreter.and_then(|c| {
            self.files
                .seal()
                .verify(
                    &["interpreter", &file_key(project_id), &c.key, &c.value],
                    &c.mac,
                )
                .then_some(InterpreterChoice {
                    path: c.key,
                    kind: c.value,
                })
        }))
    }

    pub async fn set(&self, project_id: &str, choice: &InterpreterChoice) -> Result<()> {
        if choice.path.is_empty() || choice.path.contains('\0') {
            return Err(AppError::invalid("An interpreter is given by its path."));
        }
        let mac = self.files.seal().mac(&[
            "interpreter",
            &file_key(project_id),
            &choice.path,
            &choice.kind,
        ]);
        self.files
            .edit_approvals(project_id, |a| {
                a.interpreter = Some(Sealed {
                    key: choice.path.clone(),
                    value: choice.kind.clone(),
                    at: now(),
                    mac,
                })
            })
            .await
    }
}
