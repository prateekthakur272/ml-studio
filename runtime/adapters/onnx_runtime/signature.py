"""DescribeModel: the model signature and the modes that suit it."""

import json
from pathlib import Path

from adapters.onnx_runtime import roles
from adapters.onnx_runtime.common import (
    MAX_TEXT_BYTES,
    SCHEMA_VERSION,
    feature_available,
)
from adapters.onnx_runtime.sessions import CACHE, SessionCache

LABEL_FILES = ("labels.txt", "classes.txt")
MAX_LABELS = 100_000


def read_labels_file(path: Path) -> list[str] | None:
    """One label per line, or None when the file is unreadable or too big."""
    try:
        if path.stat().st_size > MAX_TEXT_BYTES:
            return None
        lines = path.read_text(encoding="utf-8").splitlines()
    except (OSError, UnicodeDecodeError):
        return None
    labels = [line.strip() for line in lines]
    while labels and not labels[-1]:
        labels.pop()
    return labels[:MAX_LABELS] or None


def find_labels_file(folder: Path) -> tuple[Path, list[str]] | None:
    for name in LABEL_FILES:
        candidate = folder / name
        if candidate.is_file():
            labels = read_labels_file(candidate)
            if labels:
                return candidate, labels
    return None


def config_labels(folder: Path) -> list[str] | None:
    """Labels from `id2label` in a `config.json` next to the model."""
    config = folder / "config.json"
    try:
        if not config.is_file() or config.stat().st_size > MAX_TEXT_BYTES:
            return None
        id2label = json.loads(config.read_text(encoding="utf-8")).get("id2label")
    except (OSError, ValueError, AttributeError, UnicodeDecodeError):
        return None
    if not isinstance(id2label, dict) or not id2label:
        return None
    try:
        indexed = {int(k): str(v) for k, v in id2label.items()}
    except (TypeError, ValueError):
        return None
    size = max(indexed) + 1
    if min(indexed) < 0 or size > MAX_LABELS:
        return None
    return [indexed.get(i, str(i)) for i in range(size)]


def _image_block(inputs: list[dict]) -> dict | None:
    for meta in inputs:
        found = roles.image_layout(meta)
        if found is None:
            continue
        layout, channels = found
        _, h_axis, w_axis = (0, 2, 3) if layout == "NCHW" else (0, 1, 2)
        height, width = meta["shape"][h_axis], meta["shape"][w_axis]
        return {
            "input": meta["name"],
            "layout": layout,
            "channels": channels,
            "height": height if isinstance(height, int) else None,
            "width": width if isinstance(width, int) else None,
            "dtype": meta["dtype"],
        }
    return None


def _text_block(inputs: list[dict], folder: Path) -> dict | None:
    by_role: dict[str, dict] = {}
    for meta in inputs:
        role = roles.text_role(meta)
        if role and role not in by_role:
            by_role[role] = meta
    if "text_ids" not in by_role:
        return None
    sequence = by_role["text_ids"]["shape"][1]
    tokenizer = folder / "tokenizer.json"
    return {
        "input_ids": by_role["text_ids"]["name"],
        "attention_mask": by_role.get("attention_mask", {}).get("name"),
        "token_type_ids": by_role.get("token_type_ids", {}).get("name"),
        "max_length": sequence if isinstance(sequence, int) else None,
        "tokenizer_path": str(tokenizer) if tokenizer.is_file() else None,
        "labels": config_labels(folder),
    }


def _suggest(inputs: list[dict], image: dict | None, text: dict | None) -> str:
    if image and len(inputs) == 1:
        return "image"
    if text:
        known = {text["input_ids"], text["attention_mask"], text["token_type_ids"]}
        if all(meta["name"] in known for meta in inputs):
            return "text"
    return "tensors"


def describe(path: str, provider: str = "", cache: SessionCache | None = None) -> dict:
    loaded = (cache or CACHE).get(path, provider)
    import onnxruntime as ort

    file = Path(path)
    folder = file.parent
    inputs = loaded.inputs()
    for meta in inputs:
        meta["role_hint"] = roles.role_hint(meta)
    outputs = loaded.outputs()
    image = _image_block(inputs)
    text = _text_block(inputs, folder)
    found = find_labels_file(folder)
    from adapters.onnx_runtime import detection

    class_names = (
        (found[1] if found else None)
        or detection.declared(loaded.session).names
        or config_labels(folder)
    )
    warnings = list(loaded.notes)
    for meta in inputs:
        if meta["shape"] is None:
            warnings.append(f"Input '{meta['name']}' has an unknown rank; give its shape.")
        if meta["dtype"] in ("sequence", "map", "bfloat16"):
            warnings.append(f"Input '{meta['name']}' has type {meta['dtype']}, which is not fed.")
    return {
        "schema_version": SCHEMA_VERSION,
        "model": {"name": file.stem, "path": str(file), "size_bytes": file.stat().st_size},
        "inputs": inputs,
        "outputs": outputs,
        "providers": ort.get_available_providers(),
        "suggested_mode": _suggest(inputs, image, text),
        "image": image,
        "text": text,
        "labels": {"path": str(found[0]), "count": len(found[1])} if found else None,
        "capabilities": {
            "image": image is not None and feature_available("image"),
            "text": text is not None and feature_available("text"),
            "camera": image is not None and feature_available("camera"),
            "tensors": True,
        },
        "class_names": class_names,
        # Its metadata says so (Ultralytics exports); others are chosen by hand.
        "detector": detection.declared(loaded.session).detector,
        # What a run does whatever is chosen, so the forms can start there.
        "normalises": detection.declared(loaded.session).normalises,
        "fixed_input": detection.declared(loaded.session).fixed_input,
        "warnings": warnings,
    }
