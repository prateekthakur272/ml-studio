# Phase 7e: two Pythons (done; the app's Python is not yet packaged into a release)

Owner's direction: "for projects use project specific Python env, keep bundled one for app services only".
This replaces D-050 (every service on the project's Python) with D-058.

## Which Python runs what

| Runs on the **app's** Python | Runs on the **project's** Python |
|---|---|
| inspector, tables (DuckDB), datasets, inference, camera, the tasks service (and so evaluations), the notebook **host** | notebook **kernels**, the training script (and conversion and pickle loading when they are wired), the language server (basedpyright), lint and format (Ruff), the debugger (debugpy), the packages screen |

The project's Python is the one its (approved) manifest pins, else the one chosen in the app, probed each time
(`services::project_python`). The app's Python is found in order: `ML_STUDIO_PYTHON` (used as given), the one shipped
with the app (`resources/python`), then in a **debug build only** `runtime/.venv`. It is never offered as a choice
for a project.

## What changed

- **Host:** `spec_for` (the spec of every app service) uses the app's Python and no longer needs a project environment:
  inspecting a model or opening a table works in a project with no Python. Kernels, training, LSP, lint and the debugger
  use `project_python`. **`editor::python_of` (LSP, lint, format, debugger) used to read the database's interpreter
  choice directly, ignoring a manifest pin and the approval gate; it now goes through the same gated function.**
- **Training:** the host passes the project's interpreter as `python` in the task; the runtime uses it
  (`conversion.project_python(project, python)`; a named interpreter that is missing or relative is an error, not a
  silent fallback to the managed folder). This removes the Phase 6 limit "training insists on the managed environment".
- **A project's environment** is now `ipykernel` + Ruff, basedpyright, debugpy (+ the starter set and whatever the
  person adds). The services' libraries (grpcio, protobuf, duckdb, pyarrow, h5py, jupyter-client, ...) are no longer
  installed in it. `resources/runtime-requirements.txt` and its generator are removed.
- `scripts/dev.py run` sets `ML_STUDIO_PYTHON` to `runtime/.venv` when it exists.

## Tests

- Host 58: the app's Python lookup (named as given, bundled, source tree, nothing invented), the project environment's
  requirement list (has `ipykernel` and the tools, none of the services' libraries).
- Runtime 772: a named interpreter is used instead of the managed folder, a missing or relative one is an error, no
  name falls back as before, `python` must be an absolute path in a training request.
- **Real end to end (ignored by default; ran and passed; real uv):** a fresh project environment contains `ipykernel`
  and **none** of grpcio, duckdb, pyarrow, h5py; the inspector and the table service run on the app's Python
  (the worker's command is the app's, not the project's) and answer for a project with none of their libraries; the
  **notebook service runs on the app's Python while a real kernel started in it executes on the project's**
  (`sys.executable` inside the kernel is the project environment's).

## Known limits

- **The app's Python is not packaged yet.** A release build looks for `resources/python`, and nothing builds it: a
  relocatable interpreter with the runtime's libraries per platform is still to do. Development works through
  `runtime/.venv`.
- **Language-model chat** (`llama-cpp-python`) used to be added to a project's environment on demand; the Inference
  service now runs on the app's Python, so that library would have to ship with the app. The chat has no screen yet.
- **Existing projects keep the old libraries** in their environments until packages change; they are harmless and
  unused. Pickled models still need torch in the *project's* environment (that is where they load, sandboxed).
- Conversion and pickle loading tasks are not wired into the host yet; they take the same `python` option in the
  runtime when they are.
- Not exercised in a real window; no Windows or Linux run.
