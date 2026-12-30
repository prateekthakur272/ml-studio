# Packaging

Puts what an ML Studio app needs next to its own code: the runtime as a native executable, its source, `uv`, and
(Flutter) the host library. One packager; each app calls it from its own build.

```
scripts/mlstudio_pack.py            the packager: build --out <folder> [--bridge] [--force]
```

`mlstudio_pack.py build` makes `service/`, `runtime/`, `uv/` (and `lib/` with `--bridge`) plus `bundle.json` for the
platform it runs on, and redoes only what changed. `service/` is `mlstudio-service` and the folder of libraries beside it
(PyInstaller, `runtime/mlstudio_service.spec`): about 520 MB and under half a minute to make, and made again only when the
runtime's code, its lock file or the platform changes. `runtime/` is the same code as plain files, because a project's own
Python runs some of it (the training, evaluation and conversion scripts import `adapters`), and the executable is told
where with `MLSTUDIO_RUNTIME`. It needs
`uv` and, for `--bridge`, Rust. One build is for one OS and architecture. No signing or notarising (D-079).

## Tauri app

Two edits in `src-tauri/tauri.conf.json`, nothing else:

```json
"build":  { "beforeBuildCommand": "python3 ../scripts/mlstudio_pack.py build --out src-tauri/mlstudio-bundle && pnpm build:web" },
"bundle": { "resources": { "mlstudio-bundle/service": "service", "mlstudio-bundle/runtime": "runtime", "mlstudio-bundle/uv": "uv" } }
```

and `src-tauri/mlstudio-bundle/` in `.gitignore`. `pnpm tauri build` then carries them in `Contents/Resources`, where the
host looks (`resource_dir()/python`, `/runtime`, `/uv/uv`). A Tauri plugin cannot do this by itself: `bundle.resources`
is read from the config file, not from code.

## Flutter app

No plugin: the logic is in the app (`desktop-stable`).
- macOS: the Runner target's "Bundle host library and runtime" build phase runs `scripts/bundle_macos.sh` on every build
  (`flutter run`, `flutter build`). It runs the packager into `desktop-stable/bundle/` and copies the host library into
  `Contents/Frameworks` and `service/ runtime/ uv/` into `Contents/Resources`, before Xcode signs the app.
- Linux and Windows: `linux/CMakeLists.txt` and `windows/CMakeLists.txt` run the packager as a build target and install
  the folders into `data/mlstudio` and the library into `lib/` (Linux) or beside the exe (Windows). Not verified.
- `main.dart` gives the host `resources: bundledResources(Platform.resolvedExecutable)` (in `ipc_client`, `host_support.dart`),
  which is null when the app was built without them. `discoverHostLibrary` finds the library in `Frameworks` or `lib`.

The executable is made again only when the runtime's code or `runtime/uv.lock` changes; the runtime's source, `uv` and the
host library are brought up to date each time. `ML_STUDIO_BUNDLE=0` leaves all of it out (a quick UI-only build).

A macOS bundle is for one architecture, and Flutter's release build makes both, so `macos/Runner/Configs/Release.xcconfig`
has `ARCHS = $(NATIVE_ARCH_ACTUAL)` and `ONLY_ACTIVE_ARCH = YES`. A universal app would need a universal Python and host
library, which this does not make.

## What was checked

Tauri on macOS arm64: `pnpm tauri build --bundles app` carries the three folders; the bundled runtime serves. Flutter on macOS arm64: `flutter build macos --release` gives a 737 MB app whose Frameworks hold the host
library and the bundle; real host tests run on that library and those resources alone (no `ML_STUDIO_PYTHON`, no
`ML_STUDIO_RUNTIME`): a project's environment is made and a notebook runs in it, and the runtime is found and serves.
Not run: the packaged apps' windows (that would use the real app folder), an installer, a clean machine, Linux, Windows
(the CMake files are written from Flutter's conventions and never built). Not signed or notarised.

## How the host picks what runs the services

In this order: `ML_STUDIO_SERVICE` (an executable, as given), `ML_STUDIO_PYTHON` (a Python running `runtime/run_service.py`, as
given: how development points at its own), the executable in `resources/service`, then a Python (in a debug build, the
repository's `runtime/.venv`). Running from source still works with `python run_service.py --role X`.

Checked (macOS arm64): the executable starts every role and answers over its private socket; the real host tests (a dataset,
inspecting and running a model with tensors and diagnostics, a benchmark, weights made into a model) pass with it as the
service; a packaged-style resources folder (`service/`, `runtime/`, `uv/` and nothing told) is found and serves under the
sandbox. Not checked: a full `flutter build macos --release` with it, Tauri, Linux, Windows, a clean machine, signing (the
executable and every library beside it would need signing before notarising).
