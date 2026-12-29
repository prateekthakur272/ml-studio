"""A project's own Python environment and packages.

Each project's environment is `<project>/.venv`, defined by a small uv project in
`<project>/.mlstudio/python/` (which holds configuration files only):

    pyproject.toml   the packages the project asked for (its direct dependencies)
    uv.lock          the exact versions, so the environment can be remade
    uv.toml          the project's own uv settings (package sources)

so two projects never share packages, and a project can be opened elsewhere and
given the same environment again with a sync. Python itself is one of uv's
managed builds, kept in a folder of the app's and shared: it is only the
interpreter. Everything runs with the `uv` shipped with the app.

Kernels of the project run on this environment and may not change it: the
`.mlstudio` folder and `.venv` are read-only to them (services/notebook.py).
"""

import json
import os
import re
import subprocess
import sys
import threading
import time
import tomllib
import urllib.error
import urllib.request
from pathlib import Path

from services import conversion, runtime_requirements
from services.log import log
from services.popular_packages import POPULAR
from services.uv_tool import (
    BASE,
    OPTIONAL,
    PYTHON_VERSION,
    SetupError,
    run_uv,
    uv_environment,
)

_MAJOR, _MINOR = PYTHON_VERSION.split(".")
NEXT_MINOR = f"{_MAJOR}.{int(_MINOR) + 1}"

SYNC = "project_env.sync"
ADD = "project_env.add"
REMOVE = "project_env.remove"
LIST = "project_env.list"
SEARCH = "project_env.search"
TYPES = (SYNC, ADD, REMOVE, LIST, SEARCH)

TIMEOUT = 45 * 60.0
MAX_REQUIREMENTS = 50
# Without it a notebook has no kernel, so it cannot be removed.
REQUIRED = ("ipykernel",)

_NAME = r"[A-Za-z0-9](?:[A-Za-z0-9._-]*[A-Za-z0-9])?"
_VERSION = r"[A-Za-z0-9][A-Za-z0-9.*+!_-]*"
_SPEC = rf"(?:===|==|~=|!=|<=|>=|<|>)\s*{_VERSION}"
_REQUIREMENT = re.compile(rf"^{_NAME}(?:\[[A-Za-z0-9._, -]+\])?\s*(?:{_SPEC}(?:\s*,\s*{_SPEC})*)?$")
_PLAIN_NAME = re.compile(rf"^{_NAME}$")

# The block of the project's dependencies that ML Studio owns and rewrites.
_BLOCK = re.compile(r"[ \t]*# >>> ML Studio runtime.*?# <<<[^\n]*\n", re.DOTALL)
_OPENING = re.compile(r"^dependencies\s*=\s*\[[ \t]*\n", re.MULTILINE)
LLAMA = "llama-cpp-python"
LLAMA_INDEXES = {
    "darwin": "https://abetlen.github.io/llama-cpp-python/whl/metal",
    "other": "https://abetlen.github.io/llama-cpp-python/whl/cpu",
}

_locks: dict[str, threading.Lock] = {}
_locks_guard = threading.Lock()


def normalise(name: str) -> str:
    """PEP 503: how package names are compared."""
    return re.sub(r"[-_.]+", "-", name).lower()


def requirement_name(requirement: str) -> str:
    return normalise(re.split(r"[\[<>=!~\s]", requirement, maxsplit=1)[0])


def _requirements(config: dict, key: str, names_only: bool = False) -> list[str]:
    found = config.get(key)
    if (
        not isinstance(found, list)
        or not found
        or len(found) > MAX_REQUIREMENTS
        or not all(isinstance(item, str) for item in found)
    ):
        raise ValueError(f"'{key}' must list 1 to {MAX_REQUIREMENTS} packages.")
    pattern = _PLAIN_NAME if names_only else _REQUIREMENT
    for item in found:
        text = item.strip()
        # A name and a version only: never a link, a path, or an option for uv.
        if len(text) > 200 or not pattern.match(text):
            raise ValueError(
                f"'{item[:60]}' is not a package name"
                + ("" if names_only else " with an optional version, such as pandas>=2")
                + "."
            )
    return [item.strip() for item in found]


def request(task_type: str, config: dict) -> dict:
    """The checked configuration, or ValueError."""
    project = config.get("project")
    if task_type != SEARCH and (not isinstance(project, str) or not Path(project).is_absolute()):
        raise ValueError("'project' must be the absolute path of the project folder.")
    where = config.get("python_dir")
    if where is not None and (not isinstance(where, str) or not Path(where).is_absolute()):
        raise ValueError("'python_dir' must be an absolute path.")
    if task_type == SYNC:
        extra = config.get("packages", [])
        if not isinstance(extra, list) or any(name not in OPTIONAL for name in extra):
            raise ValueError(f"'packages' may only name: {', '.join(OPTIONAL)}.")
    elif task_type == ADD:
        _requirements(config, "requirements")
    elif task_type == REMOVE:
        names = _requirements(config, "names", names_only=True)
        owned = [n for n in names if normalise(n) in runtime_requirements.names()]
        if owned:
            raise ValueError(
                f"{', '.join(owned)} is part of ML Studio's own runtime, which runs on this "
                "environment, and stays."
            )
        if any(normalise(n) in REQUIRED for n in names):
            raise ValueError(f"{', '.join(REQUIRED)} is needed to run notebooks and stays.")
    elif task_type == SEARCH:
        query = config.get("query")
        if not isinstance(query, str) or not 2 <= len(query.strip()) <= 100:
            raise ValueError("'query' must be 2 to 100 characters.")
    return config


