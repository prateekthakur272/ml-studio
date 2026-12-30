"""Writes model.onnx from a file of weights, for an architecture this app can build.

A weights file (a state dict) holds numbers, not the model's structure, so the structure has to be
one we know: the
classifiers the app trains (simple_cnn, resnet18, resnet34, resnet50). Only tensors are read, so
nothing in the file
runs. The runtime starts this in a sandbox, on a copy (services/conversion.py).
"""

import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import train  # noqa: E402  (the same architectures and the same exporter as training)

NESTED = ("state_dict", "model_state_dict", "model", "net")


NOT_PLAIN = (
    "This file holds more than plain weights (a whole checkpoint with the code that made it, as "
    "YOLO and many training tools save). It is not opened here, because opening it would run code "
    "from the file. If you trust where it came from, import it as a model file instead: you are "
    "asked to confirm, and it is read in the project's sandbox."
)


def not_plain_weights(error: Exception) -> str:
    """What to tell the person when a file will not load as plain weights. PyTorch's own text is
    long, full of terminal colour codes, and written for programmers; what matters is that the
    file is not plain weights, and what can be done about it."""
    text = str(error)
    if "weights_only" in text or "Weights only" in text or "Unsupported global" in text:
        return NOT_PLAIN
    return "The file could not be read as weights: " + " ".join(text.split())[:160] + "."


def read_weights(torch, path: Path) -> dict:
    """The tensors of a weights file, as a plain dict."""
    if path.suffix.lower() == ".safetensors":
        try:
            from safetensors.torch import load_file
        except ImportError:
            train.fail(
                "Reading .safetensors needs the safetensors package. Add it in Python packages."
            )
        try:
            return dict(load_file(str(path)))
        except Exception as error:
            train.fail(f"The weights file could not be read: {str(error)[:200]}")
    try:
        loaded = torch.load(str(path), map_location="cpu", weights_only=True)
    except Exception as error:
        train.fail(not_plain_weights(error))
    for key in NESTED:
        if isinstance(loaded, dict) and isinstance(loaded.get(key), dict):
            loaded = loaded[key]
            break
    if not isinstance(loaded, dict) or not loaded:
        train.fail("The file does not hold a set of weights.")
    tensors = {k: v for k, v in loaded.items() if hasattr(v, "shape")}
    if not tensors:
        train.fail("The file does not hold a set of weights.")
    # A model trained on several devices names every weight with a prefix.
    if all(k.startswith("module.") for k in tensors):
        tensors = {k[len("module.") :]: v for k, v in tensors.items()}
    return tensors


def classes_in(weights: dict) -> int | None:
    """The size of the last layer, which is the number of classes of these classifiers."""
    for key in (
        "fc.weight",
        "10.weight",
        "classifier.3.weight",
        "classifier.1.weight",
        "classifier.6.weight",
    ):
        if key in weights and len(weights[key].shape) == 2:
            return int(weights[key].shape[0])
    flat = [k for k, v in weights.items() if k.endswith(".weight") and len(v.shape) == 2]
    return int(weights[flat[-1]].shape[0]) if flat else None


def fit(torch, weights: dict, architecture: str | None, classes: int | None):
    """The model of an architecture these weights fit exactly, and its name."""
    classes = classes or classes_in(weights)
    if not classes:
        train.fail(
            "The number of classes could not be told from the weights; say how many there are."
        )
    names = [architecture] if architecture else list(train.ARCHITECTURES)
    reasons = []
    for name in names:
        try:
            model = train.build_model(torch, name, classes)
        except SystemExit:
            raise
        except Exception as error:
            reasons.append(f"{name}: {str(error)[:100]}")
            continue
        own = model.state_dict()
        missing = sorted(set(own) - set(weights))
        unexpected = sorted(set(weights) - set(own))
        wrong = [k for k in own if k in weights and own[k].shape != weights[k].shape]
        if not (missing or unexpected or wrong):
            model.load_state_dict(weights, strict=True)
            return model, name, classes
        reasons.append(
            f"{name}: {len(missing)} missing, {len(unexpected)} unexpected, "
            f"{len(wrong)} of another shape"
        )
    if architecture:
        train.fail(
            f"These weights do not fit {architecture} with {classes} classes "
            f"({reasons[0].split(': ', 1)[1]})."
        )
    train.fail(
        "These weights do not fit any model this app can build "
        f"({', '.join(train.ARCHITECTURES)}), so they cannot be made runnable here."
    )


def main(argv: list[str]) -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True)
    parser.add_argument("--arch", default=None, choices=train.ARCHITECTURES)
    parser.add_argument("--classes", type=int, default=None)
    parser.add_argument("--names", default=None, help="comma-separated class names")
    parser.add_argument("--size", type=int, default=224)
    args = parser.parse_args(argv)
    try:
        import torch
    except ImportError:
        train.fail("This needs PyTorch in the project's Python environment.")
    weights = read_weights(torch, Path(args.input))
    model, name, classes = fit(torch, weights, args.arch, args.classes)
    labels = [n.strip() for n in args.names.split(",")] if args.names else []
    if labels and len(labels) != classes:
        train.fail(f"{len(labels)} class names were given, but the weights have {classes} classes.")
    labels = labels or [f"class {i}" for i in range(classes)]
    train.export_onnx(torch, model, labels, args.size, Path("model.onnx"))
    print(json.dumps({"event": "note", "text": f"Made a {name} model with {classes} classes."}))


if __name__ == "__main__":
    main(sys.argv[1:])
