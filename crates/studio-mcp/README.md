# studio-mcp

A [Model Context Protocol](https://modelcontextprotocol.io) server inside ML Studio, so an agent can read a project and, with
the person's approval, act on it (D-097).

```
agent ──HTTP (127.0.0.1, bearer token)──▶ studio-mcp ──studio_host::api::call──▶ the host's commands
agent ──stdio──▶ mlstudio-mcp ──HTTP──┘   (the program for clients that start programs)
```

- `src/tools.rs`: every tool is a row: name, `Read` or `Act`, the host command, the input schema. The published list is
  `contracts/mcp/tools.json` (`UPDATE_CONTRACT=1 cargo test` rewrites it).
- `help` is the one tool the server answers itself: it returns links to ML Studio's own documentation on GitHub (a test checks
  every linked page exists in the repository), so the guide is never a second copy.
- `src/protocol.rs`: JSON-RPC 2.0 (`initialize`, `ping`, `tools/list`, `tools/call`). Results are text, plus the JSON as
  `structuredContent`; a result over 200 KB is cut and says so; streaming commands (notebook output) are collected.
- `src/manage.rs`: the state (on/off, token, questions waiting, what is allowed for good, clients, a log of the last 50 calls)
  and the `mcp_status`, `mcp_set`, `mcp_token_rotate`, `mcp_answer`, `mcp_revoke` commands. The bridge routes `mcp_*` here;
  the host does not know this crate.
- `src/http.rs`: `POST /mcp` only; `Host` and `Origin` must be this computer; a body over 4 MiB is refused.
- `mcp.json` in the app's folder keeps `enabled`, `port`, `token` and the grants (mode 0600).

Not done: resources and prompts, server-to-client streaming (`GET /mcp` is refused), `benchmark_run` as a tool, packaging
`mlstudio-mcp` into the app bundle.
