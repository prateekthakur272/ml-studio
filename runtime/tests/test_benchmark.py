import json

import grpc
import pytest
from pg_support import NCHW, noise_png
from rpc import pb
from test_server import AUTH, stub  # noqa: F401  (fixture)

from services import benchmark


class Clock:
    """A clock that moves only when a run says how long it took."""

    def __init__(self):
        self.now = 0.0

    def __call__(self):
        return self.now


def run_with(durations_ms, **kwargs):
    clock = Clock()
    pending = iter(durations_ms)

    def run_once():
        clock.now += next(pending) / 1000.0
        return {"timings_ms": {"inference": 1.0}}

    return list(benchmark.measure(run_once, clock=clock, **kwargs))


def test_percentiles_interpolate():
    values = [1.0, 2.0, 3.0, 4.0, 5.0]
    assert benchmark.percentile(values, 0.0) == 1.0
    assert benchmark.percentile(values, 0.5) == 3.0
    assert benchmark.percentile(values, 0.9) == pytest.approx(4.6)
    assert benchmark.percentile(values, 1.0) == 5.0
    assert benchmark.percentile([], 0.5) == 0.0


def test_cold_run_is_reported_apart_and_not_counted():
    events = run_with(
        [500.0] + [10.0] * 2 + [10.0, 20.0, 30.0], warmup=2, iterations=3, max_seconds=0
    )
    phases = [e["phase"] for e in events if e["event"] == "progress"]
    assert phases == ["cold", "warmup", "warmup", "measure", "measure", "measure"]
    summary = events[-1]["summary"]
    assert summary["cold_ms"] == pytest.approx(500.0)
    assert summary["iterations"] == 3
    assert summary["latency_ms"]["mean"] == pytest.approx(20.0)
    assert summary["latency_ms"]["min"] == pytest.approx(10.0)
    assert summary["latency_ms"]["max"] == pytest.approx(30.0)
    assert summary["latency_ms"]["p50"] == pytest.approx(20.0)
    assert summary["throughput_per_s"] == pytest.approx(3 / 0.06)
    assert summary["stopped_early"] is False
    assert sum(summary["histogram"]["counts"]) == 3
    assert summary["samples_ms"] == pytest.approx([10.0, 20.0, 30.0])
    assert summary["inference_ms"]["mean"] == 1.0


def test_time_limit_stops_counting_but_keeps_what_was_counted():
    events = run_with([1.0] + [100.0] * 10, warmup=1, iterations=50, max_seconds=0.25)
    # Warmup used one 100 ms run; measuring then ran until 250 ms had passed.
    summary = events[-1]["summary"]
    assert summary["stopped_early"] is True
    assert summary["iterations"] == 3
    assert summary["requested_iterations"] == 50


def test_cancelled_run_summarises_the_counted_runs():
    active = {"on": True}
    clock = Clock()
    count = {"n": 0}

    def run_once():
        count["n"] += 1
        clock.now += 0.01
        if count["n"] == 5:
            active["on"] = False

    events = list(
        benchmark.measure(run_once, 1, 20, 0, is_active=lambda: active["on"], clock=clock)
    )
    summary = events[-1]["summary"]
    assert summary["stopped_early"] is True
    assert summary["iterations"] == 3  # cold, one warmup, then runs 3..5


def test_cancelled_before_anything_counted_ends_without_a_summary():
    events = list(benchmark.measure(lambda: None, 1, 5, 0, is_active=lambda: False, clock=Clock()))
    assert [e["event"] for e in events] == ["progress"]  # the cold run only


def test_limits_and_defaults():
    assert benchmark.clamp(0, 5, 200) == 5
    assert benchmark.clamp(-3, 5, 200) == 5
    assert benchmark.clamp(10**6, 5, 200) == 200
    many = [float(i) for i in range(5000)]
    assert len(benchmark._sample(many)) == benchmark.MAX_SAMPLES


def test_identical_times_make_a_single_bin():
    assert benchmark.histogram([2.0, 2.0, 2.0]) == {"low": 2.0, "high": 2.0, "counts": [3]}


def bench(stub, path, **fields):  # noqa: F811
    request = pb.BenchmarkRequest(path=str(path), **fields)
    return [json.loads(e.event_json) for e in stub.Benchmark(request, metadata=AUTH, timeout=60)]


def test_benchmark_over_grpc_on_a_real_model(stub):  # noqa: F811
    events = bench(
        stub,
        NCHW,
        mode="image",
        options_json=b"{}",
        image=noise_png(),
        warmup=1,
        iterations=4,
    )
    summary = events[-1]["summary"]
    assert events[-1]["event"] == "done"
    assert summary["iterations"] == 4
    assert summary["latency_ms"]["p95"] >= summary["latency_ms"]["p50"] > 0
    assert summary["cold_ms"] > 0
    assert "inference_ms" in summary


def test_benchmark_reports_a_bad_request_as_an_error(stub):  # noqa: F811
    with pytest.raises(grpc.RpcError) as error:
        bench(stub, NCHW, mode="nonsense", options_json=b"{}", iterations=2)
    assert error.value.code() == grpc.StatusCode.INVALID_ARGUMENT


def test_the_summary_names_the_provider_that_really_ran():
    answer = {"provider": "CPUExecutionProvider", "notes": ["CoreML could not start."]}
    events = list(benchmark.measure(lambda: answer, warmup=1, iterations=3, max_seconds=0))
    summary = events[-1]["summary"]
    assert summary["provider"] == "CPUExecutionProvider"
    assert summary["notes"] == ["CoreML could not start."]
