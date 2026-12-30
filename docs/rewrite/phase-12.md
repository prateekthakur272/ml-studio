# Phase 12: weights become a runnable model; the uv files move to the project root

## Make weights runnable (ONNX)

A file of weights (a PyTorch state dict, a training checkpoint, SafeTensors) holds numbers, not the model's structure, so
it could be inspected but not run. Both apps now offer **Make runnable (ONNX)** on a weights-only model.

- The structure has to be one the app can build: `simple_cnn`, `resnet18/34/50`, `mobilenet_v3_small/large`,
  `efficientnet_b0` (the classifiers it trains). The person picks one, or leaves it to the app to try each and take the first
  the weights fit **exactly** (every weight present, none left over, every shape equal). The class count is read from the
  last layer. Optional: class names (stored in the ONNX file's metadata) and the picture size the model takes (default 224).
- It reads only tensors (`torch.load(weights_only=True)`, `safetensors`): **nothing in the file runs**, so, unlike converting
  a whole pickled model, it asks for no consent. A file that holds more than weights is refused, and an unmatched file says
  so ("do not fit any model this app can build").
- Runtime: `runtime/scripts/weights_to_onnx.py` (same architectures and the same exporter as training), the task
  `convert.weights_to_onnx`, run on the project's Python in the sandbox (`services/conversion.py`). It writes
  `artifacts/models/<name>.onnx` (`models/` before phase 13) and never replaces a file.
- Host: run kind `weights` (`studio_host::jobs`), so it is recorded like any run (Experiments in the Tauri app) and can be
  registered. Tauri: `ModelViewer` button and `WeightsDialog`. Flutter: `WeightsDialog`, a button in the tensor browser
  (`HostModelBackend.weightsToOnnx`), and the new model is added to the project and opened.

Verified: runtime tests with a real PyTorch (`ML_STUDIO_TEST_WEIGHTS_PYTHON`): simple_cnn, resnet18, a `module.`-prefixed
checkpoint wrapped in `state_dict`, SafeTensors, a wrong architecture, weights that fit nothing, a pickled object that would
run code (refused, it did not run), names that do not match, and the task through the sandbox (a second conversion never
replaces the first). React 335 tests, Flutter 377 tests, host tests, and a real run through the Flutter backend and the host
(project environment made with uv, weights made with the project's Python, ONNX inspected and described by the runtime).

Limits: only classifiers of the listed structures (no detection or language models); a weights file of another structure
cannot be made runnable here. The Tauri screen was tested with fakes, not used by hand.

## The uv files at the project root

`pyproject.toml`, `uv.toml`, `uv.lock`, `.venv` and `projectspec.yaml` are all at the project's root (D-068); `.mlstudio/python/`
is gone. `ProjectEnv` and the Python environment service work in the project folder; an older project's uv files are moved to
the root when it is opened (its old `.venv` is made again from the same lock). The environment is made with
`--no-install-project` (the project's own `pyproject.toml` is never built), and sandboxed notebooks cannot write the uv files
(the host's `uv` reads them and runs build steps for packages).

Limits: a project that already has its own `pyproject.toml` at the root is used as it is (the app adds its marked block of
libraries); one that does not list its dependencies one per line is refused with a message.
