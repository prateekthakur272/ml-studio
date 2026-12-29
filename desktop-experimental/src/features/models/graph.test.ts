import type { NodeInfo } from "@mlstudio/shared-types";
import { describe, expect, it } from "vitest";
import { GAP_X, layoutGraph, NODE_H, NODE_W } from "./graph";

const n = (name: string, inputs: string[], outputs: string[]): NodeInfo => ({ name, operator: "Op", inputs, outputs });

describe("layoutGraph", () => {
  it("puts each operator one column after the last operator it waits for", () => {
    const { nodes, links } = layoutGraph([n("a", ["x"], ["t1"]), n("b", ["t1"], ["t2"]), n("c", ["t1", "w"], ["t3"]), n("d", ["t2", "t3"], ["y"])]);
    expect(nodes.map((p) => [p.column, p.row])).toEqual([[0, 0], [1, 0], [1, 1], [2, 0]]);
    expect(links.map((l) => `${l.from}>${l.to}:${l.tensor}`)).toEqual(["0>1:t1", "0>2:t1", "1>3:t2", "2>3:t3"]);
  });

  it("draws no line for a tensor no operator makes, and one line however many tensors join two operators", () => {
    const { links } = layoutGraph([n("a", ["input", "weights"], ["p", "q"]), n("b", ["p", "q"], ["y"])]);
    expect(links).toEqual([{ from: 0, to: 1, tensor: "p" }]);
  });

  it("places by the longest way in, not the shortest", () => {
    const { nodes } = layoutGraph([n("a", [], ["t1"]), n("b", ["t1"], ["t2"]), n("c", ["t2"], ["t3"]), n("skip", ["t1", "t3"], ["y"])]);
    expect(nodes[3]!.column).toBe(3);
  });

  it("does not depend on the order the operators are listed in", () => {
    const { nodes } = layoutGraph([n("last", ["t2"], ["y"]), n("mid", ["t1"], ["t2"]), n("first", ["x"], ["t1"])]);
    expect(nodes.map((p) => p.column)).toEqual([2, 1, 0]);
  });

  it("copes with a circle, a self loop and nothing at all without looping", () => {
    const circle = layoutGraph([n("a", ["tb"], ["ta"]), n("b", ["ta"], ["tb"]), n("c", ["tc"], ["tc"])]);
    expect(circle.nodes.length).toBe(3);
    expect(circle.nodes.every((p) => Number.isFinite(p.x) && p.column >= 0)).toBe(true);
    expect(circle.links.some((l) => l.from === l.to)).toBe(false);
    expect(layoutGraph([])).toEqual({ nodes: [], links: [], width: 0, height: 0 });
  });

  it("handles a very long chain without recursion and sizes the picture to fit", () => {
    const chain = Array.from({ length: 5000 }, (_, i) => n(`n${i}`, [`t${i}`], [`t${i + 1}`]));
    const { nodes, width, height } = layoutGraph(chain);
    expect(nodes[4999]!.column).toBe(4999);
    expect(width).toBe(16 + 5000 * (NODE_W + GAP_X) - GAP_X);
    expect(height).toBe(16 + NODE_H);
  });
});
