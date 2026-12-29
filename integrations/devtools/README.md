# devtools

The plumbing for a language server and a debug adapter. Both speak JSON messages framed with a
`Content-Length` header (the Language Server Protocol and the Debug Adapter Protocol).

- `Framer` / `frame`: unframing a byte stream that arrives in any pieces (split anywhere, several at once,
  other headers, any case); malformed or oversized input is an error, never a guess.
- `start_stdio`: starts a program through `crates/supervisor` and exchanges messages over its standard
  input and output (language servers). The channel closes when the process ends.
- `connect_tcp`: connects to a loopback port, waiting for the program to start listening (debuggers).

It does not interpret the messages: the app's TypeScript clients do. Tests drive a real Python process and
a real TCP server.
