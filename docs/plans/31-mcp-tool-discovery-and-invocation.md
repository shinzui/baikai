---
id: 31
slug: mcp-tool-discovery-and-invocation
title: "MCP tool discovery and invocation"
kind: exec-plan
created_at: 2026-06-27T17:57:46Z
intention: "intention_01kw53net1etwansn72shv92s9"
master_plan: "docs/masterplans/6-mcp-support-across-the-agent-stack.md"
provenance:
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:39:03Z
      mode: "update"
      note: "Align discovery, routing metadata, rich results and schema validation with MCP 2026-07-28."
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-11-30T21:45:40Z
      mode: "update"
      note: "Report a header-mismatch rejection as descriptor drift without automatic relist and retry."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-11-30T23:00:07Z
      mode: "implement"
      note: "Implement Baikai.Mcp.Tool and the bounded 2020-12 validator with wire tests"
---

# MCP tool discovery and invocation

## Purpose / Big Picture

A Baikai application can discover tools, present their schemas to a model, and send a chosen call under its original server-side name. A successful call, a tool-reported failure, an unfinished interaction and a transport failure are distinguishable to the caller. This plan requires the completed [MCP client core](30-mcp-transport-and-json-rpc-client-core.md).

## Progress

- [x] M1. Decode tool descriptors and preserve their schemas through model-tool projection. (2026-11-30) `ToolSpec` descriptors: a `$defs`/`$ref`/`anyOf` input schema reaches `toBaikaiTool` byte-identical. Nested and Unicode mirrors are found. Mirrors on a number, under `items`, inside `anyOf` or on the root, duplicates differing only in case, and invalid tokens each reject only their tool.
- [x] M2. Single-page and all-page discovery pass pagination, limits and revocation tests. (2026-11-30) Two pages are drained in order, with excluded siblings reported. Page cache hints and cursors are preserved. A denied second page leaves one `tools/list` at the stub. A cyclic cursor stops the drain, and a malformed list is an error.
- [x] M3. Descriptor-bound invocation preserves arguments, header mirrors, content and errors. (2026-11-30) The suite checks the native name and arguments, Base64-encoded and nested mirrors, an omitted null mirror and an unmirrorable argument refused before sending. A `-32020` rejection becomes descriptor drift with no relist. A state-only round completes with identical mirrors, input requests are returned unanswered, and a dropped reply reaches the stub once. Results cover a composed output-schema violation, structured-only array and present null, mixed content with projection loss reported, `isError` exempt from the output contract, and a handshake-era server. `JsonSchemaSpec` has 12 bounded-validator cases.
- [x] M4. An opted-in change notification can trigger explicit rediscovery between runs. (2026-11-30) `withToolListChanges` and `nextToolListChange` report `ToolListChanged`; the stub saw no extra `tools/list`, and the bound call kept its descriptor. `cabal test baikai-mcp`: 108 tests pass.

## Surprises & Discoveries

