# Phase 3a: Python runtime manager (interpreters and project environments)

Phase 3 is split. **3a (this) is done; 3b (workers over gRPC, Ruff/Pyright) is not started.**

## Built

- **`integrations/runtime-manager`** (new project):
  - `probe`: runs an interpreter once with `-I` and asks version, prefix, virtual-env status; cached by
    path and modification time; refuses relative paths, missing files and things that are not Pythons.
  - `discover`: the project's `.venv`/`venv`/`env`, its uv environment, Conda environments
    (`conda env list --json`), interpreters on PATH, uv's own Pythons; probed, de-duplicated by real path.
  - `ProjectEnv`: the project's own uv project in `.mlstudio/python/` (pyproject, uv.toml, uv.lock, `.venv`)
    on a Python uv downloads into a folder shared by all projects (only the interpreter is shared);
    `sync` / `add` / `remove` / `state`, with progress lines and cancellation. Package names are validated
    (no URLs, flags, paths); ML Studio's libraries live in a marked block of the dependencies and cannot be
    removed, nor can `ipykernel`; `llama-cpp-python` gets its own wheel index; uv's failures are explained in
    its own words.
  - **No change to the machine:** uv runs with `--no-bin` and a private bin dir, only managed Pythons, the
    project's own `uv.toml`. (A shim in `~/.local/bin` left by an earlier test run of mine was found and
    removed; the Python implementation had the same flaw and now passes `--no-bin` too.)
- **`studio-core`:** the chosen interpreter per project (migration 0003), and error codes `TOOL_MISSING`,
  `CANCELLED`.
- **Host commands:** `discover_interpreters`, `get_interpreter`, `select_interpreter` (probes first, needs
  Python 3.9+), `env_state`, `env_run` (create / add / remove in the background, one change per project,
  progress and result as `env://progress` / `env://finished`), `env_cancel`. After the first environment is
  created the project uses it automatically.
- **Runtime libraries list:** `scripts/dev.py gen runtime` writes
  `desktop-experimental/src-tauri/resources/runtime-requirements.txt` from `runtime/pyproject.toml`; the host embeds it
  (it never reads `runtime/`); CI checks it is current.
- **UI:** the status bar shows the project's interpreter and opens a chooser (discovered list, or a path);
  a **Packages** tab (create the environment with optional libraries, add by name, remove, reinstall, live
  progress with cancel; ML Studio's own libraries shown as part of the runtime, not removable).

## Tests

`runtime-manager` 26 (real interpreters and real processes; uv is a stand-in script that records its
arguments and environment: no shims, own config, validation never reaches uv, cancel stops it, failures are
explained) plus 1 ignored test with the real uv and network, which passed (creates an environment, probes it
as a 3.12 virtual environment on a downloaded Python inside the project, adds and removes a package, reports
a bad name in uv's words). studio-core 19, desktop host 3, frontend 25, runtime 751 (one transport flake
once in a full run, passing three times in a row alone), lint and boundary check clean, the app starts.

## Known limits

- **3b not started:** no worker processes, no gRPC client, no Pyright/Ruff/debugpy yet; nothing in the UI uses
  the runtime services (inspect, inference, notebooks, training) yet.
- Conda environments are *used* (discovered, selectable) but their packages are not managed from the UI.
- uv is looked up on PATH and common folders; it is **not bundled** with the app yet, so a machine
  without uv gets a message pointing to its download page.
- The environment UI and the real window were not driven end to end (component tests only).
- Windows and Linux not run.

## Next: 3b

Worker pools on the project's interpreter (start `run_service.py` through the supervisor, ready-line
handshake, per-project and per-model pools with the old binder's rules), a Rust gRPC client over the
contracts, then Ruff and Pyright as supervised language servers.
