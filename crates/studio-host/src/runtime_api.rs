//! The runtime's services passed through, for UIs that read the service's own answers themselves (the Flutter app has
//! its own models of a signature, an inference result, a tensor and statistics). Each command checks what the project
//! may read, starts the project's sandboxed service and hands the answer on as the service wrote it, as text, so no
//! name or value is rewritten on the way. The Tauri app's own screens use the typed commands of the other modules.

use std::path::{Path, PathBuf};

use base64::Engine;
use serde::Serialize;
use studio_core::{AppError, ErrorCode};
use ts_rs::TS;
use workers::proto::runtime::v1::camera_service_client::CameraServiceClient;
use workers::proto::runtime::v1::inference_service_client::InferenceServiceClient;
use workers::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
use workers::proto::runtime::v1::service_manager_client::ServiceManagerClient;
use workers::proto::runtime::v1::task_service_client::TaskServiceClient;
use workers::proto::runtime::v1::{
    BenchmarkRequest, CancelTaskRequest, DescribeModelRequest, GenerateRequest, GetGraphRequest,
    GetTensorStatsRequest, ListCamerasRequest, ReadTensorSliceRequest, RunInferenceRequest,
    StartTaskRequest, StreamCameraRequest, StreamTaskEventsRequest,
};
use workers::proto::runtime::v1::{CapabilitiesRequest, HealthRequest};
use workers::{Role, WorkerSpec};

use crate::services::{app_python, map_status, map_worker, runtime_dir, spec_for};
use crate::{App, Channel};

type Reply<T> = Result<T, AppError>;

/// The service's answer as text, exactly as it wrote it.
#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct JsonText {
    pub json: String,
}

fn full_path(path: &str) -> Reply<()> {
    if Path::new(path).is_absolute() {
        Ok(())
    } else {
        Err(AppError::invalid("A model is given by its full path."))
    }
}

/// The folders and files a service runs for no project (the manager, the self-test): nothing of the person's is
/// readable.
async fn app_spec(app: &App, role: Role) -> Reply<WorkerSpec> {
    let scratch: PathBuf = app.data_dir().join("app");
    std::fs::create_dir_all(&scratch).map_err(|e| {
        AppError::new(ErrorCode::Io, "The app's folder could not be made.").with_details(e)
    })?;
    let mut spec = WorkerSpec::new(role, "app", &scratch, &app_python(app)?, &runtime_dir(app)?);
    spec.start_timeout = std::time::Duration::from_secs(90);
    spec.sandbox = Some(sandbox::Policy {
        services: true,
        ..sandbox::Policy::default()
    });
    Ok(spec)
}

