"""What every dataset format is turned into, and the file safety they share."""

from dataclasses import dataclass, field
from pathlib import Path

from adapters.base.errors import AdapterError

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".bmp", ".webp", ".gif", ".tif", ".tiff"}
MAX_SAMPLES = 200_000
MAX_ANNOTATION_BYTES = 512 * 1024 * 1024
MAX_PROBLEMS = 500


def invalid(message: str) -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", message)


@dataclass
class Sample:
    path: Path | None  # the image, when the sample has one
    name: str  # relative, for showing and for splitting
    split: str = ""
    label: int | None = None  # classification
    value: float | None = None  # regression
    boxes: list = field(default_factory=list)  # (class, x, y, w, h) in pixels or fractions
    size: tuple[int, int] | None = None  # from the annotations; else read from the file
    normalised: bool = False  # boxes are fractions of the image
    row: dict | None = None  # a CSV row


@dataclass
class Dataset:
    format: str
    task: str  # detection | classification | regression
    root: Path
    classes: list[str]
    samples: list[Sample]
    problems: list[dict] = field(default_factory=list)
    problem_count: int = 0
    notes: list[str] = field(default_factory=list)

    def report(self, kind: str, sample: int | None, detail: str) -> None:
        self.problem_count += 1
        if len(self.problems) < MAX_PROBLEMS:
            self.problems.append({"kind": kind, "sample": sample, "detail": detail[:300]})

    def add(self, sample: Sample) -> int:
        if len(self.samples) >= MAX_SAMPLES:
            raise AdapterError(
                "RESOURCE_EXHAUSTED", f"The dataset has more than {MAX_SAMPLES:,} samples."
            )
        self.samples.append(sample)
        return len(self.samples) - 1


def inside(root: Path, relative: str) -> Path | None:
    """`root / relative`, or None when it would leave the dataset folder."""
    try:
        target = (root / relative).resolve()
    except (OSError, ValueError):
        return None
    return target if target.is_relative_to(root.resolve()) else None


def read_text(path: Path) -> str:
    if path.stat().st_size > MAX_ANNOTATION_BYTES:
        raise AdapterError("RESOURCE_EXHAUSTED", f"{path.name} is too large to read.")
    return path.read_text(encoding="utf-8-sig", errors="replace")


def images_in(folder: Path, root: Path) -> list[Path]:
    """Images under `folder`, in name order; links out of the dataset are skipped."""
    found = []
    for path in sorted(folder.rglob("*")):
        if path.suffix.lower() in IMAGE_SUFFIXES and path.is_file():
            if path.resolve().is_relative_to(root.resolve()):
                found.append(path)
            if len(found) > MAX_SAMPLES:
                break
    return found
