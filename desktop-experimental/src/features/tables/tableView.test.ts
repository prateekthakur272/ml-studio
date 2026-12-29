import type { TablePage, TableQuery } from "@mlstudio/shared-types";
import { beforeEach, vi } from "vitest";
import { BLOCK, createTableView, rowAt, type TableApi, type TableView } from "./tableView";

const columns = [{ name: "n", type: "BIGINT" }];
const description = { format: "csv", sizeBytes: 10, rowCount: 1000, columns };
let page: ReturnType<typeof vi.fn>;
let describe: ReturnType<typeof vi.fn>;
let view: TableView;

/** A table of `total` rows whose value is the row's index, sorted and filtered as asked. */
const serve = (total: number) => async (_path: string, q: TableQuery): Promise<TablePage> => {
  let all = Array.from({ length: total }, (_, i) => i);
  for (const f of q.filters) if (f.op === "gt") all = all.filter((n) => n > Number(f.value));
  if (q.sort) all.sort((a, b) => (q.sort!.descending ? b - a : a - b));
  return { columns, rows: all.slice(q.offset, q.offset + q.limit).map((n) => [n]), total: all.length, offset: q.offset };
};

beforeEach(() => {
  page = vi.fn(serve(1000));
  describe = vi.fn(async () => description);
  view = createTableView({ describe, page, profile: vi.fn(async () => ({ rowCount: 1000, duplicateRows: 0, columns: [] })) } as unknown as TableApi);
});
const s = () => view.getState();
const settle = () => new Promise((r) => setTimeout(r, 0));

it("opens a table: its description and the first block of rows", async () => {
  await s().open("/d.csv");
  expect(s().description?.rowCount).toBe(1000);
  expect(s().total).toBe(1000);
  expect(rowAt(s().blocks, 0)).toEqual([0]);
  expect(rowAt(s().blocks, BLOCK - 1)).toEqual([BLOCK - 1]);
  expect(rowAt(s().blocks, BLOCK)).toBeUndefined();
  expect(page).toHaveBeenCalledTimes(1);
});

it("loads only the blocks that come into view, each once", async () => {
  await s().open("/d.csv");
  s().ensureRows(0, 50);
  s().ensureRows(BLOCK * 3 + 5, BLOCK * 3 + 40);
  s().ensureRows(BLOCK * 3 + 5, BLOCK * 3 + 40);
  await settle();
  expect(page.mock.calls.map((c) => c[1].offset).sort((a, b) => a - b)).toEqual([0, BLOCK * 3]);
  expect(rowAt(s().blocks, BLOCK * 3 + 7)).toEqual([BLOCK * 3 + 7]);
  s().ensureRows(900, 5000); // past the end is cut to the table
  await settle();
  expect(Object.keys(s().blocks).map(Number).sort()).toEqual([0, 3, 4]);
});

it("sorting a column cycles ascending, descending, none, and starts the rows again", async () => {
  await s().open("/d.csv");
  s().cycleSort("n");
  await settle();
  expect(s().sort).toEqual({ column: "n", descending: false });
  s().cycleSort("n");
  await settle();
  expect(rowAt(s().blocks, 0)).toEqual([999]);
  s().cycleSort("n");
  await settle();
  expect(s().sort).toBeNull();
  expect(rowAt(s().blocks, 0)).toEqual([0]);
  const q = page.mock.calls.at(-1)![1];
  expect(q.sort).toBeUndefined();
});

it("filters change the total, and removing them restores it", async () => {
  await s().open("/d.csv");
  s().addFilter({ column: "n", op: "gt", value: 899 });
  await settle();
  expect(s().total).toBe(100);
  expect(rowAt(s().blocks, 0)).toEqual([900]);
  s().removeFilter(0);
  await settle();
  expect(s().total).toBe(1000);
  s().addFilter({ column: "n", op: "gt", value: 1 });
  s().setSearch("x");
  s().clearFilters();
  await settle();
  expect(s().filters).toEqual([]);
  expect(s().search).toBe("");
});

it("search is sent as typed and an unchanged search asks nothing", async () => {
  await s().open("/d.csv");
  page.mockClear();
  s().setSearch("ann");
  await settle();
  expect(page.mock.calls[0]![1].search).toBe("ann");
  s().setSearch("ann");
  await settle();
  expect(page).toHaveBeenCalledTimes(1);
});

it("drops the answer to a question that was replaced before it came back", async () => {
  let release!: (p: TablePage) => void;
  page.mockImplementationOnce(() => new Promise<TablePage>((r) => (release = r)));
  const opening = s().open("/slow.csv");
  await settle();
  const second = s().open("/fast.csv");
  await second;
  expect(s().path).toBe("/fast.csv");
  release({ columns, rows: [[-1]], total: 1, offset: 0 });
  await opening;
  expect(rowAt(s().blocks, 0)).toEqual([0]); // the slow file's rows did not replace the fast file's
});

it("keeps the host's message when a file cannot be read", async () => {
  describe.mockRejectedValueOnce({ code: "INVALID_REQUEST", message: "This file could not be read as parquet." });
  await s().open("/bad.parquet");
  expect(s().error).toBe("This file could not be read as parquet.");
  expect(s().loading).toBe(false);
  await s().open("/d.csv");
  page.mockRejectedValueOnce({ code: "INVALID_REQUEST", message: "That filter does not apply to this table." });
  s().addFilter({ column: "n", op: "eq", value: "x" });
  await settle();
  expect(s().error).toBe("That filter does not apply to this table.");
});

it("a block that failed can be asked for again", async () => {
  await s().open("/d.csv");
  page.mockRejectedValueOnce({ code: "INTERNAL", message: "boom" });
  s().ensureRows(BLOCK, BLOCK);
  await settle();
  expect(s().error).toBe("boom");
  s().ensureRows(BLOCK, BLOCK);
  await settle();
  expect(rowAt(s().blocks, BLOCK)).toEqual([BLOCK]);
});

it("loads a profile once, and closing forgets the table", async () => {
  await s().open("/d.csv");
  await s().loadProfile();
  expect(s().profile?.rowCount).toBe(1000);
  s().close();
  expect(s().path).toBeNull();
  expect(s().blocks).toEqual({});
  expect(s().profile).toBeNull();
});
