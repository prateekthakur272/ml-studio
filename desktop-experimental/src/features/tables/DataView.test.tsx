import type { TablePage, TableQuery } from "@mlstudio/shared-types";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, vi } from "vitest";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));
// jsdom has no layout, so the real virtualizer sees a window of zero height: this one draws the first 50 rows
// (what the window logic does with scrolling is the library's business; what is drawn per row is ours).
vi.mock("@tanstack/react-virtual", () => ({
  useVirtualizer: ({ count }: { count: number }) => ({
    getVirtualItems: () => Array.from({ length: Math.min(count, 50) }, (_, i) => ({ index: i, key: i, start: i * 26, size: 26 })),
    getTotalSize: () => count * 26,
  }),
}));
import { open } from "@tauri-apps/plugin-dialog";
import { DataView } from "./DataView";
import { createTableView, type TableApi, type TableView } from "./tableView";

const columns = [{ name: "id", type: "BIGINT" }, { name: "name", type: "VARCHAR" }];
const description = { format: "csv", sizeBytes: 2048, rowCount: 3, columns };
const rows = [[1, "ann"], [2, null], [3, "cy"]];
let api: { describe: ReturnType<typeof vi.fn>; page: ReturnType<typeof vi.fn>; profile: ReturnType<typeof vi.fn> };
let view: TableView;

beforeEach(() => {
  vi.clearAllMocks();
  api = {
    describe: vi.fn(async () => description),
    page: vi.fn(async (_p: string, q: TableQuery): Promise<TablePage> => ({ columns, rows: rows.filter((r) => !q.filters.some((f) => f.op === "notnull" && r[1] === null)), total: q.filters.length ? 2 : 3, offset: 0 })),
    profile: vi.fn(async () => ({
      rowCount: 3, duplicateRows: 1,
      columns: [
        { name: "id", type: "BIGINT", count: 3, nulls: 0, distinct: 3, min: 1, max: 3, mean: 2, median: 2, histogram: { start: 1, width: 0.1, counts: [1, 0, 1, 0, 1] } },
        { name: "name", type: "VARCHAR", count: 2, nulls: 1, distinct: 2, top: [{ value: "ann", count: 1 }] },
      ],
    })),
  };
  view = createTableView(api as unknown as TableApi);
});

it("offers to open a file when no table is open", async () => {
  vi.mocked(open).mockResolvedValue("/data/x.csv");
  const onOpenFile = vi.fn();
  render(<DataView view={view} onOpenFile={onOpenFile} />);
  expect(screen.getByText("No table open")).toBeInTheDocument();
  await userEvent.click(screen.getByText("Open a file…"));
  await waitFor(() => expect(onOpenFile).toHaveBeenCalledWith("/data/x.csv"));
});

it("shows the columns with their types, the rows, and missing values as missing", async () => {
  await view.getState().open("/data/d.csv");
  render(<DataView view={view} />);
  expect(screen.getByText(/3 rows · 2 columns · 2\.0 KiB · csv/)).toBeInTheDocument();
  expect(screen.getAllByRole("columnheader").map((h) => h.textContent)).toEqual(["id bigint ", "name varchar "]);
  const cells = await screen.findAllByRole("gridcell");
  expect(cells.map((c) => c.textContent)).toEqual(["1", "ann", "2", "null", "3", "cy"]);
  expect(cells[3]).toHaveStyle({ fontStyle: "italic" });
});

it("sorts by a clicked column header and shows the direction", async () => {
  await view.getState().open("/data/d.csv");
  render(<DataView view={view} />);
  await userEvent.click(screen.getByRole("columnheader", { name: /id/ }));
  expect(view.getState().sort).toEqual({ column: "id", descending: false });
  await waitFor(() => expect(screen.getByRole("columnheader", { name: /id/ })).toHaveAttribute("aria-sort", "ascending"));
  await userEvent.click(screen.getByRole("columnheader", { name: /id/ }));
  await waitFor(() => expect(screen.getByRole("columnheader", { name: /id/ })).toHaveAttribute("aria-sort", "descending"));
});

it("adds a filter as a chip, shows the narrowed count, and removes it", async () => {
  await view.getState().open("/data/d.csv");
  render(<DataView view={view} />);
  await userEvent.selectOptions(screen.getByLabelText("Filter column"), "name");
  await userEvent.selectOptions(screen.getByLabelText("Filter operator"), "notnull");
  expect(screen.queryByLabelText("Filter value")).toBeNull();
  await userEvent.click(screen.getByText("Add filter"));
  expect(await screen.findByText("name is present")).toBeInTheDocument();
  await waitFor(() => expect(screen.getByText(/2 of 3 rows/)).toBeInTheDocument());
  await userEvent.click(screen.getByLabelText("Remove filter name is present"));
  await waitFor(() => expect(screen.getByText(/3 rows · 2 columns/)).toBeInTheDocument());
});

it("sends a typed number as a number, and waits for a value where one is needed", async () => {
  await view.getState().open("/data/d.csv");
  render(<DataView view={view} />);
  const add = screen.getByText("Add filter");
  await userEvent.selectOptions(screen.getByLabelText("Filter operator"), "gt");
  expect(add).toBeDisabled();
  await userEvent.type(screen.getByLabelText("Filter value"), "1{Enter}");
  await waitFor(() => expect(view.getState().filters).toEqual([{ column: "id", op: "gt", value: 1 }]));
});

it("searches a moment after typing stops", async () => {
  await view.getState().open("/data/d.csv");
  render(<DataView view={view} />);
  await userEvent.type(screen.getByLabelText("Search the table"), "ann");
  expect(view.getState().search).toBe("");
  await waitFor(() => expect(view.getState().search).toBe("ann"), { timeout: 2000 });
});

it("shows the profile of every column: missing values, statistics, distribution and common values", async () => {
  await view.getState().open("/data/d.csv");
  render(<DataView view={view} />);
  await userEvent.click(screen.getByText("Profile"));
  const panel = await screen.findByLabelText("Column profile");
  expect(await within(panel).findByText("3 rows")).toBeInTheDocument();
  expect(within(panel).getByText("1 duplicate rows")).toBeInTheDocument();
  expect(within(panel).getByText(/1 missing \(33%\)/)).toBeInTheDocument();
  expect(within(panel).getByLabelText("Distribution of id")).toBeInTheDocument();
  expect(within(panel).getByText("ann")).toBeInTheDocument();
});

it("says so when a table has no rows or nothing matches, and shows the file's error", async () => {
  api.describe.mockResolvedValue({ ...description, rowCount: 0 });
  api.page.mockResolvedValue({ columns, rows: [], total: 0, offset: 0 });
  await view.getState().open("/data/empty.csv");
  const { rerender } = render(<DataView view={view} />);
  expect(await screen.findByText("This table has no rows.")).toBeInTheDocument();
  api.describe.mockRejectedValue({ code: "INVALID_REQUEST", message: "This file could not be read as parquet." });
  await view.getState().open("/data/bad.parquet");
  rerender(<DataView view={view} />);
  expect(await screen.findByRole("alert")).toHaveTextContent("could not be read as parquet");
});
