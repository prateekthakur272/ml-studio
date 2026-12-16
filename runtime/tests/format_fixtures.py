"""The fixture builders of fixtures/make_format_fixtures.py, for tests."""

import importlib.util
import json
import random
from pathlib import Path

from adapters.base.errors import AdapterError

REPO = Path(__file__).resolve().parents[1]
FORMATS = REPO / "fixtures" / "formats"

_spec = importlib.util.spec_from_file_location(
    "make_format_fixtures", REPO / "fixtures" / "make_format_fixtures.py"
)
make = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(make)


def write(folder: Path, name: str, data: bytes) -> str:
    path = folder / name
    path.write_bytes(data)
    return str(path)


def coded(call, code: str, contains: str = "") -> str:
    """Runs `call`, expects an AdapterError with `code`, returns its message."""
    try:
        call()
    except AdapterError as error:
        assert error.code == code, f"{error.code}: {error}"
        assert contains in str(error), str(error)
        return str(error)
    raise AssertionError(f"expected {code}")


def fuzz(adapter, good: bytes, folder: Path, suffix: str, rounds: int = 400, seed: int = 7):
    """Random truncations and bit flips of a valid file: every operation either
    works or raises AdapterError. Returns how many variants were refused."""
    rng = random.Random(seed)
    refused = 0
    for number in range(rounds):
        data = bytearray(good)
        if number % 4 == 0:
            del data[rng.randrange(len(data)) :]
        else:
            for _ in range(rng.randint(1, 4)):
                # Headers come first, so most flips are aimed there.
                limit = len(data) if number % 3 == 0 else min(len(data), 400)
                data[rng.randrange(limit)] ^= 1 << rng.randrange(8)
        path = write(folder, f"fuzz{number}{suffix}", bytes(data))
        try:
            adapter.sniff(path)
            adapter.inspect(path)
            ir, _ = adapter.convert(path)
            json.dumps(ir)
            for tensor in ir["model"]["graphs"][0]["initializers"][:4]:
                for call in (
                    lambda t=tensor, p=path: adapter.read_tensor_slice(p, t["name"], [], []),
                    lambda t=tensor, p=path: adapter.tensor_stats(p, t["name"]),
                ):
                    try:
                        call()
                    except AdapterError:
                        pass
        except AdapterError:
            refused += 1
        Path(path).unlink()
    return refused
