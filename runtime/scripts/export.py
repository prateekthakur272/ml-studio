"""Writes model.onnx from a pickled model in the current folder.

Loading the model runs the code inside it. The runtime starts this in a
sandbox, on a copy, after the user's consent (services/conversion.py).
"""

import argparse
import sys
from pathlib import Path


def fail(message: str) -> None:
    """The last line of output is what the user is shown."""
    print(message)
    sys.exit(1)


def library_of(model) -> str:
    return type(model).__module__.split(".")[0]


def find_model(loaded):
    """The module itself, or the one a training checkpoint holds."""
    import torch

    if isinstance(loaded, dict):
        for key in ("ema", "model", "module", "net"):
            if isinstance(loaded.get(key), torch.nn.Module):
                return loaded[key].float()
    return loaded if isinstance(loaded, torch.nn.Module) else None


def with_ultralytics(path: str, shape: list[int] | None) -> None:
    from ultralytics import YOLO

    size = {"imgsz": shape[-2:]} if shape and len(shape) == 4 else {}
    YOLO(path).export(format="onnx", **size)


# Libraries whose models know how to export themselves. Everything else goes
# through torch.onnx, which needs to be told the input's shape.
EXPORTERS = {"ultralytics": with_ultralytics}


def with_torch(model, shape: list[int] | None) -> None:
    import torch

    if shape is None:
        fail("Give the shape of the model's input, for example 1,3,224,224.")
    try:
        torch.onnx.export(
            model.eval(),
            torch.zeros(shape),
            "model.onnx",
            input_names=["input"],
            dynamo=False,
        )
    except Exception as error:
        fail(f"The model could not be exported with that input shape: {error}".splitlines()[0])


def export(path: str, shape: list[int] | None) -> None:
    import torch

    try:
        loaded = torch.load(path, map_location="cpu", weights_only=False)
    except (ModuleNotFoundError, AttributeError) as error:
        fail(f"This model needs the Python code that defines it, which is not here ({error}).")
    model = find_model(loaded)
    if model is None:
        fail("This file does not hold a whole model, so there is nothing to export.")
    exporter = EXPORTERS.get(library_of(model))
    if exporter:
        exporter(path, shape)
    else:
        with_torch(model, shape)


def main() -> None:
    if sys.argv[1:2] == ["train"]:
        # The same executable also trains, so it is packaged once (services/training.py).
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import train

        train.main(sys.argv[2:])
        return
    if sys.argv[1:2] == ["weights"]:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import weights_to_onnx

        weights_to_onnx.main(sys.argv[2:])
        return
    if sys.argv[1:2] == ["load"]:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import load_pickle

        load_pickle.main(sys.argv[2:])
        return
    parser = argparse.ArgumentParser()
    parser.add_argument("--input")
    parser.add_argument("--shape", help="comma-separated; needed by some models")
    parser.add_argument("--self-check", action="store_true", help="import everything and stop")
    args = parser.parse_args()
    if args.self_check:
        import joblib  # noqa: F401
        import load_pickle  # noqa: F401
        import onnx  # noqa: F401
        import onnxslim  # noqa: F401
        import sklearn  # noqa: F401
        import torch  # noqa: F401
        import torchvision  # noqa: F401
        import train  # noqa: F401
        import ultralytics  # noqa: F401

        print("converter ready")
    elif args.input:
        shape = [int(part) for part in args.shape.split(",")] if args.shape else None
        export(args.input, shape)
    else:
        parser.error("--input is required")


if __name__ == "__main__":
    main()
