# Phase 7g: every project action runs in the project's sandbox

Owner's direction: "ML training, playground, inspection and all project-related actions run in a project-level sandbox".

## Before

Only notebook kernels and the training/conversion child processes were confined. The **services** that open your model,
dataset and image files (inspector, tables, datasets, inference, the task service) ran with the user's full rights, so a
malformed model file reaching a native parser (onnxruntime, flatbuffers, DuckDB, a pickle reader...) could read or change
anything the user can.

## Now

Each service of a project is started inside an operating-system sandbox built from the project's policy:

| | reads | writes | network |
|---|---|---|---|
| inspector, tables, datasets, inference | the project, folders its approved manifest names, what the person allowed | nothing (a private scratch folder only) | none |
| tasks (training, evaluation) | the same, and the project's Python | `runs/`, `models/` | none |
| notebooks (host and kernels) | the same, and the project's Python | the project, except `.mlstudio`, `.venv` and `projectspec.yaml` | only if the **approved** manifest allows |
| language server | the project and its Python | nothing | none |
| debugger's program | as a notebook | as a notebook | as a notebook, plus this computer's loopback (how the debugger reaches it) |

Everything else in the user's home folder (and `/Volumes`) is hidden from them. The rest of the system stays readable so
programs run. Terminals are the user's own shell and are not confined. The camera service is confined on macOS only (D-075).

- **`crates/sandbox`** (new project): `Policy` and `wrap`. macOS: `sandbox-exec` with a generated profile (ported from the
  tested Python helper); Linux: bubblewrap (**not run**); elsewhere: unconfined, and it says so. `Policy::fingerprint`
  identifies a policy.
- **Workers:** `WorkerSpec.sandbox`. Launch adds the app's Python, the runtime and a private work folder (also `TMPDIR`
  and the socket's home). `WorkerStatus.sandbox` says `confined (sandbox-exec)` or why not. **A changed policy starts the
  service again** (idle: at once; busy: `PolicyChanged`, try again when it ends).
- **macOS refuses a second sandbox** (`sandbox_apply: Operation not permitted`, tested), so a confined service sets
  `MLSTUDIO_CONFINED=1` and the training, kernels and conversions it starts **inherit** its sandbox; the runtime's
  `confine()` returns the command unchanged in that case. The kernel's own policy and the service's are the same project
  policy, so nothing is lost.
- **Permissions to read outside the project** (`studio-core` migration 0009, `AccessGrants`; host `access.rs`): a model in
  Downloads or a dataset on another disk is readable only after the person allows it. A command that is given such a path is
  refused with `NEEDS_ACCESS` (the paths in `details`); **the screen asks "Allow this project to read these?" and, if
  allowed, grants and runs the action again** (in `ipc.call`, so every feature gets it). Granting a folder grants what is
  inside; granting a file also allows the labels and settings beside it (`labels.txt`, `tokenizer.json`, `config.json`...).
  The whole disk, the home folder or a folder containing it cannot be granted. A path with `..` through something that
  does not exist is never taken as inside anything. "Permissions" in the footer lists them and takes each back (which also
  stops the project's services). The footer says "sandboxed", or "not sandboxed: <services>" when one is not.
- Commands that take a path: model viewer, inspect, playground, tables, run start, resume and workflow start check it.

## Tests

- `crates/sandbox` 10 (**real macOS sandbox**): writes only where allowed, the home folder is unreadable except what is listed
  (a folder, or a single file without its neighbours), no network unless allowed, Unix sockets to the parent, protected
  places inside writable folders, the second-sandbox refusal that motivates inheritance, and loopback: reachable here,
  listening allowed, **an outside address refused at once** (the first version of the rule let it through: filters in one
  SBPL rule are alternatives; it is now three separate rules).
- **Real workers in the sandbox (run, all passed):** an inspector reads the project, is refused a file elsewhere in the
  home folder, and after a grant restarts under the new policy and reads it; ten model formats and the DuckDB table service
  through confined workers; the playground runs ONNX and TFLite confined; **a real torch training in a confined service**
  trains, exports ONNX, resumes, registers, and **fails on a dataset it was not given**; **a real notebook cell** writes in the
  project and is refused reading the home folder, writing elsewhere, the network, `.venv` and `projectspec.yaml`; the language
  server answers inside the sandbox; **a program run by the debugger** writes in the project, is refused the home folder and
  the network, and the debugger still reaches it.
- Host 90 (policy per role, network only for approved notebooks, manifest folders readable, grants cover folders and not
  siblings, refusal names the paths, `..` tricks, too-broad grants, sidecars); `studio-core` 38; frontend 295 (the
  question, the queue, the retry after an allowed grant, give-up after two tries, a refused grant, permissions list, status).

## Known limits

- **Linux is untested** (bubblewrap) and, with no such sandbox, **Windows has none**: services run as before and the footer
  shows "not sandboxed". Linux has no loopback-only mode: the debugger's program shares the network there.
- **The project's interpreter is run once outside the sandbox** to check that it works (a version probe), and the packages
  and environment tools (`uv`) run as the app. A hostile `.venv` or pinned interpreter is only stopped by the manifest
  approval, not by the sandbox.
- **Terminals are not confined** (they are the user's shell). The camera service is confined on macOS only (D-075).
- The sandbox hides files from services; it is not a defence against a bug in the operating system's sandbox, and
  `sandbox-exec` is deprecated by Apple (still working, and still what browsers' tools use).
- A file is allowed for the whole project, not per action; there is no "allow once".
- Starting a service is slower to restart on a changed permission (a few seconds the first time after allowing something).
- Not exercised in a real window.
