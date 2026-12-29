"""The restricted pickle reader: every opcode, the allow-list, hostile streams."""

import ast
import random
import struct
import subprocess
import sys
import time
import zipfile
from pathlib import Path

import numpy as np
import pytest
from pytorch_support import (
    FIXTURES,
    checkpoint,
    empty_ordered_dict,
    glob,
    integer,
    ints,
    persistent,
    proto,
    state_dict,
    tensor,
    text,
    tup,
)

import adapters.pytorch_format as package
from adapters.base.errors import AdapterError
from adapters.pytorch_format import ADAPTER, catalog, pickle_reader
from adapters.pytorch_format.pickle_reader import (
    UNSAFE,
    PDict,
    StorageRef,
    TensorRef,
    read_pickle,
)

MARKER = "mlstudio_pwned_marker"


def value(body: bytes, version: int = 2):
    return read_pickle(proto(body, version))


def pairs(result: PDict) -> list:
    return list(result.pairs())


def refused(data: bytes, code: str = "ARTIFACT_CORRUPT", **options) -> AdapterError:
    with pytest.raises(AdapterError) as error:
        read_pickle(data, **options)
    assert error.value.code == code, str(error.value)
    return error.value


@pytest.mark.parametrize(
    "body,expected",
    [
        (b"N", None),
        (b"\x88", True),
        (b"\x89", False),
        (b"J" + struct.pack("<i", -5), -5),
        (b"K\xff", 255),
        (b"M\x01\x02", 513),
        (b"\x8a\x02\x00\x80", -32768),
        (b"\x8a\x00", 0),
        (b"\x8b" + struct.pack("<i", 9) + (2**64).to_bytes(9, "little"), 2**64),
        (b"G" + struct.pack(">d", 2.5), 2.5),
        (b"X" + struct.pack("<I", 2) + b"hi", "hi"),
        (b"\x8c\x02hi", "hi"),
        (b"\x8d" + struct.pack("<Q", 2) + b"hi", "hi"),
        (b"T" + struct.pack("<I", 1) + b"\xe9", "\xe9"),
        (b"U\x01a", "a"),
        (b"B" + struct.pack("<I", 2) + b"\x00\x01", b"\x00\x01"),
        (b"C\x01z", b"z"),
        (b"\x8e" + struct.pack("<Q", 1) + b"z", b"z"),
        (b"\x96" + struct.pack("<Q", 1) + b"z", b"z"),
        (b"]", []),
        (b")", ()),
        (b"(K\x01K\x02l", [1, 2]),
        (b"]K\x01a", [1]),
        (b"](K\x01K\x02e", [1, 2]),
        (b"(K\x01K\x02t", (1, 2)),
        (b"K\x01\x85", (1,)),
        (b"K\x01K\x02\x86", (1, 2)),
        (b"K\x01K\x02K\x03\x87", (1, 2, 3)),
        (b"\x8f(K\x01\x90", [1]),
        (b"(K\x01\x91", (1,)),
        (b"K\x012\x86", (1, 1)),
        (b"K\x01K\x020", 1),
        (b"K\x01(K\x021", 1),
        (b"K\x01(0", 1),
        (b"\x95" + struct.pack("<Q", 1) + b"K\x03", 3),
        (b"K\x07q\x000h\x00", 7),
        (b"K\x07r\x05\x00\x00\x000j\x05\x00\x00\x00", 7),
        (b"K\x07\x940h\x00", 7),
    ],
)
def test_value_opcodes(body, expected):
    assert value(body, 4) == expected


def test_dictionary_opcodes():
    assert pairs(value(b"}")) == []
    assert pairs(value(b"(K\x01K\x02d")) == [(1, 2)]
    assert pairs(value(b"}K\x01K\x02s")) == [(1, 2)]
    assert pairs(value(b"}(K\x01K\x02K\x03K\x04u")) == [(1, 2), (3, 4)]


