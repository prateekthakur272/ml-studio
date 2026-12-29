import type { Entry } from "@mlstudio/shared-types";
import { beforeEach, vi } from "vitest";
import { createTree, type Tree } from "./tree";

const e = (path: string, kind: "file" | "dir" = "file"): Entry => ({ name: path.split("/").pop()!, path, kind, size: 1, modified: 1 });
const listing: Record<string, Entry[]> = {
  "": [e("src", "dir"), e("README.md")],
  src: [e("src/pkg", "dir"), e("src/main.py")],
  "src/pkg": [e("src/pkg/a.py")],
};
let listDir: ReturnType<typeof vi.fn>;
let tree: Tree;

beforeEach(() => {
  listDir = vi.fn(async (d: string) => {
    if (!(d in listing)) return Promise.reject({ code: "NOT_FOUND", message: "gone" });
    return listing[d]!;
  });
  tree = createTree({ listDir });
});
const s = () => tree.getState();

it("reads a folder only when it is first opened", async () => {
  await s().load("");
  await s().toggle("src");
  expect(s().expanded.src).toBe(true);
  expect(s().children.src).toHaveLength(2);
  await s().toggle("src");
  await s().toggle("src");
  expect(listDir).toHaveBeenCalledTimes(2);
  expect(s().loading).toEqual({});
});

it("reveals a file by opening every folder above it", async () => {
  await s().reveal("src/pkg/a.py");
  expect(Object.keys(s().expanded).sort()).toEqual(["src", "src/pkg"]);
  expect(s().children[""]).toBeDefined();
  expect(s().children["src/pkg"]![0]!.name).toBe("a.py");
});

it("reads again only the folders that are showing when files change", async () => {
  await s().reveal("src/main.py");
  listDir.mockClear();
  await s().refreshFor(["src/main.py", "elsewhere/not-open.py", "src/pkg"]);
  expect(listDir.mock.calls.map((c) => c[0]).sort()).toEqual(["src"]);
});

it("drops a folder that has disappeared", async () => {
  await s().toggle("gone");
  expect(s().children.gone).toBeUndefined();
  expect(s().expanded.gone).toBeUndefined();
  expect(s().error).toBeNull();
});

it("keeps other failures as a message", async () => {
  listDir.mockRejectedValueOnce({ code: "IO", message: "Permission denied." });
  await s().load("");
  expect(s().error).toBe("Permission denied.");
});
