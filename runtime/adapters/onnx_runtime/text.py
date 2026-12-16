"""Text mode: tokenises with a `tokenizer.json` and fills the id inputs."""

import threading
from collections import OrderedDict
from pathlib import Path

import numpy as np

from adapters.base.errors import AdapterError
from adapters.onnx_runtime import roles
from adapters.onnx_runtime.common import (
    MAX_TENSOR_BYTES,
    MAX_TEXT_BYTES,
    MAX_TOKEN_IDS,
    as_int,
    invalid,
)
from adapters.onnx_runtime.fills import check_compatible

DEFAULT_MAX_LENGTH = 128
MAX_LENGTH_LIMIT = MAX_TOKEN_IDS
MAX_TOKENIZER_BYTES = 128 * 1024 * 1024
RETURNED_TOKENS = 1000
PADDINGS = ("longest", "max_length", "none")
_PAD_TOKENS = ("[PAD]", "<pad>", "<PAD>", "[pad]")
_TOKENIZERS: OrderedDict[tuple, object] = OrderedDict()
_LOCK = threading.Lock()


class Loaded:
    """A compiled tokenizer and the id used for padding."""

    def __init__(self, compiled, pad_id: int):
        self.compiled = compiled
        self.pad_id = pad_id

    def token(self, token_id: int) -> str | None:
        return self.compiled.id_to_token(token_id)


def load_tokenizer(path: str) -> Loaded:
    """Loads (and caches) a tokenizer.json. Only the JSON definition is read."""
    try:
        from tokenizers import Tokenizer
    except ImportError as error:
        raise AdapterError(
            "DEPENDENCY_MISSING", "The 'tokenizers' package is not installed in the worker."
        ) from error
    file = Path(path)
    if not file.is_absolute() or not file.is_file():
        raise invalid("The tokenizer file was not found.")
    stat = file.stat()
    if stat.st_size > MAX_TOKENIZER_BYTES:
        raise AdapterError("RESOURCE_EXHAUSTED", "The tokenizer file is too large.")
    key = (str(file), stat.st_mtime_ns, stat.st_size)
    with _LOCK:
        if key in _TOKENIZERS:
            _TOKENIZERS.move_to_end(key)
            return _TOKENIZERS[key]
    try:
        editable = Tokenizer.from_file(str(file))
        compiled = editable.compile()
        padding = editable.padding
    except Exception as error:
        raise invalid("The tokenizer file could not be read as a tokenizer.json.") from error
    pad_id = padding.pad_id if padding is not None else None
    for token in _PAD_TOKENS:
        if pad_id is None:
            pad_id = compiled.token_to_id(token)
    loaded = Loaded(compiled, pad_id or 0)
    with _LOCK:
        _TOKENIZERS[key] = loaded
        while len(_TOKENIZERS) > 4:
            _TOKENIZERS.popitem(last=False)
    return loaded


def _roles(inputs: list[dict]) -> dict[str, dict]:
    found: dict[str, dict] = {}
    for meta in inputs:
        role = roles.text_role(meta)
        if role and role not in found:
            found[role] = meta
    return found


def _ids_from_options(options: dict):
    ids = options["token_ids"]
    if not isinstance(ids, list) or not ids:
        raise invalid("'token_ids' must be a non-empty list of integers.")
    if len(ids) > MAX_TOKEN_IDS:
        raise AdapterError(
            "RESOURCE_EXHAUSTED", f"At most {MAX_TOKEN_IDS:,} token ids are allowed."
        )
    for item in ids:
        if isinstance(item, bool) or not isinstance(item, int):
            raise invalid("'token_ids' must contain only integers.")
    return ids


