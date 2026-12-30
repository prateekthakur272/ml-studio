# Python runtime manager (`integrations/runtime-manager`)

## Principle

The application's Rust code needs no Python. Every Python run uses **the interpreter selected for
the project**. ML Studio's own Python code (workers, scripts) is files in the app bundle that run on
that interpreter with `PYTHONPATH` set; its libraries live in a marked block of the project's
environment (D-050). Nothing from a project's packages is imported into the host.

## Discovery and selection

Sources, in order of preference shown to the user: the project's `.venv` (a uv project at the project's root, created
by the app: `pyproject.toml`, `uv.toml`, `uv.lock`); Conda environments (`conda env list --json`,
`CONDA_PREFIX`); `pyenv`/system interpreters (`python3`, `py -0p` on Windows); a user-chosen path.
Each candidate is **probed** by running it once (`-I -c` printing version, prefix, platform,
installed `grpcio`/`ipykernel`) with a timeout; results are cached by (path, mtime). Remote
interpreters are a later phase.

## uv and Conda

uv is bundled; per-project uv project with its own `uv.toml`, `uv.lock`, `.venv`; managed Pythons
only (no machine Python used or changed), interpreter downloads shared, packages never shared.
Add/remove/search/list/sync are supervised jobs with progress and cancellation. Conda is detected,
not installed; package changes in Conda environments call `conda`/`mamba` as supervised jobs.

## Workers

The host (`crates/workers`, called from `crates/studio-host`) asks the supervisor for one worker per (role, project[, key]):
manager, inspector, datasets, tables, camera, tasks and inference (per model, max 3;
idle reaper). Start command: `<app python> -u <runtime>/run_service.py --role X --socket <path>` with a token, inside the
project's sandbox. The services run on the **app's** Python (D-058); only the project's own code (kernels, training,
conversion, the language server, the debugger) runs on the project's `.venv`. A project without an environment can
still inspect a model or open a table; training and notebooks say what is missing and the UI offers to create it.
Changing the permissions of a project restarts its workers when idle.

## Tooling processes

Pyright (`pyright-langserver --stdio`) and Ruff (`ruff server`) are installed in the project env on
demand and run as supervised stdio LSP processes bridged to Monaco; debugpy likewise for the DAP.

## Isolation

Per-project interpreter, per-project locks around environment changes, scrubbed environment, user
code in the sandbox policy of `<project>/.mlstudio/sandbox.json` (macOS `sandbox-exec`, Linux
bubblewrap, Windows unconfined and labelled as such). A subprocess is not a security boundary;
untrusted code belongs in containers/VMs (Phase 7).

## Finding the runtime folder

In order: `ML_STUDIO_RUNTIME` (used as given, even if wrong, so a typo is the error you see); the runtime shipped with
the app (`resources/runtime`); in a **debug build only**, the repository's `runtime/` folder, found from the path the app
was compiled from (so `tauri dev` works without setting anything). A release build never looks there.

## Packaging (unsigned)

`python3 scripts/mlstudio_pack.py build --out <folder>` makes `{python,runtime,uv}` (D-079, D-082; see
`packaging.md`). The Tauri app carries them as `bundle.resources` (`desktop-experimental/src-tauri/tauri.conf.json`), so they sit in `Contents/Resources/` and the host's
`resources/python`, `resources/runtime` and `resources/uv/uv` lookups find them (the shipped `uv` comes before one on PATH).
Build: `cd desktop-experimental && pnpm tauri build --bundles app`. Not signed or notarised, and the Flutter app does not
carry them yet.
