"""A static reader for the pickle inside a PyTorch checkpoint. Nothing is executed.

This is not an unpickler. It walks the opcodes with its own stack and memo and
never imports a module, looks up an attribute by name or calls anything named by
the file. A global is only a name. Names on the allow-list become inert
placeholders whose "calls" are implemented here, by hand, with strict argument
checks. Every other name makes the file unsafe.

Objects built from the file are limited to: None, bool, int, float, str, bytes,
tuple, list, `PDict` and the placeholder classes below. No user class is ever
created. Keys are never hashed (`PDict` is a flat list), so hostile keys cannot
cause recursion or collisions. Structures may be shared or cyclic; whoever walks
the result must be iterative and cycle-aware (see catalog.py).

"Structure" mode (`read_structure`) is for a whole pickled model such as an
Ultralytics checkpoint. Every name that is not on the allow-list becomes an inert
`Opaque` record, exactly like a TorchScript class: it is never imported, looked up
or called, so reading still executes nothing. What the file refers to is kept so it
can be shown, and names that would be dangerous if the file were loaded with
`torch.load` (`os.system`, `builtins.eval`, ...) are collected separately.
"""

import re
import struct
from dataclasses import dataclass, replace

from adapters.base.errors import AdapterError
from adapters.pytorch_format.dtypes import DTYPE_GLOBALS, STORAGE_GLOBALS, DType

MAX_PICKLE_BYTES = 64 * 1024 * 1024
MAX_OPCODES = 20_000_000
MAX_MEMO = 4_000_000
MAX_STACK = 4_000_000
MAX_ITEMS = 8_000_000  # items held by all lists, dicts and tuples together
MAX_OBJECTS = 2_000_000  # placeholders made by REDUCE, NEWOBJ and BINPERSID
MAX_ENCODED_BYTES = MAX_PICKLE_BYTES  # all `_codecs.encode` results together
MAX_INT_BYTES = 1024
MAX_NAME_LINE = 1024
MAX_RANK = 64
MAX_DIM = 2**40
MAX_STRIDE = 2**50
MAX_NUMEL = 2**47
MAX_OFFENDERS = 5

UNSAFE = "UNSAFE_FORMAT_REQUIRES_CONSENT"
MAX_CLASSES = 200
MAX_RISKY = 20
# Modules whose use inside a pickle means "run something". Only names: nothing is ever imported.
RISKY_MODULES = frozenset(
    {
        "os", "posix", "nt", "subprocess", "sys", "shutil", "socket", "ctypes", "importlib", "pty",
        "runpy", "marshal", "pickle", "_pickle", "webbrowser", "urllib", "urllib.request", "http",
        "http.client", "ftplib", "smtplib", "multiprocessing", "code", "pdb", "tempfile",
        "torch.hub",
    }
)  # fmt: skip
RISKY_BUILTINS = frozenset(
    {
        "eval", "exec", "compile", "open", "__import__", "getattr", "setattr", "delattr", "input",
        "breakpoint", "globals", "locals", "vars",
    }
)  # fmt: skip
RISKY_GLOBALS = frozenset({("torch", "load"), ("torch.jit", "load"), ("numpy", "load")})
_KEY = re.compile(r"[A-Za-z0-9_.\-]{1,100}\Z")
_UNPRINTABLE = re.compile(r"[^A-Za-z0-9_.<>\-]")
_STOP = object()
_UNSET = object()

FULL_MODEL_MESSAGE = (
    "This is a full pickled model; reading it would run its Python code. Export the weights "
    "with `torch.save(model.state_dict(), ...)` or to SafeTensors."
)


def corrupt(reason: str) -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", f"The checkpoint's pickle data is not valid: {reason}.")


class PDict:
    """A dict from the file, as a flat [key, value, key, value, ...] list."""

    __slots__ = ("flat",)

    def __init__(self):
        self.flat: list = []

    def pairs(self):
        flat = self.flat
        for i in range(0, len(flat), 2):
            yield flat[i], flat[i + 1]

    def __len__(self) -> int:
        return len(self.flat) // 2


@dataclass(frozen=True)
class Global:
    """An allow-listed global: only a name and what this reader may do with it."""

    module: str
    name: str
    kind: str
    dtype: DType | None = None


