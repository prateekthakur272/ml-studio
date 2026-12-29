import { renderMarkdown } from "./markdown";

it("renders the Markdown people write in notebooks", () => {
  const html = renderMarkdown("# Title\n\nSome **bold** and `code`.\n\n- a\n- b\n\n| x | y |\n|---|---|\n| 1 | 2 |\n");
  expect(html).toContain("<h1");
  expect(html).toContain("<strong>bold</strong>");
  expect(html).toContain("<code>code</code>");
  expect(html).toContain("<li>a</li>");
  expect(html).toContain("<table>");
});

it("removes scripts, handlers and frames", () => {
  for (const evil of [
    "<script>alert(1)</script>",
    '<img src=x onerror="alert(1)">',
    '<iframe src="https://evil.example"></iframe>',
    '<a href="javascript:alert(1)">x</a>',
    '<form action="https://evil.example"><input name=a><button>go</button></form>',
    '<div style="position:fixed;inset:0">cover</div>',
    '<svg onload="alert(1)"></svg>',
    "[x](javascript:alert(1))",
    '<object data="x"></object>',
  ]) {
    const html = renderMarkdown(evil);
    expect(html).not.toMatch(/<script|onerror|onload|<iframe|<form|<input|<button|<object|javascript:|style=/i);
  }
});

it("keeps ordinary links and embedded images", () => {
  expect(renderMarkdown("[docs](https://example.com/a)")).toContain('href="https://example.com/a"');
  expect(renderMarkdown("![p](data:image/png;base64,AAAA)")).toContain("data:image/png;base64,AAAA");
  expect(renderMarkdown("![x](file:///etc/passwd)")).not.toContain("file:");
});
