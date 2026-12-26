# ML Studio

Local-first desktop IDE for inspecting machine-learning models.
Specification: [requirements (1).md](requirements%20(1).md).

**Status: R0 (foundation).** Projects, the workspace shell and the Python
worker work. No model can be imported or inspected yet.

## Layout

| Folder | Holds |
|--------|-------|
| `contracts/` | the interfaces and schemas: the only thing components share |
| `desktop/` | the Flutter app, its `packages/` and `scripts/` |
| `binder/` | the Go binder: the only thing the app starts |
| `runtime/` | the Python ML runtime and its services |
| `tests/system/` | tests of the UI's code against the built runtime |

`desktop/`, `binder/` and `runtime/` each build and test with only `contracts/` beside them,
through their own `dev.py`. See [components](docs/architecture/components.md).

## Quick start

Needs Flutter, [uv](https://docs.astral.sh/uv/), Python 3.12 and the platform's
C++ toolchain, and Go 1.26. See [setup](docs/development/setup.md) for versions.

```sh
python3.12 scripts/dev.py setup
python3.12 scripts/dev.py test
python3.12 scripts/dev.py build          # builds the binder the app starts
cd desktop && flutter run -d macos   # or linux, windows
```

## Models

| Format | Inspect | Tensor values | Run in the playground |
|--------|---------|---------------|-----------------------|
| ONNX `.onnx` | graph | initializers | yes |
| TensorFlow Lite `.tflite` | graph | constants | yes |
| PyTorch `.pt` `.pth` `.bin` | weights only | yes | no |
| SafeTensors `.safetensors` | weights only | yes | no |
| GGUF `.gguf` | weights only | yes | chat |
| NumPy `.npy` `.npz` | weights only | yes | no |

Opening a model never runs code from it. PyTorch files are read without
unpickling, and full pickled models are refused. You can choose to convert a
full pickled model to ONNX, which does run its code, after a warning and in a
sandbox (not on Windows). GGUF files are loaded by llama.cpp, also in a sandbox. Details:
[formats](docs/architecture/formats.md), [playground](docs/architecture/playground.md).

**Playground:** open a runnable model and choose **Playground** (also in the
Runtime menu and the palette) to try it with an image, the camera, text or raw
tensors.

## Using it

- **Command palette:** `Cmd/Ctrl+K`. Every menu action is also a palette command.
- **Menus:** native menu bar on macOS; an in-window menu bar on Windows and Linux.
- **Files:** switch the explorer to **Files** to open any project file in a read-only tab. ML Studio never edits your project files from there.
- **Settings:** Settings opens from the status bar or `Cmd/Ctrl+,`. Theme, startup
  and update preferences are remembered between launches.

## Documents

- [Setup and developer commands](docs/development/setup.md)
- [Architecture and known limitations](docs/architecture/overview.md)
- [Decisions and open questions](DECISIONS.md)
- [Implementation plan](IMPLEMENTATION_PLAN.md)