def test_allowed_globals_become_placeholders():
    assert pairs(value(empty_ordered_dict())) == []
    assert pairs(value(glob("collections", "OrderedDict") + b")\x81")) == []
    assert pairs(value(glob("collections", "OrderedDict") + b")}\x92")) == []
    assert pairs(value(empty_ordered_dict() + b"}b")) == []  # BUILD with _metadata
    built = value(glob("collections", "OrderedDict") + b"](K\x01K\x02\x86e\x85R")
    assert pairs(built) == [(1, 2)]
    assert value(glob("torch", "Size") + ints([2, 3]) + b"\x85R") == (2, 3)
    assert value(glob("_codecs", "encode") + text("\xe9") + text("latin1") + b"\x86R") == b"\xe9"
    for name in ("FloatStorage", "BoolStorage", "UntypedStorage", "float32", "bfloat16"):
        assert value(glob("torch", name)).module == "torch"
    stack = b"\x8c\x0bcollections\x8c\x0bOrderedDict\x93)R"
    assert pairs(value(stack, 4)) == []


def test_persistent_id_and_tensor_rebuilds():
    storage = value(persistent("LongStorage", "7", 12))
    assert isinstance(storage, StorageRef)
    assert (storage.key, storage.numel, storage.dtype.canonical) == ("7", 12, "int64")
    ref = value(tensor((2, 2), (2, 1)))
    assert isinstance(ref, TensorRef)
    assert (ref.shape, ref.stride, ref.numel, ref.dtype.canonical) == ((2, 2), (2, 1), 4, "float32")
    parameter = value(
        glob("torch._utils", "_rebuild_parameter")
        + tup(tensor((4,), (1,)), b"\x88", empty_ordered_dict())
        + b"R"
    )
    assert parameter.parameter and parameter.shape == (4,)
    with_state = value(
        glob("torch._utils", "_rebuild_parameter_with_state")
        + tup(tensor((4,), (1,)), b"\x88", empty_ordered_dict(), b"}")
        + b"R"
    )
    assert with_state.parameter
    v3 = value(
        glob("torch._utils", "_rebuild_tensor_v3")
        + tup(
            persistent("UntypedStorage", "0", 8),
            b"K\x00",
            ints([4]),
            ints([1]),
            b"\x89",
            empty_ordered_dict(),
            glob("torch", "uint16"),
        )
        + b"R"
    )
    assert v3.dtype.canonical == "uint16" and v3.in_bounds


@pytest.mark.parametrize(
    "module,name",
    [
        ("os", "system"),
        ("posix", "system"),
        ("builtins", "eval"),
        ("builtins", "exec"),
        ("__builtin__", "getattr"),
        ("builtins", "__import__"),
        ("subprocess", "Popen"),
        ("torch", "load"),
        ("torch._utils", "_rebuild_qtensor"),
        ("torch.serialization", "_load"),
        ("torch.hub", "load"),
        ("numpy.core.multiarray", "scalar"),
        ("collections", "defaultdict"),
        ("webbrowser", "open"),
    ],
)
def test_everything_else_is_refused(module, name):
    for body in (
        glob(module, name) + text("x") + b"\x85R",
        glob(module, name),  # never called: naming it is enough
        glob(module, name) + b")\x81",
        glob(module, name) + b")}\x92",
        text(module) + text(name) + b"\x93)R",
        b"(" + glob(module, name) + text("x") + b"o",
        b"(i" + f"{module}\n{name}\n".encode(),
        glob(module, name) + b")R}b",
    ):
        error = refused(proto(body, 4), UNSAFE)
        assert f"{module}.{name}" in str(error)
        assert "not loaded" in str(error)


def test_at_most_five_names_are_listed():
    body = b"".join(glob("evil", f"f{i}") + b"0" for i in range(9)) + b"N"
    message = str(refused(proto(body), UNSAFE))
    assert "'evil.f4'" in message and "evil.f5" not in message


