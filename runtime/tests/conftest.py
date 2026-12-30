import pytest

import services  # noqa: F401  (puts the generated bindings on sys.path)

# -- a project whose own Python has what training and loading need -------------


@pytest.fixture(scope="session")
def torch_project():
    """A project folder with its own environment that has torch, torchvision,
    onnx and scikit-learn. Made once and kept in the system's temporary folder,
    so later runs reuse it (the first needs uv and the internet)."""
    import os
    import shutil
    import subprocess
    import tempfile
    from pathlib import Path

    root = Path(tempfile.gettempdir()) / "mlstudio-test-project"
    python = root / ".venv" / "bin" / "python"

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
        uv = os.environ.get("ML_STUDIO_UV") or shutil.which("uv")
        if uv is None:
            pytest.skip("uv is not installed, so no project environment can be made")
        root.mkdir(parents=True, exist_ok=True)
        (root / "pyproject.toml").write_text(
            '[project]\nname = "mlstudio-test-env"\nversion = "0.0.0"\n'
            'requires-python = ">=3.12,<3.13"\n'
            'dependencies = ["torch", "torchvision", "onnx", "scikit-learn", "pillow"]\n\n'
            "[tool.uv]\npackage = false\n"
        )
        done = subprocess.run(
            [uv, "sync", "--no-install-project", "--python", "3.12", "--project", str(root)],
            capture_output=True,
            text=True,
            timeout=1500,
        )
        if done.returncode != 0 or not works():
            pytest.skip(f"the test project environment could not be made: {done.stderr[-300:]}")
    return root
