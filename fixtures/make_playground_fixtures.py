"""Regenerates the playground fixtures (small runnable ONNX models). Self-made, CC0.

Run: runtime/.venv/bin/python fixtures/make_playground_fixtures.py

Weights come from a seeded generator, so the files are reproducible.
"""

import json
from pathlib import Path

import numpy as np
from onnx import TensorProto, helper, numpy_helper, save
from onnx.external_data_helper import set_external_data
from tokenizers import Tokenizer, models, normalizers, pre_tokenizers

OUT = Path(__file__).resolve().parent / "playground"
FLOAT, INT64, UINT8 = TensorProto.FLOAT, TensorProto.INT64, TensorProto.UINT8


def info(name, dtype, shape):
    return helper.make_tensor_value_info(name, dtype, shape)


def weights(name, seed, shape, scale=0.5):
    data = np.random.default_rng(seed).standard_normal(shape).astype(np.float32) * scale
    return numpy_helper.from_array(data, name)


def const(name, array):
    return numpy_helper.from_array(np.asarray(array), name)


def model(graph):
    result = helper.make_model(
        graph,
        producer_name="mlstudio-fixtures",
        opset_imports=[helper.make_opsetid("", 17)],
    )
    result.ir_version = 8
    return result


def write(folder: str, name: str, onnx_model) -> Path:
    path = OUT / folder / name
    path.parent.mkdir(parents=True, exist_ok=True)
    save(onnx_model, path)
    return path


def classifier_nchw():
    """float [batch,3,32,32] -> conv -> relu -> global average pool -> gemm -> 5 logits."""
    nodes = [
        helper.make_node(
            "Conv", ["input", "cw", "cb"], ["c"], kernel_shape=[3, 3], pads=[1] * 4
        ),
        helper.make_node("Relu", ["c"], ["r"]),
        helper.make_node("GlobalAveragePool", ["r"], ["p"]),
        helper.make_node("Flatten", ["p"], ["f"]),
        helper.make_node("Gemm", ["f", "gw", "gb"], ["logits"]),
    ]
    inits = [
        weights("cw", 1, [8, 3, 3, 3]),
        weights("cb", 2, [8], 0.1),
        weights("gw", 3, [8, 5], 1.5),
        weights("gb", 4, [5], 0.1),
    ]
    graph = helper.make_graph(
        nodes,
        "classifier_nchw",
        [info("input", FLOAT, ["batch", 3, 32, 32])],
        [info("logits", FLOAT, ["batch", 5])],
        inits,
    )
    path = write("image_nchw", "classifier.onnx", model(graph))
    labels = ["ant", "bee", "cat", "dog", "eel"]
    (path.parent / "labels.txt").write_text("\n".join(labels) + "\n")


def image_nhwc_uint8():
    """uint8 [batch,16,16,3] -> mean colour -> gemm -> 4 scores."""
    nodes = [
        helper.make_node("Cast", ["pixels"], ["f"], to=FLOAT),
        helper.make_node("Mul", ["f", "scale"], ["u"]),
        helper.make_node("ReduceMean", ["u"], ["m"], axes=[1, 2], keepdims=0),
        helper.make_node("Gemm", ["m", "gw", "gb"], ["scores"]),
    ]
    inits = [
        const("scale", np.array(1 / 255, np.float32)),
        weights("gw", 5, [3, 4], 2.0),
        weights("gb", 6, [4], 0.1),
    ]
    graph = helper.make_graph(
        nodes,
        "image_nhwc_uint8",
        [info("pixels", UINT8, ["batch", 16, 16, 3])],
        [info("scores", FLOAT, ["batch", 4])],
        inits,
    )
    write("image_nhwc_uint8", "colors.onnx", model(graph))


def image_dynamic():
    """float [batch,3,height,width] with symbolic spatial dimensions."""
    nodes = [
        helper.make_node(
            "Conv", ["input", "cw", "cb"], ["c"], kernel_shape=[3, 3], pads=[1] * 4
        ),
        helper.make_node("Relu", ["c"], ["r"]),
        helper.make_node("GlobalAveragePool", ["r"], ["p"]),
        helper.make_node("Flatten", ["p"], ["f"]),
        helper.make_node("Gemm", ["f", "gw", "gb"], ["logits"]),
    ]
    inits = [
        weights("cw", 7, [4, 3, 3, 3]),
        weights("cb", 8, [4], 0.1),
        weights("gw", 9, [4, 3], 1.5),
        weights("gb", 10, [3], 0.1),
    ]
    graph = helper.make_graph(
        nodes,
        "image_dynamic",
        [info("input", FLOAT, ["batch", 3, "height", "width"])],
        [info("logits", FLOAT, ["batch", 3])],
        inits,
    )
    write("image_dynamic", "dynamic.onnx", model(graph))


VOCAB = ["[PAD]", "[UNK]", "[CLS]", "[SEP]"]
SENTIMENT = {
    "great": 2.0, "good": 1.5, "love": 1.5, "ok": 0.2, "film": 0.0, "plot": 0.0,
    "acting": 0.0, "this": 0.0, "movie": 0.0, "was": 0.0,
    "bad": -1.5, "boring": -1.0, "hate": -1.5, "terrible": -2.0,
}  # fmt: skip


