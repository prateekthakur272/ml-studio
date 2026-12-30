# User manual

## Projects

- **Create:** **New project** on the start page, or ⌘N / Ctrl+N. A folder that already has files in it is refused;
  open it instead.
- **Open:** **Open Folder…** (⌘O). A folder without a project file is not recognised.
- **Settings:** click the project's name. Tabs: General, Python, Data, Sandbox, Artifacts.
- **Remove:** removes the project from the app's list, with what the app kept about it (approvals, layout and run
  working files). The folder and its files stay.

## Models

- **Import:** ⌘I, or the **+** beside Models. The model is copied into `artifacts/`; the original is not changed.
- **Inspect:** open the model. Click a node to see its inputs, outputs and attributes in the inspector.
- **A file of weights** cannot run by itself. Choose **Make a runnable model (ONNX)**, and pick a structure or let
  the app find one.
- **A file that asks to run code** is not loaded. If you trust where it came from, choose to load or convert it in
  the sandbox. A sandbox is not a guarantee.

## Playground

Open a runnable model and choose **Open in Playground**. Pick the input kind, give the input and run it
(⌘↩ / Ctrl+Enter). **Benchmark** and **Compare** are separate panels over the same input. Results are not saved;
use an evaluation for a recorded score.

## Datasets

**Add dataset…** and choose a folder, or a COCO or CSV file. The data stays where it is. The dataset's tab has
Samples, Statistics, Problems and Split. A split is stored in the app; the dataset is not changed.

## Training

**Runtime ▸ New Training Run…**. Choose a classification dataset, a name for the model and a structure, then set
epochs, batch size, learning rate, image size, optimizer and device. The model is saved to the project as
`<name>.onnx`. You can score it on the validation split when training ends.

## Evaluation

**Runtime ▸ New Evaluation…**. Choose an ONNX model, a dataset and a split, and set how pictures are resized and
normalised. If the class names differ, say what each model class is. A dataset with detections also takes
confidence and NMS limits.

## Workflows and presets

The **+** beside Automations makes either. Add training and evaluation steps, set what each runs after, save, then
**Run workflow**. A run uses what is saved.

## Notebooks

**New Notebook**, or open one in the side pane. The first run asks you to trust it. Shift+Enter runs a cell and moves
on; Ctrl+Enter (⌘↩) runs it. After changing packages, restart the kernel.

## Environment and packages

**Runtime ▸ Python Packages…**. Create the environment, add a package by name or requirement (`pandas>=2`), or remove
one. **Package sources…** sets the indexes in the project's `uv.toml`.

## Settings

⌘, / Ctrl+, : appearance, runtime status and worker controls, startup, updates, storage.
