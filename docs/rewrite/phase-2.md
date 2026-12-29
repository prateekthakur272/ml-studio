# Phase 2: process supervisor (done, with limits below)

## Built

- **`crates/supervisor`**: registry (`ProcessInfo`, 10 states with a transition table that refuses
  illegal moves), spawn with **argument arrays only** and a scrubbed environment, pipes or **PTY**
  (portable-pty), stdin, resize, own process group per process (Unix) / Job Object (Windows),
  stop = hang-up/term then kill after the grace period (the whole group), timeouts, crash detection
  (signal vs exit code), cleanup of children left behind, **bounded output** (8 MiB ring per process,
  oldest dropped and counted, slow subscribers skip instead of blocking the process), optional log
  file, CPU/memory sampling of each process tree, `shutdown` (reverse start order, deadline, then kill).
- **Persistence and recovery**: every state change goes through a `ProcessStore` trait to SQLite
  (`studio-core`, migration 0002). At start `reconcile` checks each unfinished row by pid **and** OS
  start time: a live one is adopted as `UNKNOWN` (listed, stoppable, noticed when it ends), a gone one
  is `CRASHED` (host restarted).
- **Host commands**: `open_terminal` (the user's login shell in the project folder; the UI cannot name a
  program), `attach_terminal`, `terminal_input`, `terminal_resize`, `list_processes`,
  `process_history`, `stop_process`, `kill_process`; event `process://changed`; the host stops what it
  started when the app exits.
- **UI**: xterm.js terminal tabs (several shells, resize, scrollback kept while tabs are hidden, panel
  collapses without ending shells), a Processes table (state, pid, CPU, memory, result, stop/kill).

## Tests run

- `cargo test --workspace`: supervisor 31 (real processes: ordering of states, exit codes, stdout vs
  stderr, stdin/EOF, no shell interpretation, scrubbed env, cwd, start failure, validation, whole-tree
  stop with a grandchild, SIGTERM-ignoring process killed after grace, timeout, signal crash, leftover
  children, endless output with a stalled subscriber, late subscribers, log file, PTY shell and resize,
  shutdown, late `wait`, store writes, restart reconciliation incl. pid reuse and adopting/stopping a
  live orphan); run 6 times in a row, stable. studio-core 17.
- `pnpm test` 19, `pnpm typecheck`, `pnpm build:web`, `cargo clippy` clean; the app starts.
- `cargo check --target x86_64-pc-windows-msvc -p supervisor` compiles (not run).

## Bug found by the tests

`watch::Sender::send` does nothing when no one is listening, so a `wait()` started after the process
ended would hang. Fixed with `send_replace`, with a test.

## Known limits (not hidden)

- Windows and Linux were not run. The Windows Job Object code only type-checks. Linux has no
  parent-death signal either; recovery is by reconciliation, so a `kill -9` of the host leaves
  processes running until the next start (they are then adopted as UNKNOWN and can be stopped).
- A grandchild that leaves its process group (daemonises) is not stopped on macOS/Linux.
- Memory/CPU limits and nice level are not implemented; GPU usage is not sampled yet.
- Stopping an adopted (UNKNOWN) process has no output stream and no exit code.
- The terminal UI path (xterm, channel, shell) was not driven end to end in a real window; only the
  parts below it are tested.
- Jobs (training, scripts) are not started from the UI yet: phase 3 adds them through typed requests.

## Next: phase 3 (Python runtime manager)

Interpreter discovery and probing, uv/Conda/venv, project interpreter selection, worker pools over
gRPC reusing `runtime/`, Ruff and Pyright: see `python-runtime.md`.
