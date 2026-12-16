# Decisions

Defaults from section 19 of the specification are adopted as *proposed* and
await product-owner confirmation.

| ID | Decision | Reason |
|----|----------|--------|
| D-001 | ONNX import (section 18 "R0.5") is done in R1 | Section 16 lists it under R1, not R0; section 20 says R0 only |
| D-002 | Application services run inside the Flutter process, behind interfaces | Allowed by section 4.1; no benefit yet from a service process |
| D-003 | IPC: gRPC over a Unix domain socket (macOS, Linux) or loopback TCP (Windows), with a per-launch token passed by environment variable | No public listener; token not visible in the process list |
| D-004 | macOS App Sandbox is disabled | A sandboxed app cannot run a user-selected Python environment. Affects Mac App Store distribution |
| D-005 | SQLite through `sqflite_common_ffi` | Queries run off the UI isolate; built-in versioned migrations |
| D-006 | State management uses `ChangeNotifier`, no extra library | Sufficient for the current scope |
| D-007 | Packages exist only when they have content: `domain`, `ipc_client`, `graph_view` | Section 17: avoid empty packages |
| D-008 | The C++ library is built and tested but not yet loaded by Dart | No R0 feature needs native speed |
| D-009 | R0 task type is `diagnostics.self_test` only | Exercises progress and cancellation without a fake ML feature |
| D-010 | CMake, Ninja and protoc come from the Python dev environment | No global installs needed |
| D-011 | The model IR is JSON (`schemas/model-ir`), sent in 1 MiB chunks over a streaming RPC | Large graphs exceed gRPC's 4 MB message limit |
| D-012 | Graph layout is Dart, run in an isolate; C++ stays unused | 50,000 nodes lay out in about 0.1 s |
| D-013 | Shape inference runs only for ONNX files up to 64 MiB; results are marked `inferred` | Inference copies the whole model |
| D-014 | Models are imported by link or by copy into `<project>/artifacts`; external ONNX data files are never opened or copied | Safety, and MOD-008 |
| D-015 | Settings and UI state are two small JSON files (`settings.json`, `state.json`) beside the database, written atomically; UI state is saved after 400 ms of quiet | Instant synchronous startup, easy to inspect, and keeps tiny preferences out of the project database |
| D-016 | The update check contacts github.com once at launch, on by default, with a toggle and a plain-language disclosure in Settings; it only sends `ML Studio/<version>` as User-Agent and never installs anything | Matches devspace. Spec 9.2 requires disclosing network use. Default-on is a product decision to confirm |
| D-017 | One command registry drives the macOS menu bar, the Windows/Linux in-window menu bar, keyboard shortcuts and the command palette; screens register their own commands while visible | One definition of every action, so menus, shortcuts and palette cannot disagree. Unavailable commands are disabled, never fake |
| D-018 | Application id is `io.github.prateekthakur272.mlstudio` (macOS, Linux; Windows company name `io.github.prateekthakur272`) | Requested by the owner. The exact suffix is a guess; change it in `AppInfo.xcconfig`, `CMakeLists.txt`, `Runner.rc` and `app_metadata.dart` |
| D-019 | A one-time, copy-only migration brings data over from the previous id's folder | Changing the id changes the data folder; without this, projects would appear to vanish |
| D-020 | Decorative illustrations are drawn in code (`components/illustrations.dart`), not shipped as image files | Palette-aware in light and dark, crisp at any size, no assets to keep in sync |
| D-021 | Model IR is now 1.1 (additive: doc strings, metadata, operator schema docs, tensor value statistics); the Dart reader accepts 1.0 and 1.1. Statistics are computed only in the worker: exact up to 4M elements, partial (first 1M) above, 64M-element budget per model, and labelled EXACT / PARTIAL / UNAVAILABLE | Netron-style detail without moving tensor data into the UI (spec 3.5, 0.2) |
| D-022 | The Files view opens project files in a read-only tab: text (line numbers, selectable), images (zoomable), and a notice for binary data. Reading is bounded (2 MiB, 100,000 lines, 2,000 characters per line), runs off the UI isolate, resolves symbolic links and refuses anything outside the project folder. There is no editing, saving, renaming or deleting from it | Requested: view project files without risking changes to them; spec 0.2 (bounded memory, no unsafe reads) |
| D-023 | The model playground (running a model on user input) is built now, ahead of the spec's R3 (spec 2.2 says not before R0-R2 are done). Scope: ONNX models only, user-initiated, inside the worker with ONNX Runtime | Requested by the owner. Import-time inspection still never runs a model |
| D-024 | The playground is signature-driven and generic: the worker suggests image / text / raw-tensor mode from the model's inputs, and the raw-tensor mode works for any model. Task-specific decoding (object detection boxes, segmentation masks, text generation loops) is not built | "Most models compatible" without guessing model families. Contract: `docs/architecture/playground.md` |
| D-025 | Camera capture runs in the Python worker (OpenCV), not through Flutter camera plugins; frames stay on the machine and are never saved; the camera starts only on an explicit click. macOS needs `NSCameraUsageDescription` and the camera entitlement (added) | One implementation for all desktop OSes and one place that runs inference. Verified only with a fake camera in tests |
| D-026 | Models are run from the file the user imported with default ONNX Runtime options: no custom-op libraries; models whose external-data paths leave their folder are refused; image and tensor sizes are bounded | Spec 9: treat imported models as untrusted |
| D-027 | Each model format is a worker-side adapter behind one registry; detection checks content, not just the extension. ONNX and TFLite have graphs and can run; PyTorch, SafeTensors, GGUF and NumPy are weights-only and browsed as tensors | One contract (`docs/architecture/formats.md`), and weights are never presented as a model (spec 3.3) |
| D-028 | PyTorch checkpoints are read by our own static pickle reader; nothing is unpickled or executed, `torch` is not a dependency, and anything outside a small allow-list is refused. There is no "load anyway" | Spec 0.2 and 9: never execute untrusted pickles. Cost: checkpoints containing numpy scalars or `argparse.Namespace` are refused whole |
| D-029 | Before a TFLite model is used, a trial run happens in a child process, because LiteRT can abort the whole process on damaged files | Protects the worker from the common case. A crash that depends on the input can still take the worker down; only running inference out of process would close that |
| D-030 | Target architecture, Android-like: UI, a binder, and runtime services in separate processes. Designed in `docs/architecture/{system,binder,services,ipc,migration}.md`; not implemented yet | Requested by the owner. One crash must not stop all ML work, and the UI should depend on interfaces, not processes |
| D-031 | The binder is written in Go | Owner's choice: one small binary that supervises processes well. Cost: a third toolchain |
| D-032 | Processes per service, and one inference process per model (at most 3) | Owner's choice: a crash affects one model. Cost: memory and start time per model |
| D-033 | The app owns the binder and all services; no background daemon | Owner's choice: simplest lifetime and security |
| D-034 | Services are declared in `runtime/services.toml`; the binder routes by method name and reads at most one request field | The binder stays free of ML knowledge and needs no change for a new service |
| D-035 | UI, binder and runtime are independent in code and at run time: they share only `contracts/`, build and test alone, and are only packaged together (`docs/architecture/components.md`) | Requested by the owner. Any part can be changed or replaced without the others |
| D-036 | The app sits directly in `desktop/`, with its packages in `desktop/packages/` and its scripts in `desktop/scripts/` | Owner asked for a flat layout |
| D-037 | The runtime ships as a PyInstaller folder build (`bin/mlstudio-service` plus `_internal/`), the binder as one Go executable | Owner wants executables; a single-file runtime took about 6 s to start |

## Open questions

1. Is "ML Studio" the final product name, and is `io.github.prateekthakur272.mlstudio` the id you want? (D-018)
2. Is distribution through the Mac App Store required? It conflicts with D-004.
3. How should released builds obtain Python: a user-configured environment, or a bundled runtime?
4. Which operating systems must R1 be verified on?
