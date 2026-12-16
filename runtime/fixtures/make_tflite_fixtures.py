"""Writes the TensorFlow Lite fixtures to runtime/fixtures/formats/tflite/.

The flatbuffers are assembled with the schema classes that ship inside
ai-edge-litert, so TensorFlow is not needed:

    runtime/.venv/bin/python runtime/fixtures/make_tflite_fixtures.py

Weights are seeded random numbers or hand-picked constants. Everything is
self-generated and released under CC0 1.0.
"""

import json
import shutil
from pathlib import Path

import flatbuffers
import numpy as np
from ai_edge_litert import schema_py_generated as schema

HERE = Path(__file__).resolve().parent
OUT = HERE / "formats" / "tflite"
TOKENIZER = HERE / "playground" / "text_classifier" / "tokenizer.json"

CLASSES = 4
_TYPES = {
    "float32": schema.TensorType.FLOAT32,
    "int8": schema.TensorType.INT8,
    "uint8": schema.TensorType.UINT8,
    "int32": schema.TensorType.INT32,
}
_OPTIONS = {
    "FULLY_CONNECTED": ("FullyConnectedOptions", {}),
    "SOFTMAX": ("SoftmaxOptions", {"beta": 1.0}),
    "MEAN": ("ReducerOptions", {"keepDims": False}),
    "ADD": ("AddOptions", {}),
    "MUL": ("MulOptions", {}),
    "GATHER": ("GatherOptions", {"axis": 0}),
}


class Builder:
    """A small front end for `ModelT`."""

    def __init__(self, description: str):
        self.model = schema.ModelT()
        self.model.version = 3
        self.model.description = description
        self.model.buffers = [schema.BufferT()]  # buffer 0 is always empty
        self.model.operatorCodes = []
        self.graph = schema.SubGraphT()
        self.graph.name = "main"
        self.graph.tensors = []
        self.graph.operators = []
        self.model.subgraphs = [self.graph]

    def buffer(self, data: bytes) -> int:
        buffer = schema.BufferT()
        buffer.data = np.frombuffer(data, dtype=np.uint8)
        self.model.buffers.append(buffer)
        return len(self.model.buffers) - 1

    def tensor(self, name, shape, dtype="float32", data=None, quant=None, dynamic=None) -> int:
        tensor = schema.TensorT()
        tensor.name = name
        tensor.shape = list(shape)
        tensor.type = _TYPES[dtype]
        tensor.buffer = 0 if data is None else self.buffer(np.asarray(data, dtype).tobytes())
        if dynamic is not None:
            tensor.shapeSignature = list(dynamic)
        if quant is not None:
            q = schema.QuantizationParametersT()
            scale, zero = quant[0], quant[1]
            q.scale = [float(v) for v in np.atleast_1d(scale)]
            q.zeroPoint = [int(v) for v in np.atleast_1d(zero)]
            q.quantizedDimension = quant[2] if len(quant) > 2 else 0
            tensor.quantization = q
        self.graph.tensors.append(tensor)
        return len(self.graph.tensors) - 1

    def op(self, name: str, inputs: list, outputs: list, custom: str | None = None) -> None:
        code = schema.OperatorCodeT()
        number = getattr(schema.BuiltinOperator, name)
        code.builtinCode = number
        code.deprecatedBuiltinCode = min(number, 127)
        code.customCode = custom
        code.version = 1
        self.model.operatorCodes.append(code)
        operator = schema.OperatorT()
        operator.opcodeIndex = len(self.model.operatorCodes) - 1
        operator.inputs = inputs
        operator.outputs = outputs
        if name in _OPTIONS:
            kind, values = _OPTIONS[name]
            options = getattr(schema, f"{kind}T")()
            for key, value in values.items():
                setattr(options, key, value)
            operator.builtinOptionsType = getattr(schema.BuiltinOptions, kind)
            operator.builtinOptions = options
        self.graph.operators.append(operator)

    def signature(self, inputs: dict, outputs: dict) -> None:
        def entries(mapping):
            result = []
            for name, index in mapping.items():
                entry = schema.TensorMapT()
                entry.name, entry.tensorIndex = name, index
                result.append(entry)
            return result

        signature = schema.SignatureDefT()
        signature.signatureKey = "serving_default"
        signature.subgraphIndex = 0
        signature.inputs = entries(inputs)
        signature.outputs = entries(outputs)
        self.model.signatureDefs = [signature]

    def metadata(self, name: str, data: bytes) -> None:
        entry = schema.MetadataT()
        entry.name, entry.buffer = name, self.buffer(data)
        self.model.metadata = [*(self.model.metadata or []), entry]

    def save(self, path: Path, inputs: list, outputs: list) -> None:
        self.graph.inputs, self.graph.outputs = inputs, outputs
        builder = flatbuffers.Builder(0)
        builder.Finish(self.model.Pack(builder), file_identifier=b"TFL3")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(bytes(builder.Output()))


def classifier_weights() -> tuple[np.ndarray, np.ndarray]:
    """Weights of `[mean colour] -> 4 classes`: red, green, blue, and grey."""
    weights = np.array([[8, -4, -4], [-4, 8, -4], [-4, -4, 8], [1, 1, 1]], np.float32)
    bias = np.array([0.0, 0.0, 0.0, 0.5], np.float32)
    return weights, bias


