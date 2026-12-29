"""The libraries ML Studio's own services need (docs/architecture/packages.md).

The services run on each project's own Python, so these are installed into the
project's environment, in a block of its `pyproject.toml` that ML Studio owns.
The list is the runtime's `pyproject.toml` dependencies, or, in a release (which
has no `pyproject.toml`), `runtime-requirements.txt` made from it at build time.
llama-cpp-python is not in it: it needs a package index of its own, so the
Python packages screen adds it when the project wants language models.
"""

import re
import sys
import tomllib
from pathlib import Path

FILE = "runtime-requirements.txt"
# Added by the user, with an index of its own (project_env.py).
EXCLUDED = ("llama-cpp-python",)


def _roots() -> list[Path]:
    here = Path(__file__).resolve().parents[1]
    return [here, Path(sys.executable).resolve().parent.parent, here.parent]


def _name(requirement: str) -> str:
    return re.sub(r"[-_.]+", "-", re.split(r"[\[<>=!~\s;]", requirement, maxsplit=1)[0]).lower()


def requirements(roots: list[Path] | None = None) -> list[str]:
    """What the runtime needs, as requirement strings."""
    for root in roots or _roots():
        listed = root / FILE
        if listed.is_file():
            lines = [line.strip() for line in listed.read_text().splitlines()]
            return [line for line in lines if line and not line.startswith("#")]
        project = root / "pyproject.toml"
        if project.is_file():
            data = tomllib.loads(project.read_text())
            if data.get("project", {}).get("name") == "mlstudio-runtime":
                found = data["project"].get("dependencies", [])
                return [r for r in found if _name(r) not in EXCLUDED]
    raise FileNotFoundError("The runtime's list of libraries is missing.")


def names(roots: list[Path] | None = None) -> set[str]:
    return {_name(requirement) for requirement in requirements(roots)}
