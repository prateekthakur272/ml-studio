"""Dequantisation of ggml blocks in numpy, following the block layouts in
ggml-quants. Every function takes `blocks` (uint8, [n, bytes per block]) and
returns float32 [n, elements per block]."""

import numpy as np


def _half(blocks, offset: int):
    """The little-endian float16 at `offset` of every block, as float32 [n, 1]."""
    return blocks[:, offset : offset + 2].copy().view("<f2").astype(np.float32)


def _nibbles(packed):
    return (packed & 0x0F).astype(np.float32), (packed >> 4).astype(np.float32)


def q8_0(blocks):
    return _half(blocks, 0) * blocks[:, 2:34].view(np.int8).astype(np.float32)


def q4_0(blocks):
    low, high = _nibbles(blocks[:, 2:18])
    return _half(blocks, 0) * (np.concatenate([low, high], axis=1) - 8.0)


def q4_1(blocks):
    low, high = _nibbles(blocks[:, 4:20])
    return _half(blocks, 0) * np.concatenate([low, high], axis=1) + _half(blocks, 2)


def _q5_values(blocks, high_bits_at: int):
    """The 32 five-bit values of a Q5_0/Q5_1 block: a nibble plus one bit of
    the u32 that precedes the nibbles."""
    words = blocks[:, high_bits_at : high_bits_at + 4].copy().view("<u4")
    bits = ((words >> np.arange(32, dtype=np.uint32)) & 1).astype(np.float32)
    low, high = _nibbles(blocks[:, high_bits_at + 4 : high_bits_at + 20])
    return np.concatenate([low, high], axis=1) + 16.0 * bits


def q5_0(blocks):
    return _half(blocks, 0) * (_q5_values(blocks, 2) - 16.0)


def q5_1(blocks):
    return _half(blocks, 0) * _q5_values(blocks, 4) + _half(blocks, 2)


def _k_scales(blocks):
    """The eight 6-bit scales and minima packed in the 12 bytes of Q4_K/Q5_K."""
    packed = blocks[:, 4:16]
    scales = np.concatenate(
        [packed[:, 0:4] & 63, (packed[:, 8:12] & 0x0F) | ((packed[:, 0:4] >> 6) << 4)], axis=1
    )
    minima = np.concatenate(
        [packed[:, 4:8] & 63, (packed[:, 8:12] >> 4) | ((packed[:, 4:8] >> 6) << 4)], axis=1
    )
    return scales.astype(np.float32), minima.astype(np.float32)


def _k_combine(blocks, low, high):
    """`low`/`high` are [n, 4, 32]: the two halves of each 64-element group."""
    d, dmin = _half(blocks, 0), _half(blocks, 2)
    scales, minima = _k_scales(blocks)
    scale = (d * scales).reshape(-1, 4, 2, 1)
    minimum = (dmin * minima).reshape(-1, 4, 2, 1)
    values = np.stack([low, high], axis=2)
    return (scale * values - minimum).reshape(len(blocks), 256).astype(np.float32)


def q4_k(blocks):
    packed = blocks[:, 16:144].reshape(-1, 4, 32)
    low, high = _nibbles(packed)
    return _k_combine(blocks, low, high)


def q5_k(blocks):
    extra = blocks[:, 16:48].reshape(-1, 1, 32)
    packed = blocks[:, 48:176].reshape(-1, 4, 32)
    low, high = _nibbles(packed)
    shifts = np.array([0, 2, 4, 6], dtype=np.uint8).reshape(1, 4, 1)
    low = low + 16.0 * ((extra >> shifts) & 1)
    high = high + 16.0 * ((extra >> (shifts + 1)) & 1)
    return _k_combine(blocks, low, high)


def q6_k(blocks):
    n = len(blocks)
    low4 = blocks[:, 0:128].reshape(n, 2, 2, 32)  # half, byte group, l
    high2 = blocks[:, 128:192].reshape(n, 2, 32)
    scales = blocks[:, 192:208].view(np.int8).astype(np.float32).reshape(n, 2, 8)
    d = _half(blocks, 208).reshape(n, 1, 1, 1)
    parts = []
    for k, (group, nibble_shift) in enumerate(((0, 0), (1, 0), (0, 4), (1, 4))):
        low = (low4[:, :, group, :] >> nibble_shift) & 0x0F
        high = ((high2 >> (2 * k)) & 3) << 4
        parts.append((low | high).astype(np.float32) - 32.0)
    quants = np.stack(parts, axis=2)  # [n, half, k, l]
    # Scale index l // 16 + 2k within the half's eight scales.
    index = (np.arange(32) // 16)[None, :] + 2 * np.arange(4)[:, None]
    scale = scales[:, :, index]  # [n, half, k, l]
    return (d * scale * quants).reshape(n, 256).astype(np.float32)


DEQUANTISERS = {
    "q8_0": q8_0,
    "q4_0": q4_0,
    "q4_1": q4_1,
    "q5_0": q5_0,
    "q5_1": q5_1,
    "q4_k": q4_k,
    "q5_k": q5_k,
    "q6_k": q6_k,
}
