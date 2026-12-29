//! The two commands the page uses for everything: `host_call(command, args)` and, for the commands that stream
//! (terminal, kernel output, language server), `host_stream(command, args, channel)`. The rules and the list of
//! commands are in `studio_host::api`, shared with the Flutter bridge; this only carries the call and its stream.

use std::sync::Arc;

use serde_json::{json, Value};
use studio_host::api::{self, Sink};
use studio_host::deps::studio_core::AppError;
use studio_host::App;
use tauri::State;

async fn run(
    app: &App,
    command: String,
    args: Option<Value>,
    sink: Sink,
) -> Result<Value, AppError> {
    match api::call(app, &command, args.unwrap_or_else(|| json!({})), sink).await {
        Some(result) => result,
        None => Err(AppError::invalid(format!(
            "There is no command named {command}."
        ))),
    }
}

#[tauri::command]
pub async fn host_call(
    app: State<'_, App>,
    command: String,
    args: Option<Value>,
) -> Result<Value, AppError> {
    run(&app, command, args, Arc::new(|_| false)).await
}

#[tauri::command]
pub async fn host_stream(
    app: State<'_, App>,
    command: String,
    args: Option<Value>,
    channel: tauri::ipc::Channel<Value>,
) -> Result<Value, AppError> {
    run(
        &app,
        command,
        args,
        Arc::new(move |item| channel.send(item).is_ok()),
    )
    .await
}
