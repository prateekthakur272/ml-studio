#!/usr/bin/env python3
"""Fails when a component reaches into another one it does not declare a dependency on.

Components are separate projects. Each may name files inside itself
and in contracts/; a dependency on another component must be listed in ALLOWED below, and appears in
its manifest (Cargo.toml `path`, package.json `link:`).
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
COMPONENTS = (
    "desktop-experimental",
    "desktop-stable",
    "runtime",
    "crates/studio-core",
    "crates/studio-host",
    "crates/studio-bridge",
    "crates/studio-mcp",
    "crates/supervisor",
    "integrations/runtime-manager",
    "crates/workers",
    "crates/files",
    "crates/monitor",
    "crates/workflows",
    "crates/registry",
    "crates/projectfile",
    "crates/sandbox",
    "integrations/git",
    "integrations/devtools",
    "integrations/jupyter",
    "packages/shared-types",
)
# component -> other components it may depend on (besides contracts/)
ALLOWED = {
    "desktop-experimental": {"crates/studio-host", "packages/shared-types"},
    # The Flutter app loads the host through the bridge library (and, in a development run, finds it under crates/).
    "desktop-stable": {"crates/studio-bridge"},
    "crates/studio-core": {"crates/supervisor"},
    # The crates' tests write their TypeScript types into the package.
    "crates/supervisor": {"packages/shared-types"},
}
ALLOWED["crates/studio-core"] = ALLOWED["crates/studio-core"] | {"packages/shared-types"}
ALLOWED["integrations/runtime-manager"] = {"crates/supervisor", "packages/shared-types"}
ALLOWED["crates/workers"] = {"crates/supervisor", "crates/sandbox", "packages/shared-types"}
ALLOWED["crates/files"] = {"packages/shared-types"}
ALLOWED["crates/monitor"] = {"packages/shared-types"}
ALLOWED["crates/workflows"] = {"packages/shared-types"}
ALLOWED["crates/registry"] = {"packages/shared-types"}
ALLOWED["crates/projectfile"] = {"packages/shared-types"}
ALLOWED["crates/sandbox"] = set()
ALLOWED["crates/studio-host"] = {"crates/studio-core", "crates/supervisor", "integrations/runtime-manager", "crates/workers", "crates/files", "crates/monitor", "crates/workflows", "crates/registry", "crates/projectfile", "crates/sandbox", "integrations/git", "integrations/devtools", "integrations/jupyter", "packages/shared-types"}
ALLOWED["crates/studio-mcp"] = {"crates/studio-host"}
ALLOWED["crates/studio-bridge"] = {"crates/studio-host", "crates/studio-mcp"}
ALLOWED["integrations/git"] = {"crates/supervisor", "packages/shared-types"}
ALLOWED["integrations/devtools"] = {"crates/supervisor"}
ALLOWED["integrations/jupyter"] = {"crates/supervisor", "crates/sandbox"}
SOURCES = {".py", ".rs", ".ts", ".tsx", ".dart", ".sh", ".yaml", ".toml", ".json", ".txt", ".cmake"}
SKIP_NAMES = {"uv.lock", "Cargo.lock", "pnpm-lock.yaml", "package-lock.json"}
# A relative path that climbs.
CLIMBS = re.compile(r"(?<![\w.])((?:\.\./)+[\w./-]*)")
# A quoted path naming another component from the repository root.
NAMES = re.compile(r"""["'](desktop-experimental|desktop-stable|runtime|crates/\w[\w-]*|packages/\w[\w-]*)/""")


def tracked() -> list[Path]:
    listed = subprocess.run(
        ["git", "ls-files", "-c", "-o", "--exclude-standard", "-z"],
        cwd=ROOT,
        capture_output=True,
        check=True,
    ).stdout.decode()
    return [ROOT / name for name in listed.split("\0") if name]


def component_of(relative: Path) -> str | None:
    text = relative.as_posix()
    return next((c for c in COMPONENTS if text == c or text.startswith(c + "/")), None)


def problems_in(path: Path) -> list[str]:
    relative = path.relative_to(ROOT)
    component = component_of(relative)
    if component is None or path.suffix not in SOURCES or not path.is_file():
        return []
    if "generated" in relative.parts or path.name in SKIP_NAMES:
        return []
    allowed = ALLOWED.get(component, set())
    found = []
    for number, line in enumerate(path.read_text(errors="ignore").splitlines(), 1):
        if line.lstrip().startswith(("#", "//", '"""', "*", "/*")):
            continue  # prose may mention other components
        for match in CLIMBS.finditer(line):
            target = (path.parent / match.group(1)).resolve()
            if not target.is_relative_to(ROOT):
                continue
            other = component_of(target.relative_to(ROOT))
            # Only other components: `../secret` in a security test is not one.
            if other and other != component and other not in allowed:
                found.append(f"{relative}:{number}: reaches into {other}/ (not a declared dependency)")
        for match in NAMES.finditer(line):
            if match.group(1) != component and match.group(1) not in allowed:
                found.append(f"{relative}:{number}: names a path in {match.group(1)}/")
    return found


if __name__ == "__main__":
    found = [problem for path in tracked() for problem in problems_in(path)]
    for problem in found:
        print(problem)
    print(f"boundary check: {len(found)} problem(s)")
    sys.exit(1 if found else 0)
