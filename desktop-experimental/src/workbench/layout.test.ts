import { defaultLayout, parseLayout } from "./layout";

describe("parseLayout", () => {
  it("uses the default for nothing or for garbage", () => {
    expect(parseLayout(null)).toEqual(defaultLayout);
    expect(parseLayout("not json")).toEqual(defaultLayout);
    expect(parseLayout("42")).toEqual(defaultLayout);
  });
  it("keeps valid values and clamps sizes", () => {
    const l = parseLayout(JSON.stringify({ showLeft: false, leftSize: 400, bottomSize: -3 }));
    expect(l.showLeft).toBe(false);
    expect(l.leftSize).toBe(50);
    expect(l.bottomSize).toBe(10);
    expect(l.showBottom).toBe(defaultLayout.showBottom);
  });
  it("ignores values of the wrong type", () => {
    expect(parseLayout(JSON.stringify({ showLeft: "yes", leftSize: "wide" }))).toEqual(defaultLayout);
  });
});