def encode(options: dict, tokenizer) -> tuple[list[int], list[str | None], list[int]]:
    """Token ids, token strings and type ids before truncation and padding."""
    if options.get("token_ids") is not None:
        ids = _ids_from_options(options)
        tokens = [tokenizer.token(i) if tokenizer else None for i in ids]
        return ids, tokens, [0] * len(ids)
    text = options.get("text")
    if not isinstance(text, str):
        raise invalid("Text mode needs 'text' (or 'token_ids').")
    pair = options.get("text_pair")
    if pair is not None and not isinstance(pair, str):
        raise invalid("'text_pair' must be a string.")
    if len(text.encode("utf-8")) + len((pair or "").encode("utf-8")) > MAX_TEXT_BYTES:
        raise AdapterError("RESOURCE_EXHAUSTED", "The text is larger than 1 MiB.")
    if tokenizer is None:
        raise invalid(
            "No tokenizer.json was found next to the model. Put one beside it, give "
            "'tokenizer_path', or send 'token_ids'."
        )
    try:
        encoding = tokenizer.compiled.encode(
            (text, pair) if pair else text, padding=None, truncation=None
        )
    except Exception as error:
        raise invalid("The text could not be tokenised with this tokenizer.") from error
    ids = list(encoding.ids)
    return ids, [tokenizer.token(i) for i in ids], list(encoding.type_ids)


def build(
    options: dict, inputs: list[dict], tokenizer_path: str | None
) -> tuple[dict[str, np.ndarray], dict, list[str]]:
    """Fills the token inputs. Returns `(feed, tokens block, notes)`."""
    found = _roles(inputs)
    if "text_ids" not in found:
        raise invalid("This model has no [batch, sequence] integer input named like input_ids.")
    notes: list[str] = []
    ids_meta = found["text_ids"]
    path = options.get("tokenizer_path") or tokenizer_path
    if path is not None and not isinstance(path, str):
        raise invalid("'tokenizer_path' must be a string.")
    tokenizer = load_tokenizer(path) if path else None
    ids, tokens, type_ids = encode(options, tokenizer)

    static = ids_meta["shape"][1] if isinstance(ids_meta["shape"][1], int) else None
    limit = options.get("max_length")
    limit = as_int(limit, "max_length", 1, MAX_LENGTH_LIMIT) if limit is not None else None
    max_length = static or limit or DEFAULT_MAX_LENGTH
    if static and limit and limit != static:
        notes.append(f"The model fixes the sequence length to {static}; 'max_length' was ignored.")
    padding = options.get("padding", "longest")
    if padding not in PADDINGS:
        raise invalid("'padding' must be longest, max_length or none.")
    if static and padding != "max_length":
        notes.append(f"The model fixes the sequence length to {static}, so the input was padded.")

    truncated = len(ids) > max_length
    ids, tokens, type_ids = ids[:max_length], tokens[:max_length], type_ids[:max_length]
    real = len(ids)
    mask = [1] * real
    pad_to = max_length if (padding == "max_length" or static) else real
    if real < pad_to:
        pad = pad_to - real
        ids = ids + [tokenizer.pad_id if tokenizer else 0] * pad
        mask = mask + [0] * pad
        type_ids = type_ids + [0] * pad
    if truncated:
        notes.append(f"The text was cut to {max_length} tokens.")

    length = len(ids)
    columns = {"text_ids": ids, "attention_mask": mask, "token_type_ids": type_ids}
    feed: dict[str, np.ndarray] = {}
    for role, values in columns.items():
        meta = found.get(role)
        if meta is None:
            continue
        dtype = "bool" if meta["dtype"] == "bool" else meta["dtype"]
        if length * 8 > MAX_TENSOR_BYTES:
            raise AdapterError("RESOURCE_EXHAUSTED", "The token tensor is too large.")
        array = np.array([values], dtype=dtype)
        check_compatible(meta, array)
        feed[meta["name"]] = array

    real_ids, real_tokens = ids[:real], tokens[:real]
    if real > RETURNED_TOKENS:
        notes.append(f"Only the first {RETURNED_TOKENS} tokens are listed in the result.")
    names = [t if t is not None else str(i) for t, i in zip(real_tokens, real_ids, strict=True)]
    block = {
        "ids": real_ids[:RETURNED_TOKENS],
        "tokens": names[:RETURNED_TOKENS],
        "truncated": truncated,
    }
    return feed, block, notes
