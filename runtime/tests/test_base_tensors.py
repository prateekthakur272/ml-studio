import math

import numpy as np
import pytest

from adapters.base.errors import AdapterError
from adapters.base.tensors import (
    MAX_SLICE_ELEMENTS,
    accumulate_stats,
    group_of,
    json_value,
    normalize_slice,
    tensor_record,
    values_to_json,
)


def count(lengths):
    return math.prod(lengths)


@pytest.mark.parametrize(
    "shape",
    [
        [],
        [5],
        [10_000],
        [3, 4],
        [100, 100],
        [50, 100, 3],
        [2, 3, 4, 5],
        [1, 1_000_000],
        [0, 4],
        [7, 0],
    ],
)
def test_default_slice_is_bounded_and_starts_at_the_origin(shape):
    starts, lengths = normalize_slice(shape, [], [])
    assert starts == [0] * len(shape)
    assert len(lengths) == len(shape)
    assert all(0 <= n <= d for n, d in zip(lengths, shape, strict=True))
    assert count(lengths) <= MAX_SLICE_ELEMENTS


@pytest.mark.parametrize("shape", [[0, 4], [0, 5000], [3, 0, 9000]])
def test_default_slice_of_an_empty_tensor_selects_nothing(shape):
    lengths = normalize_slice(shape, [], [])[1]
    assert count(lengths) == 0
    assert lengths == [min(d, MAX_SLICE_ELEMENTS) for d in shape]


def test_default_slice_takes_whole_small_tensors_and_many_rows_of_large_ones():
    assert normalize_slice([3, 4], [], [])[1] == [3, 4]
    assert normalize_slice([100, 100], [], [])[1] == [40, 100]
    assert normalize_slice([1, 1_000_000], [], [])[1] == [1, MAX_SLICE_ELEMENTS]


def test_explicit_slice_is_validated():
    assert normalize_slice([10, 10], [2, 3], [4, 5]) == ([2, 3], [4, 5])
    bad = [
        ([10, 10], [0], [1]),  # wrong rank
        ([10, 10], [-1, 0], [1, 1]),
        ([10, 10], [0, 0], [11, 1]),
        ([10, 10], [9, 0], [2, 1]),
        ([100, 100], [0, 0], [100, 100]),  # too many elements
    ]
    for shape, starts, lengths in bad:
        with pytest.raises(AdapterError) as error:
            normalize_slice(shape, starts, lengths)
        assert error.value.code == "INVALID_REQUEST"


def test_json_values_are_safe():
    assert json_value(np.float32("nan")) == "nan"
    assert json_value(float("inf")) == "inf"
    assert json_value(-np.inf) == "-inf"
    assert json_value(np.int64(2**62)) == 2**62
    assert json_value(True) is True
    assert values_to_json(np.array([[1.5, np.nan], [2, 3]])) == [1.5, "nan", 2.0, 3.0]


def test_tensor_record_and_group():
    record = tensor_record("model.layers.0.q.weight", [4, 4], "float32", "F32", 64)
    assert record["group"] == "model.layers.0.q"
    assert record["provenance"] == "declared" and record["byte_size"] == 64
    assert group_of("bias") == ""


def test_stats_are_exact_over_chunks_and_count_non_finite():
    data = np.array([0.0, 1.0, 2.0, 3.0, np.nan, np.inf, -np.inf, 0.0], dtype=np.float32)
    stats = accumulate_stats([data[:3], data[3:]], total_elements=data.size)
    assert stats["exact"] is True
    assert (stats["min"], stats["max"]) == (0.0, 3.0)
    assert stats["mean"] == pytest.approx(1.2)
    assert stats["std"] == pytest.approx(np.std([0, 1, 2, 3, 0]))
    assert (stats["nan_count"], stats["inf_count"], stats["zero_count"]) == (1, 2, 2)


def test_stats_say_when_they_are_not_exact():
    stats = accumulate_stats([np.arange(10)], total_elements=1000)
    assert stats["exact"] is False and stats["sampled_elements"] == 10
    assert accumulate_stats([], total_elements=0)["mean"] is None
    cancelled = accumulate_stats([np.arange(10)], total_elements=10, is_active=lambda: False)
    assert cancelled["exact"] is False


def test_stats_reject_non_numeric_tensors():
    with pytest.raises(AdapterError):
        accumulate_stats([np.array(["a"])], total_elements=1)
