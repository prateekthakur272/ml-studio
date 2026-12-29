// Connects the language client to Monaco's providers. This is glue over two libraries; the logic it
// relies on (conversions, the client) is tested separately. It cannot run without a real browser.
import type * as MonacoNs from "monaco-editor";
import { COMPLETION_KIND, locationsOf, markdownOf, toLspPosition, toMonacoRange, type LspRange } from "./convert";
import type { LanguageClient } from "./languageClient";

type Monaco = typeof MonacoNs;

export type BridgeHost = {
  /** The project path of an open model, or null. */
  pathOf: (model: MonacoNs.editor.ITextModel) => string | null;
  /** The model of an open file, to apply edits to. */
  modelOf: (path: string) => MonacoNs.editor.ITextModel | null;
  /** Shows a file (opening a tab) and puts the cursor there. */
  open: (path: string, line: number, column: number) => void;
};

/** Registers the providers once; they use whichever client is current. Returns a function that removes them. */
export function registerPythonProviders(monaco: Monaco, current: () => LanguageClient | null, host: BridgeHost): () => void {
  const live = <T>(model: MonacoNs.editor.ITextModel, use: (client: LanguageClient, path: string) => Promise<T | null>) => {
    const client = current();
    const path = host.pathOf(model);
    return client && path !== null ? use(client, path).catch(() => null) : Promise.resolve(null);
  };
  const lang = "python";
  const disposables: MonacoNs.IDisposable[] = [];

  disposables.push(
    monaco.languages.registerHoverProvider(lang, {
      provideHover: (model, position) =>
        live(model, async (c, path) => {
          const result = await c.hover(path, toLspPosition(position.lineNumber, position.column));
          const value = markdownOf(result?.contents as never);
          return value ? { contents: [{ value }], range: result?.range ? toMonacoRange(result.range as LspRange) : undefined } : null;
        }),
    }),
  );

  disposables.push(
    monaco.languages.registerCompletionItemProvider(lang, {
      triggerCharacters: [".", "[", '"', "'"],
      provideCompletionItems: (model, position, context) =>
        live(model, async (c, path) => {
          const answer = (await c.completion(path, toLspPosition(position.lineNumber, position.column), context.triggerCharacter)) as
            | { items?: any[]; isIncomplete?: boolean }
            | any[]
            | null;
          const items = Array.isArray(answer) ? answer : (answer?.items ?? []);
          const word = model.getWordUntilPosition(position);
          const fallback = { startLineNumber: position.lineNumber, endLineNumber: position.lineNumber, startColumn: word.startColumn, endColumn: word.endColumn };
          return {
            suggestions: items.map((item) => {
              const edit = item.textEdit?.range ? toMonacoRange(item.textEdit.range) : fallback;
              return {
                label: item.label,
                kind: monaco.languages.CompletionItemKind[(COMPLETION_KIND[item.kind] ?? "Text") as keyof typeof monaco.languages.CompletionItemKind],
                detail: item.detail ?? item.labelDetails?.description,
                documentation: item.documentation ? { value: markdownOf(item.documentation) } : undefined,
                insertText: item.textEdit?.newText ?? item.insertText ?? item.label,
                filterText: item.filterText,
                sortText: item.sortText,
                range: edit,
              };
            }),
            incomplete: !Array.isArray(answer) && !!answer?.isIncomplete,
          };
        }),
    }),
  );

  const toLocations = (client: LanguageClient, result: unknown) =>
    locationsOf(result).flatMap((l) => {
      const path = client.pathOf(l.uri);
      // A file outside the project (the standard library, a package) has no tab to open here.
      return path === null ? [] : [{ path, range: toMonacoRange(l.range) }];
    });

  disposables.push(
    monaco.languages.registerDefinitionProvider(lang, {
      provideDefinition: (model, position) =>
        live(model, async (c, path) => {
          const places = toLocations(c, await c.definition(path, toLspPosition(position.lineNumber, position.column)));
          return places.map((p) => ({ uri: host.modelOf(p.path)?.uri ?? monaco.Uri.parse(`file:///${encodeURI(p.path)}`), range: p.range }));
        }),
    }),
    monaco.languages.registerReferenceProvider(lang, {
      provideReferences: (model, position) =>
        live(model, async (c, path) => {
          const places = toLocations(c, await c.references(path, toLspPosition(position.lineNumber, position.column)));
          return places.map((p) => ({ uri: host.modelOf(p.path)?.uri ?? monaco.Uri.parse(`file:///${encodeURI(p.path)}`), range: p.range }));
        }),
    }),
  );

  disposables.push(
    monaco.languages.registerSignatureHelpProvider(lang, {
      signatureHelpTriggerCharacters: ["(", ","],
      signatureHelpRetriggerCharacters: [")"],
      provideSignatureHelp: (model, position) =>
        live(model, async (c, path) => {
          const help = (await c.signatureHelp(path, toLspPosition(position.lineNumber, position.column))) as any;
          if (!help?.signatures?.length) return null;
          return {
            value: {
              activeSignature: help.activeSignature ?? 0,
              activeParameter: help.activeParameter ?? 0,
              signatures: help.signatures.map((s: any) => ({
                label: s.label,
                documentation: s.documentation ? { value: markdownOf(s.documentation) } : undefined,
                parameters: (s.parameters ?? []).map((p: any) => ({ label: p.label, documentation: p.documentation ? { value: markdownOf(p.documentation) } : undefined })),
              })),
            },
            dispose: () => {},
          };
        }),
    }),
  );

  disposables.push(
    monaco.languages.registerRenameProvider(lang, {
      resolveRenameLocation: async (model, position) => {
        const result = await live(model, (c, path) => c.prepareRename(path, toLspPosition(position.lineNumber, position.column)));
        const range = (result as { range?: LspRange } | null)?.range ?? (result as LspRange | null);
        if (!range || !("start" in range)) {
          const word = model.getWordAtPosition(position);
          return {
            range: { startLineNumber: position.lineNumber, endLineNumber: position.lineNumber, startColumn: word?.startColumn ?? position.column, endColumn: word?.endColumn ?? position.column + 1 },
            text: "",
            rejectReason: "This cannot be renamed.",
          };
        }
        return { range: toMonacoRange(range), text: model.getValueInRange(toMonacoRange(range)) };
      },
      provideRenameEdits: async (model, position, newName) => {
        const client = current();
        const path = host.pathOf(model);
        if (!client || path === null) return { edits: [], rejectReason: "The language server is not ready." };
        const edit = (await client.rename(path, toLspPosition(position.lineNumber, position.column), newName)) as { changes?: Record<string, any[]>; documentChanges?: any[] } | null;
        const byUri: Record<string, any[]> = { ...(edit?.changes ?? {}) };
        for (const change of edit?.documentChanges ?? []) if (change.textDocument && change.edits) byUri[change.textDocument.uri] = [...(byUri[change.textDocument.uri] ?? []), ...change.edits];
        const edits: MonacoNs.languages.IWorkspaceTextEdit[] = [];
        const closed: string[] = [];
        for (const [uri, list] of Object.entries(byUri)) {
          const target = client.pathOf(uri);
          if (target === null) continue; // outside the project: never touched
          const open = host.modelOf(target);
          if (!open) {
            closed.push(target);
            continue;
          }
          for (const e of list) edits.push({ resource: open.uri, versionId: undefined, textEdit: { range: toMonacoRange(e.range), text: e.newText } });
        }
        // Edits to files that are not open would be lost: refuse and say which, instead of renaming halfway.
        if (closed.length) return { edits: [], rejectReason: `Open these files first so the rename can change them too: ${closed.join(", ")}` };
        return { edits };
      },
    }),
  );

  // "Go to definition" in another file of the project opens its tab.
  disposables.push(
    monaco.editor.registerEditorOpener({
      openCodeEditor: (_source, resource, selection) => {
        const path = decodeURIComponent(resource.path.replace(/^\//, ""));
        const line = selection && "startLineNumber" in selection ? selection.startLineNumber : selection && "lineNumber" in selection ? selection.lineNumber : 1;
        const column = selection && "startColumn" in selection ? selection.startColumn : selection && "column" in selection ? selection.column : 1;
        host.open(path, line, column);
        return true;
      },
    }),
  );

  return () => disposables.forEach((d) => d.dispose());
}
