import json
import shutil

import pytest
from onnx import TensorProto, helper
from pg_support import TEXT, write_model

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import runner
from adapters.onnx_runtime.sessions import SessionCache


def run(path, options, cache=None):
    return runner.run(str(path), "text", json.dumps(options), cache=cache or SessionCache())


def fails(path, options, code="INVALID_REQUEST"):
    with pytest.raises(AdapterError) as error:
        run(path, options)
    assert error.value.code == code
    return str(error.value)


def test_tokenises_and_classifies():
    result = run(TEXT, {"text": "This movie was GREAT"})
    assert result["tokens"] == {
        "ids": [2, 11, 12, 13, 4, 3],
        "tokens": ["[CLS]", "this", "movie", "was", "great", "[SEP]"],
        "truncated": False,
    }
    assert [i["shape"] for i in result["inputs"]] == [[1, 6], [1, 6]]
    assert [i["dtype"] for i in result["inputs"]] == ["int64", "int64"]
    top = result["predictions"][0]["top_k"]
    assert top[0]["label"] == "POS" and top[1]["label"] == "NEG"


def test_sentiment_follows_the_words():
    good = run(TEXT, {"text": "great good love"})["predictions"][0]["top_k"][0]
    bad = run(TEXT, {"text": "terrible bad hate"})["predictions"][0]["top_k"][0]
    assert (good["label"], bad["label"]) == ("POS", "NEG")


def test_unknown_words_use_unk():
    result = run(TEXT, {"text": "zzz"})
    assert result["tokens"]["ids"] == [2, 1, 3] and result["tokens"]["tokens"][1] == "[UNK]"


def test_pair_sets_type_ids_in_tokens():
    result = run(TEXT, {"text": "good", "text_pair": "bad"})
    assert result["tokens"]["ids"] == [2, 5, 3, 14, 3]


def test_padding_modes():
    longest = run(TEXT, {"text": "good film", "padding": "longest"})
    assert longest["inputs"][0]["shape"] == [1, 4]
    none = run(TEXT, {"text": "good film", "padding": "none"})
    assert none["inputs"][0]["shape"] == [1, 4]
    padded = run(TEXT, {"text": "good film", "padding": "max_length", "max_length": 10})
    assert padded["inputs"][0]["shape"] == [1, 10]
    assert padded["tokens"]["ids"] == longest["tokens"]["ids"]  # the block lists real tokens only
    # Padding must not change the prediction: the mask hides it.
    assert padded["outputs"][0]["first_values"] == longest["outputs"][0]["first_values"]
    fails(TEXT, {"text": "x", "padding": "left"})


def test_truncation():
    result = run(TEXT, {"text": "good good good good good", "max_length": 3})
    assert result["inputs"][0]["shape"] == [1, 3]
    assert result["tokens"]["truncated"] is True and len(result["tokens"]["ids"]) == 3
    assert any("cut to 3" in n for n in result["notes"])
    fails(TEXT, {"text": "x", "max_length": 0})


def test_token_ids_bypass_the_tokenizer(tmp_path):
    shutil.copy(TEXT, tmp_path / "m.onnx")  # no tokenizer.json beside it
    result = run(tmp_path / "m.onnx", {"token_ids": [2, 4, 3]})
    assert result["tokens"]["ids"] == [2, 4, 3]
    assert result["tokens"]["tokens"] == ["2", "4", "3"]
    with_tokenizer = run(TEXT, {"token_ids": [2, 4, 3]})
    assert with_tokenizer["tokens"]["tokens"] == ["[CLS]", "great", "[SEP]"]
    assert with_tokenizer["outputs"] == run(TEXT, {"text": "great"})["outputs"]


@pytest.mark.parametrize("ids", [[], "1,2", [1, "a"], [1.5], [True]])
def test_bad_token_ids(ids):
    fails(TEXT, {"token_ids": ids})


def test_missing_tokenizer_is_a_clear_error(tmp_path):
    shutil.copy(TEXT, tmp_path / "m.onnx")
    message = fails(tmp_path / "m.onnx", {"text": "hello"})
    assert "tokenizer.json" in message and "token_ids" in message


