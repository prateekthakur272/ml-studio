import json

import pytest
from pg_support import MULTI, identity_model

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import runner
from adapters.onnx_runtime.sessions import SessionCache


def run(path, inputs, **extra):
    options = json.dumps({"inputs": inputs, **extra})
    return runner.run(str(path), "tensors", options, cache=SessionCache())


def fails(path, inputs, code="INVALID_REQUEST", **extra):
    with pytest.raises(AdapterError) as error:
        run(path, inputs, **extra)
    assert error.value.code == code
    return str(error.value)


def first(path, spec):
    return run(path, {"x": spec})["outputs"][0]["first_values"]


def test_zeros_is_the_default_for_unmentioned_inputs():
    result = run(MULTI, {})
    assert [i["shape"] for i in result["inputs"]] == [[1, 4], [1]]
    assert result["outputs"][0]["stats"]["max"] == 0.0


def test_fill_modes(tmp_path):
    path = identity_model(tmp_path)
    assert first(path, {"fill": "zeros"}) == [0.0] * 4
    assert first(path, {"fill": "ones"}) == [1.0] * 4
    assert first(path, {"fill": "constant", "value": 0.5}) == [0.5] * 4
    assert first(path, {"fill": "values", "values": [[1, 2, 3, 4]]}) == [1.0, 2.0, 3.0, 4.0]
    uniform = first(path, {"fill": "random_uniform", "shape": [2, 4]})
    assert len(uniform) == 8 and all(0.0 <= v < 1.0 for v in uniform)
    normal = run(path, {"x": {"fill": "random_normal", "shape": [100, 4]}})["outputs"][0]["stats"]
    assert abs(normal["mean"]) < 0.3 and 0.8 < normal["std"] < 1.2


def test_seeds_are_reproducible(tmp_path):
    path = identity_model(tmp_path)
    spec = {"fill": "random_normal", "shape": [1, 4]}
    assert first(path, {**spec, "seed": 3}) == first(path, {**spec, "seed": 3})
    assert first(path, {**spec, "seed": 3}) != first(path, {**spec, "seed": 4})
    assert first(path, spec) == first(path, {**spec, "seed": 0})
    fails(path, {"x": {**spec, "seed": -1}})


def test_symbolic_dims_default_to_one_and_shape_overrides(tmp_path):
    path = identity_model(tmp_path, shape=["batch", "n", 3])
    assert run(path, {"x": {"fill": "ones"}})["inputs"][0]["shape"] == [1, 1, 3]
    result = run(path, {"x": {"fill": "ones", "shape": [2, 5, 3]}})
    assert result["inputs"][0]["shape"] == [2, 5, 3]
    assert result["outputs"][0]["stats"]["mean"] == 1.0
    assert "model fixes" in fails(path, {"x": {"fill": "ones", "shape": [2, 5, 4]}})
    assert "dimensions" in fails(path, {"x": {"fill": "ones", "shape": [2, 5]}})
    fails(path, {"x": {"fill": "ones", "shape": [2, -1, 3]}})
    fails(path, {"x": {"fill": "ones", "shape": "big"}})


def test_unknown_rank_input_defaults_to_a_scalar_like_shape(tmp_path):
    from onnx import TensorProto, helper
    from pg_support import write_model

    graph = helper.make_graph(
        [helper.make_node("Identity", ["x"], ["y"])],
        "g",
        [helper.make_tensor_value_info("x", TensorProto.FLOAT, None)],
        [helper.make_tensor_value_info("y", TensorProto.FLOAT, None)],
    )
    path = write_model(tmp_path / "m.onnx", graph)
    assert run(path, {})["inputs"][0]["shape"] == [1]
    assert run(path, {"x": {"fill": "ones", "shape": [2, 2]}})["inputs"][0]["shape"] == [2, 2]


def test_values_with_integer_and_bool_models(tmp_path):
    ints = identity_model(tmp_path, "int64", ["batch", 3], "i.onnx")
    result = run(ints, {"x": {"fill": "values", "values": [[1, 2, 3]]}})
    assert result["outputs"][0]["dtype"] == "int64"
    assert result["outputs"][0]["first_values"] == [1, 2, 3]
    assert first(ints, {"fill": "ones"}) == [1, 1, 1]
    assert all(v in (0, 1) for v in first(ints, {"fill": "random_uniform"}))
    flags = identity_model(tmp_path, "bool", ["batch", 2], "b.onnx")
    assert first(flags, {"fill": "values", "values": [[True, False]]}) == [True, False]
    half = identity_model(tmp_path, "float16", ["batch", 2], "h.onnx")
    assert first(half, {"fill": "constant", "value": 0.25}) == [0.25, 0.25]
    assert run(half, {"x": {"fill": "ones"}})["inputs"][0]["dtype"] == "float16"


