import type { LspStarted, ServerEvent } from "@mlstudio/shared-types";
import { fromUri, toUri, type LspDiagnostic, type LspPosition } from "./convert";
import { JsonRpc, type Transport } from "./rpc";

/** What the client needs from the host: start the server, send it text, stop it. */
export type LspApi = {
  start: (onEvent: (e: ServerEvent) => void) => Promise<LspStarted>;
  send: (json: string) => Promise<void>;
  stop: () => Promise<void>;
};

export type LspState = "idle" | "starting" | "ready" | "stopped" | "failed";

const CAPABILITIES = {
  textDocument: {
    synchronization: { didSave: false, willSave: false },
    hover: { contentFormat: ["markdown", "plaintext"] },
    completion: { completionItem: { snippetSupport: false, documentationFormat: ["markdown", "plaintext"] } },
    signatureHelp: { signatureInformation: { documentationFormat: ["markdown", "plaintext"] } },
    definition: { linkSupport: true },
    references: {},
    rename: { prepareSupport: true },
    publishDiagnostics: { relatedInformation: false },
  },
  workspace: { configuration: true, workspaceFolders: false },
};

/**
 * One language server session for a project: the handshake, the files the server has been told about, and
 * the requests the editor makes. Positions here are the server's (0-based); the Monaco bridge converts.
 */
export class LanguageClient {
  state: LspState = "idle";
  failure: string | null = null;
  private rpc: JsonRpc | null = null;
  private root = "";
  private python = "";
  private versions = new Map<string, number>();
  /** Files opened before the server was ready, told to it once it is. */
  private waiting = new Map<string, string>();
  private stateListeners = new Set<(s: LspState) => void>();
  onDiagnostics: (path: string, diagnostics: LspDiagnostic[]) => void = () => {};

  constructor(private api: LspApi) {}

  onState(listener: (s: LspState) => void) {
    this.stateListeners.add(listener);
    return () => this.stateListeners.delete(listener);
  }

  private set(state: LspState, failure: string | null = null) {
    this.state = state;
    this.failure = failure;
    this.stateListeners.forEach((l) => l(state));
  }

  async start(): Promise<void> {
    if (this.state !== "idle") return;
    this.set("starting");
    const transport: Transport = { send: (json) => this.api.send(json) };
    const rpc = new JsonRpc(transport, 60_000);
    this.rpc = rpc;
    rpc.onRequest("workspace/configuration", (params) =>
      ((params as { items?: { section?: string }[] }).items ?? []).map((item) => (item.section === "python" ? { pythonPath: this.python } : {})),
    );
    rpc.onNotification("textDocument/publishDiagnostics", (p) => {
      const { uri, diagnostics } = p as { uri: string; diagnostics: LspDiagnostic[] };
      const path = fromUri(this.root, uri);
      if (path !== null) this.onDiagnostics(path, diagnostics);
    });
    try {
      const started = await this.api.start((event) => {
        if (event.kind === "message") rpc.receive(event.json);
        else if (event.kind === "ended") {
          rpc.close("The language server stopped.");
          if (this.state !== "failed") this.set("stopped");
        }
      });
      this.root = started.root;
      this.python = started.python;
      await rpc.request("initialize", {
        processId: null,
        clientInfo: { name: "ML Studio" },
        rootUri: toUri(this.root, "").replace(/\/$/, ""),
        workspaceFolders: null,
        capabilities: CAPABILITIES,
      });
      await rpc.notify("initialized", {});
      this.set("ready");
      for (const [path, text] of this.waiting) await this.sendOpen(path, text);
      this.waiting.clear();
    } catch (e) {
      this.rpc?.close();
      this.set("failed", String((e as { message?: string })?.message ?? e));
    }
  }

  private async sendOpen(path: string, text: string) {
    this.versions.set(path, 1);
    await this.rpc?.notify("textDocument/didOpen", { textDocument: { uri: toUri(this.root, path), languageId: "python", version: 1, text } });
  }

  async open(path: string, text: string) {
    if (this.versions.has(path) || this.waiting.has(path)) return;
    if (this.state === "ready") await this.sendOpen(path, text);
    else if (this.state === "starting") this.waiting.set(path, text);
  }

  /** Sends the whole new text (a change without a range replaces the document). */
  async change(path: string, text: string) {
    if (this.waiting.has(path)) {
      this.waiting.set(path, text);
      return;
    }
    const version = (this.versions.get(path) ?? 0) + 1;
    if (this.state !== "ready" || !this.versions.has(path)) return;
    this.versions.set(path, version);
    await this.rpc?.notify("textDocument/didChange", { textDocument: { uri: toUri(this.root, path), version }, contentChanges: [{ text }] });
  }

  async close(path: string) {
    this.waiting.delete(path);
    if (!this.versions.delete(path)) return;
    this.onDiagnostics(path, []);
    await this.rpc?.notify("textDocument/didClose", { textDocument: { uri: toUri(this.root, path) } });
  }

  private ask<T>(method: string, path: string, extra: object = {}, position?: LspPosition): Promise<T | null> {
    if (this.state !== "ready" || !this.rpc) return Promise.resolve(null);
    return this.rpc.request<T>(method, { textDocument: { uri: toUri(this.root, path) }, ...(position ? { position } : {}), ...extra }, 15_000);
  }

  hover = (path: string, p: LspPosition) => this.ask<{ contents: unknown; range?: unknown }>("textDocument/hover", path, {}, p);
  completion = (path: string, p: LspPosition, triggerCharacter?: string) =>
    this.ask<unknown>("textDocument/completion", path, { context: triggerCharacter ? { triggerKind: 2, triggerCharacter } : { triggerKind: 1 } }, p);
  definition = (path: string, p: LspPosition) => this.ask<unknown>("textDocument/definition", path, {}, p);
  references = (path: string, p: LspPosition) => this.ask<unknown>("textDocument/references", path, { context: { includeDeclaration: true } }, p);
  signatureHelp = (path: string, p: LspPosition) => this.ask<unknown>("textDocument/signatureHelp", path, {}, p);
  prepareRename = (path: string, p: LspPosition) => this.ask<unknown>("textDocument/prepareRename", path, {}, p);
  rename = (path: string, p: LspPosition, newName: string) => this.ask<unknown>("textDocument/rename", path, { newName }, p);

  /** The path of a file URI of this project, as the server reports locations. */
  pathOf(uri: string) {
    return fromUri(this.root, uri);
  }

  async dispose() {
    if (this.state === "ready") {
      // Politely, then not: the host ends the process anyway.
      await this.rpc?.request("shutdown", undefined, 2000).catch(() => {});
      await this.rpc?.notify("exit");
    }
    this.rpc?.close();
    await this.api.stop().catch(() => {});
    this.set("stopped");
  }
}
