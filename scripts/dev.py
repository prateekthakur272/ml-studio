#!/usr/bin/env python3
"""Developer tasks for the whole product: setup | gen | format | lint | test | build | package.

`package` makes the release app with the binder and runtime inside it.
`package --without-converter` leaves out PyTorch and Ultralytics (AGPL-3.0).

Only calls each component's own `dev.py` (desktop's is in desktop/scripts/); it knows nothing about their insides.
"""

import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# (component, its command) in order. System tests need the binder built.
STEPS = {
    "setup": [(c, "setup") for c in ("runtime", "binder", "desktop", "tests/system")],
    "gen": [("runtime", "gen"), ("desktop", "gen")],
    "format": [(c, "format") for c in ("runtime", "binder", "desktop", "tests/system")],
    "lint": [(c, "lint") for c in ("runtime", "binder", "desktop", "tests/system")],
    "test": [
        ("runtime", "test"),
        ("binder", "test"),
        ("binder", "build"),
        ("desktop", "test"),
        ("tests/system", "test"),
    ],
    "build": [("runtime", "build"), ("binder", "build"), ("desktop", "build")],
}


def run(*arguments) -> None:
    result = subprocess.run([sys.executable, *map(str, arguments)], check=False)
    if result.returncode:
        sys.exit(result.returncode)


def script(component: str) -> Path:
    folder = ROOT / component
    return (folder / "scripts" if component == "desktop" else folder) / "dev.py"


def package(*runtime_options) -> None:
    """Builds the binder and runtime, hands them to the app, builds the release."""
    run(script("runtime"), "build", *runtime_options)
    run(script("binder"), "build")
    bundle = ROOT / "desktop" / "bundle"
    shutil.rmtree(bundle, ignore_errors=True)
    binder = "mlstudio-binder" + (".exe" if platform.system() == "Windows" else "")
    shutil.copytree(ROOT / "runtime" / "build" / "dist", bundle / "runtime", symlinks=True)
    shutil.copy2(ROOT / "binder" / "build" / binder, bundle / binder)
    run(script("desktop"), "release")


if __name__ == "__main__":
    if sys.argv[1:] in (["package"], ["package", "--without-converter"]):
        package(*sys.argv[2:])
        sys.exit()
    if len(sys.argv) != 2 or sys.argv[1] not in STEPS:
        sys.exit(__doc__)
    if sys.argv[1] == "lint":
        run(ROOT / "scripts" / "check_boundaries.py")
    for component, command in STEPS[sys.argv[1]]:
        run(script(component), command)
