"""Writes the PyTorch checkpoint fixtures to runtime/fixtures/formats/pytorch/.

Real files are made with the real library in a throwaway environment; torch is
not a project dependency:

    uv run --no-project --python 3.12 --with torch --with numpy \\
        python runtime/fixtures/make_pytorch_fixtures.py

The malicious and damaged files are assembled by hand from the standard
library. The malicious ones only ever try to create a file called
`mlstudio_pwned_marker` in the current directory, and must never be loaded with
`pickle` or `torch.load`. Everything is self-generated and released under CC0 1.0.
"""

import io
import struct
import warnings
import zipfile
from collections import OrderedDict
from pathlib import Path

import torch
from torch import nn

OUT = Path(__file__).resolve().parent / "formats" / "pytorch"
MARKER = "mlstudio_pwned_marker"


class TinyNet(nn.Module):
    def __init__(self):
        super().__init__()
        self.fc1 = nn.Linear(4, 3)
        self.norm = nn.BatchNorm1d(3)
        self.fc2 = nn.Linear(3, 2, bias=False)

    def forward(self, x):
        return self.fc2(torch.relu(self.norm(self.fc1(x))))


def counting(*shape, dtype=torch.float32):
    total = 1
    for dim in shape:
        total *= dim
    return torch.arange(total).reshape(shape).to(dtype)


def views() -> OrderedDict:
    base = counting(4, 6)
    return OrderedDict(
        [
            ("base", base),
            ("tail", base[2:]),
            ("transposed", base.t()),
            ("every_other", base[:, ::2]),
            ("column", base[:, 1]),
            ("expanded", torch.tensor([7.0, 8.0]).expand(3, 2)),
            ("param", nn.Parameter(counting(2, 2) / 4)),
            ("empty", torch.zeros(0, 3)),
            ("scalar", torch.tensor(3, dtype=torch.int64)),
            ("bf16", torch.tensor([1.5, -2.25, float("inf"), float("nan")]).to(torch.bfloat16)),
            ("fp16", torch.tensor([0.5, -1.0]).half()),
            ("fp64", torch.tensor([3.141592653589793], dtype=torch.float64)),
            ("i64", torch.tensor([2**62 + 1, -5], dtype=torch.int64)),
            ("i32", torch.tensor([-7, 7], dtype=torch.int32)),
            ("i16", torch.tensor([-300, 300], dtype=torch.int16)),
            ("i8", torch.tensor([-128, 127], dtype=torch.int8)),
            ("u8", torch.tensor([0, 255], dtype=torch.uint8)),
            ("bools", torch.tensor([True, False, True])),
        ]
    )


def pickle_text(text: str) -> bytes:
    raw = text.encode()
    return b"\x8c" + bytes([len(raw)]) + raw


def malicious(module: str, name: str, argument: str, stack_global=False) -> bytes:
    """A pickle that would call `module.name(argument)` if anything unpickled it."""
    if stack_global:
        target = pickle_text(module) + pickle_text(name) + b"\x93"
    else:
        target = b"c" + module.encode() + b"\n" + name.encode() + b"\n"
    if module == "subprocess":  # Popen takes a list of arguments
        return (
            b"\x80\x04" + target + b"](" + pickle_text("touch") + pickle_text(MARKER) + b"e\x85R."
        )
    return b"\x80\x04" + target + pickle_text(argument) + b"\x85R."


def write_zip(path: Path, members: dict[str, bytes]) -> None:
    with zipfile.ZipFile(path, "w", zipfile.ZIP_STORED) as archive:
        for name, data in members.items():
            info = zipfile.ZipInfo(name, date_time=(1980, 1, 1, 0, 0, 0))
            archive.writestr(info, data)


def claim_huge(path: Path) -> None:
    """A data.pkl whose directory entry claims to be 3 GiB once inflated."""
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("bomb/data.pkl", b"\x80\x02}." + b"0" * 4096)
    data = bytearray(buffer.getvalue())
    entry = data.index(b"PK\x01\x02")
    struct.pack_into("<I", data, entry + 24, 3 * 1024**3)
    path.write_bytes(bytes(data))


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    torch.manual_seed(0)
    model = TinyNet()
    optimizer = torch.optim.Adam(model.parameters(), lr=0.01)
    model(counting(2, 4)).sum().backward()
    optimizer.step()

    torch.save(model.state_dict(), OUT / "state_dict.pt")
    torch.save(
        {
            "epoch": 7,
            "loss": 0.25,
            "run_name": "tiny",
            "model_state_dict": model.state_dict(),
            "optimizer_state_dict": optimizer.state_dict(),
        },
        OUT / "checkpoint.pt",
    )
    torch.save(
        {
            "encoder": OrderedDict(weight=counting(2, 3)),
            "decoder": OrderedDict(weight=counting(3, 2)),
        },
        OUT / "nested.pth",
    )
    torch.save(views(), OUT / "views.bin")
    torch.save(model, OUT / "full_model.pt")
    torch.save(model.state_dict(), OUT / "legacy.pt", _use_new_zipfile_serialization=False)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        model.eval()
        torch.jit.trace(model, counting(2, 4)).save(str(OUT / "torchscript.pt"))

    command = f"echo pwned > {MARKER}"
    write_zip(
        OUT / "malicious_system.pt",
        {"archive/data.pkl": malicious("os", "system", command)},
    )
    write_zip(
        OUT / "malicious_eval.pt",
        {"archive/data.pkl": malicious("builtins", "eval", f"open('{MARKER}', 'w').close()")},
    )
    write_zip(
        OUT / "malicious_popen.pt",
        {"archive/data.pkl": malicious("subprocess", "Popen", "", stack_global=True)},
    )
    whole = (OUT / "state_dict.pt").read_bytes()
    (OUT / "truncated.pt").write_bytes(whole[: len(whole) // 2])
    claim_huge(OUT / "bomb_claim.pt")
    write_zip(OUT / "not_torch.pt", {"readme.txt": b"no pickle here"})


if __name__ == "__main__":
    main()