class Environment:
    """The files and the paths of one project's environment."""

    def __init__(self, project: str, python_dir: str | None = None):
        self.project = Path(project)
        self.python_dir = python_dir
        self.folder = self.project / ".mlstudio" / "python"
        self.venv = self.project / ".venv"
        self.python = self.venv / ("Scripts/python.exe" if os.name == "nt" else "bin/python")

    @property
    def exists(self) -> bool:
        return self.python.is_file()

    def write_files(self, packages: list[str]) -> None:
        """The project's uv files, if it has none yet. Never overwritten: they
        are the project's, and the user may edit them."""
        self.folder.mkdir(parents=True, exist_ok=True)
        pyproject = self.folder / "pyproject.toml"
        if not pyproject.exists():
            owned = runtime_requirements.names()
            dependencies = ",\n".join(
                f'    "{name}"' for name in packages if requirement_name(name) not in owned
            )
            pyproject.write_text(
                "[project]\n"
                'name = "mlstudio-project-env"\n'
                'version = "0.0.0"\n'
                'description = "The Python environment of this ML Studio project"\n'
                f'requires-python = ">={PYTHON_VERSION},<{NEXT_MINOR}"\n'
                f"dependencies = [\n{dependencies},\n]\n\n"
                "[tool.uv]\n"
                "package = false\n"
            )
        settings = self.folder / "uv.toml"
        if not settings.exists():
            settings.write_text(
                "# This project's uv settings: https://docs.astral.sh/uv/reference/settings/\n"
                "# Change them here or in ML Studio (Python packages > Package sources).\n"
                '# index-url = "https://pypi.org/simple"\n'
                '# extra-index-url = ["https://download.pytorch.org/whl/cpu"]\n'
            )

    def write_runtime_block(self) -> None:
        """Puts ML Studio's own libraries in the project's dependencies, in a
        marked block that is rewritten on every sync; the rest is the project's."""
        pyproject = self.folder / "pyproject.toml"
        text = pyproject.read_text()
        lines = "".join(f'    "{r}",\n' for r in runtime_requirements.requirements())
        block = (
            "    # >>> ML Studio runtime (managed by ML Studio, rewritten when the environment "
            "is set up)\n" + lines + "    # <<< end of ML Studio runtime\n"
        )
        if _BLOCK.search(text):
            updated = _BLOCK.sub(lambda _: block, text, count=1)
        elif found := _OPENING.search(text):
            updated = text[: found.end()] + block + text[found.end() :]
        else:
            raise SetupError(
                "This project's pyproject.toml does not list its dependencies one per line, "
                "so ML Studio cannot add its libraries. Restore the file or delete "
                ".mlstudio/python to start again."
            )
        if updated != text:
            pyproject.write_text(updated)

    def environment(self) -> dict[str, str]:
        env = uv_environment(self.python_dir)
        # This project's settings, not the user's and not another project's.
        env.pop("UV_NO_CONFIG", None)
        env["UV_CONFIG_FILE"] = str(self.folder / "uv.toml")
        env["UV_PROJECT_ENVIRONMENT"] = str(self.venv)
        return env

    def direct(self) -> list[str]:
        """The names of the packages the project asked for."""
        try:
            data = tomllib.loads((self.folder / "pyproject.toml").read_text())
        except (OSError, tomllib.TOMLDecodeError):
            return []
        owned = runtime_requirements.names()
        found = [requirement_name(d) for d in data.get("project", {}).get("dependencies", [])]
        return [name for name in found if name not in owned]


def _lock(project: str) -> threading.Lock:
    with _locks_guard:
        return _locks.setdefault(str(Path(project).resolve()), threading.Lock())


def _uv() -> str:
    found = conversion.find_uv()
    if found is None:
        raise SetupError(
            "uv, the tool that manages Python packages, is missing. Get it from "
            "https://docs.astral.sh/uv/ and try again."
        )
    return found


def _packages(environment: Environment, uv: str) -> list[dict]:
    """What is installed, with the ones the project asked for marked."""
    if not environment.exists:
        return []
    done = subprocess.run(
        [uv, "pip", "list", "--format", "json", "--python", str(environment.python)],
        capture_output=True,
        text=True,
        timeout=120,
        env=environment.environment(),
    )
    if done.returncode != 0:
        raise SetupError(f"The packages could not be listed: {done.stderr.strip()[-200:]}")
    direct = set(environment.direct())
    owned = runtime_requirements.names()
    found = json.loads(done.stdout or "[]")
    return sorted(
        (
            {
                "name": item["name"],
                "version": item["version"],
                "direct": normalise(item["name"]) in direct,
                "locked": normalise(item["name"]) in owned,
            }
            for item in found
        ),
        key=lambda item: (not item["direct"], item["name"].lower()),
    )


