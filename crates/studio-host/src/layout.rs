//! Where a project keeps what ML Studio makes. `.mlstudio` holds only configuration (the files that define the
//! environment, `.mlstudio/python/`); what is made or large lives beside the project's own files:
//!
//! ```text
//! .venv/       the project's Python environment
//! runs/        one folder per run (metrics, checkpoints, logs)
//! registry/    registered model versions
//! models/      what training writes
//! ```
//!
//! An earlier version kept runs and registered models inside `.mlstudio`; `migrate` moves them.

use std::path::{Path, PathBuf};

use studio_core::Core;

/// `(from, to)` for each folder moved.
pub(crate) type Moves = Vec<(PathBuf, PathBuf)>;

/// Moves `.mlstudio/runs` to `runs` and `.mlstudio/registry` to `registry`. A destination that already exists is
/// left alone (and so is its source: nothing is merged or overwritten). The old environment
/// (`.mlstudio/python/.venv`) is **not** moved, because a virtual environment cannot be moved; the project makes a
/// new one at `.venv` and the old one can be deleted.
pub(crate) fn migrate(root: &Path) -> Moves {
    let mut moved = vec![];
    for name in ["runs", "registry"] {
        let (from, to) = (root.join(".mlstudio").join(name), root.join(name));
        if from.is_dir() && !to.exists() && std::fs::rename(&from, &to).is_ok() {
            moved.push((from, to));
        }
    }
    moved
}

/// `migrate` and the stored run paths that follow the move.
pub async fn migrate_project(core: &Core, project_id: &str, root: &Path) {
    for (from, to) in migrate(root) {
        if from.ends_with("runs") {
            let (old, new) = (from.display().to_string(), to.display().to_string());
            if let Err(error) = core.runs.rebase_paths(project_id, &old, &new).await {
                tracing::warn!(%error, "run paths were not updated after moving the runs folder");
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn write(path: &Path) {
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, "x").unwrap();
    }

    #[test]
    fn runs_and_registry_move_out_of_the_config_folder() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        write(&root.join(".mlstudio/runs/a/metrics.jsonl"));
        write(&root.join(".mlstudio/registry/cls/v1/m.onnx"));
        write(&root.join(".mlstudio/python/pyproject.toml"));
        let moved = migrate(root);
        assert_eq!(moved.len(), 2);
        assert!(
            root.join("runs/a/metrics.jsonl").is_file()
                && root.join("registry/cls/v1/m.onnx").is_file()
        );
        assert!(!root.join(".mlstudio/runs").exists() && !root.join(".mlstudio/registry").exists());
        assert!(
            root.join(".mlstudio/python/pyproject.toml").is_file(),
            "configuration stays"
        );
        assert!(migrate(root).is_empty(), "done once");
    }

    #[test]
    fn an_existing_destination_is_never_merged_or_overwritten() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path();
        write(&root.join(".mlstudio/runs/old/x"));
        write(&root.join("runs/new/y"));
        assert!(migrate(root).is_empty());
        assert!(root.join(".mlstudio/runs/old/x").is_file() && root.join("runs/new/y").is_file());
    }

    #[test]
    fn nothing_to_move_is_fine_and_the_old_environment_is_left_where_it_is() {
        let dir = tempfile::tempdir().unwrap();
        assert!(migrate(dir.path()).is_empty());
        write(&dir.path().join(".mlstudio/python/.venv/bin/python"));
        assert!(migrate(dir.path()).is_empty());
        assert!(dir
            .path()
            .join(".mlstudio/python/.venv/bin/python")
            .is_file());
    }

    #[tokio::test]
    async fn stored_run_paths_follow_the_move() {
        let dir = tempfile::tempdir().unwrap();
        let core = Core::in_memory().await.unwrap();
        let project = core
            .projects
            .create("p", dir.path().to_str().unwrap())
            .await
            .unwrap();
        let root = PathBuf::from(&project.root_path);
        let old = root.join(".mlstudio/runs/a");
        write(&old.join("metrics.jsonl"));
        core.runs
            .create(studio_core::NewRun {
                id: "a",
                project_id: &project.id,
                kind: "train",
                name: "a",
                config: &serde_json::json!({}),
                run_dir: &old.display().to_string(),
                resumed_from: None,
            })
            .await
            .unwrap();
        migrate_project(&core, &project.id, &root).await;
        let run = core.runs.get("a").await.unwrap();
        assert_eq!(run.run_dir, root.join("runs/a").display().to_string());
        assert!(Path::new(&run.run_dir).join("metrics.jsonl").is_file());
    }
}
