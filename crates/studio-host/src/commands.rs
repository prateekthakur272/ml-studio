//! Commands the UI may call. Each takes validated, typed input and returns
//! `Result<T, AppError>`; there is no generic "run this" command.

use studio_core::{AppError, AppSettings, Core, ErrorCode, Project};

use crate::App;

type Reply<T> = Result<T, AppError>;

pub const PROJECTS_CHANGED: &str = "projects://changed";
pub const SETTINGS_CHANGED: &str = "settings://changed";

pub async fn list_projects(app: &App) -> Reply<Vec<Project>> {
    let state = app.state();
    state.core.projects.list().await
}

/// Makes the project folder `<location>/<name>`, starts it (`projectspec.json`, `workflows/`, `.gitignore`) and lists
/// it. Nothing is left behind if the folder is taken by something else or listing fails.
pub(crate) async fn create_in(core: &Core, name: &str, location: &str) -> Reply<Project> {
    let location = std::path::PathBuf::from(location);
    let folder =
        projectfile::project_path(&location, name).map_err(|e| AppError::invalid(e.message))?;
    let existed = folder.exists();
    if existed
        && folder
            .read_dir()
            .map(|mut d| d.next().is_some())
            .unwrap_or(true)
    {
        return Err(AppError::new(
            ErrorCode::AlreadyExists,
            format!(
                "\"{}\" already exists and is not an empty folder. Choose another name or location, or open it as a project.",
                folder.display()
            ),
        ));
    }
    let root = projectfile::init(&location, name).map_err(|e| AppError::invalid(e.message))?;
    match core.projects.create(name, &root.to_string_lossy()).await {
        Ok(project) => Ok(project),
        Err(error) => {
            // Listing failed (a bad name, the database): leave no half-made project behind.
            projectfile::undo(&root, existed);
            Err(error)
        }
    }
}

/// Makes a project: the folder `<location>/<name>` is created and started, then listed.
pub async fn create_project(app: &App, name: String, location: String) -> Reply<Project> {
    let state = app.state();
    let project = create_in(&state.core, &name, &location).await?;
    let _ = app.emit(PROJECTS_CHANGED, ());
    Ok(project)
}

/// Where creating a project called `name` in `location` would put it, so the screen can show it before the click.
pub async fn project_folder_preview(name: String, location: String) -> Reply<String> {
    projectfile::project_path(std::path::Path::new(&location), &name)
        .map(|p| p.display().to_string())
        .map_err(|e| AppError::invalid(e.message))
}

pub async fn open_project(app: &App, root_path: String) -> Reply<Project> {
    let state = app.state();
    let project = state.core.projects.open(&root_path).await?;
    let _ = app.emit(PROJECTS_CHANGED, ());
    Ok(project)
}

pub async fn rename_project(app: &App, id: String, name: String) -> Reply<Project> {
    let state = app.state();
    let project = state.core.projects.rename(&id, &name).await?;
    let _ = app.emit(PROJECTS_CHANGED, ());
    Ok(project)
}

pub async fn remove_project(app: &App, id: String) -> Reply<()> {
    let state = app.state();
    state.core.projects.remove(&id).await?;
    let _ = app.emit(PROJECTS_CHANGED, ());
    Ok(())
}

pub async fn get_settings(app: &App) -> Reply<AppSettings> {
    let state = app.state();
    state.core.settings.get().await
}

pub async fn update_settings(app: &App, settings: AppSettings) -> Reply<AppSettings> {
    let state = app.state();
    let saved = state.core.settings.set(&settings).await?;
    let _ = app.emit(SETTINGS_CHANGED, &saved);
    Ok(saved)
}

/// A piece of UI state the project remembers by name (breakpoints, ...), kept in the project's folder.
pub async fn project_state_get(
    app: &App,
    project_id: String,
    key: String,
) -> Reply<Option<String>> {
    app.state()
        .core
        .workspaces
        .get_state(&project_id, &key)
        .await
}

pub async fn project_state_set(
    app: &App,
    project_id: String,
    key: String,
    value_json: String,
) -> Reply<()> {
    app.state()
        .core
        .workspaces
        .set_state(&project_id, &key, &value_json)
        .await
}

