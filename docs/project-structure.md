# Project structure (final, D-077)

**Status: built** (see "What changed in the code"). Old YAML files and `runs/`, `registry/`, `configs/` folders are not read.

Two rules govern everything:

1. **Only JSON and JSON Lines.** Every file the apps write is `.json` (or `.jsonl` for rows appended one at a time). The exceptions
   are not ours: uv's `pyproject.toml`, `uv.toml` and `uv.lock`, notebooks (`.ipynb`, which is JSON), `.gitignore`, and the model
   and weight files themselves.
2. **The project holds what you author or choose to keep. The app holds history and activity on this computer.** A project's id is
   made from its folder's path, so nothing in the project says who it is.

## A project

```
my-project/
├─ projectspec.json          meta, preferences, python version, mounts, artifact lists, and what the project asks for
├─ pyproject.toml            the Python environment (uv's own files)
├─ uv.toml
├─ uv.lock
├─ .venv/                    the environment itself (not committed)
├─ artifacts/
│  ├─ models/                the model files; registered versions are <model>/v<n>/ with a version.json
│  └─ weights/               weight files that can be made runnable
├─ workflows/
│  ├─ <name>.json            workflow definitions
│  └─ presets/<kind>/<name>.json    saved run settings (kind: train, evaluate, convert)
├─ notebooks/                .ipynb files
└─ .gitignore                .venv/, __pycache__/, .ipynb_checkpoints/
```

### `projectspec.json`

```json
{
  "version": 1,
  "name": "Faces",
  "description": "Finds faces",
  "python": { "version": "3.12", "interpreter": null },
  "preferences": {
    "default_format": "onnx",
    "show_warnings": true,
    "auto_fit_on_open": true,
    "copy_external_data": false
  },
  "sandbox": { "network": false, "readable": [] },
  "mounts": {
    "datasets": ["/data/coco", { "name": "faces", "path": "/data/some-faces-v2" }],
    "dir": ["/data/samples"]
  },
  "artifacts": {
    "models": ["artifacts/models/net.onnx"],
    "weights": ["artifacts/weights/resnet.safetensors"]
  }
}
```

- **Requests.** `python.interpreter`, `sandbox.network`, `sandbox.readable` and every mount that points outside the project are
  requests: they are used only after the person approves exactly them (the approval is kept in the app, never in the project).
  Everything else (`name`, `description`, `python.version`, `preferences`, `artifacts`, mounts inside the project) asks for nothing.
- **Mounts.** Data stays where it is, read-only, never copied. A mount's name is its folder's name (anything but letters, digits,
  `-`, `_` becomes `-`, at most 40 characters) unless the entry is `{ "name", "path" }`. Two folders with the same name are
  numbered in list order (`coco`, `coco-2`), so a list that repeats a name should give names. Relative paths are inside the project.
- **Artifacts.** The lists are authoritative: they say which files in `artifacts/` are the project's models and weights. A file in
  the folder that is not listed is shown as unlisted, with an action to add it. Paths are relative to the project and inside it; a
  path that is missing, or leaves the project, is shown as a problem and not used. The app keeps the lists in step (import,
  rename, delete, "make runnable", a finished training or conversion). Registered versions are not in the lists: the registry's
  own records (`version.json`) hold them.
- **Writing.** The app writes the file whole, whole-or-nothing (a temporary file renamed over it). A file that cannot be read is
  never replaced: the change is refused and the problem is shown.
- **Unknown keys are errors**, with the place. A typo must not quietly change what the project asks for.

### Registered versions

`artifacts/models/<model>/model.json` holds the counter that only goes up and which version is in production.
`artifacts/models/<model>/v<n>/` holds the model file and `version.json` (file, hash, stage, tags, notes, the run it came from and
its numbers). A model's `<name>.run.json` may sit beside it with how it was made (settings, dataset name, final numbers).

## What the app keeps (outside the project)

```
<app data>/
├─ projects.json             the project folders, when each was opened, and a name given in the app
├─ settings.json
├─ trust.json                the key that signs approvals
├─ approvals/<project id>.json     what was approved on this computer, each entry signed
├─ workspaces/<hash>.json    layout, open tabs, breakpoints (Tauri app)
├─ processes/<id>.json       processes the app started
├─ pythons/                  Pythons uv downloaded, shared by all projects
└─ runs/<project id>/<run id>/     the work folder of a run (D-090): what a task makes while it goes
   ├─ metrics.jsonl          one row per epoch, as the task writes it
   ├─ output.jsonl           the end of the run's output
   └─ ...                    checkpoints (last.pt, best.pt), result.json, whatever the task made
```

