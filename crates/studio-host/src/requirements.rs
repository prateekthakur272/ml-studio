//! The Python packages a task needs on the project's own Python, so the host can install them before the task starts
//! instead of the task failing with "missing torch". The runtime knows what its tasks import, so the host asks it
//! (`TaskService.GetTaskRequirements`, in `contracts/`) and keeps no list of its own.

use serde_json::Value;
use workers::proto::runtime::v1::task_service_client::TaskServiceClient;
use workers::proto::runtime::v1::TaskRequirementsRequest;
use workers::Role;

use crate::services::{map_status, map_worker, spec_for};
use studio_core::AppError;

use crate::App;

/// Package names (as PyPI spells them) a task of `task_type` started with `config` imports. Empty for a task of the app's
/// own. The question is answered by the project's task service, which runs on the app's Python.
pub(crate) async fn for_task(
    app: &App,
    project_id: &str,
    task_type: &str,
    config: &Value,
) -> Result<Vec<String>, AppError> {
    let state = app.state();
    let spec = spec_for(app, state, project_id, Role::Tasks).await?;
    let lease = state.workers.get(&spec, None).await.map_err(map_worker)?;
    let mut client =
        TaskServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    let answer = client
        .get_task_requirements(TaskRequirementsRequest {
            spec: Some(crate::task_spec::spec_of(task_type, config)?),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(answer.packages)
}
