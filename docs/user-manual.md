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

## Agents

An AI agent (Claude Code, Claude Desktop and others that speak the Model Context Protocol) can work in ML Studio with you.
It is off until you switch it on in **Settings → Agents**.

- **Connect.** The page shows a ready-made command for Claude Code and a configuration entry for programs that start a
  helper (`mlstudio-mcp`, which passes messages to the running app). The token on that page is the key: it works only on
  this computer, and **Make a new token** ends every connection that used the old one.
- **What an agent may read.** Projects, their files, datasets, models (structure, tensors), runs with their metrics and logs,
  evaluation reports and tables. This needs no question.
- **What asks you first.** Writing or deleting a file, starting or stopping a run or workflow, running a model on a
  picture, running code in a notebook, mounting a dataset, registering a model. A question opens over the app with the
  exact arguments. Choose *Deny*, *Allow once*, *Until I quit*, or *Always for this project* (listed in Settings, where you
  can take it back). No answer in two minutes counts as no.
- **What it cannot do.** Open a terminal, give itself access to a folder, trust a project's manifest, change settings
  or remove a project. A project's sandbox applies to everything an agent starts.
- **Care.** Text an agent reads in files or datasets can contain instructions meant for it. Read the question before you
  allow it.
