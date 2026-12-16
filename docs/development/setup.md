# Developer setup

## Versions

| Tool | Version | Pinned by |
|------|---------|-----------|
| Flutter (stable) | 3.50.0 | CI workflow |
| Dart | 3.14.0 | `pubspec.yaml` (`^3.14.0`), `pubspec.lock` |
| Python | 3.12 (allowed: 3.11 to 3.13; only 3.12 tested) | `runtime/pyproject.toml` |
| gRPC, protobuf, protoc, CMake, Ninja, ONNX, ONNX Runtime, LiteRT, Pillow, tokenizers, OpenCV | see lock file | `runtime/uv.lock` |
| C++ | C++20 | `native/CMakeLists.txt` |

Verified on macOS (arm64) with Xcode 27.2. CMake, Ninja and protoc come from the
Python environment, so they need no separate install.

Platform toolchains: Xcode and CocoaPods (macOS); clang, GTK 3 development
headers and pkg-config (Linux); Visual Studio C++ tools (Windows, run commands
from a developer prompt).

## Commands

Run from the repository root with `python3.12 scripts/dev.py <command>`
(`python` on Windows).

| Command | Does |
|---------|------|
| `setup` | Creates `runtime/.venv` from the lock file and fetches Dart packages |
| `gen` | Regenerates Dart and Python protobuf/gRPC bindings from `proto/` |
| `format` | Formats Dart and Python |
| `lint` | Format check, `flutter analyze`, ruff |
| `test` | C++, Python, Dart package and Flutter tests |
| `build` | Debug desktop build for the current OS |

Generated code is committed; do not edit it by hand.

## Choosing the Python environment

Debug builds search parent folders for `runtime/.venv`. Release builds do not,
so set both variables:

- `ML_STUDIO_RUNTIME_DIR`: folder containing `run_worker.py`
- `ML_STUDIO_PYTHON`: interpreter with `grpcio` and `protobuf` installed

The application never installs packages or changes a global environment.

## Local data

The application id is `io.github.prateekthakur272.mlstudio`. Local data lives
in the OS application-support folder named after it, on macOS
`~/Library/Application Support/io.github.prateekthakur272.mlstudio/`:

| File | Holds |
|------|-------|
| `metadata.db` | Projects, models, task history (SQLite) |
| `settings.json` | Settings: theme, reopen last project, update check |
| `state.json` | Remembered UI state: panel sizes and visibility, window frame, last project, dismissed update |
| `logs/app.log` | Rotating structured log |

Earlier builds used the id `dev.mlstudio.mlStudioDesktop`. On first launch with
the new id, the old folder is copied over (the database as a consistent SQLite
snapshot). The old folder is never changed or deleted. This runs only when the
new folder has no database. On Windows the data folder is chosen from the
company and product names, so no migration is attempted there.

macOS asks again for access to folders such as Documents, because permissions
belong to the application id.
