# ML Studio

Local-first desktop IDE for inspecting machine-learning models.
Specification: [requirements (1).md](requirements%20(1).md).

**Status: R0 (foundation).** Projects, the workspace shell and the Python
worker work. No model can be imported or inspected yet.

## Quick start

Needs Flutter, [uv](https://docs.astral.sh/uv/), Python 3.12 and the platform's
C++ toolchain. See [setup](docs/development/setup.md) for versions.

```sh
python3.12 scripts/dev.py setup
python3.12 scripts/dev.py test
cd apps/desktop && flutter run -d macos   # or linux, windows
```

## Documents

- [Setup and developer commands](docs/development/setup.md)
- [Architecture and known limitations](docs/architecture/overview.md)
- [Decisions and open questions](DECISIONS.md)
- [Implementation plan](IMPLEMENTATION_PLAN.md)
