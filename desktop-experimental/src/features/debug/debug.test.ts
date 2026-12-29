import type { ServerEvent } from "@mlstudio/shared-types";
import { beforeEach, vi } from "vitest";
import { createBreakpoints } from "./breakpoints";
import { DapClient } from "./dap";
import { createDebugSession, type DebugDeps, type DebugSession } from "./session";

// -- the client ---------------------------------------------------------------------------------------

describe("DapClient", () => {
  let sent: any[];
  let client: DapClient;
  beforeEach(() => {
    vi.useFakeTimers();
    sent = [];
    client = new DapClient({ send: async (j) => void sent.push(JSON.parse(j)) }, 1000);
  });
  afterEach(() => vi.useRealTimers());
  const respond = (request_seq: number, success: boolean, extra: object) => client.receive(JSON.stringify({ type: "response", request_seq, success, ...extra }));

  it("numbers requests and matches answers", async () => {
    const a = client.request("threads");
    expect(sent[0]).toMatchObject({ seq: 1, type: "request", command: "threads" });
    respond(1, true, { body: { threads: [] } });
    expect(await a).toEqual({ threads: [] });
  });

  it("keeps the adapter's own words when a request fails", async () => {
    const a = client.request("evaluate", { expression: "x" });
    respond(1, false, { message: "evaluation failed", body: { error: { format: "NameError: name 'x' is not defined" } } });
    await expect(a).rejects.toThrow("NameError: name 'x' is not defined");
  });

  it("delivers events, waits for one, and times out when it never comes", async () => {
    const seen: unknown[] = [];
    client.on("stopped", (b) => seen.push(b));
    const next = client.once("initialized");
    client.receive(JSON.stringify({ type: "event", event: "stopped", body: { reason: "breakpoint" } }));
    client.receive(JSON.stringify({ type: "event", event: "initialized" }));
    expect(seen).toEqual([{ reason: "breakpoint" }]);
    await expect(next).resolves.toEqual({});
    const never = client.once("never");
    const outcome = expect(never).rejects.toThrow(/did not report/);
    await vi.advanceTimersByTimeAsync(1100);
    await outcome;
  });

  it("refuses what the adapter asks of us instead of leaving it waiting", async () => {
    client.receive(JSON.stringify({ type: "request", seq: 9, command: "runInTerminal", arguments: {} }));
    await vi.advanceTimersByTimeAsync(0);
    expect(sent[0]).toMatchObject({ type: "response", request_seq: 9, success: false, command: "runInTerminal" });
  });

  it("fails what is waiting when the session ends", async () => {
    const a = client.request("continue");
    const outcome = expect(a).rejects.toThrow(/ended/);
    client.close();
    await outcome;
    await expect(client.request("x")).rejects.toThrow(/ended/);
  });
});

// -- breakpoints -------------------------------------------------------------------------------------------

describe("breakpoints", () => {
  const memory = () => {
    const data: Record<string, string> = {};
    return { getItem: (k: string) => data[k] ?? null, setItem: (k: string, v: string) => void (data[k] = v), data };
  };

  it("toggles, keeps lines sorted, and remembers them for the project", () => {
    const storage = memory();
    const bp = createBreakpoints("p1", storage);
    bp.getState().toggle("a.py", 9);
    bp.getState().toggle("a.py", 3);
    bp.getState().toggle("b.py", 1);
    bp.getState().toggle("b.py", 1);
    expect(bp.getState().byPath).toEqual({ "a.py": [3, 9] });
    expect(createBreakpoints("p1", storage).getState().byPath).toEqual({ "a.py": [3, 9] });
    expect(createBreakpoints("p2", storage).getState().byPath).toEqual({});
  });

  it("follows a renamed file or folder and forgets a deleted one", () => {
    const bp = createBreakpoints("p", memory());
    bp.getState().toggle("src/a.py", 2);
    bp.getState().toggle("src/sub/b.py", 4);
    bp.getState().moved("src", "lib");
    expect(Object.keys(bp.getState().byPath).sort()).toEqual(["lib/a.py", "lib/sub/b.py"]);
    bp.getState().removed("lib/sub");
    expect(Object.keys(bp.getState().byPath)).toEqual(["lib/a.py"]);
  });

  it("survives damaged or unavailable storage", () => {
    expect(createBreakpoints("p", { getItem: () => "{not json", setItem: () => {} }).getState().byPath).toEqual({});
    expect(createBreakpoints("p", { getItem: () => JSON.stringify({ "a.py": [3, "x", -1, 2.5, 1] }), setItem: () => {} }).getState().byPath).toEqual({ "a.py": [1, 3] });
    const full = createBreakpoints("p", { getItem: () => null, setItem: () => { throw new Error("quota"); } });
    expect(() => full.getState().toggle("a.py", 1)).not.toThrow();
    expect(createBreakpoints("p", null).getState().byPath).toEqual({});
  });
});

