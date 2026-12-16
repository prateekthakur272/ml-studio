# Components and their boundaries

**Status: proposed (target design).** The governing rule:

> The UI, the binder and the runtime are independent products. They share no
> code and no process. They meet only at published contracts, and packaging puts
> them side by side so they work together.

Related: [system](system.md) · [binder](binder.md) · [services](services.md) ·
[IPC](ipc.md) · [migration](migration.md)

## The components

| Component | Folder | Language | Builds into | Depends on |
|-----------|--------|----------|-------------|------------|
| Contracts | `contracts/` | proto, JSON Schema, Markdown | nothing (source of truth) | nothing |
| UI | `desktop/` | Dart, Flutter | the desktop app | contracts |
| Binder | `binder/` | Go | `mlstudio-binder` | contracts |
| Runtime | `runtime/` | Python (and native code it may need) | a self-contained runtime folder | contracts |
| Packaging | `scripts/dev.py package` and the app's native build | scripts | the release app | built artifacts only |
| System tests | `tests/system/` | any | nothing | built artifacts and contracts |

## Rules

1. **No source crosses a boundary.** A component may read `contracts/` and its
   own folder, nothing else: no imports, relative paths or copied tables.
2. **Each generates its own bindings** from `contracts/` into its own folder.
3. **Each builds, tests, runs and is versioned on its own.** A checkout holding
   only `contracts/` and one component must pass that component's build and
   tests.
4. **Each component can be replaced.** Another UI (a CLI), another binder or
   another runtime (for example in C++) works if it honours the contracts.
5. **No shared memory, process or files** as a hidden channel. The exception is
   model files: the UI sends a path, and the runtime opens it read-only.
6. **Facts have one owner and travel over IPC.** Which formats exist, their
   extensions, which can run and which providers are available belong to the
   runtime; the UI asks for them.

## Contracts

| Between | Contract | Contents |
|---------|----------|----------|
| UI and binder | `contracts/proto/.../binder/v1` and `runtime/v1` | interfaces, errors, limits |
| UI and binder | binder launch | arguments, `MLSTUDIO_TOKEN`, ready line, stdin close ([binder.md](binder.md)) |
| binder and runtime | service manifest | launch commands, instance policy, permissions |
| binder and runtime | service process | address and tokens in the environment, ready line, stdin close, `ServiceControl` |
| UI and runtime (through the binder) | `contracts/schemas/` | model IR, playground and tensor JSON |

The JSON contracts now written in [formats.md](formats.md) and
[playground.md](playground.md) gain schemas in `contracts/schemas/`, so each side
can validate against them without seeing the other.

## What this changes compared with the original layout

Step 1 of the [migration](migration.md) has done every row except where noted
there.

| Today | Target |
|-------|--------|
| `packages/ipc_client` finds `runtime/.venv` and launches Python (`worker_config.dart`) | the UI finds only the binder; the runtime ships its own launcher and the manifest names it |
| `apps/desktop/lib/features/models/model_formats.dart` repeats the format table | formats, extensions and kinds come from `GetCapabilities` |
| `packages/ipc_client/test/*_worker_test.dart` read `runtime/` and `fixtures/` | they become system tests; UI tests use a fake binder |
| `proto/` and `schemas/` at the top level | `contracts/proto/`, `contracts/schemas/` |
| `fixtures/` shared by everyone | runtime fixtures in `runtime/`; system test data in `tests/system/` |
| `native/` at the top level, unused | moves under `runtime/` |
| `scripts/dev.py` knows every component's internals | it only calls each component's own `build`, `test` and `lint` |

The format list needs one additive change to `CapabilitiesResponse`: a repeated
`FormatInfo {id, display_name, extensions, artifact_kind, can_run}`.

## Running each part alone

| Component | Stand-alone check |
|-----------|-------------------|
| UI | run against a fake binder that implements the interfaces |
| Binder | run with a manifest of fake services |
| Runtime | start any service and call it with a gRPC client; no binder needed except for `camera.Capture` |

## Packaging

Packaging puts three built artifacts into one layout. The app's own native build
copies the other two from `desktop/bundle/`, which `scripts/dev.py package` fills,
so `desktop/` never reads another component.

```text
ML Studio.app/Contents/            Windows and Linux: the same three, side by side
  MacOS/ml_studio_desktop          UI
  Helpers/mlstudio-binder          binder
  Resources/runtime/               runtime
    services.toml
    bin/mlstudio-service           executable for every role
    bin/_internal/                 its Python and libraries
```

The only wiring is by convention: the UI looks for the binder beside itself, and
the binder looks for `services.toml` in the runtime folder beside it. Both can be
overridden (`ML_STUDIO_BINDER`, `ML_STUDIO_SERVICES`).

`runtime/dev.py build` freezes the runtime with PyInstaller into
`runtime/build/dist/` (about 230 MB on macOS arm64), which needs no installed
Python. It is a folder, not a single file, because a single file unpacks itself on
every start (about 6 s here, against 0.1 s). Developer runs still use the source
launcher and the virtual environment.

To run the system tests against the built runtime, set `ML_STUDIO_SERVICES` to
`runtime/build/dist/services.toml`.

## Keeping it true

- One CI job per component, on a sparse checkout of `contracts/` plus that
  component.
- A check that fails on a path or import that reaches into another component.
- A system test job that builds all three, packages them and runs the black-box
  tests.
