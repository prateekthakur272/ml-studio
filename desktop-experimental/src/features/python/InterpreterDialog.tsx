import type { Interpreter } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { ipc, toAppError } from "../../ipc";

const KIND: Record<string, string> = { uv: "Project environment", venv: "Virtual environment", conda: "Conda", system: "On this machine", custom: "Chosen by path" };

export function InterpreterDialog({
  projectId,
  current,
  onClose,
  onChosen,
}: {
  projectId: string;
  current: Interpreter | null;
  onClose: () => void;
  onChosen: () => void;
}) {
  const [found, setFound] = useState<Interpreter[] | null>(null);
  const [path, setPath] = useState("");
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let alive = true;
    ipc
      .discoverInterpreters(projectId)
      .then((list) => alive && setFound(list))
      .catch((e) => alive && (setError(toAppError(e).message), setFound([])));
    return () => {
      alive = false;
    };
  }, [projectId]);

  const choose = async (p: string, kind: string) => {
    setError(null);
    try {
      await ipc.selectInterpreter(projectId, p, kind);
      onChosen();
      onClose();
    } catch (e) {
      setError(toAppError(e).message);
    }
  };

  return (
    <div role="dialog" aria-label="Python interpreter" className="fixed inset-0 grid place-items-center bg-black/40">
      <div className="flex max-h-[80vh] w-[620px] flex-col rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
        <h2 className="mb-1 text-base font-semibold">Python interpreter</h2>
        <p className="muted mb-3">Everything in this project runs on the interpreter you choose here.</p>
        {error && <div role="alert" className="mb-2" style={{ color: "var(--danger)" }}>{error}</div>}
        <ul className="min-h-0 flex-1 overflow-auto rounded border" style={{ borderColor: "var(--line)" }}>
          {found === null && <li className="p-3 muted">Looking for interpreters…</li>}
          {found?.length === 0 && <li className="p-3 muted">None found. Create the project's environment in Packages, or choose one by path below.</li>}
          {found?.map((i) => (
            <li key={i.path} className="flex items-center gap-2 border-b px-3 py-2" style={{ borderColor: "var(--line)" }}>
              <div className="min-w-0 flex-1">
                <div className="font-medium">{i.label}{current?.path === i.path ? " · in use" : ""}</div>
                <div className="muted truncate text-xs" title={i.path}>{KIND[i.kind] ?? i.kind} · {i.path}</div>
              </div>
              <button className="btn" disabled={current?.path === i.path} onClick={() => void choose(i.path, i.kind)}>Use</button>
            </li>
          ))}
        </ul>
        <div className="mt-3 flex gap-2">
          <input className="input flex-1" aria-label="Interpreter path" placeholder="/full/path/to/python" value={path} onChange={(e) => setPath(e.target.value)} />
          <button className="btn" disabled={!path.trim()} onClick={() => void choose(path.trim(), "custom")}>Use this path</button>
        </div>
        <div className="mt-4 flex justify-end"><button className="btn" onClick={onClose}>Close</button></div>
      </div>
    </div>
  );
}
