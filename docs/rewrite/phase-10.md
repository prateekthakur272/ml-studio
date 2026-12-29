# Phase 10: one host for both apps

Both apps run the same Rust code. Everything a UI can ask for lives in `crates/studio-host`; the Tauri app
(`desktop-experimental/`) and the Flutter app (`desktop-stable/`) are thin callers of it, and neither talks to Python
(D-065, D-066).

## What exists

- `crates/studio-host`: the commands and their rules (projects, files, editor tools, notebooks, runs, workflows, the
  model registry, datasets, access and manifest approval, the runtime passthrough), about 9,000 lines and 111
  commands. `studio_host::api::call(app, name, json_args, sink)` is **the one interface**: arguments are camelCase
  JSON, results are JSON, failures are `AppError`, streams go to the `sink`. A new command is a function in its module
  and one arm in `api.rs`.
- `desktop-experimental/src-tauri`: `main.rs` (setup), `window.rs` (open a window, the `Platform` that gives the host
  events and the bundled folder) and `call.rs` (two Tauri commands, `host_call` and `host_stream`). The page's `ipc.ts`
  sends every command through them.
- `crates/studio-bridge`: a C interface (`mls_start`, `mls_call`, `mls_close_channel`, `mls_free_message`,
  `mls_shutdown`) that passes a name and JSON to `api::call` and returns replies, channel items and events as JSON.
- `desktop-stable/packages/ipc_client`: `HostClient` (the Dart side, over `dart:ffi`), `RuntimeClient` and
  `WorkerManager` (the names the screens use, now calls to the host), `HostProjects` (which folder is which project, and
  the person's choices recorded with the host), `followRun` (a host run as progress, metrics and log updates).
- `studio_host::runtime_api`: the runtime's own answers passed through as text, for a UI that parses them itself:
  `runtime_info`, `model_graph`, `tensor_slice`, `tensor_stats`, `model_describe`, `model_infer`, `camera_list`,
  `camera_stream`, `llm_generate`, `runtime_self_test`, `runtime_restart`.
- The host also gained what the Flutter screens needed, which the Tauri app gets too: dataset `options` and `refresh`,
  the dataset's `fingerprint` and distributions, and CSV sample rows passed as written (their column names were being
  rewritten, `my_col` became `myCol`).

## The Flutter app on the host

| Feature | Backend | Host commands |
| --- | --- | --- |
| Notebooks | `HostNotebookBackend` | `notebook_start/execute/interrupt/restart/stop/kernel_state` |
| Python packages | `HostPackagesBackend` | `env_state`, `env_run` (+ `env://progress`, `env://finished`), `env_cancel` |
| Datasets | `HostDatasetBackend` | `dataset_mount`, `dataset_describe`, `dataset_samples`, `dataset_sample` |
| Training | `HostTrainingBackend` | `run_start`, `run_resume`, `run_get`, `run_list`, `run_cancel` (+ `runs://changed`) |
| Evaluation | `HostEvaluationBackend` | `run_start` (`evaluate`), the same follower; the result is copied to the file the app reads |
| Convert, load | `HostModelBackend` | `run_start` (`convert`, `load`) with the person's consent |
| Models, playground, camera, chat, diagnostics | `RuntimeClient` | `runtime_api` |

`main.dart` starts the host in the app's process. Without the host library the app shows its startup-failure screen.
`scripts/dev.py run` builds `crates/studio-bridge` and starts the app against the repository's runtime.

How the two apps differ from a person's side:

- The host chooses a kernel's Python, folder and sandbox, a run's folder and where its model goes; what the Flutter app
  computes for these is ignored. Notebook paths go to the host relative to the project.
- The host keeps its own notebook trust (a hash of the file). The Flutter app's gate asks first; once it lets a
  notebook run, the backend records the same decision in the host.
- A training needs `torch`, `torchvision` and `onnx` in the project's environment; the host's list for "create" is a
  starter set (torch, torchvision, scikit-learn, scipy, seaborn, opencv-python-headless, onnx).
- Resume finds its run by the app's training id kept in the run's settings, so only trainings started through the host
  can be resumed.
- Package search is not a host command: the screen says so. The Flutter app has no permission dialog, so a path outside
  the project that the host would ask about (`NEEDS_ACCESS`) shows as an error.
- "Stop" stops the project's services (they start again when next used); `processId` is always null.

## Verified

- Host: 115 tests that run without the real runtime pass; clippy clean. Bridge: a test through the C functions runs
  commands by name (arguments, errors, an unknown command, a bad request), hears `projects://changed` and streams a real
  terminal. Tauri frontend: 333 tests. Flutter: analyze clean, 373 tests, the client package tests.
- Real runs through the Flutter backends (`desktop-stable/test/host_backends_test.dart`): a project environment made by
  `uv` and a notebook cell run confined in the sandbox (`print(6 * 7)` returns 42); a two-class dataset outside the
  project described, paged and drawn; a two-epoch training with metrics and a model inside the project; the runtime
  client (what the runtime offers, a model's inspection, graph, a tensor's slice and statistics, its signature, the
  camera list, the diagnostics task, stopping and restarting the services). No process is left behind.
- The built macOS Flutter app starts against the host and stays up; the Tauri app starts and logs `started`.

## Not verified, and limits

- Neither app's screens were used by hand after the move.
- A real inference run, camera streaming and the language-model chat go through the new commands but were not run (no
  camera or language model; the model run needs a model with a known input).
- Cancelling an inference or a statistics calculation drops the answer; the host goes on with the call.
- The 14 real-runtime tests of the host (training, conversion, playground, evaluation, notebooks in the sandbox, the
  debugger and language server) were not rerun: the scratch environments and sample data they need were gone.
- Resume, cancel and a failing training were not tried through the Flutter backend; several windows with different
  projects share one host and were not tried.
- Release packaging (the macOS Xcode phase, the Linux and Windows CMake steps) was edited but never built; the app's own
  Python for release (`resources/python`) is not produced. Linux and Windows are untested.
