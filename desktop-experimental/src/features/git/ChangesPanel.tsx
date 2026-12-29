import type { Change, FileChange } from "@mlstudio/shared-types";
import { useState } from "react";
import { ipc, toAppError } from "../../ipc";
import { changeLetter, type GitModel } from "./useGit";

const COLOR: Record<Change, string> = {
  modified: "#c69026", added: "#2e9e57", deleted: "#c0352b", renamed: "#2e9e57", untracked: "#2e9e57", conflicted: "#c0352b", other: "var(--muted)",
};

/** What changed since the last commit: stage and unstage files, write a message, commit. */
export function ChangesPanel({ projectId, git, onOpen }: { projectId: string; git: GitModel; onOpen: (path: string) => void }) {
  const [message, setMessage] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [done, setDone] = useState<string | null>(null);
  const files = git.status?.files ?? [];
  const staged = files.filter((f) => f.staged);
  const unstaged = files.filter((f) => f.unstaged);

  const attempt = async (work: () => Promise<void>) => {
    setBusy(true);
    setError(null);
    setDone(null);
    try {
      await work();
      git.refresh();
    } catch (e) {
      setError(toAppError(e).message);
    } finally {
      setBusy(false);
    }
  };

  const row = (f: FileChange, action: "stage" | "unstage") => (
    <li key={`${action}-${f.path}`} className="flex items-center gap-1 px-2 hover:bg-black/5">
      <button className="flex-1 truncate text-left" title={f.path} onClick={() => f.change !== "deleted" && onOpen(f.path)}>
        {f.path}
      </button>
      <span style={{ color: COLOR[f.change] }} title={f.change}>{changeLetter(f.change)}</span>
      <button
        className="btn"
        aria-label={`${action === "stage" ? "Stage" : "Unstage"} ${f.path}`}
        disabled={busy}
        onClick={() => void attempt(() => (action === "stage" ? ipc.gitStage(projectId, f.path) : ipc.gitUnstage(projectId, f.path)))}
      >
        {action === "stage" ? "+" : "−"}
      </button>
    </li>
  );

  if (git.unavailable) return <div className="muted p-3">{git.unavailable}</div>;
  return (
    <div className="flex h-full flex-col">
      <div className="border-b p-2" style={{ borderColor: "var(--line)" }}>
        <textarea
          className="input w-full"
          rows={2}
          aria-label="Commit message"
          placeholder="Commit message"
          value={message}
          onChange={(e) => setMessage(e.target.value)}
        />
        <button
          className="btn btn-primary mt-1 w-full"
          disabled={busy || !message.trim() || staged.length === 0}
          title={staged.length === 0 ? "Stage some files first" : undefined}
          onClick={() =>
            void attempt(async () => {
              setDone(await ipc.gitCommit(projectId, message));
              setMessage("");
            })
          }
        >
          Commit {staged.length > 0 ? `(${staged.length})` : ""}
        </button>
        {error && <div role="alert" className="mt-1 text-xs" style={{ color: "var(--danger)" }}>{error}</div>}
        {done && <div className="muted mt-1 text-xs">Committed: {done}</div>}
      </div>
      <div className="min-h-0 flex-1 overflow-auto py-1">
        <div className="muted px-2 font-medium">Staged ({staged.length})</div>
        <ul>{staged.map((f) => row(f, "unstage"))}</ul>
        <div className="muted mt-2 px-2 font-medium">Changes ({unstaged.length})</div>
        <ul>{unstaged.map((f) => row(f, "stage"))}</ul>
        {files.length === 0 && <div className="muted p-3">No changes since the last commit.</div>}
      </div>
    </div>
  );
}
