import type { Diagnostic } from "@mlstudio/shared-types";
import { useEffect, useMemo, useRef } from "react";
import { languageOf } from "../../lib/paths";
import { toMarker, type LspDiagnostic } from "../lsp/convert";
import type { LanguageClient } from "../lsp/languageClient";
import { registerPythonProviders } from "../lsp/monacoBridge";
import { diffLines } from "./lineDiff";
import { setupMonaco } from "./monacoSetup";

type Props = {
  /** The active file, or null for an empty editor. */
  path: string | null;
  text: string;
  /** Every open file: a model is kept for each, and dropped when its tab closes. */
  openPaths: string[];
  dark: boolean;
  fontSize: number;
  /** Ruff's findings for the active file. */
  diagnostics: Diagnostic[];
  /** The language server for Python files, when it is running. */
  lsp: LanguageClient | null;
  /** The active file as of the last commit (null when it is new or not in Git): for the change bars. */
  headText: string | null;
  /** Breakpoint lines of the active file, and the line the debugger stopped on. */
  breakpoints: number[];
  debugLine: number | null;
  /** Move to this position in the active file (from a search result). `nonce` makes the same place revealable twice. */
  reveal: { path: string; line: number; column: number; nonce: number } | null;
  onChange: (path: string, text: string) => void;
  onSave: (path: string) => void;
  onFormat: (path: string) => void;
  onToggleBreakpoint: (path: string, line: number) => void;
  onOpenFile: (path: string, line: number, column: number) => void;
};

type Monaco = ReturnType<typeof setupMonaco>;
type Editor = ReturnType<Monaco["editor"]["create"]>;
type Model = ReturnType<Monaco["editor"]["createModel"]>;

/**
 * One editor, one model per open file (so undo history and scroll position survive switching tabs).
 * The document store owns the text; this component mirrors it and reports edits.
 */
