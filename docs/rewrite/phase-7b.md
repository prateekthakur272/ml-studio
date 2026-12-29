# Phase 7b: model registry (done; Docker/SSH/remote, plugins and collaboration are not started)

## What it is

Named, numbered versions of models. **Registering copies the file** into the project
(`.mlstudio/registry/<name>/v<n>/<file>`) and records its SHA-256, so retraining that overwrites the original (the
trainer writes `models/<name>.onnx` every time) cannot change a registered version. Each version has a stage, tags,
notes, the run it came from and the numbers that run had.

## Parts

- **`crates/registry`** (new project): `store` (copies one file, streaming, hashing as it goes, whole-or-nothing,
  refuses folders and an existing target), `verify` (intact, changed with the new hash, or missing), `remove`
  (a version's folder; the model's folder when empty), `valid_name`, `safe_file_name` (no folders or odd characters).
  It knows nothing of the database.
- **`studio-core`:** migration `0007_model_versions.sql`, `ModelVersions`.
  - Versions are numbered per name by a **counter that only goes up** (`model_counters`), so a number is never given
    to two different files, also after its version was deleted. (A first draft used MAX+1, which reuses the number of a
    deleted newest version; a test showed it and it was changed.)
  - Stages: `none`, `staging`, `production`, `archived`. **At most one version of a name is in production:** promoting
    one archives the previous one in the same transaction. A version in production cannot be deleted.
  - Tags (up to 10, letters, digits, `-_.`, once each) and notes (4000 characters) are checked.
- **Host (`model_registry.rs`):** `model_register` (from a model file by full path, **or** from a completed training
  run, which also records the run's last metrics row), `model_list`, `model_set_stage`, `model_update`, `model_delete`
  (the record goes first, which refuses a production version before anything is touched; then the files),
  `model_verify` (re-reads the stored file off the async threads), `model_file_path`. The copy is made beside first,
  the record created, then the folder moved into place; if the move fails the record is removed again, so there is never
  a record without its file.
- **UI (Registry, centre tab):** register from a finished training or a file (a new version if the name exists); models
  with versions, a stage selector, size, hash, date, source run, numbers; Verify (reads the file again and says intact,
  changed or missing), Show path, edit tags and notes, delete with a second click. "Register this model" on a completed
  training in Experiments.

## Decisions

- Registered models are **copies**, not links: a registry that follows a moving file does not register anything.
  The cost is disk (a model is stored twice).
- Files only (not folders), and **local only**: nothing leaves the project. Sharing a registry is part of the
  collaboration feature, not built.

## Tests

- `crates/registry` 7 (copy keeps content after the original changes, a 3 MiB streamed file, folders/missing/existing
  refused, tampered and missing files found, unsafe names, removal keeps other versions).
- `studio-core` 33 (5 new: per-name numbering that is never reused, one production version, tags and notes checks,
  cascade with the project).
- Host (6 new, plain functions over a real in-memory database and real folders): a file registered as a copy and
  versions counting up, a finished training registered with its numbers while evaluations and running runs are refused,
  bad requests leave no half copies, deleting removes record and files but refuses production, changed/missing found.
  **Real torch training (ignored by default, ran and passed): the model it made is registered; the copy is byte-for-byte
  the ONNX file, carries the run's real `train_loss`, and verifies intact.**
- Frontend 267 total (registry: grouping, name suggestion, the view's every action, errors, register from a run or file;
  Experiments' register button).

## Known limits

- **The registry is not connected to the rest yet:** the playground, evaluations and workflows take a model **file
  path**; "Show path" gives the registered file's path to paste, but there is no "pick from the registry" selector and a
  workflow step cannot say "the production version of X". Not built.
- Stage names are labels: nothing deploys or serves a "production" model.
- No comparison between versions, no lineage graph beyond the source run, no export or import of a registry.
- Verify reads the whole file (slow for large models, no progress, no cancel).
- A model registered from a path is trusted as given: the registry does not look inside the file (it is not
  inspected or loaded).
- Not exercised in a real window; no Windows or Linux run.
