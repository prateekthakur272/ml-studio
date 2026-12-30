# Building and releasing

## Requirements

Rust (stable), Flutter (Dart `^3.14.0`), [uv](https://docs.astral.sh/uv/) and Python 3.12, plus the Flutter desktop
toolchain: Xcode on macOS, Visual Studio with "Desktop development with C++" on Windows, and on Linux:

```sh
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev liblzma-dev
```

A build is for one operating system and architecture and must be made on it.

## Commands

```sh
python3 desktop-stable/scripts/dev.py run       # debug run against the repository's runtime
python3 desktop-stable/scripts/dev.py build     # debug build
python3 desktop-stable/scripts/dev.py release   # release build
```

## What the app carries

`scripts/mlstudio_pack.py build --out <folder> --bridge` makes:

| Part | Contents |
|---|---|
| `service/` | The runtime as a native executable (PyInstaller) |
| `runtime/` | The runtime's source and scripts, for the project's Python |
| `uv/` | uv |
| `lib/` | The host library |

The macOS Xcode build runs it through `desktop-stable/scripts/bundle_macos.sh`; the Linux and Windows CMake files
call it too (not verified). The executable is rebuilt only when the runtime's code or `runtime/uv.lock` changes.
`ML_STUDIO_BUNDLE=0` skips bundling for a quick UI-only build.

## Version

`version:` in `desktop-stable/pubspec.yaml`.

## Releasing

Not set up yet: there is no release workflow, installer configuration, signing or notarisation, and a complete
release build has not been verified. The update check reads GitHub releases of the repository.
