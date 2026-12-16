"""The ggml tensor types: id -> name, elements per block and bytes per block
(ggml's `type_traits`), and the canonical dtype name shown in the IR."""

from dataclasses import dataclass


@dataclass(frozen=True)
class GgmlType:
    source: str  # ggml's own spelling
    block: int
    size: int
    dtype: str  # canonical name


def _type(source: str, block: int, size: int, dtype: str | None = None) -> GgmlType:
    return GgmlType(source, block, size, dtype or source.lower())


TYPES: dict[int, GgmlType] = {
    0: _type("F32", 1, 4, "float32"),
    1: _type("F16", 1, 2, "float16"),
    2: _type("Q4_0", 32, 18),
    3: _type("Q4_1", 32, 20),
    6: _type("Q5_0", 32, 22),
    7: _type("Q5_1", 32, 24),
    8: _type("Q8_0", 32, 34),
    9: _type("Q8_1", 32, 36),
    10: _type("Q2_K", 256, 84),
    11: _type("Q3_K", 256, 110),
    12: _type("Q4_K", 256, 144),
    13: _type("Q5_K", 256, 176),
    14: _type("Q6_K", 256, 210),
    15: _type("Q8_K", 256, 292),
    16: _type("IQ2_XXS", 256, 66),
    17: _type("IQ2_XS", 256, 74),
    18: _type("IQ3_XXS", 256, 98),
    19: _type("IQ1_S", 256, 50),
    20: _type("IQ4_NL", 32, 18),
    21: _type("IQ3_S", 256, 110),
    22: _type("IQ2_S", 256, 82),
    23: _type("IQ4_XS", 256, 136),
    24: _type("I8", 1, 1, "int8"),
    25: _type("I16", 1, 2, "int16"),
    26: _type("I32", 1, 4, "int32"),
    27: _type("I64", 1, 8, "int64"),
    28: _type("F64", 1, 8, "float64"),
    29: _type("IQ1_M", 256, 56),
    30: _type("BF16", 1, 2, "bfloat16"),
    34: _type("TQ1_0", 256, 54),
    35: _type("TQ2_0", 256, 66),
    39: _type("MXFP4", 32, 17),
}

# Types stored one element per block, read without dequantisation.
PLAIN = frozenset({"float32", "float16", "float64", "bfloat16", "int8", "int16", "int32", "int64"})
