"""Making a file of weights runnable: the request is checked, and (with a Python that has torch)
the script really writes
an ONNX model that runs."""

import os
import subprocess
import threading
from pathlib import Path

import pytest

from services import conversion

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"
PYTHON = os.environ.get("ML_STUDIO_TEST_WEIGHTS_PYTHON")


def config(tmp_path, **more):
    source = tmp_path / "w.pt"
    source.write_bytes(b"x")
    return {
        "source": str(source),
        "output_dir": str(tmp_path / "models"),
        "project": str(tmp_path),
        **more,
    }


def test_a_good_request_is_read_with_its_defaults(tmp_path):
    values = conversion.request_weights(config(tmp_path))
    assert values["architecture"] is None and values["classes"] is None
    assert values["image_size"] == 224 and values["class_names"] is None
    assert conversion.request_weights(config(tmp_path, architecture="auto"))["architecture"] is None
    asked = conversion.request_weights(
        config(
            tmp_path, architecture="resnet18", classes=3, class_names=["a", "b", "c"], image_size=64
        )
    )
    assert (asked["architecture"], asked["classes"], asked["image_size"]) == ("resnet18", 3, 64)


@pytest.mark.parametrize(
    "more",
    [
        {"architecture": "gpt"},
        {"classes": 0},
        {"classes": "3"},
        {"class_names": ["a,b"]},
        {"class_names": []},
        {"image_size": 4},
        {"image_size": "224"},
        {"python": "relative/python"},
        {"source": "relative.pt"},
    ],
)
def test_a_bad_request_is_refused_before_anything_runs(tmp_path, more):
    with pytest.raises(ValueError):
        conversion.request_weights(config(tmp_path, **more))


def test_only_weights_files_are_taken(tmp_path):
    other = tmp_path / "model.onnx"
    other.write_bytes(b"x")
    with pytest.raises(ValueError):
        conversion.request_weights(config(tmp_path, source=str(other)))


def test_a_missing_file_is_said_plainly(tmp_path):
    values = conversion.request_weights(config(tmp_path))
    values["source"].unlink()
    with pytest.raises(conversion.ConversionError, match="not found"):
        conversion.convert_weights(values, threading.Event())


needs_torch = pytest.mark.skipif(
    not PYTHON, reason="set ML_STUDIO_TEST_WEIGHTS_PYTHON (torch, torchvision, onnx)"
)


def run_script(tmp_path, *args):
    return subprocess.run(
        [PYTHON, "-I", str(SCRIPTS / "export.py"), "weights", *args],
        cwd=tmp_path,
        capture_output=True,
        text=True,
        timeout=300,
    )


def make_weights(tmp_path, name, architecture, classes, wrap=None, suffix=".pt"):
    code = (
        "import sys, torch; sys.path.insert(0, sys.argv[1]); import train\n"
        f"m = train.build_model(torch, {architecture!r}, {classes})\n"
        "sd = m.state_dict()\n"
        f"{'sd = ' + wrap if wrap else ''}\n"
        + (
            "from safetensors.torch import save_file; save_file(m.state_dict(), sys.argv[2])\n"
            if suffix == ".safetensors"
            else "torch.save(sd, sys.argv[2])\n"
        )
    )
    target = tmp_path / f"{name}{suffix}"
    done = subprocess.run(
        [PYTHON, "-I", "-c", code, str(SCRIPTS), str(target)], capture_output=True, text=True
    )
    assert done.returncode == 0, done.stderr
    return target


def onnx_runs(path, size, classes):
    import numpy as np
    import onnxruntime as ort

    session = ort.InferenceSession(str(path))
    out = session.run(None, {"images": np.zeros((2, 3, size, size), dtype=np.float32)})[0]
    assert out.shape == (2, classes)


@needs_torch
@pytest.mark.parametrize(
    "architecture,classes,asked",
    [("simple_cnn", 4, None), ("resnet18", 3, None), ("resnet18", 3, "resnet18")],
)
def test_weights_become_a_runnable_model_and_the_architecture_is_found(
    tmp_path, architecture, classes, asked
):
    weights = make_weights(tmp_path, "w", architecture, classes)
    args = ["--input", str(weights), "--size", "32"]
    if asked:
        args += ["--arch", asked]
    done = run_script(tmp_path, *args)
    assert done.returncode == 0, done.stdout + done.stderr
    assert architecture in done.stdout
    onnx_runs(tmp_path / "model.onnx", 32, classes)


