# Phase 14: files, not a database

Decision D-072. Everything a project or the app remembers is a plain file; the SQLite databases (`studio.db`, `.mlstudio/state.db`)
and `sqlx` are gone from the Rust crates.

## What was built

- `crates/studio-core`: `files.rs` (whole-or-nothing writes, reads that name a bad file, appends, relative paths, ISO times),
  `project_files.rs` (a project's id from its path; sealed approvals in the app's `approvals/<id>.yaml`; the app's `projects.json`), and the stores (`runs`, `workflow_runs`, `model_versions`,
  `manifest_trust`, `notebooks`, `access_grants`, `dataset_mounts`, `interpreters`, `processes`, `settings`, `workspace`) over files
  with the same public methods as before. `Core::check_project` lists files that cannot be used.
- `crates/studio-host`: a run's folder is `runs/<id>/`; the trainer's own `metrics.jsonl` is the metrics (the host no longer copies
  rows); a resumed training starts a new folder with the old checkpoints (hard-linked) and metrics; registering a model moves the
  copy into the folder the record made; `presets.rs` (`config_list`, `config_save`, `config_delete`) and `project_check`;
  the project file (which holds the mounts) is protected from sandboxed notebooks.
- Mounts moved into the spec (`mounts:` with `datasets:` and `dir:`, D-076); `mounts/` is gone and an older one is merged at open.
- `crates/projectfile`: new projects get `configs/{train,evaluate,convert}` and a `.gitignore` with no `.mlstudio` lines (a project has none).
- `desktop-experimental`: typed calls for presets and the check in `ipc.ts`.

- `desktop-stable`: `file_repositories.dart` replaces the SQLite repositories: projects come from the host, models are the files in
  `artifacts/`, datasets are the mounts, and its own bookkeeping is JSON in the app's folder per project (`project_app_files.dart`);
  import always copies into the project; preferences are read from `projectspec.yaml` and written by the host. The SQLite
  dependency, the old-schema migrations and the legacy-id migration are gone.
- `projectspec.yaml` gained `description`, `python.version` (used when the environment is made) and `preferences:` (host commands
  `project_preferences`, `project_preferences_set`); none of it is a request, so changing it needs no approval.
- The run's output is `output.jsonl` (JSON Lines, a string per line), the seal key is `trust.json`; `metrics.jsonl` stays.

## Not done

- No screen uses `configs/` yet: the commands and types exist, a "load / save preset" control on the run forms does not.
- Records of earlier builds are not read (the owner chose to drop them).
- A training task may write any folder under `runs/` (its sandbox is the whole folder), so it could edit another run's record;
  records are plain data and the host rewrites its own at the end of a run.

## Phase 14b: the final structure (D-077)

Built after the first part: `projectspec.json` (with `mounts`, `artifacts`, `preferences`, `python.version`), every record in JSON,
run history in the app's folder (`runs/<project id>/<run id>/`), the registry under `artifacts/models/<model>/`, presets under
`workflows/presets/<kind>/`, workflows as JSON, `notebooks/` at the root, and no YAML anywhere the apps write. The host keeps the
`artifacts:` lists in step (`artifact_list`, `artifact_add`, `artifact_remove`, `artifact_delete`, `artifact_rename`; a model a run
makes is listed when the run completes); the Flutter app's models are the listed files. The layout migrations are gone: old YAML
projects are not read. See `docs/project-structure.md`.

## Jupyter moved into `integrations/jupyter` (D-078)

Kernels are the host's. `integrations/jupyter` starts one confined `ipykernel` per notebook through the supervisor and
speaks the Jupyter protocol over ZeroMQ; the runtime lost `services/notebook.py`, `notebook.proto`, its generated
bindings and `jupyter-client`. `Role::Notebook` in `crates/workers` is only the confinement role now. The supervisor
gained `interrupt` (SIGINT to the process group; not on Windows).

Verified: 13 jupyter tests (real ipykernel, incl. a confinement test), supervisor 33, host 133 (+ the ignored real
notebook-in-sandbox test, passed), workers, bridge, clippy, ruff, runtime pytest 731, Flutter 368, React 336, and the real
Flutter→host test "a project gets its environment, then a notebook runs a cell in it". Not verified: Linux, Windows,
the tcp transport.
