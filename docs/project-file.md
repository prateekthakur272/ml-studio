# A project is a folder

The structure is final and written down in `docs/project-structure.md`. In short: a project holds `projectspec.json`, uv's
environment files, `artifacts/`, `workflows/` and `notebooks/`, and **only JSON** that the app writes (uv's TOML files,
notebooks and the model files are not ours). Run history, approvals and the layout are the app's, in its own folder
(`docs/rewrite/storage.md`).

```
my-project/
  projectspec.json                  meta, preferences, python version, mounts, artifact lists, and what the project asks for
  pyproject.toml  uv.toml  uv.lock  what the environment asks for (uv's files; committed)
  .venv/                            the project's Python environment (made with uv; not committed)
  artifacts/
    models/                         the model files; registered versions are <model>/v<n>/ with a version.json
    weights/                        weight files that can be made into runnable models
  workflows/
    <name>.json                     one file per workflow
    presets/<kind>/<name>.json      saved settings for runs (kind: train, evaluate, convert)
  notebooks/                        .ipynb files
  .gitignore
```

**Making one:** "New project…" asks for a name and a *location*. The app makes the folder `<location>/<name>` and starts the
project in it: `projectspec.json`, `artifacts/models` and `artifacts/weights`, `workflows/` (with `presets/`), `notebooks/` and a
`.gitignore`. `pyproject.toml`, `uv.toml`, `uv.lock` and `.venv` appear when you create the environment in Packages
(`uv sync --no-install-project`: what `pyproject.toml` depends on is installed, the project itself is never built), with the
Python version the spec asks for (`python.version`, 3.12 by default). The folder name is the project name with what a file system
cannot hold replaced by `-` (`/ \ : * ? " < > |`); the screen shows the exact folder before you create it. It **never mixes with
what is already there**: a folder that exists and has anything in it is refused (open it as a project instead); an empty one is
used. If something fails midway, what was made is removed again. "Open folder…" turns an existing folder into a project and adds
nothing to it: the app only notes where it is.

**What the app itself keeps** is not in the project: its settings, the sizes of its panels, the tabs it had open, the list of recent
projects, what you approved for each project, and the history of its runs. See `docs/rewrite/storage.md`.

**An older project** (with `projectspec.yaml`, `mlstudio.yaml`, `registry/`, `runs/`, `configs/`, `mounts/` or a hidden
`.mlstudio` folder) is **not read or migrated**: those files are ignored. Its models in `artifacts/` and its notebooks are still
there; list the models in `projectspec.json` (the app shows unlisted ones with a way to add them).

Sandboxed code (notebooks) cannot change `pyproject.toml`, `uv.toml`, `uv.lock` or `projectspec.json`, and `.venv` is read-only to
it. A project's definition is JSON that the app writes: you do not need to edit it, but it can be read, reviewed and put in git.

## `projectspec.json`

