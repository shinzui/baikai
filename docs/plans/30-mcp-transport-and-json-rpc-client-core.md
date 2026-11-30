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
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-11-30T22:49:07Z
      mode: "implement"
      note: "Implement baikai-mcp client core: modern and legacy HTTP, HTTP+SSE, hooks, bounds, continuation and subscriptions"
---

# MCP transport and JSON-RPC client core

## Purpose / Big Picture

Build `baikai-mcp`, an optional Haskell library for applications that call remote Model Context Protocol servers. A caller acquires a client handle, discovers a server, makes bounded requests and releases the handle on every exit. An in-process HTTP server must exercise both the current protocol and the requested legacy profiles. Tool methods, credentials, resources and prompts have separate owners.

## Progress

- [x] M1. The package builds and its modern and legacy codecs pass wire fixtures. (2026-11-30) `ProtocolSpec`: envelopes, result types, cache hints, the specification's header-encoding table, parameter mirrors, SSE framing split at every byte, and the bounded drain.
- [x] M2. A modern HTTP fixture accepts discovery, returns JSON or SSE and verifies cancellation and version errors. (2026-11-30) `ModernHttpSpec`: the strict stub rejects `initialize` and any header that disagrees with the body. Discovery is identical over JSON and split SSE. The suite covers `-32022`, `-32021`, `-32020`, an unrelated ID, an oversized reply, early EOF, a denied send, a 401 challenge and a redirect, plus continuation. A timed-out call reached the stub once and its stream was closed.
- [x] M3. The legacy Streamable HTTP and two-endpoint HTTP+SSE fixtures complete their own lifecycle. (2026-11-30) `LegacySpec`: `2025-11-25` with a session and `DELETE`, `2025-06-18` without one, session expiry without replay, an era-mismatch refusal, the explicit legacy profile, a ping answered through the hook, and HTTP+SSE including a refused cross-origin message endpoint.
- [x] M4. Public client, bounds, per-request hooks and error handling pass the consumer and cleanup tests. (2026-11-30) `ClientSpec` uses only public modules: one page then a denied second page, a drain, subscriptions with an acknowledged subset, graceful, server-cancelled and dropped ends, timeout and `closeMcp` cleanup, a released handle, hook headers and redaction. `cabal test baikai-mcp`: 74 tests pass.

## Surprises & Discoveries

The earlier plan fixed the client at June 2025 and used `ping` as its acceptance test. July 2026 removed both the handshake and `ping` from modern MCP. The core Baikai library now directly depends on HTTP libraries and exposes transport failure classification. The separate MCP package still gives callers an independent API and release boundary.

The deprecated HTTP+SSE transport and the stdio transport both multiplex every reply over one channel. A single reply router, `Baikai.Mcp.Internal.Mux`, serves both, so C8 needs a reader and a writer but no new correlation logic. The client layer talks to an internal `Binding` record (`Baikai.Mcp.Internal.Binding`) and never to HTTP directly. `ConnectPlan` already includes `PlanStreamProbe`, the stdio probe-with-timeout rule, for C8 to use.

A subscription over HTTP needs no worker thread. The open response is the subscription, and `nextSubscriptionEvent` reads it in the caller's thread. Releasing a listener only closes that response, which is why the timeout and cleanup tests can assert zero open listeners directly.

## Decision Log

- **2026-06-27.** Use a separate package, plain IO, JSON-RPC 2.0 and the existing HTTP client and streaming stack. Preserve support for remote legacy servers.
- **2026-11-30.** Continue state-only interim results inside the core so that tools, resources and prompts share one bounded loop that the host can deny per round. Leave input requests unanswered.
- **2026-11-30.** Select the wire profile before sending an effectful request. Use modern capability discovery as the safe initial request. Keep protocol version, transport and local resource ownership separate. Provide shared pagination and credential hooks here to avoid circular child dependencies.
- **2026-11-30 (implementation).** Report every failure with a `Delivery` of `NotSent`, `Answered` or `Uncertain`, so a caller can tell a refused tool call from one whose reply was lost. Connection-phase failures (`ConnectionFailure`, `ConnectionTimeout`, invalid URL or header, proxy) count as not sent. Every other transport failure, an early end of stream and a timeout count as uncertain. Fold host authorization and credentials into one composable `McpRequestHook`: hooks combine with `<>`, a denial stops the chain, and the hook may not set protocol-controlled headers. A denied continuation round returns the `Unfinished` outcome (`ContinuationDenied`) rather than an error, so all three ways a continuation stops share one typed result. During automatic detection, any JSON-RPC error that is not a modern code, or a 400/404/405 without one, selects the legacy handshake. A 401 or 403, a 5xx, a network failure or a malformed success never does.

## Outcomes & Retrospective

Completed 2026-11-30 as the unreleased `baikai-mcp` 0.1.0.0 workspace package. The public modules are `Baikai.Mcp.Client`, `Baikai.Mcp.Protocol`, `Baikai.Mcp.Transport`, `Baikai.Mcp.Transport.HttpSse` and `Baikai.Mcp.Error`. The internal seams are `Internal.Binding`, `Internal.Http`, `Internal.Mux` and `Internal.Sse`. Publication waits for C2, per the MasterPlan's handoff gate. Discovery as the strict stub observed it, with nothing secret on the wire:

```text
POST /mcp
Content-Type: application/json
Accept: application/json, text/event-stream
MCP-Protocol-Version: 2026-07-28
Mcp-Method: server/discover
{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{},"io.modelcontextprotocol/clientInfo":{"name":"baikai-mcp","version":"0.1.0.0"}}}}
```

A handshake-era trace with a session runs `server/discover` (400, empty body), then `initialize`, `notifications/initialized`, `tools/list` and `DELETE`. The session header appears from the third request on. No friction met the logging threshold.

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