def template_processor(vocab):
    def special(token):
        return {"SpecialToken": {"id": token, "type_id": 0}}

    def sequence(name, type_id=0):
        return {"Sequence": {"id": name, "type_id": type_id}}

    tokens = {
        t: {"id": t, "ids": [vocab[t]], "tokens": [t]} for t in ("[CLS]", "[SEP]")
    }
    return {
        "type": "TemplateProcessing",
        "single": [special("[CLS]"), sequence("A"), special("[SEP]")],
        "pair": [
            special("[CLS]"), sequence("A"), special("[SEP]"),
            sequence("B", 1), {"SpecialToken": {"id": "[SEP]", "type_id": 1}},
        ],
        "special_tokens": tokens,
    }  # fmt: skip


def text_classifier():
    """int64 input_ids and attention_mask [batch,sequence] -> masked mean of embeddings -> 2 logits."""
    words = list(SENTIMENT)
    vocab = {token: i for i, token in enumerate(VOCAB + words)}
    rng = np.random.default_rng(11)
    table = rng.standard_normal((len(vocab), 8)).astype(np.float32) * 0.1
    for word, value in SENTIMENT.items():
        table[vocab[word], 0] = value
    head = np.zeros((8, 2), np.float32)
    head[0] = [-1.0, 1.0]
    nodes = [
        helper.make_node("Gather", ["emb", "input_ids"], ["e"], axis=0),
        helper.make_node("Cast", ["attention_mask"], ["m"], to=FLOAT),
        helper.make_node("Unsqueeze", ["m", "last"], ["m3"]),
        helper.make_node("Mul", ["e", "m3"], ["masked"]),
        helper.make_node("ReduceSum", ["masked", "seq"], ["total"], keepdims=0),
        helper.make_node("ReduceSum", ["m", "seq"], ["count"], keepdims=1),
        helper.make_node("Max", ["count", "one"], ["safe"]),
        helper.make_node("Div", ["total", "safe"], ["mean"]),
        helper.make_node("Gemm", ["mean", "head", "bias"], ["logits"]),
    ]
    inits = [
        const("emb", table),
        const("last", np.array([-1], np.int64)),
        const("seq", np.array([1], np.int64)),
        const("one", np.array(1.0, np.float32)),
        const("head", head),
        const("bias", np.zeros(2, np.float32)),
    ]
    graph = helper.make_graph(
        nodes,
        "text_classifier",
        [info("input_ids", INT64, ["batch", "sequence"]),
         info("attention_mask", INT64, ["batch", "sequence"])],
        [info("logits", FLOAT, ["batch", 2])],
        inits,
    )  # fmt: skip
    path = write("text_classifier", "sentiment.onnx", model(graph))

    tokenizer = Tokenizer(models.WordLevel(vocab, unk_token="[UNK]"))
    tokenizer.normalizer = normalizers.Lowercase()
    tokenizer.pre_tokenizer = pre_tokenizers.Whitespace()
    # The Python TemplateProcessing constructor differs between tokenizers releases, so the
    # post-processor is set through the stable tokenizer.json format.
    definition = json.loads(tokenizer.to_str())
    definition["post_processor"] = template_processor(vocab)
    tokenizer = Tokenizer.from_str(json.dumps(definition))
    tokenizer.save(str(path.parent / "tokenizer.json"))
    config = {"model_type": "mlstudio-fixture", "id2label": {"0": "NEG", "1": "POS"}}
    (path.parent / "config.json").write_text(json.dumps(config, indent=2) + "\n")


def tensors_multi():
    """float x [batch,4] and int64 idx [batch]: y = x * table[idx]; also a row total."""
    table = np.arange(20, dtype=np.float32).reshape(5, 4) / 10
    nodes = [
        helper.make_node("Gather", ["table", "idx"], ["row"], axis=0),
        helper.make_node("Mul", ["x", "row"], ["y"]),
        helper.make_node("ReduceSum", ["y", "axis"], ["total"], keepdims=1),
    ]
    graph = helper.make_graph(
        nodes,
        "tensors_multi",
        [info("x", FLOAT, ["batch", 4]), info("idx", INT64, ["batch"])],
        [info("y", FLOAT, ["batch", 4]), info("total", FLOAT, ["batch", 1])],
        [const("table", table), const("axis", np.array([1], np.int64))],
    )
    write("tensors_multi", "gather_mul.onnx", model(graph))


def unsafe_external():
    """An initializer whose external-data location leaves the model's folder."""
    weight = numpy_helper.from_array(np.zeros(4, np.float32), "w")
    set_external_data(weight, location="../escape.bin", offset=0, length=16)
    weight.ClearField("raw_data")
    graph = helper.make_graph(
        [helper.make_node("Add", ["x", "w"], ["y"])],
        "unsafe_external",
        [info("x", FLOAT, [4])],
        [info("y", FLOAT, [4])],
        [weight],
    )
    write("unsafe_external", "escape.onnx", model(graph))


if __name__ == "__main__":
    classifier_nchw()
    image_nhwc_uint8()
    image_dynamic()
    text_classifier()
    tensors_multi()
    unsafe_external()
    print(f"wrote fixtures to {OUT}")
