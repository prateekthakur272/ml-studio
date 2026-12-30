import type { DatasetSummary, MountInfo, SampleDetail, SampleEntry, SamplePage } from "@mlstudio/shared-types";
import { open } from "@tauri-apps/plugin-dialog";
import { useEffect, useState } from "react";
import { toAppError } from "../../ipc";

export type DatasetFilter = { split: string; classIndex: number | null; problemsOnly: boolean };

export type DatasetsApi = {
  describe: (path: string) => Promise<DatasetSummary>;
  samples: (path: string, filter: DatasetFilter, offset: number, limit: number) => Promise<SamplePage>;
  sample: (path: string, id: number, maxSide: number) => Promise<SampleDetail>;
  /** The datasets this project can name: mounted here, and only declared in its project file. */
  mounts: () => Promise<MountInfo[]>;
  mount: (path: string, name?: string) => Promise<MountInfo>;
  unmount: (name: string) => Promise<void>;
  /** Folders of sample data for testing (`mounts.dir` in projectspec.json): mounted by path like datasets, reached by name from notebooks. */
  folders?: {
    list: () => Promise<MountInfo[]>;
    mount: (path: string, name?: string) => Promise<MountInfo>;
    unmount: (name: string) => Promise<void>;
  };
};

export const PAGE = 48;

const FORMATS: Record<string, string> = { folders: "Image folders", coco: "COCO", yolo: "YOLO", voc: "Pascal VOC", csv: "CSV" };

/** A picture with its boxes drawn on it. The box corners are fractions of the picture. */
export function Picture({ sample, label }: { sample: SampleDetail; label?: string }) {
  if (!sample.imageBase64) return <div className="muted text-xs">No picture for this sample.</div>;
  return (
    <div className="relative inline-block" style={{ maxWidth: "100%" }}>
      <img alt={label ?? sample.name} src={`data:image/jpeg;base64,${sample.imageBase64}`} style={{ display: "block", maxWidth: "100%" }} />
      <svg viewBox="0 0 1 1" preserveAspectRatio="none" className="absolute inset-0 h-full w-full" aria-label="Boxes">
        {sample.boxes.map((b, i) => (
          <g key={i}>
            <rect x={b.corners[0]} y={b.corners[1]} width={Math.max(0, b.corners[2] - b.corners[0])} height={Math.max(0, b.corners[3] - b.corners[1])}
                  fill="none" stroke="#e1692a" strokeWidth="0.006" vectorEffect="non-scaling-stroke" />
          </g>
        ))}
      </svg>
    </div>
  );
}

function Thumb({ api, path, entry, selected, onSelect }: { api: DatasetsApi; path: string; entry: SampleEntry; selected: boolean; onSelect: () => void }) {
  const [picture, setPicture] = useState<SampleDetail | null>(null);
  const [failed, setFailed] = useState(false);
  useEffect(() => {
    let live = true;
    if (!entry.hasImage) return;
    api.sample(path, entry.id, 160).then((s) => live && setPicture(s), () => live && setFailed(true));
    return () => {
      live = false;
    };
  }, [api, path, entry.id, entry.hasImage]);
  return (
    <button className="flex w-[104px] flex-col items-center gap-1 rounded border p-1 text-xs" aria-pressed={selected} aria-label={`Sample ${entry.name}`}
            style={{ borderColor: selected ? "var(--accent)" : "var(--line)" }} onClick={onSelect}>
      <span className="grid h-[88px] w-full place-items-center overflow-hidden">
        {picture ? <Picture sample={picture} /> : <span className="muted">{!entry.hasImage ? "no picture" : failed ? "unreadable" : "…"}</span>}
      </span>
      <span className="w-full truncate" title={entry.name}>{entry.label ?? (entry.boxCount > 0 ? `${entry.boxCount} boxes` : entry.name)}</span>
    </button>
  );
}

/** Looks at an image dataset where it is: its classes and splits, a grid of samples with their labels or boxes, and
 *  what is wrong with some of them. The dataset is only read. */
