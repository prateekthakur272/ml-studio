# Security architecture

## Trust model

User code, notebooks, model files and plugins are **untrusted**. The host, the bundled workers and
the UI are trusted but must not be able to be driven by untrusted content.

## Rules

- **Typed commands only.** No command accepts a shell string or arbitrary executable; the host builds
  argument arrays from validated fields. Paths are canonicalised and must be inside the project root or
  an explicitly granted folder (no `..`, no symlink escape).
- **Tauri capabilities** are minimal per window (no raw fs/shell/http plugins exposed to the web view);
  CSP forbids remote scripts; the web view loads only bundled assets.
- **IPC protection.** UDS in a private (0700) directory; Windows named pipe ACL or loopback bound to
  127.0.0.1 with a per-process random token checked on every call; tokens never in argv or logs.
- **Secrets** in the OS credential store (`keyring`); redacted from logs and process listings;
  injected into the environment only for the process that needs them.
- **Model/pickle loading** only after consent and only in the sandbox child (as D-048); the host never
  imports a model file's code.
- **Sandbox, not just a process.** Project code runs under the project policy (macOS `sandbox-exec`,
  Linux bubblewrap; Windows unconfined and said so); `.mlstudio` is read-only to it. Real isolation of
  untrusted code (Phase 7) uses containers or VMs.
- **Plugins:** versioned manifest with requested capabilities (`fs.read:<scope>`, `commands`,
  `panels`, `network:<host>`, `process.spawn:<tool>`); deny by default, user grants stored per plugin;
  they run out of process (WASM or a supervised subprocess), never in the host or the web view
  context with host privileges.
- **Supply chain:** pinned Rust (`Cargo.lock`), JS (`pnpm-lock.yaml`), Python (`uv.lock`); `cargo
  deny`/`audit` and `pnpm audit` in CI; package names passed to uv are validated (no URLs/flags).
- **Reliability:** shutdown and crash handling never leave orphans (process groups/Job Objects,
  reconciliation at start); output buffers and event rates are bounded.
