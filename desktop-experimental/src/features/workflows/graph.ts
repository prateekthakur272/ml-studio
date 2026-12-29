import type { Step } from "@mlstudio/shared-types";

export type Node = { id: string; column: number; row: number };
export type Edge = { from: string; to: string };

/** Each step sits one column right of its furthest-left need; steps in a column are stacked in written order.
 *  Steps in a circle (or needing something missing) are placed in column 0 so a draft can still be drawn. */
export function layout(steps: Step[]): { nodes: Node[]; edges: Edge[] } {
  const byId = new Map(steps.map((s) => [s.id, s]));
  const memo = new Map<string, number>();
  const depth = (id: string, trail: Set<string>): number => {
    const known = memo.get(id);
    if (known !== undefined) return known;
    const step = byId.get(id);
    if (!step || trail.has(id)) return 0;
    trail.add(id);
    const d = step.needs.filter((n) => byId.has(n)).reduce((m, n) => Math.max(m, depth(n, trail) + 1), 0);
    trail.delete(id);
    memo.set(id, d);
    return d;
  };
  const rows = new Map<number, number>();
  const nodes = steps.map((s) => {
    const column = depth(s.id, new Set());
    const row = rows.get(column) ?? 0;
    rows.set(column, row + 1);
    return { id: s.id, column, row };
  });
  const edges = steps.flatMap((s) => s.needs.filter((n) => byId.has(n)).map((n) => ({ from: n, to: s.id })));
  return { nodes, edges };
}

/** What `needs` could be offered for a step: every other step that does not (directly or not) need this one. */
export function possibleNeeds(steps: Step[], id: string): string[] {
  const needsOf = new Map(steps.map((s) => [s.id, s.needs]));
  const dependsOnMe = (other: string, seen = new Set<string>()): boolean => {
    if (seen.has(other)) return false;
    seen.add(other);
    return (needsOf.get(other) ?? []).some((n) => n === id || dependsOnMe(n, seen));
  };
  return steps.map((s) => s.id).filter((other) => other !== id && !dependsOnMe(other));
}

/** A free id for a new step: train, train-2, train-3... */
export function freshId(steps: Step[], kind: string): string {
  const taken = new Set(steps.map((s) => s.id));
  if (!taken.has(kind)) return kind;
  for (let n = 2; ; n++) if (!taken.has(`${kind}-${n}`)) return `${kind}-${n}`;
}
