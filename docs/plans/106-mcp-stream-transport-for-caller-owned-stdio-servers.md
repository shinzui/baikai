---
id: 106
slug: mcp-stream-transport-for-caller-owned-stdio-servers
title: "MCP stream transport for caller-owned stdio servers"
kind: exec-plan
created_at: 2026-11-30T22:12:18Z
intention: "intention_01kw53nehwen9v95r1bw217p8n"
master_plan: "docs/masterplans/6-mcp-support-across-the-agent-stack.md"
provenance:
  created_by:
    model: "claude-fable-5-2"
    harness: "claude-code"
    at: 2026-11-30T22:12:18Z
  revisions:
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-11-30T23:19:40Z
      mode: "implement"
      note: "Implement the caller-owned stream transport with era probing, cancellation and subscription routing"
---

# MCP stream transport for caller-owned stdio servers

## Purpose / Big Picture

An application that starts a local Model Context Protocol (MCP) server itself can hand that server's input and output streams to `baikai-mcp` and use the same client, tool, resource and prompt operations it uses over HTTP. The client works out whether the server speaks the July 2026 protocol or an earlier handshake, so one caller reaches both kinds. The application keeps ownership of the process. The proof is a test that drives two scripted servers over in-memory pipes, one that rejects `initialize` and one that requires it, and lists and calls a tool on each through the public API.

## Progress

- [x] M1. Newline-delimited framing and request correlation pass over an in-memory stream pair. (2026-11-30) `StreamSpec`: one compact line per message, with an argument containing a newline escaped. Two concurrent calls answered in reverse order each get their own reply.
- [x] M2. The same caller code reaches a modern-only and a handshake-only scripted server. (2026-11-30) The same `exercise` (two-page `listTools` plus an echo `callTool`) passes against both servers. The modern server saw `server/discover, tools/list, tools/list, tools/call`; the legacy server saw `server/discover, initialize, notifications/initialized, tools/list, tools/list, tools/call`, and its ping was answered with `{}`. A silent probe falls back after the timeout, sending `notifications/cancelled` for the probe, and `-32022` does not fall back. The legacy-only profile skips the probe; modern-only refuses a legacy server.
- [x] M3. Cancellation, subscriptions, limits and release pass public consumer tests, including a tool call through `Baikai.Mcp.Tool`. (2026-11-30) A timed-out call is cancelled exactly once and its late reply is dropped. Two concurrent subscriptions are demultiplexed by subscription ID, and each release sends its cancellation. A state-only continuation works. An oversized line and a non-JSON line fail the channel with bounded errors. End of input during a tool call is `Uncertain`, and a denied send writes nothing. After release, zero reads are in flight and the caller's close action ran. `handleStream` works over OS pipes and closing it ends the server's input. `cabal test baikai-mcp`: 160 tests pass.

## Surprises & Discoveries

The July 2026 stdio binding says its wire format works unchanged over any reliable bidirectional byte stream, and that only launch, `stderr` and shutdown are specific to subprocesses. A transport over caller-supplied streams therefore covers stdio without any process code in Baikai. [stdio transport](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio)

Shikigami's hand-written stdio session opens with `initialize` at `2025-06-18` and is documented as a placeholder for this client. A server that supports only the July release rejects it. [Consumer plan](mori://shinzui/shikigami/plans/143-replace-the-interim-stdio-mcp-session-with-the-baikai-client)

C1 had already built what this transport needed: the reply router (`Baikai.Mcp.Internal.Mux`, shared with HTTP+SSE) and the `PlanStreamProbe` connect plan. This plan added only a line reader, a serialized writer and cancellation by notification. Giving `McpStreamConfig` the same field names as `McpServerConfig` made consumers' record updates ambiguous under `DuplicateRecordFields`, so its fields carry a `stream` prefix.

## Decision Log

