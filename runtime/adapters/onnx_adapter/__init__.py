"""ONNX adapter: reads graph metadata into the model IR. Never runs the model.

`onnx` is imported inside functions so the worker starts without it.
"""

import math
import os
from pathlib import Path

from adapters.base import AdapterInfo
from adapters.base.errors import AdapterError

IR_SCHEMA_VERSION = "1.1"
# Shape inference copies the whole model, so it is skipped for large files.
INFERENCE_LIMIT_BYTES = 64 * 1024 * 1024
MAX_LIST_ITEMS = 1000
MAX_TEXT = 4096
MAX_SUBGRAPH_DEPTH = 32
DEFAULT_DOMAIN = "ai.onnx"
# Value statistics are computed here, never in the UI, and always bounded.
STATS_EXACT_LIMIT = 4_000_000  # elements analysed exactly per tensor
STATS_PARTIAL_LIMIT = 1_000_000  # leading elements analysed for larger tensors
STATS_MODEL_BUDGET = 64_000_000  # elements analysed across the whole model
STATS_PREVIEW_VALUES = 8
MAX_DOC = 6000
MAX_SHORT_DOC = 400
MAX_METADATA_ENTRIES = 200

INFO = AdapterInfo(
    adapter_id="onnx",
    version="1.0",
    formats=("onnx",),
    capabilities=("artifact_metadata", "graph_inspection", "tensor_metadata"),
    required_dependencies=("onnx",),
    known_limitations=(
        "External tensor data files are not opened.",
        "Local functions are listed as nodes but not expanded.",
    ),
)


def _load(path: str):
    try:
        import onnx
    except ImportError as error:
        raise AdapterError(
            "DEPENDENCY_MISSING", "The 'onnx' package is not installed in the worker environment."
        ) from error

    file = Path(path)
    if not file.is_absolute() or not file.is_file():
        raise AdapterError("ARTIFACT_NOT_FOUND", "The model file was not found.")
    if file.suffix.lower() != ".onnx":
        raise AdapterError("UNSUPPORTED_FORMAT", "Only .onnx files can be imported.")
    try:
        # Explicit format: never let the extension select a text parser.
        model = onnx.load_model(file, format="protobuf", load_external_data=False)
    except MemoryError as error:
        raise AdapterError("RESOURCE_EXHAUSTED", "Not enough memory to read the model.") from error
    except OSError as error:
        raise AdapterError("ARTIFACT_NOT_FOUND", "The model file could not be read.") from error
    except Exception as error:  # protobuf raises its own DecodeError types
        raise AdapterError("ARTIFACT_CORRUPT", "The file is not a readable ONNX model.") from error
    graph = model.graph
    if model.ir_version <= 0 or not (graph.node or graph.input or graph.output):
        raise AdapterError("ARTIFACT_CORRUPT", "The file does not contain an ONNX graph.")
    return model, file.stat().st_size


def _text(value) -> str:
    if isinstance(value, bytes):
        value = value.decode("utf-8", errors="replace")
    return value if len(value) <= MAX_TEXT else value[:MAX_TEXT] + "… (truncated)"


def _number(value):
    # JSON has no NaN or infinity.
    if isinstance(value, float) and not math.isfinite(value):
        return str(value)
    return value


def _type_name(element_type: int) -> tuple[str, str]:
    """Canonical dtype name and the source dtype string."""
    from onnx import TensorProto

    try:
        source = TensorProto.DataType.Name(element_type)
    except ValueError:
        return "unknown", str(element_type)
    canonical = {
        "FLOAT": "float32",
        "DOUBLE": "float64",
        "UNDEFINED": "unknown",
    }.get(source, source.lower())
    return canonical, source


_BITS = {
    "float32": 32, "float64": 64, "float16": 16, "bfloat16": 16,
    "int64": 64, "int32": 32, "int16": 16, "int8": 8, "int4": 4,
    "uint64": 64, "uint32": 32, "uint16": 16, "uint8": 8, "uint4": 4,
    "bool": 8, "complex64": 64, "complex128": 128,
}  # fmt: skip


def _unavailable(count: int, reason: str) -> dict:
    return {"status": "unavailable", "reason": reason, "element_count": count}