@needs_torch
def test_checkpoints_with_a_prefix_or_a_wrapper_and_safetensors_are_read(tmp_path):
    wrapped = make_weights(
        tmp_path,
        "wrapped",
        "simple_cnn",
        2,
        wrap='{"state_dict": {"module." + k: v for k, v in sd.items()}}',
    )
    done = run_script(tmp_path, "--input", str(wrapped), "--size", "32", "--names", "cat,dog")
    assert done.returncode == 0, done.stdout + done.stderr
    import onnx

    meta = {p.key: p.value for p in onnx.load(str(tmp_path / "model.onnx")).metadata_props}
    assert "cat" in meta["names"] and meta["task"] == "classify"
    (tmp_path / "model.onnx").unlink()
    safe = make_weights(tmp_path, "safe", "resnet18", 5, suffix=".safetensors")
    done = run_script(tmp_path, "--input", str(safe), "--size", "32")
    assert done.returncode == 0, done.stdout + done.stderr
    onnx_runs(tmp_path / "model.onnx", 32, 5)


@needs_torch
def test_weights_that_fit_nothing_or_hold_more_than_weights_are_refused(tmp_path):
    other = tmp_path / "odd.pt"
    done = subprocess.run(
        [
            PYTHON,
            "-I",
            "-c",
            "import torch,sys; torch.save({'layer.weight': torch.zeros(2,3)}, sys.argv[1])",
            str(other),
        ],
        capture_output=True,
        text=True,
    )
    assert done.returncode == 0, done.stderr
    refused = run_script(tmp_path, "--input", str(other))
    assert refused.returncode != 0
    assert "do not fit any model" in refused.stdout
    assert not (tmp_path / "model.onnx").exists()
    # A whole pickled object is not read at all: nothing in it runs.
    marker = tmp_path / "ran"
    pickled = tmp_path / "evil.pt"
    done = subprocess.run(
        [
            PYTHON,
            "-I",
            "-c",
            "import torch, sys\n"
            "class E:\n"
            "    def __reduce__(self):\n"
            "        import os\n"
            f"        return (os.system, ('touch {marker}',))\n"
            "torch.save(E(), sys.argv[1])",
            str(pickled),
        ],
        capture_output=True,
        text=True,
    )
    assert done.returncode == 0, done.stderr
    refused = run_script(tmp_path, "--input", str(pickled))
    assert refused.returncode != 0 and not marker.exists()
    # Said in words for a person: no terminal colour codes, and what to do instead.
    assert "\x1b" not in refused.stdout + refused.stderr
    assert "import it as a model file" in refused.stdout
    assert "Weights only load failed" not in refused.stdout
    wrong = make_weights(tmp_path, "w3", "resnet18", 3)
    refused = run_script(tmp_path, "--input", str(wrong), "--arch", "resnet34")
    assert refused.returncode != 0 and "do not fit resnet34" in refused.stdout
    assert run_script(tmp_path, "--input", str(wrong), "--names", "a,b").returncode != 0


@needs_torch
def test_the_task_runs_the_script_on_the_projects_python_and_names_the_new_file(tmp_path):
    weights = make_weights(tmp_path, "pets", "simple_cnn", 3)
    values = conversion.request_weights(
        {
            "source": str(weights),
            "output_dir": str(tmp_path / "models"),
            "project": str(tmp_path),
            "python": PYTHON,
            "image_size": 32,
            "class_names": ["a", "b", "c"],
        }
    )
    made = conversion.convert_weights(values, threading.Event())
    assert made == tmp_path / "models" / "pets.onnx"
    onnx_runs(made, 32, 3)
    # A second time never replaces the first.
    again = conversion.convert_weights(values, threading.Event())
    assert again.name == "pets-1.onnx"
    assert weights.read_bytes()  # the source is untouched
