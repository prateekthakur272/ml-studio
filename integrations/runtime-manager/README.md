# runtime-manager

Which Python a project uses, and the project's own environment.

- **Interpreters:** `probe` runs an interpreter once (`-I`) and asks what it is; `discover` lists the project's
  `.venv`, its uv environment, Conda environments, those on PATH and uv's own, probed and de-duplicated.
- **Environment:** `ProjectEnv` makes a uv project in `<project>/.mlstudio/python/` (`pyproject.toml`, `uv.lock`,
  `uv.toml`, `.venv`) on a Python uv downloads into a shared folder; `add`, `remove`, `state` (packages, with the
  ones the project asked for and ML Studio's own marked). Package names are checked (no URLs, no options);
  ML Studio's libraries sit in a marked block of the dependencies and cannot be removed.
- Every process (probes, uv, conda) goes through `crates/supervisor`; changes can be cancelled.
- Nothing on the machine is installed or changed: only uv's managed Pythons, no shims, no system Python.

Depends on `crates/supervisor`; its tests write TypeScript types into `packages/shared-types`.
`cargo test -- --ignored` also runs the test that uses the real `uv` and the network.