def _summarise(values, count: int, status: str, reason: str | None) -> dict:
    """Statistics over finite values. `values` is a flat numpy array."""
    import numpy as np

    stats = {
        "status": status,
        "reason": reason,
        "element_count": count,
        "analyzed_count": int(values.size),
        "min": None,
        "max": None,
        "mean": None,
        "std": None,
        "nonfinite_count": 0,
        "first_values": [],
    }
    if values.dtype.kind == "c":
        # No ordering for complex numbers; keep the preview only.
        values = values.astype("complex128")
        stats["first_values"] = [str(v) for v in values[:STATS_PREVIEW_VALUES]]
        return stats
    if values.dtype.kind in "OSUV":
        return _unavailable(count, "Values of this type are not summarised.")
    stats["first_values"] = [_number(v.item()) for v in values[:STATS_PREVIEW_VALUES]]
    if values.dtype.kind == "f":
        finite = np.isfinite(values)
        stats["nonfinite_count"] = int(values.size - np.count_nonzero(finite))
        if stats["nonfinite_count"]:
            values = values[finite]
    if values.size:
        wide = values.astype("float64", copy=False)
        stats["min"] = _number(float(wide.min()))
        stats["max"] = _number(float(wide.max()))
        stats["mean"] = _number(float(wide.mean()))
        stats["std"] = _number(float(wide.std()))
    return stats


def _tensor_stats(proto, budget: list[int]) -> dict:
    """Bounded value statistics of a stored tensor, labelled exact or partial.

    `budget` is a one-item list holding the elements still allowed for the model.
    """
    from onnx import TensorProto, numpy_helper

    count = math.prod(proto.dims)
    if proto.data_location == TensorProto.EXTERNAL:
        return _unavailable(count, "The values are in an external file, which is not opened.")
    if proto.data_type == TensorProto.STRING:
        return _unavailable(count, "String tensors are not summarised.")
    if count == 0:
        import numpy as np

        return _summarise(np.zeros(0), 0, "exact", None)
    if budget[0] <= 0:
        return _unavailable(count, "Skipped to keep the import fast on a large model.")
    limit = min(STATS_EXACT_LIMIT, budget[0])
    try:
        if count <= limit:
            values = numpy_helper.to_array(proto).reshape(-1)
            budget[0] -= count
            return _summarise(values, count, "exact", None)
        head = _leading_values(proto, min(STATS_PARTIAL_LIMIT, budget[0]))
        if head is None:
            return _unavailable(count, f"Larger than {limit:,} elements; not analysed.")
        budget[0] -= head.size
        reason = f"Only the first {head.size:,} of {count:,} elements were analysed."
        return _summarise(head, count, "partial", reason)
    except Exception:  # a malformed tensor must not fail the whole import
        return _unavailable(count, "The values could not be decoded.")


def _leading_values(proto, wanted: int):
    """The first `wanted` elements of a raw-data tensor, without decoding the rest."""
    import numpy as np
    from onnx import helper

    if not proto.raw_data:
        return None
    try:
        dtype = np.dtype(helper.tensor_dtype_to_np_dtype(proto.data_type)).newbyteorder("<")
    except Exception:
        return None
    if dtype.kind not in "fiub":
        return None
    available = len(proto.raw_data) // dtype.itemsize
    return np.frombuffer(proto.raw_data, dtype=dtype, count=min(wanted, available))


def _tensor(proto, name: str | None = None, budget: list[int] | None = None) -> dict:
    """Metadata of a stored tensor. Values are never copied into the IR."""
    dtype, source = _type_name(proto.data_type)
    shape = list(proto.dims)
    bits = _BITS.get(dtype)
    result = {
        "name": name if name is not None else proto.name,
        "shape": shape,
        "dtype": dtype,
        "source_dtype": source,
        "provenance": "declared",
        "byte_size": None if bits is None else (math.prod(shape) * bits + 7) // 8,
        "external": proto.data_location == 1,
    }
    if budget is not None:
        result["stats"] = _tensor_stats(proto, budget)
    return result


def _value(info, provenance: str = "declared") -> dict:
    """A graph input, output or intermediate value."""
    kind = info.type.WhichOneof("value")
    result = {"name": info.name, "shape": None, "dtype": "unknown", "source_dtype": None}
    result["provenance"] = "unknown"
    if kind not in ("tensor_type", "sparse_tensor_type"):
        if kind:
            result["dtype"] = result["source_dtype"] = kind.removesuffix("_type")
            result["provenance"] = provenance
        return result
    tensor = getattr(info.type, kind)
    result["dtype"], result["source_dtype"] = _type_name(tensor.elem_type)
    if tensor.HasField("shape"):
        dims = []
        for dim in tensor.shape.dim:
            which = dim.WhichOneof("value")
            # int: fixed; str: symbolic (dynamic); None: unknown.
            dims.append(dim.dim_value if which == "dim_value" else dim.dim_param or None)
        result["shape"] = dims
    result["provenance"] = provenance
    return result


