"""Regenerates the synthetic ONNX fixtures. Self-made; no third-party content.

Run: runtime/.venv/bin/python fixtures/make_fixtures.py
"""

from pathlib import Path

from onnx import TensorProto, helper, save

OUT = Path(__file__).resolve().parent / "onnx"
FLOAT = TensorProto.FLOAT


def value(name, shape):
    return helper.make_tensor_value_info(name, FLOAT, shape)


def zeros(name, shape):
    size = 1
    for dim in shape:
        size *= dim
    return helper.make_tensor(name, FLOAT, shape, [0.0] * size)


def model(graph):
    result = helper.make_model(
        graph, producer_name="mlstudio-fixtures", opset_imports=[helper.make_opsetid("", 17)]
    )
    result.ir_version = 8
    return result


def tiny_cnn():
    """Dynamic batch size, weights, and shapes left for inference."""
    nodes = [
        helper.make_node(
            "Conv", ["input", "w", "b"], ["c"], "conv", kernel_shape=[3, 3], pads=[1, 1, 1, 1]
        ),
        helper.make_node("Relu", ["c"], ["r"], "relu"),
        helper.make_node("GlobalAveragePool", ["r"], ["p"], "pool"),
        helper.make_node("Flatten", ["p"], ["f"], "flatten"),
        helper.make_node("Gemm", ["f", "fw"], ["logits"], "head"),
    ]
    return model(
        helper.make_graph(
            nodes,
            "tiny_cnn",
            [value("input", ["batch", 3, 8, 8])],
            [value("logits", ["batch", 2])],
            [zeros("w", [4, 3, 3, 3]), zeros("b", [4]), zeros("fw", [4, 2])],
        )
    )


def subgraph_and_custom_op():
    """An If node with two subgraphs, followed by an unknown operator."""

    def branch(name, op):
        return helper.make_graph(
            [helper.make_node(op, ["x"], [name + "_out"], name)],
            name,
            [],
            [value(name + "_out", [2])],
        )

    nodes = [
        helper.make_node(
            "If",
            ["flag"],
            ["y"],
            "choose",
            then_branch=branch("then", "Abs"),
            else_branch=branch("else", "Neg"),
        ),
        helper.make_node("Mystery", ["y"], ["z"], "custom", domain="com.example", alpha=0.5),
    ]
    graph = helper.make_graph(
        nodes,
        "branching",
        [helper.make_tensor_value_info("flag", TensorProto.BOOL, []), value("x", [2])],
        [value("z", [2])],
    )
    result = model(graph)
    result.opset_import.append(helper.make_opsetid("com.example", 1))
    return result


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    save(tiny_cnn(), OUT / "tiny_cnn.onnx")
    save(subgraph_and_custom_op(), OUT / "branching.onnx")
    (OUT / "corrupt.onnx").write_bytes(b"this is not an ONNX model")
