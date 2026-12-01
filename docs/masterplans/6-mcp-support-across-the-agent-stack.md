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
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-11-30T21:45:40Z
      mode: "update"
      note: "Verify the July 2026 baseline against the released text and add interim-result scope, HTTP cancellation, deprecation timetable and the stdio era gap."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-11-30T22:49:17Z
      mode: "implement"
      note: "Implement Baikai children in registry order and update registry, progress and cross-plan discoveries"
---

# MCP support across the agent stack

## Vision & Scope

An agent author requests an approved tool by server and tool name. The operator binds that server to a remote Model Context Protocol (MCP) endpoint. During a Skill run, the model can call the tool and use its result on the next turn. An application using Baikai directly can also list and read resources and retrieve prompt templates. Putting those resources or prompts into an agent's context is a separate host decision.

The target is **MCP 2026-07-28**, the current released specification checked on 2026-11-30 (upstream tag `5f5440bb26a62e2cf3440b92da5a667efa03b267`). Modern Streamable HTTP sends independent JSON-RPC requests to one endpoint. A request can receive JSON or a request-scoped Server-Sent Events (SSE) stream. The protocol version and client capabilities travel on each request. A client may use `server/discover` to learn what the server offers. Consequently a Baikai “connection” means local ownership of the endpoint, HTTP resources, credentials and limits. Only legacy profiles perform an initialization handshake or track a server-issued session. The published pages have received editorial errata since the tag, most recently on 2026-11-24, and none of them changes a client requirement this plan relies on. The unreleased draft so far moves the Client ID Metadata Document reference from draft 00 to draft 03 and restores an optional `_meta` field on input-request types. [Released specification](https://modelcontextprotocol.io/specification/2026-07-28) · [Changes since 2025-11-25](https://modelcontextprotocol.io/specification/2026-07-28/changelog) · [Versioning and compatibility](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning)

The planned package is first a remote client. It retains the previously requested compatibility with handshake-era servers and the deprecated two-endpoint HTTP+SSE transport. The release's [deprecation registry](https://modelcontextprotocol.io/specification/2026-07-28/deprecated) makes HTTP+SSE eligible for removal three months after the feature lifecycle policy (SEP-2596) becomes final, so that profile stays explicitly configured and separable from the rest of C1. Dynamic Client Registration, Roots, Sampling and Logging are also Deprecated and become eligible for removal in the first revision released on or after 2027-07-28. Stdio is a standard MCP transport with a local consumer in Shikigami that still speaks only the handshake. The package therefore also runs over a caller-supplied byte stream, and Shikigami's stdio provider moves onto it once released. Launching subprocesses in Baikai, hosting servers, implementing roots/sampling/elicitation, and adding Tasks or Apps extensions are outside this delivery. The client advertises only implemented capabilities.

A modern `tools/call`, `resources/read` or `prompts/get` can answer with an interim `input_required` result in place of a final one. When the result carries only an opaque `requestState`, the client retries the request with that state under a host-set round limit, and each retry is a new send the host can deny. When it carries input requests, which need capabilities this client does not advertise, the client returns it to the caller unanswered. [Multi round-trip requests](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/mrtr)

### What changes on the wire

| Surface | What an implementation must account for |
|---------|-----------------------------------------|
| Transport | Each POST mirrors its protocol version and method into HTTP headers. Tool calls, resource reads and prompt gets also mirror their name or URI. Modern SSE replies belong to a request and cannot be resumed. Closing the response cancels the request, and no `notifications/cancelled` is sent over HTTP. A broken reply to a tool call can leave its outcome unknown. Any re-issue is a new request with a new ID that the host must authorize. [Streamable HTTP](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http) |
| Discovery and updates | Modern discover/list results and resource reads carry `ttlMs` and `cacheScope`. The client can read fresh. An opt-in `subscriptions/listen` POST delivers acknowledged change notifications. The acknowledgment names the subset of requested types the server will honor. A notification cannot change the schemas already approved for a run. [Release changes](https://modelcontextprotocol.io/specification/2026-07-28/changelog) · [Subscriptions](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/subscriptions) |
| Tools | Preserve JSON Schema 2020-12 and structured results of any JSON type, including null. Valid `x-mcp-header` annotations affect the actual HTTP call. Decode a completed result, a tool's `isError`, and an interim `input_required` result distinctly. A `-32020` header-mismatch rejection means the server refused the call and the descriptor may have changed. Report it as schema drift for the host to resolve. [Tools](https://modelcontextprotocol.io/specification/2026-07-28/server/tools) |
| Interim results | Tool calls, resource reads and prompt gets may return `input_required` with input requests, an opaque `requestState`, or both. A server may send state alone to a client that advertises no capabilities. A retry repeats the original parameters, echoes the state exactly and uses a new request ID. These results and the results of their retries are never cached. [Multi round-trip requests](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/mrtr) · [Caching](https://modelcontextprotocol.io/specification/2026-07-28/server/utilities/caching) |
| Credentials | Use pre-registered clients when available and Client ID Metadata Documents for supported new registrations. Dynamic registration is a legacy fallback. Validate the callback issuer before exchanging the code and bind credentials to their issuing server and intended use. [Authorization](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization) · [Client registration](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration) |

## Decomposition Strategy

C1 owns the wire protocol common to every feature. C2 owns tools, C3 owns HTTP credentials, and C4 owns resources and prompts. C5 translates remote tools for the Shikumi tool registry. The historical C6 declaration work was superseded in the consumer. C7 qualifies remote tools on the declaration and operator binding that Shikigami actually ships. C8 carries the same client over a caller-owned stdio stream, and C9 moves Shikigami's stdio provider onto it. C8 is separate from C1 so that stdio work cannot delay the remote path. This keeps a protocol release, an adapter release and a working consumer independently verifiable.

## Exec-Plan Registry

Hard dependencies refer to completed whole plans unless a release is named explicitly. C6 is retained for history. C7 is the replacement for the remote part of the original goal.

| ID | Deliverable and owner | Hard prerequisites | Status |
|----|-----------------------|--------------------|--------|
| C1 | [Baikai remote transport and client](../plans/30-mcp-transport-and-json-rpc-client-core.md) | None | Complete |
| C2 | [Baikai tool discovery and invocation](../plans/31-mcp-tool-discovery-and-invocation.md) | C1 | Complete |
| C3 | [Baikai static credentials and OAuth](../plans/32-mcp-authentication-headers-tokens-and-oauth.md) | C1 | Complete |
| C4 | [Baikai resources and prompts](../plans/33-mcp-resources-and-prompts.md) | C1 | Complete |
| C5 | [Shikumi MCP tool adapter](mori://shinzui/shikumi/plans/30-mcp-to-tool-adapter-surfacing-mcp-tools-into-the-registry) | Released C1 and C2 APIs, [Shikumi rich tool output](mori://shinzui/shikumi/plans/54-add-structured-resumable-react-history) (delivered) | Complete |
| C6 | [Original Shikigami declaration and runner plan](mori://shinzui/shikigami/plans/12-per-agent-mcp-server-declaration-in-agent-dhall) | Superseded by [declared tools](mori://shinzui/shikigami/plans/128-let-agents-declare-cli-tools-and-mcp-servers-with-authority-attached-to-the-declaration) | Cancelled |
| C7 | [Shikigami remote declared-tool provider](mori://shinzui/shikigami/plans/142-run-approved-remote-mcp-tools-through-the-existing-declared-tool-provider) | Released C1–C3 and C5, existing declared tools | Complete |
| C8 | [Baikai stream transport for caller-owned stdio servers](../plans/106-mcp-stream-transport-for-caller-owned-stdio-servers.md) | C1, C2 | Complete |
| C9 | [Shikigami stdio provider on the Baikai client](mori://shinzui/shikigami/plans/143-replace-the-interim-stdio-mcp-session-with-the-baikai-client) | Released C8, C7 | Complete |

## Dependency Graph

C1 → C2 → C5 → C7 is the tool path. C1 → C3 → C7 supplies authenticated requests. C1 → C4 finishes independently of the agent work. C1 supplies the credential hook and pagination types, so these three Baikai feature plans can proceed independently after C1. C5 can use an anonymous server for its acceptance run. C7 requires the released authentication contract as its operator binding must support a protected endpoint. C1 → C2 → C8 → C9 is the stdio path. C8 needs C2 because its acceptance calls a tool, and it can ship in a later release than the one C5 consumes. C9 waits for C7 so that stdio and remote bindings share one provider construction.

Before choosing dependency bounds, the producer and consumer verify Hackage source and peeled upstream tags for the exact public modules. Publication is a handoff gate: after C1/C2 pass their wire tests, qualify the public tool API from an isolated package archive, tag and publish it before C5 consumes it. C3 can ship with that release or a later one. C5 publishes its tested adapter before C7 selects it. The first cross-repository test belongs to C5 and runs one real C2 descriptor through dynamic dispatch. The final test belongs to C7 and runs one approved observation through the actual Skill path. Neither test needs a hosted server or production credentials.

## Integration Points

| Owner | Shared contract | Consumer check |
|-------|-----------------|----------------|
| C1, proposed `baikai-mcp` package | `Baikai.Mcp.Client` owns the opaque `McpConnection`, configuration, request correlation, release/abort and per-request hooks. `Protocol` owns envelopes, pagination, result and cache metadata, including the bounded continuation of state-only interim results and the typed outcome for those that carry input requests. `Transport` owns HTTP/SSE framing, routing headers and bounds. | C2 and C4 send single pages under a caller's limits. C3 decorates the exact outgoing request. The host can deny a page before any IO. |
| C2, `Baikai.Mcp.Tool` | Native names, input/output schemas, single-page and bounded all-page listing, descriptor-bound invocation and preserved result blocks, structured JSON and error flag. | C5 adapts an echo descriptor and sees the native name, arguments and a structured-only result. An interrupted call has an uncertain outcome and is never automatically replayed. |
| C3, `Baikai.Mcp.Auth` | Operator credential references resolve at the HTTP boundary. Static headers/bearer and delegated OAuth supply credentials scoped to the protected resource and issuer. | C7 distinguishes an operator grant from possession of an access token. Denied operations produce zero remote calls. |
| C4, `Baikai.Mcp.Resource` and `Baikai.Mcp.Prompt` | Resource/template/prompt pages use C1 pagination. Read/get preserve content, MIME type, URI and role for host-controlled projection. | A library caller can read text and binary data and retrieve a multi-message prompt. A state-only interim read or get completes through C1's continuation. |
| C5, Shikumi adapter | The standalone registry tracks exact ownership of `mcp__<server>__<tool>` names and rejects collisions before replacement. It also exposes native descriptors and a single-tool adapter. | C7 chooses approved descriptors and keeps the host's logical name and `overlay__*` naming rule. Refresh cannot change an admitted run's tool schema. |
| C8, `Baikai.Mcp.Transport.Stream` | Newline-delimited framing over caller-supplied streams, the `server/discover` probe with handshake fallback, cancellation by notification and subscription routing on one channel. It returns the same `McpConnection` as HTTP. | C9 keeps process start and shutdown, hands over the pipes, and reaches a modern-only and a handshake-era fixture with the same code. |
| C7, Shikigami operator binding | The existing declaration names a server and approved tools. Endpoint, approved schema, transport and credential resolution belong to the operator. | Under a bounded lease, qualify authorized discovery, schema drift, a call, its result and cleanup on success, denial and cancellation. Verify the existing stdio path still works against a handshake-era server. C9 adds the modern profile. |

For the rationale behind transport ownership, error classification and retry policy, see [remote MCP clients](../adr/0031-remote-mcp-connections-are-local-client-handles.md), [transport failures](../adr/0011-core-owns-transport-failure-classification.md) and [Baikai's responsibility boundary](../adr/0005-what-baikai-deliberately-does-not-do.md).

## Progress

As of 2026-11-30, every Baikai child (C1–C4 and C8) is complete and released as `baikai-mcp` 0.1.0.0, registered in `cabal.project` and `mori.dhall` and documented in [MCP Client](../user/mcp-client.md). The publication gate has passed. `cabal check` is clean, the `cabal sdist` archive builds in an isolated project against Hackage `baikai` 0.11.0.0 with all 160 tests passing, and the archive is tagged `baikai-mcp-0.1.0.0` and published at https://hackage.haskell.org/package/baikai-mcp-0.1.0.0. On 2026-12-01, `baikai-mcp` 0.1.0.1 (tag `baikai-mcp-0.1.0.1`) added support for crypton 1.1, which moved its byte-array classes from `memory` to `ram`. It has no API change, and its archive passes all 160 tests against both pairs. C5 is complete: `Shikumi.Tool.Mcp` shipped in `shikumi-tools` 0.5.0.0 on Hackage (tag `shikumi-tools-0.5.0.0`, Shikumi ADR-18 and CAP-47). All 180 package tests pass, three of them over a real `baikai-mcp` connection. C7 is complete in Shikigami commits `c5329050` and `e848564f`, which are local and not yet pushed. They pin released `baikai-mcp` 0.1.0.1 (with crypton 1.1 and ram), `shikumi-tools` 0.5.0.0 and Baikai 0.11 without overrides. In that work, a durable Skill replays its accepted remote result with the endpoint offline across the full Postgres suite (563 of 563). An edited binding or a revoked grant sends zero calls. A live `mcp-server-git` stdio regression ran one approved Skill call. C9 is complete in Shikigami commit `b3cb6342`, also local and unpushed. It replaces the interim stdio session with `connectMcpStream` from `baikai-mcp` 0.1.0.1, so stdio bindings reach servers of either protocol era and share one provider construction with remote bindings. C6 is cancelled. Every child is Complete or Cancelled, and the initiative is complete. [Baikai release request](../improvement-requests/ship-the-mcp-client-tool-and-authentication-contracts.md) · [Shikumi adapter request](mori://shinzui/shikumi/okf/improvement-requests/concepts/IR-1)

## Surprises & Discoveries

Shikigami already demonstrates a Skill calling an approved local Git tool, rejecting schema drift and rendering MCP configuration for coding agents. Its interim `McpSession` discovers and calls over stdio. These are reusable declaration, binding and dispatch tests. Remote HTTP, OAuth and use of the public Shikumi adapter still need their own proof. The later supersession decision explains why the historical child has unchecked milestones. [Shikigami kernel MasterPlan](mori://shinzui/shikigami/masterplans/22-rebuild-shikigami-as-a-kernel-where-use-cases-are-declared-not-coded) · [Declared tools capability and evidence](mori://shinzui/shikigami/okf/capabilities/concepts/CAP-35)

The interim stdio session opens with `initialize` at protocol version `2025-06-18`, which makes it a legacy client. The July release's compatibility matrix says a legacy client fails against a modern-only server, and the stdio binding asks dual-era clients to probe with `server/discover` before falling back to `initialize`. Remote work in C1–C7 does not change that session, so C8 and C9 own the fix. The session already reports the server's own error text when `initialize` is rejected, and its module header says it exists so that Baikai's client can replace it. The session lives in `shikigami-core/local-host/Shikigami/Capability/Mcp/Local.hs` under `mori://shinzui/shikigami` (the artifact-level URI for source files is pending). [Stdio compatibility](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio) · [Compatibility matrix](https://modelcontextprotocol.io/specification/2026-07-28/basic/versioning)

C1 routes every reply through an internal binding seam, and its multiplexed reply router (`Baikai.Mcp.Internal.Mux`) already serves the deprecated HTTP+SSE stream. C8 therefore reuses the router and the `PlanStreamProbe` connect plan instead of building its own correlation. C1 also reports each failure's delivery as `NotSent`, `Answered` or `Uncertain`. C2's uncertain-outcome rule and C5's replay policy can key on that field rather than on error kinds. [ADR 0031 amendment](../adr/0031-remote-mcp-connections-are-local-client-handles.md)

C5 found that Shikumi's dispatch turned every non-infrastructure error a dynamic tool threw into a model-visible "tool failed" observation, which would have invited the model to repeat an uncertain remote call. Shikumi dynamic tools now carry an error policy, which is a breaking `shikumi-tools` 0.5.0.0. The adapter raises its own non-retryable error rather than the client's underlying transport error, because a retryable category would let an outer retry replay the tool. For C7: the consumer binds approved descriptors with `mcpToolNamed` under its own names, and can wrap `callTool` in its own closure to choose a different outcome policy. Shikigami initially pinned `shikumi-tools ==0.4.2.1` and adopted 0.5.0.0 in C7. [Shikumi ADR-18](mori://shinzui/shikumi/okf/adrs/concepts/ADR-18) · [C5 plan](mori://shinzui/shikumi/plans/30-mcp-to-tool-adapter-surfacing-mcp-tools-into-the-registry)

C7 found two release-time incompatibilities outside the plan's interfaces. `baikai-mcp` 0.1.0.0 did not build with crypton 1.1, whose byte-array classes moved from `memory` to `ram`; 0.1.0.1 fixed it with an automatic Cabal flag ([FRIC-133](mori://shinzui/shikigami/okf/friction-log/concepts/FRIC-133), resolved). Kioku 0.14.0.0 caps Baikai below 0.11, so Shikigami keeps a scoped `allow-newer` on `kioku-core` ([FRIC-134](mori://shinzui/shikigami/okf/friction-log/concepts/FRIC-134), open until a Kioku release widens the bound). Lesson: before publishing, qualify each archive against the newest Hackage versions of its transitive dependencies, not just the workspace's freeze. C7 also recorded that a denied durable overlay invocation is parked as unresolved rather than refused. That gap predates this initiative, affects every overlay tool, sends nothing, and is left to a Shikigami follow-up. [C7 plan](mori://shinzui/shikigami/plans/142-run-approved-remote-mcp-tools-through-the-existing-declared-tool-provider)

## Decision Log

- **2026-06-27.** Place the reusable MCP client in the Baikai repository, adaptation in Shikumi and declarations in Shikigami. Keep resources and prompts in the library and off the tool-execution critical path.
- **2026-11-30.** Use the July release for new endpoints. Give legacy compatibility separate fixtures. C1 owns the shared transport, pagination and credential hooks so downstream plans agree on the package and IO boundary.
- **2026-11-30.** Recognize the consumer's supersession of C6 and scope C7 to remote adoption of its existing declared-tool surface. Require released auth and adapter APIs for that acceptance. Keep the standalone registry name and the Skill-facing overlay name distinct.
- **2026-11-30.** Keep the July release as the target after re-reading it at the upstream tag and checking the draft; no newer revision exists. Handle interim `input_required` results from all three methods that allow them. Retry a state-only result inside C1 under a round limit and the per-send hook, because the server has said the request is unfinished and the retry needs no capability. Return a result with input requests to the caller, because answering it needs capabilities this client does not advertise. Treat a header-mismatch rejection as descriptor drift and skip the automatic relist-and-retry the specification suggests, so an approved schema cannot change during a run. Keep HTTP+SSE support despite its removal eligibility because it was requested, and keep it separable so it can be dropped without touching the other profiles. Close the Shikigami stdio era gap by replacing its interim session with the shared client. Add C8 for a stream transport over caller-supplied streams and C9 for the consumer, and keep C7 scoped to remote adoption.

## Outcomes & Retrospective

**Completed 2026-12-01.** Released packages:

- `baikai-mcp` 0.1.0.0, and 0.1.0.1, which adds support for crypton 1.1.
- `shikumi-tools` 0.5.0.0.

Shikigami adopted both in three local commits (`c5329050`, `e848564f`, `b3cb6342`) that wait on its user's push. As a result:

- A Skill can call an operator-approved tool on a remote HTTPS MCP server. It uses the declaration syntax it already used for stdio.
- A durable run replays the accepted result with the endpoint offline.
- Stdio servers of either protocol era now work. Live `mcp-server-git` v2026.11.27 negotiated 2026-07-28, while v2026.6.16 fell back to 2025-11-25.
- Applications can use resources, prompts, static credentials and delegated OAuth directly from `baikai-mcp`. No consumer puts them into an agent's context yet.

Compared with the original purpose, only the Skill-facing use of resources and prompts, and delegated OAuth in Shikigami, remain. Both were outside the children's acceptance criteria.

What worked:

- **Delivery states.** Reporting delivery (`NotSent`, `Answered`, `Uncertain`) in the C1 client gave every layer the same rule for replays without parsing error text.
- **A binding seam.** Keeping protocol policy above an internal binding seam let C8 add stdio with no protocol changes, and C9 removed Shikigami's hand-written session.
- **Release gates between repositories.** Gating each consumer on a published release surfaced two problems before any code was merged downstream:
  - the dispatch policy for remote tool errors (C5);
  - the crypton 1.1 build failure (C7).

What to change:

- Testing only against the workspace's own dependency versions was not enough for a first release. Test each published archive against the newest Hackage versions of its dependencies as well. See the crypton amendment to [ADR 0031](../adr/0031-remote-mcp-connections-are-local-client-handles.md).
- Friction recorded during the initiative:
  - [FRIC-133](mori://shinzui/shikigami/okf/friction-log/concepts/FRIC-133) is resolved.
  - [FRIC-134](mori://shinzui/shikigami/okf/friction-log/concepts/FRIC-134) is still open. Kioku 0.14.0.0 caps Baikai below 0.11, and that belongs to Kioku.
  - Baikai logged no friction under this initiative.

Left open: a denied durable overlay invocation is parked as unresolved rather than refused. That is a Shikigami follow-up recorded in C7, and it predates this initiative.

ADR distillation: the stack-wide outcome rule and the crypton support policy were added to [ADR 0031](../adr/0031-remote-mcp-connections-are-local-client-handles.md). The adapter decision is [Shikumi ADR-18](mori://shinzui/shikumi/okf/adrs/concepts/ADR-18). Task-local details stay in the child plans.


The November review reconciled the six original plans against the release and all three working trees. Implementation outcomes begin with C1's loopback wire tests.

Revision (2026-11-30). Updated the protocol baseline, reconciled the shipped stdio consumer and replaced the obsolete remote integration path.

Revision (2026-11-30, second pass). Verified the baseline against the released text and found it current. Added the scope of interim results, HTTP cancellation and re-issue rules, subscription acknowledgment subsets, the deprecation timetable and the Shikigami stdio era gap, and cascaded the matching details to C1–C4. Then added the bounded retry of state-only interim results to C1 and two child plans, C8 and C9, that move Shikigami's stdio provider onto the shared client.
