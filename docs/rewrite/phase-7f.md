# Phase 7f: more model formats, a model viewer, and a cleaner project layout

Owner's requests: "add support for .pt, .pth, .tflite and more popular model formats", and, while it was being built,
"make the Python env at `<project>/.venv`, and `.mlstudio` contains only config files".

## What was already supported, and what was missing

The runtime already read ONNX, PyTorch weights (`.pt`, `.pth`, `.bin`), TensorFlow Lite, SafeTensors, GGUF, Keras/HDF5 and
NumPy, without running anything. A matrix of real sample files (made with real torch, safetensors, h5py and onnx; TFLite and
GGUF from the repo's fixtures) showed two gaps: **full pickled models** (an Ultralytics `yolov8n.pt` is one) were refused
with "export the weights first", and **the app showed only a one-line summary** of whatever it could read.

## Full pickled models are read statically

- `pickle_reader.read_structure`: names that are not on the allow-list become inert `Opaque` records (as TorchScript classes
  already did). They are **never imported, looked up or called**: the reader still executes nothing. The names the file refers
  to are kept, and names that would run code if the file were loaded with `torch.load` (`os.system`, `subprocess.*`,
  `builtins.eval`/`exec`/`open`..., `__builtin__.*`, `torch.load`) are collected as *risky*.
- The catalog lists the tensors under the module's layer names (`model.fc1.weight`, not the pickle's `_modules` and
  `_parameters` plumbing), with values and statistics read from the file's own storage. Support level: `partial`.
- **Warnings:** every such file says which classes it stores and that nothing was loaded or run. If it refers to risky names it
  says so and "Do not load it unless you trust where it came from"; the screen shows that in red.
- **A file whose only content is a request to run code** (nothing to list) is still **refused**, with the names.
- `.ckpt` (Lightning and others) is a known PyTorch extension now.
- The converter to ONNX asked the old refusal *message* whether a file was a full model; it now asks the catalog
  (`layout == pickled_model` and no risky reference).

## Model viewer

`model_overview` and `model_tensor` (host) over the runtime's `GetGraph`, `ReadTensorSlice` and `GetTensorStats`: facts (format,
framework, support level, size, parameter and tensor counts), warnings, inputs and outputs, tensors (filter, largest first,
click for shape, type and size, "Show values" for the first 64 values and statistics), operators with counts and the first
1,500 in order, and the format's own details. The same screen serves every format. Lists are bounded (3,000 tensors, 1,500
operators) and the screen says when it is showing part; the totals are always exact.

## Layout

| | before | now |
|---|---|---|
| Python environment | `.mlstudio/python/.venv` | `<project>/.venv` |
| run folders | `.mlstudio/runs/` | `<project>/runs/` |
| registered models | `.mlstudio/registry/` | `<project>/registry/` |
| `.mlstudio` | everything above, plus configuration | configuration only: `python/{pyproject.toml, uv.toml, uv.lock}` |

New projects get a `.gitignore` of `.venv/`, `runs/`, `__pycache__/` and `.ipynb_checkpoints/`; `.mlstudio` and `registry/` are
kept in git. Notebook kernels may not write `.venv` or `.mlstudio` (packages are changed in the Packages screen). Opening an
existing project moves its runs and registry out of `.mlstudio` (never merging or overwriting) and the stored run paths follow.
The old environment is not moved (it cannot be); see Known limits.

## Tests

- Runtime 777: structure reading (layer names, classes recorded, a dangerous reference listed with tensors and **nothing run**
  (a marker file is not created), a file that is only a dangerous reference refused, Python 2 builtins, old-style objects and
  items added to unknown objects), the committed real `full_model.pt` read without importing `__main__.TinyNet`, `.ckpt`, the
  loader's checkpoint with an `argparse.Namespace` read in place and still loadable, the layout in the env tests.
- Host 79, all passing **against the real runtime with real files** (ignored tests, run): ten formats through the real inspector
  (state dict `.pt`, `.pth`, Lightning `.ckpt`, full pickled model, whole-module `.pth`, SafeTensors, NumPy, HDF5, ONNX and a
  TFLite model) with their layer names, counts, warnings, operators and a tensor's values and statistics; **a TFLite model
  classifies an image in the playground**; a real uv environment appears at `<project>/.venv` and `.mlstudio/python` holds exactly
  `pyproject.toml`, `uv.lock` and `uv.toml`, with a kernel still running on it; the earlier torch training, workflow, notebook
  and LSP/debugger real tests re-run and pass.
- `studio-core` 36 (stored run paths follow a moved folder, not a sibling), host layout migration (4), `projectfile` 22.
- Frontend 283 (viewer: summary, filter and sort, values and statistics, errors, danger vs note warnings, truncation note,
  operators, inputs and outputs, details).

## Known limits

- **Not supported (and the file says why):** Core ML (`.mlmodel`, `.mlpackage`), OpenVINO IR (`.xml`/`.bin`), TensorRT engines,
  TensorFlow SavedModel folders and frozen `.pb` graphs, pickled scikit-learn objects (`.pkl`, `.joblib`: these still need the
  sandboxed load and consent, which has no screen yet), Paddle, MXNet, JAX/Flax. OpenVINO IR (XML) is the most practical
  next one; the others need their own parsers or libraries.
- **TorchScript archives list their tensors only**: the graph is not shown and the model cannot be run. I could not make a real
  TorchScript file to test with (the torch installed here no longer has TorchScript), so that path rests on the existing
  hand-built fixture tests.
- A pickled model is *described*, not run: the playground cannot run a `.pt`. Running one needs a conversion to ONNX (the
  sandboxed converter exists in the runtime and has no screen yet).
- Fields that exist only as Python objects (a model's `args`, `names`...) are not shown, except their class names.
- **The old environment is not migrated**: a project made by an earlier version has `.mlstudio/python/.venv`, which is no longer
  used; create the environment again in Packages (it will be made at `.venv`) and delete the old folder.
- Not exercised in a real window; no Windows or Linux run.
