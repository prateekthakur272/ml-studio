import type { DatasetSummary, MountInfo, SampleDetail, SampleEntry, SamplePage } from "@mlstudio/shared-types";
import { open } from "@tauri-apps/plugin-dialog";
import { fireEvent, render, screen, waitFor, within } from "@testing-library/react";
import { describe, expect, it, vi } from "vitest";
import { DatasetsView, PAGE, type DatasetsApi } from "./DatasetsView";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));

const summary = (over: Partial<DatasetSummary> = {}): DatasetSummary => ({
  fingerprint: "f", boxesPerImage: null, boxArea: null, imageWidth: null, imageHeight: null, target: null,
  format: "folders", task: "classification", root: "/d", sampleCount: 100, boxCount: 0, unlabelledCount: 0,
  classes: [{ index: 0, name: "blue", count: 60, splits: {} }, { index: 1, name: "red", count: 40, splits: {} }],
  splits: { train: 80, val: 20 }, problemCount: 0, problems: [], notes: [], ...over,
});
const entry = (id: number, over: Partial<SampleEntry> = {}): SampleEntry => ({ id, name: `c/${id}.png`, split: "", hasImage: true, boxCount: 0, label: "blue", ...over });
const detail = (id: number, over: Partial<SampleDetail> = {}): SampleDetail => ({ id, name: `c/${id}.png`, split: "train", label: "blue", boxes: [], imageSize: [32, 32], row: null, imageBase64: "AAAA", ...over });
const pageOf = (n: number, total = n, from = 0): SamplePage => ({ total, samples: Array.from({ length: n }, (_, i) => entry(from + i)) });
const apiOf = (over: Partial<DatasetsApi> = {}): DatasetsApi => ({
  describe: vi.fn(async () => summary()),
  samples: vi.fn(async (_p, _f, offset) => pageOf(Math.min(PAGE, 100 - offset), 100, offset)),
  sample: vi.fn(async (_p, id) => detail(id)),
  mounts: vi.fn(async () => []),
  mount: vi.fn(async (path: string, name?: string) => mountInfo({ name: name ?? "faces", path })),
  unmount: vi.fn(async () => {}),
  ...over,
});
const mountInfo = (over: Partial<MountInfo> = {}): MountInfo => ({ name: "faces", path: "/mnt/faces", source: "mounted", exists: true, declaredPath: null, ...over });
async function openIt(api: DatasetsApi) {
  render(<DatasetsView api={api} />);
  fireEvent.change(screen.getByLabelText("Dataset"), { target: { value: "/d" } });
  fireEvent.click(screen.getByText("Open"));
  await screen.findByLabelText("Dataset summary");
}

