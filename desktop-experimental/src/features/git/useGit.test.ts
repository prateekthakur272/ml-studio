import { changeLetter, foldersOf } from "./useGit";

it("marks the folders above every changed file", () => {
  expect([...foldersOf(["a/b/c.py", "a/d.py", "top.py"])].sort()).toEqual(["a", "a/b"]);
  expect(foldersOf([]).size).toBe(0);
});

it("has a letter for every kind of change", () => {
  expect(["modified", "added", "deleted", "renamed", "untracked", "conflicted", "other"].map((c) => changeLetter(c as never))).toEqual(["M", "A", "D", "R", "U", "!", "·"]);
});
