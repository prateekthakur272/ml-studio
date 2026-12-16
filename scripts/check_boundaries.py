#!/usr/bin/env python3
"""Fails when a component reaches outside itself and contracts/.

See docs/architecture/components.md. A component may name files inside itself
and in contracts/; tests/system may use any component.
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COMPONENTS = ("desktop", "runtime", "binder")
SOURCES = {".dart", ".py", ".yaml", ".toml", ".txt", ".go", ".cmake"}
# A quoted or bare relative path that climbs, or one that names a component.
CLIMBS = re.compile(r"(?<![\w.])((?:\.\./)+[\w./-]*)")
NAMES = re.compile(r"""["'](desktop|runtime|binder|tests/system)/""")


def tracked() -> list[Path]:
    listed = subprocess.run(
        ["git", "ls-files", "-c", "-o", "--exclude-standard", "-z"],
        cwd=ROOT,
        capture_output=True,
        check=True,
    ).stdout.decode()
    return [ROOT / name for name in listed.split("\0") if name]


def problems_in(path: Path) -> list[str]:
    relative = path.relative_to(ROOT)
    component = relative.parts[0]
    if component not in COMPONENTS or path.suffix not in SOURCES or not path.is_file():
        return []
    if "generated" in relative.parts or path.name in ("uv.lock", "pubspec.lock"):
        return []
    found = []
    for number, line in enumerate(path.read_text(errors="ignore").splitlines(), 1):
        if line.lstrip().startswith(("#", "//", '"""')):
            continue  # prose may mention other components
        for match in CLIMBS.finditer(line):
            target = (path.parent / match.group(1)).resolve()
            if not target.is_relative_to(ROOT):
                continue
            top = target.relative_to(ROOT).parts[:1]
            # Only other components: `../secret` in a security test is not one.
            if top and top[0] in (*COMPONENTS, "tests") and top[0] != component:
                found.append(f"{relative}:{number}: climbs into {top[0]}/")
        for match in NAMES.finditer(line):
            if match.group(1) != component:
                found.append(f"{relative}:{number}: names a path in {match.group(1)}/")
    return found


if __name__ == "__main__":
    found = [problem for path in tracked() for problem in problems_in(path)]
    for problem in found:
        print(problem)
    print(f"boundary check: {len(found)} problem(s)")
    sys.exit(1 if found else 0)
