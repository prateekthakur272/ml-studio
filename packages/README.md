# packages: TypeScript libraries

`shared-types` is generated from the Rust structs (`scripts/dev.py gen crates/studio-core crates/supervisor` rewrites
`src/generated/`; CI fails if it is stale), so the UI and the host cannot disagree.