def image_float() -> None:
    weights, bias = classifier_weights()
    b = Builder("tiny float colour classifier")
    image = b.tensor("serving_default_image:0", [1, 32, 32, 3])
    axes = b.tensor("axes", [2], "int32", [1, 2])
    mean = b.tensor("pooled", [1, 3])
    w = b.tensor("dense/kernel", [CLASSES, 3], data=weights)
    bi = b.tensor("dense/bias", [CLASSES], data=bias)
    logits = b.tensor("logits", [1, CLASSES])
    scores = b.tensor("StatefulPartitionedCall:0", [1, CLASSES])
    b.op("MEAN", [image, axes], [mean])
    b.op("FULLY_CONNECTED", [mean, w, bi], [logits])
    b.op("SOFTMAX", [logits], [scores])
    b.signature({"image": image}, {"scores": scores})
    b.metadata("min_runtime_version", b"2.5.0\0")
    folder = OUT / "image_float"
    b.save(folder / "model.tflite", [image], [scores])
    (folder / "labels.txt").write_text("red\ngreen\nblue\ngrey\n")


def image_int8() -> None:
    weights, bias = classifier_weights()
    in_scale, weight_scale = 1 / 255, 8 / 127
    b = Builder("tiny int8 colour classifier")
    image = b.tensor("image", [1, 32, 32, 3], "int8", quant=(in_scale, -128))
    axes = b.tensor("axes", [2], "int32", [1, 2])
    mean = b.tensor("pooled", [1, 3], "int8", quant=(in_scale, -128))
    w = b.tensor(
        "dense/kernel",
        [CLASSES, 3],
        "int8",
        np.rint(weights / weight_scale),
        quant=(weight_scale, 0),
    )
    bi = b.tensor(
        "dense/bias",
        [CLASSES],
        "int32",
        np.rint(bias / (in_scale * weight_scale)),
        quant=(in_scale * weight_scale, 0),
    )
    logits = b.tensor("logits", [1, CLASSES], "int8", quant=(12 / 127, 0))
    scores = b.tensor("scores", [1, CLASSES], "int8", quant=(1 / 256, -128))
    b.op("MEAN", [image, axes], [mean])
    b.op("FULLY_CONNECTED", [mean, w, bi], [logits])
    b.op("SOFTMAX", [logits], [scores])
    folder = OUT / "image_int8"
    b.save(folder / "model.tflite", [image], [scores])
    (folder / "labels.txt").write_text("red\ngreen\nblue\ngrey\n")


def image_uint8() -> None:
    """uint8 pixels in, the mean colour out in the same quantisation."""
    b = Builder("uint8 mean colour")
    image = b.tensor("image", [1, 8, 8, 3], "uint8", quant=(1 / 255, 0))
    axes = b.tensor("axes", [2], "int32", [1, 2])
    mean = b.tensor("colour", [1, 3], "uint8", quant=(1 / 255, 0))
    b.op("MEAN", [image, axes], [mean])
    b.save(OUT / "image_uint8" / "model.tflite", [image], [mean])


def multi_input() -> None:
    """`x + y` and `x * gain`, with a dynamic batch and a per-axis quantised constant."""
    b = Builder("two inputs, two outputs")
    x = b.tensor("x", [1, 4], dynamic=[-1, 4])
    y = b.tensor("y", [1, 4], dynamic=[-1, 4])
    gain = b.tensor("gain", [4], data=[1.0, 2.0, 3.0, 4.0])
    total = b.tensor("sum", [1, 4], dynamic=[-1, 4])
    scaled = b.tensor("scaled", [1, 4], dynamic=[-1, 4])
    # Not used by any operator: it exists to exercise per-axis dequantisation.
    b.tensor(
        "per_axis",
        [2, 3],
        "int8",
        [[1, 2, 3], [4, 5, 6]],
        quant=([0.5, 0.25], [0, 1], 0),
    )
    b.op("ADD", [x, y], [total])
    b.op("MUL", [x, gain], [scaled])
    b.save(OUT / "multi" / "model.tflite", [x, y], [total, scaled])


def text_classifier() -> None:
    """Token ids -> embedding -> mean -> two logits, with the playground tokenizer."""
    vocabulary = json.loads(TOKENIZER.read_text())["model"]["vocab"]
    size = max(vocabulary.values()) + 1
    table = np.zeros((size, 2), np.float32)
    for word, sign in (("great", 1), ("good", 1), ("terrible", -1), ("bad", -1)):
        if word in vocabulary:
            table[vocabulary[word], 0] = sign * 4
    b = Builder("tiny sentiment classifier")
    ids = b.tensor("input_ids", [1, 1], "int32", dynamic=[1, -1])
    mask = b.tensor("attention_mask", [1, 1], "int32", dynamic=[1, -1])
    embedding = b.tensor("embedding", [size, 2], data=table)
    axes = b.tensor("axes", [1], "int32", [1])
    weights = b.tensor("kernel", [2, 2], data=[[-1, 0], [1, 0]])
    gathered = b.tensor("embedded", [1, 1, 2], dynamic=[1, -1, 2])
    pooled = b.tensor("pooled", [1, 2])
    logits = b.tensor("logits", [1, 2])
    b.op("GATHER", [embedding, ids], [gathered])
    b.op("MEAN", [gathered, axes], [pooled])
    b.op("FULLY_CONNECTED", [pooled, weights], [logits])
    folder = OUT / "text"
    b.save(folder / "model.tflite", [ids, mask], [logits])
    shutil.copyfile(TOKENIZER, folder / "tokenizer.json")
    config = {"id2label": {"0": "NEG", "1": "POS"}}
    (folder / "config.json").write_text(json.dumps(config))


def custom_op() -> None:
    b = Builder("needs an operator nobody has")
    x = b.tensor("x", [1, 2])
    y = b.tensor("y", [1, 2])
    b.op("CUSTOM", [x], [y], custom="MLStudioNoSuchOp")
    b.save(OUT / "custom_op" / "model.tflite", [x], [y])


def main() -> None:
    for build in (image_float, image_int8, image_uint8, multi_input, text_classifier, custom_op):
        build()


if __name__ == "__main__":
    main()
