# Phase 13: the project layout, the mounts, and the app's own state

## The layout (D-071)

```
.venv/  pyproject.toml  uv.toml  uv.lock  projectspec.yaml
mounts/datasets.yaml  mounts/directory.yaml
artifacts/models/  artifacts/weights/
```

- `mlstudio.yaml` is now `projectspec.yaml`, and no longer names datasets. `projectfile::migrate_legacy` moves an older file
  (and the datasets it named, to `mounts/datasets.yaml`) when the project is opened.
- **Mounts**: `crates/projectfile/src/mounts.rs` reads and writes the two files (names of 1 to 40 letters, digits, `-`, `_`;
  unknown keys are errors with the file name). The host treats them as before (a mount made here is sealed in `state.db` and
  overrides the file's path on this computer) and also writes a new name into the file. The places outside the project that the
  files name join the project's approval request (`Grants.datasets`, `Grants.directories`, one fingerprint); mounting something
  yourself keeps what was approved approved. Sample folders have their own commands (`directory_mounts`, `directory_mount`,
  `directory_unmount`), their own sealed table, a "Sample folders" section in the Tauri Datasets tab, and are readable by
  notebooks, which get `MLSTUDIO_DATASETS` and `MLSTUDIO_DIRECTORIES` (JSON, name to full path).
- **Artifacts**: training, conversions and "make runnable" write to `artifacts/models`; `artifacts/weights` is where weights
  live (the Flutter app copies imported weights there and other imported models to `artifacts/models`). New projects start with
  both folders. A `models/` folder of an older project that holds only model files moves to `artifacts/models` (and the stored
  run paths follow); one that holds anything else stays.

## The app's own state (D-070)

The layout of a window (panel sizes, open tabs) and small UI state (breakpoints) are the app's, so they are in the app database
by the project's folder (`app_workspaces`, `app_ui_state`), not in the project; taking a project off the list forgets them. What
an earlier build had put in a project's `state.db` moves back to the app. The Flutter app, which already kept its settings,
window frame and panel sizes in its own files, now also remembers each project's open model tabs there.

A bug found on the way: the bridge kept the ids of closed streams for the whole process, so a second host in the same process
lost the output of calls whose ids matched; they are now kept per host.

## Verified

`projectfile` 27 tests (mount files, grants, migration, the new skeleton), `studio-core` 47, host 121 (mounts in files and
approval, sample folders, migration of `mlstudio.yaml` and `models/`, a `models/` of someone's code left alone), React 336,
Flutter 378, and real runs through the Flutter backends: a notebook that reads a mounted sample folder through
`MLSTUDIO_DIRECTORIES`, a dataset, the runtime client.

## Not verified, and limits

- The training and weights-to-model real runs were not repeated after this change: they need to download packages and the
  network was not reachable. Their earlier runs (before the layout moved) passed.
- Neither app was used by hand; the Flutter app has no screen for sample folders (it can mount datasets, which now write
  `mounts/datasets.yaml`); open tabs are remembered only for model tabs.
- A mounts file written by the app is rewritten whole (comments in it are lost); `projectspec.yaml` is never rewritten.