export function DatasetsView({ api, onMountsChanged }: { api: DatasetsApi; onMountsChanged?: () => void }) {
  const [path, setPath] = useState("");
  const [shown, setShown] = useState("");
  const [summary, setSummary] = useState<DatasetSummary | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [filter, setFilter] = useState<DatasetFilter>({ split: "", classIndex: null, problemsOnly: false });
  const [offset, setOffset] = useState(0);
  const [page, setPage] = useState<SamplePage | null>(null);
  const [selected, setSelected] = useState<number | null>(null);
  const [detail, setDetail] = useState<SampleDetail | null>(null);
  const [mounts, setMounts] = useState<MountInfo[]>([]);
  const [folders, setFolders] = useState<MountInfo[]>([]);

  const refreshMounts = async () => {
    try {
      setMounts(await api.mounts());
    } catch (e) {
      setError(toAppError(e).message);
    }
    onMountsChanged?.();
  };
  const refreshFolders = async () => {
    if (!api.folders) return;
    try {
      setFolders(await api.folders.list());
    } catch (e) {
      setError(toAppError(e).message);
    }
  };
  useEffect(() => {
    void refreshMounts();
    void refreshFolders();
  }, [api]); // eslint-disable-line react-hooks/exhaustive-deps
  /** Mounts a place as a dataset (a new name from its folder, or `name` when the project file already names it), then opens it. */
  const mountAndOpen = async (chosen: string, name?: string) => {
    try {
      const m = await api.mount(chosen, name);
      await refreshMounts();
      setPath(m.path);
      void load(m.path);
    } catch (e) {
      setError(toAppError(e).message);
    }
  };

  const load = async (target: string) => {
    setBusy(true);
    setError(null);
    setSummary(null);
    setPage(null);
    setSelected(null);
    setDetail(null);
    try {
      setSummary(await api.describe(target));
      setShown(target);
      setFilter({ split: "", classIndex: null, problemsOnly: false });
      setOffset(0);
    } catch (e) {
      setError(toAppError(e).message);
    } finally {
      setBusy(false);
    }
  };

  useEffect(() => {
    if (!summary) return;
    let live = true;
    api.samples(shown, filter, offset, PAGE).then(
      (p) => live && setPage(p),
      (e) => live && setError(toAppError(e).message),
    );
    return () => {
      live = false;
    };
  }, [api, summary, shown, filter, offset]);

  useEffect(() => {
    if (selected === null) return setDetail(null);
    let live = true;
    api.sample(shown, selected, 640).then((d) => live && setDetail(d), (e) => live && setError(toAppError(e).message));
    return () => {
      live = false;
    };
  }, [api, shown, selected]);

  const splits = summary ? Object.keys(summary.splits).filter((s) => s !== "unassigned") : [];
  const change = (next: Partial<DatasetFilter>) => {
    setFilter((f) => ({ ...f, ...next }));
    setOffset(0);
    setSelected(null);
  };
  const last = page ? Math.min(offset + PAGE, page.total) : 0;

  return (
    <div className="flex h-full gap-3 p-3" aria-label="Datasets">
    <aside className="w-56 shrink-0 overflow-auto text-xs" aria-label="Mounted datasets">
      <div className="mb-1 flex gap-1">
        <button className="btn" onClick={async () => {
          const chosen = await open({ multiple: false, directory: true, title: "Mount a dataset folder" });
          if (typeof chosen === "string") await mountAndOpen(chosen);
        }}>Mount folder…</button>
        <button className="btn" onClick={async () => {
          const chosen = await open({ multiple: false, directory: false, title: "Mount an annotations file", filters: [{ name: "Annotations", extensions: ["json", "csv", "yaml", "yml"] }] });
          if (typeof chosen === "string") await mountAndOpen(chosen);
        }}>Mount file…</button>
      </div>
      <p className="muted mb-2">Datasets stay where they are: a project only reads them, by the path they are mounted at.</p>
      {mounts.length === 0 && <div className="muted">None mounted yet.</div>}
      <ul>
        {mounts.map((m) => (
          <li key={m.name} className="mb-2" aria-label={`Dataset ${m.name}`}>
            <div className="flex items-center gap-1">
              <button className="flex-1 truncate text-left font-semibold" disabled={!m.exists} onClick={() => { setPath(m.path); void load(m.path); }}>{m.name}</button>
              {m.source === "mounted" && <button className="btn" title="Take it out of this project (the data is not touched)" onClick={async () => { await api.unmount(m.name); await refreshMounts(); }}>Unmount</button>}
            </div>
            <div className="muted break-all">{m.path}</div>
            {!m.exists && <div style={{ color: "var(--danger)" }}>Not found on this computer.</div>}
            {m.source === "declared" && (
              <div>
                <span className="muted">Named in projectspec.json, not mounted here.</span>{" "}
                <button className="btn" onClick={async () => {
                  const chosen = await open({ multiple: false, directory: true, title: `Where is “${m.name}” on this computer?` });
                  if (typeof chosen === "string") await mountAndOpen(chosen, m.name);
                }}>Mount here…</button>
              </div>
            )}
            {m.declaredPath && <div className="muted">The project file says {m.declaredPath}.</div>}
          </li>
        ))}
      </ul>
      {api.folders && (
        <section aria-label="Sample folders" className="mt-4">
          <div className="mb-1 flex items-center gap-1">
            <strong className="flex-1">Sample folders</strong>
            <button className="btn" onClick={async () => {
              const chosen = await open({ multiple: false, directory: true, title: "Mount a folder of sample data" });
              if (typeof chosen !== "string") return;
              try {
                await api.folders!.mount(chosen);
              } catch (e) {
                setError(toAppError(e).message);
              }
              await refreshFolders();
            }}>Mount folder…</button>
          </div>
          <p className="muted mb-2">Small folders of data for trying things out. Notebooks find them by name in <code>MLSTUDIO_DIRECTORIES</code>; the project only reads them.</p>
          {folders.length === 0 && <div className="muted">None mounted yet.</div>}
          <ul>
            {folders.map((m) => (
              <li key={m.name} className="mb-2" aria-label={`Sample folder ${m.name}`}>
                <div className="flex items-center gap-1">
                  <span className="flex-1 truncate font-semibold">{m.name}</span>
                  {m.source === "mounted" && <button className="btn" onClick={async () => { await api.folders!.unmount(m.name); await refreshFolders(); }}>Unmount</button>}
                </div>
                <div className="muted break-all">{m.path}</div>
                {!m.exists && <div style={{ color: "var(--danger)" }}>Not found on this computer.</div>}
                {m.source === "declared" && <div className="muted">Named in mounts.dir in projectspec.json, not mounted here.</div>}
              </li>
            ))}
          </ul>
        </section>
      )}
    </aside>
    <div className="flex min-w-0 flex-1 flex-col gap-2 overflow-auto">
      <div className="flex gap-2">
        <input className="input flex-1" aria-label="Dataset" placeholder="/full/path/to/dataset (a folder, or an annotations file)" value={path}
               onChange={(e) => setPath(e.target.value)} onKeyDown={(e) => e.key === "Enter" && path.trim() && !busy && void load(path.trim())} />
        <button className="btn btn-primary" disabled={!path.trim() || busy} onClick={() => void load(path.trim())}>Open</button>
      </div>
      {busy && <div className="muted">Reading the dataset…</div>}
      {error && <div role="alert" style={{ color: "var(--danger)" }}>{error}</div>}
      {summary && (
        <>
          <div className="flex flex-wrap items-center gap-x-4 gap-y-1" aria-label="Dataset summary">
            <strong>{FORMATS[summary.format] ?? summary.format}</strong>
            <span className="muted">{summary.task}</span>
            <span>{summary.sampleCount.toLocaleString("en-US")} samples</span>
            {summary.task === "detection" && <span>{summary.boxCount.toLocaleString("en-US")} boxes</span>}
            {summary.unlabelledCount > 0 && <span className="muted">{summary.unlabelledCount} without labels</span>}
            {Object.entries(summary.splits).map(([name, n]) => <span key={name} className="muted">{name}: {n}</span>)}
          </div>
          {summary.notes.map((n) => <div key={n} className="muted text-xs">{n}</div>)}
          {summary.problemCount > 0 && (
            <details className="text-xs" open={false}>
              <summary style={{ color: "var(--danger)" }}>{summary.problemCount} problem{summary.problemCount === 1 ? "" : "s"}</summary>
              <ul aria-label="Problems">{summary.problems.slice(0, 20).map((p, i) => <li key={i}>{typeof p === "string" ? p : JSON.stringify(p)}</li>)}</ul>
              <button className="btn" onClick={() => change({ problemsOnly: !filter.problemsOnly })}>{filter.problemsOnly ? "Show all samples" : "Show only these samples"}</button>
            </details>
          )}
          <div className="flex flex-wrap items-center gap-2 text-xs">
            {splits.length > 0 && (
              <label className="flex items-center gap-1">Split
                <select className="input" aria-label="Split" value={filter.split} onChange={(e) => change({ split: e.target.value })}>
                  <option value="">all</option>{splits.map((s) => <option key={s}>{s}</option>)}
                </select></label>
            )}
            {summary.classes.length > 0 && (
              <label className="flex items-center gap-1">Class
                <select className="input" aria-label="Class" value={filter.classIndex ?? ""} onChange={(e) => change({ classIndex: e.target.value === "" ? null : Number(e.target.value) })}>
                  <option value="">all</option>{summary.classes.map((c) => <option key={c.index} value={c.index}>{c.name} ({c.count})</option>)}
                </select></label>
            )}
            {filter.problemsOnly && <span style={{ color: "var(--danger)" }}>only samples with problems</span>}
            <span className="flex-1" />
            {page && <span className="muted">{page.total === 0 ? "No samples match" : `${offset + 1}–${last} of ${page.total.toLocaleString("en-US")}`}</span>}
            <button className="btn" disabled={offset === 0} onClick={() => setOffset(Math.max(0, offset - PAGE))}>Previous</button>
            <button className="btn" disabled={!page || last >= page.total} onClick={() => setOffset(offset + PAGE)}>Next</button>
          </div>
          <div className="flex min-h-0 flex-1 gap-3">
            <div className="flex flex-1 flex-wrap content-start gap-2 overflow-auto" aria-label="Samples">
              {page?.samples.map((s) => <Thumb key={s.id} api={api} path={shown} entry={s} selected={s.id === selected} onSelect={() => setSelected(s.id)} />)}
            </div>
            {detail && (
              <aside className="w-[360px] shrink-0 overflow-auto text-xs" aria-label="Sample">
                <div className="mb-1"><strong>{detail.name}</strong></div>
                <Picture sample={detail} />
                <dl className="mt-2 grid grid-cols-[90px_1fr] gap-y-1">
                  {detail.label && (<><dt className="muted">Label</dt><dd>{detail.label}</dd></>)}
                  {detail.split && (<><dt className="muted">Split</dt><dd>{detail.split}</dd></>)}
                  {detail.imageSize && (<><dt className="muted">Size</dt><dd>{detail.imageSize[0]} × {detail.imageSize[1]}</dd></>)}
                  {detail.boxes.length > 0 && (<><dt className="muted">Boxes</dt><dd>{detail.boxes.map((b) => b.label || "?").join(", ")}</dd></>)}
                  {detail.row && (<><dt className="muted">Row</dt><dd className="break-all">{JSON.stringify(detail.row)}</dd></>)}
                </dl>
              </aside>
            )}
          </div>
        </>
      )}
    </div>
    </div>
  );
}
