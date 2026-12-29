import type { FileContent } from "@mlstudio/shared-types";
import { beforeEach, vi } from "vitest";
import { createDocuments, isDirty, type Documents, type DocumentsApi } from "./documents";

const file = (path: string, text: string, modified = 1): FileContent => ({ path, text, size: text.length, modified, lineEnding: "\n" });
const fail = (code: string, message = code) => Promise.reject({ code, message, details: null });

let api: { readFile: ReturnType<typeof vi.fn>; writeFile: ReturnType<typeof vi.fn> };
let docs: Documents;

beforeEach(() => {
  api = { readFile: vi.fn(async (p: string) => file(p, `text of ${p}`)), writeFile: vi.fn(async () => 2) };
  docs = createDocuments(api as unknown as DocumentsApi);
});

const state = () => docs.getState();

it("opens a file once and makes it the active tab", async () => {
  await state().open("a.py");
  await state().open("b.py");
  await state().open("a.py");
  expect(state().order).toEqual(["a.py", "b.py"]);
  expect(state().active).toBe("a.py");
  expect(api.readFile).toHaveBeenCalledTimes(2);
});

it("two opens at the same moment still give one tab", async () => {
  await Promise.all([state().open("a.py"), state().open("a.py")]);
  expect(state().order).toEqual(["a.py"]);
});

it("keeps the error when a file cannot be opened, and opens nothing", async () => {
  api.readFile.mockImplementation(() => fail("INVALID_REQUEST", "This looks like a binary file."));
  await state().open("x.bin");
  expect(state().error?.message).toBe("This looks like a binary file.");
  expect(state().order).toEqual([]);
});

it("knows what is unsaved, and saves with the timestamp it holds", async () => {
  await state().open("a.py");
  state().setText("a.py", "changed");
  expect(isDirty(state().docs["a.py"]!)).toBe(true);
  expect(await state().save("a.py")).toBe(true);
  expect(api.writeFile).toHaveBeenCalledWith("a.py", "changed", 1);
  expect(isDirty(state().docs["a.py"]!)).toBe(false);
  expect(state().docs["a.py"]!.modified).toBe(2);
});

it("a save that finds the file changed keeps the text and offers a choice", async () => {
  await state().open("a.py");
  state().setText("a.py", "mine");
  api.writeFile.mockImplementationOnce(() => fail("CONFLICT", "This file changed on disk since you opened it."));
  expect(await state().save("a.py")).toBe(false);
  expect(state().docs["a.py"]!.conflict).toBe("changed");
  expect(state().docs["a.py"]!.text).toBe("mine");
  api.writeFile.mockResolvedValueOnce(9);
  expect(await state().overwrite("a.py")).toBe(true);
  expect(api.writeFile).toHaveBeenLastCalledWith("a.py", "mine", null);
  expect(state().docs["a.py"]!.conflict).toBeNull();
});

it("shows other save failures as errors without losing the text", async () => {
  await state().open("a.py");
  state().setText("a.py", "mine");
  api.writeFile.mockImplementationOnce(() => fail("IO", "Permission denied."));
  expect(await state().save("a.py")).toBe(false);
  expect(state().error?.message).toBe("Permission denied.");
  expect(isDirty(state().docs["a.py"]!)).toBe(true);
});

it("closing the active tab activates its neighbour", async () => {
  for (const p of ["a.py", "b.py", "c.py"]) await state().open(p);
  state().activate("b.py");
  state().close("b.py");
  expect(state().order).toEqual(["a.py", "c.py"]);
  expect(state().active).toBe("c.py");
  state().close("c.py");
  expect(state().active).toBe("a.py");
  state().close("a.py");
  expect(state().active).toBeNull();
});

describe("changes made by another program", () => {
  it("quietly shows the new text when nothing of the person's is unsaved", async () => {
    await state().open("a.py");
    api.readFile.mockResolvedValueOnce(file("a.py", "from disk", 5));
    await state().changedOnDisk(["a.py"]);
    expect(state().docs["a.py"]!.text).toBe("from disk");
    expect(state().docs["a.py"]!.conflict).toBeNull();
  });

  it("does not touch unsaved text, and flags the conflict instead", async () => {
    await state().open("a.py");
    state().setText("a.py", "mine");
    api.readFile.mockResolvedValueOnce(file("a.py", "from disk", 5));
    await state().changedOnDisk(["a.py"]);
    expect(state().docs["a.py"]!.text).toBe("mine");
    expect(state().docs["a.py"]!.conflict).toBe("changed");
  });

  it("ignores the echo of its own save", async () => {
    await state().open("a.py");
    state().setText("a.py", "mine");
    await state().save("a.py");
    api.readFile.mockResolvedValueOnce(file("a.py", "mine", 2));
    await state().changedOnDisk(["a.py"]);
    expect(state().docs["a.py"]!.conflict).toBeNull();
    expect(state().docs["a.py"]!.text).toBe("mine");
  });

  it("marks a file that was deleted, and skips files that are not open", async () => {
    await state().open("a.py");
    api.readFile.mockImplementation(() => fail("NOT_FOUND"));
    await state().changedOnDisk(["a.py", "other.py"]);
    expect(state().docs["a.py"]!.conflict).toBe("deleted");
    expect(api.readFile).toHaveBeenCalledTimes(2);
  });
});

it("follows a rename of a file or of a folder above it", async () => {
  await state().open("src/a.py");
  await state().open("b.py");
  state().renamed("src", "lib");
  expect(state().order).toEqual(["lib/a.py", "b.py"]);
  expect(state().docs["lib/a.py"]!.path).toBe("lib/a.py");
  expect(state().active).toBe("b.py");
  state().renamed("b.py", "c.py");
  expect(state().active).toBe("c.py");
});

it("closes the tabs of a deleted file or folder", async () => {
  await state().open("src/a.py");
  await state().open("src/b.py");
  await state().open("keep.py");
  state().removed("src");
  expect(state().order).toEqual(["keep.py"]);
});
