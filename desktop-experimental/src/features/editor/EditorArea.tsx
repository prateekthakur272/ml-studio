import { lazy, Suspense, useEffect, useState } from "react";
import { languageOf } from "../../lib/paths";
import { useLanguageServer } from "../lsp/useLanguageServer";
import { SaveChangesDialog } from "../../components/Dialogs";
import { ipc, toAppError } from "../../ipc";
import { baseName } from "../../lib/paths";
import { isDirty, type Documents } from "./documents";
import type { Reveal } from "./useEditorProject";
import { useDiagnostics } from "./useDiagnostics";

// Monaco is large: it is loaded when the first file is opened, not at start-up.
const MonacoEditor = lazy(() => import("./MonacoEditor"));

type Props = {
  projectId: string;
  docs: Documents;
  dark: boolean;
  fontSize: number;
  reveal: Reveal | null;
  /** Bumped when files change on disk or in Git: the change bars read again. */
  changedAt: number;
  breakpoints: Record<string, number[]>;
  /** Where the debugger is stopped, in the project. */
  debugLocation: { path: string; line: number } | null;
  /** Whether a debug session is running (one at a time). */
  debugging: boolean;
  onToggleBreakpoint: (path: string, line: number) => void;
  onDebug: (path: string) => void;
  onOpenFile: (path: string, line: number, column: number) => void;
};

