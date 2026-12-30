//! The interface every UI uses: every command by name, JSON in and JSON out. Generated from the Tauri wrappers' signatures (like them, edit by
//! Generated from the Tauri wrappers' signatures when they were folded in here; maintained by hand now: a new host
//! command is a function in its module and an arm below. Arguments have camelCase keys, as the TypeScript UI sends them.
//! hand now). A command's arguments are a JSON object with camelCase keys, as the TypeScript UI sends them; a command
//! that streams (terminal output, kernel output, language-server messages) is given a channel by the caller, and its
//! result is the command's own JSON.
#![allow(
    unused_imports,
    clippy::too_many_arguments,
    ambiguous_glob_reexports,
    clippy::redundant_closure_call,
    clippy::unit_arg
)]

use crate::deps::studio_core::AppError;
use crate::{App, Channel as HostChannel, ChannelClosed};
use serde_json::Value;

/// Where a streaming command's items go: the caller's channel for this call. It returns false once nobody listens.
pub type Sink = std::sync::Arc<dyn Fn(Value) -> bool + Send + Sync>;

fn invalid(error: impl std::fmt::Display) -> AppError {
    AppError::invalid(format!("The request is not valid: {error}"))
}

fn json<T: serde::Serialize>(value: T) -> Result<Value, AppError> {
    serde_json::to_value(value)
        .map_err(|e| AppError::new(crate::deps::studio_core::ErrorCode::Internal, e.to_string()))
}

/// `None` when no command has that name.
pub async fn call(
    app: &App,
    name: &str,
    args: Value,
    sink: Sink,
) -> Option<Result<Value, AppError>> {
    if let Some(result) = commands_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = terminals_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = python_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = services_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = notebooks_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = playground_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = resources_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) =
        model_viewer_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = evaluation_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = mounts_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = artifacts_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) =
        preferences_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = presets_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = datasets_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = access_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = manifest_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) =
        model_registry_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = workflows_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    if let Some(result) = jobs_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = tables_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = editor_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) = devtools_commands::dispatch(app, name, args.clone(), sink.clone()).await {
        return Some(result);
    }
    if let Some(result) =
        runtime_api_commands::dispatch(app, name, args.clone(), sink.clone()).await
    {
        return Some(result);
    }
    None
}

