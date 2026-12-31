# sandbox

Wraps a command so that it runs confined by the operating system: it can **write** only in the folders it is given
(and a private scratch folder), it has **no network** unless allowed (Unix sockets to its parent can be), and it can
**read** nothing under the user's home folder (nor `/Volumes`) except the folders it is given. The rest of the system
(libraries, `/usr`) stays readable so programs can run.

- macOS: `sandbox-exec` with a generated profile. Linux: bubblewrap (`bwrap`); **the Linux part has not been run**.
  Elsewhere, or where neither works, the command is returned unchanged and `confined` is false with the reason: the caller
  decides what to do and says so.
- macOS, with `services` (ML runtimes): CoreML can also write its own files in the user's temporary folder
  (`onnxruntime-*`, and `TemporaryItems/NSIRD_<runtime>_*`). Without this it cannot start and the CPU runs instead.
  Another program that uses ONNX Runtime names its files the same way, so confined code could change those too.
- A process that is already confined cannot confine a child again on macOS (`sandbox_apply: Operation not permitted`), so
  a confined process passes `MLSTUDIO_CONFINED=1` on and its children inherit its sandbox (`ENV_MARKER`).
- `Policy::fingerprint` is a hash of the policy, so a changed policy is known to be a different one.

It starts nothing itself; `workers` runs what it returns through the process supervisor.