class Unsafe:
    """Stands for a global that is not allowed, so reading can go on to name more."""

    __slots__ = ()


_UNSAFE_VALUE = Unsafe()


class Opaque:
    """An object of a TorchScript class: recorded, never constructed. Lenient mode only."""

    __slots__ = ("module", "name", "state")

    def __init__(self, module: str, name: str):
        self.module = module
        self.name = name
        self.state = None


@dataclass(frozen=True)
class StorageRef:
    key: str
    location: str
    numel: int
    dtype: DType | None  # None for an untyped storage
    storage_type: str


@dataclass(frozen=True)
class TensorRef:
    storage: StorageRef
    offset: int
    shape: tuple
    stride: tuple
    dtype: DType
    numel: int
    parameter: bool = False

    @property
    def max_index(self) -> int:
        """The last storage element the tensor touches (-1 when it is empty)."""
        if self.numel == 0:
            return -1
        return self.offset + sum((d - 1) * s for d, s in zip(self.shape, self.stride, strict=True))

    @property
    def in_bounds(self) -> bool:
        # An untyped storage counts bytes, a typed one elements.
        limit = self.storage.numel
        if self.storage.dtype is None:
            limit //= self.dtype.itemsize
        return self.max_index < limit


# (module, name) -> (kind, dtype). The formats' own table, plus inert
# relatives (older and newer tensor rebuilds, a few more storage and dtype names)
# and `_codecs.encode`, which protocol 2 uses to spell bytes.
def _allow_list() -> dict[tuple[str, str], Global]:
    allowed: dict[tuple[str, str], Global] = {}

    def add(module: str, name: str, kind: str, dtype: DType | None = None) -> None:
        allowed[(module, name)] = Global(module, name, kind, dtype)

    add("collections", "OrderedDict", "ordered_dict")
    add("torch._utils", "_rebuild_tensor_v2", "tensor_v2")
    add("torch._utils", "_rebuild_tensor", "tensor_v1")
    add("torch._utils", "_rebuild_tensor_v3", "tensor_v3")
    add("torch._utils", "_rebuild_parameter", "parameter")
    add("torch._utils", "_rebuild_parameter_with_state", "parameter_with_state")
    add("torch", "Size", "size")
    add("_codecs", "encode", "encode")
    for name, dtype in STORAGE_GLOBALS.items():
        add("torch", name, "storage", dtype)
    add("torch.storage", "UntypedStorage", "storage", None)
    for name, dtype in DTYPE_GLOBALS.items():
        add("torch", name, "dtype", dtype)
    return allowed


ALLOWED = _allow_list()


def clean_name(text: str) -> str:
    """A global name fit to show in a message: short and plain."""
    return _UNPRINTABLE.sub("?", text[:80])


def _is_script_global(module: str) -> bool:
    return (
        module == "__torch__" or module.startswith("__torch__.") or (module == "torch.jit._pickle")
    )


