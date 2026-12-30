# Contributing

## Setup

```sh
python3.12 scripts/dev.py setup runtime
python3 desktop-stable/scripts/dev.py setup
python3 desktop-stable/scripts/dev.py run
```

Node 24 and pnpm are needed only for `packages/shared-types`.

## Checks

Each project builds and tests alone. Name the ones you changed:

```sh
python3.12 scripts/dev.py lint runtime crates/studio-host
python3.12 scripts/dev.py test runtime crates/studio-host
python3 desktop-stable/scripts/dev.py lint
python3 desktop-stable/scripts/dev.py test
python3.12 scripts/check_boundaries.py
```

Commands are `setup`, `gen`, `format`, `lint`, `test` and `build`. CI does not run the Flutter app's analyzer or
tests, so run them yourself.

## Tests that use the real runtime

Some tests are ignored or skipped by default. They need the environments named in their doc comments, for example
`ML_STUDIO_TEST_PYTHON`, `ML_STUDIO_TEST_RUNTIME` and `ML_STUDIO_TEST_MODEL` in `crates/studio-host`
(`cargo test -- --include-ignored`). The app's own are in `desktop-stable/test/host_backends_test.dart`.

## Environment variables

| Variable | Used for |
|---|---|
| `ML_STUDIO_BRIDGE` | The host library to load |
| `ML_STUDIO_RUNTIME` | The runtime folder |
| `ML_STUDIO_SERVICE` | A built service executable |
| `ML_STUDIO_PYTHON` | The Python that runs the services |

## Pull requests

1. Format and lint the projects you changed.
2. Run their tests and the boundary check.
3. Do not edit generated code (`runtime/generated`, `packages/shared-types/src/generated`).
4. Update the matching documentation.

Read [guidelines.md](guidelines.md) first.
