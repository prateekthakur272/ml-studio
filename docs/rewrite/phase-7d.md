# Phase 7d: permission prompt for project manifests (done)

Closes the gap named in `phase-7c.md`: a project from someone else's repository could open the network, expose
folders, or make the app run a program just by being opened.

## What needs approval

`projectfile::Grants`: the three things in `projectspec.yaml` that run or expose something.

| In the manifest | What it lets the project do |
|---|---|
| `python.interpreter` | the app **runs that program** to start the project's services, runs and language server (a pinned `./run.sh` would be code execution on open; this was not in the original request, and is the most serious of the three) |
| `sandbox.network: true` | notebook kernels use the network |
| `sandbox.readable: [...]` | kernels read more of the computer's files |

Nothing else is a grant: `name`, `datasets` and comments never ask.

## How it works

- **Fingerprint:** a SHA-256 of exactly the grants (interpreter as written, network, readable sorted and unique).
  Paths are kept as written so moving the project folder does not undo an approval. Approving a fingerprint approves
  nothing else: a file that asks for more, or for something different, has another fingerprint and asks again.
- **Storage:** `studio-core` migration `0008_manifest_trust.sql` (`ManifestTrust`): one fingerprint per project, in the
  **app's** database, not in the project, so a cloned project cannot approve itself. Removed with the project. New
  `ErrorCode::Untrusted`.
- **Gate (`manifest::gate`):** every use of the manifest's powers goes through it: the pinned interpreter
  (`effective_interpreter`, used by services, kernels, runs, workflows and the language server) and the kernel
  sandbox (`sandbox_for`). Unapproved grants fail with `UNTRUSTED` and the list of what is asked; dataset names,
  relative paths and the manifest notice work without approval.
- **Approving:** `manifest_trust(project, fingerprint)` approves only the fingerprint the person was shown. If the file
  changed between showing and clicking, it is refused as a conflict ("Review it again") and approves nothing.
  `manifest_revoke` takes it back and stops the project's services.
- **UI:** a notice above the editor tabs lists the request in words ("Run “bin/run.sh” as this project's Python (a
  program on your computer)", "Let notebooks use the network", "Let notebooks read these folders: ..."), says nothing
  starts until decided and to allow only projects they trust, and offers "Allow these" and "Review the file". It reads
  again on window focus, on editor saves and after a decision; a changed request replaces the old one on screen.
- **`.mlstudio/sandbox.json` is no longer read.** It was a second way for a cloned repository to open the network with
  no approval step. (Existing projects must move its settings into `projectspec.yaml`; they will see the prompt once.)

## Tests

- `projectfile` 17 (+4): what is and is not a grant, each kind of request, and the fingerprint (name, datasets,
  comments and order do not change it; any change to what is asked does).
- `studio-core` 35 (+2): an approval covers only its fingerprint, approving another replaces it, per project, removed
  with the project.
- Host 47 (+3 net): nothing asked, no prompt, closed sandbox; network/folders refused until approved, then applied with
  relative folders resolved; **an approval does not cover a file that later asks for more**; approving a file that
  changed since it was shown approves nothing; **a pinned interpreter needs approval**, and revoking brings the refusal
  back; the old `sandbox.json` no longer opens anything; a broken manifest still stops with its line.
- Frontend 275 (+3): silent when nothing is asked or already approved; the request listed in words; allowing sends the
  fingerprint shown; a changed file shows the refusal and the new request; review and re-read on focus.

## Known limits

- **A running kernel keeps the sandbox it started with.** A manifest edit that loosens or tightens the policy applies
  at the next kernel start; revoking stops the project's services (and kernels) at once.
- **The prompt names what is asked, not whether it is dangerous.** `readable: [/]` or a hostile `interpreter` is shown
  plainly, but the person has to judge it.
- The approval is per project and per set of requests: there is no list of approvals to review or revoke in the UI (the
  command exists: `manifest_revoke`).
- **Not tested end to end with a real kernel refusing to start** (the gate and the sandbox builder are unit-tested; the
  kernel start path uses them). Not exercised in a real window; no Windows or Linux run.
- Workflows resolve dataset names from the manifest without approval: names and paths there only select files the
  training reads, as a path typed in the form would.

## Addendum: creating a project makes its folder

"New project" now takes a name and a **location** and makes `<location>/<name>` (`projectfile::init`): the manifest, a
`workflows/` folder and a `.gitignore`; the app's own `.mlstudio/` is made when the project is listed. A folder that
exists with anything in it is refused untouched; an empty one is used; a failure after the folder was made removes
it again (`undo`; an empty folder that was there before stays, emptied). Tests: `projectfile` 22 (+5: safe folder names
including `..` and device names, init files, refusal that touches nothing, no invented parent folders, a name that tries
to leave the location), host (+5: new folder with its files and listing, taken folder refused and unlisted, a failed
listing leaves no folder, the same name twice, bad names and locations), frontend (+2: preview and refusals).
No `git init` is run: it is a separate decision (the `.gitignore` is ready for one).
