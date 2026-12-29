"""NotebookService: a Python kernel for a notebook.

The host starts one of these processes for each notebook, so this process
holds one kernel. The kernel is a separate process again, started with the
Python the user chose. It is confined by the project's policy
: it may change only the project's folder, read
only what the project allows besides its own Python, and reach the network
only if the project says so. Running a notebook still runs code, which is why
the app asks first.

Kernels talk to this process over Unix sockets in a folder only this user can
enter (loopback TCP on Windows).
"""

import contextlib
import json
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

from mlstudio.runtime.v1 import notebook_pb2 as pb
from mlstudio.runtime.v1 import notebook_pb2_grpc as pb_grpc

from adapters.base.errors import AdapterError
from services.common import abort, adapt, dump
from services.log import log
from services.sandbox import confine, python_roots

STARTUP_SECONDS = 60
MAX_OUTPUT_BYTES = 8 * 1024 * 1024  # per run; beyond it output is dropped
MAX_CODE_BYTES = 4 * 1024 * 1024
ENV_PREFIX = "MLSTUDIO_"
QUIET_ENV = ("PYTHON", "_PYI", "LD_LIBRARY", "DYLD_", "VIRTUAL_ENV", "CONDA_")


def _problem(code: str, message: str) -> AdapterError:
    return AdapterError(code, message)


def check_python(python: str) -> str:
    """The version of a Python that can run a kernel, or AdapterError."""
    if not python or not Path(python).is_absolute() or not Path(python).is_file():
        raise _problem(
            "INVALID_REQUEST",
            "Choose a Python for this notebook, or create an environment for notebooks.",
        )
    try:
        done = subprocess.run(
            [python, "-I", "-c", "import ipykernel, sys; print(sys.version.split()[0])"],
            capture_output=True,
            text=True,
            timeout=30,
            env=_environment({}, with_path=True),
        )
    except (OSError, subprocess.TimeoutExpired) as error:
        raise _problem("INVALID_REQUEST", f"That Python could not be run: {error}") from error
    if done.returncode != 0:
        raise _problem(
            "DEPENDENCY_MISSING",
            "The package ipykernel is not installed in that Python. "
            "Install it there, or create an environment for notebooks.",
        )
    return done.stdout.strip()


def _environment(extra: dict[str, str], with_path: bool = False) -> dict[str, str]:
    env = {
        key: value
        for key, value in os.environ.items()
        if not key.startswith(QUIET_ENV) and key not in ("MLSTUDIO_TOKEN",)
    }
    if not with_path:
        env.update(extra)
    return env


class Policy:
    """How a project confines its code: what it may read, change and reach."""

    def __init__(self, network: bool, readable: list[Path], writable: list[Path]):
        self.network = network
        self.readable = readable
        self.writable = writable

    @property
    def protected(self) -> list[Path]:
        """The app's own files inside a writable project: its configuration (`.mlstudio`) and the
        project's Python environment (`.venv`, changed in the Packages screen, not from a cell).
        Code that could change them could undo the sandbox for the next run."""
        return [folder / name for folder in self.writable for name in (".mlstudio", ".venv")]


MAX_FOLDERS = 64


def parse_policy(text: str, notebook_folder: str) -> Policy:
    """The policy in `sandbox_json`; the notebook's own folder is writable when
    the project names none. Folders are resolved, so links cannot widen them."""
    try:
        found = json.loads(text) if text else {}
    except ValueError as error:
        raise _problem("INVALID_REQUEST", "sandbox_json is not valid JSON.") from error
    if not isinstance(found, dict) or not isinstance(found.get("network", False), bool):
        raise _problem(
            "INVALID_REQUEST", "sandbox_json must be an object with a true/false network."
        )

    def folders(key: str) -> list[Path]:
        listed = found.get(key, [])
        if (
            not isinstance(listed, list)
            or len(listed) > MAX_FOLDERS
            or not all(
                isinstance(f, str) and Path(f).is_absolute() and "\x00" not in f for f in listed
            )
        ):
            raise _problem("INVALID_REQUEST", f"sandbox_json '{key}' must list absolute folders.")
        return [Path(f).resolve() for f in listed if Path(f).exists()]

    writable = folders("writable") or [Path(notebook_folder).resolve()]
    return Policy(bool(found.get("network", False)), folders("readable"), writable)


