import type { NodeInfo } from "@mlstudio/shared-types";

export const NODE_W = 150;
export const NODE_H = 34;
export const GAP_X = 44;
export const GAP_Y = 14;
/** A graph with more operators than this is not drawn: the picture would be unreadable. The list stays. */
export const MAX_DRAWN = 400;

export type Placed = { index: number; column: number; row: number; x: number; y: number };
export type Link = { from: number; to: number; tensor: string };
export type Layout = { nodes: Placed[]; links: Link[]; width: number; height: number };

/** Operators in columns by how many operators come before them, joined by the tensors they hand on. A tensor that no
 *  operator makes (a model input or a weight) has no line. Operators that wait on each other in a circle (not
 *  a valid model) are put in the first column rather than looping. */
export function layoutGraph(nodes: NodeInfo[]): Layout {
  if (nodes.length === 0) return { nodes: [], links: [], width: 0, height: 0 };
  const maker = new Map<string, number>();
  nodes.forEach((n, i) => n.outputs.forEach((t) => maker.set(t, i)));
  const depth = new Array<number>(nodes.length).fill(-1);
  const visiting = new Set<number>();
  // Iterative, because a long model is a deep chain.
  for (let start = 0; start < nodes.length; start++) {
    if (depth[start] !== -1) continue;
    const stack: Array<{ node: number; next: number }> = [{ node: start, next: 0 }];
    visiting.add(start);
    while (stack.length > 0) {
      const frame = stack[stack.length - 1]!;
      const inputs = nodes[frame.node]!.inputs;
      if (frame.next < inputs.length) {
        const made = maker.get(inputs[frame.next++]!);
        if (made !== undefined && made !== frame.node && depth[made] === -1 && !visiting.has(made)) {
          visiting.add(made);
          stack.push({ node: made, next: 0 });
        }
        continue;
      }
      let d = 0;
      for (const t of inputs) {
        const made = maker.get(t);
        if (made !== undefined && made !== frame.node && depth[made] !== -1) d = Math.max(d, depth[made]! + 1);
      }
      depth[frame.node] = d;
      visiting.delete(frame.node);
      stack.pop();
    }
  }
  const rows = new Map<number, number>();
  const placed: Placed[] = nodes.map((_, index) => {
    const column = Math.max(0, depth[index] ?? 0);
    const row = rows.get(column) ?? 0;
    rows.set(column, row + 1);
    return { index, column, row, x: 8 + column * (NODE_W + GAP_X), y: 8 + row * (NODE_H + GAP_Y) };
  });
  const links: Link[] = [];
  nodes.forEach((n, to) => {
    const seen = new Set<number>();
    for (const t of n.inputs) {
      const from = maker.get(t);
      if (from !== undefined && from !== to && !seen.has(from)) {
        seen.add(from);
        links.push({ from, to, tensor: t });
      }
    }
  });
  const columns = Math.max(0, ...placed.map((p) => p.column)) + 1;
  const tallest = Math.max(0, ...rows.values());
  return { nodes: placed, links, width: 16 + columns * (NODE_W + GAP_X) - GAP_X, height: 16 + tallest * (NODE_H + GAP_Y) - GAP_Y };
}
