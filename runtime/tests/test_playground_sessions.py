import os
import threading
from pathlib import Path

import onnx
import pytest
from onnx import TensorProto, helper, numpy_helper
from onnx.external_data_helper import set_external_data
from pg_support import NCHW, UNSAFE, identity_model, snapshot, write_model

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import sessions
from adapters.onnx_runtime.sessions import CPU, SessionCache


class Counting:
    """A session factory that counts creations and can be told to fail."""

    def __init__(self, fail_providers=False):
        self.calls = []
        self.fail_providers = fail_providers

    def __call__(self, path, providers):
        self.calls.append((path.name, tuple(providers)))
        if self.fail_providers and providers != [CPU]:
            raise RuntimeError("provider init failed")
        return sessions._create(path, providers)


def models(tmp_path, count=3):
    return [str(identity_model(tmp_path, name=f"m{i}.onnx")) for i in range(count)]


def test_cache_reuses_sessions(tmp_path):
    factory = Counting()
    cache = SessionCache(factory=factory)
    (path,) = models(tmp_path, 1)
    first = cache.get(path)
    assert cache.get(path) is first
    assert len(factory.calls) == 1 and first.provider == CPU and first.notes == []


def test_cache_key_includes_provider_mtime_and_size(tmp_path):
    factory = Counting()
    cache = SessionCache(capacity=10, factory=factory)
    (path,) = models(tmp_path, 1)
    a = cache.get(path)
    assert cache.get(path, "cpu") is a  # the short name is the same provider
    other = cache.get(path, "CUDAExecutionProvider")  # distinct key, falls back
    assert other is not a
    os.utime(path, ns=(1, 1))
    assert cache.get(path) is not a
    assert len(cache.keys()) == 3


def test_lru_keeps_two_sessions(tmp_path):
    factory = Counting()
    cache = SessionCache(capacity=2, factory=factory)
    a, b, c = models(tmp_path)
    cache.get(a)
    cache.get(b)
    cache.get(a)  # a is now the most recently used
    cache.get(c)  # evicts b
    assert [Path(k[0]).name for k in cache.keys()] == ["m0.onnx", "m2.onnx"]
    cache.get(a)
    assert len(factory.calls) == 3
    cache.get(b)
    assert len(factory.calls) == 4


def test_default_cache_holds_two():
    assert sessions.CACHE._capacity == 2


def test_concurrent_gets_create_once(tmp_path):
    factory = Counting()
    cache = SessionCache(factory=factory)
    (path,) = models(tmp_path, 1)
    results = []
    threads = [threading.Thread(target=lambda: results.append(cache.get(path))) for _ in range(8)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    assert len(factory.calls) == 1 and len({id(r) for r in results}) == 1


def test_unavailable_provider_falls_back_with_note(tmp_path):
    (path,) = models(tmp_path, 1)
    loaded = SessionCache().get(path, "CUDAExecutionProvider")
    assert loaded.provider == CPU
    assert loaded.notes and "CUDAExecutionProvider" in loaded.notes[0] and CPU in loaded.notes[0]


def test_provider_that_fails_to_initialise_falls_back_with_note(tmp_path):
    import onnxruntime as ort

    available = ort.get_available_providers()
    wanted = next((p for p in available if p != CPU), None)
    if wanted is None:
        pytest.skip("no accelerated provider is available here")
    factory = Counting(fail_providers=True)
    (path,) = models(tmp_path, 1)
    loaded = SessionCache(factory=factory).get(path, wanted)
    assert loaded.provider == CPU
    assert "could not be initialised" in loaded.notes[0] and wanted in loaded.notes[0]
    assert [c[1] for c in factory.calls] == [(wanted, CPU), (CPU,)]


def test_short_provider_names():
    assert sessions.normalize_provider("") == CPU
    assert sessions.normalize_provider("CoreML") == "CoreMLExecutionProvider"
    assert sessions.normalize_provider("Something") == "Something"


def test_fixture_with_escaping_external_data_is_refused():
    with pytest.raises(AdapterError) as error:
        SessionCache().get(str(UNSAFE))
    assert error.value.code == "ARTIFACT_CORRUPT"
    assert "outside its folder" in str(error.value)


def external_model(folder, location):
    weight = numpy_helper.from_array(__import__("numpy").zeros(4, "float32"), "w")
    set_external_data(weight, location=location, offset=0, length=16)
    weight.ClearField("raw_data")
    graph = helper.make_graph(
        [helper.make_node("Add", ["x", "w"], ["y"])],
        "g",
        [helper.make_tensor_value_info("x", TensorProto.FLOAT, [4])],
        [helper.make_tensor_value_info("y", TensorProto.FLOAT, [4])],
        [weight],
    )
    return write_model(folder / "m.onnx", graph)


@pytest.mark.parametrize("location", ["../escape.bin", "a/../../escape.bin", "/etc/hosts", ""])
def test_escaping_locations_are_refused_before_any_read(tmp_path, location):
    folder = tmp_path / "sub"
    folder.mkdir()
    (tmp_path / "escape.bin").write_bytes(b"\x00" * 16)
    path = external_model(folder, location)
    factory = Counting()
    with pytest.raises(AdapterError) as error:
        SessionCache(factory=factory).get(str(path))
    assert error.value.code == "ARTIFACT_CORRUPT" and factory.calls == []


def test_symlink_leaving_the_folder_is_refused(tmp_path):
    outside = tmp_path / "outside.bin"
    outside.write_bytes(b"\x00" * 16)
    folder = tmp_path / "sub"
    folder.mkdir()
    os.symlink(outside, folder / "w.bin")
    path = external_model(folder, "w.bin")
    with pytest.raises(AdapterError) as error:
        SessionCache().get(str(path))
    assert error.value.code == "ARTIFACT_CORRUPT"


def test_external_data_inside_the_folder_works(tmp_path):
    import numpy as np

    weights = np.arange(4, dtype="float32")
    graph = helper.make_graph(
        [helper.make_node("Add", ["x", "w"], ["y"])],
        "g",
        [helper.make_tensor_value_info("x", TensorProto.FLOAT, [4])],
        [helper.make_tensor_value_info("y", TensorProto.FLOAT, [4])],
        [numpy_helper.from_array(weights, "w")],
    )
    model = helper.make_model(graph, opset_imports=[helper.make_opsetid("", 17)])
    model.ir_version = 8
    onnx.save_model(
        model,
        tmp_path / "m.onnx",
        save_as_external_data=True,
        all_tensors_to_one_file=True,
        location="weights.bin",
        size_threshold=0,
    )
    loaded = SessionCache().get(str(tmp_path / "m.onnx"))
    out = loaded.session.run(None, {"x": np.ones(4, "float32")})[0]
    assert out.tolist() == [1.0, 2.0, 3.0, 4.0]


def test_opening_models_never_modifies_files(tmp_path):
    import shutil

    from pg_support import PLAYGROUND

    folder = tmp_path / "p"
    shutil.copytree(PLAYGROUND, folder)
    before = snapshot(folder)
    cache = SessionCache()
    for path in folder.rglob("*.onnx"):
        try:
            cache.get(str(path))
        except AdapterError:
            pass
    assert snapshot(folder) == before


def test_session_options_are_defaults():
    loaded = SessionCache().get(str(NCHW))
    options = loaded.session.get_session_options()
    assert not options.enable_profiling