def kernel_environment(python: str, home: Path, extra: dict[str, str]) -> dict[str, str]:
    """A kernel gets a small environment, not the whole of ours: a user's tokens
    and keys must not reach code that was not written for them. Its home and
    caches are in its own folder, so nothing is written elsewhere."""
    env = {
        "PATH": os.pathsep.join(
            [str(Path(python).parent), "/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        ),
        "LANG": os.environ.get("LANG", "en_US.UTF-8"),
        "HOME": str(home),
        "TMPDIR": str(home),
        "IPYTHONDIR": str(home / "ipython"),
        "JUPYTER_RUNTIME_DIR": str(home / "runtime"),
        "MPLCONFIGDIR": str(home / "matplotlib"),
        "XDG_CACHE_HOME": str(home / "cache"),
        "XDG_CONFIG_HOME": str(home / "config"),
        "XDG_DATA_HOME": str(home / "data"),
        "PYTHONDONTWRITEBYTECODE": "1",
    }
    for name in ("TZ", "SYSTEMROOT", "LC_ALL", "LC_CTYPE"):
        if name in os.environ:
            env[name] = os.environ[name]
    env.update(extra)
    return env


def parse_env(text: str) -> dict[str, str]:
    if not text:
        return {}
    try:
        found = json.loads(text)
    except ValueError as error:
        raise _problem("INVALID_REQUEST", "env_json is not valid JSON.") from error
    if not isinstance(found, dict) or not all(
        isinstance(k, str) and isinstance(v, str) and k.startswith(ENV_PREFIX)
        for k, v in found.items()
    ):
        raise _problem(
            "INVALID_REQUEST", f"env_json must map names starting with {ENV_PREFIX} to text."
        )
    return found


class Kernel:
    """One kernel and the connection to it. Runs one cell at a time."""

    def __init__(self):
        self.manager = None
        self.client = None
        self.python = ""
        self.python_version = ""
        self.working_dir = ""
        self.env: dict[str, str] = {}
        self.sandbox_text = ""
        self.policy_text = ""
        self.state = "none"
        self.problem = ""
        self._folder: str | None = None
        self._lock = threading.Lock()  # one start, stop or run at a time
        self._running = threading.Lock()

    # -- lifecycle --------------------------------------------------------

    def info(self) -> pb.KernelInfo:
        if self.manager is not None and self.state in ("idle", "busy") and not self._alive():
            self.state, self.problem = "dead", "The kernel stopped unexpectedly."
        return pb.KernelInfo(
            state=self.state,
            python=self.python,
            python_version=self.python_version,
            problem=self.problem,
            sandbox=self.sandbox_text,
        )

    def _alive(self) -> bool:
        try:
            return bool(self.manager.is_alive())
        except Exception:
            return False

    def start(
        self, python: str, working_dir: str, env: dict[str, str], policy_text: str = ""
    ) -> None:
        with self._lock:
            if self.manager is not None and self._alive():
                return
            self._teardown()
            version = check_python(python)
            self.python, self.python_version = python, version
            self.working_dir, self.env = working_dir, env
            self.policy_text = policy_text
            policy = parse_policy(policy_text, working_dir)
            self.state, self.problem = "starting", ""
            try:
                self._launch(policy)
            except Exception as error:
                self._teardown()
                self.state = "dead"
                self.problem = f"The kernel did not start: {str(error)[:300]}"
                raise _problem("INTERNAL_ERROR", self.problem) from error
            self.state = "idle"

    def _launch(self, policy: Policy) -> None:
        from jupyter_client.kernelspec import KernelSpec
        from jupyter_client.manager import KernelManager

        windows = sys.platform == "win32"
        # A short, private folder: Unix socket paths are limited to about 100 characters.
        self._folder = str(Path(tempfile.mkdtemp(prefix="mlk")).resolve())
        manager = KernelManager(transport="tcp" if windows else "ipc")
        manager.connection_file = str(Path(self._folder) / "k.json")
        # The spec, not `kernel_cmd`, decides which Python runs: jupyter_client
        # ignores `kernel_cmd` and would use the runtime's own.
        argv = [self.python, "-m", "ipykernel_launcher", "-f", "{connection_file}"]
        cwd = self.working_dir if Path(self.working_dir).is_dir() else None
        folder = Path(self._folder)
        readable = [*python_roots(self.python), *policy.readable, *policy.writable]
        if cwd:
            readable.append(Path(cwd).resolve())
        argv, confined = confine(
            argv,
            folder,
            readable,
            services=True,
            writable=policy.writable,
            network=policy.network,
            local_sockets=True,
            protected=policy.protected,
        )
        if confined:
            self.sandbox_text = "confined, network allowed" if policy.network else "confined"
        else:
            self.sandbox_text = "none: this system cannot confine programs"
            log("warning", "INVALID_REQUEST", "no sandbox here: the kernel runs unconfined")
        manager._kernel_spec = KernelSpec(
            argv=argv,
            display_name="Python",
            language="python",
            env={},
            metadata={},
            interrupt_mode="signal",
        )
        manager.start_kernel(cwd=cwd, env=kernel_environment(self.python, folder, self.env))
        client = manager.client()
        client.start_channels()
        try:
            client.wait_for_ready(timeout=STARTUP_SECONDS)
        except RuntimeError as error:
            client.stop_channels()
            manager.shutdown_kernel(now=True)
            raise RuntimeError("it did not answer in time") from error
        self.manager, self.client = manager, client

    def _teardown(self) -> None:
        if self.client is not None:
            with contextlib.suppress(Exception):
                self.client.stop_channels()
        if self.manager is not None:
            with contextlib.suppress(Exception):
                self.manager.shutdown_kernel(now=True)
        self.manager = self.client = None
        if self._folder:
            shutil.rmtree(self._folder, ignore_errors=True)
            self._folder = None

    def stop(self) -> None:
        with self._lock:
            self._teardown()
            self.state, self.problem = "none", ""

    def restart(self) -> None:
        python, folder, env = self.python, self.working_dir, self.env
        self.stop()
        self.start(python, folder, env)

    def interrupt(self) -> None:
        if self.manager is not None and self._alive():
            with contextlib.suppress(Exception):
                self.manager.interrupt_kernel()

    # -- running code -----------------------------------------------------

    def execute(self, code: str, cancelled: threading.Event):
        """Events (dicts) of one run, ending with a `done`."""
        if self.manager is None or not self._alive():
            self.state, self.problem = "dead", "The kernel is not running."
            yield {"type": "done", "status": "dead", "execution_count": None}
            return
        if not self._running.acquire(blocking=False):
            raise _problem("RESOURCE_EXHAUSTED", "This notebook is already running a cell.")
        try:
            yield from self._run(code, cancelled)
        finally:
            self._running.release()

    def _run(self, code: str, cancelled: threading.Event):
        client = self.client
        message = client.execute(code, store_history=True, allow_stdin=False)
        self.state = "busy"
        sent = 0
        dropped = False
        count = None
        failed = False
        stopped = False  # the user interrupted it
        interrupted = False
        try:
            while True:
                if cancelled.is_set() and not interrupted:
                    interrupted = True
                    self.interrupt()
                try:
                    reply = client.get_iopub_msg(timeout=0.25)
                except queue.Empty:
                    if not self._alive():
                        self.state, self.problem = "dead", "The kernel stopped unexpectedly."
                        yield {"type": "done", "status": "dead", "execution_count": count}
                        return
                    continue
                if reply["parent_header"].get("msg_id") != message:
                    continue
                kind, content = reply["msg_type"], reply["content"]
                if kind == "status":
                    if content.get("execution_state") == "idle":
                        break
                    continue
                event = _event(kind, content)
                if event is None:
                    continue
                if event["type"] == "input":
                    count = content.get("execution_count")
                if event["type"] == "error":
                    failed = True
                    stopped = stopped or event["ename"] == "KeyboardInterrupt"
                sent += len(json.dumps(event))
                if sent > MAX_OUTPUT_BYTES:
                    if not dropped:
                        dropped = True
                        yield {"type": "truncated"}
                    continue
                yield event
        finally:
            if self.state == "busy":
                self.state = "idle"
        status = "aborted" if stopped else "error" if failed else "ok"
        yield {"type": "done", "status": status, "execution_count": count}


def _event(kind: str, content: dict) -> dict | None:
    if kind == "stream":
        return {"type": "stream", "name": content.get("name", "stdout"), "text": content["text"]}
    if kind == "execute_input":
        return {"type": "input", "execution_count": content.get("execution_count")}
    if kind in ("display_data", "update_display_data"):
        event = {"type": "display", "data": content.get("data", {})}
        display_id = (content.get("transient") or {}).get("display_id")
        if display_id:
            event["display_id"] = display_id
        if kind == "update_display_data":
            event["update"] = True
        return event
    if kind == "execute_result":
        return {
            "type": "result",
            "data": content.get("data", {}),
            "execution_count": content.get("execution_count"),
        }
    if kind == "error":
        return {
            "type": "error",
            "ename": content.get("ename", ""),
            "evalue": content.get("evalue", ""),
            "traceback": content.get("traceback", []),
        }
    if kind == "clear_output":
        return {"type": "clear", "wait": bool(content.get("wait"))}
    return None


class Notebook(pb_grpc.NotebookServiceServicer):
    def __init__(self):
        self._kernels: dict[str, Kernel] = {}
        self._lock = threading.Lock()

    def _kernel(self, path: str) -> Kernel:
        if not path or not Path(path).is_absolute():
            raise _problem("INVALID_REQUEST", "path must be the absolute path of the notebook.")
        with self._lock:
            return self._kernels.setdefault(path, Kernel())

    def StartKernel(self, request, context):
        def start() -> pb.KernelInfo:
            kernel = self._kernel(request.path)
            folder = request.working_dir or str(Path(request.path).parent)
            kernel.start(request.python, folder, parse_env(request.env_json), request.sandbox_json)
            return kernel.info()

        return adapt(context, start)

    def Execute(self, request, context):
        stop = threading.Event()
        context.add_callback(stop.set)  # the client gave up: interrupt the cell
        try:
            if len(request.code.encode()) > MAX_CODE_BYTES:
                raise _problem("RESOURCE_EXHAUSTED", "That cell is too large to run.")
            kernel = self._kernel(request.path)
            for event in kernel.execute(request.code, stop):
                if not context.is_active():
                    break
                yield pb.ExecuteEvent(event_json=dump(event))
        except AdapterError as error:
            abort(context, error)

    def Interrupt(self, request, context):
        def interrupt() -> pb.KernelInfo:
            kernel = self._kernel(request.path)
            kernel.interrupt()
            return kernel.info()

        return adapt(context, interrupt)

    def Restart(self, request, context):
        def restart() -> pb.KernelInfo:
            kernel = self._kernel(request.path)
            if kernel.python or request.python:
                kernel.stop()
                folder = request.working_dir or kernel.working_dir
                folder = folder or str(Path(request.path).parent)
                kernel.start(
                    request.python or kernel.python,
                    folder,
                    parse_env(request.env_json) or kernel.env,
                    request.sandbox_json or kernel.policy_text,
                )
            return kernel.info()

        return adapt(context, restart)

    def Stop(self, request, context):
        def stop() -> pb.KernelInfo:
            kernel = self._kernel(request.path)
            kernel.stop()
            return kernel.info()

        return adapt(context, stop)

    def GetKernel(self, request, context):
        return adapt(context, lambda: self._kernel(request.path).info())

    def shutdown(self) -> None:
        with self._lock:
            kernels = list(self._kernels.values())
        for kernel in kernels:
            with contextlib.suppress(Exception):
                kernel.stop()
        log("info", "WORKER_STOPPED", "notebook kernels stopped")
