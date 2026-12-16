"""RunInference for TFLite. Preprocessing, tokenising, fills and result
summaries are the ONNX playground's; this module adds quantisation.

Quantised inputs:

- An int8 or uint8 image input receives the 0..255 pixels themselves: uint8 as
  they are, int8 shifted by -128 (what zero point -128, scale 1/255 means). If
  the caller asks for `imagenet`, `minus1_1` or `custom` normalisation, the
  normalised floats are quantised with the input's scale and zero point instead.
  (`unit` counts as "no preference": it is the usual default.)
- In tensors mode (and `other_inputs`), `zeros`, `ones` and the random fills mean
  real values and are quantised; `values` and `constant` are quantised when they
  contain a non-integer number and are otherwise taken as raw stored integers.

Quantised outputs are summarised as stored and dequantised for predictions.
"""

import time
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import fills, image, outputs, text
from adapters.onnx_runtime import runner as onnx_runner
from adapters.onnx_runtime.common import (
    MAX_INLINE_VALUES,
    SCHEMA_VERSION,
    invalid,
    parse_options,
    top_k_option,
)
from adapters.tflite_format import signature
from adapters.tflite_format.sessions import CACHE, CPU, InterpreterCache, Loaded

MODES = ("image", "text", "tensors")
_QUANTISED = {"int8", "uint8", "int16"}
_REAL_PRESETS = ("imagenet", "minus1_1", "custom")


def _quantised(meta: dict) -> bool:
    return meta["quantization"] is not None and meta["dtype"] in _QUANTISED


def _scales(meta_or_q, shape) -> tuple:
    q = meta_or_q
    if q.axis is None:
        return q.scale[0], q.zero_point[0]
    if not 0 <= q.axis < len(shape) or shape[q.axis] != len(q.scale):
        raise invalid("A tensor's quantization does not match its shape.")
    along = [len(q.scale) if a == q.axis else 1 for a in range(len(shape))]
    return (
        np.asarray(q.scale, np.float64).reshape(along),
        np.asarray(q.zero_point, np.float64).reshape(along),
    )


def quantise(array: np.ndarray, meta: dict) -> np.ndarray:
    scale, zero = _scales(meta["quantization"], array.shape)
    with np.errstate(divide="ignore", invalid="ignore"):
        scaled = np.rint(array.astype(np.float64) / scale + zero)
    if not np.all(np.isfinite(scaled)):
        raise invalid(f"The values for '{meta['name']}' cannot be quantised.")
    limits = np.iinfo(meta["dtype"])
    return np.clip(scaled, limits.min, limits.max).astype(meta["dtype"])


def dequantise(array: np.ndarray, q) -> np.ndarray:
    scale, zero = _scales(q, array.shape)
    return ((array.astype(np.float64) - zero) * scale).astype(np.float32)


def _has_fraction(value) -> bool:
    """Whether a number or nested list holds a float, looking at a bounded amount."""
    stack, seen = [value], 0
    while stack:
        item = stack.pop()
        seen += 1
        if seen > 2 * MAX_INLINE_VALUES:
            return False  # `fills` refuses it for its size
        if isinstance(item, list):
            stack.extend(item)
        elif isinstance(item, float):
            return True
    return False


def _means_real_values(spec) -> bool:
    if spec is None:
        return True
    if not isinstance(spec, dict):
        return False
    fill = spec.get("fill", "zeros")
    if fill in ("constant", "values"):
        return _has_fraction(spec.get("value" if fill == "constant" else "values"))
    return True


