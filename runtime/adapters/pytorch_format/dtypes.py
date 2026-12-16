"""PyTorch dtype and storage-type tables. Pure data, nothing is imported from torch."""

from dataclasses import dataclass


@dataclass(frozen=True)
class DType:
    canonical: str  # float32, bfloat16, ...
    itemsize: int
    numpy: str | None  # numpy format, None when numpy cannot hold it (bfloat16, float8)
    source: str  # torch's own spelling


def _d(canonical: str, itemsize: int, numpy: str | None) -> DType:
    return DType(canonical, itemsize, numpy, f"torch.{canonical}")


_CANONICAL = {
    "float32": _d("float32", 4, "f4"),
    "float64": _d("float64", 8, "f8"),
    "float16": _d("float16", 2, "f2"),
    "bfloat16": _d("bfloat16", 2, None),
    "int64": _d("int64", 8, "i8"),
    "int32": _d("int32", 4, "i4"),
    "int16": _d("int16", 2, "i2"),
    "int8": _d("int8", 1, "i1"),
    "uint8": _d("uint8", 1, "u1"),
    "uint16": _d("uint16", 2, "u2"),
    "uint32": _d("uint32", 4, "u4"),
    "uint64": _d("uint64", 8, "u8"),
    "bool": _d("bool", 1, "?"),
    "complex64": _d("complex64", 8, None),
    "complex128": _d("complex128", 16, None),
    "float8_e4m3fn": _d("float8_e4m3fn", 1, None),
    "float8_e5m2": _d("float8_e5m2", 1, None),
}

# torch.dtype globals (`torch.float32`, but also the aliases `torch.float`, `torch.long`...).
DTYPE_GLOBALS: dict[str, DType] = dict(_CANONICAL)
for _alias, _target in {
    "float": "float32",
    "double": "float64",
    "half": "float16",
    "long": "int64",
    "int": "int32",
    "short": "int16",
    "cfloat": "complex64",
    "cdouble": "complex128",
}.items():
    DTYPE_GLOBALS[_alias] = _CANONICAL[_target]

# Legacy typed storage classes (`torch.FloatStorage`...). None means "the tensor says".
STORAGE_GLOBALS: dict[str, DType | None] = {
    "FloatStorage": _CANONICAL["float32"],
    "DoubleStorage": _CANONICAL["float64"],
    "HalfStorage": _CANONICAL["float16"],
    "BFloat16Storage": _CANONICAL["bfloat16"],
    "LongStorage": _CANONICAL["int64"],
    "IntStorage": _CANONICAL["int32"],
    "ShortStorage": _CANONICAL["int16"],
    "CharStorage": _CANONICAL["int8"],
    "ByteStorage": _CANONICAL["uint8"],
    "BoolStorage": _CANONICAL["bool"],
    "UntypedStorage": None,
    "ComplexFloatStorage": _CANONICAL["complex64"],
    "ComplexDoubleStorage": _CANONICAL["complex128"],
    "UInt16Storage": _CANONICAL["uint16"],
    "UInt32Storage": _CANONICAL["uint32"],
    "UInt64Storage": _CANONICAL["uint64"],
}
