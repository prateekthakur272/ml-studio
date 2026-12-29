import type { Point } from "./series";

export type Line = { label: string; color: string; points: Point[] };

const W = 360;
const H = 160;
const PAD = { left: 44, right: 10, top: 10, bottom: 22 };

/** "0.1234", "12.3", "1.2e-5": enough digits to tell neighbours apart without clutter. */
export function tick(value: number): string {
  if (value === 0) return "0";
  const a = Math.abs(value);
  if (a >= 1000 || a < 0.001) return value.toExponential(1);
  return a >= 10 ? value.toFixed(1) : value.toPrecision(3);
}

/** Lines over epochs. Real values only: no smoothing, gaps stay gaps. */
export function LineChart({ title, lines }: { title: string; lines: Line[] }) {
  const all = lines.flatMap((l) => l.points);
  if (all.length === 0) {
    return (
      <figure className="chart" aria-label={title}>
        <figcaption className="muted">{title}: no values yet</figcaption>
      </figure>
    );
  }
  const xs = all.map((p) => p.x);
  const ys = all.map((p) => p.y);
  const [x0, x1] = [Math.min(...xs), Math.max(...xs)];
  let [y0, y1] = [Math.min(...ys), Math.max(...ys)];
  if (y0 === y1) {
    y0 -= 0.5;
    y1 += 0.5;
  }
  const px = (x: number) => PAD.left + (x1 === x0 ? (W - PAD.left - PAD.right) / 2 : ((x - x0) / (x1 - x0)) * (W - PAD.left - PAD.right));
  const py = (y: number) => PAD.top + (1 - (y - y0) / (y1 - y0)) * (H - PAD.top - PAD.bottom);
  return (
    <figure className="chart" aria-label={title}>
      <figcaption className="text-xs">{title}</figcaption>
      <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={`${title} by epoch`} style={{ width: "100%", maxWidth: 520 }}>
        <line x1={PAD.left} y1={PAD.top} x2={PAD.left} y2={H - PAD.bottom} stroke="var(--line)" />
        <line x1={PAD.left} y1={H - PAD.bottom} x2={W - PAD.right} y2={H - PAD.bottom} stroke="var(--line)" />
        <text x={PAD.left - 4} y={PAD.top + 4} textAnchor="end" fontSize="9" fill="var(--muted)">{tick(y1)}</text>
        <text x={PAD.left - 4} y={H - PAD.bottom} textAnchor="end" fontSize="9" fill="var(--muted)">{tick(y0)}</text>
        <text x={PAD.left} y={H - 6} fontSize="9" fill="var(--muted)">{x0}</text>
        <text x={W - PAD.right} y={H - 6} textAnchor="end" fontSize="9" fill="var(--muted)">{x1}</text>
        {lines.map((line) => (
          <g key={line.label}>
            <polyline
              fill="none" stroke={line.color} strokeWidth="1.6"
              points={line.points.map((p) => `${px(p.x).toFixed(1)},${py(p.y).toFixed(1)}`).join(" ")}
            />
            {line.points.map((p) => (
              <circle key={p.x} cx={px(p.x)} cy={py(p.y)} r="2" fill={line.color}><title>{`${line.label}: ${tick(p.y)} at ${p.x}`}</title></circle>
            ))}
          </g>
        ))}
      </svg>
      <div className="flex flex-wrap gap-x-3 text-xs">
        {lines.map((l) => (
          <span key={l.label}><span style={{ color: l.color }}>■</span> {l.label}</span>
        ))}
      </div>
    </figure>
  );
}