def build_feed(loaded: Loaded, specs, given=None, strict=False) -> tuple[dict, list[str]]:
    """`fills.build_feed`, quantising where an input is quantised and the spec is real."""
    given = dict(given or {})
    if not isinstance(specs, dict):
        raise invalid("'inputs' must be an object keyed by input name.")
    metas, convert = [], []
    for meta in loaded.inputs:
        name = meta["name"]
        absent = strict and name not in specs
        real = (
            _quantised(meta)
            and name not in given
            and not absent
            and _means_real_values(specs.get(name))
        )
        if real:
            convert.append(meta)
        metas.append({**meta, "dtype": "float32"} if real else meta)
    feed = fills.build_feed(metas, specs, given, strict=strict, skip_validation=frozenset(given))
    notes = []
    for meta in convert:
        feed[meta["name"]] = quantise(feed[meta["name"]], meta)
        notes.append(f"'{meta['name']}' was quantised to {meta['dtype']} from real values.")
    return feed, notes


def _image_tensor(loaded: Loaded, options: dict, pil_image) -> tuple[str, np.ndarray, list[str]]:
    by_name = {m["name"]: m for m in loaded.inputs}
    wanted = options.get("input")
    if wanted is None:
        found = signature.image_block(loaded.inputs)
        wanted = found["input"] if found else None
    meta = by_name.get(wanted) if isinstance(wanted, str) else None
    if meta is None:
        # Let the shared planner word the refusal.
        image.plan_for(options, [{**m, "dtype": "other"} for m in loaded.inputs])
        raise invalid("This model has no image-like input.")
    options = {**options, "input": wanted}
    detected = signature.image_layout(meta)
    if not options.get("layout") and detected:
        options["layout"] = detected[0]

    dtype = meta["dtype"]
    normalize = options.get("normalize")
    preset = normalize.get("preset") if isinstance(normalize, dict) else None
    from_floats = dtype in ("int8", "uint8") and preset in _REAL_PRESETS and _quantised(meta)
    fed = dtype
    if from_floats:
        fed = "float32"
    elif dtype == "int8":
        fed = "uint8"
    plan, tensor = image.preprocess(pil_image, options, [{**meta, "dtype": fed}])
    notes = list(plan.notes)
    if from_floats:
        tensor = quantise(tensor, meta)
        notes.append(f"Normalised pixels were quantised to {dtype} with the model's scale.")
    elif dtype == "int8":
        tensor = (tensor.astype(np.int16) - 128).astype(np.int8)
        notes = [n for n in notes if not n.startswith("The model takes uint8")]
        notes.append("The model takes int8, so pixels were fed as 0..255 shifted by -128.")
    return wanted, tensor, notes


def execute(loaded: Loaded, feed: dict) -> list[tuple[str, np.ndarray]]:
    """One invocation. Inputs are resized when the fed shapes differ."""
    interpreter = loaded.interpreter
    with loaded.lock:
        try:
            current = {
                int(d["index"]): [int(x) for x in d["shape"]]
                for d in interpreter.get_input_details()
            }
            resized = loaded.stale
            for meta in loaded.inputs:
                shape = list(feed[meta["name"]].shape)
                if shape != current[meta["index"]]:
                    interpreter.resize_tensor_input(meta["index"], shape)
                    resized = True
            loaded.stale = True
            if resized:
                interpreter.allocate_tensors()
            interpreter.reset_all_variables()
            for meta in loaded.inputs:
                interpreter.set_tensor(meta["index"], feed[meta["name"]])
            interpreter.invoke()
            results = [
                (m["name"], np.asarray(interpreter.get_tensor(m["index"]))) for m in loaded.outputs
            ]
            loaded.stale = False
        except MemoryError as error:
            raise AdapterError(
                "RESOURCE_EXHAUSTED", "Not enough memory to run the model."
            ) from error
        except Exception as error:
            detail = " ".join(str(error).split())[:400]
            raise AdapterError(
                "INVALID_REQUEST", f"The model could not run on this input: {detail}"
            ) from error
    return results


