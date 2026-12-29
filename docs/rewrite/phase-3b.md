# Phase 3b: Python services on the project's interpreter (done)

## Built

- **`crates/workers`** (new project):
  - **gRPC client from the contracts:** generated at build time from `contracts/proto` with a vendored `protoc`
    (nothing to install); all seven services (inspector, inference, datasets, camera, notebook, tasks, manager).
  - **`launch`:** starts `run_service.py --role X` on the project's Python through the supervisor with a private
    socket (Unix; loopback TCP on Windows), a random token that is only in the environment and checked by the worker
    on every call (`Auth` interceptor), `PYTHONNOUSERSITE=1`, the project folder as working directory. It waits for the
    worker's ready line; a worker that dies first is reported with its own last words, and one that never answers is
    stopped after the time limit. The worker also ends when its input closes, so none is left if the app dies.
  - **`WorkerPool`:** the old binder's rules in Rust: one process per (service, project), one per (project, key) for
    inference (at most 3) and notebooks (at most 4); least recently used idle one makes room, one in use never does
    (`Busy`); idle reaper (10 min; notebooks 8 h; tasks 4 h); concurrent first calls share one start; a crashed worker
    is started again on the next call, and after 3 crashes in a minute it is left alone with a clear message;
    `stop_project`, `shutdown`.
- **Host:** `inspect_artifact` (a model file read by the project's inspector service) and `list_services`. A project
  needs a working interpreter (a clear message otherwise). Changing the interpreter or the packages stops that
  project's services; they start again on the new environment when used. The runtime's folder is given by
  `ML_STUDIO_RUNTIME` (`scripts/dev.py run` sets it) or shipped in `resources/runtime`: never searched for.
- **UI:** a **Models** tab: type or browse to a model file and see what the service found (format, kind, framework,
  support level, size, nodes, warnings).
- **Scripts/CI:** `scripts/dev.py run` starts the app; the new crate is in the boundary graph, CI matrix and type
  generation.

## Tests

- `workers` 16 (a stand-in worker script that speaks the start-up protocol: arguments, token length, project and
  PYTHONPATH, no token on the command line, start failures with last words, timeouts, shared starts under concurrency,
  per-model processes with LRU eviction, no eviction of a worker in use, idle reaping, crash restart, crash loop,
  `stop_project`, shutdown, input-close exit; and a gRPC test with an in-process tonic server over a Unix socket that
  checks the token is sent and a call without it is refused) plus 1 ignored test against the **real runtime**, which
  passed (inspects a model, refuses a wrong token, reports a missing file, recovers after the worker is killed).
- Desktop host: an ignored **end-to-end** test, which passed in 25 s: real uv makes a project environment with the
  real list of libraries the services need, the real inspector starts on that project's own interpreter, and
  inspects a real ONNX fixture through the pool.
- Frontend 29, host 4, studio-core 19, runtime-manager 26, supervisor 31; lint and boundary check clean.

## Known limits

- **Only the inspector is called from the UI.** The other services (inference, datasets, notebooks, training, camera)
  are reachable through the pool and the generated clients but have no commands or screens yet.
- **Ruff, Pyright and debugpy are not started yet.** They serve the editor, so they come with Monaco in phase 4.
- The runtime's code is not yet bundled into the app (`resources/runtime`): a release build needs a bundling step.
  uv is not bundled either.
- Windows (loopback TCP path) and Linux not run; the real window not driven by an automated test.
- The pool does not yet restart a project's workers when a worker that is *in use* crashes mid-call: that call fails
  with the transport error and the next one starts a new worker.

## Next: phase 4

Editor (Monaco), file explorer, tabs, search, the language-server bridges (Ruff, Pyright), debugging, Git.
