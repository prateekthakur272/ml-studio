import { diffLines } from "./lineDiff";

const none = { added: [], modified: [], deleted: [] };

it("finds nothing when the text is the same", () => {
  expect(diffLines("a\nb\nc", "a\nb\nc")).toEqual(none);
  expect(diffLines("", "")).toEqual(none);
});

it("marks added, changed and removed lines", () => {
  expect(diffLines("a\nb\nc", "a\nb\nc\nd")).toEqual({ ...none, added: [4] });
  expect(diffLines("a\nb\nc", "a\nB\nc")).toEqual({ ...none, modified: [2] });
  expect(diffLines("a\nb\nc", "a\nc")).toEqual({ ...none, deleted: [2] });
  expect(diffLines("a\nb\nc", "a\nb")).toEqual({ ...none, deleted: [3] });
});

it("treats a replacement of several lines by more lines as changed then added", () => {
  expect(diffLines("a\nb\nc", "a\nX\nY\nZ\nc")).toEqual({ ...none, modified: [2], added: [3, 4] });
});

it("treats a replacement by fewer lines as changed and removed", () => {
  expect(diffLines("a\nb\nc\nd", "a\nX\nd")).toEqual({ ...none, modified: [2], deleted: [3] });
});

it("finds separate hunks", () => {
  expect(diffLines("1\n2\n3\n4\n5\n6", "1\nTWO\n3\n4\n5\nSIX\n7")).toEqual({ ...none, modified: [2, 6], added: [7] });
});

it("a new file is all added, and an emptied file has its lines removed", () => {
  expect(diffLines("", "a\nb")).toEqual({ ...none, added: [1, 2] });
  expect(diffLines("a\nb", "")).toEqual({ ...none, deleted: [1] });
});

it("shows an enormous change as one block instead of taking forever", () => {
  const old = Array.from({ length: 5000 }, (_, i) => `old ${i}`).join("\n");
  const fresh = Array.from({ length: 5000 }, (_, i) => `new ${i}`).join("\n");
  const started = Date.now();
  const d = diffLines(old, fresh);
  expect(Date.now() - started).toBeLessThan(1000);
  expect(d.modified).toHaveLength(5000);
});
