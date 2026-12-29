import { toAppError } from "./ipc";

describe("toAppError", () => {
  it("keeps an error that came from the host", () => {
    const e = toAppError({ code: "NOT_FOUND", message: "gone", details: "x" });
    expect(e).toEqual({ code: "NOT_FOUND", message: "gone", details: "x" });
  });
  it("fills missing details with null", () => {
    expect(toAppError({ code: "IO", message: "m" }).details).toBeNull();
  });
  it("wraps anything else without leaking it as the message", () => {
    expect(toAppError("boom")).toEqual({ code: "INTERNAL", message: "Something went wrong.", details: "boom" });
    expect(toAppError(new Error("bad")).details).toBe("bad");
    expect(toAppError(undefined).code).toBe("INTERNAL");
  });
});
