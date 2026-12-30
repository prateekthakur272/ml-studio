//! Runs that load a model file (conversion, pickle loading) get a service of their own, in a sandbox that can
//! write one empty folder of the run and nothing else of the project. The host, not that sandbox, then puts the
//! finished file among the project's models.

use std::path::{Path, PathBuf};

use serde_json::{json, Value};
use workers::WorkerSpec;

/// The kinds of task that open a model file with the project's libraries.
pub(crate) fn applies(task_type: &str) -> bool {
    matches!(
        task_type,
        "load.pickled_model" | "convert.pytorch_to_onnx" | "convert.weights_to_onnx"
    )
}

pub(crate) struct Isolated {
    /// The only folder of the project the task can write.
    out: PathBuf,
    /// Where the finished file belongs.
    into: PathBuf,
}

impl Isolated {
    /// The service and the settings to run `config` with, and where its result is to go.
    pub(crate) fn prepare(
        spec: &WorkerSpec,
        config: &Value,
        run_dir: &Path,
    ) -> Result<(WorkerSpec, Value, Self), String> {
        let path = |key: &str| {
            config
                .get(key)
                .and_then(Value::as_str)
                .map(PathBuf::from)
                .ok_or_else(|| format!("The run has no `{key}`."))
        };
        let into = path("output_dir")?;
        // The run's own folder is in the app's folder (its history); only its `out` folder is writable by the task.
        let out = run_dir.join("out");
        std::fs::create_dir_all(&out)
            .and_then(|()| out.canonicalize())
            .map_err(|e| format!("The run's output folder could not be made: {e}"))
            .map(|out| {
                let mut spec = spec.clone();
                if let Some(policy) = &mut spec.sandbox {
                    policy.writable = vec![out.clone()];
                }
                let mut config = config.clone();
                config["output_dir"] = json!(out);
                (spec, config, Isolated { out, into })
            })
    }

    /// Moves what the task made into the project's models, under a name that is free. Call it only once the
    /// task's processes have ended.
    pub(crate) fn publish(&self, produced: &Path) -> Result<PathBuf, String> {
        let refused = || "The run left something other than a model file.".to_string();
        // The task could write here, so nothing it left is followed: not a link, and not a folder swapped for one.
        let is_file = std::fs::symlink_metadata(produced).is_ok_and(|m| m.is_file());
        let inside = produced
            .parent()
            .and_then(|p| p.canonicalize().ok())
            .is_some_and(|p| p == self.out);
        if !is_file || !inside {
            return Err(refused());
        }
        let stem = produced
            .file_stem()
            .and_then(|s| s.to_str())
            .ok_or_else(refused)?;
        let suffix = produced
            .extension()
            .and_then(|s| s.to_str())
            .filter(|s| matches!(*s, "onnx" | "safetensors"))
            .ok_or_else(refused)?;
        let fail = |e: std::io::Error| format!("The model could not be saved: {e}");
        std::fs::create_dir_all(&self.into).map_err(fail)?;
        let mut target = self.into.join(format!("{stem}.{suffix}"));
        let mut number = 0;
        while std::fs::symlink_metadata(&target).is_ok() {
            number += 1;
            target = self.into.join(format!("{stem}-{number}.{suffix}"));
        }
        std::fs::rename(produced, &target).map_err(fail)?;
        Ok(target)
    }

    pub(crate) fn clean(&self) {
        let _ = std::fs::remove_dir_all(&self.out);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn prepared(root: &Path) -> (WorkerSpec, Value, Isolated) {
        let mut spec = WorkerSpec::new(workers::Role::Tasks, "p", root, root, root);
        spec.sandbox = Some(sandbox::Policy {
            writable: vec![root.join("app/runs"), root.join("artifacts/models")],
            ..sandbox::Policy::default()
        });
        // A run's folder is in the app's folder, not in the project.
        let config = json!({"project": root, "output_dir": root.join("artifacts/models"), "source": "/m.pt"});
        Isolated::prepare(&spec, &config, &root.join("app/runs/p/r1")).unwrap()
    }

    #[test]
    fn the_task_can_write_only_its_own_empty_folder() {
        let dir = tempfile::tempdir().unwrap();
        let (spec, config, isolated) = prepared(dir.path());
        assert_eq!(spec.sandbox.unwrap().writable, vec![isolated.out.clone()]);
        assert_eq!(config["output_dir"], json!(isolated.out));
        assert!(isolated.out.ends_with("runs/p/r1/out"));
    }

    #[test]
    fn a_result_never_replaces_a_model() {
        let dir = tempfile::tempdir().unwrap();
        let (_, _, isolated) = prepared(dir.path());
        let models = dir.path().join("artifacts/models");
        std::fs::create_dir_all(&models).unwrap();
        std::fs::write(models.join("m.onnx"), "old").unwrap();
        std::fs::write(isolated.out.join("m.onnx"), "new").unwrap();
        let saved = isolated.publish(&isolated.out.join("m.onnx")).unwrap();
        assert_eq!(saved, models.join("m-1.onnx"));
        assert_eq!(
            std::fs::read_to_string(models.join("m.onnx")).unwrap(),
            "old"
        );
    }

    #[cfg(unix)]
    #[test]
    fn links_and_files_elsewhere_are_refused() {
        let dir = tempfile::tempdir().unwrap();
        let (_, _, isolated) = prepared(dir.path());
        let secret = dir.path().join("secret.onnx");
        std::fs::write(&secret, "theirs").unwrap();
        std::os::unix::fs::symlink(&secret, isolated.out.join("m.onnx")).unwrap();
        assert!(isolated.publish(&isolated.out.join("m.onnx")).is_err());
        assert!(isolated.publish(&secret).is_err());
        assert!(secret.is_file());
    }
}
