"""Regenerates the synthetic ONNX fixtures. Self-made; no third-party content.

Run: runtime/.venv/bin/python runtime/fixtures/make_fixtures.py
"""

from pathlib import Path

import numpy as np
from onnx import TensorProto, helper, numpy_helper, save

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


def residual_block():
    """Convolutions, batch norm, a skip connection, reshaping and varied weights.

    Carries a doc string and metadata so the model properties have content.
    """
    rng = np.random.default_rng(7)

    def weights(name, *shape, scale=0.1):
        return numpy_helper.from_array(rng.normal(0, scale, shape).astype(np.float32), name)

    def batch_norm_weights(prefix, channels):
        return [
            numpy_helper.from_array(np.ones(channels, np.float32), f"{prefix}.scale"),
            numpy_helper.from_array(np.zeros(channels, np.float32), f"{prefix}.bias"),
            weights(f"{prefix}.mean", channels, scale=0.5),
            numpy_helper.from_array(
                np.abs(rng.normal(1, 0.1, channels)).astype(np.float32), f"{prefix}.var"
            ),
        ]

    nodes = [
        helper.make_node(
            "Conv",
            ["input", "stem.weight", "stem.bias"],
            ["stem"],
            "stem_conv",
            kernel_shape=[3, 3],
            strides=[1, 1],
            pads=[1, 1, 1, 1],
        ),
        helper.make_node(
            "BatchNormalization",
            ["stem", "bn1.scale", "bn1.bias", "bn1.mean", "bn1.var"],
            ["stem_bn"],
            "stem_bn",
            epsilon=1e-5,
        ),
        helper.make_node("Relu", ["stem_bn"], ["stem_act"], "stem_relu"),
        helper.make_node(
            "MaxPool", ["stem_act"], ["pooled"], "pool", kernel_shape=[2, 2], strides=[2, 2]
        ),
        helper.make_node(
            "Conv",
            ["pooled", "block.weight"],
            ["block_conv"],
            "block_conv",
            kernel_shape=[3, 3],
            pads=[1, 1, 1, 1],
            group=1,
            dilations=[1, 1],
        ),
        helper.make_node(
            "BatchNormalization",
            ["block_conv", "bn2.scale", "bn2.bias", "bn2.mean", "bn2.var"],
            ["block_bn"],
            "block_bn",
        ),
        helper.make_node("Add", ["block_bn", "pooled"], ["skip"], "skip_add"),
        helper.make_node("Relu", ["skip"], ["block_act"], "block_relu"),
        helper.make_node("GlobalAveragePool", ["block_act"], ["gap"], "gap"),
        helper.make_node("Flatten", ["gap"], ["flat"], "flatten", axis=1),
        helper.make_node("Gemm", ["flat", "fc.weight", "fc.bias"], ["logits_raw"], "fc", transB=1),
        helper.make_node("Softmax", ["logits_raw"], ["probs"], "softmax", axis=-1),
    ]
    graph = helper.make_graph(
        nodes,
        "residual_block",
        [value("input", ["batch", 3, 16, 16])],
        [value("probs", ["batch", 10])],
        [
            weights("stem.weight", 8, 3, 3, 3),
            weights("stem.bias", 8, scale=0.01),
            *batch_norm_weights("bn1", 8),
            weights("block.weight", 8, 8, 3, 3),
            *batch_norm_weights("bn2", 8),
            weights("fc.weight", 10, 8),
            weights("fc.bias", 10, scale=0.01),
        ],
        doc_string="A small residual block used to exercise the inspector.",
    )
    result = model(graph)
    result.doc_string = "Synthetic classifier: stem, one residual block, linear head."
    result.model_version = 3
    for key, text in (("author", "ML Studio fixtures"), ("license", "CC0-1.0")):
        entry = result.metadata_props.add()
        entry.key, entry.value = key, text
    return result


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    save(tiny_cnn(), OUT / "tiny_cnn.onnx")
    save(subgraph_and_custom_op(), OUT / "branching.onnx")
    save(residual_block(), OUT / "residual_block.onnx")
    (OUT / "corrupt.onnx").write_bytes(b"this is not an ONNX model")
