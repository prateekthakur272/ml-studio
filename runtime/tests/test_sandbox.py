"""The sandbox blocks what a hostile model file would want."""

import subprocess
import sys
import tempfile
from pathlib import Path

import pytest

from services.sandbox import confine

PROBE = """
import pathlib, socket, sys
def attempt(name, action):
    try:
        action()
        print(name, 'allowed')
    except OSError:
        print(name, 'blocked')
attempt('read-home', lambda: pathlib.Path(sys.argv[1]).read_text())
attempt('write-home', lambda: pathlib.Path(sys.argv[1]).write_text('changed'))
attempt('network', lambda: socket.create_connection(('127.0.0.1', int(sys.argv[2])), 2))
attempt('write-work', lambda: pathlib.Path('out').write_text('ok'))
"""


@pytest.mark.skipif(sys.platform == "win32", reason="no sandbox on Windows")
def test_the_child_cannot_reach_files_or_the_network():
    import socket

    with (
        tempfile.TemporaryDirectory() as directory,
        tempfile.NamedTemporaryFile(
            "w", dir=Path.home(), prefix=".mlstudio-sandbox-test-"
        ) as secret,
        socket.socket() as server,
    ):
        secret.write("secret")
        secret.flush()
        server.bind(("127.0.0.1", 0))
        server.listen()
        work = Path(directory).resolve()
        python = Path(sys.executable)
        readable = [Path(sys.base_prefix).resolve(), Path(sys.prefix).resolve()]
        command, confined = confine(
            [str(python), "-I", "-c", PROBE, secret.name, str(server.getsockname()[1])],
            work,
            readable,
        )
        if not confined:
            pytest.skip("bubblewrap is not available here")
        done = subprocess.run(command, cwd=work, capture_output=True, text=True, timeout=60)
        assert done.stdout.split("\n")[:4] == [
            "read-home blocked",
            "write-home blocked" if sys.platform == "darwin" else "write-home allowed",
            "network blocked",
            "write-work allowed",
        ], done.stderr
        assert Path(secret.name).read_text() == "secret"


def test_a_process_already_inside_the_projects_sandbox_passes_it_on_instead_of_wrapping_again(
    tmp_path, monkeypatch
):
    command = ["/bin/echo", "hi"]
    monkeypatch.setenv("MLSTUDIO_CONFINED", "1")
    same, confined = confine(command, tmp_path, [], services=True)
    assert same == command and confined is True
    monkeypatch.delenv("MLSTUDIO_CONFINED")
    wrapped, _ = confine(command, tmp_path, [], services=True)
    assert wrapped != command or not sys.platform == "darwin"
