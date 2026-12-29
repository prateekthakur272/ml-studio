import { useMemo } from "react";
import { parseAnsi } from "./ansi";
import type { Output } from "./model";
import { renderMarkdown } from "./markdown";
import { richest } from "./outputs";

function Ansi({ text, error }: { text: string; error?: boolean }) {
  const segments = useMemo(() => parseAnsi(text), [text]);
  return (
    <pre className="whitespace-pre-wrap break-words text-xs" style={{ color: error ? undefined : undefined, margin: 0 }}>
      {segments.map((s, i) => (
        <span key={i} style={{ color: s.color, background: s.background, fontWeight: s.bold ? 700 : undefined, textDecoration: s.underline ? "underline" : undefined }}>{s.text}</span>
      ))}
    </pre>
  );
}

/** Rich output from a cell, as the kernel made it. Nothing here can run script: HTML goes in a locked iframe. */
export function OutputView({ output }: { output: Output }) {
  switch (output.output_type) {
    case "stream": {
      const text = Array.isArray(output.text) ? output.text.join("") : String(output.text ?? "");
      return <div data-output="stream" data-stream={String(output.name)} style={output.name === "stderr" ? { background: "color-mix(in srgb, var(--danger) 8%, transparent)" } : undefined}><Ansi text={text} /></div>;
    }
    case "error": {
      const lines = Array.isArray(output.traceback) ? (output.traceback as string[]).join("\n") : `${output.ename}: ${output.evalue}`;
      return <div data-output="error"><Ansi text={lines} error /></div>;
    }
    case "execute_result":
    case "display_data": {
      const rich = richest((output.data ?? {}) as Record<string, unknown>);
      if (!rich) return <div className="muted text-xs" data-output="unsupported">Output this viewer cannot show.</div>;
      return <div data-output={rich.mime}><Rich mime={rich.mime} value={rich.value} /></div>;
    }
    default:
      return null;
  }
}

function Rich({ mime, value }: { mime: string; value: string }) {
  if (mime === "image/png" || mime === "image/jpeg" || mime === "image/gif") return <img alt="Output of the cell" src={`data:${mime};base64,${value}`} style={{ maxWidth: "100%" }} />;
  // An SVG shown as an image cannot run script.
  if (mime === "image/svg+xml") return <img alt="Output of the cell" src={`data:image/svg+xml;charset=utf-8,${encodeURIComponent(value)}`} style={{ maxWidth: "100%" }} />;
  if (mime === "text/html") {
    // No scripts, no same-origin access, no navigation: tables (a data frame) and styled text only.
    return <iframe title="HTML output" sandbox="" srcDoc={value} style={{ width: "100%", height: 260, border: "1px solid var(--line)", background: "white" }} />;
  }
  if (mime === "text/markdown") return <div className="markdown" dangerouslySetInnerHTML={{ __html: renderMarkdown(value) }} />;
  return <Ansi text={value} />;
}