// -- a session, against a scripted adapter ---------------------------------------------------------------------

const ROOT = "/work/proj";

/** Plays the part of debugpy: answers requests the way it does, and raises its events. */
class FakeAdapter {
  requests: { command: string; arguments: any }[] = [];
  push!: (e: ServerEvent) => void;
  pendingAttach: number | null = null;
  stopLine = 4;
  failEvaluate = false;
  private reply(seq: number, command: string, body: unknown = {}, success = true, message?: string) {
    this.push({ kind: "message", json: JSON.stringify({ type: "response", request_seq: seq, success, command, body, message }) });
  }
  private event(event: string, body: object = {}) {
    this.push({ kind: "message", json: JSON.stringify({ type: "event", event, body }) });
  }
  stopped(reason = "breakpoint") {
    this.event("stopped", { reason, threadId: 1 });
  }
  handle(json: string) {
    const m = JSON.parse(json);
    this.requests.push({ command: m.command, arguments: m.arguments });
    const r = (body?: unknown) => this.reply(m.seq, m.command, body);
    switch (m.command) {
      case "initialize": r({ supportsConfigurationDoneRequest: true }); break;
      case "attach": this.pendingAttach = m.seq; queueMicrotask(() => this.event("initialized")); break;
      case "setBreakpoints": r({ breakpoints: m.arguments.breakpoints.map((b: any) => ({ verified: true, line: b.line })) }); break;
      case "configurationDone":
        r();
        if (this.pendingAttach) this.reply(this.pendingAttach, "attach");
        setTimeout(() => this.stopped(), 0);
        break;
      case "threads": r({ threads: [{ id: 1, name: "MainThread" }] }); break;
      case "stackTrace":
        r({ stackFrames: [
          { id: 10, name: "total", line: this.stopLine, column: 1, source: { name: "prog.py", path: `${ROOT}/prog.py` } },
          { id: 11, name: "<module>", line: 8, column: 1, source: { name: "prog.py", path: `${ROOT}/prog.py` } },
          { id: 12, name: "helper", line: 1, column: 1, source: { name: "util.py", path: "/usr/lib/python3.12/util.py" } },
        ] });
        break;
      case "scopes": r({ scopes: [{ name: "Locals", variablesReference: 100 + m.arguments.frameId }, { name: "Globals", variablesReference: 200 }] }); break;
      case "variables":
        r({ variables: m.arguments.variablesReference === 300
          ? [{ name: "[0]", value: "1", type: "int", variablesReference: 0 }]
          : [{ name: "result", value: "0", type: "int", variablesReference: 0 }, { name: "items", value: "[1, 2, 3]", type: "list", variablesReference: 300 }] });
        break;
      case "evaluate":
        if (this.failEvaluate || m.arguments.expression === "oops") this.reply(m.seq, m.command, { error: { format: "NameError: name 'oops' is not defined" } }, false, "evaluation failed");
        else r({ result: m.arguments.expression === "result + 10" ? "10" : "ok", variablesReference: 0 });
        break;
      case "next": case "stepIn": case "stepOut": r(); setTimeout(() => { this.event("continued", { threadId: 1 }); this.stopped("step"); }, 0); break;
      case "continue": r({ allThreadsContinued: true }); setTimeout(() => { this.event("terminated"); }, 0); break;
      case "pause": r(); break;
      case "disconnect": r(); break;
      default: this.reply(m.seq, m.command, {}, false, "unsupported");
    }
  }
}

