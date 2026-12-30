#!/usr/bin/env python3
"""Makes what an ML Studio app carries beside its own code, for the platform it runs on.

    python3 scripts/mlstudio_pack.py build --out <folder> [--bridge] [--force]

`<folder>` gets `service/` (the runtime as a native executable), `runtime/` (its source and the scripts), `uv/`, with `--bridge` also `lib/` (the host library the Flutter app loads), and `bundle.json`, which says
what it was made from. The executable (the slow part) is made again only when the runtime's code, `runtime/uv.lock` or
the platform changes; the runtime's source, `uv` and the host library are brought up to date on every run.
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


def service_fingerprint():
    """What the executable is made from: the runtime's code and its lock file, and the platform. Editing the code is
    in it, because the executable carries the code (unlike `runtime/`, the plain source, which is copied every time)."""
    digest = hashlib.sha256()
    digest.update(f"{FORMAT}|{platform.system()}|{platform.machine()}".encode())
    runtime = ROOT / "runtime"
    files = [runtime / n for n in ("uv.lock", "pyproject.toml", "mlstudio_service.spec", "run_service.py")]
    for folder in ("adapters", "services", "generated"):
        files += sorted(
            f for f in (runtime / folder).rglob("*") if f.is_file() and "__pycache__" not in f.parts and f.suffix != ".pyc"
        )
    for f in files:
        digest.update(f.relative_to(runtime).as_posix().encode())
        digest.update(f.read_bytes())
    return digest.hexdigest()


def parts(bridge):
    return ["service", "runtime", "uv"] + (["lib"] if bridge else [])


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
    """Makes what is missing or out of date and nothing else: the executable (slow) only when the runtime's code, its lock
    file or the platform changed; the runtime's source, `uv` and the host library (all quick) every time."""
    out = out.resolve()
    if out.exists() and any(out.iterdir()) and not (out / "bundle.json").is_file():
        sys.exit(f"{out} is not empty and was not made by this tool: pick another folder")
    want = service_fingerprint()
    try:
        made = json.loads((out / "bundle.json").read_text())
    except (OSError, ValueError):
        made = {}
    runtime_tasks.DIST = out
    out.mkdir(parents=True, exist_ok=True)
    shutil.rmtree(out / "python", ignore_errors=True)  # what builds before the executable carried
    if force or made.get("service") != want or not (out / "service").exists():
        shutil.rmtree(out / "service", ignore_errors=True)
        (out / "bundle.json").unlink(missing_ok=True)
        runtime_tasks.bundle_service()
    else:
        print("+ the runtime's executable is up to date", flush=True)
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
                "service": want,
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