export default function MonacoEditor(props: Props) {
  const { path, text, openPaths, dark, fontSize, diagnostics, lsp, headText, breakpoints, debugLine, reveal } = props;
  const host = useRef<HTMLDivElement>(null);
  const editor = useRef<Editor | null>(null);
  const models = useRef(new Map<string, Model>());
  const pathsByUri = useRef(new Map<string, string>());
  const views = useRef(new Map<string, unknown>());
  const current = useRef<string | null>(null);
  const lastApplied = useRef(new Map<string, string>());
  const handlers = useRef(props);
  handlers.current = props;
  const lspRef = useRef<LanguageClient | null>(null);
  lspRef.current = lsp;
  const decorations = useRef<{ bp?: ReturnType<Editor["createDecorationsCollection"]>; line?: ReturnType<Editor["createDecorationsCollection"]>; diff?: ReturnType<Editor["createDecorationsCollection"]> }>({});

  useEffect(() => {
    const monaco = setupMonaco();
    const instance = monaco.editor.create(host.current!, {
      model: null,
      automaticLayout: true,
      fontSize,
      glyphMargin: true,
      minimap: { enabled: false },
      scrollBeyondLastLine: false,
      multiCursorModifier: "alt",
      renderWhitespace: "selection",
      tabSize: 4,
      theme: dark ? "vs-dark" : "vs",
    });
    editor.current = instance;
    instance.addAction({
      id: "mlstudio.save",
      label: "Save",
      keybindings: [monaco.KeyMod.CtrlCmd | monaco.KeyCode.KeyS],
      run: () => {
        if (current.current) handlers.current.onSave(current.current);
      },
    });
    instance.addAction({
      id: "mlstudio.format",
      label: "Format document (Ruff)",
      keybindings: [monaco.KeyMod.Shift | monaco.KeyMod.Alt | monaco.KeyCode.KeyF],
      contextMenuGroupId: "1_modification",
      run: () => {
        if (current.current) handlers.current.onFormat(current.current);
      },
    });
    instance.addAction({
      id: "mlstudio.breakpoint",
      label: "Toggle breakpoint",
      keybindings: [monaco.KeyCode.F9],
      contextMenuGroupId: "navigation",
      run: (ed) => {
        const line = ed.getPosition()?.lineNumber;
        if (current.current && line) handlers.current.onToggleBreakpoint(current.current, line);
      },
    });
    // Clicking the margin beside a line sets or removes a breakpoint there.
    instance.onMouseDown((e) => {
      if (e.target.type === monaco.editor.MouseTargetType.GUTTER_GLYPH_MARGIN && e.target.position && current.current) {
        handlers.current.onToggleBreakpoint(current.current, e.target.position.lineNumber);
      }
    });
    const unregister = registerPythonProviders(monaco, () => lspRef.current, {
      pathOf: (model) => pathsByUri.current.get(model.uri.toString()) ?? null,
      modelOf: (p) => models.current.get(p) ?? null,
      open: (p, line, column) => handlers.current.onOpenFile(p, line, column),
    });
    const modelMap = models.current;
    return () => {
      unregister();
      instance.dispose();
      modelMap.forEach((m) => m.dispose());
      modelMap.clear();
    };
    // The editor is created once; props below are applied by their own effects.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // A model for every open file; closed tabs' models are dropped and the language server told.
  useEffect(() => {
    const monaco = setupMonaco();
    for (const [p, model] of models.current) {
      if (!openPaths.includes(p) && p !== path) {
        void lspRef.current?.close(p);
        pathsByUri.current.delete(model.uri.toString());
        model.dispose();
        models.current.delete(p);
        views.current.delete(p);
        lastApplied.current.delete(p);
      }
    }
    void monaco;
  }, [openPaths, path]);

  // Switching tabs: keep the old file's view (scroll, cursor), show the new one's model.
  useEffect(() => {
    const instance = editor.current;
    if (!instance) return;
    const monaco = setupMonaco();
    if (current.current) views.current.set(current.current, instance.saveViewState());
    current.current = path;
    if (path === null) {
      instance.setModel(null);
      return;
    }
    let model = models.current.get(path);
    if (!model) {
      model = monaco.editor.createModel(text, languageOf(path), monaco.Uri.parse(`file:///${encodeURI(path)}`));
      pathsByUri.current.set(model.uri.toString(), path);
      const made = model;
      model.onDidChangeContent(() => {
        const value = made.getValue();
        // Edits made by us when applying the store's text are not reported back.
        if (value !== lastApplied.current.get(path)) {
          handlers.current.onChange(path, value);
          void lspRef.current?.change(path, value);
        }
      });
      models.current.set(path, model);
      lastApplied.current.set(path, text);
      if (languageOf(path) === "python") void lspRef.current?.open(path, text);
    }
    instance.setModel(model);
    const saved = views.current.get(path) as Parameters<Editor["restoreViewState"]>[0];
    if (saved) instance.restoreViewState(saved);
    instance.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [path]);

  // The server arrives after the first files were opened: tell it about the Python ones.
  useEffect(() => {
    if (!lsp) return;
    for (const [p, model] of models.current) if (languageOf(p) === "python") void lsp.open(p, model.getValue());
    lsp.onDiagnostics = (p, found: LspDiagnostic[]) => {
      const model = models.current.get(p);
      if (model) setupMonaco().editor.setModelMarkers(model, "pyright", found.map(toMarker));
    };
    return () => {
      lsp.onDiagnostics = () => {};
    };
  }, [lsp]);

  // The store's text changed from outside the editor (a reload, a format): show it.
  useEffect(() => {
    if (path === null) return;
    const model = models.current.get(path);
    if (model && model.getValue() !== text) {
      lastApplied.current.set(path, text);
      model.pushEditOperations([], [{ range: model.getFullModelRange(), text }], () => null);
      lastApplied.current.delete(path);
      void lspRef.current?.change(path, text);
    }
  }, [path, text]);

  useEffect(() => {
    setupMonaco().editor.setTheme(dark ? "vs-dark" : "vs");
  }, [dark]);

  useEffect(() => {
    editor.current?.updateOptions({ fontSize });
  }, [fontSize]);

  // Ruff's findings as underlines and entries in the problems list.
  useEffect(() => {
    const monaco = setupMonaco();
    if (path === null) return;
    const model = models.current.get(path);
    if (!model) return;
    monaco.editor.setModelMarkers(
      model,
      "ruff",
      diagnostics.map((d) => ({
        severity: d.severity === "error" ? monaco.MarkerSeverity.Error : monaco.MarkerSeverity.Warning,
        message: d.code ? `${d.message} (${d.code})` : d.message,
        startLineNumber: d.line,
        startColumn: d.column,
        endLineNumber: d.endLine,
        endColumn: Math.max(d.endColumn, d.column + 1),
        source: "Ruff",
      })),
    );
  }, [path, diagnostics, text]);

  // Margin: breakpoints, the line the debugger is on, and what changed since the last commit.
  const changes = useMemo(() => (headText === null ? null : diffLines(headText, text)), [headText, text]);
  useEffect(() => {
    const instance = editor.current;
    if (!instance) return;
    const monaco = setupMonaco();
    const Range = monaco.Range;
    const d = decorations.current;
    d.bp ??= instance.createDecorationsCollection();
    d.line ??= instance.createDecorationsCollection();
    d.diff ??= instance.createDecorationsCollection();
    d.bp.set(breakpoints.map((l) => ({ range: new Range(l, 1, l, 1), options: { glyphMarginClassName: "ml-breakpoint", glyphMarginHoverMessage: { value: "Breakpoint" } } })));
    d.line.set(debugLine ? [{ range: new Range(debugLine, 1, debugLine, 1), options: { isWholeLine: true, className: "ml-debug-line", glyphMarginClassName: "ml-debug-arrow" } }] : []);
    const bar = (lines: number[], cls: string) => lines.map((l) => ({ range: new Range(l, 1, l, 1), options: { isWholeLine: true, linesDecorationsClassName: cls } }));
    d.diff.set(changes ? [...bar(changes.added, "ml-diff-added"), ...bar(changes.modified, "ml-diff-modified"), ...bar(changes.deleted.map((l) => Math.max(1, l)), "ml-diff-deleted")] : []);
  }, [breakpoints, debugLine, changes, path]);

  useEffect(() => {
    const instance = editor.current;
    if (!instance || !reveal || reveal.path !== path) return;
    const position = { lineNumber: reveal.line, column: reveal.column };
    instance.setPosition(position);
    instance.revealPositionInCenter(position);
    instance.focus();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [reveal?.nonce, path]);

  return <div ref={host} className="h-full w-full" data-testid="monaco-host" />;
}
