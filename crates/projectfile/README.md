# projectfile

A project is a folder, and its definition is one JSON file in it. This crate reads, checks and writes `projectspec.json`, the
file at the project's root (the whole layout is in `docs/project-structure.md`):

```json
{
  "version": 1,
  "name": "Faces",
  "description": "Finds faces",
  "python": { "version": "3.12", "interpreter": ".venv/bin/python" },
  "preferences": { "default_format": "onnx", "show_warnings": true, "auto_fit_on_open": true, "copy_external_data": false },
  "sandbox": { "network": false, "readable": ["data"] },
  "mounts": {
    "datasets": ["/data/coco", { "name": "faces", "path": "data/faces" }],
    "dir": ["/data/samples"]
  },
  "artifacts": {
    "models": ["artifacts/models/net.onnx"],
    "weights": ["artifacts/weights/resnet.safetensors"]
  }
}
```

- Unknown keys are **errors**, not ignored (a typo in `"netwrok"` must not silently leave the network closed). Errors say the
  line and column.
- What the project **asks for** (`python.interpreter`, `sandbox`, and mounts outside the project) is `Manifest::grants()`; its
  fingerprint is what a person approves. `description`, `python.version`, `preferences`, `artifacts` and mounts inside the
  project ask for nothing.
- Relative paths are relative to the project folder; `resolve_config` turns a workflow step's dataset name or relative path into
  a full path, so a workflow written on one machine runs from a clone on another.
- A mount's name is its folder's name unless the entry is `{ "name", "path" }`.
- `artifacts` lists files inside the project, relative to it.
- `create` makes a first file and **never replaces one**. `update` changes the file that is there, whole-or-nothing, and
  refuses (changes nothing) when the file cannot be read or what results is not valid; the app uses it for `description`,
  `python.version`, `preferences`, `mounts` and `artifacts`, never for what the project asks for.
