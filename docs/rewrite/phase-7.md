# Phase 7: workflow builder (done; the rest of phase 7 is not started)

Phase 7 in `milestones.md` lists five features: workflow builder, model registry, Docker/SSH/remote, plugins and
collaboration. The owner chose the **workflow builder** first. **The other four are not built.**

## What a workflow is

A saved list of steps. A step is a **training** or an **evaluation** (the same runs as in Experiments), has an id,
the steps it runs after (`needs`) and the settings of its run. A setting can be `{"from": "<step id>"}`: it becomes
the output of that step when this one starts, which is how an evaluation uses the model a training just made.

## Parts

- **`crates/workflows`** (new project, no dependency on the app): the definition; `validate` (name, step ids and
  kinds, unknown or self `needs`, a reference to a step not listed in `needs`, circles, at most 50 steps; every problem
  is named); `order` (dependency order, free steps keep the order they were written in); `resolve`; `execute`
  (steps one at a time through a `StepRunner` the caller gives; after a step that fails or is cancelled, or after a
  cancel, the rest are **skipped**; every state change is reported); `store` (one `<name>.workflow.json` per workflow,
  written beside and renamed over, names that cannot leave the folder, unreadable files left out of the list).
- **`studio-core`:** migration `0006_workflow_runs.sql` and `WorkflowRuns`: the definition as it was when started
  (it may be edited later), the state of every step, status; a finished record is not changed again; runs left
  "running" by a closed app are marked failed at start; removed with the project.
- **Host (`workflows.rs`):** `workflow_list`, `workflow_save`, `workflow_delete`, `workflow_start`, `workflow_cancel`,
  `workflow_runs`, `workflow_run_get`, and the event `workflows://changed`.
  - Definitions are files in `<project>/.mlstudio/workflows/`.
  - **Every step is a real run** (`jobs::begin`), so its metrics, log and output are in Experiments; the step's run
    records the settings it really used (the model's real path).
  - **Preflight:** before anything starts, every step's settings are checked as its run would check them (full
    paths, required fields), with the output of earlier steps standing in. A missing dataset in step 3 is found
    before step 1 trains for an hour.
  - Cancelling stops the running step's run and skips the rest.
- **UI (Workflows, centre tab):** list of workflows; editor with the name, a drawn graph of the steps (columns by
  dependency, coloured by state while it runs), a card per step (id, "runs after" check boxes that cannot make a
  circle, dataset and the same fields as the run forms; for an evaluation the model is a file or "the model made by
  step X"), add and remove steps, Save, Run, Delete; the latest run with every step's state, output and error, and
  earlier runs. Renaming a step renames what points at it. Opening a workflow is not an edit (Save stays off), a
  half-typed number blocks Save and says why, a changed workflow must be saved before it runs.

## Decisions

- Steps run **one at a time**, not in parallel: a machine usually has one GPU and a training uses all of it, and
  parallel branches would need a resource model. Independent steps run in written order.
- A failure **stops everything after it** (no "continue on error" option yet).
- Only **training and evaluation** are step kinds (conversion and others are not offered yet).
- Definitions are JSON **files in the project** (they can be moved, shared and put in git if `.mlstudio` is not
  ignored); run history is in the app database.
- Written as a project of its own so the rules (checks, order, skipping, cancelling) are tested without a window,
  the database or Python.

## Tests

- `crates/workflows` 16: good pipeline and order, every kind of mistake named, references found and resolved
  (an object with other keys is data), a later step gets the earlier output, a failed step skips the rest, a missing
  output fails the step that needs it, cancel while running, cancelled before start, files saved/listed/loaded/
  deleted (replacing leaves no half file), bad names and broken files.
- `studio-core` 28 (2 new). Host: preflight; **against the real runtime and real torch (ignored by default, ran and
  passed): a workflow trains a classifier, then evaluates the ONNX model that training made**, through the real
  executor, run records and task service.
- Frontend 256 (18 new for workflows: graph layout with circles and missing needs, possible needs, the store (rename
  order, refused save, live run), canonical compare, the graph, and the view: opening is not an edit, edit/save/
  run gating, building a pipeline, renaming, running and cancelling, a failed run's reason).

## Known limits

- The workflow screen and graph were **not exercised in a real window** (jsdom). No Windows or Linux run.
- The host's `workflow_start` path (events, persister, cancel through `AppRunner`) is covered in pieces: the executor,
  the run waiting and the real runs are tested, but the Tauri command itself has no automated test.
- No scheduling or triggers, no parallel branches, no retry, no editing a step while a run of it is going.
- A workflow does not survive closing the app: its record is marked failed; finished steps keep their outputs, and a
  training can be resumed from Experiments.
- Training inherits the limit from phase 6: it needs the project's managed environment.

## Not built (still phase 7)

Model registry, Docker/SSH/remote execution, plugins, collaboration.
