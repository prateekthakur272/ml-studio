# Migration to the binder architecture

**Status: not started.** Each step leaves a working app and can be reverted on
its own.

Related: [system](system.md) · [binder](binder.md) · [services](services.md) ·
[IPC](ipc.md)

## Step 0: checkpoint

Commit the current work (about 100 uncommitted files at the time of writing).
Without this the refactor cannot be reviewed or reverted.

## Step 1: separate the code

No behaviour changes. Move to the layout in [system.md](system.md): `contracts/`,
`ui/`, `runtime/`. Split `runtime.proto` as in [ipc.md](ipc.md) and register all
the Python servicers on one server. Add the runtime launcher. Move the tests that
reach into another component to `tests/system/`. Send format descriptions in
`GetCapabilities` and delete the UI's own format table.

**Accept when:** all test suites pass with no change to what they assert, the
UI and the runtime each build and test on a checkout holding only `contracts/`
and itself, and the boundary check passes.

## Step 2: binder as a proxy

Create `binder/`. From a manifest it starts the one Python process and proxies
every method. The app launches only the binder. The binder gets its own build,
tests and CI job; packaging assembles the three artifacts. Go code generators are pinned in
`go.mod`.

**Accept when:** the system tests (today's three `*_worker_test.dart` files,
moved in step 1) pass through the binder; killing the app leaves no process; the macOS app builds
with the binder beside it.

## Step 3: separate processes

Add the roles to the runtime launcher and manifest, then `ServiceManager` and
the supervisor:
inspector, tasks, camera, then per-model inference.

**Accept when:** new tests show that killing one model's process fails only its
call with `WORKER_DISCONNECTED`; a second model and the inspector keep working;
the next call restarts it; three crashes mark it failed; a fourth model evicts
an idle one. Memory and start time per model process are measured and written
into [system.md](system.md).

## Step 4: split the camera

`Capture` in the camera service; `StreamCamera` in the model process calls it
through the binder; permission table enforced.

**Accept when:** tests with a fake camera pass, including release on cancel and
`PERMISSION_DENIED` for a service that may not capture. A person checks a real
camera on macOS, including the permission prompt.

## Step 5: finish

A list of running services in Settings → Runtime
(`apps/desktop/lib/features/settings/runtime_view.dart`) with state, model,
memory and Restart. Remove the TFLite trial run and shrink the in-process session
caches. Rewrite [overview.md](overview.md) to describe the result.

**Accept when:** widget tests cover the list; all suites pass; you check the app
by hand.

## Risks

| Risk | Response |
|------|----------|
| A proxy bug changes behaviour (errors, cancel, streaming) | Step 2 changes only the path, so existing real-process tests are the comparison |
| Too much memory with several models | Limit of 3, idle stop; measured in step 3, limit is configurable |
| Slow first run | Start is shown as progress; a pre-started spare process can be added later |
| macOS camera permission from a grandchild process | Manual check in step 4; fallback is to run capture in the process the system accepts |
| Windows and Linux differences | CI builds and Go tests run on all three; behaviour is verified only on macOS until someone tests the others |
| Release packaging | The binder binary ships beside the app; Python discovery is unchanged |

## Rollback

Until step 3 the app can be pointed back at the single worker by reverting one
commit. From step 3 the split services and the manifest are the only layout;
revert whole steps, not parts of them.
