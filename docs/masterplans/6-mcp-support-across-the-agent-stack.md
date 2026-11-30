---
id: 6
slug: mcp-support-across-the-agent-stack
title: "MCP support across the agent stack"
kind: master-plan
created_at: 2026-06-27T17:57:38Z
intention: "intention_01kw53nehwen9v95r1bw217p8n"
provenance:
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:39:03Z
      mode: "update"
      note: "Retarget remote MCP to the July release and reconcile the shipped stdio consumer, release gates and successor."
---

# MCP support across the agent stack

## Vision & Scope

An agent author requests an approved tool by server and tool name. The operator binds that server to a remote Model Context Protocol (MCP) endpoint. During a Skill run, the model can call the tool and use its result on the next turn. An application using Baikai directly can also list and read resources and retrieve prompt templates. Putting those resources or prompts into an agent's context is a separate host decision.

The target is **MCP 2026-07-28**, the current released specification checked on 2026-11-30 (upstream tag `5f5440bb26a62e2cf3440b92da5a667efa03b267`). Modern Streamable HTTP sends independent JSON-RPC requests to one endpoint. A request can receive JSON or a request-scoped Server-Sent Events (SSE) stream. The protocol version and client capabilities travel on each request. A client may use `server/discover` to learn what the server offers. Consequently a Baikai “connection” means local ownership of the endpoint, HTTP resources, credentials and limits. Only legacy profiles perform an initialization handshake or track a server-issued session. [Released specification](https://modelcontextprotocol.io/specification/2026-07-28) · [Changes since 2025-11-25](https://modelcontextprotocol.io/specification/2026-07-28/changelog) · [Versioning and compatibility](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning)

The planned package is a remote client. It retains the previously requested compatibility with handshake-era servers and the deprecated two-endpoint HTTP+SSE transport. Stdio is a standard MCP transport and already has a local consumer described below. Launching subprocesses in Baikai, hosting servers, implementing roots/sampling/elicitation, and adding Tasks or Apps extensions are outside this delivery. The client advertises only implemented capabilities. A modern result requiring further input must surface as such to the caller.

### What changes on the wire

| Surface | What an implementation must account for |
|---------|-----------------------------------------|
| Transport | Each POST mirrors its protocol version and method into HTTP headers. Tool calls, resource reads and prompt gets also mirror their name or URI. Modern SSE replies belong to a request. A broken reply to a tool call can leave its outcome unknown. [Streamable HTTP](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http) |
| Discovery and updates | Modern discover/list results and resource reads carry `ttlMs` and `cacheScope`. The client can read fresh. An opt-in `subscriptions/listen` POST delivers acknowledged change notifications. A notification cannot change the schemas already approved for a run. [Release changes](https://modelcontextprotocol.io/specification/2026-07-28/changelog) · [Subscriptions](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/subscriptions) |
| Tools | Preserve JSON Schema 2020-12 and structured results of any JSON type, including null. Valid `x-mcp-header` annotations affect the actual HTTP call. Decode a completed result, a tool's `isError`, and an interim `input_required` result distinctly. [Tools](https://modelcontextprotocol.io/specification/2026-07-28/server/tools) |
| Credentials | Use pre-registered clients when available and Client ID Metadata Documents for supported new registrations. Dynamic registration is a legacy fallback. Validate the callback issuer before exchanging the code and bind credentials to their issuing server and intended use. [Authorization](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization) · [Client registration](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration) |

## Decomposition Strategy

C1 owns the wire protocol common to every feature. C2 owns tools, C3 owns HTTP credentials, and C4 owns resources and prompts. C5 translates remote tools for the Shikumi tool registry. The historical C6 declaration work was superseded in the consumer. C7 qualifies remote tools on the declaration and operator binding that Shikigami actually ships. This keeps a protocol release, an adapter release and a working consumer independently verifiable.

## Exec-Plan Registry

Hard dependencies refer to completed whole plans unless a release is named explicitly. C6 is retained for history. C7 is the replacement for the remote part of the original goal.

| ID | Deliverable and owner | Hard prerequisites | Status |
|----|-----------------------|--------------------|--------|
| C1 | [Baikai remote transport and client](../plans/30-mcp-transport-and-json-rpc-client-core.md) | None | Not Started |
| C2 | [Baikai tool discovery and invocation](../plans/31-mcp-tool-discovery-and-invocation.md) | C1 | Not Started |
| C3 | [Baikai static credentials and OAuth](../plans/32-mcp-authentication-headers-tokens-and-oauth.md) | C1 | Not Started |
| C4 | [Baikai resources and prompts](../plans/33-mcp-resources-and-prompts.md) | C1 | Not Started |
| C5 | [Shikumi MCP tool adapter](mori://shinzui/shikumi/plans/30-mcp-to-tool-adapter-surfacing-mcp-tools-into-the-registry) | Released C1 and C2 APIs, [Shikumi rich tool output](mori://shinzui/shikumi/plans/54-add-structured-resumable-react-history) (delivered) | Not Started |
| C6 | [Original Shikigami declaration and runner plan](mori://shinzui/shikigami/plans/12-per-agent-mcp-server-declaration-in-agent-dhall) | Superseded by [declared tools](mori://shinzui/shikigami/plans/128-let-agents-declare-cli-tools-and-mcp-servers-with-authority-attached-to-the-declaration) | Cancelled |
| C7 | [Shikigami remote declared-tool provider](mori://shinzui/shikigami/plans/142-run-approved-remote-mcp-tools-through-the-existing-declared-tool-provider) | Released C1–C3 and C5, existing declared tools | Not Started |

## Dependency Graph

C1 → C2 → C5 → C7 is the tool path. C1 → C3 → C7 supplies authenticated requests. C1 → C4 finishes independently of the agent work. C1 supplies the credential hook and pagination types, so these three Baikai feature plans can proceed independently after C1. C5 can use an anonymous server for its acceptance run. C7 requires the released authentication contract as its operator binding must support a protected endpoint.

Before choosing dependency bounds, the producer and consumer verify Hackage source and peeled upstream tags for the exact public modules. Publication is a handoff gate: after C1/C2 pass their wire tests, qualify the public tool API from an isolated package archive, tag and publish it before C5 consumes it. C3 can ship with that release or a later one. C5 publishes its tested adapter before C7 selects it. The first cross-repository test belongs to C5 and runs one real C2 descriptor through dynamic dispatch. The final test belongs to C7 and runs one approved observation through the actual Skill path. Neither test needs a hosted server or production credentials.

## Integration Points

| Owner | Shared contract | Consumer check |
|-------|-----------------|----------------|
| C1, proposed `baikai-mcp` package | `Baikai.Mcp.Client` owns the opaque `McpConnection`, configuration, request correlation, release/abort and per-request hooks. `Protocol` owns envelopes, pagination, result and cache metadata. `Transport` owns HTTP/SSE framing, routing headers and bounds. | C2 and C4 send single pages under a caller's limits. C3 decorates the exact outgoing request. The host can deny a page before any IO. |
| C2, `Baikai.Mcp.Tool` | Native names, input/output schemas, single-page and bounded all-page listing, descriptor-bound invocation and preserved result blocks, structured JSON and error flag. | C5 adapts an echo descriptor and sees the native name, arguments and a structured-only result. An interrupted call has an uncertain outcome and is never automatically replayed. |
| C3, `Baikai.Mcp.Auth` | Operator credential references resolve at the HTTP boundary. Static headers/bearer and delegated OAuth supply credentials scoped to the protected resource and issuer. | C7 distinguishes an operator grant from possession of an access token. Denied operations produce zero remote calls. |
| C4, `Baikai.Mcp.Resource` and `Baikai.Mcp.Prompt` | Resource/template/prompt pages use C1 pagination. Read/get preserve content, MIME type, URI and role for host-controlled projection. | A library caller can read text and binary data and retrieve a multi-message prompt. |
| C5, Shikumi adapter | The standalone registry tracks exact ownership of `mcp__<server>__<tool>` names and rejects collisions before replacement. It also exposes native descriptors and a single-tool adapter. | C7 chooses approved descriptors and keeps the host's logical name and `overlay__*` naming rule. Refresh cannot change an admitted run's tool schema. |
| C7, Shikigami operator binding | The existing declaration names a server and approved tools. Endpoint, approved schema, transport and credential resolution belong to the operator. | Under a bounded lease, qualify authorized discovery, schema drift, a call, its result and cleanup on success, denial and cancellation. Verify the existing stdio path still works. |

For the rationale behind transport ownership, error classification and retry policy, see [remote MCP clients](../adr/0031-remote-mcp-connections-are-local-client-handles.md), [transport failures](../adr/0011-core-owns-transport-failure-classification.md) and [Baikai's responsibility boundary](../adr/0005-what-baikai-deliberately-does-not-do.md).

## Progress

As of 2026-11-30, six active delivery plans are unstarted and the original C6 is cancelled. C1 is ready to pick up. The package is absent from `cabal.project` and Hackage. Baikai 0.11.0.0 and Shikumi Tools 0.4.2.2 expose no MCP client or adapter, respectively. Shikumi already has generic dynamic dispatch and rich results. The Mori registry currently resolves the project and capability handles but misses some plan handles. The registry rows were verified directly in the owning checkouts. Both the tagged MCP producer APIs and their adoption in a released consumer dependency set are outstanding. [Baikai release request](../improvement-requests/ship-the-mcp-client-tool-and-authentication-contracts.md) · [Shikumi adapter request](mori://shinzui/shikumi/okf/improvement-requests/concepts/IR-1)

## Surprises & Discoveries

Shikigami already demonstrates a Skill calling an approved local Git tool, rejecting schema drift and rendering MCP configuration for coding agents. Its interim `McpSession` discovers and calls over stdio. These are reusable declaration, binding and dispatch tests. Remote HTTP, OAuth and use of the public Shikumi adapter still need their own proof. The later supersession decision explains why the historical child has unchecked milestones. [Shikigami kernel MasterPlan](mori://shinzui/shikigami/masterplans/22-rebuild-shikigami-as-a-kernel-where-use-cases-are-declared-not-coded) · [Declared tools capability and evidence](mori://shinzui/shikigami/okf/capabilities/concepts/CAP-35)

## Decision Log

- **2026-06-27.** Place the reusable MCP client in the Baikai repository, adaptation in Shikumi and declarations in Shikigami. Keep resources and prompts in the library and off the tool-execution critical path.
- **2026-11-30.** Use the July release for new endpoints. Give legacy compatibility separate fixtures. C1 owns the shared transport, pagination and credential hooks so downstream plans agree on the package and IO boundary.
- **2026-11-30.** Recognize the consumer's supersession of C6 and scope C7 to remote adoption of its existing declared-tool surface. Require released auth and adapter APIs for that acceptance. Keep the standalone registry name and the Skill-facing overlay name distinct.

## Outcomes & Retrospective

The November review reconciled the six original plans against the release and all three working trees. Implementation outcomes begin with C1's loopback wire tests.

Revision (2026-11-30). Updated the protocol baseline, reconciled the shipped stdio consumer and replaced the obsolete remote integration path.