def test_names_in_messages_are_short_and_plain():
    body = b"c" + b"os\x1b[31m" + b"A" * 500 + b"\nsys tem\n"
    message = str(refused(proto(body), UNSAFE))
    assert "\x1b" not in message and len(message) < 300


def test_offenders_win_over_later_damage():
    assert "os.system" in str(refused(b"\x80\x02" + glob("os", "system") + b"\xff", UNSAFE))
    assert "os.system" in str(refused(b"\x80\x02" + glob("os", "system"), UNSAFE))


@pytest.mark.parametrize("module", ["__main__", "torch.nn.modules.linear"])
def test_full_model_message(module):
    error = refused(proto(glob(module, "Net") + b")\x81"), UNSAFE)
    assert str(error).startswith("This is a full pickled model")
    assert "state_dict" in str(error)


def test_lenient_mode_still_refuses_other_modules():
    script = read_pickle(proto(glob("__torch__.Net", "Net") + b")\x81}b"), lenient=True)
    assert script.name == "Net"
    refused(proto(glob("os", "system") + text("x") + b"\x85R"), UNSAFE, lenient=True)
    refused(proto(glob("torch", "load") + b")R"), UNSAFE, lenient=True)
    refused(proto(glob("__torch__.Net", "Net")), UNSAFE)  # strict: not allowed


@pytest.mark.parametrize(
    "body",
    [
        # calls on things that are not allowed functions, or with hostile arguments
        b"K\x01)R",
        text("os.system") + b")R",
        empty_ordered_dict() + b")R",
        glob("torch", "FloatStorage") + b")R",
        glob("torch", "float32") + b")R",
        glob("torch", "FloatStorage") + b")\x81",
        glob("collections", "OrderedDict") + b"K\x01R",
        glob("collections", "OrderedDict") + b"K\x01\x85R",
        glob("collections", "OrderedDict") + b"]K\x01a\x85R",
        glob("torch", "Size") + b"K\x05\x85R",
        glob("torch", "Size") + ints([-1]) + b"\x85R",
        glob("torch", "Size") + ints([1] * 65) + b"\x85R",
        glob("_codecs", "encode") + text("x") + text("rot13") + b"\x86R",
        glob("_codecs", "encode") + text("Ā") + text("latin1") + b"\x86R",
        glob("torch._utils", "_rebuild_tensor_v2") + b")R",
        glob("torch._utils", "_rebuild_tensor_v2") + tup(*[b"N"] * 6) + b"R",
        glob("torch._utils", "_rebuild_parameter") + tup(b"N", b"N", b"N") + b"R",
        tensor((-1,), (1,)),
        tensor((2**41,), (1,)),
        tensor((2**30, 2**30), (1, 1)),
        tensor((2,), (1, 1)),
        tensor((2,), (-1,)),
        tensor((2,), (1,), offset=-1),
        tensor((2,), (1,), storage="UntypedStorage"),
        # storage references
        b"NQ",
        b")Q",
        tup(text("module"), glob("torch", "FloatStorage"), text("0"), text("cpu"), b"K\x01") + b"Q",
        tup(text("storage"), text("FloatStorage"), text("0"), text("cpu"), b"K\x01") + b"Q",
        tup(text("storage"), glob("torch", "float32"), text("0"), text("cpu"), b"K\x01") + b"Q",
        persistent(key="../../etc/passwd"),
        persistent(key=""),
        persistent(key="a/b"),
        persistent(numel=-1),
        # state and containers
        b"K\x01}b",
        b"]}b",
        b"}K\x01a",
        b"]K\x01K\x02s",
        b"K\x01(K\x02e",
        b"(K\x01d",
        b"}(K\x01u",
        b"KK\x93",
        b"(K\x01o",
        b"(icollections\nOrderedDict\n",
        # stack and memo misuse
        b"a",
        b"0",
        b"(1\x85",
        b"e",
        b"t",
        b"(a",
        b"h\x00",
        b"q\x00",
        b"K\x01q\x050h\x02",
        b"r\xff\xff\xff\xff",
        # unsupported instructions
        b"\x82\x01",  # EXT1
        b"\x83\x01\x00",
        b"P1\n",  # PERSID
        b"\x97",  # NEXT_BUFFER
        b"I01\n",
        b"\xff",
    ],
)
def test_malformed_and_hostile_structures(body):
    refused(proto(body))


