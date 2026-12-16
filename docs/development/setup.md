# Developer setup

## Versions

| Tool | Version | Pinned by |
|------|---------|-----------|
| Flutter (stable) | 3.50.0 | CI workflow |
| Dart | 3.14.0 | `desktop/pubspec.yaml` (`^3.14.0`), `desktop/pubspec.lock` |
| Python | 3.12 (allowed: 3.11 to 3.13; only 3.12 tested) | `runtime/pyproject.toml` |
| Runtime packages, CMake, Ninja | see lock file | `runtime/uv.lock` |
| protoc and ruff used by the UI | `grpcio-tools` 1.86.0, `ruff` 0.17.7 | `desktop/scripts/dev.py` |
| Go | 1.26 | `binder/go.mod` |
| C++ | C++20 | `runtime/native/CMakeLists.txt` |

Verified on macOS (arm64) with Xcode 27.2. CMake, Ninja and protoc come from the
Python environment, so they need no separate install.

Platform toolchains: Xcode and CocoaPods (macOS); clang, GTK 3 development
headers and pkg-config (Linux); Visual Studio C++ tools (Windows, run commands
from a developer prompt).

## Commands

Each component has its own script; the one at the root runs them all
(`python` on Windows).

| Command | `runtime/dev.py` | `binder/dev.py` | `desktop/scripts/dev.py` |
|---------|------------------|-----------------|------------------|
| `setup` | creates `runtime/.venv` | downloads Go modules | fetches Dart packages |
| `gen` | Python bindings | none | Dart bindings |
| `format`, `lint` | ruff | gofmt, go vet | Dart format, `flutter analyze`, ruff |
| `test` | C++ and Python tests | Go tests | Dart and Flutter tests |
| `build` | `runtime/build/dist/` (standalone executable) | `binder/build/mlstudio-binder` | debug desktop build |

`python3.12 scripts/dev.py <command>` runs them all, then `tests/system/`; its
`lint` also checks that no component reaches into another.

Generated code is committed; do not edit it by hand.

## Release build

`python3.12 scripts/dev.py package` builds the runtime and binder, copies them
into `desktop/bundle/` and runs the Flutter release build, which puts them in the
app (macOS: `desktop/scripts/bundle_macos.sh`; Windows and Linux: the install
rules in their `CMakeLists.txt`). A release build fails if `bundle/` is empty;
debug builds ignore it. Each system, and each processor type, is built on itself.
The result is signed for local use only. Verified on macOS arm64.

## How the app reaches the runtime

The app starts one thing, the **binder**, and talks only to it. The binder reads
the runtime's `services.toml` and starts what it lists. **Build the binder
before running the app** (`python3.12 scripts/dev.py build`); `flutter run`
does not build it.

- The app looks for the binder at `ML_STUDIO_BINDER`, then beside itself, then
  (debug builds only) at `binder/build/` in a parent folder.
- The binder looks for the manifest at `ML_STUDIO_SERVICES`, then in the
  `runtime/` folder beside it.
- The runtime's launcher uses `runtime/.venv`, or `ML_STUDIO_PYTHON`.

Nothing is ever installed or changed globally.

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
