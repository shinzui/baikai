---
id: 30
slug: mcp-transport-and-json-rpc-client-core
title: "MCP transport and JSON-RPC client core"
kind: exec-plan
created_at: 2026-06-27T17:57:46Z
intention: "intention_01kw53nep1e9kbvq5ebzpjevmr"
master_plan: "docs/masterplans/6-mcp-support-across-the-agent-stack.md"
provenance:
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:39:03Z
      mode: "update"
      note: "Separate modern stateless HTTP from tested legacy profiles and specify shared bounded client hooks."
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-11-30T21:45:40Z
      mode: "update"
      note: "Preserve interim-result state, clarify HTTP cancellation and listener endings, and isolate the deprecated HTTP+SSE binding."
---

# MCP transport and JSON-RPC client core

## Purpose / Big Picture

Build `baikai-mcp`, an optional Haskell library for applications that call remote Model Context Protocol servers. A caller acquires a client handle, discovers a server, makes bounded requests and releases the handle on every exit. An in-process HTTP server must exercise both the current protocol and the requested legacy profiles. Tool methods, credentials, resources and prompts have separate owners.

## Progress

- [ ] M1. The package builds and its modern and legacy codecs pass wire fixtures.
- [ ] M2. A modern HTTP fixture accepts discovery, returns JSON or SSE and verifies cancellation and version errors.
- [ ] M3. The legacy Streamable HTTP and two-endpoint HTTP+SSE fixtures complete their own lifecycle.
- [ ] M4. Public client, bounds, per-request hooks and error handling pass the consumer and cleanup tests.

## Surprises & Discoveries

The earlier plan fixed the client at June 2025 and used `ping` as its acceptance test. July 2026 removed both the handshake and `ping` from modern MCP. The core Baikai library now directly depends on HTTP libraries and exposes transport failure classification. The separate MCP package still gives callers an independent API and release boundary.

## Decision Log

- **2026-06-27.** Use a separate package, plain IO, JSON-RPC 2.0 and the existing HTTP client and streaming stack. Preserve support for remote legacy servers.
- **2026-11-30.** Continue state-only interim results inside the core so that tools, resources and prompts share one bounded loop that the host can deny per round. Leave input requests unanswered.
- **2026-11-30.** Select the wire profile before sending an effectful request. Use modern capability discovery as the safe initial request. Keep protocol version, transport and local resource ownership separate. Provide shared pagination and credential hooks here to avoid circular child dependencies.

## Outcomes & Retrospective

Not started. Record wire transcripts with credentials removed and the public package version when shipped.

## Context and Orientation

The root `cabal.project` lists the workspace packages. Follow an existing library/test stanza, use `baikai/src/Baikai/Url.hs` for host parsing, and reuse the core transport classifier. Create `baikai-mcp/baikai-mcp.cabal`, `baikai-mcp/src/Baikai/Mcp/{Client,Protocol,Transport}.hs` and a test suite under `baikai-mcp/test/`. Core does not import this package. An MCP “connection” owns local IO resources. A legacy server may also assign a wire session. [Client handle decision](../adr/0031-remote-mcp-connections-are-local-client-handles.md) · [URL handling](../adr/0008-one-url-host-parser-and-every-consumer-uses-it.md) · [Transport failure classification](../adr/0011-core-owns-transport-failure-classification.md)

## Plan of Work

