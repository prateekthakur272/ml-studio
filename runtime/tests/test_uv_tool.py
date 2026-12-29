"""Finding and running uv, and saying why it failed."""

import os
import sys

from services import conversion
from services.uv_tool import explain


def test_the_uv_shipped_with_the_app_is_preferred(tmp_path, monkeypatch):
    dist = tmp_path / "dist"
    (dist / "bin").mkdir(parents=True)
    (dist / "uv").mkdir()
    shipped = dist / "uv" / ("uv.exe" if os.name == "nt" else "uv")
    shipped.write_text("")
    monkeypatch.delenv("ML_STUDIO_UV", raising=False)
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(dist / "bin" / "mlstudio-service"))
    assert conversion.bundled_uv() == shipped.resolve()
    assert conversion.find_uv() == str(shipped.resolve())


def test_a_built_app_without_uv_falls_back_to_the_machines(tmp_path, monkeypatch):
    (tmp_path / "dist" / "bin").mkdir(parents=True)
    monkeypatch.delenv("ML_STUDIO_UV", raising=False)
    monkeypatch.setattr(sys, "frozen", True, raising=False)
    monkeypatch.setattr(sys, "executable", str(tmp_path / "dist" / "bin" / "mlstudio-service"))
    assert conversion.bundled_uv() is None
    assert conversion.find_uv() != str(tmp_path / "dist" / "uv" / "uv")


def test_an_override_wins_and_a_missing_one_is_ignored(tmp_path, monkeypatch):
    mine = tmp_path / "my-uv"
    mine.write_text("")
    monkeypatch.setenv("ML_STUDIO_UV", str(mine))
    assert conversion.find_uv() == str(mine)
    monkeypatch.setenv("ML_STUDIO_UV", str(tmp_path / "nothing"))
    assert conversion.find_uv() != str(tmp_path / "nothing")


def test_the_reason_is_taken_from_uvs_output():
    lines = [
        "× No solution found when resolving dependencies:",
        "╰─▶ Because nope-xyz was not found in the package registry",
        "and your project depends on nope-xyz, we can conclude",
        "that your project's requirements are unsatisfiable.",
        "",
        "hint: The resolution failed",
        "help: provide the `--frozen` flag to skip locking and syncing.",
    ]
    reason = explain(lines)
    assert "Because nope-xyz was not found in the package registry" in reason
    assert "--frozen" not in reason
    assert (
        explain(["error: Failed to download `x`", "  Caused by: boom"]) == "Failed to download `x`"
    )
    assert explain([]) == "no output"
