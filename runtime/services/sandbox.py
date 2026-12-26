"""Confines a child process: no network, writes only in its work folder, and
nothing readable under the home folder but what it needs to run.

macOS uses sandbox-exec and Linux bubblewrap. Elsewhere, and where neither
works, the command runs unconfined and the caller is told so.
"""

import shutil
import subprocess
import sys
from pathlib import Path

_PROFILE = """(version 1)
(allow default)
(deny network*)
(deny appleevent-send)
(deny signal)
(allow signal (target same-sandbox))
(deny file-write*)
(allow file-write* (subpath (param "WORK")) (subpath "/dev"))
(deny file-read-data (subpath (param "HOME")) (subpath "/Volumes"))
"""


def _macos(command: list[str], work: Path, readable: list[Path], services: bool) -> list[str]:
    # llama.cpp reaches the GPU, and its CPU path too, through system services.
    profile = _PROFILE + ("" if services else "(deny mach-lookup)\n")
    profile += '(allow file-read-data (subpath (param "WORK"))'
    options = ["-D", f"WORK={work}", "-D", f"HOME={Path.home().resolve()}"]
    for number, path in enumerate(readable):
        profile += f' (subpath (param "R{number}"))'
        options += ["-D", f"R{number}={path}"]
    return ["/usr/bin/sandbox-exec", "-p", profile + ")", *options, *command]


def _linux(command: list[str], work: Path, readable: list[Path]) -> list[str] | None:
    bwrap = shutil.which("bwrap")
    base = [bwrap, "--unshare-all", "--die-with-parent", "--ro-bind", "/", "/"]
    # Some distributions forbid unprivileged namespaces; find out before relying on it.
    if bwrap is None or subprocess.run([*base, "true"], capture_output=True).returncode:
        return None
    hidden = ["--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp"]
    hidden += ["--tmpfs", str(Path.home().resolve())]
    for path in readable:
        hidden += ["--ro-bind", str(path), str(path)]
    return [*base, *hidden, "--bind", str(work), str(work), "--chdir", str(work), *command]


def confine(
    command: list[str], work: Path, readable: list[Path], services: bool = False
) -> tuple[list[str], bool]:
    """`(command to run, whether it is confined)`. Paths must be resolved."""
    if sys.platform == "darwin":
        return _macos(command, work, readable, services), True
    if sys.platform.startswith("linux") and (wrapped := _linux(command, work, readable)):
        return wrapped, True
    return command, False
