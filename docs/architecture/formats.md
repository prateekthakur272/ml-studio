# Model formats: contract

ML Studio imports, inspects and (where possible) runs several model formats.
Each format is a **format adapter** in the Python worker. This page is the
contract for adapters, for the weights-only IR, and for tensor access.

Related: `docs/architecture/playground.md` (running models), the model IR
schema in `contracts/schemas/model-ir/`.

In the proposed [binder architecture](system.md) the adapters and the contracts
on this page do not change: the `inspector` service calls them, and `inference`
calls those that can run models.

## Support matrix

| Format | Extensions | Kind | Inspect | Tensor values | Run (playground) | How it is read |
|--------|-----------|------|---------|---------------|------------------|----------------|
| ONNX | `.onnx` | complete | graph, weights metadata | initializers | yes, ONNX Runtime | protobuf |
| SafeTensors | `.safetensors` | weights only | tensor catalog, `__metadata__` | yes, lazy | no | JSON header + offsets |
| PyTorch checkpoint | `.pt` `.pth` `.bin` (zip) | weights only | tensor catalog, key structure | yes, lazy | no | static pickle reader, no code runs |
| TensorFlow Lite | `.tflite` | complete | operator graph, tensors, quantization | constant tensors | yes, LiteRT | LiteRT interpreter (flatbuffer) |
| GGUF | `.gguf` | weights only | metadata, tensor catalog, quantization | yes, lazy (dequantised on request for common types) | chat, by llama.cpp in a sandboxed process | header parser; llama.cpp only to chat |
| NumPy | `.npy` `.npz` | weights only | arrays | yes, lazy | no | header parser, pickle never allowed |
| Keras / HDF5 | `.h5` `.hdf5` `.keras` | weights only | arrays, layer list and types, optimizer and loss names | yes, lazy | no | h5py reads the arrays; the configuration is only read as text, never rebuilt into layers |

Not supported, with the reason shown to the user:

- `.pkl`, `.pickle`, `.joblib`, scikit-learn and PyTorch pickles that ask to
  run code (an `argparse.Namespace`, a model class): never opened directly. The
  importer offers **Load in the sandbox**: with the user's consent the file is
  loaded in a sandbox ([sandbox.md](sandbox.md)) and its arrays and settings are
  kept as a SafeTensors file. Full PyTorch models can also be converted to ONNX.
- TorchScript archives are recognised and reported as `complete` but only
  their stored tensors are listed; the graph and running them are not
  supported.
- TensorFlow SavedModel directories, CoreML, OpenVINO,
  TensorRT engines, JAX/Flax: recognised by name where cheap, reported as
  `UNSUPPORTED_FORMAT` with the format named.

## Detection

Detection never trusts the extension alone:

1. By extension, the adapter(s) that claim it are asked to `sniff` the file.
2. If the extension is unknown or sniffing fails, every adapter sniffs the first
   bytes (`sniff` reads at most 64 KiB).
3. Magic bytes: SafeTensors (little-endian `u64` header length, then `{`),
   PyTorch zip (`PK\x03\x04` with a `data.pkl` member), TFLite (`TFL3` at byte
   4), GGUF (`GGUF`), NPY (`\x93NUMPY`), NPZ (zip whose members end in `.npy`),
   ONNX (no magic: extension `.onnx` plus a successful parse).
4. A mismatch between extension and content reports the detected format and
   uses it (a note says so). An unrecognised file is `UNSUPPORTED_FORMAT`.

The canonical format ids are `onnx`, `safetensors`, `pytorch`, `tflite`, `gguf`,
`numpy`. They appear in `InspectArtifactResponse.format`, in the IR
(`model.source_format`) and in `supported_formats` of `GetCapabilities` (a
format is listed only if its adapter can run here; an adapter whose optional
package is missing is listed in `GetCapabilities.supported_operations` as
`format.<id>.unavailable` with the reason in the log, not as a format).

## Adapter interface

Python, in `runtime/adapters/` (see `runtime/adapters/base/`). Each format
lives in its own package exposing `ADAPTER`, an instance of a class with:

```python
class FormatAdapter(Protocol):
    id: str                     # "pytorch"
    display_name: str           # "PyTorch checkpoint"
    extensions: tuple[str, ...] # (".pt", ".pth", ".bin")

    def available(self) -> tuple[bool, str | None]: ...
        # (True, None) or (False, "why not"): dependency check, no heavy import
    def sniff(self, path: str) -> bool: ...
        # cheap, reads <= 64 KiB, never executes anything
    def inspect(self, path: str) -> dict: ...
        # the InspectArtifactResponse fields (see below)
    def convert(self, path: str) -> dict: ...
        # model IR 1.1 (see "Weights-only IR")
    def read_tensor_slice(self, path: str, name: str,
                          starts: list[int], lengths: list[int]) -> dict: ...
    def tensor_stats(self, path: str, name: str) -> dict: ...

    # Optional; only adapters that can run models:
    supports_inference: bool
    def describe_model(self, path: str) -> dict: ...       # playground signature
    def run_inference(self, path: str, mode: str, options: dict,
                      image: bytes, provider: str) -> dict: ...
    def stream_camera(...): ...                              # as playground.md
```

