# Project structure

ML Studio is several independent projects in one repository. Each has its own manifest, lock file and tests; there is
no top-level workspace. This page is about the repository. For the folder of a user's project, see
[project-file.md](project-file.md).

```
ml-studio/
├── README.md              Overview and documentation index
├── DECISIONS.md           Decision log
├── desktop-stable/        The desktop app (Flutter)
├── crates/                Rust core libraries
├── integrations/          One Rust library per outside tool
├── runtime/               Python services and task scripts
├── contracts/             gRPC interface between host and runtime
├── packages/              TypeScript types generated from the Rust structs
├── scripts/               Developer tasks, boundary check, packager
├── docs/                  Guides
└── .github/workflows/     Continuous integration
```

## `desktop-stable/`: the app

```
lib/
├── main.dart            Startup: preferences, window, host, controllers
├── app/                 Shell, window, commands, menus, shortcuts, command palette
├── components/          Shared widgets (buttons, fields, cards, menus, charts, inspector)
├── core/                Log, app-data files, persistence, update check
├── features/            One folder per area of the app
├── theme/               Palette, control sizes, icons
├── platform/            Operating-system bridges
└── utils/               App identity and version
packages/
├── domain/              Plain data types and repository interfaces
├── graph_view/          Model graph layout and canvas
└── ipc_client/          The only code that calls the host
```

| `features/` folder | What it provides |
|---|---|
| `projects/` | Start page, project pane, project editor, sandbox settings |
| `models/` | Import, graph view, node inspector, tensor browser, weights dialog |
| `playground/` | Playground, chat, benchmark, compare |
| `datasets/` | Dataset list and views |
| `training/`, `evaluations/` | Run dialogs, lists and results |
| `workflows/`, `presets/` | Workflow editor and saved run settings |
| `notebooks/` | Notebook editor and kernel dialog |
| `packages/` | The project's environment and packages |
| `media/` | Picture viewer |
| `navigator/`, `inspector/`, `activity/`, `warnings/`, `tasks/` | Side panes, jump bar, activity and issues |
| `settings/`, `dialogs/`, `updates/`, `runtime/` | Settings, dialogs, update check, worker status |

## `crates/`: Rust core

| Crate | Responsibility |
|---|---|
| `studio-host` | Every command the UI can ask for, and its rules |
| `studio-bridge` | C interface to the host, loaded by the app |
| `studio-core` | Projects, settings, approvals, records as files |
| `supervisor` | Starting, supervising and recovering processes; PTYs |
| `workers` | Runtime services: pools and the gRPC client |
| `sandbox` | Confining a command with the operating system |
| `projectfile` | Reading and writing `projectspec.json` |
| `files` | Safe file access inside a project |
| `workflows` | Workflow definitions and step order |
| `registry` | Copies and hashes of registered model versions |
| `monitor` | CPU, memory, disk and GPU use |

## `integrations/`: outside tools

| Project | Drives |
|---|---|
| `runtime-manager` | uv, Conda, Python interpreters, Ruff |
| `jupyter` | Jupyter kernels |
| `git` | The user's `git` |
| `devtools` | Language servers and debug adapters |

## `runtime/`: Python

| Folder | What it holds |
|---|---|
| `services/` | gRPC services, one role per process |
| `adapters/` | Model formats, inference engines, datasets, tables, evaluation metrics, language models |
| `scripts/` | Work that runs on the project's Python |
| `generated/` | Python bindings generated from `contracts/` |
| `tests/`, `fixtures/` | Tests and self-generated sample files |

## Dependencies

One way only: the app → `studio-bridge` → `studio-host` → the other crates and `integrations/`. Integrations depend
on `crates/supervisor`. The runtime depends only on `contracts/`. `python3.12 scripts/check_boundaries.py` fails when
a project reaches into one it does not declare.
