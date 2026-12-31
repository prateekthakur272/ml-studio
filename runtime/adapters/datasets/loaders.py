"""One loader per dataset format. Each reads annotations, never image pixels."""

import csv
import io
import json
import math
import xml.etree.ElementTree as ElementTree
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.datasets.model import (
    IMAGE_SUFFIXES,
    Dataset,
    Sample,
    images_in,
    inside,
    invalid,
    read_text,
)

SPLIT_NAMES = {"train": "train", "val": "val", "valid": "val", "validation": "val", "test": "test"}
TARGET_NAMES = ("label", "class", "target", "category", "y")


def _split_of(path: Path, root: Path) -> str:
    for part in path.relative_to(root).parts[:-1]:
        name = part.lower().removesuffix("2017").removesuffix("2014")
        if name in SPLIT_NAMES:
            return SPLIT_NAMES[name]
    return ""


# COCO -------------------------------------------------------------------------


def coco_files(path: Path) -> list[Path]:
    if path.is_file():
        return [path] if path.suffix.lower() == ".json" else []
    # One file for each split inside its own folder, as Roboflow and others export it:
    # `train/_annotations.coco.json`.
    in_splits = [
        file
        for folder in path.iterdir()
        if folder.is_dir() and folder.name.lower() in SPLIT_NAMES
        for file in folder.glob("*.json")
    ]
    return sorted({*path.glob("*.json"), *path.glob("annotations/*.json"), *in_splits})


def _coco_document(path: Path) -> dict | None:
    try:
        document = json.loads(read_text(path))
    except (ValueError, RecursionError):
        return None
    wanted = ("images", "annotations", "categories")
    is_coco = isinstance(document, dict) and all(isinstance(document.get(k), list) for k in wanted)
    return document if is_coco else None


def load_coco(path: Path) -> Dataset | None:
    documents = [(f, d) for f in coco_files(path) if (d := _coco_document(f)) is not None]
    if not documents:
        return None
    root = path if path.is_dir() else path.parent
    # `annotations/instances_val.json` describes images beside `annotations/`.
    if path.is_file() and root.name.lower() == "annotations":
        root = root.parent
    data = Dataset("coco", "detection", root, [], [])
    class_of: dict[str, int] = {}
    for source, document in documents:
        stem = source.stem.lower()
        # A split folder names the split; else the file name does (`instances_val`).
        split = SPLIT_NAMES.get(source.parent.name.lower()) or next(
            (v for k, v in SPLIT_NAMES.items() if k in stem), ""
        )
        try:
            ids = {}
            for category in document["categories"]:
                name = str(category["name"])
                ids[category["id"]] = class_of.setdefault(name, len(class_of))
            by_image: dict = {}
            for image in document["images"]:
                file = str(image["file_name"])
                sample = Sample(None, file, split)
                folders = [root, root / "images", root / stem.split("_")[-1]]
                folders += [root / "images" / stem.split("_")[-1], source.parent]
                for folder in folders:
                    found = (
                        inside(root, str(folder.relative_to(root) / file))
                        if folder.is_relative_to(root)
                        else None
                    )
                    if found and found.is_file():
                        sample.path = found
                        break
                if image.get("width") and image.get("height"):
                    sample.size = (int(image["width"]), int(image["height"]))
                index = data.add(sample)
                by_image[image["id"]] = sample
                if sample.path is None:
                    data.report("missing image", index, file)
            for annotation in document["annotations"]:
                sample = by_image.get(annotation.get("image_id"))
                box = annotation.get("bbox")
                label = ids.get(annotation.get("category_id"))
                if sample is None or label is None or not box or len(box) != 4:
                    data.report("bad annotation", None, f"{source.name}: {annotation.get('id')}")
                    continue
                sample.boxes.append((label, *(float(v) for v in box)))
        except (KeyError, TypeError, ValueError, AttributeError) as error:
            raise invalid(f"{source.name} is not a valid COCO file.") from error
    data.classes = list(class_of)
    return data


# YOLO -------------------------------------------------------------------------


YAML_NAMES = ("data.yaml", "data.yml", "dataset.yaml")


