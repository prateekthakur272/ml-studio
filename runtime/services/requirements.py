"""What each task imports on the project's own Python: the one place that says so.

The host asks over gRPC (`TaskService.GetTaskRequirements`) and installs what is missing before it
starts a task; the task's own check (`conversion.project_interpreter`) uses the same answer, so the
two cannot drift apart. Task types are written out here, and a test holds them to the constants of
the services that run them.
"""

from pathlib import Path

from adapters import datasets
from adapters.base.errors import AdapterError
from adapters.datasets import loaders

# Package names for the modules a script imports, where they differ.
MODULE_PACKAGES = {
    "PIL": "pillow",
    "yaml": "pyyaml",
    "sklearn": "scikit-learn",
    "cv2": "opencv-python-headless",
}

TRAIN = "train.classifier"
EVALUATE = "evaluate.model"
CONVERT = "convert.pytorch_to_onnx"
WEIGHTS = "convert.weights_to_onnx"
LOAD = "load.pickled_model"
PYTORCH_FILES = {".pt", ".pth", ".bin", ".ckpt"}


def modules(task_type: str, config: dict) -> list[str]:
    """The modules the task's script imports (as `import` writes them); none for the app's own."""
    suffix = Path(str(config.get("source", ""))).suffix.lower()
    if task_type == TRAIN:
        return ["torch", "torchvision", "PIL", "onnx"]
    if task_type == EVALUATE:
        return ["numpy", "onnx", "onnxruntime", "PIL", *_dataset_modules(config)]
    if task_type == CONVERT:
        return ["torch", "onnx"]
    if task_type == WEIGHTS:
        needs = ["torch", "onnx"]
        # Only the app's own small CNN is built without torchvision; "any that fits" needs it too.
        if config.get("architecture") != "simple_cnn":
            needs.append("torchvision")
        if suffix == ".safetensors":
            needs.append("safetensors")
        return needs
    if task_type == LOAD:
        return ["numpy", *(["torch"] if suffix in PYTORCH_FILES else [])]
    return []


def _dataset_modules(config: dict) -> list[str]:
    """What the dataset's kind adds: YAML for a YOLO `data.yaml`, pycocotools to score boxes."""
    path = str(config.get("dataset") or "")
    if not path:
        return []
    try:
        options = datasets.parse_options(config.get("dataset_options", ""))
        data = datasets.open_dataset(path, options)
    except AdapterError:
        return []  # the task itself says what is wrong with the dataset
    needs = []
    if data.format == "yolo" and any((Path(path) / name).is_file() for name in loaders.YAML_NAMES):
        needs.append("yaml")
    if data.task == "detection":
        needs.append("pycocotools")
    return needs


def packages(task_type: str, config: dict) -> list[str]:
    """The same, as the names a package index knows."""
    return sorted({MODULE_PACKAGES.get(m, m) for m in modules(task_type, config)})
