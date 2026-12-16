# Model playground: contract

The playground lets a user run an imported ONNX model on their own input
inside the IDE. This page is the contract between the Python worker and the
Flutter app. Both sides are written against it.

Inference is always started by an explicit user action. Nothing here runs
during import or graph inspection. Models run in ONNX Runtime inside the worker
process; no Python code from a model is executed, and custom-operator
libraries are never loaded.

> In the proposed [binder architecture](system.md) the JSON contracts below do
> not change. `DescribeModel`, `RunInference` and `StreamCamera` move to a
> process per model, and camera capture moves to its own service
> ([services.md](services.md)).

## Principles

- **Generic first.** The worker reads the model's signature and *suggests* a
  mode. The user can always pick any mode, and the `tensors` mode works for any
  model.
- **Bounded.** Inputs, outputs and previews have hard limits (below). Output
  tensors are summarised (statistics and the first values), never sent whole.
- **Honest.** Statistics are exact over the returned tensor; anything cut or
  approximated is flagged. Warnings are listed, never hidden.
- **Safe.** A model whose external-data paths leave its folder is refused. The
  worker reports a coded error instead of a stack trace.

## RPCs

See `proto/mlstudio/runtime/v1/runtime.proto`.

| RPC | Purpose |
|-----|---------|
| `DescribeModel(path)` | Signature JSON (below). Cheap: reads the model, opens a session, runs nothing. |
| `RunInference(path, mode, options_json, image, provider)` | One run. Returns result JSON. |
| `ListCameras()` | Cameras the worker can open, or why none. |
| `StreamCamera(path, camera_index, options_json, provider, max_fps)` | Server stream of frames and predictions until cancelled. |

Errors use the existing mechanism: a gRPC status with the trailing metadata
`x-mlstudio-error-code` set to one of the section 14 codes (`ARTIFACT_NOT_FOUND`,
`ARTIFACT_CORRUPT`, `INVALID_REQUEST`, `DEPENDENCY_MISSING`,
`DEVICE_UNAVAILABLE`, `RESOURCE_EXHAUSTED`, `UNSUPPORTED_FORMAT`,
`INTERNAL_ERROR`) and a user-facing message.

Capabilities advertised in `GetCapabilities.supported_operations` (a feature is
listed only if its packages import):

- `inference.run` (onnxruntime and numpy)
- `inference.image` (adds pillow)
- `inference.text` (adds tokenizers)
- `inference.camera` (adds opencv)

## Signature JSON (`DescribeModelResponse.signature_json`)

```json
{
  "schema_version": "1.0",
  "model": {"name": "resnet", "path": "/abs/model.onnx", "size_bytes": 102400},
  "inputs":  [{"name": "input", "dtype": "float32",
               "shape": ["batch", 3, 224, 224], "role_hint": "image"}],
  "outputs": [{"name": "logits", "dtype": "float32", "shape": ["batch", 1000]}],
  "providers": ["CPUExecutionProvider", "CoreMLExecutionProvider"],
  "suggested_mode": "image",
  "image": {"input": "input", "layout": "NCHW", "channels": 3,
            "height": 224, "width": 224, "dtype": "float32"},
  "text": null,
  "labels": {"path": "/abs/labels.txt", "count": 1000},
  "capabilities": {"image": true, "text": true, "camera": true, "tensors": true},
  "warnings": []
}
```

- `shape` entries are an integer (fixed), a string (symbolic), or `null`
  (unknown), as in the model IR.
- `dtype` is the canonical lowercase name (`float32`, `float16`, `int64`,
  `int32`, `uint8`, `bool`, `string`, ...).
- `role_hint` is one of `image`, `text_ids`, `attention_mask`,
  `token_type_ids`, `other`. It is a heuristic from names, dtypes and shapes.
- `suggested_mode` is `image` (one float/uint8 input of rank 4 with a channel
  dimension of 1 or 3), `text` (an integer `[batch, sequence]` input named like
  `input_ids`), or `tensors` otherwise.
- `image` is non-null when an image-like input exists. `height`/`width` are
  `null` when dynamic (the user must supply them).
- `text` is non-null when token-id inputs exist:
  `{"input_ids": "input_ids", "attention_mask": "attention_mask"|null,
  "token_type_ids": "token_type_ids"|null, "max_length": 128|null,
  "tokenizer_path": "/abs/tokenizer.json"|null, "labels": ["NEG","POS"]|null}`.
  `tokenizer_path` is found next to the model (`tokenizer.json`); `labels` come
  from `id2label` in a `config.json` next to the model.
- `labels` describes an optional `labels.txt`/`classes.txt` beside the model
  (one label per line).
- `capabilities` reports which modes this worker can serve for this model.

## Run options (`RunInferenceRequest.options_json`)

### `mode = "image"` (the image is in `RunInferenceRequest.image`)

```json
{
  "input": "input",                      // optional; defaults to signature.image.input
  "layout": "NCHW",                      // "NCHW" | "NHWC"; default from signature
  "height": 224, "width": 224,           // required when the model has dynamic sizes
  "resize": "stretch",                   // "stretch" | "crop" (resize shortest side, centre crop) | "letterbox"
  "channel_order": "rgb",                // "rgb" | "bgr"
  "grayscale": false,                    // forced when channels == 1
  "normalize": {"preset": "imagenet"},   // "none" (0..255) | "unit" (0..1) | "imagenet" | "minus1_1" | "custom"
                                         // custom: {"preset": "custom", "scale": 0.0039215, "mean": [..], "std": [..]}
  "top_k": 5,
  "labels": ["cat", "dog"],              // optional; overrides labels.txt
  "other_inputs": {"name": {"fill": "zeros"}}   // optional fills for extra model inputs (tensors-mode syntax)
}
```

