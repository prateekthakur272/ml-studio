# Notebooks

**Status: built** (open, edit, run, save). Related: [binder](binder.md) ·
[services](services.md) · [training](training.md).

A project can hold Jupyter notebooks (`.ipynb`, format 4). A notebook opens in
a tab of its own, its cells can be edited and run, and the file stays an
ordinary notebook that Jupyter and VS Code can open too.

## Who does what

| | |
|---|---|
| **App** | Reads and writes the `.ipynb` file, shows cells and outputs, keeps what the project chose (which Python, which notebooks are trusted) |
| **Notebook service** (`runtime/services/notebook.py`) | Runs code. One process, and so one kernel, per notebook: a `per_key` service of the binder keyed on the notebook path (field 2 of every request), at most four at once, idle for eight hours before one is stopped |
| **Kernel** | A separate Python process (`ipykernel`) started by the service with the Python the user chose, in the notebook's folder |

The service never touches the notebook file. It starts and stops the kernel,
runs a cell and streams what comes back: prints, values, images (any MIME
bundle), errors with their traceback, clear-output requests. Cancelling a call
interrupts the cell. Output past 8 MiB for one run is dropped with a note. The
kernel talks to the service over Unix sockets in a private folder (loopback TCP
on Windows).

## Which Python

A kernel needs a Python with `ipykernel` and the libraries the notebook uses.
The runtime's own Python is never used: a built app has none to offer, and it
should not mix with the user's packages. Per project:

1. a Python the user typed or browsed to (it is checked for `ipykernel`), else
2. the environment the app can make. **Nothing has to be installed on the
   machine**: the app ships `uv` (about 46 MB, in `runtime/uv/` of the package,
   with a notice file), and with the user's consent `uv`
   1. downloads a Python of its own, 3.12 (a python-build-standalone build,
      about 20 MB), into `<app data>/python/`. It is told to use only Pythons
      it manages (`UV_PYTHON_PREFERENCE=only-managed`) and to ignore the
      user's `uv` configuration, so a Python on the machine is never used or
      changed;
   2. makes the environment on it in `<app data>/notebook-env/`;
   3. installs ipykernel, numpy, pandas, matplotlib, Pillow and onnxruntime,
      plus any of a fixed list (PyTorch, torchvision, scikit-learn, SciPy,
      seaborn, OpenCV, onnx).

   The environment is shared by projects. The first run needs the internet;
   later runs reuse the Python (and uv's package cache). Which `uv` is used:
   `ML_STUDIO_UV` if set, else the one shipped, else one on the machine (from
   source).

If there is none, running a cell says so and opens the dialog.

## Sandbox and trust

A kernel runs in the **project's sandbox** ([sandbox.md](sandbox.md)): it can
change only the project's folder, read only the project, its Python, its
datasets and models and the folders the project allows, and use the network only
if the project says so. The policy is the project's, in
`<project>/.mlstudio/sandbox.json`. On a system that cannot confine programs
(Windows) the kernel runs unconfined and the tab says "not sandboxed".

A sandbox limits damage but is not a promise, so nothing runs until the user has
said **Trust** for that notebook; the answer is kept in
`<project>/.mlstudio/notebooks.json` with the chosen Python.

Kernels get a scrubbed environment (the runtime's own Python variables are
removed) plus `MLSTUDIO_PROJECT`, `MLSTUDIO_MODELS` (`<project>/models`) and
`MLSTUDIO_RUNS`, so a notebook can find the project's models and runs. Only
variables with the `MLSTUDIO_` prefix can be added by a client.

## The file

nbformat 4 is read and written without losing what the app does not use:
unknown fields of the notebook, its cells and outputs are kept. Cells without
ids get them (and the file is written as 4.5); older formats are refused with
advice. Edits are saved automatically two seconds after the last change and
when the tab is closed. If the file changed on disk meanwhile, nothing is
overwritten: the user chooses between their version and the one on disk.

## What the tab does

Run the selected cell (Shift+Enter, then on to the next; a new cell after the
last), run in place (Ctrl or Cmd+Enter), run all, run this and below,
interrupt, restart (forgets every variable), restart and run all, add, move,
retype and delete cells, clear outputs. Code is coloured as it is typed.
Markdown cells render (headings, lists, quotes, code, bold, italic, links as
text). Outputs: text with terminal colours, tracebacks, PNG/JPEG images,
Markdown and plain results; HTML is shown as its text. A run stops at the first
error. The kernel's state (starting, idle, busy, dead) is shown; a killed kernel
is reported and starts again on the next run.

## Not built

- Completion, hover help and a variable inspector (the kernel supports them).
- Rich HTML, widgets (`ipywidgets`) and interactive plots: outputs that need a
  browser are shown as text or skipped.
- Input prompts (`input()`): they are refused so a cell cannot wait forever.
- Real-time collaboration, version diff, export to other formats.
- A sandbox for kernels (see Trust).
- Windows and Linux have not been run. `uv` is copied from the build
  machine, so a release is for that machine's operating system and chip.
- Offline first use: the Python download needs the internet. Shipping the
  Python archive too would remove that, for about 20 MB more.
