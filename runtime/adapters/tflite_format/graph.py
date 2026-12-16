"""The parsed model as model IR 1.1: operators are nodes, tensors are edges."""

from adapters.base.tensors import json_value, tensor_record
from adapters.tflite_format.flat import Model, Tensor

DOMAIN = "tflite"
MAX_LISTED_QUANT = 1024
MAX_SHOWN_CUSTOM = 5
# Operator options that name a subgraph.
SUBGRAPH_OPTIONS = frozenset(
    {
        "then_subgraph_index",
        "else_subgraph_index",
        "cond_subgraph_index",
        "body_subgraph_index",
        "init_subgraph_index",
    }
)


def tensor_names(model: Model) -> list[list[str]]:
    """A unique name for every tensor of every subgraph (files may repeat or omit them)."""
    used: set[str] = set()
    result = []
    for g, graph in enumerate(model.graphs):
        names = []
        for i, tensor in enumerate(graph.tensors):
            name = tensor.name or f"tensor_{i}"
            if name in used:
                name = f"{name}~{g}.{i}"
                while name in used:
                    name += "~"
            used.add(name)
            names.append(name)
        result.append(names)
    return result


def graph_id(index: int) -> str:
    return "main" if index == 0 else f"main/sub{index}"


def quantization_record(tensor: Tensor) -> dict | None:
    q = tensor.quantization
    if q is None:
        return None
    if q.axis is None:
        return {
            "scheme": "per_tensor",
            "scale": json_value(q.scale[0]),
            "zero_point": q.zero_point[0],
            "axis": None,
        }
    return {
        "scheme": "per_axis",
        "scale": [json_value(v) for v in q.scale[:MAX_LISTED_QUANT]],
        "zero_point": q.zero_point[:MAX_LISTED_QUANT],
        "axis": q.axis,
    }


def record(tensor: Tensor, name: str) -> dict:
    shape = tensor.shape if tensor.constant else tensor.signature
    byte_size = None
    if tensor.constant:
        byte_size = tensor.data_length
    elif tensor.itemsize and None not in shape:
        byte_size = tensor.numel * tensor.itemsize
    result = tensor_record(
        name,
        [0 if d is None else d for d in shape],
        tensor.dtype,
        tensor.source_dtype,
        byte_size,
        quantization=quantization_record(tensor),
    )
    result["shape"] = list(shape)
    return result


def _attribute(name: str, kind: str, value, total) -> dict:
    result = {"name": name, "type": kind}
    if kind == "float":
        result["value"] = json_value(value)
    elif kind == "floats":
        result["value"] = [json_value(v) for v in value]
    else:
        result["value"] = value
    if total is not None and total > len(value):
        result["total_items"] = total
    return result


def build(model: Model) -> tuple[list[dict], list[str], int]:
    """(graphs, warnings, node count)."""
    all_names = tensor_names(model)
    graphs = []
    parents: dict[int, str] = {}
    node_count = 0
    for g, graph in enumerate(model.graphs):
        names = all_names[g]
        gid = graph_id(g)
        nodes, producer = [], {}
        for n, op in enumerate(graph.operators):
            node_id = f"{gid}/n{n}"
            attributes = []
            for name, kind, value, total in op.options:
                if name in SUBGRAPH_OPTIONS and 0 < value < len(model.graphs):
                    parents.setdefault(value, node_id)
                    attributes.append(
                        {"name": name, "type": "graph", "graph_ids": [graph_id(value)]}
                    )
                else:
                    attributes.append(_attribute(name, kind, value, total))
            outputs = ["" if i < 0 else names[i] for i in op.outputs]
            nodes.append(
                {
                    "id": node_id,
                    "source_id": None,
                    "name": f"{op.name}_{n}",
                    "domain": DOMAIN,
                    "operator": op.name,
                    "inputs": ["" if i < 0 else names[i] for i in op.inputs],
                    "outputs": outputs,
                    "attributes": attributes,
                    "support_level": "unknown" if op.custom else "full",
                    "doc_string": "",
                }
            )
            for name in outputs:
                if name:
                    producer[name] = node_id
        node_count += len(nodes)
        edges = [
            {"from": producer[name], "to": node["id"], "tensor": name}
            for node in nodes
            for name in node["inputs"]
            if name in producer
        ]
        inputs = [i for i in graph.inputs]
        input_set, output_set = set(inputs), set(graph.outputs)
        records = [record(t, names[i]) for i, t in enumerate(graph.tensors)]
        graphs.append(
            {
                "id": gid,
                "name": graph.name or ("main" if g == 0 else f"subgraph {g}"),
                "parent_node": None,
                "inputs": [records[i] for i in inputs],
                "outputs": [records[i] for i in graph.outputs],
                "initializers": [
                    records[i]
                    for i, t in enumerate(graph.tensors)
                    if t.constant and i not in input_set
                ],
                "values": [
                    records[i]
                    for i, t in enumerate(graph.tensors)
                    if not t.constant and i not in input_set and i not in output_set
                ],
                "nodes": nodes,
                "edges": edges,
            }
        )
    for index, parent in parents.items():
        graphs[index]["parent_node"] = parent

    warnings = []
    custom = model.custom_operators
    if custom:
        shown = ", ".join(custom[:MAX_SHOWN_CUSTOM])
        more = f" and {len(custom) - MAX_SHOWN_CUSTOM} more" if len(custom) > 5 else ""
        warnings.append(
            f"This model uses custom operators ({shown}{more}). Their libraries are never "
            "loaded, so it may not run."
        )
    return graphs, warnings, node_count


def format_details(model: Model) -> dict:
    names = tensor_names(model)

    def side(signature, entries):
        table = names[signature.subgraph] if 0 <= signature.subgraph < len(names) else []
        return [
            {"name": name, "tensor": table[i] if 0 <= i < len(table) else None}
            for name, i in entries[:200]
        ]

    return {
        "description": model.description[:4000],
        "min_runtime_version": model.min_runtime_version,
        "subgraph_count": len(model.graphs),
        "signatures": [
            {
                "key": s.key,
                "subgraph_index": s.subgraph,
                "inputs": side(s, s.inputs),
                "outputs": side(s, s.outputs),
            }
            for s in model.signatures
        ],
        "metadata": [{"name": name[:200], "size": size} for name, size in model.metadata],
    }
