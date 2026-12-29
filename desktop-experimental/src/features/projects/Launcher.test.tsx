import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { beforeEach, vi } from "vitest";

vi.mock("@tauri-apps/plugin-dialog", () => ({ open: vi.fn() }));
vi.mock("../../ipc", async () => {
  const actual = await vi.importActual<typeof import("../../ipc")>("../../ipc");
  return {
    ...actual,
    on: vi.fn(async () => () => {}),
    ipc: {
      listProjects: vi.fn(), createProject: vi.fn(), projectFolderPreview: vi.fn(), openProject: vi.fn(), renameProject: vi.fn(),
      removeProject: vi.fn(), openProjectWindow: vi.fn(), getSettings: vi.fn(), updateSettings: vi.fn(),
    },
  };
});
import { open } from "@tauri-apps/plugin-dialog";
import { ipc } from "../../ipc";
import { useProjects } from "../../stores/projects";
import { Launcher } from "./Launcher";

const p = { id: "1", name: "Faces", rootPath: "/work/faces", createdAt: 1, lastOpenedAt: Date.now() };

beforeEach(() => {
  vi.clearAllMocks();
  useProjects.setState({ projects: [], loaded: false, error: null });
});

it("says so when there are no projects", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([]);
  render(<Launcher />);
  expect(await screen.findByText(/No projects yet/)).toBeInTheDocument();
});

it("lists projects and opens one in its own window", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([p]);
  vi.mocked(ipc.openProjectWindow).mockResolvedValue(p);
  render(<Launcher />);
  await userEvent.click(await screen.findByText("Faces"));
  expect(ipc.openProjectWindow).toHaveBeenCalledWith("1");
});

it("makes a project folder named after the project, inside the chosen location", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([]);
  vi.mocked(ipc.createProject).mockResolvedValue(p);
  vi.mocked(ipc.openProjectWindow).mockResolvedValue(p);
  vi.mocked(ipc.projectFolderPreview).mockImplementation(async (name, location) => `${location}/${name}`);
  vi.mocked(open).mockResolvedValue("/work");
  render(<Launcher />);
  await userEvent.click(await screen.findByText("New project…"));
  const create = screen.getByRole("button", { name: "Create" });
  expect(create).toBeDisabled();
  await userEvent.type(screen.getByLabelText("Name"), "New one");
  expect(create).toBeDisabled();
  await userEvent.click(screen.getByText("Choose location…"));
  expect(await screen.findByLabelText("Project folder")).toHaveTextContent("/work/New one");
  await waitFor(() => expect(create).toBeEnabled());
  await userEvent.click(create);
  expect(ipc.createProject).toHaveBeenCalledWith("New one", "/work");
  await waitFor(() => expect(ipc.openProjectWindow).toHaveBeenCalledWith("1"));
});

it("says why a name cannot become a folder and does not allow creating", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([]);
  vi.mocked(ipc.projectFolderPreview).mockRejectedValue({ code: "INVALID_REQUEST", message: "The project name has no letters or digits to make a folder name from.", details: null });
  vi.mocked(open).mockResolvedValue("/work");
  render(<Launcher />);
  await userEvent.click(await screen.findByText("New project…"));
  await userEvent.type(screen.getByLabelText("Name"), "...");
  await userEvent.click(screen.getByText("Choose location…"));
  expect(await screen.findByRole("alert")).toHaveTextContent("no letters or digits");
  expect(screen.getByRole("button", { name: "Create" })).toBeDisabled();
});

it("shows the host's refusal when the folder is taken", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([]);
  vi.mocked(ipc.projectFolderPreview).mockImplementation(async (name, location) => `${location}/${name}`);
  vi.mocked(ipc.createProject).mockRejectedValue({ code: "ALREADY_EXISTS", message: "\"/work/Faces\" already exists and is not an empty folder.", details: null });
  vi.mocked(open).mockResolvedValue("/work");
  render(<Launcher />);
  await userEvent.click(await screen.findByText("New project…"));
  await userEvent.type(screen.getByLabelText("Name"), "Faces");
  await userEvent.click(screen.getByText("Choose location…"));
  await waitFor(() => expect(screen.getByRole("button", { name: "Create" })).toBeEnabled());
  await userEvent.click(screen.getByRole("button", { name: "Create" }));
  expect(await screen.findByText(/already exists and is not an empty folder/)).toBeInTheDocument();
  expect(ipc.openProjectWindow).not.toHaveBeenCalled();
});

it("shows the host's message when a change is refused", async () => {
  vi.mocked(ipc.listProjects).mockResolvedValue([p]);
  vi.mocked(ipc.removeProject).mockRejectedValue({ code: "STORAGE", message: "The application database failed." });
  render(<Launcher />);
  await userEvent.click(await screen.findByText("Remove"));
  expect(await screen.findByRole("alert")).toHaveTextContent("The application database failed.");
});
