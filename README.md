<h1 align="center">ML Studio</h1>

<p align="center">
  A local-first desktop IDE for machine-learning models.<br>
  Inspect, run, benchmark, train and evaluate models, and keep the work in a plain project folder.
</p>

<p align="center">
  <strong>Native Desktop</strong> • <strong>No Cloud Account</strong> • <strong>Per-Project Python</strong> • <strong>Sandboxed Project Code</strong>
</p>

---

## App Details

| Property | Details |
|---|---|
| **Platforms** | macOS (run and tested on Apple silicon). Windows and Linux targets exist but have not been run by hand |
| **Technology** | Flutter desktop UI, a Rust core loaded into the app, Python services behind gRPC |
| **Data and privacy** | Local files only, no account and no database. The network is used to get Python and packages, and to check for updates |
| **Application ID** | `io.github.prateekthakur272.mlstudio` |

---

## Why ML Studio

- **A project is a folder.** Models, notebooks, workflows and run records are ordinary files you can copy, review and put in git.
- **Each project has its own Python.** Packages are installed with uv into the project's `.venv`, and never into your system.
- **Looking does not run code.** Opening a model reads it. A file that would run code to load is refused until you choose to run it in a sandbox.
- **Scores come from your versions.** Training and evaluation run on the project's Python, with the packages the project has.
- **Project code is confined.** Notebooks, training and conversion run in an operating-system sandbox on macOS.

---

## Features at a glance

| Area | Capabilities |
|---|---|
| **Models** | Import ONNX, TensorFlow Lite, PyTorch, SafeTensors, GGUF, Keras/HDF5 and NumPy files; graph view, node details, tensor browser; make weights runnable as ONNX |
| **Playground** | Run a model on a picture, the camera, text or raw tensors; chat with GGUF models; benchmark; compare two models or providers |
| **Datasets** | COCO, YOLO, Pascal VOC, class folders and CSV, read in place; samples, statistics, problems and splits |
| **Training and evaluation** | Image classification training; classification and detection evaluation; run history kept with the project |
| **Workflows and presets** | Chains of training and evaluation steps; saved run settings |
| **Notebooks** | Jupyter notebooks on the project's Python, one confined kernel each |
| **Environment** | Create the project's environment, add and remove packages, set package sources |

Details: [docs/features.md](docs/features.md).

## Build and run

There are no published installers yet, so build from source. You need Rust (stable), Flutter (Dart 3.14 or newer),
[uv](https://docs.astral.sh/uv/) and Python 3.12.

```sh
python3.12 scripts/dev.py setup runtime          # the services' Python, once
python3 desktop-stable/scripts/dev.py setup      # Flutter packages
python3 desktop-stable/scripts/dev.py run        # builds the Rust core and starts the app
```

## Documentation

| Guide | What it covers |
|---|---|
| [Getting started](docs/getting-started.md) | First run and your first project |
| [User manual](docs/user-manual.md) | Step-by-step help for everyday tasks |
| [Features](docs/features.md) | Tour of what the app does |
| [Keyboard shortcuts](docs/keyboard-shortcuts.md) | Shortcuts and the command palette |
| [Troubleshooting](docs/troubleshooting.md) | Common problems and known limits |
| [Architecture](docs/ARCHITECTURE.md) | Processes, sandbox, data and design invariants |
| [Project structure](docs/project-structure.md) | Where things are in this repository |
| [Project files](docs/project-file.md) | What an ML Studio project folder contains |
| [Engineering guidelines](docs/guidelines.md) | Rules for changing the code |
| [Building and releasing](docs/building-and-releasing.md) | Bundling and packaging |
| [Contributing](docs/contributing.md) | Setup, checks and pull requests |
| [Product specification](docs/product-specification.md) | The original requirements |
| [Decisions](DECISIONS.md) | Why things are the way they are |
