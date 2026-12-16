"""Tensors mode: builds model inputs from fill instructions.

Fills are `zeros`, `ones`, `random_normal`, `random_uniform`, `constant` and
`values`. Symbolic dimensions default to 1 unless `shape` is given.
"""

import numpy as np

from adapters.base.errors import AdapterError
from adapters.onnx_runtime.common import (
    INTEGER_DTYPES,
    MAX_INLINE_VALUES,
    MAX_TENSOR_BYTES,
    NUMPY_DTYPES,
    as_int,
    invalid,
)

FILLS = ("zeros", "ones", "random_normal", "random_uniform", "constant", "values")
_STRING_ITEM_BYTES = 8


def _numpy_dtype(meta: dict):
    dtype = meta["dtype"]
    if dtype == "string":
        return object
    if dtype in NUMPY_DTYPES:
        return np.dtype(NUMPY_DTYPES[dtype])
    raise invalid(f"Input '{meta['name']}' has type {dtype}, which cannot be filled.")


def resolve_shape(meta: dict, requested) -> list[int]:
    """The concrete shape: the model's static dims, `requested` for the rest, else 1."""
    declared = meta["shape"]
    name = meta["name"]
    if requested is not None:
        if not isinstance(requested, list) or not all(
            isinstance(d, int) and not isinstance(d, bool) and d >= 0 for d in requested
        ):
            raise invalid(f"'shape' for '{name}' must be a list of non-negative integers.")
        if declared is not None:
            if len(requested) != len(declared):
                raise invalid(
                    f"'shape' for '{name}' has {len(requested)} dimensions; "
                    f"the model expects {len(declared)}."
                )
            for given, fixed in zip(requested, declared, strict=True):
                if isinstance(fixed, int) and given != fixed:
                    raise invalid(
                        f"'shape' for '{name}' is {requested}, but the model fixes it to "
                        f"{declared}."
                    )
        return list(requested)
    if declared is None:
        return [1]
    return [d if isinstance(d, int) else 1 for d in declared]


def _check_size(meta: dict, shape: list[int], dtype) -> None:
    count = 1
    for dim in shape:
        count *= dim
    item = _STRING_ITEM_BYTES if dtype is object else np.dtype(dtype).itemsize
    if count * item > MAX_TENSOR_BYTES:
        raise AdapterError(
            "RESOURCE_EXHAUSTED",
            f"Input '{meta['name']}' would be larger than {MAX_TENSOR_BYTES >> 20} MiB.",
        )


def _count_values(values) -> int:
    count, stack = 0, [values]
    while stack:
        item = stack.pop()
        if isinstance(item, list):
            stack.extend(item)
        else:
            count += 1
        if count > MAX_INLINE_VALUES:
            raise AdapterError(
                "RESOURCE_EXHAUSTED",
                f"At most {MAX_INLINE_VALUES:,} values can be given inline.",
            )
    return count


def _random(kind: str, shape: list[int], dtype, seed: int) -> np.ndarray:
    rng = np.random.default_rng(seed)
    if dtype is object:
        raise invalid("Random fills are not available for string inputs.")
    dtype = np.dtype(dtype)
    if dtype == np.bool_:
        return rng.integers(0, 2, size=shape).astype(np.bool_)
    if dtype.name in INTEGER_DTYPES:
        # Small non-negative integers are safe as ids and indices.
        if kind == "random_uniform":
            return rng.integers(0, 2, size=shape).astype(dtype)
        return np.abs(np.rint(rng.standard_normal(shape))).astype(dtype)
    if kind == "random_normal":
        return rng.standard_normal(shape).astype(dtype)
    return rng.random(shape).astype(dtype)


