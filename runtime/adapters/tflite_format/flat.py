"""Reads a `.tflite` flatbuffer with the schema classes that ship in ai-edge-litert.

The file is memory-mapped, so constant data is only paged in when it is read.
Every length the file claims is checked before anything is allocated from it,
and a damaged file becomes ARTIFACT_CORRUPT. Nothing is executed and no
interpreter is created here.
"""

import mmap
import struct
from contextlib import contextmanager
from dataclasses import dataclass, field
from pathlib import Path

from adapters.base.errors import AdapterError
from adapters.base.tensors import MAX_TENSORS

IDENTIFIER = b"TFL3"
MAX_FILE_BYTES = 4 * 1024**3
MAX_SUBGRAPHS = 1000
MAX_OPERATORS = 200_000
MAX_IO = 100_000
MAX_RANK = 64
MAX_NAME = 4096
MAX_NUMEL = 2**47
MAX_QUANT = 1_000_000
# Totals over the whole file: many entries may point at the same large vector.
MAX_TOTAL_IO = 2_000_000
MAX_TOTAL_QUANT = 4_000_000
MAX_TOTAL_TEXT = 32 * 1024 * 1024
MAX_METADATA = 100
MAX_SIGNATURES = 100

# TensorType -> (canonical dtype, bytes per element; 0 when not fixed-width bytes)
TENSOR_TYPES = {
    "FLOAT32": ("float32", 4),
    "FLOAT16": ("float16", 2),
    "INT32": ("int32", 4),
    "UINT8": ("uint8", 1),
    "INT64": ("int64", 8),
    "STRING": ("string", 0),
    "BOOL": ("bool", 1),
    "INT16": ("int16", 2),
    "COMPLEX64": ("complex64", 8),
    "INT8": ("int8", 1),
    "FLOAT64": ("float64", 8),
    "COMPLEX128": ("complex128", 16),
    "UINT64": ("uint64", 8),
    "RESOURCE": ("resource", 0),
    "VARIANT": ("variant", 0),
    "UINT32": ("uint32", 4),
    "UINT16": ("uint16", 2),
    "INT4": ("int4", 0),
    "BFLOAT16": ("bfloat16", 2),
    "INT2": ("int2", 0),
    "UINT4": ("uint4", 0),
    "FLOAT8_E4M3FN": ("float8_e4m3fn", 1),
    "FLOAT8_E5M2": ("float8_e5m2", 1),
}


def corrupt(reason: str = "it is malformed") -> AdapterError:
    return AdapterError("ARTIFACT_CORRUPT", f"The file is not a readable TFLite model: {reason}.")


@dataclass
class Quantization:
    scale: list
    zero_point: list
    axis: int | None  # None for one scale over the whole tensor


@dataclass
class Tensor:
    name: str
    shape: tuple
    signature: tuple  # like shape, with None for dynamic dimensions
    dtype: str
    source_dtype: str
    itemsize: int
    variable: bool = False
    sparse: bool = False
    constant: bool = False
    data_offset: int = 0
    data_length: int = 0
    quantization: Quantization | None = None

    @property
    def numel(self) -> int:
        total = 1
        for dim in self.shape:
            total *= dim
        return total


@dataclass
class Operator:
    name: str  # builtin name or `custom:<code>`
    custom: str | None
    inputs: list  # tensor indices, -1 for an omitted optional input
    outputs: list
    options: list  # (name, type, value, total_items)


@dataclass
class Graph:
    name: str
    tensors: list
    inputs: list
    outputs: list
    operators: list


@dataclass
class Signature:
    key: str
    subgraph: int
    inputs: list  # (name, tensor index)
    outputs: list


@dataclass
class Model:
    version: int
    description: str
    graphs: list
    signatures: list = field(default_factory=list)
    metadata: list = field(default_factory=list)  # (name, size)
    min_runtime_version: str | None = None

    @property
    def custom_operators(self) -> list[str]:
        return sorted({op.custom for g in self.graphs for op in g.operators if op.custom})


