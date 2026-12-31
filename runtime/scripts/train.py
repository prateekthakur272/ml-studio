"""Trains an image classifier and exports it to ONNX.

Run by the runtime as `export.py train --config train.json` inside a sandbox
(no network; writes only in the run folder, which is the working directory).
The runtime has already read the dataset and written the list of images, so
this file needs only torch, torchvision and Pillow.

Output, one JSON object per line on stdout:
  {"event": "metrics", "epoch": 1, "train_loss": ..., "val_acc": ...}
  {"event": "progress", "value": 0.3}
  {"event": "done", "best_epoch": 4, "best_val_acc": 0.91}
and, in the run folder, metrics.jsonl, last.pt and best.pt (checkpoints), and
model.onnx. A failure prints one human line and exits non-zero.
"""

import json
import math
import sys
import time
from pathlib import Path

MEAN = (0.485, 0.456, 0.406)
STD = (0.229, 0.224, 0.225)
# Decoded pictures are kept in memory up to this size; beyond it, decoded each time.
CACHE_BYTES = 2 * 1024**3
ARCHITECTURES = (
    "simple_cnn",
    "resnet18",
    "resnet34",
    "resnet50",
    "mobilenet_v3_small",
    "mobilenet_v3_large",
    "efficientnet_b0",
)


def save_atomically(torch, content, target: Path) -> None:
    """Writes to a side file and renames it, so a run that is stopped at any
    moment leaves the old checkpoint or the new one, never half of one."""
    part = target.with_name(target.name + ".part")
    torch.save(content, part)
    part.replace(target)


def emit(**event) -> None:
    print(json.dumps(event), flush=True)


def fail(message: str) -> None:
    """The last line of output is what the user is shown."""
    print(message, flush=True)
    sys.exit(1)


def pick_device(torch, wanted: str):
    if wanted in ("auto", ""):
        if torch.cuda.is_available():
            return torch.device("cuda")
        if torch.backends.mps.is_available():
            return torch.device("mps")
        return torch.device("cpu")
    if wanted == "cuda" and not torch.cuda.is_available():
        fail("CUDA was asked for, but no NVIDIA GPU is available here.")
    if wanted == "mps" and not torch.backends.mps.is_available():
        fail("The Apple GPU was asked for, but it is not available here.")
    return torch.device(wanted)


def build_model(torch, name: str, classes: int):
    """A model with `classes` outputs. Never downloads anything."""
    from torch import nn

    if name == "simple_cnn":
        return nn.Sequential(
            nn.Conv2d(3, 16, 3, padding=1),
            nn.ReLU(),
            nn.MaxPool2d(2),
            nn.Conv2d(16, 32, 3, padding=1),
            nn.ReLU(),
            nn.MaxPool2d(2),
            nn.Conv2d(32, 64, 3, padding=1),
            nn.ReLU(),
            nn.AdaptiveAvgPool2d(1),
            nn.Flatten(),
            nn.Linear(64, classes),
        )
    import torchvision

    if name not in ARCHITECTURES:
        fail(f"Unknown model '{name}'.")
    model = getattr(torchvision.models, name)(weights=None, num_classes=classes)
    return model


def load_weights(torch, model, path: str) -> None:
    """Starts from a weights file the user chose. Only tensors are read
    (`weights_only`), so nothing in the file runs. Layers whose shape differs,
    such as the classifier, are left as they are."""
    try:
        loaded = torch.load(path, map_location="cpu", weights_only=True)
    except Exception as error:
        text = str(error)
        if "weights_only" in text or "Weights only" in text or "Unsupported global" in text:
            fail(
                "The weights file holds more than plain weights (a checkpoint with its code), "
                "so it is not opened here: that would run code from it. Choose a file of plain "
                "weights, or import the checkpoint as a model file first."
            )
        reason = " ".join(text.split())[:200]
        fail(f"The weights file could not be read as plain weights: {reason}")
    if isinstance(loaded, dict) and isinstance(loaded.get("state_dict"), dict):
        loaded = loaded["state_dict"]
    if not isinstance(loaded, dict):
        fail("The weights file does not hold a set of weights.")
    own = model.state_dict()
    fitting = {k: v for k, v in loaded.items() if k in own and own[k].shape == v.shape}
    if not fitting:
        fail("None of the weights in that file fit this model.")
    model.load_state_dict(fitting, strict=False)
    emit(event="note", text=f"Started from {len(fitting)} of {len(own)} weights in the file.")