def _yaml_config(root: Path) -> dict:
    for name in YAML_NAMES:
        path = root / name
        if path.is_file():
            import yaml

            try:
                found = yaml.safe_load(read_text(path))
            except (yaml.YAMLError, RecursionError) as error:
                raise invalid(f"{name} is not valid YAML.") from error
            return found if isinstance(found, dict) else {}
    return {}


def load_yolo(root: Path) -> Dataset | None:
    if not root.is_dir():
        return None
    config = _yaml_config(root)
    labelled = list(root.glob("labels")) + list(root.glob("*/labels"))
    if "names" not in config and not labelled:
        return None
    names = config.get("names", [])
    if isinstance(names, dict):
        names = [names[k] for k in sorted(names)]
    data = Dataset("yolo", "detection", root, [str(n) for n in names], [])
    images = [p for p in images_in(root, root) if "images" in p.relative_to(root).parts]
    for image in images:
        parts = list(image.relative_to(root).parts)
        at = len(parts) - 1 - parts[::-1].index("images")
        parts[at] = "labels"
        sample = Sample(
            image, str(image.relative_to(root)), _split_of(image, root), normalised=True
        )
        index = data.add(sample)
        label_file = inside(root, str(Path(*parts).with_suffix(".txt")))
        if label_file is None or not label_file.is_file():
            continue  # an image without labels is a background image
        for number, line in enumerate(read_text(label_file).splitlines(), 1):
            fields = line.split()
            if not fields:
                continue
            try:
                label = int(fields[0])
                values = [float(v) for v in fields[1:]]
                if label < 0 or label > 10_000 or not all(map(math.isfinite, values)):
                    raise ValueError
                if len(values) == 4:
                    x, y, w, h = values
                    x, y = x - w / 2, y - h / 2
                elif len(values) >= 6 and len(values) % 2 == 0:  # a polygon
                    xs, ys = values[0::2], values[1::2]
                    x, y, w, h = min(xs), min(ys), max(xs) - min(xs), max(ys) - min(ys)
                else:
                    raise ValueError
            except ValueError:
                data.report("bad annotation", index, f"{label_file.name} line {number}")
                continue
            sample.boxes.append((label, x, y, w, h))
    highest = max((b[0] for s in data.samples for b in s.boxes), default=-1)
    data.classes += [f"class {i}" for i in range(len(data.classes), highest + 1)]
    return data if data.samples else None


# Pascal VOC -------------------------------------------------------------------


def _xml(path: Path):
    text = read_text(path)
    # No DTD means no entity definitions, so nothing can expand or fetch.
    if "<!DOCTYPE" in text or "<!ENTITY" in text:
        raise ValueError("a DTD is not read")
    return ElementTree.fromstring(text)


def load_voc(root: Path) -> Dataset | None:
    annotations = root / "Annotations"
    if not root.is_dir() or not annotations.is_dir() or not any(annotations.glob("*.xml")):
        return None
    splits = {}
    for name, split in SPLIT_NAMES.items():
        listing = root / "ImageSets" / "Main" / f"{name}.txt"
        if listing.is_file():
            splits.update(
                {line.split()[0]: split for line in read_text(listing).splitlines() if line}
            )
    images = {p.stem: p for p in images_in(root, root)}
    data = Dataset("voc", "detection", root, [], [])
    class_of: dict[str, int] = {}
    for source in sorted(annotations.glob("*.xml")):
        sample = Sample(images.get(source.stem), source.stem, splits.get(source.stem, ""))
        index = data.add(sample)
        if sample.path is None:
            data.report("missing image", index, source.stem)
        try:
            tree = _xml(source)
            width, height = tree.findtext("size/width"), tree.findtext("size/height")
            if width and height and int(width) > 0 and int(height) > 0:
                sample.size = (int(width), int(height))
            for item in tree.findall("object"):
                name = item.findtext("name") or "unnamed"
                x1, y1, x2, y2 = (
                    float(item.findtext(f"bndbox/{k}")) for k in ("xmin", "ymin", "xmax", "ymax")
                )
                label = class_of.setdefault(name, len(class_of))
                sample.boxes.append((label, x1, y1, x2 - x1, y2 - y1))
        except (ElementTree.ParseError, ValueError, TypeError) as error:
            data.report("bad annotation", index, f"{source.name}: {error}")
    data.classes = list(class_of)
    return data


