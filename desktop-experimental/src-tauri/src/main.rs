// The Tauri host: windows, commands, events. Logic lives in `studio-core`.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod call;
mod window;

use std::sync::Arc;

use tauri::Manager;

fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()),
        )
        .json()
        .init();

    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .setup(|app| {
            let dir = app.path().app_data_dir()?;
            let platform = Arc::new(window::TauriPlatform(app.handle().clone()));
            let host = tauri::async_runtime::block_on(studio_host::App::start(&dir, platform))
                .map_err(Box::<dyn std::error::Error>::from)?;
            app.manage(host);
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            call::host_call,
            call::host_stream,
            window::open_project_window
        ])
        .build(tauri::generate_context!())
        .expect("error while building ML Studio")
        .run(|app, event| {
            // Leave nothing running behind: stop what we started, newest first.
            if let tauri::RunEvent::Exit = event {
                if let Some(host) = app.try_state::<studio_host::App>() {
                    tauri::async_runtime::block_on(host.shutdown());
                }
            }
        });
}