@contextmanager
def mapped(path: str):
    """A read-only memory map of a model file."""
    file = Path(path)
    if not file.is_absolute() or not file.is_file():
        raise AdapterError("ARTIFACT_NOT_FOUND", "The model file was not found.")
    try:
        with open(file, "rb") as handle:
            size = handle.seek(0, 2)
            if size > MAX_FILE_BYTES:
                raise AdapterError("RESOURCE_EXHAUSTED", "The model file is too large.")
            if size < 8:
                raise corrupt("it is too short")
            data = mmap.mmap(handle.fileno(), 0, access=mmap.ACCESS_READ)
    except OSError as error:
        raise AdapterError("ARTIFACT_NOT_FOUND", "The model file could not be read.") from error
    try:
        yield data
    finally:
        try:
            data.close()
        except BufferError:  # a view is still alive; the map closes with it
            pass


def _length(value: int, limit: int, what: str) -> int:
    if value > limit:
        raise corrupt(f"it claims too many {what}")
    return value


def _text(raw) -> str:
    if raw is None:
        return ""
    return bytes(raw[:MAX_NAME]).decode("utf-8", "replace")


class _Reader:
    def __init__(self, data, schema):
        self.data = data
        self.size = len(data)
        self.schema = schema
        self.operator_names = {
            v: k for k, v in vars(schema.BuiltinOperator).items() if not k.startswith("_")
        }
        self.type_names = {
            v: k for k, v in vars(schema.TensorType).items() if not k.startswith("_")
        }
        self.option_classes = {
            schema.BuiltinOptions: self._union(schema.BuiltinOptions),
            schema.BuiltinOptions2: self._union(schema.BuiltinOptions2),
        }
        self.total_tensors = 0
        self.total_operators = 0
        self.total_io = 0
        self.total_quant = 0
        self.total_text = 0

    def _union(self, union) -> dict:
        return {v: k for k, v in vars(union).items() if not k.startswith("_") and k != "NONE"}

    def text(self, raw) -> str:
        self.total_text += 0 if raw is None else len(raw)
        _length(self.total_text, MAX_TOTAL_TEXT, "names")
        return _text(raw)

    def ints(self, getter, count: int, limit: int, what: str) -> list:
        _length(count, min(limit, self.size), what)
        self.total_io += count
        _length(self.total_io, MAX_TOTAL_IO, what)
        return [getter(i) for i in range(count)]

    def vector(self, table, field_offset: int) -> tuple[int, int]:
        """(absolute position, byte length) of a byte vector, checked against the file."""
        o = table.Offset(field_offset)
        if not o:
            return 0, 0
        start, length = table.Vector(o), table.VectorLen(o)
        if start + length > self.size:
            raise corrupt("its data runs past the end of the file")
        return start, length

    def buffer(self, model, index: int) -> tuple[int, int]:
        if index == 0:
            return 0, 0
        if index >= model.BuffersLength():
            raise corrupt("a tensor refers to a missing buffer")
        buffer = model.Buffers(index)
        offset, size = buffer.Offset(), buffer.Size()
        if offset > 1:  # data kept after the flatbuffer
            if offset + size > self.size:
                raise corrupt("its data runs past the end of the file")
            return offset, size
        return self.vector(buffer._tab, 4)

    def quantization(self, tensor) -> Quantization | None:
        q = tensor.Quantization()
        if q is None or not q.ScaleLength():
            return None
        count = _length(q.ScaleLength(), min(MAX_QUANT, self.size // 4), "scales")
        zeros = q.ZeroPointLength()
        _length(zeros, min(MAX_QUANT, self.size // 8), "zero points")
        self.total_quant += count + zeros
        _length(self.total_quant, MAX_TOTAL_QUANT, "scales")
        scale = [float(v) for v in q.ScaleAsNumpy().tolist()]
        zero = [int(v) for v in q.ZeroPointAsNumpy().tolist()] if zeros else [0] * count
        if len(zero) != count:
            zero = (zero + [0] * count)[:count]
        axis = q.QuantizedDimension() if count > 1 else None
        return Quantization(scale, zero, axis)

    def shape(self, getter, count: int) -> tuple:
        _length(count, MAX_RANK, "dimensions")
        return tuple(getter(i) for i in range(count))

    def tensor(self, model, raw, index: int) -> Tensor:
        source = self.type_names.get(raw.Type())
        if source is None:
            source = f"TYPE_{raw.Type()}"
        dtype, itemsize = TENSOR_TYPES.get(source, (source.lower(), 0))
        shape = self.shape(raw.Shape, raw.ShapeLength())
        if any(d < 0 for d in shape):
            raise corrupt("a tensor has a negative dimension")
        signature = self.shape(raw.ShapeSignature, raw.ShapeSignatureLength())
        if len(signature) != len(shape):
            signature = shape
        result = Tensor(
            name=self.text(raw.Name()),
            shape=shape,
            signature=tuple(None if d < 0 else d for d in signature),
            dtype=dtype,
            source_dtype=source,
            itemsize=itemsize,
            variable=bool(raw.IsVariable()),
            sparse=raw.Sparsity() is not None,
            quantization=self.quantization(raw),
        )
        if result.numel > MAX_NUMEL:
            raise corrupt("a tensor claims an implausible size")
        offset, length = self.buffer(model, raw.Buffer())
        if length and not result.variable:
            result.constant = True
            result.data_offset, result.data_length = offset, length
        return result

    def options(self, operator) -> list:
        """The builtin options as (name, type, value, total_items)."""
        for type_getter, getter, union in (
            (operator.BuiltinOptionsType, operator.BuiltinOptions, self.schema.BuiltinOptions),
            (operator.BuiltinOptions2Type, operator.BuiltinOptions2, self.schema.BuiltinOptions2),
        ):
            name = self.option_classes[union].get(type_getter())
            table = getter()
            cls = getattr(self.schema, f"{name}T", None) if name else None
            if table is None or cls is None:
                continue
            found = cls.InitFromBuf(table.Bytes, table.Pos)
            return [
                attribute
                for key, value in vars(found).items()
                if (attribute := self.attribute(key, value)) is not None
            ]
        return []

    def attribute(self, key: str, value):
        name = "".join(f"_{c.lower()}" if c.isupper() else c for c in key)
        enum = {
            "fusedActivationFunction": "ActivationFunctionType",
            "activationFunction": "ActivationFunctionType",
            "padding": "Padding",
            "inType": "TensorType",
            "outDataType": "TensorType",
            "inDataType": "TensorType",
            "outType": "TensorType",
        }.get(key)
        if enum and isinstance(value, int):
            names = vars(getattr(self.schema, enum))
            label = next(
                (k for k, v in names.items() if not k.startswith("_") and v == value), None
            )
            if label is not None:
                return name, "string", label, None
        if isinstance(value, bool | int):
            return name, "int", int(value), None
        if isinstance(value, float):
            return name, "float", value, None
        if isinstance(value, bytes | str):
            return name, "string", _text(value.encode() if isinstance(value, str) else value), None
        if value is None or not hasattr(value, "__len__"):
            return None
        total = _length(len(value), self.size, "option values")
        head = [v.item() if hasattr(v, "item") else v for v in value[:1000]]
        if not all(isinstance(v, int | float) for v in head):
            return None
        kind = "floats" if any(isinstance(v, float) for v in head) else "ints"
        return name, kind, head, total

    def operator(self, model, raw) -> Operator:
        index = raw.OpcodeIndex()
        if index >= model.OperatorCodesLength():
            raise corrupt("an operator has no code")
        code = model.OperatorCodes(index)
        builtin = max(code.BuiltinCode(), code.DeprecatedBuiltinCode())
        custom = None
        if builtin == self.schema.BuiltinOperator.CUSTOM:
            custom = self.text(code.CustomCode())[:200] or "unnamed"
            name = f"custom:{custom}"
        else:
            name = self.operator_names.get(builtin, f"BUILTIN_{builtin}")
        inputs = self.ints(raw.Inputs, raw.InputsLength(), MAX_IO, "operator inputs")
        outputs = self.ints(raw.Outputs, raw.OutputsLength(), MAX_IO, "operator outputs")
        options = [] if custom else self.options(raw)
        if custom and raw.CustomOptionsLength():
            options.append(("custom_options_bytes", "int", raw.CustomOptionsLength(), None))
        return Operator(name, custom, inputs, outputs, options)

    def graph(self, model, raw) -> Graph:
        count = raw.TensorsLength()
        self.total_tensors += _length(count, min(MAX_TENSORS, self.size), "tensors")
        _length(self.total_tensors, MAX_TENSORS, "tensors")
        tensors = [self.tensor(model, raw.Tensors(i), i) for i in range(count)]
        count = raw.OperatorsLength()
        self.total_operators += _length(count, min(MAX_OPERATORS, self.size), "operators")
        _length(self.total_operators, MAX_OPERATORS, "operators")
        operators = [self.operator(model, raw.Operators(i)) for i in range(count)]
        inputs = self.ints(raw.Inputs, raw.InputsLength(), MAX_IO, "inputs")
        outputs = self.ints(raw.Outputs, raw.OutputsLength(), MAX_IO, "outputs")
        for index in (*inputs, *outputs):
            if not 0 <= index < len(tensors):
                raise corrupt("it refers to a missing tensor")
        for op in operators:
            if any(not -1 <= i < len(tensors) for i in (*op.inputs, *op.outputs)):
                raise corrupt("it refers to a missing tensor")
        return Graph(self.text(raw.Name()), tensors, inputs, outputs, operators)

    def read(self) -> Model:
        root = self.schema.Model.GetRootAs(self.data, 0)
        count = _length(root.SubgraphsLength(), MAX_SUBGRAPHS, "subgraphs")
        if not count:
            raise corrupt("it has no graph")
        graphs = [self.graph(root, root.Subgraphs(i)) for i in range(count)]
        model = Model(root.Version(), self.text(root.Description()), graphs)
        for i in range(_length(root.MetadataLength(), MAX_METADATA, "metadata entries")):
            entry = root.Metadata(i)
            name = self.text(entry.Name())
            offset, length = self.buffer(root, entry.Buffer())
            model.metadata.append((name, length))
            if name == "min_runtime_version" and length <= 64:
                text = bytes(self.data[offset : offset + length]).split(b"\0")[0]
                model.min_runtime_version = text.decode("ascii", "replace")
        for i in range(_length(root.SignatureDefsLength(), MAX_SIGNATURES, "signatures")):
            raw = root.SignatureDefs(i)
            sides = []
            for getter, length in (
                (raw.Inputs, raw.InputsLength()),
                (raw.Outputs, raw.OutputsLength()),
            ):
                _length(length, MAX_IO, "signature entries")
                sides.append(
                    [(self.text(getter(j).Name()), getter(j).TensorIndex()) for j in range(length)]
                )
            model.signatures.append(
                Signature(self.text(raw.SignatureKey()), raw.SubgraphIndex(), *sides)
            )
        return model


def read_model(path: str) -> Model:
    try:
        from ai_edge_litert import schema_py_generated as schema
    except ImportError as error:
        raise AdapterError(
            "DEPENDENCY_MISSING", "LiteRT (ai-edge-litert) is not installed in the worker."
        ) from error
    with mapped(path) as data:
        if data[4:8] != IDENTIFIER:
            raise corrupt("it has no TFL3 identifier")
        try:
            return _Reader(data, schema).read()
        except AdapterError:
            raise
        except MemoryError as error:
            raise AdapterError(
                "RESOURCE_EXHAUSTED", "Not enough memory to read the model."
            ) from error
        except (
            IndexError,
            ValueError,
            TypeError,
            OverflowError,
            AttributeError,
            KeyError,
            struct.error,
            UnicodeDecodeError,
            RecursionError,
        ) as error:
            raise corrupt() from error
