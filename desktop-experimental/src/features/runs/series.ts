import type { Run } from "@mlstudio/shared-types";

export type Point = { x: number; y: number };
export type Series = { name: string; points: Point[] };

/** Keys of a metrics row that are not measurements. */
const NOT_METRICS = new Set(["epoch", "event", "step", "time", "lr_step"]);

/** The metrics rows of a run (the host stores them as JSON). */
export function rowsOf(run: Run): Record<string, unknown>[] {
  const rows: unknown[] = Array.isArray(run.metrics) ? run.metrics : [];
  return rows.filter((r): r is Record<string, unknown> => typeof r === "object" && r !== null && !Array.isArray(r));
}

/** One line per measured number, by epoch. A row without a finite value for a metric leaves a gap, not a zero. */
export function seriesOf(run: Run): Series[] {
  const rows = rowsOf(run);
  const byName = new Map<string, Point[]>();
  rows.forEach((row, index) => {
    const x = typeof row.epoch === "number" ? row.epoch : index + 1;
    for (const [key, value] of Object.entries(row)) {
      if (NOT_METRICS.has(key) || typeof value !== "number" || !Number.isFinite(value)) continue;
      const list = byName.get(key) ?? [];
      list.push({ x, y: value });
      byName.set(key, list);
    }
  });
  return [...byName].map(([name, points]) => ({ name, points }));
}

/** Loss-like metrics go down when better; accuracy-like go up. */
export const lowerIsBetter = (name: string) => /loss|error|err|mse|mae|rmse/i.test(name);

/** The best value of a metric over the epochs, with the epoch it happened at. */
export function bestOf(series: Series): Point | null {
  if (series.points.length === 0) return null;
  const better = lowerIsBetter(series.name) ? (a: number, b: number) => a < b : (a: number, b: number) => a > b;
  return series.points.reduce((best, p) => (better(p.y, best.y) ? p : best));
}

export function latestOf(series: Series): Point | null {
  return series.points.at(-1) ?? null;
}

/** How long a run took, in words. Unfinished runs count up to `now`. */
export function durationText(run: Run, now: number): string {
  const seconds = Math.max(0, Math.round(((run.finishedAt ?? now) - run.createdAt) / 1000));
  if (seconds < 60) return `${seconds}s`;
  const minutes = Math.floor(seconds / 60);
  if (minutes < 60) return `${minutes}m ${seconds % 60}s`;
  return `${Math.floor(minutes / 60)}h ${minutes % 60}m`;
}
