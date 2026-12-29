// Conversions between the language server's world (0-based positions, `file://` URIs, its own kinds) and
// the editor's (1-based lines and columns). Plain data in and out, so they can be tested without a browser.

export type LspPosition = { line: number; character: number };
export type LspRange = { start: LspPosition; end: LspPosition };
export type MonacoRangeLike = { startLineNumber: number; startColumn: number; endLineNumber: number; endColumn: number };

export const toLspPosition = (lineNumber: number, column: number): LspPosition => ({ line: lineNumber - 1, character: column - 1 });

export const toMonacoRange = (r: LspRange): MonacoRangeLike => ({
  startLineNumber: r.start.line + 1,
  startColumn: r.start.character + 1,
  endLineNumber: r.end.line + 1,
  endColumn: r.end.character + 1,
});

/** `file:///abs/root/rel/path.py` for a project-relative path. */
export function toUri(root: string, path: string): string {
  const base = root.replace(/\\/g, "/").replace(/\/+$/, "");
  const absolute = `${base.startsWith("/") ? "" : "/"}${base}/${path}`;
  return "file://" + absolute.split("/").map((part) => encodeURIComponent(part).replace(/%3A/gi, ":")).join("/");
}

/** The project-relative path of a `file://` URI inside the project, or null for any other file. */
export function fromUri(root: string, uri: string): string | null {
  if (!uri.startsWith("file://")) return null;
  let path: string;
  try {
    path = decodeURIComponent(uri.slice("file://".length));
  } catch {
    return null;
  }
  const base = root.replace(/\\/g, "/").replace(/\/+$/, "");
  const normal = path.replace(/^\/([A-Za-z]:)/, "$1");
  const prefix = base.replace(/^\/([A-Za-z]:)/, "$1") + "/";
  return normal.startsWith(prefix) ? normal.slice(prefix.length) : null;
}

type Markup = string | { kind?: string; value: string } | { language: string; value: string };

/** Hover and documentation come as a string, a marked string, markup, or a list of them: one Markdown text. */
export function markdownOf(contents: Markup | Markup[] | null | undefined): string {
  if (!contents) return "";
  if (Array.isArray(contents)) return contents.map(markdownOf).filter(Boolean).join("\n\n");
  if (typeof contents === "string") return contents;
  if ("language" in contents) return "```" + contents.language + "\n" + contents.value + "\n```";
  return contents.value;
}

// Severities as the editor numbers them (MarkerSeverity): Hint 1, Info 2, Warning 4, Error 8.
const SEVERITY: Record<number, number> = { 1: 8, 2: 4, 3: 2, 4: 1 };

export type LspDiagnostic = { range: LspRange; message: string; severity?: number; code?: string | number; source?: string };

export function toMarker(d: LspDiagnostic) {
  const r = toMonacoRange(d.range);
  return {
    ...r,
    // An empty range would draw nothing: underline at least the character there.
    endColumn: r.endLineNumber === r.startLineNumber && r.endColumn <= r.startColumn ? r.startColumn + 1 : r.endColumn,
    severity: SEVERITY[d.severity ?? 1] ?? 8,
    message: d.code !== undefined && d.code !== "" ? `${d.message} (${d.code})` : d.message,
    source: d.source ?? "pyright",
  };
}

/** LSP CompletionItemKind (1–25) to the editor's name for the same thing. */
export const COMPLETION_KIND: Record<number, string> = {
  1: "Text", 2: "Method", 3: "Function", 4: "Constructor", 5: "Field", 6: "Variable", 7: "Class", 8: "Interface",
  9: "Module", 10: "Property", 11: "Unit", 12: "Value", 13: "Enum", 14: "Keyword", 15: "Snippet", 16: "Color",
  17: "File", 18: "Reference", 19: "Folder", 20: "EnumMember", 21: "Constant", 22: "Struct", 23: "Event", 24: "Operator", 25: "TypeParameter",
};

/** A server may answer a location request with one location, a list, or links. */
export function locationsOf(result: unknown): { uri: string; range: LspRange }[] {
  const list = Array.isArray(result) ? result : result ? [result] : [];
  return list
    .map((r: any) => (r.targetUri ? { uri: r.targetUri as string, range: (r.targetSelectionRange ?? r.targetRange) as LspRange } : { uri: r.uri as string, range: r.range as LspRange }))
    .filter((l) => typeof l.uri === "string" && l.range);
}
