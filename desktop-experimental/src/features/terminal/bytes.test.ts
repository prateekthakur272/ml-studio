import { decodeBase64 } from "./bytes";

it("decodes bytes, including ones that are not text", () => {
  expect(Array.from(decodeBase64(btoa("hi")))).toEqual([104, 105]);
  expect(Array.from(decodeBase64("/w=="))).toEqual([255]);
  expect(decodeBase64("").length).toBe(0);
});