# Image folders ----------------------------------------------------------------


def load_folders(root: Path) -> Dataset | None:
    if not root.is_dir():
        return None
    folders = [d for d in sorted(root.iterdir()) if d.is_dir() and not d.name.startswith(".")]
    split_folders = [d for d in folders if d.name.lower() in SPLIT_NAMES]
    groups = []  # (split, class folder)
    if split_folders:
        for split in split_folders:
            groups += [
                (SPLIT_NAMES[split.name.lower()], d) for d in sorted(split.iterdir()) if d.is_dir()
            ]
    else:
        groups = [("", d) for d in folders]
    found = [(split, d, images_in(d, root)) for split, d in groups]
    names = sorted({d.name for _, d, images in found if images})
    if len(names) < 2:
        return None
    data = Dataset("folders", "classification", root, names, [])
    for split, folder, images in found:
        for image in images:
            label = names.index(folder.name)
            data.add(Sample(image, str(image.relative_to(root)), split, label=label))
    return data


# CSV --------------------------------------------------------------------------


def load_csv(path: Path, target: str | None) -> Dataset | None:
    if path.is_dir():
        files = sorted(path.glob("*.csv"))
        path = files[0] if len(files) == 1 else path
    if not path.is_file() or path.suffix.lower() != ".csv":
        return None
    try:
        reader = csv.DictReader(io.StringIO(read_text(path)))
        columns = list(reader.fieldnames or [])
        rows = list(reader)
    except csv.Error as error:
        raise invalid(f"{path.name} is not a readable CSV file.") from error
    if len(columns) < 2 or not rows:
        raise invalid("A CSV dataset needs a header, two columns or more, and rows.")
    if target is None:
        target = next((c for c in columns if c.lower() in TARGET_NAMES), columns[-1])
    if target not in columns:
        raise AdapterError("INVALID_REQUEST", f"There is no column named '{target}'.")
    root = path.parent
    image_column = next(
        (
            c
            for c in columns
            if c != target and Path(rows[0].get(c) or "").suffix.lower() in IMAGE_SUFFIXES
        ),
        None,
    )
    values = [(row.get(target) or "").strip() for row in rows]
    numbers = []
    for value in values:
        try:
            numbers.append(float(value))
        except ValueError:
            numbers.append(None)
    # Many different numbers is a quantity; a few is a class written as a number.
    numeric = sum(n is not None and math.isfinite(n) for n in numbers)
    regression = numeric >= 0.95 * len(rows) and len(set(values)) > 20
    names = [] if regression else sorted({v for v in values if v})
    if len(names) > 1000:
        raise invalid(f"'{target}' has too many different values to be a class column.")
    data = Dataset("csv", "regression" if regression else "classification", root, names, [])
    data.notes.append(f"Target column: {target}. Columns: {', '.join(columns)[:500]}")
    for number, (row, value, parsed) in enumerate(zip(rows, values, numbers, strict=True)):
        sample = Sample(None, f"row {number + 1}", "", row={c: row.get(c) for c in columns[:50]})
        if image_column:
            found = inside(root, row.get(image_column) or "")
            sample.path = found if found and found.is_file() else None
            sample.name = row.get(image_column) or sample.name
        index = data.add(sample)
        if image_column and sample.path is None:
            data.report("missing image", index, sample.name)
        if regression:
            if parsed is None or not math.isfinite(parsed):
                data.report("missing value", index, f"{target} is '{value}'")
            else:
                sample.value = parsed
        elif value:
            sample.label = names.index(value)
        else:
            data.report("missing value", index, f"{target} is empty")
    return data


def load(path: Path, target: str | None = None) -> Dataset:
    """The dataset at `path`, by what is in it."""
    if path.is_file() and path.suffix.lower() == ".csv":
        loaders = (lambda p: load_csv(p, target),)
    else:
        loaders = (load_coco, load_voc, load_yolo, lambda p: load_csv(p, target), load_folders)
    for loader in loaders:
        data = loader(path)
        if data is not None:
            return data
    raise AdapterError(
        "UNSUPPORTED_FORMAT",
        "This is not a recognised dataset. Supported: COCO JSON, YOLO text labels, "
        "Pascal VOC, one folder per class, and CSV.",
    )
