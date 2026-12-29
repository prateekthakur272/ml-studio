import shutil
import sys

import pytest
from format_fixtures import FORMATS, REPO, coded, write

from adapters import registry
from adapters.base.errors import AdapterError
from services import capabilities

SAFE = FORMATS / "safetensors" / "weights.safetensors"


@pytest.fixture(autouse=True)
def fresh_registry():
    registry.reset()
    yield
    registry.reset()


@pytest.mark.parametrize(
    ("path", "format_id"),
    [
        (SAFE, "safetensors"),
        (FORMATS / "gguf" / "tiny.gguf", "gguf"),
        (FORMATS / "numpy" / "matrix.npy", "numpy"),
        (FORMATS / "numpy" / "arrays.npz", "numpy"),
        (REPO / "fixtures" / "onnx" / "tiny_cnn.onnx", "onnx"),
    ],
)
def test_detects_by_extension_and_content(path, format_id):
    found = registry.resolve(str(path))
    assert found.adapter.id == format_id and found.note is None


@pytest.mark.parametrize(
    ("source", "name", "format_id"),
    [
        (SAFE, "a.gguf", "safetensors"),
        (FORMATS / "gguf" / "tiny.gguf", "a.onnx", "gguf"),
        (FORMATS / "numpy" / "matrix.npy", "a.safetensors", "numpy"),
        (FORMATS / "gguf" / "tiny.gguf", "noextension", "gguf"),
    ],
)
def test_content_wins_over_extension(tmp_path, source, name, format_id):
    path = shutil.copy(source, tmp_path / name)
    found = registry.resolve(str(path))
    assert found.adapter.id == format_id and "does not match" in found.note


@pytest.mark.parametrize(
    ("name", "words"),
    [
        ("m.mlmodel", "Core ML"),
        ("m.xml", "OpenVINO"),
        ("m.engine", "TensorRT"),
        ("m.plan", "TensorRT"),
        ("saved_model.pb", "SavedModel"),
    ],
)
def test_refused_by_name(tmp_path, name, words):
    path = write(tmp_path, name, b"content")
    coded(lambda: registry.detect(path), "UNSUPPORTED_FORMAT", words)


@pytest.mark.parametrize("name", ["m.pkl", "m.pickle", "m.joblib"])
def test_pickles_can_be_loaded_in_a_sandbox_after_consent(tmp_path, name):
    path = write(tmp_path, name, b"content")
    coded(
        lambda: registry.detect(path),
        "UNSAFE_FORMAT_REQUIRES_CONSENT",
        "inside a sandbox",
    )


def test_refused_folders_and_content(tmp_path):
    saved = tmp_path / "model"
    saved.mkdir()
    write(saved, "saved_model.pb", b"x")
    coded(lambda: registry.detect(str(saved)), "UNSUPPORTED_FORMAT", "SavedModel")
    package = tmp_path / "m.mlpackage"
    package.mkdir()
    coded(lambda: registry.detect(str(package)), "UNSUPPORTED_FORMAT", "Core ML")
    plain = write(tmp_path, "what.xyz", b"hello world")
    coded(lambda: registry.detect(plain), "UNSUPPORTED_FORMAT", "not a recognised")
    pickled = write(tmp_path, "what.dat", b"\x80\x04}q\x00.")
    coded(lambda: registry.detect(pickled), "UNSAFE_FORMAT_REQUIRES_CONSENT")
    hdf = write(tmp_path, "what.weights", b"\x89HDF\r\n\x1a\n" + bytes(20))
    found = registry.detect(hdf)  # HDF5 magic: the Keras/HDF5 adapter, which then finds it broken
    assert found.id == "keras"
    coded(lambda: found.inspect(hdf), "ARTIFACT_CORRUPT")
    coded(lambda: registry.detect(str(tmp_path / "missing.gguf")), "ARTIFACT_NOT_FOUND")


def test_broken_file_with_a_known_extension_explains(tmp_path):
    path = write(tmp_path, "broken.gguf", b"nothing like gguf at all")
    coded(lambda: registry.detect(path).inspect(path), "ARTIFACT_CORRUPT")


def test_adapters_are_imported_only_when_needed():
    for module in registry.MODULES.values():
        sys.modules.pop(module, None)
    registry.detect(str(SAFE))
    assert "adapters.safetensors_format" in sys.modules
    assert "adapters.gguf_format" not in sys.modules


def test_a_module_that_fails_to_import_is_skipped_and_logged_once(monkeypatch, capsys):
    monkeypatch.setitem(registry.MODULES, "gguf", "adapters.does_not_exist")
    formats = registry.available_formats()
    assert "gguf" not in formats and "safetensors" in formats
    registry.available_formats()
    assert capsys.readouterr().err.count("format gguf is unavailable") == 1
    assert registry.detect(str(SAFE)).id == "safetensors"
    coded(lambda: registry.adapter_for("gguf"), "DEPENDENCY_MISSING")
    gguf = str(FORMATS / "gguf" / "tiny.gguf")
    coded(lambda: registry.detect(gguf), "DEPENDENCY_MISSING")


def test_an_unavailable_adapter_is_listed_as_such(monkeypatch):
    adapter = registry.adapter_for("gguf")
    monkeypatch.setattr(adapter, "available", lambda: (False, "a package is missing"))
    assert "gguf" not in capabilities.supported_formats()
    assert "format.gguf.unavailable" in capabilities.operations()
    coded(
        lambda: registry.detect(str(FORMATS / "gguf" / "tiny.gguf")),
        "DEPENDENCY_MISSING",
        "a package is missing",
    )


def test_runner_for(tmp_path):
    assert registry.runner_for(str(REPO / "fixtures" / "onnx" / "tiny_cnn.onnx")).id == "onnx"
    coded(
        lambda: registry.runner_for(str(SAFE)),
        "UNSUPPORTED_FORMAT",
        "SafeTensors files cannot be run here yet",
    )


def test_unknown_format_id():
    coded(lambda: registry.adapter_for("nope"), "UNSUPPORTED_FORMAT")


def test_no_operation_modifies_a_file():
    paths = [p for p in FORMATS.glob("*/*") if p.parent.name in ("safetensors", "numpy", "gguf")]
    before = {p: (p.read_bytes(), p.stat().st_mtime_ns) for p in paths}
    for path in paths:
        try:
            adapter = registry.detect(str(path))
            adapter.inspect(str(path))
            ir, _ = adapter.convert(str(path))
            for tensor in ir["model"]["graphs"][0]["initializers"]:
                adapter.read_tensor_slice(str(path), tensor["name"], [], [])
                adapter.tensor_stats(str(path), tensor["name"])
        except AdapterError:
            pass
    assert before == {p: (p.read_bytes(), p.stat().st_mtime_ns) for p in paths}