class Pictures:
    """Resized pictures as uint8 tensors, kept in memory when they fit."""

    def __init__(self, torch, items: list, size: int, cache: bool):
        self.torch, self.size = torch, size
        self.items, self.skipped, pictures = [], [], []
        # Every picture is read once before training, so a bad file is left out and named
        # instead of ending the run part-way through an epoch.
        for item in items:
            try:
                picture = self._read(item[0])
            except Exception:  # Pillow raises many kinds for a damaged file
                self.skipped.append(item[0])
                continue
            self.items.append(item)
            if cache:
                pictures.append(picture)
        self.cache = pictures if cache else None

    def _read(self, path: str):
        import numpy as np
        from PIL import Image, ImageOps

        with Image.open(path) as opened:
            picture = ImageOps.exif_transpose(opened).convert("RGB")
        picture = picture.resize((self.size, self.size), Image.BILINEAR)
        return self.torch.from_numpy(np.asarray(picture).copy()).permute(2, 0, 1)

    def __len__(self) -> int:
        return len(self.items)

    def get(self, index: int):
        return self.cache[index] if self.cache is not None else self._read(self.items[index][0])


def augment(torch, batch, settings: dict, generator):
    """Random changes to a float batch in 0..1, shape N,3,H,W."""
    count = batch.shape[0]
    if settings.get("flip", True):
        flip = torch.rand(count, generator=generator) < 0.5
        batch = torch.where(flip.view(-1, 1, 1, 1), batch.flip(3), batch)
    if settings.get("color", False):
        bright = 1 + (torch.rand(count, 1, 1, 1, generator=generator) - 0.5) * 0.4
        contrast = 1 + (torch.rand(count, 1, 1, 1, generator=generator) - 0.5) * 0.4
        mean = batch.mean(dim=(1, 2, 3), keepdim=True)
        batch = ((batch - mean) * contrast + mean) * bright
        batch = batch.clamp(0, 1)
    shift = int(settings.get("shift", 0))
    if shift > 0:
        dx, dy = (int(torch.randint(-shift, shift + 1, (1,), generator=generator)) for _ in "xy")
        batch = torch.roll(batch, shifts=(dy, dx), dims=(2, 3))
    return batch


class Wrapped:
    """Factory for the exported module: takes 0..1 pixels, normalises inside, so
    the file runs in the playground and in evaluation with default settings."""

    @staticmethod
    def make(torch, model):
        from torch import nn

        class Exported(nn.Module):
            def __init__(self, inner):
                super().__init__()
                self.inner = inner
                self.register_buffer("mean", torch.tensor(MEAN).view(1, 3, 1, 1))
                self.register_buffer("std", torch.tensor(STD).view(1, 3, 1, 1))

            def forward(self, images):
                return self.inner((images - self.mean) / self.std)

        return Exported(model)


def export_onnx(torch, model, classes: list[str], size: int, target: Path) -> None:
    import onnx

    exported = Wrapped.make(torch, model).cpu().eval()
    torch.onnx.export(
        exported,
        torch.zeros(1, 3, size, size),
        str(target),
        input_names=["images"],
        output_names=["logits"],
        dynamic_axes={"images": {0: "batch"}, "logits": {0: "batch"}},
        opset_version=17,
        dynamo=False,
    )
    document = onnx.load(str(target))
    for key, value in {
        "names": str(dict(enumerate(classes))),
        "task": "classify",
        "trained_by": "ML Studio",
        "input_size": str(size),
    }.items():
        entry = document.metadata_props.add()
        entry.key, entry.value = key, value
    onnx.save(document, str(target))


