# Python packages and the project interpreter

The interpreter belongs to the **project**; the runtime is ML Studio's own code
and uses it (D-049).

- Each project has a uv project in `<project>/.mlstudio/python/`: `pyproject.toml`,
  `uv.lock`, `uv.toml` (the project's own uv configuration, e.g. package
  indexes) and `.venv`. There is no app-wide environment.
- Only the Python *interpreter download* is shared between projects (managed
  Pythons in the app's folder); uv never uses a system Python unless the user
  picks one for notebooks.
- Runtime code that needs the interpreter (`runtime/scripts/`: export, train,
  load_pickle; notebook kernels) runs on the project's `.venv`, sandboxed per
  project (`sandbox.md`). A missing package or environment is reported with a
  pointer to this screen.

## The screen

Header with the interpreter path; **Create environment** (optionally with
common extras); search (PyPI exact-name lookup plus a curated list); add a
package as `name` or `name>=version`; installed list showing direct packages
and dependencies; remove; progress with cancel; a banner offering to restart
running kernels after a change; **Package sources** edits the project's
`uv.toml`.

## Runtime tasks

`project_env.sync|add|remove|list|search`, each with `project` in its config.
Requirements are validated (a name with an optional version; no URLs or flags);
`ipykernel` cannot be removed; one change at a time per project (lock).

## ML Studio's libraries (D-050)

The services themselves run on this environment, so it must hold the libraries
they import (grpcio, protobuf, onnx, onnxruntime, opencv, h5py, jupyter-client,
tokenizers...). They are listed in the runtime's `pyproject.toml` (a release has
`runtime-requirements.txt` made from it) and written into the project's
`dependencies` between `# >>> ML Studio runtime` and `# <<<` markers on every
sync. Edit around the block, not inside it: it is rewritten. The Packages screen
shows these as *part of ML Studio's runtime* and does not offer to remove them
(`project_env.remove` refuses them too).

`llama-cpp-python` is not in the block: PyPI has only its source, so adding it
(search for it in Python packages) passes the project's published-wheels index to
`uv add`. Language models need it.

A project without an environment has no services: calls fail with
`PROJECT_ENV_MISSING` and a message that points to this screen. Making the
environment is the one thing the app-wide process still does
(`x-mlstudio-scope: app`).