```json
{
  "version": 1,
  "name": "Faces",
  "description": "Finds faces",
  "python": { "version": "3.12", "interpreter": ".venv/bin/python" },
  "preferences": {
    "default_format": "onnx",
    "show_warnings": true,
    "auto_fit_on_open": true,
    "copy_external_data": false
  },
  "sandbox": { "network": false, "readable": ["data", "/opt/shared"] },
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

- **Only `version` and `name` are required.** Everything else is left out when it is empty.
- **Unknown keys are errors**, with the line and column. A typo such as `"netwrok"` must not leave the network closed by default
  while you believe it is open.
- **A broken file stops** notebooks, runs and workflows (they say why, with the line) instead of using defaults, and the
  workbench shows a notice.
- **`python.interpreter`** pins the interpreter: the app's interpreter picker then refuses to change it. Without it, the choice
  made in the app is used. **`python.version`** (like `3.12`) is the Python the environment is made with; it is used when the
  environment is created.
- **`sandbox`** decides kernel confinement.
- **`artifacts`** lists the project's model and weight files, as paths relative to the project inside `artifacts/`. The list says
  which files are the project's; a file in `artifacts/models` or `artifacts/weights` that is not listed is shown as unlisted, with
  a way to add it. The app keeps the lists in step when a model is imported, renamed, deleted, made by a training or a conversion.
  A listed path that is missing, or one that leaves the project, is a problem that is shown, not used. Registered versions are
  not listed here: they are the registry's own records (`artifacts/models/<model>/v<n>/version.json`).
- **Permissions need your approval.** Four things run or expose something: `python.interpreter` (the app runs that program),
  `sandbox.network: true`, `sandbox.readable` folders, and datasets or sample folders mounted at a place outside the project. A
  project you open for the first time that asks for any of them shows a notice listing exactly what, and **its notebooks, runs
  and services do not start until you press "Allow these"**. The approval is for exactly those requests: if a later edit (a
  `git pull`) asks for anything different or more, you are asked again; edits to `name`, `description`, `preferences`,
  `python.version` or `artifacts` do not ask. Approval is per project and kept in the app, not in the project, so a cloned project
  cannot approve itself.
- **The app changes only some of it.** It writes the file when a project is created (and never replaces one that exists), and later
  only `description`, `python.version`, `preferences`, `mounts` and `artifacts`, when you change them in its screens (never
  `sandbox` or `python.interpreter`, which are requests). It writes the whole file whole-or-nothing. A file that cannot be read
  is never replaced: the change is refused.

## `workflows/<name>.json`

The file name is the workflow's name (letters, digits, spaces, `-`, `_`).

```json
{
  "steps": {
    "train": {
      "kind": "train",
      "with": { "dataset": "faces", "model": "resnet18", "epochs": 10, "augment": { "flip": true } }
    },
    "check": {
      "kind": "evaluate",
      "needs": ["train"],
      "with": { "model": { "from": "train" }, "dataset": "faces", "split": "val" }
    }
  }
}
```

- `kind` is `train` or `evaluate`. `with` is the settings of the run, as in the run form. A dataset is a name from `mounts`, or
  a path (relative to the project, or full).
- Steps run one at a time in dependency order; steps that do not wait for each other run in the order written.
- `{ "from": "<step>" }` is replaced by that step's output; the step must be in `needs`.
- For a **training**, `dataset` and `weights` are paths (`model` is the architecture name). For an **evaluation**, `dataset` and
  `model` are paths. Relative paths and dataset names become full paths when the workflow starts, so the same file runs in any
  clone of the project.
- Unknown keys in a step are errors with their line. A file that cannot be used is **listed with its reason** in the Workflows
  tab, not left out silently.

## Saved run settings: `workflows/presets/<kind>/<name>.json`

```json
{ "version": 1, "description": "small and quick", "config": { "epochs": 3, "lr": 0.001 } }
```

Loading one fills the form of a run; the run is then checked and started like any other (what it reads must be mounted or
allowed). A file with a mistake is listed with its path and the reason, and does not hide the good ones.

## What the project's tools can reach

Inspecting a model, running one, training, notebooks, the language server and the debugger's program run in a sandbox for
this project: they read the project's folder, the folders `sandbox.readable` names (once approved), and what you have
allowed; they cannot see the rest of your files. A model or dataset **outside** the project asks first ("Allow this project to
read these?") and works as soon as you allow it. **Permissions** in the status bar lists what is allowed and takes each back.
Notebooks have no network unless the approved manifest allows it; nothing else ever has.

## Mounts: datasets and sample folders

**Datasets live outside the project and are mounted by path**: read-only, never copied into the project and never changed.
`mounts:` in `projectspec.json` lists them (COCO and the other popular datasets are mounted here like any other). A dataset's
name is its folder's name unless you give it one, and a name is what runs and workflow files say (`"dataset": "coco"`). `dir:` does
the same for small **folders of sample data for testing**.

```json
{
  "mounts": {
    "datasets": [
      "/data/coco",
      { "name": "faces", "path": "/data/some-faces-v2" }
    ],
    "dir": ["/Users/me/sample-images"]
  }
}
```

- **Names.** The folder's name, with anything but letters, digits, `-` and `_` made `-` (at most 40 characters). Two folders with
  the same name are numbered in the order listed (`coco`, `coco-2`), so reordering such a list renames them: give those a `name`.
  An entry written by the app has a `name` only when it differs from its folder's.
- **Notebooks use them by name.** Each kernel gets `MLSTUDIO_DATASETS` and `MLSTUDIO_DIRECTORIES`, JSON of name to full path
  (`json.loads(os.environ["MLSTUDIO_DATASETS"])["coco"]`), and may read those places (never write them).
- **Mount** in the Datasets tab ("Mount folder…" / "Mount file…", and "Sample folders" below it), or answer "Mount this dataset?"
  the first time an action is given a dataset that is not mounted. The app writes the mount into `projectspec.json` (the whole file, so comments in it are not kept); **Unmount** takes it
  out again (and the data is not touched).
- On another computer a name that the file gives shows as "named in the file, not mounted here" with **Mount here…**: what is
  mounted on this computer wins over the path in the file, which is the author's. Mounting a name the file already has never
  rewrites the file's path.
- A mount at a place **outside the project** is a request to read that place: it is listed in the approval notice like network
  access is, and used only after you approve exactly that. What you mount yourself needs no second approval. A path inside the
  project (a relative path such as `data/coco`) asks for nothing.
- The section is checked: an unknown key, a bad name or an entry without a path is an error with the line, not an empty list.
- A mounted place is readable by the project's tools in their sandbox, and never writable. Other things outside the project (a
  model in Downloads, say) are not mounts: they are allowed one by one (Permissions in the status bar).