Errors are `AdapterError(code, message)` with the existing codes plus
`UNSAFE_FORMAT_REQUIRES_CONSENT`. Messages are written for users and never
contain file contents, stack traces or tensor values.

`runtime/adapters/registry.py` discovers adapters from a fixed list of module
names (a module that fails to import is skipped and logged once), detects the
format for a path, and is what `server.py` calls for `InspectArtifact`,
`GetGraph`, `ReadTensorSlice`, `GetTensorStats`, `DescribeModel`,
`RunInference` and `StreamCamera`. Adapters are never imported at worker
start-up; they are imported on first use.

### `inspect` fields

`format`, `artifact_kind` (`complete` | `graph_only` | `weights_only`),
`model_name`, `framework` (producer, may be empty), `framework_version`,
`support_level` (`full` | `partial`), `warnings` (strings), `size_bytes`,
`node_count` (0 for weights-only), plus a `tensor_count` carried in
`warnings`-free form by the IR (not in the proto).

## Weights-only IR

`GetGraph` returns the model IR (version 1.1, additive changes only). For a
weights-only artifact:

- `model.graphs` has one graph, `id: "main"`, `nodes: []`, `edges: []`,
  `inputs: []`, `outputs: []`.
- `graph.initializers` lists **every tensor** as a tensor record:
  `{"name", "shape": [ints], "dtype", "source_dtype", "provenance": "declared",
  "byte_size", "external": false}`. `dtype` is the canonical name
  (`float32`, `float16`, `bfloat16`, `int64`, ..., plus for GGUF quantised types
  the name such as `q4_k`); `source_dtype` is the format's own spelling.
  For quantised tensors `byte_size` is the stored size and `shape` is the
  logical shape.
- Tensors are in file order. More than 200,000 tensors: the list is cut, and
  `model.warnings` says how many were left out.
- `model.format_details` (new, optional object) holds format-specific facts, all
  bounded and JSON-safe:
  - safetensors: `metadata` (the `__metadata__` string map, <= 200 entries).
  - pytorch: `layout` (`state_dict` | `nested_state_dict` | `torchscript` |
    `checkpoint` (dict with `model_state_dict`/`state_dict`/`optimizer`...)),
    `top_level_keys`, `non_tensor_entries` (counts and simple scalar values such
    as `epoch`, <= 100), `archive_name`, `byte_order`.
  - gguf: `version`, `alignment`, `metadata` (key-value pairs, <= 500 entries,
    strings cut at 500 chars, arrays summarised as `{"type", "length"}`),
    `architecture`, `quantization_summary` (tensor count per type).
  - numpy: `members` for `.npz`.
  - tflite: `description`, `min_runtime_version`, `subgraph_count`,
    `signatures`, `metadata` entries.
- `model.support_level` is `partial` and a warning explains whenever part of the
  file could not be read.

For a graph format (TFLite) `nodes` are operators (`operator` = builtin name or
`custom:<code>`, `domain` = `tflite`, attributes from the operator's options,
`inputs`/`outputs` = tensor names), `initializers` are constant tensors, and
`values` hold activation tensors with shapes, dtypes and quantization
parameters (`scale`, `zero_point` as extra optional fields `quantization` on the
tensor record). Subgraphs become additional graphs with `parent_node`.

Tensor records gain two optional fields (additive): `quantization`
(`{"scheme", "scale", "zero_point", "axis"}`) and `group` (dotted prefix of the
name, for display).

## Tensor access RPCs

```
rpc ReadTensorSlice(ReadTensorSliceRequest) returns (ReadTensorSliceResponse);
rpc GetTensorStats(GetTensorStatsRequest)  returns (GetTensorStatsResponse);
```

`ReadTensorSlice`: `path`, `tensor_name`, `starts[]`, `lengths[]` (one per
dimension; empty arrays mean "from the start, the first up to the limit in
row-major order"). Returns `dtype`, `shape` of the slice, `values_json` (a flat
JSON array in row-major order), `exact` (false when values were converted), and
`note`. Limits: **at most 4096 elements** per call; a larger request fails with
`INVALID_REQUEST`; out-of-range starts/lengths fail with `INVALID_REQUEST`.
Integers are exact JSON integers (int64 stays exact), floats are numbers
(non-finite as the strings `"nan"`, `"inf"`, `"-inf"`), `bool` is true/false,
float16/bfloat16 are converted to float and `exact` is false only if the value
could not be represented. Quantised GGUF blocks are dequantised on request for
the common types (F32, F16, BF16, Q8_0, Q4_0, Q4_1, Q5_0, Q5_1, Q4_K, Q5_K,
Q6_K); other types return `INVALID_REQUEST` "values for <type> are not
supported" while metadata stays available.