def test_explicit_tokenizer_path(tmp_path):
    shutil.copy(TEXT, tmp_path / "m.onnx")
    tokenizer = TEXT.parent / "tokenizer.json"
    result = run(tmp_path / "m.onnx", {"text": "great", "tokenizer_path": str(tokenizer)})
    assert result["tokens"]["ids"] == [2, 4, 3]
    fails(tmp_path / "m.onnx", {"text": "x", "tokenizer_path": str(tmp_path / "nope.json")})
    (tmp_path / "bad.json").write_text("{}")
    fails(tmp_path / "m.onnx", {"text": "x", "tokenizer_path": str(tmp_path / "bad.json")})


def test_text_needs_text_or_ids():
    assert "needs 'text'" in fails(TEXT, {})
    fails(TEXT, {"text": 5})
    fails(TEXT, {"text": "a", "text_pair": 5})


def test_limits():
    huge = "a " * (600 * 1024)
    fails(TEXT, {"text": huge}, code="RESOURCE_EXHAUSTED")
    fails(TEXT, {"token_ids": [1] * 100_001}, code="RESOURCE_EXHAUSTED")
    result = run(
        TEXT, {"token_ids": [4] * 100_000, "max_length": 100_000}
    )  # exactly at the limit is fine
    assert len(result["tokens"]["ids"]) == 1000
    assert any("first 1000 tokens" in n for n in result["notes"])


def test_labels_precedence(tmp_path):
    result = run(TEXT, {"text": "good", "labels": ["N", "P"]})
    assert {e["label"] for e in result["predictions"][0]["top_k"]} == {"N", "P"}
    fails(TEXT, {"text": "good", "labels": [1, 2]})


def test_non_text_model_is_rejected():
    from pg_support import NCHW

    assert "input_ids" in fails(NCHW, {"text": "hi"})


def sequence_model(tmp_path, extra=(), dtype=TensorProto.INT32, with_type_ids=False):
    names = ["input_ids", "attention_mask"] + (["token_type_ids"] if with_type_ids else [])
    inputs = [helper.make_tensor_value_info(n, dtype, ["batch", "sequence"]) for n in names]
    inputs += list(extra)
    nodes = [helper.make_node("Concat", names, ["cat"], axis=0)]
    graph = helper.make_graph(
        nodes, "g", inputs, [helper.make_tensor_value_info("cat", dtype, None)]
    )
    return write_model(tmp_path / "seq.onnx", graph)


def test_int32_inputs_and_token_type_ids(tmp_path):
    path = sequence_model(tmp_path, with_type_ids=True)
    result = run(path, {"token_ids": [7, 8, 9]})
    assert [i["dtype"] for i in result["inputs"]] == ["int32"] * 3
    assert result["outputs"][0]["shape"] == [3, 3]
    assert result["outputs"][0]["first_values"] == [7, 8, 9, 1, 1, 1, 0, 0, 0]


def test_unfillable_inputs_are_named(tmp_path):
    scale = helper.make_tensor_value_info("scale", TensorProto.FLOAT, [1])
    flag = helper.make_tensor_value_info("flag", TensorProto.FLOAT, [1])
    path = sequence_model(tmp_path, extra=(scale, flag))
    message = fails(path, {"token_ids": [1]})
    assert "scale" in message and "flag" in message and "other_inputs" in message


def test_other_inputs_fill_extra_inputs(tmp_path):
    scale = helper.make_tensor_value_info("scale", TensorProto.FLOAT, [1])
    path = sequence_model(tmp_path, extra=(scale,))
    options = {"token_ids": [1, 2], "other_inputs": {"scale": {"fill": "ones"}}}
    result = run(path, options)
    assert {i["name"] for i in result["inputs"]} == {"input_ids", "attention_mask", "scale"}


def test_static_sequence_length_is_enforced(tmp_path):
    inputs = [
        helper.make_tensor_value_info(n, TensorProto.INT64, ["batch", 6])
        for n in ("input_ids", "attention_mask")
    ]
    graph = helper.make_graph(
        [helper.make_node("Concat", ["input_ids", "attention_mask"], ["cat"], axis=0)],
        "g",
        inputs,
        [helper.make_tensor_value_info("cat", TensorProto.INT64, None)],
    )
    path = write_model(tmp_path / "fixed.onnx", graph)
    short = run(path, {"token_ids": [5, 6]})
    assert short["inputs"][0]["shape"] == [1, 6]
    assert short["outputs"][0]["first_values"][:6] == [5, 6, 0, 0, 0, 0]
    assert any("fixes the sequence length" in n for n in short["notes"])
    long = run(path, {"token_ids": list(range(1, 11))})
    assert long["inputs"][0]["shape"] == [1, 6] and long["tokens"]["truncated"] is True
