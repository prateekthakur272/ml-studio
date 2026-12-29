import type { AppSettings, Theme } from "@mlstudio/shared-types";
import { useState } from "react";
import { useSettings } from "../../stores/settings";

export function SettingsDialog({ onClose }: { onClose: () => void }) {
  const { settings, save, error } = useSettings();
  const [draft, setDraft] = useState<AppSettings>(settings);
  const number = (key: "editorFontSize" | "terminalFontSize") => (
    <input
      className="input w-20"
      type="number"
      min={8}
      max={32}
      aria-label={key}
      value={draft[key]}
      onChange={(e) => setDraft({ ...draft, [key]: Number(e.target.value) })}
    />
  );
  return (
    <div role="dialog" aria-label="Settings" className="fixed inset-0 grid place-items-center bg-black/40">
      <div className="w-[420px] rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
        <h2 className="mb-3 text-base font-semibold">Settings</h2>
        <div className="grid grid-cols-[150px_1fr] items-center gap-y-3">
          <label htmlFor="theme">Theme</label>
          <select
            id="theme"
            className="input"
            value={draft.theme}
            onChange={(e) => setDraft({ ...draft, theme: e.target.value as Theme })}
          >
            <option value="system">Follow the system</option>
            <option value="light">Light</option>
            <option value="dark">Dark</option>
          </select>
          <span>Editor font size</span>
          {number("editorFontSize")}
          <span>Terminal font size</span>
          {number("terminalFontSize")}
          <label htmlFor="restore">Reopen windows</label>
          <input
            id="restore"
            type="checkbox"
            checked={draft.restoreWindows}
            onChange={(e) => setDraft({ ...draft, restoreWindows: e.target.checked })}
          />
        </div>
        {error && <p role="alert" className="mt-3" style={{ color: "var(--danger)" }}>{error}</p>}
        <div className="mt-5 flex justify-end gap-2">
          <button className="btn" onClick={onClose}>Cancel</button>
          <button
            className="btn btn-primary"
            onClick={async () => {
              if (await save(draft)) onClose();
            }}
          >
            Save
          </button>
        </div>
      </div>
    </div>
  );
}
