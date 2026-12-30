#!/usr/bin/env python3
"""Makes what an ML Studio app carries beside its own code, for the platform it runs on.

    python3 scripts/mlstudio_pack.py build --out <folder> [--bridge] [--force]

`<folder>` gets `python/` (the app's own Python with the services' libraries), `runtime/` (the services and the
scripts), `uv/`, with `--bridge` also `lib/` (the host library the Flutter app loads), and `bundle.json`, which says
what it was made from. The Python (the slow part, about two minutes) is made again only when `runtime/uv.lock` or the
platform changes; the runtime's code, `uv` and the host library are brought up to date on every run.
It only writes inside `<folder>`, and refuses a folder that is not empty and not one of its own.

Needs `uv` on PATH (or ML_STUDIO_UV) and, with `--bridge`, a Rust toolchain. Runs on any Python 3.8+. One build is
for one operating system and architecture: it cannot be copied to another.
"""

import argparse
import hashlib
import json
import platform
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
import runtime_tasks

FORMAT = 1
LIBRARY = {"Darwin": "libmlstudio_bridge.dylib", "Windows": "mlstudio_bridge.dll"}.get(
    platform.system(), "libmlstudio_bridge.so"
)


def python_fingerprint():
    """What the Python part is made from: the lock file and the platform. Editing the runtime's own code is not in it."""
    digest = hashlib.sha256()
    digest.update(f"{FORMAT}|{platform.system()}|{platform.machine()}".encode())
    for name in ("uv.lock", "pyproject.toml"):
        digest.update((ROOT / "runtime" / name).read_bytes())
    return digest.hexdigest()


def parts(bridge):
    return ["python", "runtime", "uv"] + (["lib"] if bridge else [])


def build_bridge(out):
    manifest = ROOT / "crates" / "studio-bridge" / "Cargo.toml"
    print("+ cargo build --release (the host library)", flush=True)
    subprocess.run(["cargo", "build", "--release", "--manifest-path", str(manifest)], check=True)
    built = ROOT / "crates" / "studio-bridge" / "target" / "release" / LIBRARY
    if not built.is_file():
        sys.exit(f"the host library was not built: {built}")
    (out / "lib").mkdir(exist_ok=True)
    shutil.copy2(built, out / "lib" / LIBRARY)


def build(out, bridge, force):
    """Makes what is missing or out of date and nothing else: the Python (slow, ~2 minutes) only when `uv.lock` or the
    platform changed; the runtime's code, `uv` and the host library (all quick) every time, so an edit to any of them is in
    the next build."""
    out = out.resolve()
    if out.exists() and any(out.iterdir()) and not (out / "bundle.json").is_file():
        sys.exit(f"{out} is not empty and was not made by this tool: pick another folder")
    want = python_fingerprint()
    try:
        made = json.loads((out / "bundle.json").read_text())
    except (OSError, ValueError):
        made = {}
    runtime_tasks.DIST = out
    out.mkdir(parents=True, exist_ok=True)
    if force or made.get("python") != want or not (out / "python").exists():
        shutil.rmtree(out / "python", ignore_errors=True)
        (out / "bundle.json").unlink(missing_ok=True)
        runtime_tasks.bundle_python()
    else:
        print("+ the app's Python is up to date", flush=True)
    for name in ("runtime", "uv"):
        shutil.rmtree(out / name, ignore_errors=True)
    runtime_tasks.bundle_uv()
    runtime_tasks.bundle_source()
    if bridge:
        build_bridge(out)
    (out / "bundle.json").write_text(
        json.dumps(
            {
                "format": FORMAT,
                "python": want,
                "system": platform.system(),
                "machine": platform.machine(),
                "parts": parts(bridge),
            },
            indent=2,
        )
        + "\n"
    )
    print(f"+ made {out}", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    one = sub.add_parser("build", help="make the folder")
    one.add_argument("--out", required=True, type=Path)
    one.add_argument("--bridge", action="store_true", help="also build the host library (the Flutter app)")
    one.add_argument("--force", action="store_true", help="make it again even if nothing changed")
    args = parser.parse_args()
    build(args.out, args.bridge, args.force)


if __name__ == "__main__":
    main()
