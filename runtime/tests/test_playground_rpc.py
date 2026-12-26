import json
import shutil

import grpc
import pytest
from pg_support import (
    DYNAMIC,
    MULTI,
    NCHW,
    NHWC,
    PLAYGROUND,
    TEXT,
    UNSAFE,
    describe_rpc,
    image_bytes,
    noise_png,
    run_rpc,
    snapshot,
)
from rpc import pb
from test_server import AUTH, stub  # noqa: F401  (fixture)

from adapters.onnx_runtime import camera, common, runner
from services import capabilities
from services.common import ERROR_HEADER


def failure(call):
    with pytest.raises(grpc.RpcError) as error:
        call()
    return error.value


def assert_coded(error, status, code):
    assert error.code() == status
    assert (ERROR_HEADER, code) in error.trailing_metadata()


def test_capabilities_advertise_inference(stub):  # noqa: F811
    response = stub.GetCapabilities(pb.CapabilitiesRequest(), metadata=AUTH, timeout=5)
    assert list(response.supported_operations) == [
        "diagnostics.self_test",
        "inference.run",
        "inference.image",
        "inference.text",
        "inference.camera",
        "inference.llm",
    ]


def test_capabilities_follow_installed_packages(monkeypatch):
    from importlib import metadata

    real = metadata.version

    def without(missing):
        def version(name):
            if name in missing:
                raise metadata.PackageNotFoundError(name)
            return real(name)

        return version

    monkeypatch.setattr(metadata, "version", without({"opencv-python-headless"}))
    assert "inference.camera" not in capabilities.operations()
    assert "inference.image" in capabilities.operations()
    monkeypatch.setattr(metadata, "version", without({"tokenizers"}))
    assert "inference.text" not in capabilities.operations()
    monkeypatch.setattr(metadata, "version", without({"pillow", "Pillow"}))
    ops = capabilities.operations()
    assert "inference.image" not in ops and "inference.camera" not in ops
    assert "inference.run" in ops
    monkeypatch.setattr(metadata, "version", without({"onnxruntime"}))
    # A language model does not need onnxruntime.
    assert capabilities.operations() == ["diagnostics.self_test", "inference.llm"]
    monkeypatch.setattr("adapters.llm.available", lambda: False)
    assert capabilities.operations() == ["diagnostics.self_test"]
    assert common.feature_available("run") is False


def test_describe_rpc(stub):  # noqa: F811
    for path, mode in ((NCHW, "image"), (NHWC, "image"), (DYNAMIC, "image"), (TEXT, "text"),
                       (MULTI, "tensors")):  # fmt: skip
        sig = describe_rpc(stub, path)
        assert sig["suggested_mode"] == mode and sig["model"]["path"] == str(path)


def test_image_rpc(stub):  # noqa: F811
    result = run_rpc(stub, NCHW, "image", {"top_k": 2}, noise_png())
    assert result["provider"] == "CPUExecutionProvider"
    assert len(result["predictions"][0]["top_k"]) == 2


def test_text_rpc(stub):  # noqa: F811
    result = run_rpc(stub, TEXT, "text", {"text": "great film"})
    assert result["tokens"]["tokens"] == ["[CLS]", "great", "film", "[SEP]"]
    assert result["predictions"][0]["top_k"][0]["label"] == "POS"


def test_tensors_rpc(stub):  # noqa: F811
    result = run_rpc(stub, MULTI, "tensors", {"inputs": {"x": {"fill": "ones"}}})
    assert [o["name"] for o in result["outputs"]] == ["y", "total"]


def test_empty_options_are_allowed(stub):  # noqa: F811
    request = pb.RunInferenceRequest(path=str(NCHW), mode="image", image=noise_png())
    result = json.loads(stub.RunInference(request, metadata=AUTH, timeout=30).result_json)
    assert result["inputs"][0]["shape"] == [1, 3, 32, 32]


def test_provider_fallback_note_over_rpc(stub):  # noqa: F811
    result = run_rpc(stub, NCHW, "image", {}, noise_png(), provider="CUDAExecutionProvider")
    assert result["provider"] == "CPUExecutionProvider"
    assert any("CUDAExecutionProvider" in n for n in result["notes"])


def test_files_are_never_modified(stub, tmp_path):  # noqa: F811
    folder = tmp_path / "p"
    shutil.copytree(PLAYGROUND, folder)
    before = snapshot(folder)
    originals = snapshot(PLAYGROUND)
    run_rpc(stub, folder / "image_nchw" / "classifier.onnx", "image", {}, noise_png())
    run_rpc(stub, folder / "text_classifier" / "sentiment.onnx", "text", {"text": "good"})
    run_rpc(stub, folder / "tensors_multi" / "gather_mul.onnx", "tensors", {})
    describe_rpc(stub, folder / "image_dynamic" / "dynamic.onnx")
    failure(lambda: describe_rpc(stub, folder / "unsafe_external" / "escape.onnx"))
    assert snapshot(folder) == before
    assert snapshot(PLAYGROUND) == originals
    assert sorted(p.name for p in tmp_path.iterdir()) == ["p"]  # nothing written beside it


# Errors: status and the x-mlstudio-error-code trailer ------------------------


def test_invalid_mode_and_options(stub):  # noqa: F811
    error = failure(lambda: run_rpc(stub, NCHW, "audio", {}, noise_png()))
    assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "INVALID_REQUEST")
    request = pb.RunInferenceRequest(path=str(NCHW), mode="image", options_json=b"{nope")
    error = failure(lambda: stub.RunInference(request, metadata=AUTH, timeout=10))
    assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "INVALID_REQUEST")