export function EditorArea({ projectId, docs, dark, fontSize, reveal, changedAt, breakpoints, debugLocation, debugging, onToggleBreakpoint, onDebug, onOpenFile }: Props) {
  const order = docs((s) => s.order);
  const all = docs((s) => s.docs);
  const active = docs((s) => s.active);
  const error = docs((s) => s.error);
  const doc = active ? all[active] : undefined;
  const { diagnostics, unavailable, retry } = useDiagnostics(projectId, active, doc?.text ?? "");
  const hasPython = order.some((p) => languageOf(p) === "python");
  const server = useLanguageServer(projectId, hasPython);
  const [headText, setHeadText] = useState<string | null>(null);
  useEffect(() => {
    // The committed text of the active file, for the change bars: null when it is new or not in Git.
    if (!active) {
      setHeadText(null);
      return;
    }
    let current = true;
    ipc.gitHeadText(projectId, active).then((t) => current && setHeadText(t)).catch(() => current && setHeadText(null));
    return () => {
      current = false;
    };
  }, [projectId, active, changedAt]);
  const [closing, setClosing] = useState<string | null>(null);
  const [note, setNote] = useState<string | null>(null);

  useEffect(() => {
    const onClose = (e: Event) => requestClose((e as CustomEvent<string>).detail);
    document.addEventListener("mlstudio:close-tab", onClose);
    return () => document.removeEventListener("mlstudio:close-tab", onClose);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [docs]);

  const requestClose = (path: string) => {
    const d = docs.getState().docs[path];
    if (d && isDirty(d)) setClosing(path);
    else docs.getState().close(path);
  };

  const format = async (path: string) => {
    const d = docs.getState().docs[path];
    if (!d) return;
    setNote(null);
    try {
      docs.getState().setText(path, await ipc.formatFile(projectId, path, d.text));
    } catch (e) {
      setNote(toAppError(e).message);
    }
  };

  const errors = diagnostics.filter((d) => d.severity === "error").length;

  return (
    <div className="flex h-full flex-col">
      <div role="tablist" aria-label="Open files" className="flex overflow-x-auto border-b" style={{ borderColor: "var(--line)", background: "var(--panel)" }}>
        {order.map((path) => {
          const d = all[path]!;
          return (
            <div
              key={path}
              role="tab"
              aria-selected={path === active}
              title={path}
              className="flex shrink-0 items-center gap-2 border-r px-3 py-1"
              style={{ borderColor: "var(--line)", background: path === active ? "var(--bg)" : undefined, cursor: "pointer" }}
              onClick={() => docs.getState().activate(path)}
              onAuxClick={(e) => e.button === 1 && requestClose(path)}
            >
              <span>{baseName(path)}</span>
              {isDirty(d) && <span aria-label="unsaved changes" title="Unsaved changes">●</span>}
              <button className="muted" aria-label={`Close ${baseName(path)}`} onClick={(e) => (e.stopPropagation(), requestClose(path))}>×</button>
            </div>
          );
        })}
        {active && languageOf(active) === "python" && (
          <button
            className="btn ml-auto m-1 shrink-0"
            title="Save and run this file under the debugger (breakpoints: click the margin or press F9)"
            disabled={debugging}
            onClick={() => onDebug(active)}
          >
            ▶ Debug
          </button>
        )}
      </div>

      {(error || note) && (
        <div role="alert" className="flex justify-between px-3 py-1" style={{ color: "var(--danger)" }}>
          <span>{note ?? error?.message}</span>
          <button className="underline" onClick={() => (setNote(null), docs.getState().clearError())}>Dismiss</button>
        </div>
      )}

      {doc?.conflict && (
        <div role="alert" className="flex items-center justify-between gap-2 px-3 py-1" style={{ background: "color-mix(in srgb, var(--danger) 12%, transparent)" }}>
          <span>
            {doc.conflict === "deleted"
              ? "This file was deleted on disk."
              : "This file changed on disk while you have unsaved edits."}
          </span>
          <span className="flex gap-1">
            {doc.conflict === "changed" && <button className="btn" onClick={() => void docs.getState().reload(doc.path)}>Load from disk</button>}
            <button className="btn" onClick={() => void docs.getState().overwrite(doc.path)}>{doc.conflict === "deleted" ? "Save again" : "Overwrite the file"}</button>
          </span>
        </div>
      )}

      <div className="min-h-0 flex-1">
        {order.length === 0 ? (
          <div className="grid h-full place-items-center p-4 text-center muted">
            <div>
              <div className="font-medium" style={{ color: "var(--text)" }}>No file open</div>
              <div>Choose a file in the explorer, or press Ctrl/Cmd+P to find one by name.</div>
            </div>
          </div>
        ) : (
          <Suspense fallback={<div className="muted p-3">Loading the editor…</div>}>
            <MonacoEditor
              path={active}
              text={doc?.text ?? ""}
              dark={dark}
              fontSize={fontSize}
              diagnostics={diagnostics}
              openPaths={order}
              lsp={server.state === "ready" ? server.client : null}
              headText={headText}
              breakpoints={active ? (breakpoints[active] ?? []) : []}
              debugLine={active && debugLocation?.path === active ? debugLocation.line : null}
              onToggleBreakpoint={onToggleBreakpoint}
              onOpenFile={onOpenFile}
              reveal={reveal}
              onChange={(path, text) => docs.getState().setText(path, text)}
              onSave={(path) => void docs.getState().save(path)}
              onFormat={(path) => void format(path)}
            />
          </Suspense>
        )}
      </div>

      {doc && (
        <div className="flex items-center justify-between border-t px-3 text-xs muted" style={{ borderColor: "var(--line)" }}>
          <span>{doc.lineEnding === "\r\n" ? "CRLF" : "LF"} · UTF-8</span>
          <span>
            {hasPython && (
              <span className="mr-3" title={server.failure ?? undefined}>
                {server.state === "ready" ? "Pyright: ready" : server.state === "starting" ? "Pyright: starting…" : server.state === "failed" ? "Pyright: not available" : ""}
                {server.state === "failed" && (
                  <button className="ml-1 underline" onClick={server.retry}>Retry</button>
                )}
              </span>
            )}
            {unavailable ? (
              <>
                <span title={unavailable}>Ruff is not available for this project</span>{" "}
                <button className="underline" onClick={retry}>Try again</button>
              </>
            ) : diagnostics.length === 0 ? (
              "No problems"
            ) : (
              `${errors} errors, ${diagnostics.length - errors} warnings`
            )}
          </span>
        </div>
      )}

      {closing && (
        <SaveChangesDialog
          name={baseName(closing)}
          onCancel={() => setClosing(null)}
          onDiscard={() => (docs.getState().close(closing), setClosing(null))}
          onSave={() => {
            const path = closing;
            setClosing(null);
            void docs.getState().save(path).then((saved) => saved && docs.getState().close(path));
          }}
        />
      )}
    </div>
  );
}