class _Converter:
    def __init__(self, model):
        self.model = model
        self.graphs: list[dict] = []
        self.unknown_operators: set[str] = set()
        self.external_tensors = 0
        self.unsafe_external_paths = 0
        self.local_functions = {(f.domain, f.name) for f in model.functions}
        self.stats_budget = [STATS_MODEL_BUDGET]
        self.opsets = {o.domain or DEFAULT_DOMAIN: o.version for o in model.opset_import}
        self.operators: dict[str, dict] = {}

    def graph(self, graph, graph_id: str, parent_node: str | None, depth: int, inferred) -> str:
        if depth > MAX_SUBGRAPH_DEPTH:
            raise AdapterError("ARTIFACT_CORRUPT", "Subgraphs are nested too deeply.")
        entry = {
            "id": graph_id,
            "name": graph.name,
            "parent_node": parent_node,
            "doc_string": _text(graph.doc_string),
        }
        self.graphs.append(entry)

        initializers = [_tensor(t, budget=self.stats_budget) for t in graph.initializer]
        initializers += [self._sparse(t) for t in graph.sparse_initializer]
        self._check_external(graph.initializer)
        stored = {t["name"] for t in initializers}

        # Older models also list initializers as graph inputs.
        entry["inputs"] = [_value(v) for v in graph.input if v.name not in stored]
        entry["outputs"] = [_value(v) for v in graph.output]
        entry["initializers"] = initializers

        values = {v.name: _value(v) for v in graph.value_info}
        for name, value in inferred.items() if graph_id == "main" else ():
            values.setdefault(name, value)
        produced = {name for node in graph.node for name in node.output if name}
        entry["values"] = [v for name, v in values.items() if name in produced]

        producer: dict[str, str] = {}
        entry["nodes"] = []
        for index, node in enumerate(graph.node):
            node_id = f"{graph_id}/n{index}"
            entry["nodes"].append(self._node(node, node_id, depth))
            for output in node.output:
                if output:
                    producer[output] = node_id
        entry["edges"] = [
            {"from": producer[name], "to": f"{graph_id}/n{index}", "tensor": name}
            for index, node in enumerate(graph.node)
            for name in node.input
            if name in producer
        ]
        return graph_id

    def _node(self, node, node_id: str, depth: int) -> dict:
        from onnx import defs

        domain = node.domain or DEFAULT_DOMAIN
        if (node.domain, node.op_type) in self.local_functions:
            support = "partial"
        elif defs.has(node.op_type, domain="" if domain == DEFAULT_DOMAIN else domain):
            support = "full"
        else:
            support = "unknown"
            self.unknown_operators.add(f"{domain}:{node.op_type}")
        if support == "full":
            self._document(domain, node.op_type)
        return {
            "id": node_id,
            "source_id": node.name or None,
            "name": node.name or f"{node.op_type} (unnamed)",
            "domain": domain,
            "operator": node.op_type,
            "inputs": list(node.input),
            "outputs": list(node.output),
            "attributes": [self._attribute(a, node_id, depth) for a in node.attribute],
            "support_level": support,
            "doc_string": _text(node.doc_string),
        }

    def _document(self, domain: str, operator: str) -> None:
        """Records the operator schema (documentation, formal parameters) once."""
        key = f"{domain}:{operator}"
        if key in self.operators:
            return
        from onnx import defs

        opset = self.opsets.get(domain)
        try:
            schema = (
                defs.get_schema(operator, opset, "" if domain == DEFAULT_DOMAIN else domain)
                if opset
                else defs.get_schema(operator, domain="" if domain == DEFAULT_DOMAIN else domain)
            )
        except Exception:  # no schema at this opset version
            self.operators[key] = None
            return

        def parameters(items) -> list[dict]:
            return [
                {
                    "name": p.name,
                    "option": p.option.name.lower(),
                    "description": _text(p.description)[:MAX_SHORT_DOC],
                }
                for p in items
            ]

        self.operators[key] = {
            "since_version": schema.since_version,
            "doc": _text(schema.doc.strip())[:MAX_DOC],
            "deprecated": bool(schema.deprecated),
            "inputs": parameters(schema.inputs),
            "outputs": parameters(schema.outputs),
            "attributes": {
                name: {
                    "required": bool(a.required),
                    "description": _text(a.description)[:MAX_SHORT_DOC],
                }
                for name, a in schema.attributes.items()
            },
        }

    def _attribute(self, attribute, node_id: str, depth: int) -> dict:
        from onnx import AttributeProto

        kind = AttributeProto.AttributeType.Name(attribute.type)
        result = {"name": attribute.name, "type": kind.lower()}
        if attribute.ref_attr_name:
            result["value"] = f"reference to {attribute.ref_attr_name}"
        elif kind == "FLOAT":
            result["value"] = _number(attribute.f)
        elif kind == "INT":
            result["value"] = attribute.i
        elif kind == "STRING":
            result["value"] = _text(attribute.s)
        elif kind == "TENSOR":
            result["value"] = _tensor(attribute.t, attribute.t.name, self.stats_budget)
            self._check_external([attribute.t])
        elif kind in ("FLOATS", "INTS", "STRINGS"):
            items = getattr(attribute, kind.lower())
            convert = _text if kind == "STRINGS" else _number
            result["value"] = [convert(v) for v in items[:MAX_LIST_ITEMS]]
            if len(items) > MAX_LIST_ITEMS:
                result["total_items"] = len(items)
        elif kind in ("GRAPH", "GRAPHS"):
            graphs = [attribute.g] if kind == "GRAPH" else attribute.graphs
            result["graph_ids"] = [
                self.graph(g, f"{node_id}/{attribute.name}{i}", node_id, depth + 1, {})
                for i, g in enumerate(graphs)
            ]
        else:
            # Keep the attribute visible even when its value cannot be shown.
            result["value"] = f"{kind.lower()} value is not displayed"
        return result

    def _sparse(self, sparse) -> dict:
        tensor = _tensor(sparse.values)
        tensor["shape"] = list(sparse.dims)
        tensor["source_dtype"] += " (sparse)"
        return tensor

    def _check_external(self, tensors) -> None:
        for tensor in tensors:
            if tensor.data_location != 1:
                continue
            self.external_tensors += 1
            location = next((e.value for e in tensor.external_data if e.key == "location"), "")
            normalized = os.path.normpath(location)
            if os.path.isabs(location) or normalized.split(os.sep)[0] == "..":
                self.unsafe_external_paths += 1

    def warnings(self) -> list[str]:
        found = []
        if self.unknown_operators:
            names = ", ".join(sorted(self.unknown_operators)[:20])
            found.append(
                f"{len(self.unknown_operators)} operator type(s) are not known to this "
                f"ONNX version: {names}"
            )
        if self.external_tensors:
            found.append(
                f"{self.external_tensors} tensor(s) keep their data in external files, "
                "which were not opened or checked."
            )
        if self.unsafe_external_paths:
            found.append(
                f"{self.unsafe_external_paths} external data path(s) point outside the "
                "model folder. Do not trust this model."
            )
        if self.local_functions:
            found.append(f"{len(self.local_functions)} local function(s) are not expanded.")
        return found


