import { useState } from "react";
import type { DebugSession, Variable } from "./session";

function Value({ session, variable, depth }: { session: DebugSession; variable: Variable; depth: number }) {
  const [open, setOpen] = useState(false);
  const children = session((s) => s.children[variable.variablesReference]);
  const expandable = variable.variablesReference > 0;
  return (
    <li>
      <div className="flex gap-1" style={{ paddingLeft: depth * 14 }}>
        <button className="w-3" aria-label={expandable ? `Expand ${variable.name}` : undefined} disabled={!expandable} onClick={() => { setOpen(!open); if (!open) void session.getState().expand(variable.variablesReference); }}>
          {expandable ? (open ? "▾" : "▸") : ""}
        </button>
        <span className="font-medium">{variable.name}</span>
        <span className="muted truncate" title={variable.value}>{variable.value}</span>
        {variable.type && <span className="muted ml-auto text-xs">{variable.type}</span>}
      </div>
      {open && children && <ul>{children.map((c) => <Value key={c.name} session={session} variable={c} depth={depth + 1} />)}</ul>}
    </li>
  );
}

/** Controls, call stack, variables, watches and the console of the debug session. */
export function DebugPanel({ session }: { session: DebugSession }) {
  const status = session((s) => s.status);
  const error = session((s) => s.error);
  const frames = session((s) => s.frames);
  const selected = session((s) => s.selectedFrame);
  const scopes = session((s) => s.scopes);
  const children = session((s) => s.children);
  const watches = session((s) => s.watches);
  const output = session((s) => s.output);
  const reason = session((s) => s.stopReason);
  const exitCode = session((s) => s.exitCode);
  const [watch, setWatch] = useState("");
  const [command, setCommand] = useState("");
  const stopped = status === "stopped";
  const live = status === "running" || stopped || status === "starting";
  const act = (fn: () => Promise<void>) => () => void fn();
  const get = session.getState;

  return (
    <div className="flex h-full flex-col">
      <div className="flex items-center gap-1 border-b px-2 py-1" style={{ borderColor: "var(--line)" }}>
        <button className="btn" disabled={!stopped} onClick={act(get().resume)} title="Continue">▶ Continue</button>
        <button className="btn" disabled={!stopped} onClick={act(get().stepOver)} title="Step over">Step over</button>
        <button className="btn" disabled={!stopped} onClick={act(get().stepInto)} title="Step into">Step in</button>
        <button className="btn" disabled={!stopped} onClick={act(get().stepOut)} title="Step out">Step out</button>
        <button className="btn" disabled={status !== "running"} onClick={act(get().pause)}>Pause</button>
        <button className="btn" disabled={!live} onClick={act(get().stop)} style={live ? { color: "var(--danger)" } : undefined}>■ Stop</button>
        <span className="muted ml-2" aria-live="polite">
          {status === "idle" && "Not running. Open a Python file and choose Debug."}
          {status === "starting" && "Starting…"}
          {status === "running" && "Running"}
          {stopped && `Paused${reason ? ` (${reason})` : ""}`}
          {status === "ended" && `Finished${exitCode !== null ? ` with exit code ${exitCode}` : ""}`}
        </span>
      </div>
      {error && <div role="alert" className="px-3 py-1" style={{ color: "var(--danger)" }}>{error}</div>}
      <div className="grid min-h-0 flex-1 grid-cols-3 divide-x" style={{ borderColor: "var(--line)" }}>
        <div className="min-h-0 overflow-auto p-2">
          <div className="muted mb-1 font-medium">Call stack</div>
          <ul>
            {frames.map((f) => (
              <li key={f.id}>
                <button className="w-full px-1 text-left hover:bg-black/5" aria-current={f.id === selected} style={{ fontWeight: f.id === selected ? 600 : 400, opacity: f.path ? 1 : 0.6 }} onClick={() => void get().selectFrame(f.id)}>
                  {f.name} <span className="muted text-xs">{f.sourceName}:{f.line}</span>
                </button>
              </li>
            ))}
            {frames.length === 0 && <li className="muted">{stopped ? "No frames." : "The program is not paused."}</li>}
          </ul>
        </div>
        <div className="min-h-0 overflow-auto p-2">
          <div className="muted mb-1 font-medium">Variables</div>
          {scopes.map((scope) => (
            <div key={scope.name} className="mb-2">
              <div className="font-medium">{scope.name}</div>
              <ul>{(children[scope.variablesReference] ?? []).map((v) => <Value key={v.name} session={session} variable={v} depth={0} />)}</ul>
              {scope.name !== "Locals" && !children[scope.variablesReference] && (
                <button className="btn" onClick={() => void get().expand(scope.variablesReference)}>Show</button>
              )}
            </div>
          ))}
          <div className="muted mb-1 mt-3 font-medium">Watch</div>
          <ul>
            {watches.map((w, i) => (
              <li key={w.expression} className="flex gap-2">
                <span className="font-medium">{w.expression}</span>
                <span style={{ color: w.error ? "var(--danger)" : undefined }} className="truncate">{w.error ?? w.result ?? "…"}</span>
                <button className="muted ml-auto" aria-label={`Remove watch ${w.expression}`} onClick={() => get().removeWatch(i)}>×</button>
              </li>
            ))}
          </ul>
          <input
            className="input mt-1 w-full"
            aria-label="Add watch expression"
            placeholder="Add a watch"
            value={watch}
            onChange={(e) => setWatch(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter" && watch.trim()) {
                void get().addWatch(watch);
                setWatch("");
              }
            }}
          />
        </div>
        <div className="flex min-h-0 flex-col p-2">
          <div className="mb-1 flex items-center justify-between">
            <span className="muted font-medium">Console</span>
            <button className="muted" onClick={() => get().clearOutput()}>Clear</button>
          </div>
          <pre className="min-h-0 flex-1 overflow-auto whitespace-pre-wrap text-xs" aria-label="Debug console">
            {output.map((o, i) => (
              <span key={i} style={{ color: o.kind === "stderr" ? "var(--danger)" : o.kind === "console" ? "var(--muted)" : undefined }}>{o.text}</span>
            ))}
          </pre>
          <input
            className="input mt-1"
            aria-label="Evaluate in the paused program"
            placeholder={stopped ? "Evaluate an expression" : "Pause the program to evaluate"}
            disabled={!stopped}
            value={command}
            onChange={(e) => setCommand(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === "Enter" && command.trim()) {
                void get().evaluate(command);
                setCommand("");
              }
            }}
          />
        </div>
      </div>
    </div>
  );
}
