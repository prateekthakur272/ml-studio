import type { EnvState } from "@mlstudio/shared-types";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { vi } from "vitest";
import { PackagesPanel } from "./PackagesPanel";
import type { PythonModel } from "./usePython";

const model = (over: Partial<PythonModel>): PythonModel => ({
  interpreter: null, env: null, busy: false, log: [], error: null,
  run: vi.fn(async () => {}), cancel: vi.fn(), refresh: vi.fn(async () => {}), clearError: vi.fn(), ...over,
});
const ready = (packages: EnvState["packages"]): EnvState => ({ ready: true, python: "/p/python", packages });

it("offers to create the environment, with the optional libraries", async () => {
  const python = model({ env: { ready: false, python: null, packages: [] } });
  render(<PackagesPanel python={python} />);
  expect(screen.getByText(/no Python environment yet/)).toBeInTheDocument();
  await userEvent.click(screen.getByLabelText("torch"));
  await userEvent.click(screen.getByText("Create the environment"));
  expect(python.run).toHaveBeenCalledWith({ kind: "create", extras: ["torch"] });
});

it("adds only a valid requirement", async () => {
  const python = model({ env: ready([]) });
  render(<PackagesPanel python={python} />);
  const add = screen.getByRole("button", { name: "Add" });
  expect(add).toBeDisabled();
  await userEvent.type(screen.getByLabelText("Package to add"), "git+https://x/y");
  expect(add).toBeDisabled();
  expect(screen.getByText(/package name with an optional version/)).toBeInTheDocument();
  await userEvent.clear(screen.getByLabelText("Package to add"));
  await userEvent.type(screen.getByLabelText("Package to add"), "pandas>=2");
  await userEvent.click(add);
  expect(python.run).toHaveBeenCalledWith({ kind: "add", requirements: ["pandas>=2"] });
});

it("lets the project's own packages be removed, but not ML Studio's or the notebook kernel", async () => {
  const python = model({
    env: ready([
      { name: "pandas", version: "2", direct: true, locked: false },
      { name: "ipykernel", version: "7", direct: true, locked: false },
      { name: "grpcio", version: "1", direct: false, locked: true },
      { name: "six", version: "1", direct: false, locked: false },
    ]),
  });
  render(<PackagesPanel python={python} />);
  expect(screen.getByRole("button", { name: "Remove pandas" })).toBeInTheDocument();
  expect(screen.queryByRole("button", { name: "Remove ipykernel" })).toBeNull();
  expect(screen.queryByRole("button", { name: "Remove grpcio" })).toBeNull();
  expect(screen.queryByRole("button", { name: "Remove six" })).toBeNull();
  expect(screen.getByText("part of ML Studio's runtime")).toBeInTheDocument();
  await userEvent.click(screen.getByRole("button", { name: "Remove pandas" }));
  expect(python.run).toHaveBeenCalledWith({ kind: "remove", names: ["pandas"] });
});

it("shows progress with a way to cancel, and disables changes meanwhile", async () => {
  const python = model({ env: ready([{ name: "pandas", version: "2", direct: true, locked: false }]), busy: true, log: ["Adding x"] });
  render(<PackagesPanel python={python} />);
  expect(screen.getByText("Working…")).toBeInTheDocument();
  expect(screen.getByRole("button", { name: "Remove pandas" })).toBeDisabled();
  await userEvent.click(screen.getByText("Cancel"));
  expect(python.cancel).toHaveBeenCalled();
});
