# Developer setup

## Versions

| Tool | Version | Pinned by |
|------|---------|-----------|
| Flutter (stable) | 3.50.0 | CI workflow |
| Dart | 3.14.0 | `pubspec.yaml` (`^3.14.0`), `pubspec.lock` |
| Python | 3.12 (allowed: 3.11 to 3.13; only 3.12 tested) | `runtime/pyproject.toml` |
| gRPC, protobuf, protoc, CMake, Ninja | see lock file | `runtime/uv.lock` |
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

The database (`metadata.db`) and rotating logs (`logs/`) are in the OS
application-support folder, on macOS
`~/Library/Application Support/dev.mlstudio.mlStudioDesktop/`.