async fn lease(
    app: &App,
    project_id: &str,
    role: Role,
    key: Option<&str>,
) -> Reply<workers::Lease> {
    let state = app.state();
    let spec = spec_for(app, state, project_id, role).await?;
    state.workers.get(&spec, key).await.map_err(map_worker)
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct FormatInfo {
    pub id: String,
    pub display_name: String,
    pub extensions: Vec<String>,
    pub artifact_kind: String,
    pub can_run: bool,
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct RuntimeInfo {
    pub ready: bool,
    pub worker_version: String,
    pub protocol_version: u32,
    pub python_version: String,
    pub python_executable: String,
    pub supported_formats: Vec<String>,
    pub supported_operations: Vec<String>,
    pub frameworks: Vec<String>,
    pub formats: Vec<FormatInfo>,
}

/// What the runtime can do: the formats it reads, the operations and frameworks it has. For no project it asks the
/// app's own manager service.
pub async fn runtime_info(app: &App, project_id: Option<String>) -> Reply<RuntimeInfo> {
    let state = app.state();
    let lease = match project_id {
        Some(id) => lease(app, &id, Role::Manager, None).await?,
        None => {
            let spec = app_spec(app, Role::Manager).await?;
            state.workers.get(&spec, None).await.map_err(map_worker)?
        }
    };
    let mut client =
        ServiceManagerClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    let health = client
        .get_health(HealthRequest {
            request_id: String::new(),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    let caps = client
        .get_capabilities(CapabilitiesRequest {
            request_id: String::new(),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(RuntimeInfo {
        ready: health.ready,
        worker_version: health.worker_version,
        protocol_version: health.protocol_version,
        python_version: health.python_version,
        python_executable: health.python_executable,
        supported_formats: caps.supported_formats,
        supported_operations: caps.supported_operations,
        frameworks: caps.frameworks,
        formats: caps
            .formats
            .into_iter()
            .map(|f| FormatInfo {
                id: f.id,
                display_name: f.display_name,
                extensions: f.extensions,
                artifact_kind: f.artifact_kind,
                can_run: f.can_run,
            })
            .collect(),
    })
}

async fn inspector(
    app: &App,
    project_id: &str,
    path: &str,
) -> Reply<(
    InspectorServiceClient<
        tonic::service::interceptor::InterceptedService<tonic::transport::Channel, workers::Auth>,
    >,
    workers::Lease,
)> {
    full_path(path)?;
    crate::access::require(
        &app.state().core,
        project_id,
        std::slice::from_ref(&path.to_string()),
    )
    .await?;
    let lease = lease(app, project_id, Role::Inspector, None).await?;
    let client =
        InspectorServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
            .max_decoding_message_size(64 << 20);
    Ok((client, lease))
}

/// The model's graph (the runtime's IR, as JSON text).
pub async fn model_graph(app: &App, project_id: String, path: String) -> Reply<JsonText> {
    let (mut client, _lease) = inspector(app, &project_id, &path).await?;
    let mut stream = client
        .get_graph(GetGraphRequest {
            request_id: String::new(),
            path,
        })
        .await
        .map_err(map_status)?
        .into_inner();
    let mut bytes = Vec::new();
    while let Some(chunk) = stream.message().await.map_err(map_status)? {
        bytes.extend_from_slice(&chunk.data);
    }
    String::from_utf8(bytes)
        .map(|json| JsonText { json })
        .map_err(|_| AppError::new(ErrorCode::Internal, "The graph is not text."))
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TensorSliceReply {
    pub dtype: String,
    #[ts(type = "Array<number>")]
    pub shape: Vec<i64>,
    pub values_json: String,
    pub exact: bool,
    pub note: String,
}

/// A bounded window of a stored tensor. Empty `starts` and `lengths` mean the first elements.
pub async fn tensor_slice(
    app: &App,
    project_id: String,
    path: String,
    tensor_name: String,
    starts: Vec<i64>,
    lengths: Vec<i64>,
) -> Reply<TensorSliceReply> {
    let (mut client, _lease) = inspector(app, &project_id, &path).await?;
    let r = client
        .read_tensor_slice(ReadTensorSliceRequest {
            request_id: String::new(),
            path,
            tensor_name,
            starts,
            lengths,
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(TensorSliceReply {
        dtype: r.dtype,
        shape: r.shape,
        values_json: r.values_json,
        exact: r.exact,
        note: r.note,
    })
}

/// Value statistics of a stored tensor (the service's report, as JSON text).
pub async fn tensor_stats(
    app: &App,
    project_id: String,
    path: String,
    tensor_name: String,
) -> Reply<JsonText> {
    let (mut client, _lease) = inspector(app, &project_id, &path).await?;
    let r = client
        .get_tensor_stats(GetTensorStatsRequest {
            request_id: String::new(),
            path,
            tensor_name,
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(JsonText { json: r.stats_json })
}

async fn inference(
    app: &App,
    project_id: &str,
    path: &str,
) -> Reply<(
    InferenceServiceClient<
        tonic::service::interceptor::InterceptedService<tonic::transport::Channel, workers::Auth>,
    >,
    workers::Lease,
)> {
    full_path(path)?;
    crate::access::require(
        &app.state().core,
        project_id,
        std::slice::from_ref(&path.to_string()),
    )
    .await?;
    let lease = lease(app, project_id, Role::Inference, Some(path)).await?;
    let client =
        InferenceServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth())
            .max_decoding_message_size(64 << 20)
            .max_encoding_message_size(32 << 20);
    Ok((client, lease))
}

/// The model's signature (inputs, outputs, how to run it), as the service wrote it. Runs nothing.
pub async fn model_describe(app: &App, project_id: String, path: String) -> Reply<JsonText> {
    let (mut client, _lease) = inference(app, &project_id, &path).await?;
    let r = client
        .describe_model(DescribeModelRequest {
            request_id: String::new(),
            path,
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(JsonText {
        json: r.signature_json,
    })
}

/// One inference. `mode` is `image`, `text` or `tensors`; the picture, for image mode, is base64.
pub async fn model_infer(
    app: &App,
    project_id: String,
    path: String,
    mode: String,
    options_json: String,
    image_base64: Option<String>,
    provider: Option<String>,
) -> Reply<JsonText> {
    let (mut client, _lease) = inference(app, &project_id, &path).await?;
    let image = match image_base64 {
        Some(text) => base64::engine::general_purpose::STANDARD
            .decode(text)
            .map_err(|_| AppError::invalid("The picture is not valid base64."))?,
        None => Vec::new(),
    };
    let r = client
        .run_inference(RunInferenceRequest {
            request_id: String::new(),
            path,
            mode,
            options_json,
            image,
            provider: provider.unwrap_or_default(),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(JsonText {
        json: r.result_json,
    })
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct CameraEntry {
    pub index: i32,
    pub name: String,
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct CameraListReply {
    pub cameras: Vec<CameraEntry>,
    /// Why there are none, when that is the reason.
    pub problem: String,
}

/// The cameras the runtime can open, or the reason it cannot.
pub async fn camera_list(app: &App, project_id: String) -> Reply<CameraListReply> {
    let lease = lease(app, &project_id, Role::Camera, None).await?;
    let mut client =
        CameraServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    let r = client
        .list_cameras(ListCamerasRequest {
            request_id: String::new(),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    Ok(CameraListReply {
        cameras: r
            .cameras
            .into_iter()
            .map(|c| CameraEntry {
                index: c.index,
                name: c.name,
            })
            .collect(),
        problem: r.problem,
    })
}

#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct CameraItem {
    pub jpeg_base64: String,
    pub result_json: String,
    #[ts(type = "number")]
    pub timestamp_ms: i64,
    pub error: String,
}

/// Live pictures and predictions, one item per frame, until the UI closes the channel (which releases the camera).
#[allow(clippy::too_many_arguments)]
pub async fn camera_stream(
    app: &App,
    project_id: String,
    path: String,
    camera_index: i32,
    options_json: String,
    provider: Option<String>,
    max_fps: Option<f64>,
    frames: Channel<CameraItem>,
) -> Reply<()> {
    let (mut client, _lease) = inference(app, &project_id, &path).await?;
    let mut stream = client
        .stream_camera(StreamCameraRequest {
            request_id: String::new(),
            path,
            camera_index,
            options_json,
            provider: provider.unwrap_or_default(),
            max_fps: max_fps.unwrap_or(0.0),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    while let Some(frame) = stream.message().await.map_err(map_status)? {
        let item = CameraItem {
            jpeg_base64: base64::engine::general_purpose::STANDARD.encode(&frame.jpeg),
            result_json: frame.result_json,
            timestamp_ms: frame.timestamp_unix_ms,
            error: frame.error,
        };
        if frames.send(item).is_err() {
            // The UI is gone: dropping the stream cancels the call.
            break;
        }
    }
    Ok(())
}

/// A language model's answer, piece by piece (`{"event":"token",...}` ... `{"event":"done",...}`), until it ends or
/// the UI closes the channel (which stops the model).
pub async fn llm_generate(
    app: &App,
    project_id: String,
    path: String,
    request_json: String,
    events: Channel<String>,
) -> Reply<()> {
    let (mut client, _lease) = inference(app, &project_id, &path).await?;
    let mut stream = client
        .generate(GenerateRequest {
            request_id: String::new(),
            path,
            request_json,
        })
        .await
        .map_err(map_status)?
        .into_inner();
    while let Some(event) = stream.message().await.map_err(map_status)? {
        if events.send(event.event_json).is_err() {
            break;
        }
    }
    Ok(())
}

/// The same run repeated and timed (`{"event":"progress",...}` ... `{"event":"done","summary":{...}}`), until it ends
/// or the UI closes the channel (which stops it; no summary is sent then).
#[allow(clippy::too_many_arguments)]
pub async fn benchmark_run(
    app: &App,
    project_id: String,
    path: String,
    mode: String,
    options_json: String,
    image_base64: Option<String>,
    provider: Option<String>,
    warmup: Option<i32>,
    iterations: Option<i32>,
    max_seconds: Option<f64>,
    events: Channel<String>,
) -> Reply<()> {
    let (mut client, _lease) = inference(app, &project_id, &path).await?;
    let image = match image_base64 {
        Some(text) => base64::engine::general_purpose::STANDARD
            .decode(text)
            .map_err(|_| AppError::invalid("The picture is not valid base64."))?,
        None => Vec::new(),
    };
    let mut stream = client
        .benchmark(BenchmarkRequest {
            request_id: String::new(),
            path,
            mode,
            options_json,
            image,
            provider: provider.unwrap_or_default(),
            warmup: warmup.unwrap_or(0),
            iterations: iterations.unwrap_or(0),
            max_seconds: max_seconds.unwrap_or(0.0),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    while let Some(event) = stream.message().await.map_err(map_status)? {
        if events.send(event.event_json).is_err() {
            break;
        }
    }
    Ok(())
}

/// What a diagnostics task reports as it goes.
#[derive(Debug, Clone, Serialize, TS)]
#[serde(rename_all = "camelCase")]
#[ts(export)]
pub struct TaskEventItem {
    pub status: Option<String>,
    pub progress: Option<f64>,
    pub error: Option<String>,
}

/// Runs the runtime's diagnostics task (steps of waiting that report progress) to show that tasks start, report and
/// stop. Closing the channel cancels it.
pub async fn runtime_self_test(
    app: &App,
    steps: u32,
    step_seconds: f64,
    events: Channel<TaskEventItem>,
) -> Reply<()> {
    let state = app.state();
    let spec = app_spec(app, Role::Tasks).await?;
    let lease = state.workers.get(&spec, None).await.map_err(map_worker)?;
    let mut client =
        TaskServiceClient::with_interceptor(lease.worker.channel(), lease.worker.auth());
    let id = format!("selftest-{}", crate::jobs::new_id());
    client
        .start_task(StartTaskRequest {
            request_id: String::new(),
            task_id: id.clone(),
            spec: Some(workers::proto::runtime::v1::TaskSpec {
                task: Some(workers::proto::runtime::v1::task_spec::Task::SelfTest(
                    workers::proto::runtime::v1::SelfTest {
                        steps: i32::try_from(steps).ok(),
                        step_seconds: Some(step_seconds),
                    },
                )),
            }),
        })
        .await
        .map_err(map_status)?;
    let mut stream = client
        .stream_task_events(StreamTaskEventsRequest {
            task_id: id.clone(),
        })
        .await
        .map_err(map_status)?
        .into_inner();
    while let Some(event) = stream.message().await.map_err(map_status)? {
        use workers::proto::runtime::v1::task_event::Event;
        use workers::proto::runtime::v1::TaskState;
        let item = match event.event {
            Some(Event::State(change)) => TaskEventItem {
                status: match TaskState::try_from(change.state) {
                    Ok(TaskState::Running) => Some("running"),
                    Ok(TaskState::Cancelling) => Some("cancelling"),
                    Ok(TaskState::Completed) => Some("completed"),
                    Ok(TaskState::Failed) => Some("failed"),
                    Ok(TaskState::Cancelled) => Some("cancelled"),
                    _ => None,
                }
                .map(String::from),
                progress: None,
                error: Some(change.error).filter(|e| !e.is_empty()),
            },
            Some(Event::Progress(p)) => TaskEventItem {
                status: None,
                progress: Some(p.value),
                error: None,
            },
            _ => continue,
        };
        let finished = matches!(
            item.status.as_deref(),
            Some("completed" | "failed" | "cancelled")
        );
        if events.send(item).is_err() {
            let _ = client
                .cancel_task(CancelTaskRequest {
                    request_id: String::new(),
                    task_id: id.clone(),
                })
                .await;
            break;
        }
        if finished {
            break;
        }
    }
    Ok(())
}

/// Stops a project's services (or the app's own, for no project): each starts again, under the permissions the project
/// has then, when it is next used.
pub async fn runtime_restart(app: &App, project_id: Option<String>) -> Reply<()> {
    app.state()
        .workers
        .stop_project(project_id.as_deref().unwrap_or("app"))
        .await;
    Ok(())
}