def _infer_shapes(model, size: int) -> tuple[dict, str | None]:
    """Inferred intermediate values, or a warning saying why there are none."""
    if size > INFERENCE_LIMIT_BYTES:
        return {}, "Shape inference was skipped because the file is large."
    try:
        from onnx import shape_inference

        inferred = shape_inference.infer_shapes(model, data_prop=True)
        return {v.name: _value(v, "inferred") for v in inferred.graph.value_info}, None
    except Exception as error:  # inference is optional; the declared graph still shows
        return {}, f"Shape inference failed ({type(error).__name__})."


def convert(path: str, infer: bool = True) -> tuple[dict, int]:
    """Returns the model IR and the file size."""
    model, size = _load(path)
    inferred, inference_warning = _infer_shapes(model, size) if infer else ({}, None)
    converter = _Converter(model)
    converter.graph(model.graph, "main", None, 0, inferred)
    warnings = converter.warnings()
    partial = bool(warnings)
    if inference_warning:
        warnings.append(inference_warning)
    return {
        "schema_version": IR_SCHEMA_VERSION,
        "model": {
            "name": model.graph.name or Path(path).stem,
            "source_format": "onnx",
            "framework": model.producer_name or None,
            "framework_version": model.producer_version or None,
            "ir_version": model.ir_version,
            "model_version": model.model_version or None,
            "doc_string": _text(model.doc_string),
            "metadata_props": {
                _text(p.key): _text(p.value) for p in model.metadata_props[:MAX_METADATA_ENTRIES]
            },
            "operators": {k: v for k, v in converter.operators.items() if v is not None},
            "opsets": converter.opsets,
            "support_level": "partial" if partial else "full",
            "warnings": warnings,
            "graphs": converter.graphs,
        },
    }, size


def inspect(path: str) -> dict:
    ir, size = convert(path, infer=False)
    model = ir["model"]
    main = model["graphs"][0]
    return {
        "format": "onnx",
        "artifact_kind": "complete" if main["initializers"] else "graph_only",
        "model_name": model["name"],
        "framework": model["framework"] or "",
        "framework_version": model["framework_version"] or "",
        "support_level": model["support_level"],
        "warnings": model["warnings"],
        "size_bytes": size,
        "node_count": sum(len(g["nodes"]) for g in model["graphs"]),
    }