`uint8` model inputs receive the resized 0..255 pixels unnormalised.

### `mode = "text"`

```json
{
  "text": "this movie was great",
  "text_pair": null,
  "token_ids": null,                     // list of ints; when set the tokenizer is bypassed
  "tokenizer_path": "/abs/tokenizer.json",   // optional; defaults to signature.text.tokenizer_path
  "max_length": 128,
  "padding": "longest",                  // "longest" | "max_length" | "none"
  "top_k": 5,
  "labels": ["NEG", "POS"],              // optional; overrides config.json id2label
  "other_inputs": {}
}
```

The worker fills `input_ids`, `attention_mask` and `token_type_ids` from the
signature's text roles (int64 unless the model says int32). Inputs it cannot
fill must be given in `other_inputs`, otherwise the call fails with
`INVALID_REQUEST` naming them.

### `mode = "tensors"`

```json
{
  "inputs": {
    "x": {"fill": "random_normal", "shape": [1, 16], "seed": 0},
    "mask": {"fill": "ones"},
    "ids": {"fill": "values", "values": [[1, 2, 3]]},
    "scale": {"fill": "constant", "value": 0.5}
  },
  "top_k": 5
}
```

`fill` is `zeros`, `ones`, `random_normal`, `random_uniform`, `constant`
(needs `value`) or `values` (needs `values`, a nested list). `shape` is needed
for each symbolic or unknown dimension and defaults to the model's static
shape; a missing symbolic dimension defaults to `1`. The dtype is the model's.

## Result JSON (`RunInferenceResponse.result_json`)

```json
{
  "schema_version": "1.0",
  "provider": "CPUExecutionProvider",
  "timings_ms": {"preprocess": 1.2, "inference": 5.3, "postprocess": 0.4, "total": 7.0},
  "inputs":  [{"name": "input", "dtype": "float32", "shape": [1, 3, 224, 224]}],
  "outputs": [{
    "name": "logits", "dtype": "float32", "shape": [1, 1000],
    "stats": {"min": -3.1, "max": 9.2, "mean": 0.0, "std": 1.4,
              "nan_count": 0, "inf_count": 0, "exact": true},
    "first_values": [0.1, -0.2],
    "values_truncated": true
  }],
  "predictions": [{
    "output": "logits", "kind": "classification", "softmax_applied": true,
    "top_k": [{"index": 281, "label": "tabby cat", "score": 0.82}]
  }],
  "tokens": {"ids": [101, 2023], "tokens": ["[CLS]", "this"], "truncated": false},
  "notes": ["scores were softmaxed because the output did not sum to 1"]
}
```

- `stats` are over the whole returned tensor (`exact: true`); for tensors over
  the statistics limit the worker computes over the first 16M elements and sets
  `"exact": false` and a note.
- `first_values` has at most 32 values (flattened). Non-finite values are
  encoded as the strings `"nan"`, `"inf"`, `"-inf"`.
- `predictions` has one entry per output that looks like class scores
  (rank 1, or rank 2 with batch 1, last dimension >= 2): `kind` is
  `classification`. `softmax_applied` is true when scores were not already
  probabilities. `label` is omitted when there are no labels.
- `tokens` is present only in text mode.
- Output dtypes that cannot be summarised (`string`, sequences, maps) appear
  with `shape`, `dtype`, `stats: null` and `first_values` as strings when
  possible.

## Camera

`ListCameras` returns `cameras: [{index, name}]` and, when empty, a `problem`
sentence ("The camera package is not installed in the worker", "Camera access
was denied. Allow it in System Settings > Privacy & Security > Camera").

`StreamCamera` repeats until the client cancels: grab a frame, run image-mode
preprocessing with `options_json`, run the model, send
`CameraFrame{jpeg, result_json, timestamp_unix_ms}`. `jpeg` is the frame as
shown to the model (resized so the longest side is at most 640, quality 70).
`result_json` carries `provider`, `timings_ms` and `predictions` only (no
output statistics) to keep frames small. If a frame fails, send
`CameraFrame{error}` and continue. The worker never queues frames: if the
client is slower than the model it drops frames and keeps the latest. The camera
is released when the call ends, whether by cancel, error or worker shutdown.

## Limits

| Limit | Value |
|-------|-------|
| Encoded image | 25 MiB |
| Decoded image | 64 megapixels |
| Text input | 1 MiB |
| Token ids | 100,000 |
| Fed tensor, each | 256 MiB |
| Values given inline (`fill: values`) | 1,000,000 elements |
| `first_values` | 32 |
| Camera frame rate | at most 30 fps requested, 10 fps default |
| Sessions cached in the worker | 2 (least recently used) |

## Security

- Sessions are created from the file the user imported, with the default
  session options: no custom-op libraries, no profiling file output.
- Before a session is created the worker checks the model's external-data
  locations. If any resolves outside the model's folder the call fails with
  `ARTIFACT_CORRUPT` ("This model refers to files outside its folder").
- Model files are never modified. Inputs are never written to disk.
- Images are decoded with Pillow with its decompression-bomb guard on.
