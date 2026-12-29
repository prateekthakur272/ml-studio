import { useState } from "react";
import { isRequirement, OPTIONAL_EXTRAS } from "./envLog";
import type { PythonModel } from "./usePython";

/** The project's own packages: add, remove, create the environment. */
export function PackagesPanel({ python }: { python: PythonModel }) {
  const { env, busy, log, error } = python;
  const [text, setText] = useState("");
  const [extras, setExtras] = useState<string[]>([]);
  const valid = isRequirement(text);

  return (
    <div className="flex h-full flex-col gap-2 overflow-auto p-3">
      {error && (
        <div role="alert" className="flex justify-between rounded border px-3 py-2" style={{ borderColor: "var(--danger)", color: "var(--danger)" }}>
          <span>{error}</span>
          <button className="underline" onClick={python.clearError}>Dismiss</button>
        </div>
      )}

      {env && !env.ready && (
        <div className="rounded border p-3" style={{ borderColor: "var(--line)" }}>
          <div className="font-medium">This project has no Python environment yet</div>
          <p className="muted my-1">
            A private Python for this project: everything runs on it, including ML Studio's own services. It gets
            numpy, pandas, matplotlib, onnxruntime, ipykernel and the libraries ML Studio needs (a few hundred MB). You do
            not need Python installed: ML Studio downloads one of its own. Nothing else on your machine is changed. This
            needs an internet connection.
          </p>
          <div className="my-2 flex flex-wrap gap-3">
            {OPTIONAL_EXTRAS.map((name) => (
              <label key={name} className="flex items-center gap-1">
                <input
                  type="checkbox"
                  checked={extras.includes(name)}
                  onChange={(e) => setExtras(e.target.checked ? [...extras, name] : extras.filter((x) => x !== name))}
                />
                {name}
              </label>
            ))}
          </div>
          <button className="btn btn-primary" disabled={busy} onClick={() => void python.run({ kind: "create", extras })}>
            Create the environment
          </button>
        </div>
      )}

      {env?.ready && (
        <>
          <div className="flex items-center gap-2">
            <input
              className="input flex-1"
              aria-label="Package to add"
              placeholder="Add a package: pandas, numpy>=2, scikit-learn[extra]"
              value={text}
              onChange={(e) => setText(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter" && valid && !busy) {
                  void python.run({ kind: "add", requirements: [text.trim()] });
                  setText("");
                }
              }}
            />
            <button
              className="btn btn-primary"
              disabled={!valid || busy}
              onClick={() => {
                void python.run({ kind: "add", requirements: [text.trim()] });
                setText("");
              }}
            >
              Add
            </button>
            <button className="btn" disabled={busy} onClick={() => void python.run({ kind: "create", extras: [] })} title="Install exactly what the lock says, again">
              Reinstall
            </button>
          </div>
          {text.trim() !== "" && !valid && <div className="muted">Use a package name with an optional version, such as pandas&gt;=2.</div>}
          <div className="muted">
            {env.packages.length} packages · {env.packages.filter((p) => p.direct).length} added by you
          </div>
          <table className="w-full text-left">
            <tbody>
              {env.packages.map((p) => (
                <tr key={p.name} className="border-t" style={{ borderColor: "var(--line)" }}>
                  <td style={{ fontWeight: p.direct ? 600 : 400, color: p.direct || p.locked ? "var(--text)" : "var(--muted)" }}>{p.name}</td>
                  <td className="muted">{p.version}</td>
                  <td className="muted text-right">
                    {p.locked ? (
                      <span title="ML Studio's own services run on this environment and need it">part of ML Studio's runtime</span>
                    ) : !p.direct ? (
                      "needed by another package"
                    ) : p.name.toLowerCase() === "ipykernel" ? (
                      <span title="Notebooks cannot run without it">needed for notebooks</span>
                    ) : (
                      <button
                        className="btn"
                        aria-label={`Remove ${p.name}`}
                        disabled={busy}
                        onClick={() => void python.run({ kind: "remove", names: [p.name] })}
                      >
                        Remove
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </>
      )}

      {(busy || log.length > 0) && (
        <div className="rounded border p-2" style={{ borderColor: "var(--line)" }}>
          <div className="mb-1 flex items-center justify-between">
            <span className="font-medium">{busy ? "Working…" : "Last change"}</span>
            {busy && (
              <button className="btn" onClick={python.cancel}>Cancel</button>
            )}
          </div>
          <pre className="muted max-h-40 overflow-auto whitespace-pre-wrap text-xs">{log.join("\n")}</pre>
        </div>
      )}
    </div>
  );
}
