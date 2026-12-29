import { afterEach, beforeEach, vi } from "vitest";
import { JsonRpc, RpcError } from "./rpc";

let sent: any[];
let rpc: JsonRpc;
beforeEach(() => {
  vi.useFakeTimers();
  sent = [];
  rpc = new JsonRpc({ send: async (j) => void sent.push(JSON.parse(j)) }, 1000);
});
afterEach(() => vi.useRealTimers());

it("matches answers to requests by id, in any order", async () => {
  const a = rpc.request("a");
  const b = rpc.request("b", { x: 1 });
  expect(sent.map((m) => [m.id, m.method])).toEqual([[1, "a"], [2, "b"]]);
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", id: 2, result: "B" }));
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", id: 1, result: "A" }));
  expect(await a).toBe("A");
  expect(await b).toBe("B");
});

it("turns an error answer into a rejection that keeps the server's words", async () => {
  const p = rpc.request("x");
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", id: 1, error: { code: -32601, message: "no such method" } }));
  await expect(p).rejects.toMatchObject({ message: "no such method", code: -32601 });
});

it("gives up on a request the server never answers", async () => {
  const p = rpc.request("slow");
  const outcome = expect(p).rejects.toThrow(/did not answer/);
  await vi.advanceTimersByTimeAsync(1100);
  await outcome;
});

it("fails every waiting request when the connection is gone, and refuses new ones", async () => {
  const p = rpc.request("x");
  const outcome = expect(p).rejects.toBeInstanceOf(RpcError);
  rpc.close("gone");
  await outcome;
  await expect(rpc.request("y")).rejects.toThrow();
  expect(rpc.isClosed).toBe(true);
});

it("answers requests from the server, and with nothing for the ones it does not know", async () => {
  rpc.onRequest("workspace/configuration", (p) => (p as { items: unknown[] }).items.map(() => ({ python: "p" })));
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", id: 7, method: "workspace/configuration", params: { items: [1, 2] } }));
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", id: 8, method: "client/registerCapability", params: {} }));
  await vi.advanceTimersByTimeAsync(0);
  expect(sent).toContainEqual({ jsonrpc: "2.0", id: 7, result: [{ python: "p" }, { python: "p" }] });
  expect(sent).toContainEqual({ jsonrpc: "2.0", id: 8, result: null });
});

it("reports a handler that throws as an error answer", async () => {
  rpc.onRequest("boom", () => {
    throw new Error("bad");
  });
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", id: 3, method: "boom" }));
  await vi.advanceTimersByTimeAsync(0);
  expect(sent[0].error.message).toBe("bad");
});

it("delivers notifications and ignores garbage and unknown answers", () => {
  const seen: unknown[] = [];
  rpc.onNotification("textDocument/publishDiagnostics", (p) => seen.push(p));
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", method: "textDocument/publishDiagnostics", params: { uri: "u" } }));
  rpc.receive("not json");
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", id: 99, result: 1 }));
  rpc.receive(JSON.stringify({ jsonrpc: "2.0", method: "unknown/notification" }));
  expect(seen).toEqual([{ uri: "u" }]);
});

it("fails a request whose message could not be sent", async () => {
  const broken = new JsonRpc({ send: async () => Promise.reject(new Error("link closed")) });
  await expect(broken.request("x")).rejects.toThrow("link closed");
});
