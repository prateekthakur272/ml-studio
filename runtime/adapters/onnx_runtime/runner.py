"""RunInference: one model run in image, text or tensors mode."""

import time
from pathlib import Path

import numpy as np

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import detection, fills, image, outputs, signature, text
from adapters.onnx_runtime.common import (
    SCHEMA_VERSION,
    ms,
    parse_options,
    top_k_option,
)
from adapters.onnx_runtime.sessions import CACHE, SessionCache

MODES = ("image", "text", "tensors")


def _labels(options: dict, *fallbacks) -> list[str] | None:
    given = options.get("labels")
    if given is not None:
        if not isinstance(given, list) or not all(isinstance(x, str) for x in given):
            raise AdapterError("INVALID_REQUEST", "'labels' must be a list of strings.")
        return given
    for fallback in fallbacks:
        found = fallback()
        if found:
            return found
    return None


def _specs(options: dict, key: str):
    value = options.get(key)
    return {} if value is None else value


def _labels_file(path: str):
    def read():
        found = signature.find_labels_file(Path(path).parent)
        return found[1] if found else None

    return read


def _config_labels(path: str):
    return lambda: signature.config_labels(Path(path).parent)


def execute(session, feed: dict[str, np.ndarray]) -> list[tuple[str, object]]:
    """Runs the session. Model-side failures become coded errors."""
    names = [o.name for o in session.get_outputs()]
    try:
        values = session.run(names, feed)
    except MemoryError as error:
        raise AdapterError("RESOURCE_EXHAUSTED", "Not enough memory to run the model.") from error
    except Exception as error:
        detail = " ".join(str(error).split())[:400]
        raise AdapterError(
            "INVALID_REQUEST", f"The model could not run on this input: {detail}"
        ) from error
    return list(zip(names, values, strict=True))


def run_image(
    loaded,
    options: dict,
    pil_image,
    top_k: int,
    labels: list[str] | None,
    light: bool,
    started: float | None = None,
) -> dict:
    """Image-mode run on a decoded image. `light` drops output statistics (camera)."""
    session = loaded.session
    inputs = loaded.inputs()
    start = time.perf_counter() if started is None else started
    how, model = detection.settings(options), detection.declared(session)
    if model.fixed_input and how.task != "classification":
        options = detection.fixed_options(options)
    chosen = (options.get("normalize") or {}).get("preset", "unit")
    if model.normalises:
        options = detection.own_normalisation(options)
    plan, tensor = image.preprocess(pil_image, options, inputs)
    if model.normalises and chosen != "unit":
        plan.notes.append(detection.OWN_NORMALISATION)
    others = _specs(options, "other_inputs")
    feed = fills.build_feed(
        inputs,
        others,
        {plan.input["name"]: tensor},
        strict=True,
        skip_validation=frozenset({plan.input["name"]}),
    )
    prepared = time.perf_counter()
    results = execute(session, feed)
    ran = time.perf_counter()
    notes = list(loaded.notes) + plan.notes
    result = _assemble(
        loaded, feed, results, top_k, labels, notes, (start, prepared, ran), light, None, options
    )
    size = (plan.width, plan.height)
    boxes = detection.decode(results, how, model, labels, pil_image.size, size, plan.resize)
    if boxes is not None:
        result["predictions"] = [boxes]
    if not light:
        if boxes is not None:
            result["notes"].append("Read as detection.")
        elif how.task == "detection":
            result["notes"].append(
                "The outputs could not be read as boxes. Try another output layout."
            )
    if how.task == "detection" and boxes is None:
        result["predictions"] = []
    return result


def _assemble(
    loaded, feed, results, top_k, labels, notes, marks, light, tokens, options=None
) -> dict:
    start, prepared, ran = marks
    predictions, summaries = [], []
    for name, value in results:
        prediction, extra = outputs.classify(name, value, top_k, labels)
        notes += extra
        if prediction:
            predictions.append(prediction)
        if not light:
            block, extra = outputs.summarize(name, value)
            summaries.append(block)
            notes += extra
    done = time.perf_counter()
    result = {
        "provider": loaded.provider,
        "timings_ms": {
            "preprocess": ms(prepared - start),
            "inference": ms(ran - prepared),
            "postprocess": ms(done - ran),
            "total": ms(done - start),
        },
    }
    if not light:
        result["schema_version"] = SCHEMA_VERSION
        result["inputs"] = outputs.input_summary(feed)
        result["outputs"] = summaries
    result["predictions"] = predictions
    if tokens is not None:
        result["tokens"] = tokens
    if not light:
        result["notes"] = list(dict.fromkeys(notes))
        # Whole outputs, only when asked: they are for comparing two runs.
        if options and options.get("raw_outputs") is True:
            result["raw_outputs"] = outputs.raw_outputs(results)
    return result


def run(
    path: str,
    mode: str,
    options_json,
    image_bytes: bytes = b"",
    provider: str = "",
    cache: SessionCache | None = None,
) -> dict:
    if mode not in MODES:
        raise AdapterError("INVALID_REQUEST", "The mode must be image, text or tensors.")
    options = parse_options(options_json)
    top_k = top_k_option(options)
    loaded = (cache or CACHE).get(path, provider)
    inputs = loaded.inputs()

    if mode == "image":
        start = time.perf_counter()
        pil_image = image.decode(image_bytes)
        labels = _labels(options, _labels_file(path))
        return run_image(loaded, options, pil_image, top_k, labels, False, started=start)

    start = time.perf_counter()
    if mode == "text":
        tokenizer = Path(path).parent / "tokenizer.json"
        feed, tokens, notes = text.build(
            options, inputs, str(tokenizer) if tokenizer.is_file() else None
        )
        feed = fills.build_feed(
            inputs,
            _specs(options, "other_inputs"),
            feed,
            strict=True,
            skip_validation=frozenset(feed),
        )
        labels = _labels(options, _config_labels(path), _labels_file(path))
    else:
        tokens, notes = None, []
        feed = fills.build_feed(inputs, _specs(options, "inputs"))
        labels = _labels(options, _labels_file(path))
    prepared = time.perf_counter()
    results = execute(loaded.session, feed)
    ran = time.perf_counter()
    notes = list(loaded.notes) + notes
    return _assemble(
        loaded, feed, results, top_k, labels, notes, (start, prepared, ran), False, tokens, options
    )
