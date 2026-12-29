# Phase 5: notebooks and the dataset explorer (done)

## Dataset explorer

- **A new Python service (`TableService`, role `tables`)** in `runtime/`, contract `contracts/.../table.proto`:
  describe, read a page, profile. DuckDB (and PyArrow for Arrow files) query the file **in place**; only a page of
  rows (at most 1,000) ever crosses to the app. Formats: CSV, TSV, Parquet, JSON, JSON Lines, Arrow (file and stream).
  Excel is refused with a message that says to save the sheet as CSV.
- **No query text from the client.** The client sends a sort and filters (eq, ne, lt, le, gt, ge, contains,
  starts with, missing, present) and a search; the worker checks every column against the file's own schema, binds every
  value as a parameter, and compares in the column's own type. DuckDB is also told it may read only that one file and
  not change that (`allowed_paths`, external access off, configuration locked): a test confirms it cannot read another
  file or turn access back on. Values that look like SQL, odd column names and paths with quotes are tested.
- **Profile:** per column: values, missing, ~distinct, min / max / mean / std / quartiles, a 20-bin histogram,
  the most common values and text lengths; the table's duplicate-row count.
- **UI (Data view):** a virtualised grid (TanStack Virtual) that loads 200-row blocks as they scroll into view, drops
  answers to questions that were replaced, sortable headers (up, down, off), a search box, a filter builder with chips,
  missing values shown as missing, and a profile panel with histograms. Parquet and Arrow files in the explorer open
  as tables directly; any table file has "Open as table"; "Open a file…" chooses one anywhere.

## Notebooks

- **Host:** `notebook_trusted`, `notebook_trust`, `notebook_save`, `notebook_start`, `notebook_execute` (streams the
  kernel's events; closing the view interrupts the cell), `notebook_interrupt`, `notebook_restart`, `notebook_stop`,
  `notebook_kernel_state`. One kernel per notebook, in the project's notebook worker, **on the project's own Python**.
- **Confinement (the existing sandbox):** a kernel can write only in the project folder, has no network unless the
  project's `.mlstudio/sandbox.json` allows it, and reads only its Python, the project and listed folders. A real kernel
  run in tests tried to write outside the project and was refused.
- **Trust:** a notebook runs code only after the person trusts it, and what is trusted is the file's exact content
  (SHA-256, in the app database, `migrations/0004`): a file changed by anything else (a git pull, another editor) is no
  longer trusted. Saving your own edits to a trusted notebook keeps it trusted. The host refuses to start or run an
  untrusted notebook, whatever the UI says.
- **File:** nbformat 4 read and written (strings and line lists, ids added as 4.5 does, every key it does not know
  written back as it was). Saving is whole-or-nothing and refused as a conflict if the file changed since it was read;
  edits are autosaved 1.5 s after the last one, and saved when the notebook is closed.
- **UI:** code, Markdown and raw cells; Shift+Enter (run and go on, adding a cell at the end), Ctrl/Cmd+Enter, Alt+Enter;
  add, move, retype, delete (always one cell left), clear outputs; a run queue (one cell at a time; run all stops at the
  first error; interrupt empties it; restart); kernel state and sandbox shown; "[*]" while running; outputs: text with
  terminal colours (never as markup), progress lines rewritten in place, images, SVG (as images), tables and other HTML
  (in a locked frame: no scripts, no access to the app), Markdown (sanitised), errors with coloured tracebacks.

## Tests

- Python 769 (18 new for the table engine against real DuckDB files, including the injection and escape attempts).
- `crates/workers`: two new tests against the **real runtime**, both passed: the table service describes, pages with sort
  and filter, profiles and refuses a bad filter; a real kernel runs cells, remembers variables, reports an error, and
  cannot write outside the project.
- `desktop-experimental` host end-to-end (real uv, a fresh project environment, the real list of libraries): inspector **and** table
  service on the project's own Python: passed.
- `studio-core` 20 (notebook trust incl. changed content and project removal); frontend 211 (notebook model round-trips,
  output reducer, ANSI, Markdown sanitising with attack strings, the notebook store against a scripted kernel (queue,
  trust gating, conflicts, interrupt), cell and notebook components; the table store, grid, filters and profile).

## Known limits

- **Monaco is not used in cells:** a cell is a plain text box (Tab indents; no highlighting, completion or Pyright). Code
  in cells has no language-server help yet.
- **Outputs that need JavaScript do not work** (Plotly, Bokeh, ipywidgets): HTML runs in a locked frame. Static images
  (Matplotlib) and data frames do.
- **One notebook is open at a time** (opening another saves and replaces it). Notebooks over 5 MB do not open (the
  editor's file limit): clear outputs in Jupyter first.
- **The grid's virtual scrolling was not exercised in a real window** (jsdom has no layout; the grid is tested with the
  library replaced by a fixed window). Polars is not used (DuckDB covers the explorer); Excel, database tables and
  dataset-versus-dataset comparison are not built. The profile scans the whole table (fast in DuckDB, not instant on
  very large files) and has no cancel.
- A notebook runs with the project's current environment: after packages change, restart the kernel.
- The network switch for kernels is in `.mlstudio/sandbox.json` (no screen for it yet).
- Windows and Linux not run (the Linux sandbox is unverified).

## Next: phase 6

Training jobs, evaluation, the model playground, checkpoints, MLflow (see `milestones.md`): most of the Python side
(training, evaluation, inference) exists in `runtime/` and needs host commands and screens.
