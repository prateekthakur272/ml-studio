import { useAccessPrompt } from "./prompt";

/** Asks whether the project may read what an action needs. Mounted once, at the root of every window. */
export function AccessDialog() {
  const current = useAccessPrompt((s) => s.current);
  const answer = useAccessPrompt((s) => s.answer);
  if (!current) return null;
  return (
    <div role="dialog" aria-label={current.mount ? "Mount this dataset" : "Allow this project to read"} className="fixed inset-0 z-50 grid place-items-center bg-black/40">
      <div className="w-[520px] rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
        <h2 className="mb-2 text-base font-semibold">{current.mount ? (current.paths.length === 1 ? "Mount this dataset?" : "Mount these datasets?") : "Allow this project to read these?"}</h2>
        <ul className="mb-3 list-disc pl-5 text-xs">{current.paths.map((p) => <li key={p}><code className="break-all">{p}</code></li>)}</ul>
        {current.mount ? (
          <p className="muted mb-4 text-xs">
            Datasets are not part of a project: they stay where they are and are mounted by path. Mounting lets this project read it, and
            only read it: nothing is copied or changed, and the project's tools run in a sandbox that cannot see your other files.
            You can unmount it later in Datasets.
          </p>
        ) : (
        <p className="muted mb-4 text-xs">
          They are outside the project's folder. The project's tools (inspecting, running models, training, notebooks) run in a
          sandbox that cannot see the rest of your files, so a file or folder is readable only if you allow it. Allowing a folder
          allows what is inside it. You can take it back later in Permissions.
        </p>
        )}
        <div className="flex justify-end gap-2">
          <button className="btn" onClick={() => answer(false)}>Don't allow</button>
          <button className="btn btn-primary" onClick={() => answer(true)}>{current.mount ? "Mount" : "Allow"}</button>
        </div>
      </div>
    </div>
  );
}
