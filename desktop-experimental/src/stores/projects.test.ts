import type { Project } from "@mlstudio/shared-types";
import { beforeEach, vi } from "vitest";

vi.mock("../ipc", async () => {
  const actual = await vi.importActual<typeof import("../ipc")>("../ipc");
  return { ...actual, ipc: { listProjects: vi.fn() } };
});
import { ipc } from "../ipc";
import { useProjects } from "./projects";

const project = (id: string): Project => ({ id, name: id, rootPath: `/p/${id}`, createdAt: 1, lastOpenedAt: null });

beforeEach(() => {
  vi.mocked(ipc.listProjects).mockReset();
  useProjects.setState({ projects: [], loaded: false, error: null });
});

it("loads the list", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([project("a")]);
  await useProjects.getState().refresh();
  expect(useProjects.getState().projects).toHaveLength(1);
  expect(useProjects.getState().loaded).toBe(true);
});

it("keeps a failure as an error the screen can show", async () => {
  vi.mocked(ipc.listProjects).mockRejectedValue({ code: "STORAGE", message: "db failed" });
  await useProjects.getState().refresh();
  expect(useProjects.getState().error?.message).toBe("db failed");
  expect(useProjects.getState().loaded).toBe(true);
});

it("refreshes after a change, and reports a rejected one", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([project("a"), project("b")]);
  const ok = await useProjects.getState().attempt(async () => "done");
  expect(ok).toBe("done");
  expect(useProjects.getState().projects).toHaveLength(2);

  const failed = await useProjects.getState().attempt(async () => {
    throw { code: "ALREADY_EXISTS", message: "already a project" };
  });
  expect(failed).toBeUndefined();
  expect(useProjects.getState().error?.code).toBe("ALREADY_EXISTS");
});