**M1 — Wire types.** Register the package in Cabal. Encode a single UTF-8 JSON-RPC 2.0 envelope with a fresh request ID, or a notification without an ID. Reject mismatched IDs, frames with both result and error, malformed JSON and unsupported result discriminators. Modern requests carry `params._meta` with `io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities`. Supply `io.modelcontextprotocol/clientInfo` by default. Decode ordinary `resultType: "complete"` separately from interim `"input_required"`. `tools/call`, `resources/read` and `prompts/get` are the only methods that may return the latter. A server may return `requestState` alone to a client that advertises no capabilities. For that case implement a bounded continuation: send the same method and parameters again with the state echoed byte for byte in `params.requestState`, a new request ID and the same header mirrors. Each round passes the per-send hook, which is told it is a continuation, and counts against the operation's deadline and a host-set round limit whose zero value disables continuation. Use the state only for the request that received it. An interim result that carries `inputRequests` yields a typed unsupported-interaction outcome holding the requests and any state, because this client advertises none of the capabilities needed to answer them. So does a state-only result once the round limit is spent. Reject an interim result that has neither field. [Multi round-trip requests](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/mrtr) Accept missing result type as complete for earlier revisions. Implement discovery's supported versions, server identity, capabilities and modern cache metadata. Unit fixtures for each era must pass. [Base protocol](https://modelcontextprotocol.io/specification/2026-07-28/basic/index) · [Version selection](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning)

**M2 — Modern Streamable HTTP.** Start with `server/discover` on the configured endpoint. Send one POST per request with JSON content type and an Accept header for JSON and SSE. Derive `MCP-Protocol-Version` and `Mcp-Method` from the body. Mirror the tool/prompt name or resource URI to `Mcp-Name` for the three methods that require it, using the specified Base64 sentinel when necessary. Provide the bounded `Mcp-Param-*` header encoder for C2's validated schema annotations. Consume request-scoped SSE notifications, ignore comment heartbeats and finish on the correlated response. Close the body on cancellation. Closing the response is the whole cancellation signal on modern HTTP, so send no `notifications/cancelled`. Modern requests have no session header, GET listener, DELETE teardown or event-ID resumption. An interrupted invocation must return an uncertain outcome to the host. [Streamable HTTP](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http)

**M3 — Compatibility.** Keep an explicit profile table. Test modern `2026-07-28`, handshake-era Streamable HTTP (`2025-11-25` and the original `2025-06-18` target), and explicitly configured HTTP+SSE (`2024-11-05`). For automatic Streamable HTTP detection, interpret a modern discovery 400 according to its body. Recognized modern errors such as `-32020`, `-32021` and `-32022` stay modern. For version mismatch choose only an implemented, mutually supported modern version or report the incompatibility. An unrecognized/empty 400 may trigger the legacy handshake when the configured profile permits it. A credential challenge, network failure or malformed success never authorizes a downgrade. An explicitly legacy endpoint skips the modern probe.

On handshake-era connections send `initialize`, check the returned version against the implemented allowlist, then send `notifications/initialized`. Echo any issued session ID and negotiated version on subsequent Streamable HTTP requests, handle expiry (404) without replaying an invocation, and attempt session deletion when applicable. On historical HTTP+SSE, GET the event stream, validate the advertised POST endpoint against the configured origin before sending credentials, and correlate replies on the stream. Fixture both session-ID presence and absence. The July release lists HTTP+SSE as Deprecated and eligible for removal three months after its lifecycle policy becomes final. Keep this binding in its own module and fixtures so it can be removed without touching the other profiles. [Deprecated features](https://modelcontextprotocol.io/specification/2026-07-28/deprecated) · [2025-11-25 transport](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) · [2025-06-18 transport](https://modelcontextprotocol.io/specification/2025-06-18/basic/transports) · [Original HTTP+SSE binding](https://modelcontextprotocol.io/specification/2024-11-05/basic/transports)

**M4 — Public lifecycle and bounded requests.** Export `McpServerConfig`, opaque `McpConnection`, `connectMcp`, `closeMcp` and bracketed `withMcpConnection` from `Baikai.Mcp.Client`. Configuration contains a non-secret server identity, endpoint, profile and finite limits. Supply a no-credentials default and a request hook that can resolve credentials and refuse IO before each actual send, including discovery, compatibility probes and repeated pages. C3 implements the credential provider via this seam. Keep the authorized endpoint fixed across redirects. Return bounded error details with HTTP status, challenge metadata or JSON-RPC code available to callers. Keep raw headers, bodies and tokens out of rendered errors. Propagate asynchronous cancellation. Apply response/frame/total-byte and elapsed-time limits while reading. Release partially acquired resources on exceptions and close or abort owned bodies/workers within the caller's deadline.

Expose opaque cursors, a page with items/next cursor and cache metadata, and a bounded drain with repeated-cursor, count, byte and deadline guards from `Baikai.Mcp.Protocol`. Defer shared caches. Support a bracketed modern `subscriptions/listen` POST for callers opting into change events, including acknowledgment/subscription ID filtering and cancellation. Report the acknowledged filter to the caller, since the server may honor only a subset of the requested notification types. Distinguish a graceful end, where the server answers the listen request with a completion result or sends `notifications/cancelled` for it, from a stream that closes without either. Keep legacy notification delivery profile-specific. Verify a public-only test consumer can fetch one page, deny the next before transmission, and release a listener independently of ordinary calls. [Subscription streams](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/subscriptions)

## Concrete Steps

From the repository root, after registering the package and tests, run:

```bash
nix develop --command cabal build baikai-mcp
nix develop --command cabal test baikai-mcp --test-show-details=direct
nix flake check
```

## Validation and Acceptance

Drive a modern loopback stub that rejects `initialize` and checks headers against the body. Obtain the same discovery result over JSON and split SSE frames. Verify an unsupported version, missing client capability, header mismatch, unrelated ID, oversized response, early EOF and denied request. Serve a result that needs two state-only rounds and assert three requests with distinct IDs, the exact state echoed and identical parameters. Assert that a denied second round, a spent round limit and a result with input requests each stop with the typed outcome and no further send. Assert an interrupted call reached the stub at most once. Exercise each legacy branch against its own stub and assert method order, version, endpoint and cleanup. A test timeout must leave zero active listeners/readers. Passing these traces, including an era mismatch refusal, establishes the transport handoff.

## Idempotence and Recovery

Bracket acquisition and make repeated close safe. Reject operations on a released handle. Reconnect only under caller policy. A transport exception or loss of the reply leaves execution of a remote tool uncertain. No client cleanup compensates for its effects.

## Interfaces and Dependencies

The public API uses IO. Protocol defines the shared result/error and page vocabulary. Transport owns HTTP headers, including encoding checked parameter mirrors. Client owns the lifecycle, per-send hook and negotiated profile visible to feature modules. The core suite owns the common stub. Later plans extend the same package and add targeted fixtures. Look up dependency sources with Mori and verify registry releases and tags before setting bounds. [Stream transport](106-mcp-stream-transport-for-caller-owned-stdio-servers.md) · [Tool consumer](31-mcp-tool-discovery-and-invocation.md) · [Credential provider](32-mcp-authentication-headers-tokens-and-oauth.md) · [Resource and prompt consumer](33-mcp-resources-and-prompts.md)
