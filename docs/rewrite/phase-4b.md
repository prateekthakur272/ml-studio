# Phase 4b: language server, debugger, Git actions (done)

## Built

- **`integrations/devtools`** (new project): the plumbing both tools share. `Content-Length` framing that survives
  messages split anywhere or joined together (tested by cutting a stream at every position and one byte at a time),
  refuses malformed and oversized input; a stdio link that starts a server through the supervisor (and closes its
  channel when the process ends); a TCP link that waits for a debugger to start listening.
- **Pyright** (basedpyright, from PyPI, bundles its own Node: nothing is downloaded when it first runs), run by the
  host on the project's own Python and bridged to the UI as text messages.
  - **Language client:** hand-written (handshake, whole-text document sync, settings answered with the project's
    interpreter, diagnostics, hover, completion, signature help, go to definition, find references, rename),
    registered as Monaco providers. The server's type errors show as underlines next to Ruff's.
  - **Rename:** a rename that would change files that are not open is refused with the list, instead of being
    applied halfway.
  - **When it runs:** it starts when the first Python file opens, and restarts when the project's packages or
    interpreter change.
- **Debugger** (debugpy): *Debug* runs the open Python file under it (saved first); clicking the margin or F9 sets
  a breakpoint; breakpoints are remembered per project and follow renames and deletions. Continue, step over/into/out,
  pause, stop; call stack (frames outside the project are dimmed and open nothing); variables with lazy expansion;
  watch expressions; a console that evaluates in the paused frame and shows the program's output (stderr in red);
  the paused line is highlighted and its file opens. Breakpoints can change while the program runs.
- **Git:** stage, unstage (also in a repository with no commit yet) and commit, with clear messages for "nothing is
  staged" and "Git does not know who you are" (it never writes Git's configuration); a **Changes** tab; **change bars**
  in the editor margin against the last commit (added, modified, deleted), computed locally.
- `ruff`, `basedpyright` and `debugpy` are now ML Studio's tools in each project's environment (locked, like the
  runtime libraries): projects made before this need Reinstall in Packages.

## Tests

`devtools` 12, `git` 15, frontend 132 (JSON-RPC client, conversions, language client against a scripted server,
DAP client, breakpoints, a whole debug session against a scripted adapter, line diff, panels), lint and boundary check
clean, the app starts. **Against the real tools** (ignored by default, both pass):
`desktop-experimental/src-tauri/tests/devtools_real.rs`: the real basedpyright initialises, reports a type error on the right
line, answers hover with the function's docs, finds the definition, and exits on request; the real debugpy stops at a
breakpoint, gives the stack and local variables, evaluates an expression, steps, continues, and the program runs to
the end with exit code 0.

## Known limits

- **Monaco is still not driven in a real window.** The providers, margin decorations, shortcuts and the debug
  highlight are glue between two libraries that jsdom cannot run: type-checked and built, not exercised. The
  protocol logic under them is what is tested.
- A debug session runs the user's code **without the sandbox** (like the terminal): it is code they chose to run.
  Notebooks and training keep the sandbox.
- Breakpoints do not move when lines are inserted above them (they stay at their line numbers).
- The language server gets whole-file updates on every change (simple and fine up to the 5 MB editor limit; no
  incremental sync). "Go to definition" into the standard library or packages shows nothing (those files are not
  opened by the editor). No inlay hints, semantic highlighting, code actions or organize-imports yet.
- Not built: **split editors, file compare, a search index (Tantivy)**. Git has no push, pull, branches, discard, or
  diff view; the change bars are line-level.
- Debugging only runs a file: no arguments dialog, no module or attach mode, no launch configurations.
- Windows and Linux not run.

## Next: phase 5

Notebooks (kernels per project, rich output, cells) and the dataset explorer (DuckDB/Polars/Arrow, paginated):
see `milestones.md`.