def make_tensor(meta: dict, spec) -> np.ndarray:
    """One input array from a fill spec such as `{"fill": "ones", "shape": [1, 4]}`."""
    name = meta["name"]
    if spec is None:
        spec = {"fill": "zeros"}
    if not isinstance(spec, dict):
        raise invalid(f"The fill for '{name}' must be an object.")
    fill = spec.get("fill", "zeros")
    if fill not in FILLS:
        raise invalid(f"Unknown fill '{fill}' for '{name}'. Use one of: {', '.join(FILLS)}.")
    dtype = _numpy_dtype(meta)
    seed = as_int(spec.get("seed", 0), "seed", 0, 2**32 - 1)
    try:
        if fill == "values":
            if "values" not in spec:
                raise invalid(f"Fill 'values' for '{name}' needs 'values'.")
            _count_values(spec["values"])
            array = np.array(spec["values"], dtype=dtype)
            if array.dtype == object:
                array = np.vectorize(str, otypes=[object])(array) if array.size else array
            if array.ndim == 0 and meta["shape"]:
                array = array.reshape([1] * len(meta["shape"]))
            if spec.get("shape") is not None:
                shape = resolve_shape(meta, spec["shape"])
                _check_size(meta, shape, dtype)
                array = array.reshape(shape)
            else:
                _check_size(meta, list(array.shape), dtype)
            return array
        shape = resolve_shape(meta, spec.get("shape"))
        _check_size(meta, shape, dtype)
        if fill == "zeros":
            return np.full(shape, "", dtype=object) if dtype is object else np.zeros(shape, dtype)
        if fill == "ones":
            return np.full(shape, "1", dtype=object) if dtype is object else np.ones(shape, dtype)
        if fill == "constant":
            if "value" not in spec:
                raise invalid(f"Fill 'constant' for '{name}' needs 'value'.")
            if dtype is object:
                return np.full(shape, str(spec["value"]), dtype=object)
            return np.full(shape, spec["value"], dtype=dtype)
        return _random(fill, shape, dtype, seed)
    except AdapterError:
        raise
    except (ValueError, TypeError, OverflowError) as error:
        raise invalid(f"The values for '{name}' do not fit its type ({meta['dtype']}).") from error


def check_compatible(meta: dict, array: np.ndarray) -> None:
    """Rejects a fed array that contradicts the model's declared shape."""
    declared = meta["shape"]
    if declared is None:
        return
    if array.ndim != len(declared):
        raise invalid(
            f"Input '{meta['name']}' needs {len(declared)} dimensions "
            f"({_fmt(declared)}); got {list(array.shape)}."
        )
    for got, want in zip(array.shape, declared, strict=True):
        if isinstance(want, int) and got != want:
            raise invalid(
                f"Input '{meta['name']}' has shape {list(array.shape)}; the model expects "
                f"{_fmt(declared)}."
            )


def _fmt(shape: list) -> str:
    return "[" + ", ".join("?" if d is None else str(d) for d in shape) + "]"


def build_feed(
    inputs: list[dict],
    specs: dict,
    given: dict[str, np.ndarray] | None = None,
    strict: bool = False,
    skip_validation: frozenset = frozenset(),
) -> dict[str, np.ndarray]:
    """Fills every model input not already in `given`.

    With `strict`, an input without a spec is an error naming it (text and image
    modes); otherwise it is filled with zeros (tensors mode).
    """
    if not isinstance(specs, dict):
        raise invalid("'inputs' must be an object keyed by input name.")
    names = {meta["name"] for meta in inputs}
    unknown = sorted(set(specs) - names)
    if unknown:
        raise invalid(
            f"Unknown input name(s): {', '.join(unknown)}. "
            f"The model has: {', '.join(sorted(names))}."
        )
    feed = dict(given or {})
    missing = []
    for meta in inputs:
        name = meta["name"]
        if name in feed:
            continue
        if strict and name not in specs:
            missing.append(name)
            continue
        feed[name] = make_tensor(meta, specs.get(name))
    if missing:
        raise invalid(
            "These inputs cannot be filled automatically; describe them in 'other_inputs': "
            + ", ".join(missing)
            + "."
        )
    for meta in inputs:
        if meta["name"] not in skip_validation:
            check_compatible(meta, feed[meta["name"]])
    return feed
