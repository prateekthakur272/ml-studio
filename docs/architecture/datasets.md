# Datasets, evaluation and training

**Status: stages 1 (datasets), 2 (evaluation) and the first part of 3 (training an image classifier, see [training.md](training.md)) are built.** Covers spec sections 3.6, 3.7, 3.9
and 3.11 (releases R3 and R4).

## What the user does

1. Adds a dataset to a project and browses it, with its labels drawn.
2. Evaluates a model on it and reads the scores.
3. Trains a model on it, watches progress, and evaluates the result.
4. Compares runs.

## Stages

Each stage is usable on its own and built in this order.

| Stage | Delivers | Needs PyTorch |
|-------|----------|---------------|
| 1. Datasets | import, validate, browse, statistics, splits | no |
| 2. Evaluation | run an ONNX model over a dataset, scores and charts, compare | no |
| 3. Training | train from a preset, live curves, checkpoints, export to ONNX | yes |

## Datasets

A dataset is **linked, never copied or modified**. The project stores its
location, format, classes and a fingerprint (file list, sizes, times), so a run
records exactly which data it used and warns when the data has changed.

| Format | Task | Recognised by |
|--------|------|---------------|
| COCO JSON | detection | `images`, `annotations`, `categories` |
| YOLO text | detection | `data.yaml`, or `images/` beside `labels/` |
| Pascal VOC XML | detection | `Annotations/*.xml` |
| Image folders | classification | one folder per class |
| CSV | classification, regression | a chosen target column |

Segmentation, keypoints and text datasets come later. YAML is read with a safe
loader; paths that leave the dataset folder are refused.

Views: a sample grid with boxes or labels; filters by class and split; class
counts, boxes per image, image and box sizes; problems (missing or unreadable
images, boxes outside the image, unknown classes, duplicates). Splits come from
the dataset, or are made from a ratio and a seed and stored in the project, not
in the dataset.

### As built (stage 1)

`DatasetService` (`contracts/proto/.../dataset.proto`) has `DescribeDataset`
(format, task, classes with counts per split, histograms, problems),
`ListSamples` (a page of at most 200, filtered by split and class) and
`ReadSample` (a resized JPEG, boxes as fractions, CSV row). It runs in the one
runtime process for now. Segmentation polygons are read as their bounding boxes,
and duplicate images are not looked for yet. The project stores the dataset's
path, counts, a fingerprint of its annotations (not of image pixels) and its own
split (`train`, `val`, `test` shares and a seed).

## Evaluation

The run maps the model's classes to the dataset's by name, shows the mapping,
and lets the user correct it before starting.

| Task | Scores | Charts |
|------|--------|--------|
| Classification | accuracy, precision, recall, F1, per class | confusion matrix, precision-recall, confidence histogram, calibration |
| Detection | mAP at 0.5 and 0.5:0.95, precision, recall, per class AP | precision-recall, F1 by confidence, confusion matrix |
| Regression | MAE, MSE, RMSE, R² | predicted against actual, residuals |

Detection scores use `pycocotools`, so they match published numbers. Every
chart and table can be opened to the samples behind it, the worst first.

### As built (stage 2)

The task `evaluate.model` of `TaskService` takes `{model, dataset,
dataset_options, split, options, mapping?, confidence, overlap, output}`, where
`options` are the playground's image options. It reports progress, can be
cancelled and writes the whole result as JSON to `output`, which the app puts in
the project's `runs/` folder. SQLite keeps each run's headline numbers.

- ONNX image models only. Tabular CSV rows without images cannot be evaluated.
- Scores are over at most 50,000 samples. A sample without a readable image or a
  label is counted as skipped.
- Detection mAP is `pycocotools`. Precision, recall, F1 and the confusion matrix
  use an overlap of 0.5 at the chosen confidence.
- It runs on the CPU, in the one runtime process.

## Training

Training starts from an **architecture the trainer knows**, with its pretrained
weights or a checkpoint of the same architecture. An arbitrary ONNX file cannot
be trained.

| Task | Presets |
|------|---------|
| Classification | torchvision: MobileNetV3, ResNet, EfficientNet (BSD) |
| Detection | torchvision: SSDLite, Faster R-CNN (BSD); optionally Ultralytics YOLO (AGPL-3.0) |

- Settings: epochs, batch size, learning rate, image size, seed, device
  (CPU, Apple GPU, CUDA), and a few augmentations.
- The trainer is a child process in its own environment, the one the converter
  already uses (`runtime/converter/`, to be renamed `runtime/trainer/`).
- It writes a checkpoint every epoch, so a stopped run can resume.
- Quitting the app stops training (the app owns the processes). The app warns
  first.
- The best checkpoint is exported to ONNX and joins the project's models.

Training on a laptop is slow; small datasets and transfer learning are the
realistic use.

## Runs

A run records the model, dataset fingerprint, settings, seed, library versions,
device, status, metrics by step, log and files (spec section 6, `ExperimentRun`,
`Metric`, `RunArtifact`). Stored in the project's SQLite database. Runs can be
compared side by side.

## Components

| Where | Adds |
|-------|------|
| `contracts/` | `DatasetService` (describe, list samples, read a sample, statistics); JSON schemas for dataset, evaluation and training |
| `runtime/` | dataset adapters (one per format), evaluator, the trainer; evaluation and training are task types of the existing `TaskService` |
| `binder/` | nothing but a manifest line |
| `desktop/` | `features/datasets`, later Runs and Compare views; charts drawn in-house (`components/charts.dart`) |

Lists are paged and thumbnails are generated on demand, so a large dataset is
never loaded whole. Evaluation and training run in their own processes, so a
crash does not take inspection down with it.

## Open choices

| Choice | Proposed |
|--------|----------|
| First tasks | object detection and image classification |
| Detection training | torchvision by default; Ultralytics as an option, given its licence |
