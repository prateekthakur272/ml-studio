import { projectIdFromSearch } from "./App";

it("reads the project a window was opened for", () => {
  expect(projectIdFromSearch("?project=abc-1")).toBe("abc-1");
  expect(projectIdFromSearch("")).toBeNull();
});
