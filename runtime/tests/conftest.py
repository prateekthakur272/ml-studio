import pytest

import services  # noqa: F401  (puts the generated bindings on sys.path)

# -- a project whose own Python has what training and loading need -------------


@pytest.fixture(scope="session")
def torch_project():
    """A project folder with its own environment that has torch, torchvision,
    onnx and scikit-learn. Made once and kept in the system's temporary folder,
    so later runs reuse it (the first needs uv and the internet)."""
    import json
    import subprocess
    import tempfile
    import time
    from pathlib import Path

    from services import conversion, project_env, tasks

    root = Path(tempfile.gettempdir()) / "mlstudio-test-project"
    python = root / ".mlstudio" / "python" / ".venv" / "bin" / "python"

    def works() -> bool:
        if not python.is_file():
            return False
        done = subprocess.run(
            [str(python), "-I", "-c", "import torch, torchvision, onnx, sklearn, PIL"],
            capture_output=True,
            timeout=120,
        )
        return done.returncode == 0

    if not works():
        if conversion.find_uv() is None:
            pytest.skip("uv is not installed, so no project environment can be made")
        root.mkdir(parents=True, exist_ok=True)
        config = {
            "project": str(root),
            "packages": ["torch", "torchvision", "onnx", "scikit-learn"],
        }
        task = tasks.TaskManager().start("fixture", project_env.SYNC, json.dumps(config).encode())
        deadline = time.monotonic() + 1500
        while task.status not in tasks.TERMINAL and time.monotonic() < deadline:
            time.sleep(0.5)
        if task.status != "completed" or not works():
            pytest.skip(f"the test project environment could not be made: {task.events[-1]}")
    return root
