# Phase 8: closing the parity gaps with the old app

The "parity gate" in `milestones.md` lists what the old (Flutter) app did. This phase builds the gaps that can be built and
**verified** here. Every item below ran for real: real files, the real runtime, real torch, inside the project sandbox.

## Built

| Gap | What there is now |
|---|---|
| **Image datasets** | A Datasets tab: open a folder or annotations file (image folders, COCO, YOLO, Pascal VOC, CSV); format, task, counts per class and split, problems; a grid of samples with their pictures; filter by split, class or "only samples with problems"; paging; a sample opens large with its label, size and **detection boxes drawn on the picture**. Only a page and one picture at a time cross to the screen. The dataset is only read. |
| **Evaluation results** | A finished evaluation's result file is read into scores, scores by class, a **confusion matrix** (shaded), precision/recall curves, a confidence histogram of right against wrong predictions, and the mistakes (most confident first). Shown in Experiments. The file is read only from inside the project, and bounded. |
| **Playground: text and tensors** | Besides images, a model can be run on text (the tokenizer and labels beside the model are used; the tokens are shown) and on tensors (each input filled with zeros, ones, random, a constant or given values, with a shape for dynamic dimensions). Modes are offered according to what the model can do. |
| **Graph view** | An operator graph for ONNX and TFLite models (columns by depth, curves for the tensors between operators, click an operator for its inputs and outputs). Not drawn above 400 operators, and not when only part of the graph is known: it says so instead. |
| **Convert to ONNX** | For a whole pickled PyTorch model (shown in the viewer), after a consent dialog: a run of the task service, on the project's Python, in the project's sandbox, into `models/`. Appears in Experiments and can be registered. |
| **Load a pickle safely** | `.pkl`, `.pickle`, `.joblib` (refused in place) can be loaded, after the same consent, into a SafeTensors file in `models/`. Needs `joblib`/`torch` in the project's environment; the message says so. |

Both loads are **run kinds** (`convert`, `load`) that cannot start without `consent: true` in the request: the host, not the screen,
checks. The output folder, the project, and `allow_code_execution` are set by the host and cannot be supplied by a caller.

## Tests

- Host 114 (all pass, including every real-runtime test): dataset summaries read with the service's names, boxes as four fractions,
  a page with and without labels; **a real Datasets service in the sandbox** over image folders and COCO (a JPEG back, boxes
  `[0.1, 0.125, 0.4, 0.375]`, and a dataset elsewhere in the home folder refused); evaluation reports (scores, matrix that must
  be square, curves thinned, mistakes ordered and counted, files outside the project refused) and **a real evaluation run by the
  sandboxed task service and read back** (accuracy 1.0, 3×3 diagonal); **a real text model** ("great great movie" is POSITIVE,
  "awful boring film" NEGATIVE, tokens shown) and a tensors run (all ones gives logits exactly 3, 1, 2), both confined; consent rules
  for convert and load; **a real conversion** of a whole `nn.Sequential` to a valid ONNX file, **a real load** of a pickle to
  SafeTensors, and **a hostile pickle**: loaded with no sandbox it writes a file in the home folder (a control), and loaded by
  the app it cannot.
- Runtime 778: the interpreter option for conversion and pickle loading.
- Frontend 325 (+30): datasets (summary, filters and paging, boxes, problems, unreadable samples, errors), evaluation report
  (scores, classes, matrix colours, curves, mistakes, absent parts), the playground's three modes and their validation, the
  graph layout (columns by longest path, no recursion on a 5,000-operator chain, circles) and view, the consent dialog (tick
  needed, shape checked, cancel starts nothing, refused starts shown).

## Still missing from the parity list

- **Camera** (live predictions) and **language-model chat** (GGUF with llama.cpp). The runtime has both; **neither can be verified
  here** (no camera is available to the tests, and generating text needs `llama-cpp-python` and a runnable GGUF model, of which
  there is only a parse-only fixture), so they were not built rather than built blind. The service for language models would also
  have to ship with the app's Python (see `phase-7e.md`).
- **Menus and a command palette.** The new window has none beyond its buttons and the quick-open shortcut.
- Not yet shown: dataset statistics (histograms of image and box sizes), making or editing splits, and comparing two models'
  evaluations side by side.
- A TorchScript archive lists its tensors only; Core ML, OpenVINO, TensorRT and SavedModel are still unsupported.
- Not exercised in a real window; no Windows or Linux run.

## Addendum: datasets are mounted by path

Direction from the owner: models, notebooks and the like are part of a project; **datasets are always mounted externally by path**.

- `studio-core` migration 0010 and `DatasetMounts`: a name and a path per project, on this computer.
- Host `mounts.rs`: the datasets a project can name are what its (approved) manifest declares, **overridden by what is mounted
  here**; a name in a run or a workflow is replaced by the mounted path; a mounted dataset is readable in every service's sandbox
  and never writable; asking for an unmounted dataset outside the project is refused with a mount request (`NEEDS_ACCESS` with
  `mount: true`) and the screen asks "Mount this dataset?" and retries. Folders, COCO and CSV files can be mounted; too broad a
  place (the disk, the home folder) cannot.
- `projectfile`: a declared dataset that leaves the project is part of what the manifest asks for (`Grants.datasets`, in the
  fingerprint and in the approval notice); `resolve_config` takes the resolved names.
- UI: a mounted-datasets list in the Datasets tab (mount, unmount, open; names only the project file gives show "Mount here…"; the
  project file's own path is shown when this computer keeps the data elsewhere); the run and workflow forms offer the mounted names.
- Tests: `studio-core` 40; `projectfile` 24; host 120 (all real-runtime ones now use an **external, mounted, named dataset** and
  assert nothing was copied into the project: real training with resume, a real workflow whose file names the dataset at the
  author's path while this computer mounts its own, the dataset explorer, an evaluation); frontend 333.
- Limit: a mount is for the whole project, not per run; there is no check that the data is the same as on the author's computer
  (no fingerprint is recorded with a run).
