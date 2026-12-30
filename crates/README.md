# crates: Rust libraries

Logic that must not need a window, so it is testable on its own.

What each crate is for is listed in [project structure](../docs/project-structure.md#crates-rust-core).

Rules: no crate depends on the UI; types a UI needs get `#[derive(TS)]` and are exported to `packages/shared-types`.
Each crate is its own project: `python3 scripts/dev.py test crates/<name>`.

The crates that drive outside tools (Git, language servers and debuggers, uv and Python interpreters) are in
[`integrations/`](../integrations/README.md).
