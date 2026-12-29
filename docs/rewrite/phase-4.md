# Phase 4a: editor, files, search, Ruff, Git (done)

Phase 4 is split. **4a (this) is done; 4b (Pyright language server, debugger, Git actions, an index for large
projects) is not started.**

## Built

- **`crates/files`** (new project): a project's files as the editor needs them.
  - **Paths:** every path is project-relative and checked; `..`, absolute paths, NUL, and links that point
    outside the project are refused (tested with real symlinks, for reading, writing, listing and deleting).
  - **Operations:** list (folders first, tool folders hidden), read (UTF-8 text only, 5 MB limit, binary and
    non-UTF-8 refused, line endings reported), write (whole-or-nothing: temp file then rename; permissions kept;
    **refused as a conflict if the file changed since it was read**), create, rename (never replaces), delete
    (a link is removed, not followed).
  - **Quick open and text search:** quick open is fuzzy by file name with word-start and file-name weighting.
    Text search handles literal, regular expression, whole word and case; honours `.gitignore`; skips binary
    and large files; is bounded and cancellable.
  - **Watching:** debounced change watching, reported once as project paths, quiet for tool folders.
- **`integrations/git`** (new project): read-only Git through the supervisor: branch, ahead/behind, changed files
  (staged/unstaged, renames, conflicts, untracked), a file's text at HEAD; paths cannot look like options.
- **Ruff** (in `runtime-manager`): lint and format of the editor's **unsaved text** on the project's own Python
  (a short process per call), with the project's own Ruff settings; syntax errors are errors, rule findings are
  warnings; a Python without Ruff gets a message pointing to Packages. `ruff` is part of ML Studio's tools in the
  project environment (locked, like the runtime libraries).
- **Host:** 15 commands (`list_dir`, `read_file`, `write_file`, `create_entry`, `rename_entry`, `delete_entry`,
  `quick_open`, `search_text`, `cancel_search`, `watch_project`, `unwatch_project`, `git_status`, `git_head_text`,
  `lint_file`, `format_file`), event `files://changed`. A new search cancels the old one. The content-security
  policy allows the editor's workers.
- **UI:** Monaco (bundled, loaded when the first file opens): one model per file so undo and scroll survive tab
  switches; tabs with unsaved markers; Ctrl/Cmd+S save, Ctrl/Cmd+W close (asks Save / Don't save / Cancel),
  Ctrl/Cmd+P quick open, Ctrl/Cmd+Shift+F search, multi-cursor (Alt-click), find and replace, code folding,
  Shift+Alt+F format with Ruff; Ruff findings as underlines; a banner when a file changed on disk under unsaved
  edits (Load from disk / Overwrite), clean files reload silently; explorer with lazy folders, context menu,
  new/rename/delete with dialogs, Git letters and colours, following renames and deletions in open tabs; search
  panel; branch and change count in the status bar.

## Tests

`files` 20 (security cases included), `git` 10 (a real repository), `runtime-manager` 31 + 2 ignored (one with
real Ruff, **passed**), frontend 70 (open-documents store incl. conflicts and external changes, explorer tree,
explorer and editor-area components with Monaco stubbed, quick open, search), lint and boundary check clean,
the app starts, `pnpm build:web` bundles Monaco and its workers.

## Known limits

- **The editor itself (Monaco in the real window) was not driven by an automated test**: jsdom cannot run it.
  The logic around it is tested; the Monaco glue (models, markers, reveal, shortcuts) was type-checked and built
  only. Expect rough edges there.
- **No Pyright yet**, so no go-to-definition, find-references, rename symbol or type-based completion: Monaco's
  word-based completion and Ruff's diagnostics only. **No debugger** (debugpy/DAP). Both are 4b.
- **Search is a scan, not a Tantivy index**: fine for small and medium projects (bounded at 100,000 files); an
  index comes when a project is large enough to need it. The brief's "small project search under 200 ms" was
  not measured.
- Split editors and file comparison are not built. Git is read-only: no stage, commit, diff gutter yet.
- Ruff must be in the project's environment: projects made before this change need "Reinstall" in Packages.
- Windows and Linux not run (the watcher and paths use cross-platform crates, untested there).

## Next: 4b

Pyright as a supervised language server bridged to Monaco (hover, definitions, references, rename, better
completion), debugpy with a debug panel (breakpoints, stepping, variables, call stack), Git stage/commit and a
diff gutter, split editors, a search index if needed.
