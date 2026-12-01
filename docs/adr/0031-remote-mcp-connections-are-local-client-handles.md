---
title: Remote MCP connections are local client handles
status: accepted
date: 2026-11-30
---

# Remote MCP connections are local client handles

## Context

The July 2026 MCP release changed the meaning of opening a remote client. Modern requests carry their own version and capabilities, while earlier servers require initialization and may issue a session ID. Tool adapters need one way to call either profile. Agent hosts also need to authorize individual requests, limit discovery and account for uncertain calls. [Versioning and compatibility](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning)

## Decision

The planned optional `baikai-mcp` package owns the wire contract. Its opaque client handle owns local HTTP resources, the selected protocol profile, credentials supplied by the host and bounded cleanup. The modern profile uses stateless Streamable HTTP. The legacy profile owns any negotiated wire session and the deprecated HTTP+SSE transport has its own explicitly selected binding.

Expose individual discovery pages, native tool identities, schemas and rich results. Give the host a check before every network request and a way to abort outstanding work. Discovery describes what a server offers. The host decides which descriptors a particular agent may see and invoke. A failed HTTP response stream can leave a remote action executed with no observable result. The client reports that uncertainty to the owner of the attempt. A server can also answer that a request is unfinished and hand back opaque state. The client continues such a request itself, under a host-set round limit and the same per-request check, and returns to the host any request for input it has no capability to answer.

The same handle runs over a newline-delimited byte stream that the caller supplies, which covers local stdio servers. The caller starts and stops the process behind the stream. The package launches nothing. [Baikai responsibility boundary](0005-what-baikai-deliberately-does-not-do.md)

## Consequences

One adapter can use the same lifecycle across protocol versions. Profile-specific wire fixtures prove that a modern call can succeed without initialization and that a legacy call carries the state its server negotiated. The host can bound or deny each page, preserve an approved schema across a run and avoid replaying an uncertain tool invocation. The provider abstraction needs no MCP-specific execution policy. [Coordinating MasterPlan](../masterplans/6-mcp-support-across-the-agent-stack.md)

## Delivery and the binding seam (2026-11-30)

The client core reports every failure with a delivery state. `NotSent` means nothing reached the server: a hook denial, a released handle, or a connect-phase transport failure. `Answered` means the server returned an error or an HTTP failure status. `Uncertain` means the request may have been processed: a lost or unreadable reply, an early end of stream, or a timeout. An invocation owner can therefore tell a refused tool call from one with an unknown effect without parsing messages. Only `Uncertain` forbids a blind retry.

Protocol policy lives in one client layer: `_meta`, routing headers, the hook, continuation, era detection and cache hints. That layer talks to an internal binding that only moves encoded messages. Request-scoped HTTP is one binding. Multiplexed channels, meaning the deprecated HTTP+SSE stream and caller-owned byte streams, share one reply router. Removing HTTP+SSE deletes one module. Adding stdio adds a reader and a writer and changes no protocol code.

## Credentials ride the request hook (2026-11-30)

Credentials reach an MCP request only through the per-send request hook, and only for the endpoint's own origin. Static credentials are operator references resolved on every send. Delegated OAuth tokens are stored per principal and canonical resource and bound to the issuer and client that issued them. A request without a grant goes out anonymously; the server's challenge starts the authorization flow, which the host drives explicitly. The library never widens scopes or re-authorizes on its own. A host composes its policy hook in front of the credential hook, so a host denial always precedes credential use.

## One outcome rule across the stack (2026-12-01)

When the coordinating MasterPlan finished, the three repositories split the responsibilities as follows:

- Baikai owns the wire and reports delivery.
- Shikumi adapts descriptors under names it owns.
- Shikigami owns declarations, operator bindings, authority and server processes.

A remote call is sent at most once at every layer:

- The client never retries.
- The Shikumi adapter reports every failure other than a completed or tool-reported result as a non-retryable error. An outer retry therefore cannot replay the tool. [Shikumi ADR-18](mori://shinzui/shikumi/okf/adrs/concepts/ADR-18)
- Shikigami decides each send through the request hook before any credential is used. A durable run replays an accepted result without contacting the server.

Stdio and remote bindings in Shikigami share one provider construction over this client. Shikigami still starts, confines and stops the process. The approved-contract rule is in `docs/adr/0065-mcp-provider-revisions-bind-the-approved-tool-contract.md` under `mori://shinzui/shikigami` (the artifact-level URI for Shikigami ADRs is pending). [C7](mori://shinzui/shikigami/plans/142-run-approved-remote-mcp-tools-through-the-existing-declared-tool-provider) · [C9](mori://shinzui/shikigami/plans/143-replace-the-interim-stdio-mcp-session-with-the-baikai-client)

## Supported crypton releases (2026-12-01)

`baikai-mcp` builds with both crypton 1.0 (with `memory`) and crypton 1.1 (with `ram`). Crypton 1.1 moved its byte-array classes to `ram`, and both packages expose the module `Data.ByteArray`. An automatic Cabal flag, `crypton-ram`, therefore selects the pair without any source change. Every release archive is tested against both pairs. The flag can go once the workspace, including `baikai-kit`, accepts crypton 1.1 and the 1.0 pair is no longer supported. 0.1.0.0 had been tested only against the workspace's versions and failed to build for its first consumer, which already used crypton 1.1.
