import { appendLog, isRequirement } from "./envLog";

it("accepts names with versions and nothing else", () => {
  for (const ok of ["pandas", "pandas>=2", "numpy==1.26.*", "scikit-learn[extra]>=1.4,<2", "a.b_c-d"]) expect(isRequirement(ok)).toBe(true);
  for (const bad of ["", "  ", "--index-url=http://x", "git+https://x/y", "a b", "../x", "pkg; os_name=='nt'", "x".repeat(201)])
    expect(isRequirement(bad)).toBe(false);
});

it("keeps only the newest lines", () => {
  let lines: string[] = [];
  for (let i = 0; i < 5; i++) lines = appendLog(lines, String(i), 3);
  expect(lines).toEqual(["2", "3", "4"]);
});
