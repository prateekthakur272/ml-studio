import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { ipc, on } from "../../ipc";
import { createTree } from "../files/tree";
import { createDocuments } from "./documents";

export type Reveal = { path: string; line: number; column: number; nonce: number };

/**
 * One project's editor: its open files, its explorer tree, and what happens when files change on disk
 * (the host watches the folder while this is mounted).
 */
export function useEditorProject(projectId: string) {
  const docs = useMemo(
    () =>
      createDocuments({
        readFile: (path) => ipc.readFile(projectId, path),
        writeFile: (path, text, expected) => ipc.writeFile(projectId, path, text, expected),
      }),
    [projectId],
  );
  const tree = useMemo(() => createTree({ listDir: (path) => ipc.listDir(projectId, path) }), [projectId]);
  // Bumped when files change on disk: things that depend on it (git status) read again.
  const [changedAt, setChangedAt] = useState(0);
  const [reveal, setReveal] = useState<Reveal | null>(null);
  const nonce = useRef(0);

  useEffect(() => {
    let alive = true;
    void ipc.watchProject(projectId).catch(() => {});
    const stop = on<{ projectId: string; paths: string[] }>("files://changed", (e) => {
      if (!alive || e.projectId !== projectId) return;
      void tree.getState().refreshFor(e.paths);
      void docs.getState().changedOnDisk(e.paths);
      setChangedAt(Date.now());
    });
    return () => {
      alive = false;
      void stop.then((s) => s());
      void ipc.unwatchProject(projectId).catch(() => {});
    };
  }, [projectId, docs, tree]);

  const openAt = useCallback(
    async (path: string, line?: number, column?: number) => {
      await docs.getState().open(path);
      if (line !== undefined) setReveal({ path, line, column: column ?? 1, nonce: ++nonce.current });
    },
    [docs],
  );

  return { docs, tree, changedAt, reveal, openAt, touch: () => setChangedAt(Date.now()) };
}
