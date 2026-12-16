import json

import numpy as np
import pytest

from adapters.onnx_runtime import outputs


def summary(value, name="y"):
    block, notes = outputs.summarize(name, value)
    json.dumps(block, allow_nan=False)
    return block, notes


def test_exact_statistics():
    block, notes = summary(np.array([[1.0, 2.0, 3.0, 4.0]], np.float32))
    assert block["shape"] == [1, 4] and block["dtype"] == "float32"
    assert block["stats"] == {
        "min": 1.0,
        "max": 4.0,
        "mean": 2.5,
        "std": pytest.approx(np.std([1, 2, 3, 4])),
        "nan_count": 0,
        "inf_count": 0,
        "exact": True,
    }
    assert block["first_values"] == [1.0, 2.0, 3.0, 4.0] and block["values_truncated"] is False
    assert notes == []


def test_chunked_statistics_match_numpy():
    data = np.random.default_rng(0).standard_normal((3, 700_000)).astype(np.float32)
    block, _ = summary(data)
    expected = data.astype(np.float64)
    assert block["stats"]["mean"] == pytest.approx(expected.mean(), abs=1e-9)
    assert block["stats"]["std"] == pytest.approx(expected.std(), rel=1e-9)
    assert block["stats"]["min"] == float(expected.min())


def test_first_values_are_capped_and_flagged():
    block, _ = summary(np.arange(100, dtype=np.int64))
    assert len(block["first_values"]) == 32 and block["values_truncated"] is True
    assert block["first_values"][:3] == [0, 1, 2] and block["dtype"] == "int64"


def test_nan_and_inf_counts_and_encoding():
    block, _ = summary(np.array([np.nan, np.inf, -np.inf, 1.0, 3.0], np.float32))
    assert block["first_values"][:3] == ["nan", "inf", "-inf"]
    stats = block["stats"]
    assert (stats["nan_count"], stats["inf_count"]) == (1, 2)
    assert (stats["min"], stats["max"], stats["mean"]) == (1.0, 3.0, 2.0)


def test_all_non_finite_has_null_stats():
    block, _ = summary(np.array([np.nan, np.nan], np.float32))
    assert block["stats"]["min"] is None and block["stats"]["nan_count"] == 2


def test_statistics_over_the_limit_are_flagged(monkeypatch):
    monkeypatch.setattr(outputs, "STATS_LIMIT", 10)
    block, notes = summary(np.arange(20, dtype=np.float32))
    assert block["stats"]["exact"] is False and block["stats"]["max"] == 9.0
    assert notes and "first 10 of 20" in notes[0]


def test_bool_int_and_half_outputs():
    block, _ = summary(np.array([True, False]))
    assert block["dtype"] == "bool" and block["first_values"] == [True, False]
    assert block["stats"]["max"] == 1.0
    block, _ = summary(np.array([0.1], np.float16))
    assert block["dtype"] == "float16" and block["first_values"] == [0.099976]


def test_empty_tensor():
    block, _ = summary(np.zeros((0, 3), np.float32))
    assert block["shape"] == [0, 3] and block["first_values"] == []
    assert block["stats"]["min"] is None


def test_string_sequence_and_map_outputs_do_not_crash():
    block, _ = summary(np.array(["a", "b"], dtype=object))
    assert block["dtype"] == "string" and block["stats"] is None
    assert block["first_values"] == ["a", "b"]
    long, _ = summary(np.array(["x" * 1000], dtype=object))
    assert len(long["first_values"][0]) < 250
    seq, _ = summary([{0: 0.5, 1: 0.5}, {0: 1.0}])
    assert seq["dtype"] == "sequence" and seq["shape"] == [2] and seq["stats"] is None
    assert seq["first_values"][0].startswith("{")
    mapped, _ = summary({"a": 1, "b": 2})
    assert mapped["dtype"] == "map" and mapped["first_values"] == ["a: 1", "b: 2"]
    scalar, _ = summary(3)
    assert scalar["first_values"] == ["3"]
    odd, _ = summary(np.array([b"raw"], dtype="S3"))
    assert odd["dtype"] == "string"


def classify(values, top_k=5, labels=None):
    return outputs.classify("y", np.array(values, np.float32), top_k, labels)


def test_logits_are_softmaxed():
    prediction, notes = classify([[2.0, 1.0, 0.0]])
    assert prediction["softmax_applied"] is True and notes
    scores = [e["score"] for e in prediction["top_k"]]
    assert sum(scores) == pytest.approx(1.0) and [e["index"] for e in prediction["top_k"]] == [
        0,
        1,
        2,
    ]


def test_probabilities_are_left_alone():
    prediction, notes = classify([0.7, 0.2, 0.1])
    assert prediction["softmax_applied"] is False and notes == []
    assert prediction["top_k"][0]["score"] == pytest.approx(0.7)


def test_top_k_and_labels():
    prediction, _ = classify([0.1, 0.5, 0.4], top_k=2, labels=["a", "b"])
    assert [(e["index"], e.get("label")) for e in prediction["top_k"]] == [(1, "b"), (2, None)]
    prediction, _ = classify([1, 2], top_k=50)
    assert len(prediction["top_k"]) == 2


@pytest.mark.parametrize(
    "value",
    [np.zeros((1, 2, 3), np.float32), np.zeros((2, 3), np.float32), np.zeros((1,), np.float32)],
)
def test_non_score_shapes_have_no_prediction(value):
    assert outputs.classify("y", value, 5, None)[0] is None


def test_integer_and_non_array_outputs_have_no_prediction():
    assert outputs.classify("y", np.array([1, 2, 3]), 5, None)[0] is None
    assert outputs.classify("y", [1.0, 2.0], 5, None)[0] is None


def test_non_finite_scores_make_no_prediction():
    prediction, notes = classify([np.nan, 1.0])
    assert prediction is None and "non-finite" in notes[0]


def test_large_class_count_is_fast_and_correct():
    scores = np.zeros(1_000_000, np.float32)
    scores[123_456] = 5.0
    prediction, _ = outputs.classify("y", scores, 3, None)
    assert prediction["top_k"][0]["index"] == 123_456