def test_string_models(tmp_path):
    path = identity_model(tmp_path, "string", ["batch", 2], "s.onnx")
    result = run(path, {"x": {"fill": "values", "values": [["a", "b"]]}})
    output = result["outputs"][0]
    assert output["dtype"] == "string" and output["stats"] is None
    assert output["first_values"] == ["a", "b"] and result["predictions"] == []
    assert fails(path, {"x": {"fill": "random_normal"}})


def test_scalar_values_reshape_to_model_rank(tmp_path):
    path = identity_model(tmp_path, shape=["batch", 1])
    assert run(path, {"x": {"fill": "values", "values": 7}})["inputs"][0]["shape"] == [1, 1]


def test_values_can_be_reshaped(tmp_path):
    path = identity_model(tmp_path, shape=["a", "b"])
    spec = {"fill": "values", "values": [1, 2, 3, 4, 5, 6], "shape": [2, 3]}
    assert run(path, {"x": spec})["inputs"][0]["shape"] == [2, 3]
    fails(path, {"x": {**spec, "shape": [4, 4]}})


def test_nan_and_inf_are_reported(tmp_path):
    path = identity_model(tmp_path)
    options = '{"inputs": {"x": {"fill": "values", "values": [[NaN, Infinity, -Infinity, 2]]}}}'
    result = runner.run(str(path), "tensors", options, cache=SessionCache())
    output = result["outputs"][0]
    assert output["first_values"] == ["nan", "inf", "-inf", 2.0]
    assert output["stats"]["nan_count"] == 1 and output["stats"]["inf_count"] == 2
    assert output["stats"]["min"] == output["stats"]["max"] == 2.0
    json.dumps(result, allow_nan=False)


@pytest.mark.parametrize(
    "spec",
    [
        {"fill": "bogus"},
        {"fill": "constant"},
        {"fill": "values"},
        {"fill": "values", "values": [["a"]]},
        {"fill": "constant", "value": "text"},
        "zeros",
    ],
)
def test_bad_fills(tmp_path, spec):
    fails(identity_model(tmp_path), {"x": spec})


def test_unknown_input_names_are_listed(tmp_path):
    message = fails(identity_model(tmp_path), {"nope": {"fill": "ones"}})
    assert "nope" in message and "x" in message
    fails(identity_model(tmp_path), [])


def test_inline_values_limit(tmp_path):
    path = identity_model(tmp_path, shape=["batch", "n"])
    ok = {"fill": "values", "values": [[0] * 1_000_000]}
    assert run(path, {"x": ok})["inputs"][0]["shape"] == [1, 1_000_000]
    too_many = {"fill": "values", "values": [[0] * 1_000_001]}
    fails(path, {"x": too_many}, code="RESOURCE_EXHAUSTED")


def test_fed_tensor_size_limit(tmp_path):
    path = identity_model(tmp_path, shape=["batch", "n"])
    # 70M float32 values is 280 MB: refused before anything is allocated.
    fails(path, {"x": {"fill": "zeros", "shape": [1, 70_000_000]}}, code="RESOURCE_EXHAUSTED")
    result = run(path, {"x": {"fill": "zeros", "shape": [1, 1000]}})
    assert result["outputs"][0]["shape"] == [1, 1000]


def test_multi_input_model_computes(tmp_path):
    inputs = {
        "x": {"fill": "values", "values": [[1, 1, 1, 1]]},
        "idx": {"fill": "values", "values": [2]},
    }
    result = run(MULTI, inputs)
    y, total = result["outputs"]
    assert y["first_values"] == pytest.approx([0.8, 0.9, 1.0, 1.1])
    assert total["first_values"] == pytest.approx([3.8])
    assert result["predictions"][0]["output"] == "y"  # [1, 4] looks like class scores


def test_model_errors_become_invalid_request(tmp_path):
    # idx = 99 is outside the 5-row table: the model itself rejects it.
    message = fails(MULTI, {"idx": {"fill": "values", "values": [99]}})
    assert "could not run" in message