def _python_version(environment: Environment) -> str:
    try:
        for line in (environment.venv / "pyvenv.cfg").read_text().splitlines():
            key, _, value = line.partition("=")
            if key.strip() in ("version", "version_info"):
                return value.strip()
    except OSError:
        pass
    return ""


def _report(task, environment: Environment, uv: str) -> None:
    task.result.update(
        {
            "ready": environment.exists,
            "python": str(environment.python) if environment.exists else "",
            "python_version": _python_version(environment),
            "packages": _packages(environment, uv),
        }
    )


def run_change(task_type: str, config: dict, task) -> None:
    """Sync, add or remove: changes the environment, then reports it."""
    environment = Environment(config["project"], config.get("python_dir"))
    lock = _lock(config["project"])
    if not lock.acquire(blocking=False):
        raise SetupError("Another change to this project's packages is still running.")
    try:
        uv = _uv()
        deadline = time.monotonic() + TIMEOUT
        cancelled = task.cancel_requested
        env = environment.environment()
        if task_type == SYNC:
            environment.write_files([*BASE, *config.get("packages", [])])
            environment.write_runtime_block()
            if not environment.exists:
                task.record("log", {"text": f"Getting Python {PYTHON_VERSION}…"})
                run_uv(
                    [uv, "python", "install", PYTHON_VERSION, "--no-bin"],
                    task,
                    cancelled,
                    deadline,
                    env,
                )
            task.progress(0.2)
            task.record("log", {"text": "Setting up the packages…"})
            run_uv(
                [uv, "sync", "--python", PYTHON_VERSION, "--project", str(environment.folder)],
                task,
                cancelled,
                deadline,
                env,
            )
        else:
            if not (environment.folder / "pyproject.toml").is_file():
                raise SetupError("This project has no Python environment yet. Create it first.")
            if task_type == ADD:
                task.record("log", {"text": "Adding " + ", ".join(config["requirements"])})
                command = [uv, "add", "--project", str(environment.folder)]
                command += [r.strip() for r in config["requirements"]]
                if any(requirement_name(r) == LLAMA for r in config["requirements"]):
                    # PyPI has only its source, which needs a compiler: the
                    # project publishes built wheels on its own index.
                    where = "darwin" if sys.platform == "darwin" else "other"
                    command += ["--index", LLAMA_INDEXES[where]]
            else:
                task.record("log", {"text": "Removing " + ", ".join(config["names"])})
                command = [uv, "remove", "--project", str(environment.folder)]
                command += [n.strip() for n in config["names"]]
            run_uv(command, task, cancelled, deadline, env)
        task.progress(0.95)
        _report(task, environment, uv)
        log("info", "PROJECT_ENV", f"{task_type} done", task.task_id)
    finally:
        lock.release()


def run_list(config: dict, task) -> None:
    environment = Environment(config["project"], config.get("python_dir"))
    _report(task, environment, _uv())
    task.result["direct"] = environment.direct()


# -- search --------------------------------------------------------------------


def _lookup(name: str) -> dict | None:
    """One package from PyPI by its exact name, or None."""
    url = f"https://pypi.org/pypi/{urllib.request.quote(name)}/json"
    request = urllib.request.Request(url, headers={"User-Agent": "ML-Studio-package-search"})
    try:
        with urllib.request.urlopen(request, timeout=10) as reply:  # noqa: S310 (fixed https host)
            info = json.load(reply)["info"]
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise
    return {
        "name": info["name"],
        "version": info.get("version", ""),
        "summary": (info.get("summary") or "")[:300],
        "requires_python": info.get("requires_python") or "",
        "source": "pypi",
    }


def search(query: str) -> tuple[list[dict], str]:
    """`(results, note)`: PyPI's package of that exact name, then suggestions
    from the list of popular packages that mention it. PyPI has no search that
    programs may use, so anything else is found by its exact name."""
    text = query.strip().lower()
    found: dict[str, dict] = {}
    note = ""
    guesses = []
    for guess in (text, text.replace(" ", "-"), text.replace("_", "-"), text.replace(" ", "")):
        if guess not in guesses and _PLAIN_NAME.match(guess):
            guesses.append(guess)
    for guess in guesses[:3]:
        try:
            hit = _lookup(guess)
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as error:
            note = f"Could not reach PyPI ({str(getattr(error, 'reason', error))[:80]})."
            break
        if hit is not None:
            found.setdefault(normalise(hit["name"]), hit)
    for name, summary in POPULAR.items():
        if normalise(name) in found:
            continue
        if text in name or text in summary.lower():
            found[normalise(name)] = {
                "name": name,
                "version": "",
                "summary": summary,
                "requires_python": "",
                "source": "popular",
            }
    results = list(found.values())[:12]
    if not results and not note:
        note = "No package with that name. PyPI can be searched here by exact name."
    return results, note