@pytest.mark.parametrize("image", [b"", b"not an image", b"\x89PNG\r\n\x1a\ntruncated"])
def test_bad_images_are_invalid_requests(stub, image):  # noqa: F811
    error = failure(lambda: run_rpc(stub, NCHW, "image", {}, image))
    assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "INVALID_REQUEST")


def test_huge_images_are_resource_exhausted(stub):  # noqa: F811
    big_pixels = image_bytes((9000, 9000), color=0, mode="L")
    error = failure(lambda: run_rpc(stub, NCHW, "image", {}, big_pixels))
    assert_coded(error, grpc.StatusCode.RESOURCE_EXHAUSTED, "RESOURCE_EXHAUSTED")
    too_big = b"\x00" * (
        26 * 1024 * 1024
    )  # past the contract's 25 MiB, under the 32 MiB message cap
    error = failure(lambda: run_rpc(stub, NCHW, "image", {}, too_big))
    assert_coded(error, grpc.StatusCode.RESOURCE_EXHAUSTED, "RESOURCE_EXHAUSTED")
    assert "25 MiB" in error.details()


def test_a_25_mib_image_is_accepted_by_the_transport(stub):  # noqa: F811
    # Not decodable, but it must reach the handler (INVALID_REQUEST), not be cut by gRPC.
    error = failure(lambda: run_rpc(stub, NCHW, "image", {}, b"\x00" * (24 * 1024 * 1024)))
    assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "INVALID_REQUEST")


def test_missing_tokenizer_over_rpc(stub, tmp_path):  # noqa: F811
    shutil.copy(TEXT, tmp_path / "m.onnx")
    error = failure(lambda: run_rpc(stub, tmp_path / "m.onnx", "text", {"text": "hi"}))
    assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "INVALID_REQUEST")
    assert "tokenizer" in error.details()


def test_missing_model_and_wrong_format(stub, tmp_path):  # noqa: F811
    error = failure(lambda: describe_rpc(stub, "/nope/missing.onnx"))
    assert_coded(error, grpc.StatusCode.NOT_FOUND, "ARTIFACT_NOT_FOUND")
    (tmp_path / "m.pt").write_bytes(b"x")
    error = failure(lambda: describe_rpc(stub, tmp_path / "m.pt"))
    assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "UNSUPPORTED_FORMAT")
    (tmp_path / "bad.onnx").write_bytes(b"garbage")
    error = failure(lambda: run_rpc(stub, tmp_path / "bad.onnx", "tensors", {}))
    assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "ARTIFACT_CORRUPT")


def test_unsafe_external_data_is_refused_over_rpc(stub):  # noqa: F811
    for call in (
        lambda: describe_rpc(stub, UNSAFE),
        lambda: run_rpc(stub, UNSAFE, "tensors", {}),
    ):
        error = failure(call)
        assert_coded(error, grpc.StatusCode.INVALID_ARGUMENT, "ARTIFACT_CORRUPT")
        assert error.details() == "This model refers to files outside its folder."


def test_missing_dependency_code(stub, monkeypatch):  # noqa: F811
    def boom(*args, **kwargs):
        raise ImportError("No module named 'onnxruntime'")

    monkeypatch.setattr(runner, "run", boom)
    error = failure(lambda: run_rpc(stub, NCHW, "image", {}, noise_png()))
    assert_coded(error, grpc.StatusCode.FAILED_PRECONDITION, "DEPENDENCY_MISSING")
    monkeypatch.undo()
    from adapters.onnx_runtime import text

    monkeypatch.setattr(text, "_TOKENIZERS", {})
    monkeypatch.setitem(__import__("sys").modules, "tokenizers", None)  # import raises ImportError
    error = failure(lambda: run_rpc(stub, TEXT, "text", {"text": "hi"}))
    assert_coded(error, grpc.StatusCode.FAILED_PRECONDITION, "DEPENDENCY_MISSING")


def test_unexpected_failures_do_not_leak_details(stub, monkeypatch):  # noqa: F811
    def boom(*args, **kwargs):
        raise RuntimeError("secret path /Users/someone/model.onnx")

    monkeypatch.setattr(runner, "run", boom)
    error = failure(lambda: run_rpc(stub, NCHW, "image", {}, noise_png()))
    assert_coded(error, grpc.StatusCode.INTERNAL, "INTERNAL_ERROR")
    assert "secret" not in error.details()


def test_memory_errors_are_resource_exhausted(stub, monkeypatch):  # noqa: F811
    def boom(*args, **kwargs):
        raise MemoryError

    monkeypatch.setattr(runner, "run", boom)
    error = failure(lambda: run_rpc(stub, NCHW, "image", {}, noise_png()))
    assert_coded(error, grpc.StatusCode.RESOURCE_EXHAUSTED, "RESOURCE_EXHAUSTED")


def test_list_cameras_rpc_with_missing_package(stub, monkeypatch):  # noqa: F811
    monkeypatch.setattr(camera.OpenCvBackend, "_cv2", staticmethod(lambda: None))
    response = stub.ListCameras(pb.ListCamerasRequest(), metadata=AUTH, timeout=10)
    assert list(response.cameras) == [] and "not installed" in response.problem


def test_stream_without_the_camera_package_is_a_dependency_error(stub, monkeypatch):  # noqa: F811
    monkeypatch.setattr(camera.OpenCvBackend, "_cv2", staticmethod(lambda: None))
    request = pb.StreamCameraRequest(path=str(NCHW), options_json=b"{}")
    error = failure(lambda: list(stub.StreamCamera(request, metadata=AUTH, timeout=10)))
    assert_coded(error, grpc.StatusCode.FAILED_PRECONDITION, "DEPENDENCY_MISSING")
