#!/usr/bin/env python3
"""System tests: setup | format | lint | test. Needs every component set up."""

import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def run(*command):
    executable = shutil.which(command[0]) or command[0]
    print("+", " ".join(command), flush=True)
    subprocess.run([executable, *command[1:]], cwd=HERE, check=True)


COMMANDS = {
    "setup": [("flutter", "pub", "get")],
    "format": [("dart", "format", "test")],
    "lint": [
        ("dart", "format", "--output=none", "--set-exit-if-changed", "test"),
        ("flutter", "analyze"),
    ],
    "test": [("flutter", "test")],
}

if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in COMMANDS:
        sys.exit(__doc__)
    try:
        for command in COMMANDS[sys.argv[1]]:
            run(*command)
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
