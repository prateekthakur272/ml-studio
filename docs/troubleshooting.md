# Troubleshooting

## Logs and data

**Help ▸ Show Log File** and **Help ▸ Show Data Folder**. What is in the data folder is listed in
[ARCHITECTURE.md](ARCHITECTURE.md#data-on-disk).

## Startup

- **"The ML Studio host library was not found."** Run the app with `python3 desktop-stable/scripts/dev.py run`, or
  build `crates/studio-bridge` and set `ML_STUDIO_BRIDGE` to the library.
- **The runtime has no Python.** Run `python3.12 scripts/dev.py setup runtime`.
- **The worker failed.** Use **Runtime ▸ Restart Worker**, then **Run Worker Self-Test**.

## Python and packages

- **The environment cannot be created.** It needs uv, and the network the first time.
- **"Missing module" from a run.** Add the named package in **Runtime ▸ Python Packages…**. Evaluation needs `numpy`,
  `onnx`, `onnxruntime` and `pillow`, plus `pycocotools` or `pyyaml` for datasets that use them. New environments do
  not include `onnx` unless you choose it.
- **A notebook does not see a new package.** Restart its kernel.

## A project file asks for access

A project whose `projectspec.json` asks for the network, a pinned interpreter, or folders outside the project does
not start notebooks, runs or services until that is approved. The app has no approval screen yet. Remove those
entries from the file, and add datasets with **Add dataset…** instead.

## Known limits

- **The Sandbox tab has no effect on notebooks.** The network switch and the extra folders are saved, but the host
  takes them from `projectspec.json`. Kernels have no network unless an approved project file asks for it.
- **Windows** has no sandbox. Notebooks and training run with your own access; loading or converting a model that
  runs code is refused.
- **Linux** sandbox (bubblewrap) has not been run. The camera is not confined on Linux.
- **Notebook interrupt** does not work on Windows.
- **GPU use** is measured only for NVIDIA.

## Reporting a problem

**Help ▸ Report an Issue…** opens a pre-filled GitHub issue.
