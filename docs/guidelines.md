# Engineering guidelines

## Architecture

- A rule lives in `crates/studio-host`, once. The UI and `studio-bridge` hold none.
- A new command is a function in a host module and an arm in `api.rs`, with camelCase argument names.
- A process is started only through `crates/supervisor`.
- A new dependency between projects is declared in `scripts/check_boundaries.py`, `scripts/dev.py` and CI.
- Keep [ARCHITECTURE.md](ARCHITECTURE.md) true, and record a choice that changes it in [DECISIONS.md](../DECISIONS.md).

## Runtime and contracts

- The runtime keeps no configuration or project state. Send what a call needs with the call.
- `contracts/` changes are additive from the first release. Regenerate with `python3 scripts/dev.py gen runtime`.
- Work that records a result or runs user code goes on the project's Python, sandboxed.
- Anything that loads a file that can run code must refuse to run unconfined.

## Data

- No database. JSON or JSON Lines only, written whole (temporary file, then rename).
- Never replace a file you could not read. Unknown keys in a project file or workflow are errors.
- Errors to the UI are `AppError`: a stable code, a message a person can act on, details for the log.

## Desktop UI

- Use the widgets in `lib/components` (`Btn`, `IconBtn`, `CheckBox`, `AppChip`, `SearchField`, `MenuButton`,
  `RowTap`, `AppCard`, `Segmented`, the fields). `test/catalogue_only_test.dart` fails on plain Material controls.
- Colours come from the palette (`context.pal`); radii are `kRadiusControl`, `kRadiusSurface`, `kRadiusDialog`.
- The look follows the [component catalogue](design/material-components.html).
- Every action is a command (`app/commands`), so menus, shortcuts and the palette agree.
- Show things, not files: no screen presents a project as a tree of raw files.
- `packages/ipc_client` is the only code that talks to the host.

## Text

Write for the person using the app. Say what happened and what to do next. No terminal colour codes or raw stack
traces on screen.