@pytest.mark.parametrize(
    "data",
    [
        b"",
        b"\x80",
        b"\x80\x01N.",
        b"\x80\x09N.",
        b"\x80\x02N",
        b"\x80\x02.",
        b"\x80\x02cos\nsystem",
        b"\x80\x02c" + b"a" * 5000,
        b"\x80\x02X\xff\xff\xff\xffabc.",
        b"\x80\x04\x8d\xff\xff\xff\xff\xff\xff\xff\x7f.",
        b"\x80\x04\x8e\xff\xff\xff\xff\xff\xff\xff\xff.",
        b"\x80\x02\x8b\xff\xff\xff\xff.",
        b"\x80\x02\x8b\xff\xff\xff\x7f.",
        b"\x80\x02\x8b" + struct.pack("<i", 2000) + b"\x01" * 2000 + b".",
        b"\x80\x02G\x00.",
    ],
)
def test_truncated_and_absurd_lengths(data):
    refused(data)


def test_limits(monkeypatch):
    monkeypatch.setattr(pickle_reader, "MAX_OPCODES", 10)
    refused(proto(b"N0" * 10 + b"N"))
    monkeypatch.undo()
    monkeypatch.setattr(pickle_reader, "MAX_STACK", 4)
    refused(proto(b"N" * 5))
    refused(proto(b"(" * 6))
    monkeypatch.undo()
    monkeypatch.setattr(pickle_reader, "MAX_ITEMS", 6)
    refused(proto(b"]" + b"(NNNNe" * 2))
    monkeypatch.undo()
    monkeypatch.setattr(pickle_reader, "MAX_MEMO", 2)
    refused(proto(b"N\x94\x94\x94"))
    monkeypatch.undo()
    monkeypatch.setattr(pickle_reader, "MAX_PICKLE_BYTES", 4)
    refused(proto(b"NNNN"), "RESOURCE_EXHAUSTED")


def test_memo_reuse_cannot_multiply_memory(monkeypatch):
    encode = glob("_codecs", "encode") + b"q\x000" + text("x" * 1000) + b"q\x010"
    encode += text("latin1") + b"q\x020"
    call = b"h\x00h\x01h\x02\x86R"
    monkeypatch.setattr(pickle_reader, "MAX_ENCODED_BYTES", 5000)
    assert len(value(encode + b"](" + call * 5 + b"e")) == 5
    refused(proto(encode + b"](" + call * 6 + b"e"))
    monkeypatch.setattr(pickle_reader, "MAX_OBJECTS", 3)
    refused(proto(b"](" + empty_ordered_dict() * 4 + b"e"))


def test_huge_recalled_names_do_not_cost_their_size_each_time():
    """One 1 MiB module name, used as a global thousands of times."""
    body = text("m" * (1 << 20)) + b"q\x000" + (b"h\x00" + text("f") + b"\x930") * 20_000
    began = time.monotonic()
    refused(proto(body + b"N", 4), UNSAFE)
    assert time.monotonic() - began < 5


def test_no_pickle_or_torch_module_is_used():
    for source in Path(package.__file__).parent.glob("*.py"):
        for node in ast.walk(ast.parse(source.read_text())):
            if isinstance(node, ast.Import | ast.ImportFrom):
                modules = [a.name for a in node.names] if isinstance(node, ast.Import) else []
                modules.append(getattr(node, "module", None) or "")
                for module in modules:
                    assert module.split(".")[0] not in ("pickle", "torch", "_pickle", "marshal")
            elif isinstance(node, ast.Call) and isinstance(node.func, ast.Name):
                assert node.func.id not in ("eval", "exec", "__import__"), source.name


