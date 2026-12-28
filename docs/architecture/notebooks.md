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
2. the environment the app can make: with the user's consent it runs
   `uv venv` and `uv pip install` of ipykernel, numpy, pandas, matplotlib,
   Pillow and onnxruntime, plus any of a fixed list (PyTorch, torchvision,
   scikit-learn, SciPy, seaborn, OpenCV, onnx). It lives in the app's data
   folder and is shared by projects. This downloads packages.

If there is none, running a cell says so and opens the dialog.

## Trust

Running a cell runs code with the user's own rights, as in Jupyter. So nothing
runs until the user has said **Trust** for that notebook; the answer is kept in
`<project>/.mlstudio/notebooks.json` with the chosen Python. **Kernels are not
sandboxed**: they need the user's packages, files and often the network, which
a sandbox would block. Trust is the control, and the dialog says what it means.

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
- Windows and Linux have not been run; the release build with the new
  dependencies (`jupyter_client`, `pyzmq`) has not been built.
