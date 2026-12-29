# Phase 6: ML engineering (done, with limits)

The Python side (training, evaluation, inference) existed in `runtime/`. This phase connects it to the app: runs
that are recorded, a screen to start and compare them, a resource monitor and a model playground.

## Runs and experiments

- **`crates/studio-core`:** migration `0005_runs.sql` and the `Runs` store. A run is one training, evaluation or
  conversion of a project: name, status (`running`, `completed`, `failed`, `cancelled`), the settings it was given,
  one metrics object per epoch (appended atomically in SQLite with `json_insert`, so events keep their order), a log
  tail (last 16 KiB), progress, output path, error, what the finished task reported, and the run it resumed.
  Only a running run can end, so when a cancel races a failure the first ending wins. Runs are removed with their
  project. At start the host marks runs left "running" by a closed app as failed, because no process is left.
- **Host (`jobs.rs`):** `run_start`, `run_resume`, `run_cancel`, `run_list`, `run_get`, `run_delete`, and the event
  `runs://changed {runId, projectId}`.
  - A run is a task of the project's **Tasks service** (`train.classifier`, `evaluate.model`). The host holds the pool
    lease for the whole stream, so the service is not stopped under a running task, follows `StreamTaskEvents` into
    the database and tells the UI.
  - **The app decides the folders**, not the UI: the run folder (`<project>/.mlstudio/runs/<name>-<id>`), the output
    folder (`<project>/models`) and the evaluation result file are filled in by the host and override what a caller
    sends (tested). Dataset and model must be full paths.
  - Cancel sends `CancelTask`, then waits at most 30 s for the service to say it stopped. A service that goes away
    or refuses the task ends the run as `failed` with the service's own message.
  - **Resume** creates a new run in the same folder with `resume: true` (the trainer continues from `last.pt`); it
    needs a failed or cancelled training that saved a checkpoint.
- **UI (Experiments, centre tab):** a run list with status, compare check boxes; a form to train a classifier
  (dataset folder, architecture, optimizer, epochs, batch size, image size, learning rate, device, flip and colour
  augmentation, starting weights) or evaluate a model (model, dataset, split, confidence, overlap); run details with
  progress, latest/best of each metric (lower is better for loss-like names), line charts per measure (train and
  validation drawn together; ticked runs overlaid for **comparison**), log, output path, settings, cancel, resume and
  delete record. Charts are SVG from the real values only (no smoothing, gaps stay gaps).

## Resource monitor

- **`crates/monitor`** (new project, `sysinfo`): CPU, memory, the disk the project is on, and the CPU and memory of
  each running process of the project **with the programs it started** (a training is a worker with a trainer
  child). GPU: NVIDIA only, through `nvidia-smi` when installed; otherwise the panel says why there are no numbers.
- **Host:** `resource_snapshot`; **UI:** bottom tab "Resources", read every 2 s only while the tab is open.

## Playground

- **Host:** `playground_describe` (the model's signature as the service sends it) and `playground_run` (one image,
  read from a file the person chose, at most 25 MiB; returns the result and the image for drawing). The Inference
  service is keyed **per model** in the pool.
- **UI (bottom tab "Playground"):** load a model, see inputs and outputs, choose normalisation and resize (and a size
  when the model takes any), run an image: class scores as bars, detection boxes drawn on the image, timings and
  per-output statistics. Models that are not image models get a note instead of a form.

## Decisions

- **No MLflow dependency.** The app keeps its own experiment record (runs, metrics, settings) in its database and the
  run folder. MLflow is a large Python server and client, a second place to keep experiments, and nothing in this
  phase needs it. Exporting runs to MLflow, or logging into an existing server, is deferred (the owner can ask).
  This departs from the master prompt's "MLflow" item on purpose.
- Training and evaluation need the libraries in the **project's** environment (torch, torchvision, Pillow, onnx);
  the form says so and the service's "package missing" message is shown on the run.

## Tests

- `studio-core` 25 (5 new: ordered metrics, the first ending wins, the log keeps its tail, interrupted runs at start,
  checks and cascade).
- `crates/monitor` 7: the machine, a real process tree with a child, a gone process, nvidia-smi output parsing.
- Desktop host: config building (the app-chosen folders win), path and kind checks, image type by content. **Against
  the real runtime (ignored by default, all run and passed):** a task runs to completion and is recorded; a task is
  cancelled; a task the service refuses fails with its reason; **a real training with torch** (synthetic two-colour
  images, `simple_cnn`, CPU) records its metrics per epoch, writes an ONNX model, and **resumes** from its
  checkpoint with only the new epoch added; a real model is described and classifies a generated image.
- Frontend 238 (new: metric series and best/latest, the runs store, form checks, chart grouping and degenerate charts,
  the experiments view, the resource panel, playground result reading and the panel).

## Bugs found by the real tests

- The playground command asked the pool for an Inference service without the per-model key and was refused; fixed
  (it would have failed on every call).

## Known limits

- ~~Training insisted on the project's managed environment while services used the chosen interpreter.~~ Fixed in phase 7e: the host passes the project's interpreter to the training task.
- **Classification training only** (the trainer's one task type). Detection training, hyper-parameter search and
  early stopping are not built. Evaluation covers what `evaluate.model` covers.
- **A run does not survive closing the app:** the process ends with the app; the record is kept and marked failed, and
  a training with a checkpoint can be resumed.
- **GPU monitoring is unverified on real NVIDIA hardware** (the parser is tested on sample output); Apple GPU use is
  not measured. Training on `mps` or `cuda` was not run (CPU only on this machine).
- **Playground:** image mode only. Text and tensor modes, the camera and the language-model chat exist in the service
  but have no screen yet. The playground's own detection thresholds are the service's defaults.
- **Not run in a real window:** the new screens (jsdom cannot lay out charts or the dialogs); no Windows or Linux run.
- Comparing runs overlays curves by epoch; there is no table of settings differences.
