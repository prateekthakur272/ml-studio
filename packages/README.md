# packages: TypeScript libraries

Shared by UIs. `shared-types` is generated from the Rust structs (`scripts/dev.py gen crates/studio-core crates/supervisor` rewrites
`src/generated/`; CI fails if it is stale), so the UI and the host cannot disagree.
Later: `ui` (components), `editor`, `terminal`, `notebook-ui`.