describe("DatasetsView", () => {
  it("describes the dataset and shows a first page of samples with their pictures", async () => {
    const api = apiOf();
    await openIt(api);
    expect(api.describe).toHaveBeenCalledWith("/d");
    const s = screen.getByLabelText("Dataset summary").textContent!;
    expect(s).toContain("Image folders");
    expect(s).toContain("100 samples");
    expect(s).toContain("train: 80");
    await waitFor(() => expect(within(screen.getByLabelText("Samples")).getAllByRole("button").length).toBe(PAGE));
    expect(api.samples).toHaveBeenCalledWith("/d", { split: "", classIndex: null, problemsOnly: false }, 0, PAGE);
    await waitFor(() => expect(screen.getAllByAltText("c/0.png").length).toBeGreaterThan(0));
    expect(screen.getByText(`1–${PAGE} of 100`)).toBeTruthy();
  });

  it("filters by split and class and starts again from the first page", async () => {
    const api = apiOf();
    await openIt(api);
    await waitFor(() => screen.getByLabelText("Samples"));
    fireEvent.click(screen.getByText("Next"));
    await waitFor(() => expect(screen.getByText(`${PAGE + 1}–${2 * PAGE} of 100`)).toBeTruthy());
    fireEvent.change(screen.getByLabelText("Class"), { target: { value: "1" } });
    await waitFor(() => expect(api.samples).toHaveBeenLastCalledWith("/d", { split: "", classIndex: 1, problemsOnly: false }, 0, PAGE));
    fireEvent.change(screen.getByLabelText("Split"), { target: { value: "val" } });
    await waitFor(() => expect(api.samples).toHaveBeenLastCalledWith("/d", { split: "val", classIndex: 1, problemsOnly: false }, 0, PAGE));
  });

  it("pages forward and back and stops at the ends", async () => {
    await openIt(apiOf());
    await waitFor(() => screen.getByLabelText("Samples"));
    expect((screen.getByText("Previous") as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByText("Next"));
    await waitFor(() => expect(screen.getByText(`${PAGE + 1}–${2 * PAGE} of 100`)).toBeTruthy());
    fireEvent.click(screen.getByText("Next"));
    await waitFor(() => expect(screen.getByText(`${2 * PAGE + 1}–100 of 100`)).toBeTruthy());
    expect((screen.getByText("Next") as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(screen.getByText("Previous"));
    await waitFor(() => expect(screen.getByText(`${PAGE + 1}–${2 * PAGE} of 100`)).toBeTruthy());
    fireEvent.click(screen.getByText("Previous"));
    await waitFor(() => expect(screen.getByText(`1–${PAGE} of 100`)).toBeTruthy());
  });

  it("opens a sample large, with its label, size and detection boxes drawn on it", async () => {
    const api = apiOf({
      describe: vi.fn(async () => summary({ format: "coco", task: "detection", boxCount: 2, classes: [] })),
      samples: vi.fn(async () => ({ total: 1, samples: [entry(0, { label: null, boxCount: 1 })] })),
      sample: vi.fn(async (_p, id, side) => detail(id, { label: null, split: "", boxes: side > 200 ? [{ label: "cat", score: 1, corners: [0.1, 0.125, 0.4, 0.375] }] : [] })),
    });
    await openIt(api);
    fireEvent.click(await screen.findByLabelText("Sample c/0.png"));
    const panel = await screen.findByLabelText("Sample");
    await waitFor(() => expect(within(panel).getByLabelText("Boxes").querySelectorAll("rect").length).toBe(1));
    expect(panel.textContent).toContain("32 × 32");
    expect(panel.textContent).toContain("cat");
    expect(api.sample).toHaveBeenCalledWith("/d", 0, 640);
    expect(screen.getByLabelText("Dataset summary").textContent).toContain("2 boxes");
    const rect = within(panel).getByLabelText("Boxes").querySelector("rect")!;
    expect([rect.getAttribute("x"), rect.getAttribute("y"), rect.getAttribute("width")]).toEqual(["0.1", "0.125", "0.30000000000000004"]);
  });

  it("lists the problems and can show only the samples that have them", async () => {
    const api = apiOf({ describe: vi.fn(async () => summary({ problemCount: 2, problems: ["a.png is missing", { sample: 3, message: "box outside" }] })) });
    await openIt(api);
    fireEvent.click(screen.getByText("2 problems"));
    expect(screen.getByLabelText("Problems").textContent).toContain("a.png is missing");
    expect(screen.getByLabelText("Problems").textContent).toContain("box outside");
    fireEvent.click(screen.getByText("Show only these samples"));
    await waitFor(() => expect(api.samples).toHaveBeenLastCalledWith("/d", { split: "", classIndex: null, problemsOnly: true }, 0, PAGE));
  });

  it("a sample without a picture says so and an unreadable one does not break the page", async () => {
    const api = apiOf({
      samples: vi.fn(async () => ({ total: 2, samples: [entry(0, { hasImage: false }), entry(1)] })),
      sample: vi.fn(async (_p, id) => { if (id === 1) throw { code: "INVALID_REQUEST", message: "broken", details: null }; return detail(id); }),
    });
    await openIt(api);
    expect(await screen.findByText("no picture")).toBeTruthy();
    expect(await screen.findByText("unreadable")).toBeTruthy();
  });

  it("says what went wrong, and what a refused path was", async () => {
    render(<DatasetsView api={apiOf({ describe: vi.fn(async () => { throw { code: "NOT_FOUND", message: "That dataset cannot be read.", details: null }; }) })} />);
    fireEvent.change(screen.getByLabelText("Dataset"), { target: { value: "/nope" } });
    fireEvent.click(screen.getByText("Open"));
    expect((await screen.findByRole("alert")).textContent).toBe("That dataset cannot be read.");
    expect(screen.queryByLabelText("Dataset summary")).toBeNull();
  });

  it("lists the mounted datasets, opens one, and unmounts one without touching the data", async () => {
    let mounted = [mountInfo(), mountInfo({ name: "cars", path: "/mnt/cars" })];
    const api = apiOf({ mounts: vi.fn(async () => mounted), unmount: vi.fn(async (name: string) => { mounted = mounted.filter((m) => m.name !== name); }) });
    render(<DatasetsView api={api} />);
    const list = await screen.findByLabelText("Mounted datasets");
    expect(list.textContent).toContain("/mnt/faces");
    expect(list.textContent).toContain("only reads them");
    fireEvent.click(within(screen.getByLabelText("Dataset faces")).getByText("faces"));
    await screen.findByLabelText("Dataset summary");
    expect(api.describe).toHaveBeenCalledWith("/mnt/faces");
    fireEvent.click(within(screen.getByLabelText("Dataset cars")).getByText("Unmount"));
    await waitFor(() => expect(screen.queryByLabelText("Dataset cars")).toBeNull());
    expect(api.unmount).toHaveBeenCalledWith("cars");
  });

  it("mounts a chosen folder and opens it", async () => {
    vi.mocked(open).mockResolvedValue("/mnt/new-data");
    const api = apiOf({ mount: vi.fn(async (path: string) => mountInfo({ name: "new-data", path })) });
    render(<DatasetsView api={api} />);
    fireEvent.click(await screen.findByText("Mount folder…"));
    await screen.findByLabelText("Dataset summary");
    expect(api.mount).toHaveBeenCalledWith("/mnt/new-data", undefined);
    expect(api.describe).toHaveBeenCalledWith("/mnt/new-data");
  });

  it("shows a name only the project file gives, and mounts it where it is on this computer under that name", async () => {
    vi.mocked(open).mockResolvedValue("/here/faces");
    const declared = mountInfo({ name: "faces", path: "/authors/machine/faces", source: "declared", exists: false });
    const api = apiOf({ mounts: vi.fn(async () => [declared]), mount: vi.fn(async (path: string, name?: string) => mountInfo({ name, path })) });
    render(<DatasetsView api={api} />);
    const item = await screen.findByLabelText("Dataset faces");
    expect(item.textContent).toContain("Named in projectspec.json, not mounted here");
    expect(item.textContent).toContain("Not found on this computer");
    expect((within(item).getByText("faces") as HTMLButtonElement).disabled).toBe(true);
    expect(within(item).queryByText("Unmount")).toBeNull();
    fireEvent.click(within(item).getByText("Mount here…"));
    await waitFor(() => expect(api.mount).toHaveBeenCalledWith("/here/faces", "faces"));
  });

  it("shows where the project file says a mounted dataset is, when it is somewhere else here", async () => {
    render(<DatasetsView api={apiOf({ mounts: vi.fn(async () => [mountInfo({ declaredPath: "/authors/machine/faces" })]) })} />);
    expect((await screen.findByLabelText("Dataset faces")).textContent).toContain("The project file says /authors/machine/faces");
  });

  it("lists the sample folders apart from the datasets, mounts and unmounts them, and has none without the api", async () => {
    const mount = (name: string, path: string, source: "mounted" | "declared" = "mounted"): MountInfo => ({ name, path, source, exists: true, declaredPath: null });
    let listed = [mount("samples", "/home/me/samples"), mount("more", "/x/more", "declared")];
    const folders = {
      list: vi.fn(async () => listed),
      mount: vi.fn(async (path: string) => { const m = mount("new", path); listed = [...listed, m]; return m; }),
      unmount: vi.fn(async (name: string) => { listed = listed.filter((m) => m.name !== name); }),
    };
    const { unmount } = render(<DatasetsView api={apiOf({ folders })} />);
    const section = await screen.findByLabelText("Sample folders");
    expect(within(section).getByLabelText("Sample folder samples").textContent).toContain("/home/me/samples");
    expect(within(section).getByLabelText("Sample folder more").textContent).toContain("not mounted here");
    expect(within(section).getByText(/MLSTUDIO_DIRECTORIES/)).toBeTruthy();
    expect(screen.queryByLabelText("Dataset samples")).toBeNull();
    fireEvent.click(within(within(section).getByLabelText("Sample folder samples")).getByText("Unmount"));
    await waitFor(() => expect(folders.unmount).toHaveBeenCalledWith("samples"));
    await waitFor(() => expect(screen.queryByLabelText("Sample folder samples")).toBeNull());
    unmount();
    render(<DatasetsView api={apiOf()} />);
    expect(screen.queryByLabelText("Sample folders")).toBeNull();
  });
});
