"""Confines a child process: no network, writes only in its work folder, and
nothing readable under the home folder but what it needs to run.

macOS uses sandbox-exec and Linux bubblewrap. Elsewhere, and where neither
works, the command runs unconfined and the caller is told so.

A project's own code (a notebook's kernel) is confined the same way, with the
project's policy: its folder is writable, and the project may allow network
access and name more folders to read.
"""

import os
import shutil
import subprocess
import sys
from collections.abc import Sequence
from pathlib import Path

# Set by the app in the environment of a service it started inside the project's sandbox.
INHERITED = "MLSTUDIO_CONFINED"

_PROFILE = """(version 1)
(allow default)
(deny appleevent-send)
(deny signal)
(allow signal (target same-sandbox))
(deny file-write*)
(allow file-write* (subpath (param "WORK")) (subpath "/dev")%s)
(deny file-read-data (subpath (param "HOME")) (subpath "/Volumes"))
"""


def _macos(
    command: list[str],
    work: Path,
    readable: list[Path],
    services: bool,
    writable: Sequence[Path],
    network: bool,
    local_sockets: bool,
    protected: Sequence[Path],
) -> list[str]:
    options = ["-D", f"WORK={work}", "-D", f"HOME={Path.home().resolve()}"]
    extra_write = ""
    for number, path in enumerate(writable):
        extra_write += f' (subpath (param "W{number}"))'
        options += ["-D", f"W{number}={path}"]
    profile = _PROFILE % extra_write
    if not network:
        profile += "(deny network*)\n"
        if local_sockets:
            # A program that talks to its parent over Unix sockets, and nothing else.
            profile += "(allow network* (local unix-socket) (remote unix-socket))\n"
    # llama.cpp reaches the GPU, and its CPU path too, through system services.
    profile += "" if services else "(deny mach-lookup)\n"
    profile += '(allow file-read-data (subpath (param "WORK"))'
    for number in range(len(writable)):
        profile += f' (subpath (param "W{number}"))'
    for number, path in enumerate(readable):
        profile += f' (subpath (param "R{number}"))'
        options += ["-D", f"R{number}={path}"]
    profile += ")\n"
    # Last, so that it wins over every allowance above: places inside a
    # writable folder that must still be read-only.
    for number, path in enumerate(protected):
        profile += f'(deny file-write* (subpath (param "P{number}")))\n'
        options += ["-D", f"P{number}={path}"]
    return ["/usr/bin/sandbox-exec", "-p", profile, *options, *command]


def _linux(
    command: list[str],
    work: Path,
    readable: list[Path],
    writable: Sequence[Path],
    network: bool,
    protected: Sequence[Path],
) -> list[str] | None:
    bwrap = shutil.which("bwrap")
    base = [bwrap, "--unshare-all", "--die-with-parent", "--ro-bind", "/", "/"]
    if network:
        base.insert(2, "--share-net")
    # Some distributions forbid unprivileged namespaces; find out before relying on it.
    if bwrap is None or subprocess.run([*base, "true"], capture_output=True).returncode:
        return None
    hidden = ["--dev", "/dev", "--proc", "/proc", "--tmpfs", "/tmp"]
    hidden += ["--tmpfs", str(Path.home().resolve())]
    for path in readable:
        hidden += ["--ro-bind", str(path), str(path)]
    for path in writable:
        hidden += ["--bind", str(path), str(path)]
    for path in protected:
        if path.exists():
            hidden += ["--ro-bind", str(path), str(path)]
    return [*base, *hidden, "--bind", str(work), str(work), "--chdir", str(work), *command]


def confine(
    command: list[str],
    work: Path,
    readable: list[Path],
    services: bool = False,
    *,
    writable: Sequence[Path] = (),
    network: bool = False,
    local_sockets: bool = False,
    protected: Sequence[Path] = (),
) -> tuple[list[str], bool]:
    """`(command to run, whether it is confined)`. Paths must be resolved.

    A process the app started inside the project's sandbox (it says so in `MLSTUDIO_CONFINED`)
    cannot confine its child again (macOS refuses a second sandbox) and does not need to: the
    child inherits the sandbox it runs in, which is the project's. The command comes back
    unchanged and confined.

    `writable` are more folders it may change, besides `work`; `network` lets it
    use the network; `local_sockets` lets it use Unix sockets without the rest
    of the network; `protected` are places inside those folders it still may not
    change."""
    if os.environ.get(INHERITED) == "1":
        return command, True
    if sys.platform == "darwin":
        wrapped = _macos(
            command, work, readable, services, writable, network, local_sockets, protected
        )
        return wrapped, True
    if sys.platform.startswith("linux") and (
        wrapped := _linux(command, work, readable, writable, network, protected)
    ):
        return wrapped, True
    return command, False


def python_roots(python: str) -> list[Path]:
    """The folders a Python needs to be read: its environment, and the
    installation under it (found through the environment's `pyvenv.cfg`)."""
    roots = {Path(python).parent.parent.resolve(), Path(python).resolve().parent.parent}
    config = Path(python).parent.parent / "pyvenv.cfg"
    try:
        for line in config.read_text().splitlines():
            key, _, value = line.partition("=")
            if key.strip() == "home" and value.strip():
                roots.add(Path(value.strip()).resolve().parent)
    except OSError:
        pass
    return sorted(roots)
