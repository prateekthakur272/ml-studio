import DOMPurify from "dompurify";
import { marked } from "marked";

marked.setOptions({ gfm: true, breaks: false });

/**
 * Markdown to HTML that is safe to put in the page: scripts, event handlers, forms and frames are removed, and
 * links are inert (the app is not a browser: a link must never navigate the window away).
 */
export function renderMarkdown(source: string): string {
  const html = marked.parse(source, { async: false }) as string;
  return DOMPurify.sanitize(html, {
    FORBID_TAGS: ["style", "form", "input", "button", "iframe", "object", "embed", "script", "link", "meta", "base"],
    FORBID_ATTR: ["style", "srcset", "formaction", "action"],
    ALLOWED_URI_REGEXP: /^(?:https?:|mailto:|data:image\/(?:png|jpeg|gif|webp);base64,|#)/i,
  });
}
