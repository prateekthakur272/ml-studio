# ML Studio architecture

The app has three parts. The **Flutter app** draws screens. The **Rust host** owns every rule: projects, files,
permissions, processes and records. The **Python runtime** does the machine-learning work when the host asks.

```
Flutter UI  (desktop-stable/)
    │  dart:ffi, JSON by command name
    ▼
crates/studio-bridge ─▶ crates/studio-host          both inside the app's process
                            │
        ┌───────────────────┼──────────────────────────┐
        │ gRPC, private socket                         │ ZeroMQ
        ▼                                              ▼
  runtime services (app's Python)              notebook kernels
  manager · inspector · datasets ·             (project's Python, sandboxed)
  tables · inference · camera · tasks
                            │ tasks starts
                            ▼
                  training · evaluation · conversion · loading
                  (project's Python, sandboxed)
```

## Layers

| Layer | Lives in | Owns | Rule |
|---|---|---|---|
| UI | `desktop-stable/` | Screens, app preferences, layout | Reaches the core only through the host's commands |
| C interface | `crates/studio-bridge` | Loading the host from Dart | Adds no command and no rule of its own |
| Host | `crates/studio-host` | Commands, permissions, sandbox policy, records, processes | `api::call(app, name, args, sink)` is the one interface |
| Libraries | `crates/*`, `integrations/*` | One concern each | Start programs only through `crates/supervisor` |
| Contracts | `contracts/` | gRPC messages between host and runtime | The only thing the two share |
| Runtime | `runtime/` | Model, dataset and table reading; inference; tasks | Keeps no configuration or project state |

## Which Python runs what

The rule: **looking at things runs on the app's Python; anything that produces a recorded result, or runs your code,
runs on the project's Python, in a sandbox.** Viewing works before a project has an environment, and a score comes
from the versions the project trains with.

| Work | Process | Python |
|---|---|---|
| Model inspection, tensors, graph | `inspector` service | App's |
| Datasets and tables | `datasets`, `tables` services | App's |
| Playground, benchmark, compare | `inference` service | App's |
| Chat with GGUF | worker started by `inference` | App's |
| Camera | `camera` service | App's |
| Training | `scripts/train.py`, started by `tasks` | Project's |
| Evaluation | `scripts/evaluate.py`, started by `tasks` | Project's |
| Model conversion, weights to ONNX | `scripts/export.py`, `scripts/weights_to_onnx.py` | Project's |
| Pickled-model loading | `scripts/load_pickle.py` | Project's |
| Notebook cells | one `ipykernel` per notebook, started by the host | Project's |

The app's Python is a native executable in a packaged build (`mlstudio-service`, made with PyInstaller) and
`runtime/.venv` in development. `runtime/` also ships as source, because the project's Python runs the scripts in it.

## Processes

The host starts every process through `crates/supervisor`, which records it, bounds its output and stops it with
its process group. Services are pooled by role and project (inference by model too) in `crates/workers`. A service
listens on a private socket and every call carries a random token. A crashed service takes down only its own role.

## The project's environment

The host, not the runtime, manages it with uv: `pyproject.toml`, `uv.toml`, `uv.lock` and `.venv` at the project's
root. It is created the first time something needs it, synced when `pyproject.toml` changes, and given the packages
a run needs before the run starts. The list of those packages comes from the runtime
(`TaskService.GetTaskRequirements`). A Python you chose yourself is never installed into.

## Sandbox

Every process that works for a project is confined by `crates/sandbox`: `sandbox-exec` on macOS, `bwrap` on Linux,
nothing on Windows. A confined process has no network and cannot read your home folder beyond what it is given.

| Process | May write |
|---|---|
| Inspector, datasets, tables, inference | Only its own scratch folder |
| Camera | Only scratch; confined on macOS only (the Linux sandbox has no `/dev`) |
| Training and evaluation | The project's run work folders (in the app's data) and `artifacts/models` |
| Conversion and pickle loading | One `out` folder of that run; the host then moves the result into `artifacts/models` |
| Notebook kernel | The project, except `runs/`, `.venv`, `projectspec.json` and the uv files |

Only a notebook kernel can have the network, and only when `projectspec.json` asks for it and you approved that.
Loading a model file that runs code is refused where there is no sandbox.

## Permissions

What a project may reach outside its folder is allowed by you, on your computer. A project file can ask for an
interpreter, the network, or folders outside the project; nothing is used until you approve exactly that. Approvals
are kept in the app's data, signed with a key that never leaves it, so a cloned project cannot approve itself.

## Data on disk

There is no database. Every file the apps write is JSON or JSON Lines, written whole (temporary file, then rename).
The project's files are described in [project-file.md](project-file.md). A project's id is made from its folder's
path, so nothing in the folder says who it is.

The app's data is in the platform's application-support folder (**Help ▸ Show Data Folder**):

| Path | Contents |
|---|---|
| `settings.json`, `state.json` | Preferences, window, panel sizes |
| `logs/app.log` | Application log |
| `projects/<key>/` | What the app remembers about a project: open editors, playground settings, dataset splits, task lists |
| `python/` | Pythons downloaded by uv |
| `host/projects.json` | Known project folders |
| `host/trust.json`, `host/approvals/` | Signing key and what you approved |
| `host/processes/` | Processes the app started |
| `host/runs/<project id>/<run id>/` | A run's working files: checkpoints, raw output, results |

The record of a run (`run.json`, `metrics.jsonl`) is in the project, so it travels with a copy or a clone.
Checkpoints and raw output do not.

## Invariants

1. The UI never starts a process or applies a permission rule; the host does.
2. The runtime and the app share only `contracts/`. `scripts/check_boundaries.py` enforces the dependency graph.
3. The runtime keeps no configuration and no project state; each call carries what it needs.
4. Opening a file never runs code from it.
5. A project folder is never written to identify it, and holds only what you author or choose to keep.
6. A file that cannot be read is reported, never replaced with defaults.

## In the host but not yet in the app

`crates/studio-host` also has commands for terminals, a file editor, Git, a language server, a debugger, a model
registry, table exploration and resource use. The app has no screens for these.

The app also has no screen to approve a project file's requests (`manifest_trust`).

## Still to do

The runtime still caches datasets, model sessions, tokenizers and pickle catalogs, keeps a task registry, and holds
the loaded language model and camera streams itself (D-073). Kernels have already moved to the host (D-078).
