import type { Run } from "@mlstudio/shared-types";
import { describe, expect, it } from "vitest";
import { bestOf, durationText, latestOf, seriesOf } from "./series";

const run = (metrics: unknown, over: Partial<Run> = {}): Run => ({
  id: "r", projectId: "p", kind: "train", name: "n", status: "completed", config: {}, metrics: metrics as Run["metrics"],
  details: {}, logTail: "", runDir: "/r", output: null, error: null, progress: 1, resumedFrom: null, createdAt: 0, finishedAt: 90_000, ...over,
});

describe("series", () => {
  it("makes one line per measured number and ignores the epoch and non-numbers", () => {
    const s = seriesOf(run([
      { epoch: 1, train_loss: 1, val_acc: 0.5, note: "x" },
      { epoch: 2, train_loss: 0.5, val_acc: 0.7 },
    ]));
    expect(s.map((x) => x.name)).toEqual(["train_loss", "val_acc"]);
    expect(s[0]?.points).toEqual([{ x: 1, y: 1 }, { x: 2, y: 0.5 }]);
  });

  it("leaves a gap for a missing or non-finite value and numbers rows without an epoch", () => {
    const s = seriesOf(run([{ loss: 1 }, { loss: null }, { loss: 0.2 }]));
    expect(s[0]?.points).toEqual([{ x: 1, y: 1 }, { x: 3, y: 0.2 }]);
  });

  it("copes with metrics that are not a list of objects", () => {
    expect(seriesOf(run(null))).toEqual([]);
    expect(seriesOf(run([1, "a", null, []]))).toEqual([]);
  });

  it("finds the best by direction: lowest loss, highest accuracy", () => {
    const [loss, acc] = seriesOf(run([{ epoch: 1, val_loss: 0.9, val_acc: 0.4 }, { epoch: 2, val_loss: 0.3, val_acc: 0.8 }, { epoch: 3, val_loss: 0.4, val_acc: 0.7 }]));
    if (!loss || !acc) throw new Error("series missing");
    expect(bestOf(loss)).toEqual({ x: 2, y: 0.3 });
    expect(bestOf(acc)).toEqual({ x: 2, y: 0.8 });
    expect(latestOf(acc)).toEqual({ x: 3, y: 0.7 });
    expect(bestOf({ name: "x", points: [] })).toBeNull();
  });

  it("says how long a run took, counting up for one that is going", () => {
    expect(durationText(run([]), 0)).toBe("1m 30s");
    expect(durationText(run([], { finishedAt: null }), 5000)).toBe("5s");
    expect(durationText(run([], { finishedAt: 3_900_000 }), 0)).toBe("1h 5m");
  });
});
