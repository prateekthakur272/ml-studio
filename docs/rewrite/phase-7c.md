# Phase 7c: the project as YAML files (done for the manifest and workflows)

Owner's direction: "a project is a folder with config files as a YAML DSL". Scope chosen: **the manifest and the
workflows**. Run history, registry records and the interpreter choice are kept in the project's own folder too (`storage.md`).
The reference for the files is `docs/project-file.md`.

## What changed

- **`crates/projectfile`** (new project): `projectspec.yaml` (`version`, `name`, `python.interpreter`, `sandbox`,
  `datasets`); unknown keys and wrong types are errors with line and column; `create` never replaces an existing
  file (so hand-written comments are safe); `resolve` makes full paths from relative ones (folding `.` and `..`);
  `resolve_config` turns a step's dataset name or relative path into a full path, and only for keys that are paths for
  that kind of step (for a training, `model` is an architecture).
- **`crates/workflows`:** workflows are YAML, `<project>/workflows/<name>.yaml` (was JSON hidden in
  `.mlstudio/workflows`). **The file name is the workflow name**, so the two cannot disagree. Steps are a map keyed by
  id and keep the order written. A listing returns the usable workflows **and the files that cannot be used with their
  reason and line**. `migrate_json` moves JSON files of the earlier version into YAML (the JSON is removed only after
  the YAML is written; a file whose YAML twin exists, or that cannot be read, is left alone).
- **Host:** a `manifest` module. The sandbox for notebook kernels comes from the manifest, else from an older
  `sandbox.json`; the manifest can pin the interpreter (the picker then refuses, naming the file); services, kernels
  and the language server all use `effective_interpreter`; creating a project writes `projectspec.yaml`; workflows
  resolve names and relative paths before the checks and the run; `project_manifest` reports what the file says or why
  it cannot be used.
- **UI:** a notice above the editor tabs when `projectspec.yaml` cannot be used (line, column, message, "Open file");
  it reads again when the window is focused and after saves. Workflows tab: files with problems listed, "Reload
  files". Opening a workflow saved from the app is still not an edit.

## Decisions

- **Fail loud, never default:** a broken manifest stops what depends on it. A silently defaulted sandbox would be a
  different sandbox from the one the file describes.
- **The app does not rewrite the manifest.** Only creation writes it. The cost: the interpreter picker is refused while
  the manifest pins it, instead of updating the file.
- Workflows saved from the app are rewritten in a standard layout (comments are lost); documented.
- `name` in the manifest is informational: the project list keeps its own label.

## Tests

- `crates/projectfile` 13: full and minimal manifests, typo and wrong type with line, bad YAML, value checks,
  round trip, `create` never replaces (comments survive), path folding, name/relative/`from`/architecture handling.
- `crates/workflows` 24 (8 new): YAML written readably and read back in order, hand-written files with comments,
  mistakes with their line, files saved/listed/loaded/deleted, broken files listed with reasons, bad names, JSON
  migration (twin and unreadable files untouched).
- Host 44 (+7 new): sandbox default, manifest decides with relative readable folders, older JSON still honoured,
  a broken manifest stops with its line, interpreter pinned or not, names and relative paths become full paths.
  **Real run (ignored by default, ran and passed): a project made only of `projectspec.yaml`, `data/faces` and
  `workflows/pipeline.yaml` using the dataset *name* trains with real torch and then evaluates the model it made.**
- Frontend 272 (+5): problems listed and reload, the manifest notice (hidden when fine, line shown, re-read on focus).

## Known limits

- ~~A manifest from someone else's repository can loosen the sandbox the moment you open the project.~~ Fixed in
  phase 7d (`phase-7d.md`).
- Only the manifest and workflows are files. **Run history, the model registry and the interpreter choice made in the
  app are still in the app database**, so a clone of the project does not bring its runs or registered versions.
- The manifest cannot yet describe default training settings, environments or services; no JSON Schema is published for
  editors; the editor does not validate YAML as you type (the notice appears after a save and on focus).
- The Workflows editor drops comments when saving; workflows with unusual YAML (anchors, multi-document) are not
  supported.
- Not exercised in a real window; no Windows or Linux run.
