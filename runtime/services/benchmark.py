"""Timing a model: the same run repeated, with latency statistics.

`measure` is a generator so a caller can show progress and stop it. It takes the run as a
function, which keeps it independent of the model format and of gRPC.

Events, in order:
  {"event": "progress", "phase": "cold",    "done": 1, "total": 1, "ms": float}
  {"event": "progress", "phase": "warmup",  "done": n, "total": N, "ms": float}
  {"event": "progress", "phase": "measure", "done": n, "total": N, "ms": float}
  {"event": "done", "summary": {...}}

The cold run is the very first one: it includes loading the model, so it is reported on its own
and never counted in the statistics. `ms` is the wall time of one run as the service sees it,
including preparing the input. `inference_ms` in the summary is the model's own time, when the
format reports it (`timings_ms.inference`).
"""

import math
import time
from collections.abc import Callable, Iterator

DEFAULT_WARMUP = 5
DEFAULT_ITERATIONS = 50
MAX_WARMUP = 200
MAX_ITERATIONS = 5000
HISTOGRAM_BINS = 20
# The summary carries every counted run up to this many (for a chart); past it, an even sample.
MAX_SAMPLES = 1000


def percentile(sorted_values: list[float], fraction: float) -> float:
    """Linear interpolation between the closest ranks (numpy's default definition)."""
    if not sorted_values:
        return 0.0
    position = (len(sorted_values) - 1) * fraction
    low = math.floor(position)
    high = math.ceil(position)
    if low == high:
        return sorted_values[low]
    return sorted_values[low] + (sorted_values[high] - sorted_values[low]) * (position - low)


def histogram(values: list[float], bins: int = HISTOGRAM_BINS) -> dict:
    low, high = min(values), max(values)
    if high == low:
        return {"low": low, "high": high, "counts": [len(values)]}
    width = (high - low) / bins
    counts = [0] * bins
    for value in values:
        counts[min(int((value - low) / width), bins - 1)] += 1
    return {"low": low, "high": high, "counts": counts}


def _stats(values: list[float]) -> dict:
    ordered = sorted(values)
    mean = sum(values) / len(values)
    variance = sum((v - mean) ** 2 for v in values) / len(values)
    return {
        "mean": mean,
        "std": math.sqrt(variance),
        "min": ordered[0],
        "max": ordered[-1],
        "p50": percentile(ordered, 0.50),
        "p90": percentile(ordered, 0.90),
        "p95": percentile(ordered, 0.95),
        "p99": percentile(ordered, 0.99),
    }


def _sample(values: list[float]) -> list[float]:
    if len(values) <= MAX_SAMPLES:
        return list(values)
    step = len(values) / MAX_SAMPLES
    return [values[int(i * step)] for i in range(MAX_SAMPLES)]


def clamp(value: int, default: int, ceiling: int) -> int:
    if value <= 0:
        return default
    return min(value, ceiling)


def measure(
    run_once: Callable[[], dict | None],
    warmup: int,
    iterations: int,
    max_seconds: float,
    is_active: Callable[[], bool] = lambda: True,
    clock: Callable[[], float] = time.perf_counter,
) -> Iterator[dict]:
    """Runs [run_once] as the cold start, [warmup] times uncounted, then up to [iterations] counted
    times (fewer when [max_seconds] runs out or [is_active] turns false; what was counted so far is
    still summarised)."""
    warmup = clamp(warmup, DEFAULT_WARMUP, MAX_WARMUP)
    iterations = clamp(iterations, DEFAULT_ITERATIONS, MAX_ITERATIONS)

    def timed() -> tuple[float, dict | None]:
        start = clock()
        result = run_once()
        return (clock() - start) * 1000.0, result

    cold_ms, _ = timed()
    yield {"event": "progress", "phase": "cold", "done": 1, "total": 1, "ms": cold_ms}
    for done in range(1, warmup + 1):
        if not is_active():
            return
        ms, _ = timed()
        yield {"event": "progress", "phase": "warmup", "done": done, "total": warmup, "ms": ms}

    walls: list[float] = []
    inside: list[float] = []
    ran: dict = {}
    began = clock()
    for done in range(1, iterations + 1):
        if not is_active():
            break
        if max_seconds > 0 and clock() - began >= max_seconds and walls:
            break
        ms, result = timed()
        walls.append(ms)
        ran = result or ran
        reported = ((result or {}).get("timings_ms") or {}).get("inference")
        if isinstance(reported, (int, float)):
            inside.append(float(reported))
        yield {"event": "progress", "phase": "measure", "done": done, "total": iterations, "ms": ms}
    elapsed = clock() - began

    if not walls:
        return
    summary = {
        "cold_ms": cold_ms,
        "warmup": warmup,
        "requested_iterations": iterations,
        "iterations": len(walls),
        "stopped_early": len(walls) < iterations,
        "elapsed_s": elapsed,
        "throughput_per_s": len(walls) / elapsed if elapsed > 0 else 0.0,
        "latency_ms": _stats(walls),
        "histogram": histogram(walls),
        "samples_ms": _sample(walls),
    }
    # What really ran: a provider that cannot start falls back to the CPU and says why.
    if ran.get("provider"):
        summary["provider"] = ran["provider"]
        summary["notes"] = list(ran.get("notes") or [])
    if len(inside) == len(walls):
        summary["inference_ms"] = _stats(inside)
    yield {"event": "done", "summary": summary}