`GetTensorStats`: `stats_json` with `{"min","max","mean","std","nan_count",
"inf_count","zero_count","element_count","exact","sampled_elements"}`.
Computed in chunks of at most 4M elements without loading the tensor whole;
exact up to 64M elements, above that over a strided sample with
`"exact": false`. Cancellation: the RPC checks `context.is_active()` between
chunks.

Everything is read lazily from the file: never the whole file in memory. A
header or table larger than the limits below is refused, not truncated
silently.

## Limits and safety (every adapter)

| Limit | Value |
|-------|-------|
| SafeTensors header | 100 MiB, offsets validated (non-overlapping, in range, contiguous) |
| Tensors listed | 200,000 |
| Zip members read | only named members; archive entries <= 1,000,000; a member over 16 GiB or a compression ratio over 1,000:1 for non-tensor members is refused |
| Pickle stream (`data.pkl`) | <= 64 MiB, opcode count <= 20,000,000, memo size bounded |
| GGUF metadata entries | 100,000 read, 500 returned; string <= 1 MiB; tensors <= 200,000; offsets within file |
| NPY header | <= 1 MiB; object dtype refused (`ARTIFACT_CORRUPT`, "contains Python objects") |
| Slice | 4096 elements |
| Stats | exact <= 64M elements |

### PyTorch: the restricted pickle reader

`.pt`/`.pth`/`.bin` zip archives contain `data.pkl` (a pickle) plus
`data/<n>` tensor storages. **The pickle is never executed.** The adapter walks
the pickle opcodes with its own reader:

- `GLOBAL`/`STACK_GLOBAL` names are checked against an allow-list:
  `collections.OrderedDict`, `torch._utils._rebuild_tensor_v2`,
  `torch._utils._rebuild_parameter`, `torch._utils._rebuild_parameter_with_state`
  (state ignored), `torch.FloatStorage`/`HalfStorage`/`BFloat16Storage`/
  `DoubleStorage`/`LongStorage`/`IntStorage`/`ShortStorage`/`CharStorage`/
  `ByteStorage`/`BoolStorage`/`UntypedStorage`, `torch.Size`, `torch.float32`-style
  dtype globals, and `torch._utils._rebuild_qtensor` is **not** allowed.
- Allowed globals produce inert placeholder objects that record their
  arguments (shape, stride, offset, storage key, dtype); nothing is called.
- `REDUCE`/`BUILD`/`NEWOBJ` on any global outside the allow-list, or any
  `GLOBAL` such as `os.system`, `builtins.eval`, `subprocess.*`, `__main__.*`,
  makes the file **unsafe**: `UNSAFE_FORMAT_REQUIRES_CONSENT` with a message
  such as "This file asks Python to run code ('os.system'). It was not
  loaded." The first 5 offending global names are included (names only).
- A `__main__.Net`-style global (a pickled model object) gets the dedicated
  message "This is a full pickled model; reading it would run its Python code.
  Export the weights with `torch.save(model.state_dict(), ...)` or to
  SafeTensors."
- `persistent_load` (`BINPERSID`) is how storages are referenced; it yields a
  placeholder `(storage_type, key, location, numel)`.

Tensor values are read straight from the zip member for the storage key
(stored uncompressed in practice; deflated members are streamed and bounded).
Legacy (non-zip) PyTorch files are `UNSUPPORTED_FORMAT` with an explanation.

## Playground per format

`DescribeModel` and `RunInference` dispatch through the registry. Adapters
with `supports_inference` share the playground JSON contract; the modes and
options are identical, and `signature.capabilities` says what works. TFLite
reuses the image, text and tensor helpers of `adapters/onnx_runtime/`.
Formats without inference return `UNSUPPORTED_FORMAT` ("<format> files cannot
be run here yet; open the Tensors tab to inspect the weights").

## Converting pickled models

A full pickled model is still refused. For a whole model the import dialog offers **Convert to ONNX**, and nothing
runs until the user confirms. A file that asks for anything else (`os.system`,
for instance) is not offered. The runtime runs the task
`convert.pytorch_to_onnx` with `{source, output_dir, input_shape?,
allow_code_execution: true}`; the completed event carries `output`.
The converter takes the module itself or the one inside a training checkpoint.
Libraries in `EXPORTERS` (`scripts/export.py`, Ultralytics if installed) export
their own models; everything else uses `torch.onnx` and needs `input_shape`. The
model's class definitions must be importable in the project's environment.

The task config also carries `project` (the project folder). The script runs on
**the project's own Python** (`<project>/.mlstudio/python/.venv`): there is no
separate converter environment, and no PyTorch or Ultralytics ships with the
app. If the project lacks a needed package, or has no environment yet, the task
fails with a message that points to the Python packages screen.

It runs on a copy of the file, confined by `runtime/services/sandbox.py`: no
network, writes only in its work folder, no reading under the home folder
except what it needs to start. macOS uses `sandbox-exec`, Linux `bwrap` when
present; **Windows runs it unconfined**. A sandbox reduces what a hostile file
can do and is not a guarantee.