- **2026-11-30.** Deliver the stream transport as its own plan instead of a milestone of the client core. The remote tool path depends on the whole client core, and a stdio milestone there would delay it.
- **2026-11-30.** Accept streams from the caller and launch nothing. Starting, sandboxing and stopping a server process are host decisions. The client does not restart a server that exits. [Baikai's responsibility boundary](../adr/0005-what-baikai-deliberately-does-not-do.md)
- **2026-11-30 (implementation).** Take a separate `McpStreamConfig` with a `StreamProfile` (`StreamDetect`, `StreamModernOnly`, `StreamLegacyOnly`) instead of reusing the HTTP profile, whose HTTP+SSE case has no meaning on a stream. Fail the whole channel on the first unreadable or oversized line rather than skipping it, because a line boundary can no longer be trusted. Strip a trailing CR and ignore blank lines.

## Outcomes & Retrospective

Completed 2026-11-30 in the unreleased `baikai-mcp` 0.1.0.0 workspace package. `Baikai.Mcp.Transport.Stream` exports `McpStream` and `handleStream`; `Baikai.Mcp.Client` exports `McpStreamConfig`, `mcpStreamConfig`, `StreamProfile`, `connectMcpStream` and `withMcpStream`, which return the same `McpConnection` as HTTP. The two era transcripts are recorded under M2. C9 needs this in a tagged release. No friction met the logging threshold.

## Context and Orientation

The [client core plan](30-mcp-transport-and-json-rpc-client-core.md) creates the `baikai-mcp` package. Its `Baikai.Mcp.Client` module owns the opaque `McpConnection`, configuration, finite limits and a hook that runs before every send. `Baikai.Mcp.Protocol` owns JSON-RPC envelopes, the per-request `_meta` fields, result types, pagination and the bounded continuation of interim results. `Baikai.Mcp.Transport` owns HTTP. The [tool plan](31-mcp-tool-discovery-and-invocation.md) adds `Baikai.Mcp.Tool`. This plan adds `baikai-mcp/src/Baikai/Mcp/Transport/Stream.hs` and one constructor in `Baikai.Mcp.Client`.

Three terms recur. The stdio transport carries one JSON-RPC message per line over a pair of byte streams. A modern server reads the protocol version and client capabilities from each request's `_meta` and has no handshake. A legacy server requires an `initialize` request and an `initialized` notification before anything else. The handle decision explains why a connection is a local resource whichever profile it uses. [Client handle decision](../adr/0031-remote-mcp-connections-are-local-client-handles.md)

## Plan of Work

**M1 — Framing and correlation.** Define `McpStream` as caller-supplied read, write and optional close actions, with a helper that builds one from two `Handle`s. Write each message as one line of compact UTF-8 JSON and never emit an embedded newline. Serialize writers so lines cannot interleave. One reader worker owns the read side. It enforces a line-length limit before decoding, routes a response to the request waiting on its ID and drops a response whose request was cancelled. A line that is not a valid message fails the connection with a bounded error. Run the core's per-send hook before every write. Requests carry the same `_meta` as on HTTP, and there is no header layer.

**M2 — Era detection.** Send `server/discover` first with the preferred modern version. A discovery result means the server is modern, so select a mutually supported implemented version. A recognized modern error such as `-32022` also means modern, so use a version from its `supported` list or report the incompatibility. Any other error, or no reply within the probe timeout, means legacy. Do not key the fallback on one error code. When the configured profile permits it, send `initialize` with an implemented legacy version, check the returned version against the allowlist and send `notifications/initialized`. A configured profile can skip the probe for a known legacy server or forbid the fallback. Keep the detected era for the life of the connection. Answer a legacy server's `ping` request with an empty result and reject every other server-sent request with `-32601`. [Compatibility rules](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning)

**M3 — Lifecycle on a shared channel.** On caller cancellation or timeout, send `notifications/cancelled` with the request ID and ignore a late response. Several `subscriptions/listen` requests can be open at once, so deliver each notification by its `io.modelcontextprotocol/subscriptionId`. Ignore `x-mcp-header` annotations on this transport, as the specification allows, which means the tool module neither validates nor mirrors them here. Use the no-credentials provider, because a stdio server takes credentials from its environment. Interim-result continuation from the core works unchanged. `closeMcp` stops the reader, fails waiting requests and runs the caller's close action if one was supplied. An end of input fails in-flight requests, and a tool call in flight is reported as uncertain. Apply the core's byte and elapsed-time limits. [Cancellation](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/cancellation) · [Subscriptions](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/subscriptions)

## Concrete Steps

Expose the module in `baikai-mcp/baikai-mcp.cabal`, register `McpStreamSpec` in the package suite and run from the repository root:

```bash
nix develop --command cabal build baikai-mcp
nix develop --command cabal test baikai-mcp --test-show-details=direct
```

## Validation and Acceptance

Script two servers over in-memory pipes. The modern one rejects `initialize` and requires `_meta` on every request. The legacy one answers nothing but an error until it has been initialized. With identical caller code, list two pages of tools and call one on each, then assert the method order each server saw. Add a server that never answers the probe and assert the fallback after the timeout, and a modern server that returns `-32022` and assert no fallback. Cancel a slow call and assert the server received `notifications/cancelled` once and that the late response was dropped. Open two subscriptions and assert each receives only its own notifications. Feed an oversized line, a non-JSON line and an early end of input, and assert a bounded error and zero live workers after release. A denied send writes nothing to the stream.

## Idempotence and Recovery

Repeated close is safe and operations on a released connection are refused. The client never restarts a server or replays a call. After a failure the caller starts a new process and opens a new connection, which probes again.

## Interfaces and Dependencies

`Baikai.Mcp.Transport.Stream` exports `McpStream` and the handle helper. `Baikai.Mcp.Client` exports `connectMcpStream` and a bracketed `withMcpStream` that return the same `McpConnection` the HTTP constructors return. The completed [client core](30-mcp-transport-and-json-rpc-client-core.md) and [tool module](31-mcp-tool-discovery-and-invocation.md) are hard prerequisites, the second because acceptance calls a tool through the public API. The first consumer is Shikigami's stdio provider, which needs this transport in a tagged release. [Consumer plan](mori://shinzui/shikigami/plans/143-replace-the-interim-stdio-mcp-session-with-the-baikai-client)
