//! What only a window can do: tell the page something, find the app's bundled files, open another window.

use std::path::PathBuf;

use studio_host::deps::studio_core::{AppError, ErrorCode, Project};
use studio_host::App;
use tauri::{AppHandle, Emitter, Manager, State, WebviewUrl, WebviewWindowBuilder};

/// The app's link to its window, for the library.
pub struct TauriPlatform(pub AppHandle);

impl studio_host::Platform for TauriPlatform {
    fn emit(&self, event: &str, payload: serde_json::Value) {
        let _ = self.0.emit(event, payload);
    }

    fn resource_dir(&self) -> Option<PathBuf> {
        self.0.path().resource_dir().ok()
    }
}

/// One window per project: asking again focuses the one that is open.
#[tauri::command]
pub async fn open_project_window(
    handle: AppHandle,
    app: State<'_, App>,
    id: String,
) -> Result<Project, AppError> {
    let state = app.state();
    let project = state.core.projects.touch(&id).await?;
    studio_host::layout::migrate_project(
        &state.core,
        &project.id,
        std::path::Path::new(&project.root_path),
    )
    .await;
    let label = format!("project-{id}");
    if let Some(window) = handle.get_webview_window(&label) {
        window.set_focus().map_err(|e| {
            AppError::new(ErrorCode::Internal, "Could not show the window.").with_details(e)
        })?;
    } else {
        WebviewWindowBuilder::new(
            &handle,
            &label,
            WebviewUrl::App(format!("index.html?project={id}").into()),
        )
        .title(format!("{} — ML Studio", project.name))
        .inner_size(1360.0, 860.0)
        .min_inner_size(900.0, 600.0)
        .build()
        .map_err(|e| {
            AppError::new(ErrorCode::Internal, "Could not open the window.").with_details(e)
        })?;
    }
    let _ = app.emit(studio_host::commands::PROJECTS_CHANGED, ());
    Ok(project)
}
