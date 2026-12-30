import type { AccessGrant } from "@mlstudio/shared-types";
import { useEffect, useState } from "react";
import { toAppError } from "../../ipc";

export type PermissionsApi = {
  list: () => Promise<AccessGrant[]>;
  revoke: (path: string) => Promise<void>;
};

/** What this project may read outside its folder, and a way to take each permission back. */
export function PermissionsDialog({ api, onClose }: { api: PermissionsApi; onClose: () => void }) {
  const [grants, setGrants] = useState<AccessGrant[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const load = () => api.list().then(setGrants, (e) => setError(toAppError(e).message));
  useEffect(() => { void load(); }, []); // eslint-disable-line react-hooks/exhaustive-deps
  return (
    <div role="dialog" aria-label="Permissions" className="fixed inset-0 z-50 grid place-items-center bg-black/40">
      <div className="w-[560px] rounded-lg border p-5" style={{ background: "var(--bg)", borderColor: "var(--line)" }}>
        <h2 className="mb-1 text-base font-semibold">Permissions</h2>
        <p className="muted mb-3 text-xs">
          Besides its own folder (and any folders its projectspec.json names), this project's tools may read only what is listed here.
        </p>
        {error && <div role="alert" style={{ color: "var(--danger)" }}>{error}</div>}
        {grants !== null && grants.length === 0 && <div className="muted text-xs">Nothing outside the project has been allowed.</div>}
        <ul className="mb-3 max-h-64 overflow-auto text-xs" aria-label="Allowed paths">
          {grants?.map((g) => (
            <li key={g.path} className="flex items-center gap-2 py-1">
              <code className="flex-1 break-all">{g.path}</code>
              <button className="btn" onClick={async () => {
                try { await api.revoke(g.path); await load(); } catch (e) { setError(toAppError(e).message); }
              }}>Take back</button>
            </li>
          ))}
        </ul>
        <div className="flex justify-end"><button className="btn" onClick={onClose}>Close</button></div>
      </div>
    </div>
  );
}