mod commands_commands {
    use super::*;
    use crate::commands::*;
    use crate::deps::studio_core::{AppError, AppSettings, Core, ErrorCode, Project};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "list_projects" => {
                Some((|| async { json(crate::commands::list_projects(app).await?) })().await)
            }
            "create_project" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        name: String,
                        location: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::create_project(app, a.name, a.location).await?)
                })()
                .await,
            ),
            "project_folder_preview" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        name: String,
                        location: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::project_folder_preview(a.name, a.location).await?)
                })()
                .await,
            ),
            "open_project" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        root_path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::open_project(app, a.root_path).await?)
                })()
                .await,
            ),
            "rename_project" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                        name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::rename_project(app, a.id, a.name).await?)
                })()
                .await,
            ),
            "remove_project" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::remove_project(app, a.id).await?)
                })()
                .await,
            ),
            "get_settings" => {
                Some((|| async { json(crate::commands::get_settings(app).await?) })().await)
            }
            "update_settings" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        settings: AppSettings,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::update_settings(app, a.settings).await?)
                })()
                .await,
            ),
            "project_state_get" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        key: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::project_state_get(app, a.project_id, a.key).await?)
                })()
                .await,
            ),
            "project_state_set" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        key: String,
                        value_json: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::commands::project_state_set(app, a.project_id, a.key, a.value_json)
                            .await?,
                    )
                })()
                .await,
            ),
            "load_workspace" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::load_workspace(app, a.project_id).await?)
                })()
                .await,
            ),
            "save_workspace" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        layout: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::commands::save_workspace(app, a.project_id, a.layout).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod terminals_commands {
    use super::*;
    use crate::deps::base64::Engine;
    use crate::deps::serde::Serialize;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::supervisor::{Io, ProcessInfo, ProcessType, SpawnRequest, SupervisorError};
    use crate::deps::tokio::sync::broadcast::error::RecvError;
    use crate::deps::ts_rs::TS;
    use crate::terminals::*;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "open_terminal" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        rows: u16,
                        cols: u16,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let output = {
                        let sink = sink.clone();
                        HostChannel::<TerminalEvent>::new(move |item| {
                            match serde_json::to_value(item) {
                                Ok(v) => {
                                    if sink(v) {
                                        Ok(())
                                    } else {
                                        Err(ChannelClosed)
                                    }
                                }
                                Err(_) => Err(ChannelClosed),
                            }
                        })
                    };
                    json(
                        crate::terminals::open_terminal(app, a.project_id, a.rows, a.cols, output)
                            .await?,
                    )
                })()
                .await,
            ),
            "attach_terminal" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let output = {
                        let sink = sink.clone();
                        HostChannel::<TerminalEvent>::new(move |item| {
                            match serde_json::to_value(item) {
                                Ok(v) => {
                                    if sink(v) {
                                        Ok(())
                                    } else {
                                        Err(ChannelClosed)
                                    }
                                }
                                Err(_) => Err(ChannelClosed),
                            }
                        })
                    };
                    json(crate::terminals::attach_terminal(app, a.id, output).await?)
                })()
                .await,
            ),
            "terminal_input" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                        data: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::terminals::terminal_input(app, a.id, a.data).await?)
                })()
                .await,
            ),
            "terminal_resize" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                        rows: u16,
                        cols: u16,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::terminals::terminal_resize(app, a.id, a.rows, a.cols).await?)
                })()
                .await,
            ),
            "list_processes" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::terminals::list_processes(app, a.project_id))
                })()
                .await,
            ),
            "process_history" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        limit: Option<u32>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::terminals::process_history(app, a.project_id, a.limit).await?)
                })()
                .await,
            ),
            "stop_process" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::terminals::stop_process(app, a.id).await?)
                })()
                .await,
            ),
            "kill_process" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::terminals::kill_process(app, a.id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod python_commands {
    use super::*;
    use crate::deps::runtime_manager::{
        discover, probe, EnvState, Interpreter, InterpreterKind, ProbeCache, ProjectEnv,
        RuntimeError, Sources,
    };
    use crate::deps::serde::{Deserialize, Serialize};
    use crate::deps::studio_core::{AppError, ErrorCode, InterpreterChoice};
    use crate::deps::tokio_util::sync::CancellationToken;
    use crate::deps::ts_rs::TS;
    use crate::python::*;
    use std::collections::HashMap;
    use std::path::{Path, PathBuf};
    use std::sync::Mutex;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "discover_interpreters" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::python::discover_interpreters(app, a.project_id).await?)
                })()
                .await,
            ),
            "get_interpreter" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::python::get_interpreter(app, a.project_id).await?)
                })()
                .await,
            ),
            "select_interpreter" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        kind: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::python::select_interpreter(app, a.project_id, a.path, a.kind)
                            .await?,
                    )
                })()
                .await,
            ),
            "env_state" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::python::env_state(app, a.project_id).await?)
                })()
                .await,
            ),
            "env_run" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        change: EnvChange,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::python::env_run(app, a.project_id, a.change).await?)
                })()
                .await,
            ),
            "env_cancel" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::python::env_cancel(app, a.project_id)?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod services_commands {
    use super::*;
    use crate::deps::runtime_manager::{probe, InterpreterKind};
    use crate::deps::serde::Serialize;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::deps::workers::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
    use crate::deps::workers::proto::runtime::v1::InspectArtifactRequest;
    use crate::deps::workers::{Role, WorkerError, WorkerSpec, WorkerStatus};
    use crate::services::*;
    use std::path::{Path, PathBuf};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "inspect_artifact" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::services::inspect_artifact(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "list_services" => {
                Some((|| async { json(crate::services::list_services(app)) })().await)
            }
            _ => None,
        }
    }
}

