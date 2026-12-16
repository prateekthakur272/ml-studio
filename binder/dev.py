#!/usr/bin/env python3
"""Binder developer tasks: setup | format | lint | test | build.

This component needs only this folder (and ../contracts when it starts to
decode messages). It never reads the app or the runtime.
"""

import platform
import shutil
import subprocess
import sys
from pathlib import Path

BINDER = Path(__file__).resolve().parent
NAME = "mlstudio-binder" + (".exe" if platform.system() == "Windows" else "")


def run(*command, **options):
    executable = shutil.which(command[0]) or command[0]
    print("+", " ".join(command), flush=True)
    return subprocess.run([executable, *command[1:]], cwd=BINDER, check=True, **options)


def setup():
    run("go", "mod", "download")


def format_code():
    run("gofmt", "-w", "cmd", "internal")


def lint():
    unformatted = run("gofmt", "-l", "cmd", "internal", capture_output=True, text=True).stdout
    if unformatted.strip():
        sys.exit(f"not formatted:\n{unformatted}")
    run("go", "vet", "./...")


def test():
    run("go", "test", "./...")


def build():
    run("go", "build", "-trimpath", "-o", str(Path("build") / NAME), "./cmd/mlstudio-binder")


COMMANDS = {
    "setup": setup,
    "format": format_code,
    "lint": lint,
    "test": test,
    "build": build,
}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        sys.exit(__doc__)
    try:
        COMMANDS[sys.argv[1]]()
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