# -- through the adapter -------------------------------------------------


def nested(tmp_path, body: bytes, name="x.pt") -> str:
    return checkpoint(tmp_path / name, proto(body))


def test_deep_nesting_is_refused_not_recursed(tmp_path):
    path = nested(tmp_path, b"}" + text("k") + b")" + b"\x85" * 200_000 + b"s")
    with pytest.raises(AdapterError) as error:
        ADAPTER.inspect(path)
    assert error.value.code == "ARTIFACT_CORRUPT"


def test_cycles_and_shared_references_terminate(tmp_path, monkeypatch):
    # A list that contains itself.
    path = nested(tmp_path, b"}" + text("k") + b"]q\x00h\x00as")
    assert ADAPTER.convert(path)[0]["model"]["graphs"][0]["initializers"] == []
    # "Billion laughs": every level holds the one below twice.
    body = b"]q\x000" + b"".join(
        b"]q" + bytes([i]) + b"h" + bytes([i - 1]) + b"a" + b"h" + bytes([i - 1]) + b"a0"
        for i in range(1, 60)
    )
    monkeypatch.setattr(catalog, "MAX_VISITS", 100_000)
    began = time.monotonic()
    with pytest.raises(AdapterError) as error:
        ADAPTER.inspect(nested(tmp_path, body + b"h\x3b", "laughs.pt"))
    assert error.value.code == "ARTIFACT_CORRUPT"
    assert time.monotonic() - began < 10


def test_hostile_keys_are_never_hashed(tmp_path):
    key = b")" + b"\x85" * 100_000
    path = nested(tmp_path, b"}" + key + b"K\x01s")
    assert ADAPTER.inspect(path)["support_level"] == "full"


def survive(path: str) -> None:
    try:
        ADAPTER.inspect(path)
        ADAPTER.convert(path)
    except AdapterError:
        pass


def test_truncation_at_every_byte(tmp_path):
    with zipfile.ZipFile(FIXTURES / "state_dict.pt") as archive:
        data = archive.read("state_dict/data.pkl")
    for length in range(len(data)):
        refused_or_unsafe(data[:length])


def refused_or_unsafe(data: bytes, lenient: bool = False) -> None:
    try:
        read_pickle(data, lenient=lenient)
    except AdapterError as error:
        assert error.code in ("ARTIFACT_CORRUPT", "RESOURCE_EXHAUSTED", UNSAFE)


@pytest.mark.parametrize("fixture", ["checkpoint.pt", "views.bin", "torchscript.pt"])
def test_bit_flips_and_splices(fixture, tmp_path):
    with zipfile.ZipFile(FIXTURES / fixture) as archive:
        name = next(n for n in archive.namelist() if n.endswith("/data.pkl"))
        data = archive.read(name)
    random.seed(1234)
    began = time.monotonic()
    for round_number in range(1500):
        mutated = bytearray(data)
        for _ in range(random.randint(1, 6)):
            position = random.randrange(len(mutated))
            choice = random.random()
            if choice < 0.6:
                mutated[position] ^= 1 << random.randrange(8)
            elif choice < 0.8:
                mutated[position:position] = random.randbytes(random.randint(1, 8))
            else:
                del mutated[position : position + random.randint(1, 8)]
        refused_or_unsafe(bytes(mutated), lenient=fixture == "torchscript.pt")
        if round_number % 50 == 0:  # the whole adapter, walker included
            survive(checkpoint(tmp_path / f"{round_number}.pt", bytes(mutated)))
    assert time.monotonic() - began < 60