mod notebooks_commands {
    use super::*;
    use crate::deps::files::Workspace;
    use crate::deps::serde::Serialize;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::notebooks::*;
    use std::path::{Path, PathBuf};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "notebook_trusted" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::notebooks::notebook_trusted(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "notebook_trust" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::notebooks::notebook_trust(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "notebook_save" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        text: String,
                        expected_modified: Option<i64>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::notebooks::notebook_save(
                            app,
                            a.project_id,
                            a.path,
                            a.text,
                            a.expected_modified,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "notebook_start" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::notebooks::notebook_start(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "notebook_execute" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        code: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let events = {
                        let sink = sink.clone();
                        HostChannel::<String>::new(move |item| match serde_json::to_value(item) {
                            Ok(v) => {
                                if sink(v) {
                                    Ok(())
                                } else {
                                    Err(ChannelClosed)
                                }
                            }
                            Err(_) => Err(ChannelClosed),
                        })
                    };
                    json(
                        crate::notebooks::notebook_execute(
                            app,
                            a.project_id,
                            a.path,
                            a.code,
                            events,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "notebook_restart" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::notebooks::notebook_restart(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "notebook_interrupt" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::notebooks::notebook_interrupt(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "notebook_stop" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::notebooks::notebook_stop(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "notebook_kernel_state" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::notebooks::notebook_kernel_state(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod playground_commands {
    use super::*;
    use crate::deps::base64::Engine;
    use crate::deps::serde::Serialize;
    use crate::deps::serde_json::Value;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::tonic::service::interceptor::InterceptedService;
    use crate::deps::tonic::transport::Channel;
    use crate::deps::ts_rs::TS;
    use crate::deps::workers::proto::runtime::v1::inference_service_client::InferenceServiceClient;
    use crate::deps::workers::proto::runtime::v1::{DescribeModelRequest, RunInferenceRequest};
    use crate::deps::workers::{Auth, Role};
    use crate::playground::*;
    use std::path::Path;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "playground_describe" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::playground::playground_describe(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "playground_run" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        image_path: String,
                        options: Value,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::playground::playground_run(
                            app,
                            a.project_id,
                            a.path,
                            a.image_path,
                            a.options,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "playground_run_data" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        mode: String,
                        options: Value,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::playground::playground_run_data(
                            app,
                            a.project_id,
                            a.path,
                            a.mode,
                            a.options,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod resources_commands {
    use super::*;
    use crate::deps::monitor::{Monitor, Snapshot};
    use crate::deps::serde::Serialize;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::resources::*;
    use std::path::Path;
    use std::sync::{Arc, Mutex};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "resource_snapshot" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::resources::resource_snapshot(app, a.project_id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod model_viewer_commands {
    use super::*;
    use crate::deps::serde::Serialize;
    use crate::deps::serde_json::Value;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::deps::workers::proto::runtime::v1::inspector_service_client::InspectorServiceClient;
    use crate::deps::workers::proto::runtime::v1::{
        GetGraphRequest, GetTensorStatsRequest, InspectArtifactRequest, ReadTensorSliceRequest,
    };
    use crate::deps::workers::Role;
    use crate::model_viewer::*;
    use std::collections::BTreeMap;
    use std::path::Path;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "model_overview" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_viewer::model_overview(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "model_tensor" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::model_viewer::model_tensor(app, a.project_id, a.path, a.name)
                            .await?,
                    )
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod evaluation_commands {
    use super::*;
    use crate::deps::serde::Serialize;
    use crate::deps::serde_json::Value;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::evaluation::*;
    use std::collections::BTreeMap;
    use std::path::Path;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "evaluation_report" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        run_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::evaluation::evaluation_report(app, a.run_id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod mounts_commands {
    use super::*;
    use crate::deps::serde::Serialize;
    use crate::deps::serde_json::{json, Value};
    use crate::deps::studio_core::{AppError, Core, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::mounts::*;
    use std::collections::BTreeMap;
    use std::path::{Path, PathBuf};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "directory_mounts" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::mounts::directory_mounts(app, a.project_id).await?)
                })()
                .await,
            ),
            "directory_mount" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        name: Option<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::mounts::directory_mount(app, a.project_id, a.path, a.name).await?)
                })()
                .await,
            ),
            "directory_unmount" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::mounts::directory_unmount(app, a.project_id, a.name).await?)
                })()
                .await,
            ),
            "dataset_mounts" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::mounts::dataset_mounts(app, a.project_id).await?)
                })()
                .await,
            ),
            "dataset_mount" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        name: Option<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::mounts::dataset_mount(app, a.project_id, a.path, a.name).await?)
                })()
                .await,
            ),
            "dataset_unmount" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::mounts::dataset_unmount(app, a.project_id, a.name).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod artifacts_commands {
    use super::*;
    use crate::deps::serde_json::{json, Value};
    use crate::deps::studio_core::AppError;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        _sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        #[derive(serde::Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct Project {
            project_id: String,
        }
        #[derive(serde::Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct Add {
            project_id: String,
            kind: String,
            path: String,
        }
        #[derive(serde::Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct Path {
            project_id: String,
            path: String,
        }
        #[derive(serde::Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct Rename {
            project_id: String,
            path: String,
            name: String,
        }
        match name {
            "artifact_list" => Some(
                (|| async {
                    let a: Project = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::artifacts::artifact_list(app, a.project_id).await?)
                })()
                .await,
            ),
            "artifact_add" => Some(
                (|| async {
                    let a: Add = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::artifacts::artifact_add(app, a.project_id, a.kind, a.path).await?)
                })()
                .await,
            ),
            "artifact_remove" => Some(
                (|| async {
                    let a: Path = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::artifacts::artifact_remove(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "artifact_delete" => Some(
                (|| async {
                    let a: Path = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::artifacts::artifact_delete(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "artifact_rename" => Some(
                (|| async {
                    let a: Rename = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::artifacts::artifact_rename(app, a.project_id, a.path, a.name)
                            .await?,
                    )
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod preferences_commands {
    use super::*;
    use crate::deps::serde_json::{json, Value};
    use crate::deps::studio_core::AppError;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        _sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        match name {
            "project_preferences" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::preferences::project_preferences(app, a.project_id).await?)
                })()
                .await,
            ),
            "project_preferences_set" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        preferences: crate::preferences::ProjectPreferences,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::preferences::project_preferences_set(
                            app,
                            a.project_id,
                            a.preferences,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod presets_commands {
    use super::*;
    use crate::deps::serde_json::{json, Value};
    use crate::deps::studio_core::AppError;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        _sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        match name {
            "config_list" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        kind: Option<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::presets::config_list(app, a.project_id, a.kind).await?)
                })()
                .await,
            ),
            "config_save" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        kind: String,
                        name: String,
                        #[serde(default)]
                        description: String,
                        config: Value,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::presets::config_save(
                            app,
                            a.project_id,
                            a.kind,
                            a.name,
                            a.description,
                            a.config,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "config_delete" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        kind: String,
                        name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::presets::config_delete(app, a.project_id, a.kind, a.name).await?)
                })()
                .await,
            ),
            "project_check" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::presets::project_check(app, a.project_id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod datasets_commands {
    use super::*;
    use crate::datasets::*;
    use crate::deps::base64::Engine;
    use crate::deps::serde::{Deserialize, Serialize};
    use crate::deps::serde_json::Value;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::deps::workers::proto::runtime::v1::dataset_service_client::DatasetServiceClient;
    use crate::deps::workers::proto::runtime::v1::{
        DescribeDatasetRequest, ListSamplesRequest, ReadSampleRequest,
    };
    use crate::deps::workers::Role;
    use std::collections::BTreeMap;
    use std::path::Path;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "dataset_describe" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        options: Option<String>,
                        refresh: Option<bool>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::datasets::dataset_describe(
                            app,
                            a.project_id,
                            a.path,
                            a.options,
                            a.refresh,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "dataset_samples" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        options: Option<String>,
                        split: String,
                        class_index: Option<u32>,
                        problems_only: bool,
                        offset: u32,
                        limit: u32,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::datasets::dataset_samples(
                            app,
                            a.project_id,
                            a.path,
                            a.options,
                            a.split,
                            a.class_index,
                            a.problems_only,
                            a.offset,
                            a.limit,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "dataset_sample" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        options: Option<String>,
                        sample_id: u32,
                        max_side: u32,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::datasets::dataset_sample(
                            app,
                            a.project_id,
                            a.path,
                            a.options,
                            a.sample_id,
                            a.max_side,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod access_commands {
    use super::*;
    use crate::access::*;
    use crate::deps::sandbox::Policy;
    use crate::deps::serde_json::json;
    use crate::deps::studio_core::{AccessGrant, AppError, Core, ErrorCode};
    use crate::deps::workers::Role;
    use std::path::{Path, PathBuf};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "access_check" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        paths: Vec<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::access::access_check(app, a.project_id, a.paths).await?)
                })()
                .await,
            ),
            "access_grant" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::access::access_grant(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "access_list" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::access::access_list(app, a.project_id).await?)
                })()
                .await,
            ),
            "access_revoke" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::access::access_revoke(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod manifest_commands {
    use super::*;
    use crate::deps::projectfile::{Grants, Manifest, ParseError};
    use crate::deps::serde::Serialize;
    use crate::deps::studio_core::{AppError, Core, ErrorCode, InterpreterChoice};
    use crate::deps::ts_rs::TS;
    use crate::manifest::*;
    use std::path::Path;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "project_manifest" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::manifest::project_manifest(app, a.project_id).await?)
                })()
                .await,
            ),
            "manifest_trust" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        fingerprint: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::manifest::manifest_trust(app, a.project_id, a.fingerprint).await?)
                })()
                .await,
            ),
            "manifest_revoke" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::manifest::manifest_revoke(app, a.project_id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod model_registry_commands {
    use super::*;
    use crate::deps::registry::Verdict;
    use crate::deps::serde::Deserialize;
    use crate::deps::serde_json::{json, Value};
    use crate::deps::studio_core::{AppError, Core, ErrorCode, ModelVersion, NewVersion};
    use crate::deps::ts_rs::TS;
    use crate::model_registry::*;
    use std::path::{Path, PathBuf};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "model_register" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        request: RegisterModel,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_registry::model_register(app, a.request).await?)
                })()
                .await,
            ),
            "model_list" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_registry::model_list(app, a.project_id).await?)
                })()
                .await,
            ),
            "model_set_stage" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                        stage: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_registry::model_set_stage(app, a.id, a.stage).await?)
                })()
                .await,
            ),
            "model_update" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                        tags: Vec<String>,
                        notes: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_registry::model_update(app, a.id, a.tags, a.notes).await?)
                })()
                .await,
            ),
            "model_delete" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_registry::model_delete(app, a.id).await?)
                })()
                .await,
            ),
            "model_verify" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_registry::model_verify(app, a.id).await?)
                })()
                .await,
            ),
            "model_file_path" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::model_registry::model_file_path(app, a.id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod workflows_commands {
    use super::*;
    use crate::deps::async_trait::async_trait;
    use crate::deps::serde::Serialize;
    use crate::deps::serde_json::{json, Value};
    use crate::deps::studio_core::runs::{CANCELLED, COMPLETED};
    use crate::deps::studio_core::{AppError, ErrorCode, WorkflowRun};
    use crate::deps::tokio_util::sync::CancellationToken;
    use crate::deps::ts_rs::TS;
    use crate::deps::workflows::{
        Step, StepOutcome, StepRunner, StepStatus, Workflow, WorkflowState, WorkflowStatus,
    };
    use crate::workflows::*;
    use std::collections::HashMap;
    use std::path::{Path, PathBuf};
    use std::sync::Mutex;
    use std::time::{Duration, Instant};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "workflow_list" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::workflows::workflow_list(app, a.project_id).await?)
                })()
                .await,
            ),
            "workflow_save" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        workflow: Workflow,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::workflows::workflow_save(app, a.project_id, a.workflow).await?)
                })()
                .await,
            ),
            "workflow_delete" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::workflows::workflow_delete(app, a.project_id, a.name).await?)
                })()
                .await,
            ),
            "workflow_start" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::workflows::workflow_start(app, a.project_id, a.name).await?)
                })()
                .await,
            ),
            "workflow_cancel" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        workflow_run_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::workflows::workflow_cancel(app, a.workflow_run_id).await?)
                })()
                .await,
            ),
            "workflow_runs" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::workflows::workflow_runs(app, a.project_id).await?)
                })()
                .await,
            ),
            "workflow_run_get" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        workflow_run_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::workflows::workflow_run_get(app, a.workflow_run_id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod jobs_commands {
    use super::*;
    use crate::deps::serde::Deserialize;
    use crate::deps::serde_json::{json, Value};
    use crate::deps::studio_core::runs::{CANCELLED, COMPLETED, FAILED};
    use crate::deps::studio_core::{AppError, Core, ErrorCode, NewRun, Run};
    use crate::deps::tokio_util::sync::CancellationToken;
    use crate::deps::ts_rs::TS;
    use crate::deps::workers::proto::runtime::v1::task_service_client::TaskServiceClient;
    use crate::deps::workers::proto::runtime::v1::{
        CancelTaskRequest, StartTaskRequest, StreamTaskEventsRequest,
    };
    use crate::deps::workers::{Role, WorkerPool, WorkerSpec};
    use crate::jobs::*;
    use std::collections::HashMap;
    use std::path::{Path, PathBuf};
    use std::sync::Mutex;
    use std::time::{Duration, Instant};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "run_start" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        start: StartRun,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::jobs::run_start(app, a.start).await?)
                })()
                .await,
            ),
            "run_resume" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        run_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::jobs::run_resume(app, a.run_id).await?)
                })()
                .await,
            ),
            "run_cancel" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        run_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::jobs::run_cancel(app, a.run_id).await?)
                })()
                .await,
            ),
            "run_list" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::jobs::run_list(app, a.project_id).await?)
                })()
                .await,
            ),
            "run_get" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        run_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::jobs::run_get(app, a.run_id).await?)
                })()
                .await,
            ),
            "run_delete" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        run_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::jobs::run_delete(app, a.run_id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod tables_commands {
    use super::*;
    use crate::deps::serde::{Deserialize, Serialize};
    use crate::deps::serde_json::Value;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::deps::workers::proto::runtime::v1::table_service_client::TableServiceClient;
    use crate::deps::workers::proto::runtime::v1::{
        DescribeTableRequest, ProfileTableRequest, ReadPageRequest,
    };
    use crate::deps::workers::Role;
    use crate::tables::*;
    use std::path::Path;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "table_describe" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::tables::table_describe(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "table_page" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        query: TableQuery,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::tables::table_page(app, a.project_id, a.path, a.query).await?)
                })()
                .await,
            ),
            "table_profile" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        columns: Option<Vec<String>>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::tables::table_profile(app, a.project_id, a.path, a.columns).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod editor_commands {
    use super::*;
    use crate::deps::files::{
        Entry, FileContent, FilesError, SearchResult, TextQuery, Watcher, Workspace,
    };
    use crate::deps::git::{Git, GitError, GitStatus};
    use crate::deps::runtime_manager::{Diagnostic, RuntimeError};
    use crate::deps::serde::Serialize;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::ts_rs::TS;
    use crate::editor::*;
    use std::collections::HashMap;
    use std::path::{Path, PathBuf};
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::sync::{Arc, Mutex};
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "list_dir" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::list_dir(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "read_file" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::read_file(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "write_file" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        text: String,
                        expected_modified: Option<i64>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::editor::write_file(
                            app,
                            a.project_id,
                            a.path,
                            a.text,
                            a.expected_modified,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "create_entry" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        directory: bool,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::create_entry(app, a.project_id, a.path, a.directory).await?)
                })()
                .await,
            ),
            "rename_entry" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        from: String,
                        to: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::rename_entry(app, a.project_id, a.from, a.to).await?)
                })()
                .await,
            ),
            "delete_entry" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::delete_entry(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "quick_open" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        query: String,
                        limit: Option<usize>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::quick_open(app, a.project_id, a.query, a.limit).await?)
                })()
                .await,
            ),
            "search_text" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        query: TextQuery,
                        limit: Option<usize>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::search_text(app, a.project_id, a.query, a.limit).await?)
                })()
                .await,
            ),
            "cancel_search" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::cancel_search(app, a.project_id))
                })()
                .await,
            ),
            "watch_project" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::watch_project(app, a.project_id).await?)
                })()
                .await,
            ),
            "unwatch_project" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::unwatch_project(app, a.project_id))
                })()
                .await,
            ),
            "git_status" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::git_status(app, a.project_id).await?)
                })()
                .await,
            ),
            "git_head_text" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::git_head_text(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "lint_file" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        text: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::lint_file(app, a.project_id, a.path, a.text).await?)
                })()
                .await,
            ),
            "format_file" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        text: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::format_file(app, a.project_id, a.path, a.text).await?)
                })()
                .await,
            ),
            "git_stage" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::git_stage(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "git_unstage" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::git_unstage(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "git_commit" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        message: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::editor::git_commit(app, a.project_id, a.message).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod devtools_commands {
    use super::*;
    use crate::deps::devtools::{Link, LinkError};
    use crate::deps::files::Workspace;
    use crate::deps::serde::Serialize;
    use crate::deps::studio_core::{AppError, ErrorCode};
    use crate::deps::supervisor::{ProcessType, SpawnRequest, StreamKind};
    use crate::deps::tokio::sync::broadcast::error::RecvError;
    use crate::deps::ts_rs::TS;
    use crate::deps::workers::Role;
    use crate::devtools::*;
    use std::collections::HashMap;
    use std::path::{Path, PathBuf};
    use std::sync::Mutex;
    use std::time::Duration;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "lsp_start" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let events = {
                        let sink = sink.clone();
                        HostChannel::<ServerEvent>::new(move |item| {
                            match serde_json::to_value(item) {
                                Ok(v) => {
                                    if sink(v) {
                                        Ok(())
                                    } else {
                                        Err(ChannelClosed)
                                    }
                                }
                                Err(_) => Err(ChannelClosed),
                            }
                        })
                    };
                    json(crate::devtools::lsp_start(app, a.project_id, events).await?)
                })()
                .await,
            ),
            "lsp_send" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        message: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::devtools::lsp_send(app, a.project_id, a.message).await?)
                })()
                .await,
            ),
            "lsp_stop" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::devtools::lsp_stop(app, a.project_id).await?)
                })()
                .await,
            ),
            "debug_start" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        script: String,
                        args: Vec<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let events = {
                        let sink = sink.clone();
                        HostChannel::<ServerEvent>::new(move |item| {
                            match serde_json::to_value(item) {
                                Ok(v) => {
                                    if sink(v) {
                                        Ok(())
                                    } else {
                                        Err(ChannelClosed)
                                    }
                                }
                                Err(_) => Err(ChannelClosed),
                            }
                        })
                    };
                    json(
                        crate::devtools::debug_start(app, a.project_id, a.script, a.args, events)
                            .await?,
                    )
                })()
                .await,
            ),
            "debug_send" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        message: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::devtools::debug_send(app, a.project_id, a.message).await?)
                })()
                .await,
            ),
            "debug_stop" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        process_id: Option<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::devtools::debug_stop(app, a.project_id, a.process_id).await?)
                })()
                .await,
            ),
            "debug_forget" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::devtools::debug_forget(app, a.project_id).await?)
                })()
                .await,
            ),
            _ => None,
        }
    }
}

