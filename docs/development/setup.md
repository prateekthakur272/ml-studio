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

## Looking at the screens

`integration_test/settings_shots_test.dart` renders Settings with a stand-in worker
in each state (stopped, ready, failed, starting).

`integration_test/app_shots_test.dart` does the same for the whole app with sample
data (start screen, overview, a model, a dataset, an evaluation); it takes the
same `SCREENSHOT_DIR` and `DARK` options.

`desktop/integration_test/playground_shots_test.dart` draws the playground's
states (empty, a picture, a detection result, text, tensors, a load error, chat)
in a real window with the real theme and fonts, and saves them as PNGs:

```sh
cd desktop && flutter test integration_test/playground_shots_test.dart -d macos \
  --dart-define=SCREENSHOT_DIR=/some/folder [--dart-define=DARK=true]
```

Widget tests cannot do this: they draw text as blocks.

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
| `metadata.db` | Which projects the app has opened (SQLite); nothing else about them |
| `settings.json` | Settings: theme, reopen last project, update check |
| `state.json` | Remembered UI state: panel sizes and visibility, window frame, last project, dismissed update |
| `logs/app.log` | Rotating structured log |

A project's own data is in **its folder**, not here: `.mlstudio/project.db`
holds its models, datasets, evaluation runs and task history, `.mlstudio/config.json`
its settings and `runs/` its evaluation results. Losing the application data
loses only the list of projects; **Open folder** on a project folder brings it
back with everything in it. Keep `.mlstudio/project.db` out of version control,
or commit it on purpose. A project folder copied elsewhere works the same way.

`.mlstudio/playground.json` remembers each model's detection settings (threshold,
NMS overlap, classes, how boxes are drawn).

A project made by an earlier build had this data in `metadata.db`; it is moved
into the project's own database the first time the project is opened.

Earlier builds used the id `dev.mlstudio.mlStudioDesktop`. On first launch with
the new id, the old folder is copied over (the database as a consistent SQLite
snapshot). The old folder is never changed or deleted. This runs only when the
new folder has no database. On Windows the data folder is chosen from the
company and product names, so no migration is attempted there.

macOS asks again for access to folders such as Documents, because permissions
belong to the application id.
