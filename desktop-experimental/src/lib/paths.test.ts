import { ancestorsOf, baseName, joinPath, languageOf, parentOf, validName } from "./paths";

it("splits and joins project paths", () => {
  expect(joinPath("", "a.py")).toBe("a.py");
  expect(joinPath("src/x", "a.py")).toBe("src/x/a.py");
  expect(baseName("src/x/a.py")).toBe("a.py");
  expect(baseName("a.py")).toBe("a.py");
  expect(parentOf("src/x/a.py")).toBe("src/x");
  expect(parentOf("a.py")).toBe("");
  expect(ancestorsOf("a/b/c.py")).toEqual(["", "a", "a/b"]);
  expect(ancestorsOf("c.py")).toEqual([""]);
});

it("picks a language from the file name", () => {
  expect(languageOf("src/train.py")).toBe("python");
  expect(languageOf("README.md")).toBe("markdown");
  expect(languageOf("pyproject.toml")).toBe("ini");
  expect(languageOf("Dockerfile")).toBe("dockerfile");
  expect(languageOf("data.unknownext")).toBe("plaintext");
  expect(languageOf(".gitignore")).toBe("plaintext");
  expect(languageOf("noext")).toBe("plaintext");
});

it("accepts only a single-segment name", () => {
  expect(validName("model.py")).toBeNull();
  for (const bad of ["", "  ", ".", "..", "a/b", "a\\b", "x".repeat(201)]) expect(validName(bad)).not.toBeNull();
});