mod runtime_api_commands {
    use super::*;
    pub async fn dispatch(
        app: &App,
        name: &str,
        args: Value,
        sink: Sink,
    ) -> Option<Result<Value, AppError>> {
        let _ = (&sink, &args, app);
        match name {
            "runtime_restart" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: Option<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::runtime_api::runtime_restart(app, a.project_id).await?)
                })()
                .await,
            ),
            "runtime_info" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: Option<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::runtime_api::runtime_info(app, a.project_id).await?)
                })()
                .await,
            ),
            "model_graph" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::runtime_api::model_graph(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "tensor_slice" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        tensor_name: String,
                        starts: Vec<i64>,
                        lengths: Vec<i64>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::runtime_api::tensor_slice(
                            app,
                            a.project_id,
                            a.path,
                            a.tensor_name,
                            a.starts,
                            a.lengths,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "tensor_stats" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        tensor_name: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::runtime_api::tensor_stats(app, a.project_id, a.path, a.tensor_name)
                            .await?,
                    )
                })()
                .await,
            ),
            "model_describe" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::runtime_api::model_describe(app, a.project_id, a.path).await?)
                })()
                .await,
            ),
            "model_infer" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        mode: String,
                        options_json: String,
                        image_base64: Option<String>,
                        provider: Option<String>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(
                        crate::runtime_api::model_infer(
                            app,
                            a.project_id,
                            a.path,
                            a.mode,
                            a.options_json,
                            a.image_base64,
                            a.provider,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "camera_list" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    json(crate::runtime_api::camera_list(app, a.project_id).await?)
                })()
                .await,
            ),
            "camera_stream" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        camera_index: i32,
                        options_json: String,
                        provider: Option<String>,
                        max_fps: Option<f64>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let frames = {
                        let sink = sink.clone();
                        HostChannel::<crate::runtime_api::CameraItem>::new(move |item| {
                            match serde_json::to_value(item) {
                                Ok(v) => {
                                    if sink(v) {
                                        Ok(())
                                    } else {
                                        Err(ChannelClosed)
                                    }
                                }
                                Err(_) => Err(ChannelClosed),
                            }
                        })
                    };
                    json(
                        crate::runtime_api::camera_stream(
                            app,
                            a.project_id,
                            a.path,
                            a.camera_index,
                            a.options_json,
                            a.provider,
                            a.max_fps,
                            frames,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "llm_generate" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        request_json: String,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let events = {
                        let sink = sink.clone();
                        HostChannel::<String>::new(move |item| match serde_json::to_value(item) {
                            Ok(v) => {
                                if sink(v) {
                                    Ok(())
                                } else {
                                    Err(ChannelClosed)
                                }
                            }
                            Err(_) => Err(ChannelClosed),
                        })
                    };
                    json(
                        crate::runtime_api::llm_generate(
                            app,
                            a.project_id,
                            a.path,
                            a.request_json,
                            events,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "benchmark_run" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        project_id: String,
                        path: String,
                        mode: String,
                        options_json: String,
                        image_base64: Option<String>,
                        provider: Option<String>,
                        warmup: Option<i32>,
                        iterations: Option<i32>,
                        max_seconds: Option<f64>,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let events = {
                        let sink = sink.clone();
                        HostChannel::<String>::new(move |item| match serde_json::to_value(item) {
                            Ok(v) => {
                                if sink(v) {
                                    Ok(())
                                } else {
                                    Err(ChannelClosed)
                                }
                            }
                            Err(_) => Err(ChannelClosed),
                        })
                    };
                    json(
                        crate::runtime_api::benchmark_run(
                            app,
                            a.project_id,
                            a.path,
                            a.mode,
                            a.options_json,
                            a.image_base64,
                            a.provider,
                            a.warmup,
                            a.iterations,
                            a.max_seconds,
                            events,
                        )
                        .await?,
                    )
                })()
                .await,
            ),
            "runtime_self_test" => Some(
                (|| async {
                    #[derive(serde::Deserialize)]
                    #[serde(rename_all = "camelCase")]
                    struct A {
                        steps: u32,
                        step_seconds: f64,
                    }
                    let a: A = serde_json::from_value(args).map_err(invalid)?;
                    let events = {
                        let sink = sink.clone();
                        HostChannel::<crate::runtime_api::TaskEventItem>::new(move |item| {
                            match serde_json::to_value(item) {
                                Ok(v) => {
                                    if sink(v) {
                                        Ok(())
                                    } else {
                                        Err(ChannelClosed)
                                    }
                                }
                                Err(_) => Err(ChannelClosed),
                            }
                        })
                    };
                    json(
                        crate::runtime_api::runtime_self_test(app, a.steps, a.step_seconds, events)
                            .await?,
                    )
                })()
                .await,
            ),
            _ => None,
        }
    }
}
