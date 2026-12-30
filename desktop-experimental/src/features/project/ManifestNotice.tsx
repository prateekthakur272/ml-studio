import type { Grants, ManifestStatus } from "@mlstudio/shared-types";
import { useCallback, useEffect, useState } from "react";
import { toAppError } from "../../ipc";

/** What a manifest asks for, one line each. */
export function grantLines(grants: Grants): string[] {
  const lines: string[] = [];
  if (grants.interpreter) lines.push(`Run “${grants.interpreter}” as this project's Python (a program on your computer).`);
  if (grants.network) lines.push("Let notebooks use the network.");
  if (grants.readable.length > 0) lines.push(`Let notebooks read these folders: ${grants.readable.join(", ")}.`);
  if (grants.datasets.length > 0) lines.push(`Read the datasets at ${grants.datasets.join(", ")} (outside the project, read-only).`);
  if (grants.directories.length > 0) lines.push(`Read the sample folders at ${grants.directories.join(", ")} (outside the project, read-only).`);
  return lines;
}

/** Tells the person when `projectspec.json` cannot be used (with the line), or when it asks for permissions they have
 *  not approved (with exactly what is asked). Reads it again when the window comes back to the front, when
 *  `refreshKey` changes (a save in the editor) and after an approval. Says nothing when it is fine, absent, or
 *  asks for nothing. */
export function ManifestNotice({ read, onOpen, onApprove, refreshKey }: {
  read: () => Promise<ManifestStatus>;
  onOpen: (line: number | null, column: number | null) => void;
  /** Approves what was shown (its fingerprint). */
  onApprove: (fingerprint: string) => Promise<void>;
  refreshKey?: unknown;
}) {
  const [status, setStatus] = useState<ManifestStatus | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const load = useCallback(() => read().then(setStatus).catch(() => {}), [read]);
  useEffect(() => {
    let live = true;
    const run = () => void read().then((s) => live && setStatus(s)).catch(() => {});
    run();
    window.addEventListener("focus", run);
    return () => {
      live = false;
      window.removeEventListener("focus", run);
    };
  }, [read, refreshKey]);

  const problem = status?.problem;
  if (problem) {
    return (
      <div role="alert" className="flex items-center gap-2 border-b px-3 py-1 text-xs" style={{ borderColor: "var(--line)", color: "var(--danger)" }}>
        <span className="flex-1">
          projectspec.json{problem.line !== null ? `, line ${problem.line}${problem.column !== null ? `, column ${problem.column}` : ""}` : ""}: {problem.message}.
          Runs, notebooks and workflows that depend on it will not start until it is fixed.
        </span>
        <button className="btn" onClick={() => onOpen(problem.line, problem.column)}>Open file</button>
      </div>
    );
  }
  if (!status?.needsApproval || !status.grants || !status.fingerprint) return null;
  const fingerprint = status.fingerprint;
  return (
    <section role="alert" aria-label="Permissions requested" className="flex flex-col gap-1 border-b px-3 py-2 text-xs"
             style={{ borderColor: "var(--line)", background: "var(--panel)" }}>
      <strong>This project's projectspec.json asks for permissions.</strong>
      <ul className="ml-4 list-disc">{grantLines(status.grants).map((l) => <li key={l}>{l}</li>)}</ul>
      <span className="muted">Until you decide, its notebooks, runs and services will not start. Only allow this if you trust where the project came from.</span>
      {error && <span style={{ color: "var(--danger)" }}>{error}</span>}
      <div className="flex gap-2">
        <button className="btn btn-primary" disabled={busy} onClick={async () => {
          setBusy(true);
          setError(null);
          try {
            await onApprove(fingerprint);
          } catch (e) {
            setError(toAppError(e).message);
          } finally {
            setBusy(false);
            await load();
          }
        }}>Allow these</button>
        <button className="btn" onClick={() => onOpen(1, 1)}>Review the file</button>
      </div>
    </section>
  );
}
