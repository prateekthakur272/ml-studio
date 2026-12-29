import type { ServerEvent } from "@mlstudio/shared-types";
import { beforeEach, vi } from "vitest";
import { LanguageClient, type LspApi } from "./languageClient";

let sent: any[];
let push: (e: ServerEvent) => void;
let api: LspApi;
let startError: unknown;
let client: LanguageClient;

/** A server that answers `initialize` and lets a test say anything else. */
const reply = (id: number, result: unknown) => push({ kind: "message", json: JSON.stringify({ jsonrpc: "2.0", id, result }) });
const tell = (method: string, params: unknown) => push({ kind: "message", json: JSON.stringify({ jsonrpc: "2.0", method, params }) });
const flush = () => new Promise((r) => setTimeout(r, 0));

beforeEach(() => {
  sent = [];
  startError = null;
  api = {
    start: async (onEvent) => {
      if (startError) throw startError;
      push = onEvent;
      return { python: "/p/.venv/bin/python", root: "/p" };
    },
    send: async (json) => void sent.push(JSON.parse(json)),
    stop: vi.fn(async () => {}),
  };
  client = new LanguageClient(api);
});

async function ready() {
  const started = client.start();
  await flush();
  reply(sent[0].id, { capabilities: {} });
  await started;
}

it("does the handshake in order: initialize, then initialized, then ready", async () => {
  const states: string[] = [];
  client.onState((s) => states.push(s));
  const started = client.start();
  await flush();
  expect(sent[0]).toMatchObject({ method: "initialize", params: { rootUri: "file:///p", processId: null } });
  expect(sent).toHaveLength(1);
  reply(sent[0].id, { capabilities: {} });
  await started;
  expect(sent[1]).toMatchObject({ method: "initialized" });
  expect(states).toEqual(["starting", "ready"]);
});

it("tells the server about files opened before it was ready, with their latest text", async () => {
  const started = client.start();
  await client.open("a.py", "x = 1");
  await client.change("a.py", "x = 2");
  await flush();
  reply(sent[0].id, { capabilities: {} });
  await started;
  const open = sent.find((m) => m.method === "textDocument/didOpen");
  expect(open.params.textDocument).toEqual({ uri: "file:///p/a.py", languageId: "python", version: 1, text: "x = 2" });
});

it("sends whole-text changes with rising versions, and a close", async () => {
  await ready();
  await client.open("a.py", "x");
  await client.open("a.py", "x"); // asking twice opens once
  await client.change("a.py", "xy");
  await client.change("a.py", "xyz");
  await client.close("a.py");
  const methods = sent.slice(2).map((m) => [m.method, m.params.textDocument.version]);
  expect(methods).toEqual([["textDocument/didOpen", 1], ["textDocument/didChange", 2], ["textDocument/didChange", 3], ["textDocument/didClose", undefined]]);
  expect(sent[4].params.contentChanges).toEqual([{ text: "xyz" }]);
  await client.change("a.py", "ignored after close");
  expect(sent).toHaveLength(6);
});

it("answers the server's request for settings with this project's Python", async () => {
  await ready();
  push({ kind: "message", json: JSON.stringify({ jsonrpc: "2.0", id: 50, method: "workspace/configuration", params: { items: [{ section: "python" }, { section: "basedpyright.analysis" }] } }) });
  await flush();
  expect(sent.find((m) => m.id === 50).result).toEqual([{ pythonPath: "/p/.venv/bin/python" }, {}]);
});

it("passes the server's diagnostics on, as project paths, and ignores other files", async () => {
  await ready();
  const seen: [string, number][] = [];
  client.onDiagnostics = (path, d) => seen.push([path, d.length]);
  tell("textDocument/publishDiagnostics", { uri: "file:///p/src/a.py", diagnostics: [{ range: { start: { line: 0, character: 0 }, end: { line: 0, character: 1 } }, message: "m" }] });
  tell("textDocument/publishDiagnostics", { uri: "file:///elsewhere/site-packages/x.py", diagnostics: [{}] });
  expect(seen).toEqual([["src/a.py", 1]]);
  await client.open("src/a.py", "x");
  await client.close("src/a.py");
  expect(seen.at(-1)).toEqual(["src/a.py", 0]); // closing clears its problems
});

it("asks the server for hover and definition with the file's URI and a 0-based position", async () => {
  await ready();
  const hovering = client.hover("m.py", { line: 5, character: 7 });
  await flush();
  const request = sent.at(-1);
  expect(request).toMatchObject({ method: "textDocument/hover", params: { textDocument: { uri: "file:///p/m.py" }, position: { line: 5, character: 7 } } });
  reply(request.id, { contents: { kind: "markdown", value: "area" } });
  expect(await hovering).toEqual({ contents: { kind: "markdown", value: "area" } });
});

it("answers nothing, quietly, while the server is not ready", async () => {
  expect(await client.hover("m.py", { line: 0, character: 0 })).toBeNull();
  expect(await client.completion("m.py", { line: 0, character: 0 })).toBeNull();
});

it("reports a server that could not start, with the reason", async () => {
  startError = { code: "TOOL_MISSING", message: "The language server is not installed in this project's Python." };
  await client.start();
  expect(client.state).toBe("failed");
  expect(client.failure).toBe("The language server is not installed in this project's Python.");
});

it("notices the server ending: waiting requests fail and the state says stopped", async () => {
  await ready();
  const pending = client.hover("m.py", { line: 0, character: 0 });
  await flush();
  push({ kind: "ended", code: 1 });
  await expect(pending).rejects.toThrow(/stopped/);
  expect(client.state).toBe("stopped");
});

it("shuts down politely and stops the process", async () => {
  await ready();
  const done = client.dispose();
  await flush();
  const shutdown = sent.find((m) => m.method === "shutdown");
  reply(shutdown.id, null);
  await done;
  expect(sent.at(-1)).toMatchObject({ method: "exit" });
  expect(api.stop).toHaveBeenCalled();
  expect(client.state).toBe("stopped");
});