pub async fn load_workspace(app: &App, project_id: String) -> Reply<Option<String>> {
    let state = app.state();
    state.core.workspaces.load(&project_id).await
}

pub async fn save_workspace(app: &App, project_id: String, layout: String) -> Reply<()> {
    let state = app.state();
    state.core.workspaces.save(&project_id, &layout).await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn a_project_is_a_new_folder_with_its_files_and_is_listed() {
        let core = Core::in_memory().await.unwrap();
        let dir = tempfile::tempdir().unwrap();
        let project = create_in(&core, "Face Finder", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = std::path::Path::new(&project.root_path);
        assert!(root.ends_with("Face Finder"));
        assert!(
            root.join("projectspec.json").is_file()
                && root.join("workflows").is_dir()
                && root.join(".gitignore").is_file()
        );
        assert!(
            !root.join(".mlstudio").exists(),
            "nothing but the project's own files"
        );
        assert_eq!(
            projectfile::load(root).unwrap().unwrap().name,
            "Face Finder"
        );
        assert_eq!(core.projects.list().await.unwrap().len(), 1);
    }

    #[tokio::test]
    async fn a_taken_folder_is_refused_untouched_and_unlisted() {
        let core = Core::in_memory().await.unwrap();
        let dir = tempfile::tempdir().unwrap();
        let taken = dir.path().join("Faces");
        std::fs::create_dir_all(&taken).unwrap();
        std::fs::write(taken.join("notes.txt"), "mine").unwrap();
        let e = create_in(&core, "Faces", dir.path().to_str().unwrap())
            .await
            .unwrap_err();
        assert_eq!(e.code, ErrorCode::AlreadyExists);
        assert_eq!(
            std::fs::read_to_string(taken.join("notes.txt")).unwrap(),
            "mine"
        );
        assert_eq!(std::fs::read_dir(&taken).unwrap().count(), 1);
        assert!(core.projects.list().await.unwrap().is_empty());
    }

    #[tokio::test]
    async fn a_failed_listing_leaves_no_folder_and_an_empty_folder_stays() {
        let core = Core::in_memory().await.unwrap();
        let dir = tempfile::tempdir().unwrap();
        let loc = dir.path().to_str().unwrap();
        // A name the list refuses (two lines) but a folder name can be made from.
        let e = create_in(&core, "two\nlines", loc).await.unwrap_err();
        assert_eq!(e.code, ErrorCode::InvalidRequest);
        assert_eq!(
            std::fs::read_dir(dir.path()).unwrap().count(),
            0,
            "the folder that was made is removed again"
        );
        // An empty folder that was already there is used, and if listing fails it is emptied, not deleted.
        let empty = dir.path().join("two-lines");
        std::fs::create_dir_all(&empty).unwrap();
        assert!(create_in(&core, "two\nlines", loc).await.is_err());
        assert!(empty.is_dir() && std::fs::read_dir(&empty).unwrap().count() == 0);
        let ok = create_in(&core, "Fresh", loc).await.unwrap();
        assert!(std::path::Path::new(&ok.root_path)
            .join("projectspec.json")
            .is_file());
    }

    #[tokio::test]
    async fn the_same_name_twice_is_refused_the_second_time() {
        let core = Core::in_memory().await.unwrap();
        let dir = tempfile::tempdir().unwrap();
        let loc = dir.path().to_str().unwrap();
        create_in(&core, "Same", loc).await.unwrap();
        assert_eq!(
            create_in(&core, "Same", loc).await.unwrap_err().code,
            ErrorCode::AlreadyExists
        );
        assert_eq!(core.projects.list().await.unwrap().len(), 1);
    }

    #[tokio::test]
    async fn bad_names_and_locations_say_so_and_make_nothing() {
        let core = Core::in_memory().await.unwrap();
        let dir = tempfile::tempdir().unwrap();
        let loc = dir.path().to_str().unwrap();
        assert!(create_in(&core, "...", loc).await.is_err());
        assert!(create_in(&core, "x", "relative").await.is_err());
        assert!(
            create_in(&core, "x", dir.path().join("missing").to_str().unwrap())
                .await
                .is_err()
        );
        assert_eq!(std::fs::read_dir(dir.path()).unwrap().count(), 0);
    }
}