const settle = async (check: () => boolean, what: string) => {
  for (let i = 0; i < 200; i++) {
    if (check()) return;
    await new Promise((r) => setTimeout(r, 5));
  }
  throw new Error(`timed out waiting for ${what}`);
};

describe("a debug session", () => {
  let adapter: FakeAdapter;
  let deps: DebugDeps;
  let session: DebugSession;
  let breakpoints: Record<string, number[]>;
  const stop = vi.fn(async () => {});
  const forget = vi.fn(async () => {});

  beforeEach(() => {
    adapter = new FakeAdapter();
    breakpoints = { "prog.py": [4] };
    stop.mockClear();
    forget.mockClear();
    deps = {
      root: ROOT,
      start: async (_s, _a, onEvent) => {
        adapter.push = onEvent;
        return "proc-1";
      },
      send: async (json) => adapter.handle(json),
      stop,
      forget,
      breakpoints: () => breakpoints,
    };
    session = createDebugSession(deps);
  });
  const s = () => session.getState();

  it("starts in the order the adapter needs, sends the breakpoints before running, and stops at one", async () => {
    await s().start("prog.py", ["--fast"]);
    await settle(() => s().status === "stopped", "the first stop");
    expect(adapter.requests.map((r) => r.command).slice(0, 4)).toEqual(["initialize", "attach", "setBreakpoints", "configurationDone"]);
    expect(adapter.requests.find((r) => r.command === "setBreakpoints")!.arguments).toEqual({ source: { path: `${ROOT}/prog.py` }, breakpoints: [{ line: 4 }] });
    expect(s().stopReason).toBe("breakpoint");
    expect(s().location).toEqual({ path: "prog.py", line: 4 });
  });

  it("shows the call stack (project frames as project paths, others without), scopes and variables", async () => {
    await s().start("prog.py");
    await settle(() => s().status === "stopped" && s().scopes.length > 0 && !!s().children[110], "the first frame to load");
    expect(s().frames.map((f) => [f.name, f.path])).toEqual([["total", "prog.py"], ["<module>", "prog.py"], ["helper", null]]);
    expect(s().scopes.map((x) => x.name)).toEqual(["Locals", "Globals"]);
    expect(s().children[110]!.map((v) => v.name)).toEqual(["result", "items"]);
  });

  it("opens a structured variable only when asked, then keeps it", async () => {
    await s().start("prog.py");
    await settle(() => !!s().children[110], "variables");
    expect(s().children[300]).toBeUndefined();
    await s().expand(300);
    expect(s().children[300]).toEqual([{ name: "[0]", value: "1", type: "int", variablesReference: 0 }]);
    const calls = adapter.requests.filter((r) => r.command === "variables").length;
    await s().expand(300);
    expect(adapter.requests.filter((r) => r.command === "variables").length).toBe(calls);
  });

  it("moves to another frame and loads its variables", async () => {
    await s().start("prog.py");
    await settle(() => !!s().children[110], "variables");
    await s().selectFrame(11);
    expect(s().selectedFrame).toBe(11);
    expect(s().location).toEqual({ path: "prog.py", line: 8 });
    expect(s().children[111]).toBeDefined();
  });

  it("steps, and is stopped again with the program running in between", async () => {
    await s().start("prog.py");
    await settle(() => s().status === "stopped" && !!s().children[110], "the first stop");
    adapter.stopLine = 5;
    await s().stepOver();
    expect(adapter.requests.at(-1)).toMatchObject({ command: "next", arguments: { threadId: 1 } });
    await settle(() => s().status === "stopped" && s().stopReason === "step" && s().location?.line === 5, "the step to finish");
  });

  it("evaluates watches at each stop and in the console, and reports errors in their own words", async () => {
    await s().start("prog.py");
    await settle(() => !!s().children[110], "variables");
    await s().addWatch("result + 10");
    await s().addWatch("oops");
    expect(s().watches).toEqual([{ expression: "result + 10", result: "10" }, { expression: "oops", error: "NameError: name 'oops' is not defined" }]);
    await s().addWatch("result + 10"); // not twice
    expect(s().watches).toHaveLength(2);
    await s().evaluate("result + 10");
    expect(s().output.at(-1)).toEqual({ kind: "result", text: "10\n" });
    await s().evaluate("oops");
    expect(s().output.at(-1)).toMatchObject({ kind: "stderr", text: expect.stringContaining("NameError") });
    s().removeWatch(0);
    expect(s().watches.map((w) => w.expression)).toEqual(["oops"]);
  });

  it("the console says so when nothing is stopped to evaluate in", async () => {
    await s().evaluate("1 + 1");
    expect(s().output.map((o) => o.text).join("")).toContain("not stopped");
  });

  it("runs to the end: the session is over, the exit code is kept, and a new one can start", async () => {
    await s().start("prog.py");
    await settle(() => s().status === "stopped" && !!s().children[110], "the first stop");
    await s().resume();
    await settle(() => s().status === "ended", "the end");
    expect(forget).toHaveBeenCalled();
    push({ kind: "ended", code: 0 });
    expect(s().frames).toEqual([]);
    breakpoints = {};
    await s().start("prog.py");
    expect(["running", "starting", "stopped"]).toContain(s().status);
  });

  function push(e: ServerEvent) {
    adapter.push(e);
  }

  it("shows the program's own output, apart from the adapter's messages", async () => {
    await s().start("prog.py");
    push({ kind: "output", stderr: false, text: "answer 6\n" });
    push({ kind: "output", stderr: true, text: "warning\n" });
    expect(s().output.filter((o) => o.kind === "stdout" || o.kind === "stderr")).toEqual([{ kind: "stdout", text: "answer 6\n" }, { kind: "stderr", text: "warning\n" }]);
  });

  it("changes a breakpoint while running, but only if a session is running", async () => {
    await s().syncBreakpoints("prog.py");
    expect(adapter.requests).toEqual([]);
    await s().start("prog.py");
    await settle(() => s().status === "stopped", "the stop");
    breakpoints = { "prog.py": [4, 7] };
    await s().syncBreakpoints("prog.py");
    expect(adapter.requests.at(-1)).toEqual({ command: "setBreakpoints", arguments: { source: { path: `${ROOT}/prog.py` }, breakpoints: [{ line: 4 }, { line: 7 }] } });
    breakpoints = {};
    await s().syncBreakpoints("prog.py");
    expect(adapter.requests.at(-1)!.arguments.breakpoints).toEqual([]);
  });

  it("stop ends the program, even if the adapter does not answer", async () => {
    await s().start("prog.py");
    await settle(() => s().status === "stopped", "the stop");
    deps.send = async () => {}; // the adapter has gone quiet
    await s().stop();
    expect(stop).toHaveBeenCalledWith("proc-1");
    expect(s().status).toBe("ended");
  });

  it("a program that cannot be started is reported, and nothing is left running", async () => {
    deps.start = async () => Promise.reject({ code: "TOOL_MISSING", message: "The debugger (debugpy) is not installed in this project's Python." });
    session = createDebugSession(deps);
    await session.getState().start("prog.py");
    expect(session.getState().status).toBe("ended");
    expect(session.getState().error).toBe("The debugger (debugpy) is not installed in this project's Python.");
  });

  it("an adapter that fails a request is reported in its own words", async () => {
    const original = adapter.handle.bind(adapter);
    adapter.handle = (json) => {
      const m = JSON.parse(json);
      if (m.command === "configurationDone") adapter.push({ kind: "message", json: JSON.stringify({ type: "response", request_seq: m.seq, success: false, command: m.command, message: "bad configuration" }) });
      else original(json);
    };
    await s().start("prog.py");
    expect(s().error).toBe("bad configuration");
    expect(s().status).toBe("ended");
    expect(stop).toHaveBeenCalled();
  });
});
