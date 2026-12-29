import { useEffect, useRef, useState } from "react";

function Shell({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <div role="dialog" aria-label={title} className="fixed inset-0 z-50 grid place-items-center bg-black/40">
      <div className="w-[420px] rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
        <h2 className="mb-3 text-base font-semibold">{title}</h2>
        {children}
      </div>
    </div>
  );
}

/** Asks for one line of text; `validate` returns a message, or null when the text is acceptable. */
export function PromptDialog({
  title,
  label,
  initial = "",
  action,
  validate,
  onSubmit,
  onCancel,
}: {
  title: string;
  label: string;
  initial?: string;
  action: string;
  validate: (text: string) => string | null;
  onSubmit: (text: string) => void;
  onCancel: () => void;
}) {
  const [text, setText] = useState(initial);
  const input = useRef<HTMLInputElement>(null);
  useEffect(() => {
    input.current?.focus();
    input.current?.select();
  }, []);
  const problem = text === initial && initial !== "" ? "" : validate(text);
  const submit = () => !validate(text) && onSubmit(text.trim());
  return (
    <Shell title={title}>
      <label htmlFor="prompt-input" className="mb-1 block">{label}</label>
      <input
        id="prompt-input"
        ref={input}
        className="input w-full"
        value={text}
        onChange={(e) => setText(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter") submit();
          if (e.key === "Escape") onCancel();
        }}
      />
      <div className="muted mt-1 h-4 text-xs">{text !== "" && problem ? problem : ""}</div>
      <div className="mt-3 flex justify-end gap-2">
        <button className="btn" onClick={onCancel}>Cancel</button>
        <button className="btn btn-primary" disabled={!!validate(text)} onClick={submit}>{action}</button>
      </div>
    </Shell>
  );
}

export function ConfirmDialog({
  title,
  message,
  action,
  danger,
  onConfirm,
  onCancel,
}: {
  title: string;
  message: string;
  action: string;
  danger?: boolean;
  onConfirm: () => void;
  onCancel: () => void;
}) {
  return (
    <Shell title={title}>
      <p className="mb-4">{message}</p>
      <div className="flex justify-end gap-2">
        <button className="btn" onClick={onCancel}>Cancel</button>
        <button className="btn btn-primary" style={danger ? { background: "var(--danger)", borderColor: "var(--danger)" } : undefined} onClick={onConfirm}>
          {action}
        </button>
      </div>
    </Shell>
  );
}

/** Three ways out of closing a file with unsaved changes. */
export function SaveChangesDialog({
  name,
  onSave,
  onDiscard,
  onCancel,
}: {
  name: string;
  onSave: () => void;
  onDiscard: () => void;
  onCancel: () => void;
}) {
  return (
    <Shell title="Unsaved changes">
      <p className="mb-4">Do you want to save the changes to {name} before closing it?</p>
      <div className="flex justify-end gap-2">
        <button className="btn" onClick={onCancel}>Cancel</button>
        <button className="btn" onClick={onDiscard}>Don't save</button>
        <button className="btn btn-primary" onClick={onSave}>Save</button>
      </div>
    </Shell>
  );
}
