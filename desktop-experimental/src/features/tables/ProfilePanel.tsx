import type { ColumnProfile } from "@mlstudio/shared-types";
import { formatCount, formatStat, histogramBars, nullShare } from "./format";
import type { TableView } from "./tableView";

function Histogram({ p }: { p: ColumnProfile }) {
  if (!p.histogram) return null;
  const bars = histogramBars(p.histogram.counts);
  const end = p.histogram.start + p.histogram.width * bars.length;
  return (
    <div>
      <svg role="img" aria-label={`Distribution of ${p.name}`} viewBox={`0 0 ${bars.length * 6} 30`} width="100%" height="40" preserveAspectRatio="none">
        {bars.map((b, i) => (
          <rect key={i} x={i * 6 + 0.5} y={30 - b * 30} width="5" height={b * 30} fill="var(--accent)" />
        ))}
      </svg>
      <div className="muted flex justify-between text-xs"><span>{formatStat(p.histogram.start)}</span><span>{formatStat(end)}</span></div>
    </div>
  );
}

function Card({ p }: { p: ColumnProfile }) {
  const share = nullShare(p);
  const stat = (label: string, v: unknown) => v === undefined || v === null ? null : <span key={label} className="mr-2"><span className="muted">{label}</span> {typeof v === "number" ? formatStat(v) : String(v)}</span>;
  return (
    <div className="mb-2 rounded border p-2" style={{ borderColor: "var(--line)" }}>
      <div className="flex justify-between"><span className="font-medium">{p.name}</span><span className="muted">{p.type.toLowerCase()}</span></div>
      <div className="muted text-xs">
        {formatCount(p.count)} values · {formatCount(p.nulls)} missing ({(share * 100).toFixed(share > 0 && share < 0.01 ? 1 : 0)}%) · ~{formatCount(p.distinct)} distinct
      </div>
      <div className="my-1 h-1 rounded" style={{ background: "var(--line)" }} title={`${(share * 100).toFixed(1)}% missing`}>
        <div className="h-1 rounded" style={{ width: `${share * 100}%`, background: share > 0.2 ? "var(--danger)" : "var(--muted)" }} />
      </div>
      <div className="text-xs">
        {[stat("min", p.min), stat("max", p.max), stat("mean", p.mean), stat("std", p.std), stat("median", p.median), stat("q25", p.q25), stat("q75", p.q75), stat("shortest", p.minLength), stat("longest", p.maxLength)]}
      </div>
      <Histogram p={p} />
      {p.top && (
        <ul className="mt-1 text-xs">
          {p.top.map((t, i) => (
            <li key={i} className="flex justify-between"><span className="truncate">{String(t.value)}</span><span className="muted">{formatCount(t.count)}</span></li>
          ))}
        </ul>
      )}
    </div>
  );
}

/** Per-column counts, statistics and distributions of the open table. */
export function ProfilePanel({ view }: { view: TableView }) {
  const profile = view((s) => s.profile);
  const busy = view((s) => s.profiling);
  return (
    <aside className="w-80 shrink-0 overflow-auto border-l p-2" style={{ borderColor: "var(--line)" }} aria-label="Column profile">
      {busy && <div className="muted">Profiling the whole table…</div>}
      {profile && (
        <>
          <div className="mb-2">
            <div className="font-medium">{formatCount(profile.rowCount)} rows</div>
            <div className="muted text-xs">{profile.duplicateRows === 0 ? "No duplicate rows" : `${formatCount(profile.duplicateRows)} duplicate rows`}</div>
          </div>
          {profile.columns.map((c) => <Card key={c.name} p={c} />)}
        </>
      )}
    </aside>
  );
}
