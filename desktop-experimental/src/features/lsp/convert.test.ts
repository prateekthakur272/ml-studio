import { fromUri, locationsOf, markdownOf, toLspPosition, toMarker, toMonacoRange, toUri } from "./convert";

it("moves between 0-based and 1-based positions", () => {
  expect(toLspPosition(3, 5)).toEqual({ line: 2, character: 4 });
  expect(toMonacoRange({ start: { line: 0, character: 0 }, end: { line: 1, character: 7 } })).toEqual({
    startLineNumber: 1, startColumn: 1, endLineNumber: 2, endColumn: 8,
  });
});

it("builds and reads file URIs, with spaces and non-ASCII names", () => {
  const uri = toUri("/Users/a/My Project", "src/modèle v2.py");
  expect(uri).toBe("file:///Users/a/My%20Project/src/mod%C3%A8le%20v2.py");
  expect(fromUri("/Users/a/My Project", uri)).toBe("src/modèle v2.py");
  expect(toUri("/p/", "a.py")).toBe("file:///p/a.py");
});

it("handles Windows paths", () => {
  const uri = toUri("C:\\Users\\a\\proj", "m.py");
  expect(uri).toBe("file:///C:/Users/a/proj/m.py");
  expect(fromUri("C:\\Users\\a\\proj", uri)).toBe("m.py");
});

it("knows a file outside the project from one inside it", () => {
  expect(fromUri("/p", "file:///other/x.py")).toBeNull();
  expect(fromUri("/p", "file:///p2/x.py")).toBeNull();
  expect(fromUri("/p", "untitled:Untitled-1")).toBeNull();
  expect(fromUri("/p", "file:///p/%E0%A4%A")).toBeNull();
});

it("turns every shape of documentation into Markdown", () => {
  expect(markdownOf("plain")).toBe("plain");
  expect(markdownOf({ kind: "markdown", value: "**b**" })).toBe("**b**");
  expect(markdownOf({ language: "python", value: "x: int" })).toBe("```python\nx: int\n```");
  expect(markdownOf(["a", { kind: "plaintext", value: "b" }])).toBe("a\n\nb");
  expect(markdownOf(null)).toBe("");
});

it("makes markers: severities, codes, and ranges that would be invisible", () => {
  const m = toMarker({ range: { start: { line: 4, character: 9 }, end: { line: 4, character: 9 } }, message: "bad", severity: 1, code: "reportX" });
  expect(m).toMatchObject({ startLineNumber: 5, startColumn: 10, endColumn: 11, severity: 8, message: "bad (reportX)" });
  expect(toMarker({ range: { start: { line: 0, character: 0 }, end: { line: 0, character: 3 } }, message: "w", severity: 2 }).severity).toBe(4);
  expect(toMarker({ range: { start: { line: 0, character: 0 }, end: { line: 0, character: 3 } }, message: "i" }).severity).toBe(8);
});

it("reads a location answer in any of its shapes", () => {
  const range = { start: { line: 1, character: 2 }, end: { line: 1, character: 5 } };
  expect(locationsOf(null)).toEqual([]);
  expect(locationsOf({ uri: "u", range })).toEqual([{ uri: "u", range }]);
  expect(locationsOf([{ uri: "a", range }, { targetUri: "b", targetRange: range, targetSelectionRange: range }]).map((l) => l.uri)).toEqual(["a", "b"]);
});
