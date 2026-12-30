# jupyter

Jupyter kernels for notebooks, driven from the host. One `ipykernel` per notebook, started through
`crates/supervisor` (so it is a listed, stoppable process) inside the sandbox of `crates/sandbox`, and spoken to over
ZeroMQ with the Jupyter messaging protocol (HMAC-SHA256 signed, ipc sockets in a private folder).

- `Jupyter::start(path, Launch)` checks the Python (`ipykernel` present) and starts the kernel; it is ready after the
  `kernel_info` handshake.
- `execute(path, code, sink)` runs a cell and streams events (`input`, `stream`, `display`, `result`, `error`, `clear`,
  `done`) to `sink`; returning `false` from it, or dropping the future, interrupts the cell.
- `interrupt`, `restart`, `stop`, `info`, `shutdown`.

Limits: code up to 4 MiB, output of a cell up to 8 MiB (then the cell is interrupted); interrupt is SIGINT to the kernel's
process group, so it is not available on Windows; only the ipc transport on Unix is exercised by the tests.

The runtime (Python) has no kernel code and keeps no state (D-073, D-078).

Tests: `python3 scripts/dev.py test integrations/jupyter`. The real-kernel tests use `runtime/.venv/bin/python`, or
`ML_STUDIO_TEST_KERNEL_PYTHON`; without an `ipykernel` Python they say so and pass.