class PickleReader:
    """Reads one pickle from `data`. `lenient` is for TorchScript archives only:
    their `__torch__` classes become `Opaque` records instead of being refused."""

    def __init__(self, data: bytes, *, lenient: bool = False, structure: bool = False):
        if len(data) > MAX_PICKLE_BYTES:
            raise AdapterError("RESOURCE_EXHAUSTED", "The checkpoint's pickle data is too large.")
        self.data = data
        self.end = len(data)
        self.pos = 0
        self.lenient = lenient
        self.structure = structure
        # Structure mode: names the file refers to (name -> times), and those that would run code.
        self.classes: dict[str, int] = {}
        self.risky: list[str] = []
        self.stack: list = []
        self.marks: list[int] = []
        self.memo: list = []
        self.items = 0
        self.objects = 0
        self.encoded = 0
        self.offenders: list[str] = []
        self.full_model = False
        self._handlers = self._build_handlers()

    # -- driving ----------------------------------------------------------

    def read(self):
        """The object the pickle describes. Raises AdapterError only."""
        try:
            result = self._loop()
        except AdapterError as error:
            if self.offenders and error.code != UNSAFE:
                raise self._unsafe_error() from None
            raise
        except MemoryError as error:
            raise AdapterError(
                "RESOURCE_EXHAUSTED", "Not enough memory to read the checkpoint."
            ) from error
        except (IndexError, ValueError, TypeError, OverflowError, struct.error, KeyError) as error:
            if self.offenders:
                raise self._unsafe_error() from None
            raise corrupt("it is malformed") from error
        if self.offenders:
            raise self._unsafe_error()
        return result

    def _loop(self):
        data, end, handlers = self.data, self.end, self._handlers
        operations = 0
        while True:
            pos = self.pos
            if pos >= end:
                raise corrupt("it ends early")
            opcode = data[pos]
            self.pos = pos + 1
            operations += 1
            if operations > MAX_OPCODES:
                raise corrupt("it has too many instructions")
            handler = handlers.get(opcode)
            if handler is None:
                raise corrupt(f"instruction 0x{opcode:02x} is not supported")
            if handler() is _STOP:
                return self._pop()

    # -- refusing ---------------------------------------------------------

    def _unsafe_error(self) -> AdapterError:
        names = ", ".join(f"'{n}'" for n in self.offenders)
        if self.full_model:
            return AdapterError(UNSAFE, f"{FULL_MODEL_MESSAGE} (It refers to {names}.)")
        return AdapterError(
            UNSAFE, f"This file asks Python to run code ({names}). It was not loaded."
        )

    def _refuse(self, module: str, name: str) -> None:
        if module == "__main__" or module.startswith("torch.nn."):
            self.full_model = True
        # Cut before joining: the strings can be huge and recalled from the memo.
        shown = clean_name(f"{module[:80]}.{name[:80]}")
        if shown not in self.offenders:
            self.offenders.append(shown)
        if len(self.offenders) >= MAX_OFFENDERS:
            raise self._unsafe_error()

    def _resolve(self, module: str, name: str):
        found = ALLOWED.get((module, name))
        if found is not None:
            return found
        if self.lenient and _is_script_global(module):
            return Opaque(module, name)
        if self.structure:
            self._note(module, name)
            return Opaque(module, name)
        self._refuse(module, name)
        return _UNSAFE_VALUE

    def _note(self, module: str, name: str) -> None:
        """Structure mode: remembers a name the file refers to, and if loading would run code."""
        shown = clean_name(f"{module[:80]}.{name[:80]}")
        if shown in self.classes or len(self.classes) < MAX_CLASSES:
            self.classes[shown] = self.classes.get(shown, 0) + 1
        top = module.split(".")[0]
        dangerous = (
            module in RISKY_MODULES
            or top in RISKY_MODULES
            or (module in ("builtins", "__builtin__") and name in RISKY_BUILTINS)
            or (module, name) in RISKY_GLOBALS
        )
        if dangerous and shown not in self.risky and len(self.risky) < MAX_RISKY:
            self.risky.append(shown)

    # -- stack ------------------------------------------------------------

    def _take(self, count: int) -> bytes:
        if count < 0 or count > self.end - self.pos:
            raise corrupt("a length runs past the end of the data")
        start = self.pos
        self.pos = start + count
        return self.data[start : self.pos]

    def _uint(self, width: int) -> int:
        return int.from_bytes(self._take(width), "little")

    def _line(self) -> str:
        stop = self.data.find(b"\n", self.pos, min(self.end, self.pos + MAX_NAME_LINE))
        if stop < 0:
            raise corrupt("a name is unterminated")
        line = self.data[self.pos : stop]
        self.pos = stop + 1
        return line.decode("utf-8", "replace")

    def _push(self, value) -> None:
        if len(self.stack) >= MAX_STACK:
            raise corrupt("it builds too many objects")
        self.stack.append(value)

    def _pop(self):
        floor = self.marks[-1] if self.marks else 0
        if len(self.stack) <= floor:
            raise corrupt("the stack is empty")
        return self.stack.pop()

    def _top(self):
        floor = self.marks[-1] if self.marks else 0
        if len(self.stack) <= floor:
            raise corrupt("the stack is empty")
        return self.stack[-1]

    def _count(self, added: int) -> None:
        self.items += added
        if self.items > MAX_ITEMS:
            raise corrupt("its containers are too large")

    def _made(self) -> None:
        self.objects += 1
        if self.objects > MAX_OBJECTS:
            raise corrupt("it builds too many objects")

    def _pop_mark(self) -> list:
        if not self.marks:
            raise corrupt("a mark is missing")
        mark = self.marks.pop()
        items = self.stack[mark:]
        del self.stack[mark:]
        self._count(len(items))
        return items

    # -- memo -------------------------------------------------------------

    def _memo_set(self, index: int) -> None:
        if index >= MAX_MEMO:
            raise corrupt("it remembers too many objects")
        value = self._top()
        size = len(self.memo)
        if index >= size:
            self.memo.extend([_UNSET] * (index - size))
            self.memo.append(value)
        else:
            self.memo[index] = value

    def _memo_get(self, index: int) -> None:
        if index >= len(self.memo) or self.memo[index] is _UNSET:
            raise corrupt("it recalls an object it never stored")
        self._push(self.memo[index])

    # -- handlers ---------------------------------------------------------

    def _build_handlers(self) -> dict:
        push, take, uint = self._push, self._take, self._uint

        def constant(value):
            return lambda: push(value)

        def signed(width):
            return lambda: push(int.from_bytes(take(width), "little", signed=True))

        def unsigned(width):
            return lambda: push(uint(width))

        def long_int(width):
            def handler():
                size = uint(width)
                if size > MAX_INT_BYTES:
                    raise corrupt("a number is implausibly large")
                push(int.from_bytes(take(size), "little", signed=True))

            return handler

        def text(width, encoding="utf-8"):
            return lambda: push(take(uint(width)).decode(encoding, "replace"))

        def raw(width):
            return lambda: push(bytes(take(uint(width))))

        return {
            0x80: self._proto,
            0x95: lambda: take(8) and None,  # FRAME: a hint only
            ord("."): lambda: _STOP,
            ord("("): self._mark,
            ord("0"): self._pop_op,
            ord("1"): lambda: self._pop_mark() and None,
            ord("2"): lambda: push(self._top()),
            ord("N"): constant(None),
            0x88: constant(True),
            0x89: constant(False),
            ord("J"): signed(4),
            ord("K"): unsigned(1),
            ord("M"): unsigned(2),
            0x8A: long_int(1),
            0x8B: long_int(4),
            ord("G"): lambda: push(struct.unpack(">d", take(8))[0]),
            ord("X"): text(4),
            0x8C: text(1),
            0x8D: text(8),
            ord("T"): text(4, "latin-1"),
            ord("U"): text(1, "latin-1"),
            ord("B"): raw(4),
            ord("C"): raw(1),
            0x8E: raw(8),
            0x96: raw(8),
            ord("]"): lambda: push([]),
            ord("l"): lambda: push(self._pop_mark()),
            ord("a"): self._append,
            ord("e"): self._appends,
            ord("}"): lambda: push(PDict()),
            ord("d"): self._dict,
            ord("s"): self._setitem,
            ord("u"): self._setitems,
            ord(")"): constant(()),
            ord("t"): lambda: push(tuple(self._pop_mark())),
            0x85: lambda: self._tuple(1),
            0x86: lambda: self._tuple(2),
            0x87: lambda: self._tuple(3),
            0x8F: lambda: push([]),  # EMPTY_SET, kept as a list
            0x90: self._appends,  # ADDITEMS
            0x91: lambda: push(tuple(self._pop_mark())),  # FROZENSET
            ord("q"): lambda: self._memo_set(uint(1)),
            ord("r"): lambda: self._memo_set(uint(4)),
            0x94: lambda: self._memo_set(len(self.memo)),
            ord("h"): lambda: self._memo_get(uint(1)),
            ord("j"): lambda: self._memo_get(uint(4)),
            ord("c"): self._global,
            0x93: self._stack_global,
            ord("R"): self._reduce,
            0x81: self._newobj,
            0x92: self._newobj_ex,
            ord("b"): self._build,
            ord("o"): self._obj,
            ord("i"): self._inst,
            ord("Q"): self._persistent_id,
        }

    def _proto(self) -> None:
        if not 2 <= self._uint(1) <= 5:
            raise corrupt("its protocol is not supported")

    def _mark(self) -> None:
        if len(self.marks) >= MAX_STACK:
            raise corrupt("it builds too many objects")
        self.marks.append(len(self.stack))

    def _pop_op(self) -> None:
        # As in CPython, popping an empty stack section removes the mark.
        if self.marks and len(self.stack) == self.marks[-1]:
            self.marks.pop()
        else:
            self._pop()

    def _tuple(self, count: int) -> None:
        items = [self._pop() for _ in range(count)]
        items.reverse()
        self._count(count)
        self._push(tuple(items))

    def _container(self, kind):
        target = self._top()
        if self.structure and isinstance(target, Opaque):
            # Items added to an object of a class we do not know: recorded nowhere, nothing runs.
            return kind()
        if not isinstance(target, kind):
            raise corrupt("items are added to the wrong kind of object")
        return target

    def _append(self) -> None:
        value = self._pop()
        self._count(1)
        self._container(list).append(value)

    def _appends(self) -> None:
        items = self._pop_mark()
        self._container(list).extend(items)

    def _dict(self) -> None:
        items = self._pop_mark()
        if len(items) % 2:
            raise corrupt("a dictionary has a key without a value")
        result = PDict()
        result.flat = items
        self._push(result)

    def _setitem(self) -> None:
        value = self._pop()
        key = self._pop()
        self._count(2)
        self._container(PDict).flat.extend((key, value))

    def _setitems(self) -> None:
        items = self._pop_mark()
        if len(items) % 2:
            raise corrupt("a dictionary has a key without a value")
        self._container(PDict).flat.extend(items)

    def _global(self) -> None:
        module = self._line()
        name = self._line()
        self._push(self._resolve(module, name))

    def _stack_global(self) -> None:
        name = self._pop()
        module = self._pop()
        if not isinstance(name, str) or not isinstance(module, str):
            raise corrupt("a global has no name")
        self._push(self._resolve(module, name))

    def _inst(self) -> None:
        module = self._line()
        name = self._line()
        self._pop_mark()
        found = self._resolve(module, name)
        if isinstance(found, Opaque) and self.structure:
            self._made()
            self._push(Opaque(found.module, found.name))
            return
        if found is not _UNSAFE_VALUE:
            raise corrupt("an old-style object instruction is not supported")
        self._push(found)

    def _obj(self) -> None:
        items = self._pop_mark()
        if self.structure and items and isinstance(items[0], Opaque):
            self._made()
            self._push(Opaque(items[0].module, items[0].name))
            return
        if not items or items[0] is not _UNSAFE_VALUE:
            raise corrupt("an old-style object instruction is not supported")
        self._push(_UNSAFE_VALUE)

    def _reduce(self) -> None:
        args = self._pop()
        function = self._pop()
        self._made()
        self._push(self._call(function, args))

    def _newobj(self) -> None:
        args = self._pop()
        cls = self._pop()
        self._made()
        self._push(self._construct(cls, args))

    def _newobj_ex(self) -> None:
        self._pop()  # keyword arguments: ignored, nothing is constructed
        self._newobj()

    def _construct(self, cls, args):
        if cls is _UNSAFE_VALUE:
            return cls
        if isinstance(cls, Opaque):
            return Opaque(cls.module, cls.name)
        if isinstance(cls, Global) and cls.kind == "ordered_dict" and args == ():
            return PDict()
        raise corrupt("an object is created in an unexpected way")

    def _call(self, function, args):
        """REDUCE: the hand-written meaning of each allowed "call"."""
        if function is _UNSAFE_VALUE:
            return function
        if isinstance(function, Opaque):
            return Opaque(function.module, function.name)
        if not isinstance(function, Global) or not isinstance(args, tuple):
            raise corrupt("something that is not a function is called")
        kind = function.kind
        if kind == "tensor_v2" and len(args) in (6, 7):
            return self._tensor(args[:4], None)
        if kind == "tensor_v1" and len(args) == 4:
            return self._tensor(args, None)
        if kind == "tensor_v3" and len(args) in (7, 8):
            dtype = args[6]
            if isinstance(dtype, Global) and dtype.kind == "dtype":
                return self._tensor(args[:4], dtype.dtype)
        if kind == "parameter" and len(args) == 3:
            return self._parameter(args[0])
        if kind == "parameter_with_state" and len(args) == 4:
            return self._parameter(args[0])
        if kind == "ordered_dict" and len(args) <= 1:
            return self._ordered_dict(args)
        if kind == "size" and len(args) == 1:
            sizes = args[0]
            if isinstance(sizes, tuple | list) and len(sizes) <= MAX_RANK:
                return self._dimensions(tuple(sizes), MAX_DIM)
        if kind == "encode" and len(args) == 2:
            value, encoding = args
            if isinstance(value, str) and encoding in ("latin1", "latin-1"):
                # The same string can be encoded again and again: count the copies.
                self.encoded += len(value)
                if self.encoded > MAX_ENCODED_BYTES:
                    raise corrupt("it builds too much data")
                return value.encode("latin-1")
        raise corrupt(f"'{function.name}' is used with unexpected arguments")

    def _ordered_dict(self, args: tuple) -> PDict:
        result = PDict()
        if args:
            pairs = args[0]
            if not isinstance(pairs, list | tuple):
                raise corrupt("an ordered dictionary has unexpected contents")
            self._count(2 * len(pairs))
            for pair in pairs:
                if not isinstance(pair, list | tuple) or len(pair) != 2:
                    raise corrupt("an ordered dictionary has unexpected contents")
                result.flat.extend(pair)
        return result

    @staticmethod
    def _dimensions(values, limit: int) -> tuple:
        if not isinstance(values, tuple) or len(values) > MAX_RANK:
            raise corrupt("a tensor shape is not valid")
        for value in values:
            if type(value) is not int or not 0 <= value <= limit:
                raise corrupt("a tensor shape is not valid")
        return values

    def _tensor(self, args: tuple, dtype: DType | None) -> TensorRef:
        storage, offset, shape, stride = args
        if not isinstance(storage, StorageRef):
            raise corrupt("a tensor has no storage")
        dtype = dtype or storage.dtype
        if dtype is None:
            raise corrupt("a tensor has no data type")
        if type(offset) is not int or not 0 <= offset <= MAX_STRIDE:
            raise corrupt("a tensor offset is not valid")
        shape = self._dimensions(shape, MAX_DIM)
        stride = self._dimensions(stride, MAX_STRIDE)
        if len(shape) != len(stride):
            raise corrupt("a tensor shape and stride disagree")
        numel = 1
        for dim in shape:
            numel *= dim
            if numel > MAX_NUMEL:
                raise corrupt("a tensor claims an implausible size")
        return TensorRef(storage, offset, shape, stride, dtype, numel)

    @staticmethod
    def _parameter(data) -> TensorRef:
        if not isinstance(data, TensorRef):
            raise corrupt("a parameter has no tensor")
        return replace(data, parameter=True)

    def _build(self) -> None:
        state = self._pop()
        target = self._top()
        if isinstance(target, Opaque):
            target.state = state
        elif not isinstance(target, PDict | TensorRef | Unsafe):
            raise corrupt("state is applied to the wrong kind of object")
        # For an OrderedDict the state is `_metadata`; nothing to keep.

    def _persistent_id(self) -> None:
        pid = self._pop()
        if (
            not isinstance(pid, tuple)
            or len(pid) not in (5, 6)
            or pid[0] != "storage"
            or not isinstance(pid[1], Global | Unsafe)
        ):
            raise corrupt("a storage reference is not valid")
        _, storage_type, key, location, numel = pid[:5]
        if isinstance(storage_type, Unsafe):
            self._push(_UNSAFE_VALUE)
            return
        if (
            storage_type.kind != "storage"
            or not isinstance(key, str)
            or not _KEY.match(key)
            or not isinstance(location, str)
            or len(location) > 64
            or type(numel) is not int
            or not 0 <= numel <= MAX_STRIDE
        ):
            raise corrupt("a storage reference is not valid")
        self._made()
        self._push(StorageRef(key, location, numel, storage_type.dtype, storage_type.name))


def read_pickle(data: bytes, *, lenient: bool = False):
    return PickleReader(data, lenient=lenient).read()


def read_structure(data: bytes):
    """(object, classes, risky) for a pickle of whole Python objects. Nothing is imported or run:
    classes become inert `Opaque` records. `classes` maps each name the file refers to to how often;
    `risky` lists names that would run code if the file were loaded with `torch.load`."""
    reader = PickleReader(data, structure=True)
    root = reader.read()
    return root, dict(reader.classes), list(reader.risky)
