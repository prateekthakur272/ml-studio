import type { ManifestStatus } from "@mlstudio/shared-types";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { grantLines, ManifestNotice } from "./ManifestNotice";

const base = { file: "/p/projectspec.json", manifest: null, problem: null, grants: null, fingerprint: null, needsApproval: false } satisfies ManifestStatus;
const asks: ManifestStatus = {
  ...base, needsApproval: true, fingerprint: "fp1",
  grants: { interpreter: "bin/run.sh", network: true, readable: ["data", "/opt/shared"], datasets: [], directories: [] },
};
const broken: ManifestStatus = { ...base, problem: { message: "unknown field `netwrok`", line: 4, column: 3 } };
const noop = async () => {};

describe("ManifestNotice", () => {
  it("says nothing when the file is fine, absent, or asks for nothing, or is already approved", async () => {
    for (const status of [base, { ...base, grants: { interpreter: null, network: true, readable: [], datasets: [], directories: [] }, fingerprint: "x", needsApproval: false }]) {
      const read = vi.fn(async () => status);
      const { container, unmount } = render(<ManifestNotice read={read} onOpen={() => {}} onApprove={noop} />);
      await waitFor(() => expect(read).toHaveBeenCalled());
      expect(container.textContent).toBe("");
      unmount();
    }
  });

  it("shows the mistake with its line and opens the file there", async () => {
    const onOpen = vi.fn();
    render(<ManifestNotice read={async () => broken} onOpen={onOpen} onApprove={noop} />);
    const alert = await screen.findByRole("alert");
    expect(alert.textContent).toContain("line 4, column 3");
    expect(alert.textContent).toContain("netwrok");
    fireEvent.click(screen.getByText("Open file"));
    expect(onOpen).toHaveBeenCalledWith(4, 3);
  });

  it("lists exactly what is asked, in words, and says nothing starts until decided", async () => {
    render(<ManifestNotice read={async () => asks} onOpen={() => {}} onApprove={noop} />);
    const box = await screen.findByLabelText("Permissions requested");
    expect(box.textContent).toContain("Run “bin/run.sh” as this project's Python");
    expect(box.textContent).toContain("Let notebooks use the network.");
    expect(box.textContent).toContain("data, /opt/shared");
    expect(box.textContent).toContain("will not start");
    expect(grantLines({ interpreter: null, network: false, readable: [], datasets: [], directories: [] })).toEqual([]);
    expect(grantLines({ interpreter: null, network: false, readable: [], datasets: ["/mnt/faces", "../cars"], directories: [] })).toEqual(["Read the datasets at /mnt/faces, ../cars (outside the project, read-only)."]);
    expect(grantLines({ interpreter: null, network: false, readable: [], datasets: [], directories: ["/home/me/samples"] })).toEqual(["Read the sample folders at /home/me/samples (outside the project, read-only)."]);
  });

  it("allowing sends the fingerprint that was shown, then reads again and the notice goes", async () => {
    const read = vi.fn<() => Promise<ManifestStatus>>().mockResolvedValueOnce(asks).mockResolvedValue({ ...asks, needsApproval: false });
    const onApprove = vi.fn(async () => {});
    render(<ManifestNotice read={read} onOpen={() => {}} onApprove={onApprove} />);
    fireEvent.click(await screen.findByText("Allow these"));
    await waitFor(() => expect(screen.queryByLabelText("Permissions requested")).toBeNull());
    expect(onApprove).toHaveBeenCalledWith("fp1");
  });

  it("when the file changed under the person, the refusal is shown and the new request replaces the old", async () => {
    const changed: ManifestStatus = { ...asks, fingerprint: "fp2", grants: { interpreter: null, network: true, readable: ["/etc"], datasets: [], directories: [] } };
    const read = vi.fn<() => Promise<ManifestStatus>>().mockResolvedValueOnce(asks).mockResolvedValue(changed);
    const onApprove = vi.fn(async () => { throw { code: "CONFLICT", message: "projectspec.json changed since you reviewed it. Review it again.", details: null }; });
    render(<ManifestNotice read={read} onOpen={() => {}} onApprove={onApprove} />);
    fireEvent.click(await screen.findByText("Allow these"));
    await waitFor(() => expect(screen.getByText(/changed since you reviewed/)).toBeTruthy());
    await waitFor(() => expect(screen.getByLabelText("Permissions requested").textContent).toContain("/etc"));
    expect(screen.getByLabelText("Permissions requested").textContent).not.toContain("bin/run.sh");
  });

  it("offers to review the file and reads again when the window is focused", async () => {
    const onOpen = vi.fn();
    const read = vi.fn<() => Promise<ManifestStatus>>().mockResolvedValueOnce(asks).mockResolvedValue(base);
    render(<ManifestNotice read={read} onOpen={onOpen} onApprove={noop} />);
    fireEvent.click(await screen.findByText("Review the file"));
    expect(onOpen).toHaveBeenCalledWith(1, 1);
    window.dispatchEvent(new Event("focus"));
    await waitFor(() => expect(screen.queryByLabelText("Permissions requested")).toBeNull());
  });
});
