# A project is a folder

**Making one:** "New project…" asks for a name and a *location*. The app makes the folder `<location>/<name>` and
starts the project in it: `mlstudio.yaml`, a `workflows/` folder and a `.gitignore` (which keeps `.mlstudio/` out of
git). The folder name is the project name with what a file system cannot hold replaced by `-` (`/ \ : * ? " < > |`),
so "a/b" becomes "a-b"; the screen shows the exact folder before you create it. It **never mixes with what is
already there**: a folder that exists and has anything in it is refused (open it as a project instead); an empty one
is used. If something fails midway, what was made is removed again. "Open folder…" turns an existing folder into a
project and only adds an empty `.mlstudio` folder to it (the app's marker); it writes no other file.

`.mlstudio` holds **only configuration files**. The environment, the runs and the registry are beside your own files,
where editors and tools look for them. A project made by an earlier version has its runs and registry copies moved out of
`.mlstudio` the first time it is opened. Its old environment (`.mlstudio/python/.venv`) is **not** moved (a virtual
environment cannot be moved): the project makes a new one at `.venv` when you create it in Packages, and the old one can be
deleted.

A project is a folder. Its definition is YAML files in it, which can be edited by hand, reviewed and put in git.

```
my-project/
  mlstudio.yaml          the project manifest
  workflows/             one YAML file per workflow
    pipeline.yaml
  data/ ...              your files
  models/                what training makes
  .venv/                 the project's Python environment (made by the app with uv; not committed)
  runs/                  one folder per training or evaluation run: metrics, checkpoints, logs (not committed)
  registry/              registered model versions (copies, with their hash)
  .mlstudio/python/      configuration only: pyproject.toml, uv.toml and uv.lock, which define the environment
```

## `mlstudio.yaml`

```yaml
version: 1                      # required; this app reads version 1
name: Faces                     # required, informational
python:
  interpreter: .mlstudio/python/.venv/bin/python   # optional. Pins the interpreter (relative to the project, or full)
sandbox:                        # optional
  network: false                # may notebook kernels use the network? (default false)
  readable: [data, /opt/shared] # more folders kernels may read; the project folder is always writable
datasets:                       # optional: names to use in workflows
  faces: /data/shared/faces     # where the AUTHOR keeps it; every computer mounts its own copy (see below)
```

- **Unknown keys are errors**, with the line and column. A typo such as `netwrok:` must not leave the network closed
  by default while you believe it is open.
- **A broken manifest stops** notebooks, runs and workflows (they say why, with the line) instead of using defaults,
  and the workbench shows a notice with an "Open file" button.
- **`python.interpreter`** pins the interpreter: the app's interpreter picker then refuses to change it and says to
  edit the file. Without it, the choice made in the app is used.
- **`sandbox`** decides kernel confinement. (A `.mlstudio/sandbox.json` from an earlier version is **no longer read**:
  move its settings into `mlstudio.yaml`.)
- **Permissions need your approval.** Three things in a manifest run or expose something: `python.interpreter` (the app
  runs that program), `sandbox.network: true`, and `sandbox.readable` folders. A project you open for the first time
  that asks for any of them shows a notice listing exactly what, and **its notebooks, runs and services do not start
  until you press "Allow these"**. The approval is for exactly those requests: if a later edit (a `git pull`) asks for
  anything different or more, you are asked again; edits to `name`, `datasets` or comments do not ask. Approval is
  per project and kept in the app, not in the project, so a cloned project cannot approve itself.
- **The app never rewrites your manifest.** It writes one when a project is created (and never replaces one that
  exists), so comments and layout you add stay.

## `workflows/<name>.yaml`

The file name is the workflow's name (letters, digits, spaces, `-`, `_`).

```yaml
steps:
  train:                        # the step's id (lower case letters, digits, - or _)
    kind: train                 # train or evaluate
    with:                       # the settings of the run, as in the run form
      dataset: faces            # a dataset name from mlstudio.yaml, or a path (relative to the project, or full)
      model: resnet18
      epochs: 10
      augment: {flip: true}
  check:
    kind: evaluate
    needs: [train]              # runs after train
    with:
      model: {from: train}      # the model train made
      dataset: faces
      split: val
```

- Steps run one at a time in dependency order; steps that do not wait for each other run in the order written.
- `{from: <step>}` is replaced by that step's output; the step must be in `needs`.
- For a **training**, `dataset` and `weights` are paths (`model` is the architecture name). For an **evaluation**,
  `dataset` and `model` are paths. Relative paths and dataset names become full paths when the workflow starts, so the
  same file runs in any clone of the project.
- Unknown keys in a step are errors with their line. A file that cannot be used is **listed with its reason**
  in the Workflows tab, not left out silently. "Reload files" reads the folder again after a hand edit.
- Saving from the app's workflow editor rewrites the file in a standard layout: **comments in a workflow file are lost
  when it is saved from the app.** Edit by hand or in the app, not both at once.

## What the project's tools can reach

Inspecting a model, running one, training, notebooks, the language server and the debugger's program run in a sandbox for
this project: they read the project's folder, the folders `sandbox.readable` names (once approved), and what you have
allowed; they cannot see the rest of your files. A model or dataset **outside** the project asks first ("Allow this project to
read these?") and works as soon as you allow it. **Permissions** in the status bar lists what is allowed and takes each back.
Notebooks have no network unless the approved manifest allows it; nothing else ever has.

## Datasets are mounted, not part of the project

A project holds its notebooks, workflows, models, runs and registry. **Datasets live outside it and are mounted by path**: read-only,
never copied into the project and never changed. A mount gives a dataset a **name** in this project, which is what runs and
workflow files say (`dataset: faces`), so the same file works on every computer.

- **Mount** in the Datasets tab ("Mount folder…" or "Mount file…"), or answer "Mount this dataset?" the first time an action is
  given a dataset that is not mounted. **Unmount** takes it out of the project; the data is not touched.
- `mlstudio.yaml` can **declare** names (`datasets:`) with the path where its author keeps the data. On another computer the name
  shows in the Datasets tab as "named in mlstudio.yaml, not mounted here" with **Mount here…**: what is mounted on this computer
  wins over the path in the file, so a project made on one machine runs on another without editing it.
- A declared dataset **outside the project** is a request to read that place, so it is listed in the approval notice like network
  access is, and is used only after you approve exactly that. A declared dataset inside the project (a relative path such as
  `data/faces`) asks for nothing.
- A mounted dataset is readable by the project's tools in their sandbox, and never writable. Other things outside the project
  (a model in Downloads, say) are not datasets: they are allowed one by one, as before (Permissions in the status bar).
