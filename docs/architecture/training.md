# Training

**Status: stage A1 built** (image classification). Detection training, run
tracking across kinds of runs, optimization and benchmarks are planned and not
built. Related: [datasets](datasets.md) · [services](services.md) ·
[binder](binder.md).

## What it does

A **training run** teaches an image classifier from a classification dataset of
the project (class folders, or a CSV with image path and label) and adds the
result to the project as an ordinary ONNX model. By default the new model is
then scored on the validation split, so "train, then validate" is one action.

Supported now: `simple_cnn` (small, for trying things out), ResNet-18/34/50,
MobileNetV3 small/large and EfficientNet-B0, from random weights or from a
weights file the user chooses. **Nothing is downloaded**: pretrained weights
from the network are a separate step that is not built.

## How it runs

```
app ── StartTask("train.classifier") ──▶ binder ──▶ tasks process
                                                       │ reads the dataset, writes samples.json
                                                       ▼
                       sandboxed child: converter executable  `export.py train`
                       (no network; writes only in the run folder)
                                                       │ JSON lines on stdout
                         metrics, progress, log ◀──────┘   model.onnx at the end
```

- **Why a child process.** Training uses PyTorch, which the runtime itself never
  imports. The child is the converter's environment (`runtime/converter/`) and,
  in a release, its frozen executable (`dist/converter/`), started as
  `mlstudio-converter train --config train.json`: one executable for both jobs.
  A crash, an out-of-memory error or a cancel affects only that process.
- **Sandbox.** The same confinement as conversion (`services/sandbox.py`): no
  network, writes only inside the run folder, reads only the dataset folder and
  an optional weights file. Weights are read with `weights_only=True`, so
  nothing in a weights file runs. The Apple GPU (MPS) works inside the sandbox
  (checked on macOS); CUDA is unverified here.
- **The runtime prepares the data.** `services/training.py` opens the dataset
  with the same code that evaluation uses, applies the project's split, and
  hands the child the list of image paths with their labels. The child needs
  only torch, torchvision and Pillow. When the dataset has no train/validation
  split, 80/10/10 by file name (seed 0) is used and the task reports
  `split_fallback`, so the evaluation afterwards scores the same images.
- **Events.** `status` and `progress` as for every task, plus `metrics` (one
  object per epoch) and `log` (a line of text). Progress is thinned to a few
  events a second.

## The run folder

`<project>/runs/train-<id>/`

| File | Content |
|------|---------|
| `train.json`, `samples.json` | What the child was told |
| `metrics.jsonl` | One JSON object per finished epoch; the charts read this |
| `last.pt` | Model, optimizer and schedule after the latest epoch (resume) |
| `best.pt` | Weights of the best validation accuracy |
| `train.log` | The child's error output |

`model.onnx` is moved to `<project>/models/<name>.onnx` (never overwriting: a
number is added) and registered as a model.

## The model file

Takes `images` (batch, 3, size, size) as RGB in 0 to 1, **normalising inside the
graph**, so it runs in the playground and in evaluation with default settings.
Output `logits`; the batch axis is dynamic. Metadata: `names` (class names),
`task=classify`, `input_size`, `trained_by`.

## Stopping and resuming

Stop kills the child; the last finished epoch's checkpoint stays. **Resume**
continues the same folder, up to the epochs set. A run recorded as running when
the app starts is marked interrupted and can be resumed too.

## Not built

- Pretrained weights from the network (will need an explicit, per-download
  consent step).
- Detection, segmentation or any non-classification training.
- Mixed precision, multi-GPU, learning-rate finder, early stopping.
- Training speed has been measured only on tiny datasets. Large datasets decode
  every image once and keep it in memory up to 2 GiB; beyond that images are
  decoded every epoch.
- One training at a time per runtime is not enforced; the task limit (four
  active tasks) applies.
