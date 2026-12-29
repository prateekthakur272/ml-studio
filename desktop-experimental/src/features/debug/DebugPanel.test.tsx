import { act, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { vi } from "vitest";
import { DebugPanel } from "./DebugPanel";
import { createDebugSession, type DebugDeps } from "./session";

function setup() {
  const deps: DebugDeps = {
    root: "/p", start: vi.fn(async () => "proc"), send: vi.fn(async () => {}), stop: vi.fn(async () => {}), forget: vi.fn(async () => {}), breakpoints: () => ({}),
  };
  const session = createDebugSession(deps);
  const methods = { resume: vi.fn(async () => {}), stepOver: vi.fn(async () => {}), stepInto: vi.fn(async () => {}), stepOut: vi.fn(async () => {}), pause: vi.fn(async () => {}), stop: vi.fn(async () => {}), selectFrame: vi.fn(async () => {}), expand: vi.fn(async () => {}), addWatch: vi.fn(async () => {}), evaluate: vi.fn(async () => {}) };
  session.setState(methods);
  return { session, methods };
}

it("says how to start when nothing is running, with every control off", () => {
  const { session } = setup();
  render(<DebugPanel session={session} />);
  expect(screen.getByText(/Open a Python file and choose Debug/)).toBeInTheDocument();
  for (const name of [/Continue/, /Step over/, /Step in/, /Step out/, /Pause/, /Stop/]) expect(screen.getByRole("button", { name })).toBeDisabled();
});

it("offers the stepping controls when paused, and sends them to the session", async () => {
  const { session, methods } = setup();
  act(() => session.setState({ status: "stopped", stopReason: "breakpoint", frames: [{ id: 1, name: "total", line: 4, column: 1, path: "prog.py", sourceName: "prog.py" }], selectedFrame: 1, scopes: [{ name: "Locals", variablesReference: 5 }], children: { 5: [{ name: "result", value: "0", type: "int", variablesReference: 0 }, { name: "items", value: "[1, 2]", type: "list", variablesReference: 9 }] } }));
  render(<DebugPanel session={session} />);
  expect(screen.getByText("Paused (breakpoint)")).toBeInTheDocument();
  expect(screen.getByText("total")).toBeInTheDocument();
  expect(screen.getByText("result")).toBeInTheDocument();
  await userEvent.click(screen.getByRole("button", { name: /Step over/ }));
  await userEvent.click(screen.getByRole("button", { name: /Continue/ }));
  await userEvent.click(screen.getByRole("button", { name: /Stop/ }));
  expect(methods.stepOver).toHaveBeenCalled();
  expect(methods.resume).toHaveBeenCalled();
  expect(methods.stop).toHaveBeenCalled();
  await userEvent.click(screen.getByLabelText("Expand items"));
  expect(methods.expand).toHaveBeenCalledWith(9);
});

it("adds a watch and evaluates in the console only while paused", async () => {
  const { session, methods } = setup();
  act(() => session.setState({ status: "stopped" }));
  render(<DebugPanel session={session} />);
  await userEvent.type(screen.getByLabelText("Add watch expression"), "x + 1{Enter}");
  expect(methods.addWatch).toHaveBeenCalledWith("x + 1");
  await userEvent.type(screen.getByLabelText("Evaluate in the paused program"), "len(items){Enter}");
  expect(methods.evaluate).toHaveBeenCalledWith("len(items)");
  act(() => session.setState({ status: "running" }));
  expect(screen.getByLabelText("Evaluate in the paused program")).toBeDisabled();
});

it("shows the program's output and errors, and how it ended", () => {
  const { session } = setup();
  act(() => session.setState({ status: "ended", exitCode: 1, error: "boom", output: [{ kind: "stdout", text: "hello\n" }, { kind: "stderr", text: "Traceback\n" }] }));
  render(<DebugPanel session={session} />);
  expect(screen.getByText("Finished with exit code 1")).toBeInTheDocument();
  expect(screen.getByRole("alert")).toHaveTextContent("boom");
  expect(screen.getByLabelText("Debug console")).toHaveTextContent("hello");
  expect(screen.getByLabelText("Debug console")).toHaveTextContent("Traceback");
});
