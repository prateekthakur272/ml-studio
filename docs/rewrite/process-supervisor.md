# Process supervisor (`crates/supervisor`)

The only code that creates, signals or reaps processes. Everything else asks it.

## Registry

One row per process (table `processes`, mirrored in memory): `process_id`, `parent_process_id`,
`pid`, `process_type` (python, kernel, training, evaluation, inference, shell, git, uv, conda,
docker, cli, remote), `command` + `arguments` (array, never a shell string), `working_directory`,
`environment_profile`, `created_at`, `started_at`, `exited_at`, `status`, `exit_code`,
`owner_project_id`, `owner_job_id`, `backend_type` (local now; docker/ssh later), `resource_usage`
(sampled), plus stream handles (not persisted).

## States

`CREATED → QUEUED → STARTING → RUNNING → STOPPING → EXITED | FAILED | CANCELLED | CRASHED`, and
`UNKNOWN` for a process found after a restart whose fate cannot be determined. Transitions are a
single function with a table of allowed moves; an illegal move is a logged bug, not applied.
`FAILED` = could not start; `EXITED` = ended by itself (the exit code says how it went, so a script
that raises exits with 1 and is EXITED); `CRASHED` = killed by a signal nobody sent, or the app died
while it ran; `CANCELLED` = stopped on request or by its time limit (`exitReason` tells which).

## Spawning

- Pipes for jobs, **PTY** (`portable-pty`) for interactive terminals.
- Unix: new process group (`setsid`/`setpgid`); Windows: a Job Object with kill-on-close. Stopping
  signals the group (`SIGTERM`, then `SIGKILL` after the grace period) / terminates the job, so
  children cannot outlive it. Parent exit never relies on children dying by themselves.
- Environment is built from a **profile** (project env activation, scrubbed inheritance list, injected
  variables); secrets come from the OS credential store at spawn and are never logged.
- Timeouts, working directory, nice level, and optional memory/CPU limits (cgroups/Job limits where
  available) per spawn request.

## Streams and backpressure

stdout/stderr are read by one task each into a **bounded ring buffer** (default 8 MiB per process,
oldest dropped, drop count recorded) plus a bounded channel to subscribers. A slow subscriber is
disconnected or sampled, never allowed to grow memory; the process is never blocked beyond its pipe
buffer. Output is also appended to a log file under the project (`.mlstudio/logs/<process>.log`,
rotated). Closing a terminal tab or notebook tab detaches the subscriber only.

## Lifecycle events and recovery

Every transition is written to SQLite and published on the event bus. At start the host reconciles:
for each row not terminal, check the pid and its start time; alive and ours → re-attach as
read-only monitoring (or terminate on user choice); gone → `CRASHED`/`UNKNOWN`. On clean exit it
stops everything it owns in reverse start order within a deadline. A watchdog thread (and the
Windows job) cleans orphans if the host is killed.

## Resource sampling

`sysinfo` per pid tree at 1–2 s (adaptive; paused when the monitor panel is hidden); GPU through
NVML (NVIDIA), and `powermetrics`/IOKit-based reading on macOS where permitted, behind a trait so
missing GPU support is reported as "not available", not as zeros.

## Tests required before Phase 2 is done

Spawn/exit codes, stdin, cancellation of a tree with grandchildren (Unix and Windows), crash
detection, timeout, output flood with a stalled subscriber (memory stays bounded), restart
reconciliation, PTY resize.

## Stopping from a thread with no runtime (fixed in phase 7d)

Tauri runs a **synchronous** command on the main thread, which has no Tokio runtime. `stop_process` was one: it
called `Supervisor::stop`, which started its "kill after the grace period" timer with `tokio::spawn`, and the app
aborted with "there is no reactor running". Fixed in two places: the supervisor keeps the runtime handle it was made in
and starts that timer on it (`stopping_works_from_a_thread_that_has_no_runtime` reproduces the panic without the fix),
and the commands that stop things (`stop_process`, `kill_process`, `lsp_stop`, `debug_stop`, `debug_forget`) are
`async`, so they run on the runtime. Rule: a Tauri command that touches the supervisor or the worker pool is `async`.