The record of a run is the project's, next to its other files (D-090):

```
<project>/runs/<run id>/
   ├─ run.json               settings, status, progress, result, error, the run it continues
   └─ metrics.jsonl          one row per epoch, copied here when the run is over
<project>/runs/workflows/<id>/run.json     workflow runs
```

Notebook cells cannot write `runs/`. Builds before D-090 kept the records in the app folder: they are copied into the project
the first time the project's runs are listed (nothing is removed from the app's folder). The Flutter app's own bookkeeping (sandbox choice,
notebook list, playground settings, dataset splits, task, training and evaluation lists) is JSON in `<support>/projects/<key>/`,
and so is how the project was left (`workspace.json`, D-091): open editors, navigator, graph zoom, playground workbench.

### What this means

- **Moving or copying a project** takes its models, registry, workflows, presets, notebooks, spec and the records and metrics of its
  runs with it. It does not take checkpoints, raw output or approvals. Moving a folder on the same computer loses those, because
  they are keyed by the path (a project's id is made from its path).
- **A model made by a run** is in `artifacts/models/` and listed in the spec; the record of the run that made it is in the project's `runs/`.
- **Resuming a training** reads its checkpoint from the app folder.
- **Removing a project** from the list deletes its approvals, layout and the work folders of its runs in the app. The folder, with its run records, is kept.
- **The Python runtime is stateless** (D-073): it keeps none of this. The host writes every file here.

## What changed in the code

1. `projectspec.yaml` becomes `projectspec.json`: the `projectfile` crate, the host, both apps, the Flutter reader (which drops
   the YAML package) and the docs. Add `artifacts:` and keep `mounts:` as built.
2. Workflows, presets, run records, version records and approvals are written as JSON (`workflows` and `studio-core` crates, host).
3. Runs move to `<app data>/runs/<project id>/<run id>/`; the run folder given to a task is there; resume, delete and listing follow.
4. The registry moves under `artifacts/models/<model>/`; `configs/` becomes `workflows/presets/`; `registry/`, `configs/` and `runs/`
   leave the project template and `.gitignore`.
5. The `artifacts:` lists are kept in step by import, rename, delete, conversion and training; the Flutter and Tauri model lists
   read the spec, not the folder.
6. Old YAML files, `runs/`, `registry/` and `configs/` folders in existing projects are not read or migrated.

## How the Flutter app shows a project

The side pane is one tree, not a file browser (`features/projects/project_explorer.dart`). It uses the real folder names and
puts a tile where a person would otherwise open a file:

```
Pets/
  Overview                 the project's settings (projectspec.json is edited here, never shown)
  Environment              one tile for .venv, pyproject.toml, uv.toml and uv.lock: the Environment tab (Python and packages)
  artifacts/
    models/                one tile per model, whatever files go with it
    weights/               one tile per weights file
  datasets/                the mounted datasets (they are in projectspec.json, not in a folder)
  notebooks/               one tile per notebook, named without `.ipynb`
  workflows/               one tile per workflow, opening a panel to edit, run and cancel it
    presets/               one tile per preset, opening a panel with the same fields as a run
  runs/                    training/ and evaluations/ (the records are in the project's own `runs/`; checkpoints are in the app's folder)
  data/ ...                anything else the person put in the folder, listed as it is
```

Clicking the project row opens the project editor (General, Python, Data, Sandbox, Artifacts); its arrow folds the tree.

Around the tree: an icon strip chooses what the left pane shows (Project, Find, Issues, Runs); the toolbar has an activity
viewer (what is running, how far, and a list to cancel from); each editor has a jump bar (path with sibling menus, back and
forward); the right pane has Details, Help and History for the open editor. Details is about what is open: a model, a
dataset, an evaluation, a training run, a workflow, a preset, the environment or a notebook; the project's own facts show
for everything else.

Hidden: `projectspec.json`, `.venv`, `pyproject.toml`, `uv.toml`, `uv.lock`, `.gitignore`, `.git`, `__pycache__`,
`.ipynb_checkpoints`, `.DS_Store`. The earlier Files view of the raw folder is gone.
