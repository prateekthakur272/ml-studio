# projectfile

A project is a folder, and its definition is YAML in that folder. This project reads and checks
`mlstudio.yaml`, the manifest at the project's root:

```yaml
version: 1
name: Faces                       # informational
python:
  interpreter: .mlstudio/python/.venv/bin/python   # relative to the project, or absolute
sandbox:
  network: false                  # may notebook kernels use the network?
  readable: [data]                # more folders kernels may read (the project itself is always writable)
datasets:                         # names to use in workflows instead of paths
  faces: data/faces
```

- Unknown keys are **errors**, not ignored (a typo in `netwrok:` must not silently leave the network closed).
- Errors say the line and column.
- Relative paths are relative to the project folder; `resolve_config` turns a workflow step's dataset name or
  relative path into a full path, so a workflow written on one machine runs from a clone on another.
- Nothing here writes the file except `create`, which makes a first manifest and **never replaces one**: the app does
  not rewrite a manifest someone wrote by hand (their comments would be lost).