The core model-facing constructor is `mkTool`. Its `parameters` field accepts raw JSON Schema. The released MCP dialect permits composition and local references, and structured results can even be JSON null. A required-keys check and a decoder that collapses null into absence both lose information. [Tool specification](https://modelcontextprotocol.io/specification/2026-07-28/server/tools)

No released Haskell library validates 2020-12 within bounds and fails closed. The only candidate, `jsonschema` 0.3.0.1, short-circuits `$ref` as draft-07 did, uses POSIX `pattern` semantics and ignores keywords it does not implement. Its license is also stated inconsistently. The package therefore carries `Baikai.Mcp.JsonSchema`, a fuel-bounded evaluator with a three-valued verdict. [ADR 0032](../adr/0032-mcp-output-contracts-use-a-bounded-in-package-validator.md)

Baikai's `ToolResult` represents only text and images. Projection therefore returns the blocks it could not carry alongside the result, and it renders structured-only output as one JSON text block.

## Decision Log

- **2026-06-27.** Keep wire-native names and ordered content blocks. Return `isError` to the model on a completed tool failure. The downstream adapter owns registry names.
- **2026-11-30.** Bind invocation to the discovered descriptor so output validation and parameter-header mirroring use the same schema that was approved for dispatch. Expose page-level discovery for hosts that authorize each request. C1 owns the common page and transport operations.
- **2026-11-30 (implementation).** `callTool` returns `McpToolError` with six cases: request failure (its `Delivery` says whether the tool ran), descriptor drift, unmirrorable arguments, output violation, unverifiable output and malformed result. The last three that follow execution keep the result. A declared output schema with no structured content counts as unverifiable rather than conforming. Mirrors are validated and sent only on modern Streamable HTTP. Other bindings ignore `x-mcp-header`, as the specification allows. A descriptor that fails to decode is excluded and reported, like one with an invalid mirror, instead of failing the page.

## Outcomes & Retrospective

Completed 2026-11-30 in the unreleased `baikai-mcp` 0.1.0.0 workspace package. The exported handoff in `Baikai.Mcp.Tool` is `McpTool`, `HeaderMirror`, `RejectedTool`, `decodeTool`, `toBaikaiTool`, `listToolsPage`, `listTools`, `McpToolCall`/`mcpToolCall`, `callTool`/`callToolWith`, `McpToolResult` with `ContentBlock`, `StructuredContent` and `OutputCheck`, `McpToolError`, `projectToolResult`/`toolResultMessageFor`, and `withToolListChanges`/`nextToolListChange`. `Baikai.Mcp.JsonSchema` exports `validateJson`. The suite passes with only public modules. Release qualification from a package archive and the Hackage upload remain the MasterPlan's publication gate before C5. No friction met the logging threshold.

## Context and Orientation

Create `baikai-mcp/src/Baikai/Mcp/Tool.hs` and expose it in `baikai-mcp.cabal` in that package. Read `baikai/src/Baikai/Tool.hs`, `Baikai/Content.hs` and `Baikai/Message.hs` under the same source root. A model-facing tool is a name, description and input schema. A remote descriptor also carries its native name, possible output schema and annotations. An MCP result can contain content beyond the model provider's supported blocks. The caller must be able to recover the original. [Client boundary](../adr/0031-remote-mcp-connections-are-local-client-handles.md)

## Plan of Work

**M1.** Decode `McpTool` with its native name, optional description, `inputSchema`, optional `outputSchema` and metadata. Use `mkTool` for `toBaikaiTool`, preserving the input schema, defaulting only the display description. Test an object-root input with `$defs`, local `$ref` and composition. Retain modern unrestricted output schemas. In modern HTTP discovery check every `x-mcp-header` for a valid, case-insensitively unique token, an allowed primitive type and a statically reachable path. Exclude the offending tool on invalid annotations while retaining valid siblings. [HTTP header rules](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/streamable-http)

**M2.** Implement `listToolsPage` over C1's single `tools/list` request. Implement `listTools` by draining C1 pages, preserving order and opaque cursors. Keep modern `ttlMs` and `cacheScope` on each page. Read fresh by default. Enforce host-supplied page/item/byte/time ceilings across the complete operation and reject a repeated cursor. The host's per-send check runs before page one and every continuation. A denied second page leaves exactly one request at the fixture.

**M3.** Implement `callTool` against the bound `McpTool` and JSON arguments. On modern HTTP use its exact native name for both body and `Mcp-Name`. Extract checked parameter mirrors from the same arguments using C1's header encoder. Omit a mirror for null or absent arguments. Return ordered text, image, audio, embedded resource, resource link and opaque extension blocks, optional structured JSON (including present null), and the `isError` flag. Validate successful structured results against a declared output schema with bounded JSON Schema 2020-12 evaluation, local reference resolution and explicit failure for unsatisfied or unsupported contracts. Never fetch external schemas on discovery or invocation. Do not impose an output schema on a tool-reported execution error. Preserve JSON-RPC codes separately from model-visible errors and from C1's unsupported multi-round-trip result. Let C1 continue a state-only interim result, repeating the bound descriptor's name, arguments and parameter mirrors on every round. A continuation follows a definitive unfinished answer from the server, so it is distinct from replaying a call whose outcome is unknown, which stays forbidden. A `-32020` header-mismatch rejection means the server refused the call before running it, usually because the tool's schema changed. The specification suggests listing tools again and retrying. Return a typed descriptor-drift error instead and let the host decide, so a bound descriptor is never replaced during a call. An explicit projection to a Baikai tool result needs the original model tool-call ID and must account for blocks it cannot represent. The Shikumi adapter consumes the full result before projection.

**M4.** Offer a bracketed list-change hook on C1's modern `subscriptions/listen` stream with `toolsListChanged`. Receive `notifications/tools/list_changed` after acknowledgment and let the owner decide when to obtain a fresh list. Expose explicit rediscovery for servers without notifications. Keep legacy event handling in its selected profile. Verify a notification never silently changes a running session's schema. [Subscriptions](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/subscriptions)

## Concrete Steps

Register `McpToolSpec` in the package suite and run from the repository root:

```bash
nix develop --command cabal build baikai-mcp
nix develop --command cabal test baikai-mcp --test-show-details=direct
```

## Validation and Acceptance

Use C1's loopback stub to serve an advertised tool across two pages and capture the subsequent call. Assert original name/arguments, encoded Unicode header, omitted null mirror and rejection of duplicate mirror names. Exercise a cyclic cursor, second-page denial, malformed response, composed output-schema violation, structured-only array and null, mixed content, `isError: true`, a state-only interim result that completes on its second round, an interim result with input requests and dropped response. The dropped call reaches the server exactly once. Test a supported legacy profile with its own response shapes. The handoff is a passing public-library client using the real released types.

## Idempotence and Recovery

Discard an incomplete discovered set. A new explicit list starts at page one. The subscription owner releases its stream. No library-level retry of a tool call or substitution of a changed descriptor occurs.

## Interfaces and Dependencies

`Baikai.Mcp.Tool` owns `McpTool`, `McpToolCall`, `McpToolResult`, the page/list/call operations and `toBaikaiTool`. `McpToolCall` binds a discovered descriptor and its arguments. Keep schema and rich output accessible without internal imports. C1 owns the connection, page types and HTTP encoder. Evaluate validation libraries through Mori and verify their released coverage before choosing package bounds. The first adapter consumer checks a structured-only result through its rich dispatch. [Shikumi adapter](mori://shinzui/shikumi/plans/30-mcp-to-tool-adapter-surfacing-mcp-tools-into-the-registry)
