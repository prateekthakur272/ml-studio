import type { Step } from "@mlstudio/shared-types";
import { describe, expect, it } from "vitest";
import { freshId, layout, possibleNeeds } from "./graph";

const s = (id: string, needs: string[] = []): Step => ({ id, kind: "train", needs, config: {} });

describe("graph", () => {
  it("puts each step right of what it needs and stacks steps of a column", () => {
    const { nodes, edges } = layout([s("a"), s("b"), s("c", ["a", "b"]), s("d", ["c"])]);
    expect(nodes).toEqual([{ id: "a", column: 0, row: 0 }, { id: "b", column: 0, row: 1 }, { id: "c", column: 1, row: 0 }, { id: "d", column: 2, row: 0 }]);
    expect(edges).toEqual([{ from: "a", to: "c" }, { from: "b", to: "c" }, { from: "c", to: "d" }]);
  });

  it("draws a draft with a circle or a missing need without looping", () => {
    const { nodes, edges } = layout([s("a", ["b"]), s("b", ["a"]), s("c", ["gone"])]);
    expect(nodes.map((n) => n.id)).toEqual(["a", "b", "c"]);
    expect(nodes.every((n) => Number.isFinite(n.column))).toBe(true);
    expect(edges.some((e) => e.from === "gone")).toBe(false);
  });

  it("offers only needs that cannot make a circle", () => {
    const steps = [s("a"), s("b", ["a"]), s("c", ["b"])];
    expect(possibleNeeds(steps, "a")).toEqual([]);
    expect(possibleNeeds(steps, "b")).toEqual(["a"]);
    expect(possibleNeeds(steps, "c")).toEqual(["a", "b"]);
  });

  it("makes a free id", () => {
    expect(freshId([], "train")).toBe("train");
    expect(freshId([s("train"), s("train-2")], "train")).toBe("train-3");
  });
});
