"""What a task needs is answered by the runtime, over gRPC; the tasks use the same answer."""

from pathlib import Path

import grpc
import pytest
from rpc import pb, pb_grpc

from adapters import datasets
from services import conversion, evaluation_run, pickle_loader, requirements, training
from services.common import TOKEN_HEADER
from services.server import create_server
from services.tasks import TASK_TYPES, TaskError, requirements_of

TOKEN = "t" * 40
AUTH = ((TOKEN_HEADER, TOKEN),)


def test_the_task_types_written_in_requirements_are_the_ones_the_services_run():
    assert requirements.CONVERT == conversion.TASK_TYPE
    assert requirements.WEIGHTS == conversion.WEIGHTS_TASK_TYPE
    assert requirements.LOAD == pickle_loader.TASK_TYPE
    assert requirements.TRAIN == training.TASK_TYPE
    assert requirements.EVALUATE == evaluation_run.TASK_TYPE
    for task_type in (
        requirements.CONVERT,
        requirements.WEIGHTS,
        requirements.LOAD,
        requirements.TRAIN,
        requirements.EVALUATE,
    ):
        assert task_type in TASK_TYPES


def test_a_task_of_the_apps_own_needs_nothing_on_the_projects_python():
    assert requirements.packages("packages.search", {}) == []
    assert requirements.packages("diagnostics.self_test", {}) == []


def test_the_answer_is_in_package_names_not_module_names():
    assert "pillow" in requirements.packages(requirements.TRAIN, {})
    assert "PIL" not in requirements.packages(requirements.TRAIN, {})


def test_weights_and_loads_depend_on_the_file_and_the_architecture():
    weights = lambda config: requirements.packages(requirements.WEIGHTS, config)  # noqa: E731
    assert weights({"source": "/w/a.pt"}) == ["onnx", "torch", "torchvision"]
    assert weights({"source": "/w/a.pt", "architecture": "simple_cnn"}) == ["onnx", "torch"]
    assert "safetensors" in weights({"source": "/w/a.SAFETENSORS", "architecture": "resnet18"})
    assert requirements.packages(requirements.LOAD, {"source": "/m.pkl"}) == ["numpy"]
    assert requirements.packages(requirements.LOAD, {"source": "/m.pt"}) == ["numpy", "torch"]


def test_the_check_before_a_task_names_the_same_modules(monkeypatch):
    """`project_interpreter` gets `requirements.modules`, so what is missing is named."""
    seen = {}

    def fake(project, needs, script="export.py", python=None):
        seen["needs"] = needs
        raise conversion.ConversionError("stop here")

    monkeypatch.setattr(conversion, "project_interpreter", fake)
    values = {"source": Path(__file__), "architecture": None, "project": "/p", "python": None}
    with pytest.raises(conversion.ConversionError):
        conversion.convert_weights(values, None)
    assert seen["needs"] == requirements.modules(
        requirements.WEIGHTS, {"source": str(Path(__file__)), "architecture": None}
    )


def test_asking_for_a_task_that_does_not_exist_or_with_a_bad_configuration():
    assert requirements_of(requirements.CONVERT, b"{}") == ["onnx", "torch"]
    with pytest.raises(TaskError):
        requirements_of("nope", b"{}")
    with pytest.raises(TaskError):
        requirements_of(requirements.CONVERT, b"[1]")


def test_the_rpc_is_served():
    server, tasks, port = create_server("127.0.0.1:0", TOKEN)
    server.start()
    try:
        with grpc.insecure_channel(f"127.0.0.1:{port}") as channel:
            stub = pb_grpc.RuntimeServiceStub(channel)
            answer = stub.GetTaskRequirements(
                pb.TaskRequirementsRequest(
                    spec=pb.TaskSpec(load_model=pb.LoadModel(source="/m.ckpt"))
                ),
                metadata=AUTH,
                timeout=5,
            )
            assert list(answer.packages) == ["numpy", "torch"]
            with pytest.raises(grpc.RpcError) as error:
                stub.GetTaskRequirements(pb.TaskRequirementsRequest(), metadata=AUTH, timeout=5)
            assert error.value.code() == grpc.StatusCode.INVALID_ARGUMENT
    finally:
        tasks.cancel_all()
        server.stop(grace=None)


def test_an_evaluation_also_needs_what_its_kind_of_dataset_imports(tmp_path):
    for part in ("images", "labels"):
        (tmp_path / part).mkdir()
    (tmp_path / "images" / "a.jpg").write_bytes(b"")
    (tmp_path / "labels" / "a.txt").write_text("0 0.5 0.5 0.2 0.2\n")
    config = {"dataset": str(tmp_path)}
    needs = requirements.packages(requirements.EVALUATE, config)
    assert "pycocotools" in needs and "pyyaml" not in needs
    (tmp_path / "data.yaml").write_text("names: [thing]\n")
    datasets.open_dataset(str(tmp_path), {}, refresh=True)
    assert "pyyaml" in requirements.packages(requirements.EVALUATE, config)


def test_a_dataset_that_cannot_be_read_adds_nothing():
    needs = requirements.packages(requirements.EVALUATE, {"dataset": "/nowhere"})
    assert needs == requirements.packages(requirements.EVALUATE, {})
