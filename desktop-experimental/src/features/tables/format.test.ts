import { describeFilter, formatCell, formatCount, formatStat, histogramBars, isBinaryTable, isTableFile, nullShare } from "./format";

it("shows missing values as missing, numbers as numbers, nested values as JSON", () => {
  expect(formatCell(null)).toEqual({ text: "null", kind: "null" });
  expect(formatCell(undefined).kind).toBe("null");
  expect(formatCell(42)).toEqual({ text: "42", kind: "number" });
  expect(formatCell(0.1 + 0.2)).toEqual({ text: "0.3", kind: "number" });
  expect(formatCell("")).toEqual({ text: "", kind: "text" });
  expect(formatCell([1, 2])).toEqual({ text: "[1,2]", kind: "nested" });
  expect(formatCell({ a: 1 }).kind).toBe("nested");
  expect(formatCell(true).text).toBe("true");
});

it("groups digits", () => {
  expect(formatCount(1234567)).toBe("1,234,567");
  expect(formatStat(1234.567)).toBe("1,234.6");
  expect(formatStat(0.123456)).toBe("0.1235");
  expect(formatStat(7)).toBe("7");
  expect(formatStat(null)).toBe("–");
});

it("describes filters in words", () => {
  expect(describeFilter({ column: "age", op: "gt", value: 30 })).toBe("age > 30");
  expect(describeFilter({ column: "name", op: "contains", value: "an" })).toBe('name contains "an"');
  expect(describeFilter({ column: "score", op: "isnull" })).toBe("score is missing");
});

it("scales histogram bars to the tallest", () => {
  expect(histogramBars([1, 2, 4])).toEqual([0.25, 0.5, 1]);
  expect(histogramBars([0, 0])).toEqual([0, 0]);
  expect(histogramBars([])).toEqual([]);
});

it("computes the share of missing values", () => {
  expect(nullShare({ count: 3, nulls: 1 } as never)).toBeCloseTo(0.25);
  expect(nullShare({ count: 0, nulls: 0 } as never)).toBe(0);
});

it("knows which files are tables, and which cannot be read as text", () => {
  for (const f of ["a.csv", "b.PARQUET", "c.jsonl", "d.arrow", "e.tsv", "x/y.feather"]) expect(isTableFile(f)).toBe(true);
  for (const f of ["a.py", "b.txt", "csvfile", "c.xlsx"]) expect(isTableFile(f)).toBe(false);
  expect(isBinaryTable("a.parquet")).toBe(true);
  expect(isBinaryTable("a.csv")).toBe(false);
});
