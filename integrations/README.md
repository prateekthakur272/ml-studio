# integrations: adapters to outside tools

One project per outside tool or service ML Studio drives, each behind a small interface, so the app and the
UI never depend on a tool's details. Each is its own Rust library: its own manifest, README, `.gitignore`, tests
(many against the real tool), and it builds and tests alone (`python3 scripts/dev.py test integrations/<name>`).

| Project | Drives | What it offers |
|---|---|---|
| `runtime-manager` | uv, Conda, Python interpreters, Ruff | probe and discover interpreters; make, change and list a project's own uv environment; lint and format with Ruff |
| `git` | the user's `git` | branch, changed files, a file at HEAD; stage, unstage, commit |
| `jupyter` | Jupyter kernels (`ipykernel`) | start, run a cell and stream its outputs, interrupt, restart, stop; one confined kernel per notebook, over ZeroMQ |
| `devtools` | language servers (basedpyright) and debug adapters (debugpy) | `Content-Length` framing and stdio/TCP links to them |

**Planned, not built:** `mlflow` (experiments and
registry), `docker` and `ssh` (remote execution), Conda package management.

Rules
- An integration starts external programs only through `crates/supervisor` (so each is a supervised, cancellable,
  listed process), and may depend on `crates/` and `packages/shared-types` (for the types it exports).
- `crates/` never depends on an integration; `crates/studio-host` is what puts them together.
- A new integration is a new folder here with its own `README.md`; it is added to `scripts/dev.py`,
  `scripts/check_boundaries.py` (its allowed dependencies) and the CI list.