def test_random_opcode_soup():
    random.seed(99)
    opcodes = b"N\x88K(]})tl\x85\x86\x87esu ad012qhbRQ\x81\x93\x94.c"
    for _ in range(3000):
        body = bytes(random.choice(opcodes) for _ in range(random.randint(1, 60)))
        refused_or_unsafe(b"\x80\x04" + body)


# -- nothing runs ---------------------------------------------------------


def payload(kind: str, marker: Path) -> bytes:
    """A pickle that creates `marker` when really unpickled."""
    create = f"open({str(marker)!r}, 'w').close()"
    if kind == "system":
        command = f'"{sys.executable}" -c "{create}"'
        return proto(glob("os", "system") + text(command) + b"\x85R")
    if kind == "eval":
        return proto(glob("builtins", "eval") + text(create) + b"\x85R")
    arguments = b"](" + text(sys.executable) + text("-c") + text(create) + b"e\x85R"
    return proto(text("subprocess") + text("Popen") + b"\x93" + arguments, 4)


@pytest.mark.parametrize("kind", ["system", "eval", "popen"])
def test_malicious_checkpoints_run_nothing(kind, tmp_path):
    marker = tmp_path / "marker"
    path = checkpoint(tmp_path / "evil.pt", payload(kind, marker))
    for call in (
        lambda: ADAPTER.inspect(path),
        lambda: ADAPTER.convert(path),
        lambda: ADAPTER.read_tensor_slice(path, "x", [], []),
        lambda: ADAPTER.tensor_stats(path, "x"),
    ):
        with pytest.raises(AdapterError) as error:
            call()
        assert error.value.code == UNSAFE
    time.sleep(0.2)
    assert not marker.exists()


def test_the_payloads_are_live(tmp_path):
    """A control, so the test above means something: really unpickling does run it."""
    marker = tmp_path / "marker"
    data = tmp_path / "evil.pkl"
    data.write_bytes(payload("eval", marker))
    code = "import pickle,sys; pickle.loads(open(sys.argv[1],'rb').read())"
    subprocess.run([sys.executable, "-I", "-c", code, str(data)], check=True, timeout=60)
    assert marker.exists()


@pytest.mark.parametrize(
    "fixture,name",
    [
        ("malicious_system.pt", "os.system"),
        ("malicious_eval.pt", "builtins.eval"),
        ("malicious_popen.pt", "subprocess.Popen"),
    ],
)
def test_malicious_fixtures(fixture, name, tmp_path, monkeypatch):
    monkeypatch.chdir(tmp_path)
    assert ADAPTER.sniff(str(FIXTURES / fixture))
    with pytest.raises(AdapterError) as error:
        ADAPTER.inspect(str(FIXTURES / fixture))
    assert error.value.code == UNSAFE and name in str(error.value)
    assert not (tmp_path / MARKER).exists()


def test_a_torchscript_lookalike_cannot_smuggle_calls(tmp_path):
    marker = tmp_path / "marker"
    path = checkpoint(
        tmp_path / "script.pt",
        payload("eval", marker),
        extra={"constants.pkl": proto(b")")},
    )
    with pytest.raises(AdapterError) as error:
        ADAPTER.inspect(path)
    assert error.value.code == UNSAFE
    assert not marker.exists()


def test_state_dict_helper_round_trip(tmp_path):
    path = checkpoint(tmp_path / "a.pt", state_dict(w=tensor((2, 2), (2, 1))), {"0": b"\0" * 16})
    assert ADAPTER.read_tensor_slice(path, "w", [], [])["values"] == [0.0] * 4


# -- whole objects, structure only -----------------------------------------


def obj(module: str, name: str, state: bytes) -> bytes:
    """An instance of a class we do not know: GLOBAL, NEWOBJ (no arguments), BUILD (its state)."""
    return glob(module, name) + b")\x81" + state + b"b"


def named(**items: bytes) -> bytes:
    return b"}(" + b"".join(text(k) + v for k, v in items.items()) + b"u"


