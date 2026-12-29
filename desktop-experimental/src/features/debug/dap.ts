/** A Debug Adapter Protocol client over a text transport (the host frames and unframes the messages). */

export type DapTransport = { send: (json: string) => Promise<void> };

type Waiting = { resolve: (body: unknown) => void; reject: (error: Error) => void; timer: ReturnType<typeof setTimeout>; command: string };

export class DapError extends Error {}

export class DapClient {
  private seq = 1;
  private waiting = new Map<number, Waiting>();
  private listeners = new Map<string, Set<(body: any) => void>>();
  private closed = false;

  constructor(private transport: DapTransport, private timeoutMs = 30_000) {}

  /** Starts a request and returns its answer's body. Failure answers carry the adapter's own message. */
  request<T = any>(command: string, args?: unknown): Promise<T> {
    return this.begin<T>(command, args).answer;
  }

  /** For requests whose answer must not block what comes next (attach waits for configurationDone). */
  begin<T = any>(command: string, args?: unknown): { answer: Promise<T> } {
    if (this.closed) return { answer: Promise.reject(new DapError("The debug session has ended.")) };
    const seq = this.seq++;
    const answer = new Promise<T>((resolve, reject) => {
      const timer = setTimeout(() => {
        this.waiting.delete(seq);
        reject(new DapError(`The debugger did not answer ${command}.`));
      }, this.timeoutMs);
      this.waiting.set(seq, { resolve: resolve as (b: unknown) => void, reject, timer, command });
      this.transport.send(JSON.stringify({ seq, type: "request", command, arguments: args })).catch((e) => {
        clearTimeout(timer);
        this.waiting.delete(seq);
        reject(new DapError(String(e?.message ?? e)));
      });
    });
    // A rejection nobody awaits yet must not be reported as unhandled.
    answer.catch(() => {});
    return { answer };
  }

  on(event: string, listener: (body: any) => void): () => void {
    if (!this.listeners.has(event)) this.listeners.set(event, new Set());
    this.listeners.get(event)!.add(listener);
    return () => this.listeners.get(event)?.delete(listener);
  }

  /** Resolves when the event next happens. */
  once(event: string, timeoutMs = this.timeoutMs): Promise<any> {
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        off();
        reject(new DapError(`The debugger did not report "${event}".`));
      }, timeoutMs);
      const off = this.on(event, (body) => {
        clearTimeout(timer);
        off();
        resolve(body);
      });
    });
  }

  receive(json: string) {
    let m: any;
    try {
      m = JSON.parse(json);
    } catch {
      return;
    }
    if (m.type === "response") {
      const w = this.waiting.get(m.request_seq);
      if (!w) return;
      this.waiting.delete(m.request_seq);
      clearTimeout(w.timer);
      if (m.success) w.resolve(m.body ?? {});
      else w.reject(new DapError(m.body?.error?.format ?? m.message ?? `${w.command} failed`));
    } else if (m.type === "event") {
      this.listeners.get(m.event)?.forEach((l) => l(m.body ?? {}));
      this.listeners.get("*")?.forEach((l) => l({ event: m.event, body: m.body ?? {} }));
    } else if (m.type === "request") {
      // The adapter asking us to do something (open a terminal): we cannot, and say so instead of leaving it waiting.
      void this.transport.send(
        JSON.stringify({ seq: this.seq++, type: "response", request_seq: m.seq, success: false, command: m.command, message: "not supported" }),
      );
    }
  }

  close() {
    this.closed = true;
    for (const [, w] of this.waiting) {
      clearTimeout(w.timer);
      w.reject(new DapError("The debug session has ended."));
    }
    this.waiting.clear();
  }
}
