"""Keras / HDF5 files, built here with h5py to the layouts Keras 2 and 3 write."""

import json
import zipfile

import h5py
import numpy as np
import pytest
from format_fixtures import coded

from adapters import registry
from adapters.keras_format import ADAPTER

CONFIG = {
    "class_name": "Sequential",
    "config": {
        "name": "tiny",
        "layers": [
            {"class_name": "Dense", "config": {"name": "dense"}},
            {"class_name": "Dense", "config": {"name": "dense_1"}},
            {"class_name": "Dropout", "config": {"name": "dropout"}},
        ],
    },
}


def legacy(path):
    """What Keras 2's `model.save("x.h5")` writes."""
    with h5py.File(path, "w") as file:
        file.attrs["model_config"] = json.dumps(CONFIG)
        file.attrs["keras_version"] = "2.15.0"
        file.attrs["backend"] = "tensorflow"
        file.attrs["training_config"] = json.dumps(
            {"optimizer_config": {"class_name": "Adam"}, "loss": "mse"}
        )
        group = file.create_group("model_weights")
        for layer, shape in (("dense", (4, 3)), ("dense_1", (3, 2))):
            inner = group.create_group(layer).create_group(layer)
            inner.create_dataset(
                "kernel:0", data=np.arange(np.prod(shape), dtype="f4").reshape(shape)
            )
            inner.create_dataset("bias:0", data=np.zeros(shape[1], dtype="f4"))
    return str(path)


def keras3(path):
    """What Keras 3's `model.save("x.keras")` writes: a zip."""
    weights = path.parent / "w.h5"
    with h5py.File(weights, "w") as file:
        vars_ = file.create_group("layers/dense/vars")
        vars_.create_dataset("0", data=np.ones((2, 2), dtype="f2"))
        vars_.create_dataset("1", data=np.arange(2, dtype="i4"))
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as archive:
        archive.writestr("config.json", json.dumps(CONFIG))
        archive.writestr("metadata.json", json.dumps({"keras_version": "3.4.1"}))
        archive.write(weights, "model.weights.h5")
    return str(path)


def test_a_keras_2_file_lists_weights_and_layers(tmp_path):
    path = legacy(tmp_path / "m.h5")
    assert ADAPTER.sniff(path)
    info = ADAPTER.inspect(path)
    assert info["format"] == "keras" and info["artifact_kind"] == "weights_only"
    assert info["framework_version"] == "2.15.0" and info["model_name"] == "tiny"
    ir, _ = ADAPTER.convert(path)
    model = ir["model"]
    names = {t["name"]: t for t in model["graphs"][0]["initializers"]}
    assert set(names) == {
        "dense.dense.kernel:0",
        "dense.dense.bias:0",
        "dense_1.dense_1.kernel:0",
        "dense_1.dense_1.bias:0",
    }
    kernel = names["dense.dense.kernel:0"]
    assert kernel["shape"] == [4, 3] and kernel["dtype"] == "float32"
    assert kernel["byte_size"] == 48
    details = model["format_details"]
    assert details["layer_types"] == {"Dense": 2, "Dropout": 1}
    assert details["optimizer"] == "Adam" and details["loss"] == "mse"
    assert [layer["name"] for layer in details["layers"]] == ["dense", "dense_1", "dropout"]


def test_values_and_statistics(tmp_path):
    path = legacy(tmp_path / "m.h5")
    name = "dense.dense.kernel:0"
    assert ADAPTER.read_tensor_slice(path, name, [1, 0], [2, 3])["values"] == [
        3.0, 4.0, 5.0, 6.0, 7.0, 8.0,
    ]  # fmt: skip
    stats = ADAPTER.tensor_stats(path, name)
    assert (stats["min"], stats["max"], stats["mean"]) == (0.0, 11.0, 5.5)
    assert ADAPTER.tensor_stats(path, "dense.dense.bias:0")["max"] == 0.0
    coded(lambda: ADAPTER.read_tensor_slice(path, "nope", [], []), "INVALID_REQUEST")


def test_a_keras_3_zip_is_read_too(tmp_path):
    path = keras3(tmp_path / "m.keras")
    assert registry.detect(path).id == "keras"
    ir, _ = ADAPTER.convert(path)
    found = {t["name"]: t for t in ir["model"]["graphs"][0]["initializers"]}
    assert found["layers.dense.vars.0"]["dtype"] == "float16"
    assert ir["model"]["framework_version"] == "3.4.1"
    assert ADAPTER.read_tensor_slice(path, "layers.dense.vars.1", [], [])["values"] == [0, 1]
    assert ADAPTER.tensor_stats(path, "layers.dense.vars.0")["mean"] == 1.0


def test_content_decides_not_the_extension(tmp_path):
    path = legacy(tmp_path / "weights.bin")
    found = registry.resolve(path)
    assert found.adapter.id == "keras" and "does not match" in found.note


def test_a_zip_that_is_not_keras_is_not_claimed(tmp_path):
    path = tmp_path / "other.keras"
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr("readme.txt", "hello")
    assert not ADAPTER.sniff(str(path))


def test_external_links_are_refused(tmp_path):
    path = tmp_path / "m.h5"
    with h5py.File(path, "w") as file:
        file["x"] = h5py.ExternalLink("/etc/other.h5", "/data")
    coded(lambda: ADAPTER.inspect(str(path)), "ARTIFACT_CORRUPT", "other files")


def test_a_truncated_file_is_a_coded_error(tmp_path):
    good = legacy(tmp_path / "m.h5")
    data = (tmp_path / "m.h5").read_bytes()
    broken = tmp_path / "cut.h5"
    broken.write_bytes(data[: len(data) // 2])
    with pytest.raises(Exception) as error:
        ADAPTER.inspect(str(broken))
    assert getattr(error.value, "code", "") == "ARTIFACT_CORRUPT"
    assert good


def test_damaged_files_are_refused_cleanly(tmp_path):
    from format_fixtures import fuzz

    good = tmp_path / "good.h5"
    legacy(good)
    assert fuzz(ADAPTER, good.read_bytes(), tmp_path, ".h5", rounds=100) > 0