def pickled_model(extra: bytes = b"") -> bytes:
    layer = obj(
        "vendor.layers",
        "Linear",
        named(_parameters=named(weight=tensor([2, 2], [2, 1], numel=4)), training=b"\x88"),
    )
    net = obj("vendor.net", "Net", named(_modules=named(fc=layer), _parameters=named()))
    return proto(b"}(" + text("model") + net + text("epoch") + integer(3) + extra + b"u")


def test_a_pickled_model_lists_its_tensors_under_the_layer_names_and_runs_nothing(tmp_path):
    path = checkpoint(tmp_path / "net.pt", pickled_model(), storages={"0": np.zeros(4, np.float32)})
    ADAPTER_SUMMARY = ADAPTER.inspect(path)
    assert ADAPTER_SUMMARY["support_level"] == "partial"
    ir, _ = ADAPTER.convert(path)
    model = ir["model"]
    assert [t["name"] for t in model["graphs"][0]["initializers"]] == ["model.fc.weight"]
    assert model["format_details"]["classes"] == {"vendor.net.Net": 1, "vendor.layers.Linear": 1}
    assert "risky_references" not in model["format_details"]
    assert "vendor.net.Net" in model["warnings"][0] and "not loaded or run" in model["warnings"][0]
    assert model["format_details"]["non_tensor_entries"]["epoch"] == 3


def test_a_file_with_tensors_and_a_dangerous_reference_is_listed_with_a_loud_warning(tmp_path):
    marker = tmp_path / "marker"
    evil = text("hook") + payload("system", marker)[2:-1]  # the REDUCE, without its pickle frame
    path = checkpoint(
        tmp_path / "mixed.pt", pickled_model(evil), storages={"0": np.zeros(4, np.float32)}
    )
    ir, _ = ADAPTER.convert(path)
    model = ir["model"]
    assert [t["name"] for t in model["graphs"][0]["initializers"]] == ["model.fc.weight"]
    assert model["format_details"]["risky_references"] == ["os.system"]
    warning = " ".join(model["warnings"])
    assert "os.system" in warning and "would run code" in warning and "Do not load it" in warning
    time.sleep(0.2)
    assert not marker.exists(), "reading it ran nothing"


def test_a_file_that_is_only_a_dangerous_reference_is_still_refused(tmp_path):
    marker = tmp_path / "marker"
    path = checkpoint(tmp_path / "evil.pt", payload("eval", marker))
    with pytest.raises(AdapterError) as error:
        ADAPTER.inspect(path)
    assert error.value.code == UNSAFE and "eval" in str(error.value)
    time.sleep(0.2)
    assert not marker.exists()


def test_python_two_builtins_are_dangerous_too(tmp_path):
    body = glob("__builtin__", "eval") + text("1") + b"\x85R"
    data = proto(b"}(" + text("t") + tensor([2], [1], numel=2) + text("e") + body + b"u")
    path = checkpoint(tmp_path / "py2.pt", data, storages={"0": np.zeros(2, np.float32)})
    ir, _ = ADAPTER.convert(path)
    assert ir["model"]["format_details"]["risky_references"] == ["__builtin__.eval"]


def test_structure_mode_never_calls_what_the_file_names():
    from adapters.pytorch_format.pickle_reader import Opaque, read_structure

    # An unknown callable with arguments, an old-style object, and items added to an unknown object.
    body = (
        text("a") + glob("pkg", "make") + ints([1, 2]) + b"R"
        + text("b") + b"(" + glob("pkg", "Old") + b"o"
        + text("c") + glob("pkg", "Bag") + b")\x81" + text("k") + text("v") + b"s"
    )  # fmt: skip
    root, classes, risky = read_structure(proto(b"}(" + body + b"u"))
    values = dict(root.pairs())
    assert all(isinstance(v, Opaque) for v in values.values())
    assert classes == {"pkg.make": 1, "pkg.Old": 1, "pkg.Bag": 1} and risky == []
