import type { ResourceReport } from "@mlstudio/shared-types";
import { render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { ResourcePanel } from "./ResourcePanel";

const report = (over: Partial<ResourceReport["machine"]> = {}): ResourceReport => ({
  machine: { cpuPercent: 42, cpuCount: 8, memoryUsedBytes: 4 * 2 ** 30, memoryTotalBytes: 16 * 2 ** 30, disk: { mount: "/", totalBytes: 500 * 2 ** 30, freeBytes: 100 * 2 ** 30 }, trees: [], gpus: [], gpuNote: "no NVIDIA here", ...over },
  processes: [{ processId: "x", label: "Training · python", pid: 5, cpuPercent: 180, memoryBytes: 2 ** 30, processes: 3 }],
});

describe("ResourcePanel", () => {
  it("shows the machine, the project's processes and why there is no GPU", async () => {
    render(<ResourcePanel read={async () => report()} everyMs={60_000} />);
    await waitFor(() => expect(screen.getByLabelText("Resources")).toBeTruthy());
    expect(screen.getByText("42% of 8 cores")).toBeTruthy();
    expect(screen.getByText("Training · python")).toBeTruthy();
    expect(screen.getByText("no NVIDIA here")).toBeTruthy();
  });

  it("shows a GPU when there is one, and keeps reading", async () => {
    const read = vi.fn(async () => report({ gpus: [{ name: "RTX", utilizationPercent: 50, memoryUsedBytes: 2 ** 30, memoryTotalBytes: 8 * 2 ** 30 }], gpuNote: null }));
    render(<ResourcePanel read={read} everyMs={20} />);
    await waitFor(() => expect(screen.getByText("RTX: 50%")).toBeTruthy());
    await waitFor(() => expect(read.mock.calls.length).toBeGreaterThan(1));
  });

  it("shows the error when the first reading fails", async () => {
    render(<ResourcePanel read={async () => { throw { code: "INTERNAL", message: "no reading", details: null }; }} everyMs={60_000} />);
    await waitFor(() => expect(screen.getByText("no reading")).toBeTruthy());
  });
});
