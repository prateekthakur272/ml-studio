import type { Change, GitStatus } from "@mlstudio/shared-types";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ipc, toAppError } from "../../ipc";

export type GitModel = {
  status: GitStatus | null;
  /** Why there is no status (not a repository, no Git installed), or null. */
  unavailable: string | null;
  byPath: Map<string, Change>;
  /** Folders that contain a changed file, so the explorer can mark them. */
  dirty: Set<string>;
  refresh: () => void;
};

/** The letter shown beside a changed file. */
export const changeLetter = (c: Change): string =>
  ({ modified: "M", added: "A", deleted: "D", renamed: "R", untracked: "U", conflicted: "!", other: "·" })[c];

export function foldersOf(paths: Iterable<string>): Set<string> {
  const out = new Set<string>();
  for (const p of paths) {
    const parts = p.split("/").slice(0, -1);
    parts.forEach((_, i) => out.add(parts.slice(0, i + 1).join("/")));
  }
  return out;
}

/** Git's view of the project; read again (once, after a pause) whenever files change. */
export function useGit(projectId: string, changedAt: number): GitModel {
  const [status, setStatus] = useState<GitStatus | null>(null);
  const [unavailable, setUnavailable] = useState<string | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);

  const read = useCallback(() => {
    ipc
      .gitStatus(projectId)
      .then((s) => {
        setStatus(s);
        setUnavailable(null);
      })
      .catch((e) => {
        setStatus(null);
        setUnavailable(toAppError(e).message);
      });
  }, [projectId]);

  useEffect(() => {
    clearTimeout(timer.current);
    timer.current = setTimeout(read, changedAt === 0 ? 0 : 400);
    return () => clearTimeout(timer.current);
  }, [read, changedAt]);

  const byPath = useMemo(() => new Map((status?.files ?? []).map((f) => [f.path, f.change] as const)), [status]);
  const dirty = useMemo(() => foldersOf(byPath.keys()), [byPath]);
  return { status, unavailable, byPath, dirty, refresh: read };
}