def run(config: dict) -> None:
    import torch

    run_dir = Path.cwd()
    samples = json.loads((run_dir / "samples.json").read_text())
    classes = samples["classes"]
    train_items, val_items = samples["train"], samples["val"]
    if len(classes) < 2:
        fail("The dataset needs at least two classes.")
    if not train_items or not val_items:
        fail("The dataset needs images in both the train and the validation split.")

    seed = int(config.get("seed", 0))
    torch.manual_seed(seed)
    generator = torch.Generator().manual_seed(seed)
    device = pick_device(torch, str(config.get("device", "auto")))
    size = int(config["image_size"])
    batch_size = int(config["batch_size"])
    epochs = int(config["epochs"])
    emit(event="note", text=f"Training on {device.type}.")

    model = build_model(torch, config["model"], len(classes))
    if config.get("weights"):
        load_weights(torch, model, config["weights"])
    model.to(device)

    need = (len(train_items) + len(val_items)) * 3 * size * size
    cache = need <= CACHE_BYTES
    started = time.monotonic()
    train = Pictures(torch, train_items, size, cache)
    val = Pictures(torch, val_items, size, cache)
    skipped = train.skipped + val.skipped
    if skipped:
        names = ", ".join(Path(p).name for p in skipped[:5])
        emit(
            event="note",
            text=f"Skipped {len(skipped)} image(s) that could not be read: {names}",
        )
    if not len(train) or not len(val):
        fail("No image in the train or the validation split could be read.")
    emit(event="note", text=f"Read {len(train)} training and {len(val)} validation images.")

    name = config.get("optimizer", "adamw")
    rate = float(config["lr"])
    decay = float(config.get("weight_decay", 0.0001))
    if name == "sgd":
        optimizer = torch.optim.SGD(model.parameters(), lr=rate, momentum=0.9, weight_decay=decay)
    elif name == "adam":
        optimizer = torch.optim.Adam(model.parameters(), lr=rate, weight_decay=decay)
    else:
        optimizer = torch.optim.AdamW(model.parameters(), lr=rate, weight_decay=decay)
    schedule = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=max(epochs, 1))
    loss_of = torch.nn.CrossEntropyLoss()
    mean = torch.tensor(MEAN, device=device).view(1, 3, 1, 1)
    std = torch.tensor(STD, device=device).view(1, 3, 1, 1)

    first_epoch, best_acc, best_epoch = 1, -1.0, 0
    last = run_dir / "last.pt"
    if config.get("resume") and last.is_file():
        try:
            state = torch.load(last, map_location="cpu", weights_only=True)
        except Exception:
            fail("The checkpoint could not be read, so the run cannot be resumed. Start it again.")
        model.load_state_dict(state["model"])
        optimizer.load_state_dict(state["optimizer"])
        schedule.load_state_dict(state["schedule"])
        first_epoch = state["epoch"] + 1
        best_acc, best_epoch = state["best_acc"], state["best_epoch"]
        emit(event="note", text=f"Resumed after epoch {state['epoch']}.")

    def batches(pictures: Pictures, order: list[int]):
        for start in range(0, len(order), batch_size):
            chunk = order[start : start + batch_size]
            images = torch.stack([pictures.get(i) for i in chunk])
            labels = torch.tensor([pictures.items[i][1] for i in chunk])
            yield images, labels

    def prepare(images, train_mode: bool):
        pixels = images.float() / 255
        if train_mode:
            pixels = augment(torch, pixels, config.get("augment") or {}, generator)
        return (pixels.to(device) - mean) / std

    metrics_file = (run_dir / "metrics.jsonl").open("a", encoding="utf-8")
    total_batches = max(1, epochs * math.ceil(len(train) / batch_size))
    done_batches = (first_epoch - 1) * math.ceil(len(train) / batch_size)
    for epoch in range(first_epoch, epochs + 1):
        began = time.monotonic()
        model.train()
        order = torch.randperm(len(train), generator=generator).tolist()
        loss_sum = correct = seen = 0
        for images, labels in batches(train, order):
            inputs, labels = prepare(images, True), labels.to(device)
            optimizer.zero_grad()
            outputs = model(inputs)
            loss = loss_of(outputs, labels)
            if not torch.isfinite(loss):
                fail("The loss became not-a-number. Try a lower learning rate.")
            loss.backward()
            optimizer.step()
            loss_sum += float(loss.detach()) * len(labels)
            correct += int((outputs.argmax(1) == labels).sum())
            seen += len(labels)
            done_batches += 1
            emit(event="progress", value=done_batches / total_batches)

        model.eval()
        val_loss = val_correct = val_seen = 0
        with torch.no_grad():
            for images, labels in batches(val, list(range(len(val)))):
                inputs, labels = prepare(images, False), labels.to(device)
                outputs = model(inputs)
                val_loss += float(loss_of(outputs, labels)) * len(labels)
                val_correct += int((outputs.argmax(1) == labels).sum())
                val_seen += len(labels)
        schedule.step()

        row = {
            "event": "metrics",
            "epoch": epoch,
            "epochs": epochs,
            "train_loss": round(loss_sum / seen, 5),
            "train_acc": round(correct / seen, 5),
            "val_loss": round(val_loss / val_seen, 5),
            "val_acc": round(val_correct / val_seen, 5),
            "lr": round(optimizer.param_groups[0]["lr"], 8),
            "seconds": round(time.monotonic() - began, 2),
        }
        if row["val_acc"] > best_acc:
            best_acc, best_epoch = row["val_acc"], epoch
            save_atomically(torch, model.state_dict(), run_dir / "best.pt")
        save_atomically(
            torch,
            {
                "model": model.state_dict(),
                "optimizer": optimizer.state_dict(),
                "schedule": schedule.state_dict(),
                "epoch": epoch,
                "best_acc": best_acc,
                "best_epoch": best_epoch,
            },
            last,
        )
        # Reported only once it can be resumed from: an epoch you have seen is
        # an epoch that is safe, even if the run is stopped this instant.
        metrics_file.write(json.dumps(row) + "\n")
        metrics_file.flush()
        print(json.dumps(row), flush=True)

    if not (run_dir / "best.pt").is_file():
        fail("No epoch was trained.")
    model.load_state_dict(torch.load(run_dir / "best.pt", map_location="cpu", weights_only=True))
    export_onnx(torch, model, classes, size, run_dir / "model.onnx")
    emit(
        event="done",
        best_epoch=best_epoch,
        best_val_acc=best_acc,
        seconds=round(time.monotonic() - started, 1),
        device=device.type,
    )


def main(argv: list[str]) -> None:
    import argparse

    parser = argparse.ArgumentParser(prog="train")
    parser.add_argument("--config", required=True)
    args = parser.parse_args(argv)
    run(json.loads(Path(args.config).read_text()))
