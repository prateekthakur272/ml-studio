/** JSON-RPC 2.0 over a text transport (the host frames and unframes the messages). */

export type Transport = { send: (json: string) => Promise<void> };

type Pending = { resolve: (value: unknown) => void; reject: (error: RpcError) => void; timer: ReturnType<typeof setTimeout> };

export class RpcError extends Error {
  constructor(message: string, readonly code: number = -32603, readonly data?: unknown) {
    super(message);
  }
}

export type ServerRequestHandler = (params: unknown) => unknown | Promise<unknown>;

export class JsonRpc {
  private next = 1;
  private pending = new Map<number, Pending>();
  private handlers = new Map<string, ServerRequestHandler>();
  private listeners = new Map<string, (params: unknown) => void>();
  private closed = false;

  constructor(private transport: Transport, private timeoutMs = 30_000) {}

  /** Answers requests the server makes of us (it asks for settings, registers capabilities). */
  onRequest(method: string, handler: ServerRequestHandler) {
    this.handlers.set(method, handler);
  }

  onNotification(method: string, listener: (params: unknown) => void) {
    this.listeners.set(method, listener);
  }

  request<T = unknown>(method: string, params?: unknown, timeoutMs = this.timeoutMs): Promise<T> {
    if (this.closed) return Promise.reject(new RpcError("The language server is not running.", -32000));
    const id = this.next++;
    return new Promise<T>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new RpcError(`${method} did not answer in ${Math.round(timeoutMs / 1000)} s.`, -32001));
      }, timeoutMs);
      this.pending.set(id, { resolve: resolve as (v: unknown) => void, reject, timer });
      this.transport.send(JSON.stringify({ jsonrpc: "2.0", id, method, params })).catch((e) => {
        clearTimeout(timer);
        this.pending.delete(id);
        reject(new RpcError(String(e?.message ?? e), -32000));
      });
    });
  }

  notify(method: string, params?: unknown): Promise<void> {
    if (this.closed) return Promise.resolve();
    return this.transport.send(JSON.stringify({ jsonrpc: "2.0", method, params })).catch(() => {});
  }

  /** A message from the server. Malformed ones are ignored: one bad message must not end the session. */
  receive(json: string) {
    let message: { id?: number | string; method?: string; params?: unknown; result?: unknown; error?: { code: number; message: string; data?: unknown } };
    try {
      message = JSON.parse(json);
    } catch {
      return;
    }
    if (message.method !== undefined) {
      if (message.id !== undefined) void this.answer(message.id, message.method, message.params);
      else this.listeners.get(message.method)?.(message.params);
      return;
    }
    if (typeof message.id !== "number") return;
    const waiting = this.pending.get(message.id);
    if (!waiting) return;
    this.pending.delete(message.id);
    clearTimeout(waiting.timer);
    if (message.error) waiting.reject(new RpcError(message.error.message, message.error.code, message.error.data));
    else waiting.resolve(message.result ?? null);
  }

  private async answer(id: number | string, method: string, params: unknown) {
    const handler = this.handlers.get(method);
    try {
      // A request nobody handles is answered with "nothing" rather than left hanging: the server waits for it.
      const result = handler ? await handler(params) : null;
      await this.transport.send(JSON.stringify({ jsonrpc: "2.0", id, result: result ?? null }));
    } catch (e) {
      await this.transport
        .send(JSON.stringify({ jsonrpc: "2.0", id, error: { code: -32603, message: String((e as Error)?.message ?? e) } }))
        .catch(() => {});
    }
  }

  /** The connection is gone: every waiting request fails at once. */
  close(reason = "The language server stopped.") {
    this.closed = true;
    for (const [, p] of this.pending) {
      clearTimeout(p.timer);
      p.reject(new RpcError(reason, -32000));
    }
    this.pending.clear();
  }

  get isClosed() {
    return this.closed;
  }
}
