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

## Open questions

1. Is "ML Studio" the final product name? It affects bundle identifiers (`dev.mlstudio.*`).
2. Is distribution through the Mac App Store required? It conflicts with D-004.
3. How should released builds obtain Python: a user-configured environment, or a bundled runtime?
4. Which operating systems must R1 be verified on?
