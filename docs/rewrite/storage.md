# Storage

The rule (D-067, D-070, D-072, D-077): **a project holds what you author or choose to keep; the app holds history and activity on
this computer. Every file the apps write is JSON (or JSON Lines for rows appended one at a time).** There is no database. A
project's id is made from its folder's path, so nothing in the project says who it is. The full layout of a project is in
`docs/project-structure.md`.

The exceptions are not ours: uv's `pyproject.toml`, `uv.toml` and `uv.lock`, notebooks (`.ipynb`, which is JSON), `.gitignore`, and
the model and weight files and what a task writes (checkpoints, results).

## A project's folder

```
projectspec.json                              meta, preferences, python.version, mounts, artifact lists, what the project asks for
pyproject.toml  uv.toml  uv.lock  .venv/      the Python environment
artifacts/models/  artifacts/weights/         the model and weight files
artifacts/models/<model>/model.json           the counter that only goes up, and which version is in production
artifacts/models/<model>/v<n>/<file>  version.json   the model file, its hash, stage, tags, notes, source run, metrics
workflows/<name>.json                         workflow definitions
workflows/presets/<kind>/<name>.json          saved settings for runs
notebooks/                                    .ipynb files
```

- **The project's name** is the one the person gave it in the app, else `name` in `projectspec.json`, else the folder's name.
- **Paths inside a record** that are inside the project are stored relative to it.
- **Every file says `version: 1` where it is a record.** Readers refuse unknown keys in the project file and the workflows (a typo
  must not quietly change what the project asks for) and keep them where they rewrite a record.

## The app's folder

```
<app data>/
  projects.json                       the project folders, when each was opened, and the name given in the app
  settings.json
  trust.json                          the key that signs approvals; it never goes into a project
  approvals/<project id>.json         what the person approved on this computer for a project, each entry signed
  workspaces/<hash of the path>.json  the layout of a project's window and small UI state (breakpoints)
  processes/<id>.json                 processes the app started
  pythons/                            Pythons uv downloaded: shared tools, not project data
  runs/<project id>/<run id>/         one run
    run.json                          settings, status, progress, result, error, the run it continues
    metrics.jsonl                     one row per epoch (training writes it)
    output.jsonl                      the end of the run's output (one JSON string per line)
    ...                               checkpoints (last.pt, best.pt), result.json, whatever the task made there
  runs/<project id>/workflows/<id>/run.json     a workflow run: the definition it ran and each step's state
```

- **A resumed training** is a new run folder. It starts with the old run's `last.pt` and `best.pt` (hard-linked, copied when the
  disk does not allow links; training replaces them with new files, so the old run's stay as they were) and its `metrics.jsonl`,
  and its record names the run it continues. A run left going when the app closed is `interrupted`, and can be resumed.
- **The model a run makes** is written in the project's `artifacts/models/` and listed in `projectspec.json`; the run that made it
  stays in the app's history. A conversion or a load runs in a service of its own that can write only its run's `out` folder; the
  host then moves the finished file into the project.

The **Flutter app** uses its own folder for the host (`<support>/host`, the same layout as above) and keeps `settings.json`,
`state.json` (preferences, window, the tabs each project had open) and `logs/` beside it, and per project, in
`projects/<key of the path>/`: `sandbox.json`, `notebooks.json`, `playground.json`, `dataset_splits.json` and one JSON file per item
for `tasks/`, `evaluations/` and `training/` (its own bookkeeping; the runs themselves are the host's). Its models are the files its
project file lists (an import copies the file into `artifacts/`; removing a model deletes it), its datasets are the mounts in
`projectspec.json` (kept by the host), and its preferences are in `projectspec.json`. There is no SQLite anywhere in either app.

## How files are written and read

- **Whole-or-nothing:** a write goes to a temporary file in the same folder and is renamed over the real one, so a reader or a
  crash never sees half a file. Changes to one record are serialized.
- **Metrics and the run's output are appended** as JSON Lines (a row or a line at a time); the output is cut to its last 16 KiB when
  it grows past four times that.
- **Lists are read from the folders**; there is no index that can go stale. A record that cannot be read is skipped in a list and
  named, with its path and the reason, by `project_check`. Asked for by id it is an error that names the file.
- **An approvals file that cannot be read** approves nothing until it is fixed or removed. A `projectspec.json` that cannot be read
  is an error that says where; it is never replaced by a guess.
- **`project_check`** lists the files that cannot be used (records, approvals, presets), versions whose model file is missing and
  model files that have no record. It changes nothing.

## Approvals travel with nothing

A manifest approval, a notebook trust, a granted outside path, a mounted dataset or sample folder and the chosen interpreter are
records of something the person allowed on *this* machine, so they are in the app's folder and not in the project, each carrying a
keyed hash (HMAC-SHA256 over the kind, the project id and the entry's fields) made with the key in `trust.json`. A project folder
that arrives from somewhere else brings no approvals: the person is asked again, and an entry added by hand without the key is
refused. A copy of a project made on this machine is another folder, so another project.

## Taking a project off the list

Removes the path, and everything the app kept for it: the layout and UI state, what was approved, and its run history. The folder
and everything in it stay; opening the folder again lists it as a new project that nothing has been approved for.

## No older data

Earlier builds kept records in SQLite and in YAML files (`studio.db`, `metadata.db`, `.mlstudio/`, `projectspec.yaml`, `runs/`,
`registry/`, `configs/`, `mounts/`). They are **not read**. A project's model files in `artifacts/` and its notebooks are still
there.

## Other stores

- **DuckDB / Parquet:** the query engine for datasets, run inside the dataset worker on project files.
- Secrets are never stored in either place (OS credential store).