def _for_predictions(loaded: Loaded, results: list) -> tuple[list, list[str]]:
    """Outputs as real numbers. A quantised softmax only sums to 1 approximately,
    so it is renormalised rather than softmaxed a second time."""
    converted, notes = [], []
    for meta, (name, value) in zip(loaded.outputs, results, strict=True):
        if _quantised(meta):
            step = max(meta["quantization"].scale)
            value = dequantise(value, meta["quantization"])
            notes.append(f"'{name}' was dequantised from {meta['dtype']} for predictions.")
            if value.size >= 2 and value.shape[-1] == value.size:
                total = float(value.sum())
                slack = 1e-3 + step * value.size / 2
                if value.min() >= 0 and value.max() <= 1 and abs(total - 1.0) <= min(slack, 0.1):
                    value = value / total
        converted.append((name, value))
    return converted, notes


@dataclass
class _Provider:
    provider: str = CPU


def _result(loaded, feed, results, top_k, labels, notes, marks, light, tokens) -> dict:
    real, extra = _for_predictions(loaded, results)
    notes = notes + extra
    # The shared assembler, in its light form, gives timings and predictions.
    result = onnx_runner._assemble(
        _Provider(), feed, real, top_k, labels, notes, marks, True, tokens
    )
    if light:
        return result
    summaries = []
    for name, value in results:
        block, extra = outputs.summarize(name, value)
        summaries.append(block)
        notes += extra
    result["schema_version"] = SCHEMA_VERSION
    result["inputs"] = outputs.input_summary(feed)
    result["outputs"] = summaries
    result["notes"] = list(dict.fromkeys(notes))
    return result


def _provider_notes(provider: str) -> list[str]:
    if (provider or "").strip().lower() in ("", "cpu", CPU.lower()):
        return []
    return [f"TFLite models run on the CPU here; '{provider[:80]}' was not used."]


def run_image(
    loaded: Loaded,
    options: dict,
    pil_image,
    top_k: int,
    labels,
    light: bool,
    provider: str = "",
    started: float | None = None,
) -> dict:
    start = time.perf_counter() if started is None else started
    name, tensor, notes = _image_tensor(loaded, options, pil_image)
    feed, more = build_feed(
        loaded, onnx_runner._specs(options, "other_inputs"), {name: tensor}, strict=True
    )
    prepared = time.perf_counter()
    results = execute(loaded, feed)
    marks = (start, prepared, time.perf_counter())
    notes = _provider_notes(provider) + notes + more
    return _result(loaded, feed, results, top_k, labels, notes, marks, light, None)


def run(
    path: str,
    mode: str,
    options_json,
    image_bytes: bytes = b"",
    provider: str = "",
    cache: InterpreterCache | None = None,
) -> dict:
    if mode not in MODES:
        raise AdapterError("INVALID_REQUEST", "The mode must be image, text or tensors.")
    options = options_json if isinstance(options_json, dict) else parse_options(options_json)
    top_k = top_k_option(options)
    loaded = (cache or CACHE).get(path)
    start = time.perf_counter()
    if mode == "image":
        pil_image = image.decode(image_bytes)
        labels = onnx_runner._labels(options, onnx_runner._labels_file(path))
        return run_image(loaded, options, pil_image, top_k, labels, False, provider, started=start)

    tokens = None
    if mode == "text":
        tokenizer = Path(path).parent / "tokenizer.json"
        given, tokens, notes = text.build(
            options, loaded.inputs, str(tokenizer) if tokenizer.is_file() else None
        )
        feed, more = build_feed(
            loaded, onnx_runner._specs(options, "other_inputs"), given, strict=True
        )
        labels = onnx_runner._labels(
            options, onnx_runner._config_labels(path), onnx_runner._labels_file(path)
        )
    else:
        notes = []
        feed, more = build_feed(loaded, onnx_runner._specs(options, "inputs"))
        labels = onnx_runner._labels(options, onnx_runner._labels_file(path))
    prepared = time.perf_counter()
    results = execute(loaded, feed)
    marks = (start, prepared, time.perf_counter())
    notes = _provider_notes(provider) + notes + more
    return _result(loaded, feed, results, top_k, labels, notes, marks, False, tokens)
