---
id: 33
slug: mcp-resources-and-prompts
title: "MCP resources and prompts"
kind: exec-plan
created_at: 2026-06-27T17:57:46Z
intention: "intention_01kw53nf2me9jrj6816b93d7p4"
master_plan: "docs/masterplans/6-mcp-support-across-the-agent-stack.md"
provenance:
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:39:03Z
      mode: "update"
      note: "Align resource and prompt methods, pagination, cache directives and optional updates with the modern profile."
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-11-30T21:45:41Z
      mode: "update"
      note: "Surface interim input_required results from resource reads and prompt gets."
---

# MCP resources and prompts

## Purpose / Big Picture

A Baikai application can list a remote server's resources, read a resource URI, or select a named prompt and retrieve its ordered messages. A resource template advertises a family of resource URIs. The caller chooses what to read and whether to project the returned content into a model request. This library feature completes independently of the agent tool adapter.

## Progress

- [ ] M1. Resource, template and prompt codecs round-trip representative modern and legacy fixtures.
- [ ] M2. Resource listing, template pagination and text/blob reads pass through a public client.
- [ ] M3. A named prompt with arguments returns ordered messages, with explicit projection of supported blocks.
- [ ] Optional. Resource change subscriptions work for the selected profile.

## Surprises & Discoveries

The earlier plan assumed pagination types lived in the tool plan and placed these modules in the core package. [C1](30-mcp-transport-and-json-rpc-client-core.md) supplies the page contract in `baikai-mcp`, so C2 and C4 can proceed independently. Modern lists and resource reads carry cache metadata. An absent resource is an error. [Resources](https://modelcontextprotocol.io/specification/2026-07-28/server/resources) · [Prompts](https://modelcontextprotocol.io/specification/2026-07-28/server/prompts)

## Decision Log

- **2026-06-27.** Preserve the full list of blocks in a resource read, support templates and keep resource updates optional. Expose a pure mapping to the existing Baikai content/message types where they can represent the input.
- **2026-11-30.** Qualify the public list/read/get operations against the same era-aware connection as tools. Use a request-scoped listener for optional modern updates. The host retains control over insertion into agent context.

## Outcomes & Retrospective

Not started. Record completed library behavior and whether the optional subscription milestone shipped.

## Context and Orientation

Create `baikai-mcp/src/Baikai/Mcp/Resource.hs` and `baikai-mcp/src/Baikai/Mcp/Prompt.hs`. Export both from the package created by C1. `Baikai.Mcp.Client` owns HTTP and `Baikai.Mcp.Protocol` owns opaque cursors, pages, cache directives and bounded traversal. `baikai/src/Baikai/Content.hs` and `baikai/src/Baikai/Message.hs` own model-facing content. Inspect their exported constructors before implementing projection. [Client boundary](../adr/0031-remote-mcp-connections-are-local-client-handles.md)

## Plan of Work

**M1 — Decode fixtures.** Represent URI, name, optional metadata and URI template without assuming a file path. Preserve each read item's own URI, MIME type and text or base64-decoded blob, including multiple items in one result. Preserve prompt descriptions, argument requirements, role and content block order, including audio, images, resource links and embedded resources when provided. Retain unsupported content for the caller. Enforce limits before unbounded decoding. Decode modern `resultType` through C1 and validate `ttlMs` and `cacheScope` on cacheable results. Earlier profiles can omit those fields. A modern `resources/read` or `prompts/get` may return an interim `input_required` result. C1 continues a state-only result within the host's round limit and returns its typed outcome for one that carries input requests. Expect no cache metadata on an interim result, and mark a result reached through a continuation as not cacheable. [Multi round-trip requests](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/mrtr)

**M2 — Resources.** Deliver `listResources`, `listResourceTemplates`, `listAllResources` and `readResource` on `McpConnection`. Use `resources/list`, `resources/templates/list` and `resources/read`. Expose the page boundary and use C1's guarded drain for all-page helpers. For a modern read C1 must mirror the URI into `Mcp-Name` with correct HTTP encoding. Handle missing resources reported with modern `-32602` and accept historical `-32002`. Preserve error details that distinguish other invalid parameters. A resource link is data to return to the application. Fetching its URI requires a separate decision. Test multi-block content, an empty existing resource, a missing resource, invalid base64 and a server without the capability.

**M3 — Prompts and projection.** Deliver `listPrompts`, `listAllPrompts` and `getPrompt`. Forward the native name and string-valued arguments in `prompts/get` and examine the original user/assistant roles. Validate `Mcp-Name` for modern requests. Convert text and representable image blocks through the existing Baikai types. Return an explicit unsupported-projection result for unrepresentable role/content combinations and retain the wire value. An unapproved prompt or embedded reference must never become a new system instruction or trigger IO during decoding. Verify a prompt with two messages retains their roles and order and that an unsupported block is observable.

**Optional updates.** If shipped, use C1's `subscriptions/listen` with `resourceSubscriptions` and/or the requested list-change flags on modern HTTP. Match the acknowledgment and subscription ID, and close the SSE response to cancel. Only a negotiated legacy profile advertising support may use `resources/subscribe` and `resources/unsubscribe`. Explicit relisting/rereading is available independently. [Subscription protocol](https://modelcontextprotocol.io/specification/2026-07-28/basic/patterns/subscriptions)

## Concrete Steps

Register the two modules and resource/prompt tests in `baikai-mcp/baikai-mcp.cabal`. From the repository root run:

```bash
nix develop --command cabal build baikai-mcp
nix develop --command cabal test baikai-mcp --test-show-details=direct
```

## Validation and Acceptance

Use C1's loopback fixture to list two pages, follow an opaque cursor, read one text and one binary item, list templates, then list/get a prompt with an argument. Assert method, exact URI/name, cache metadata and roles. Repeat with a legacy response missing modern fields. A repeated cursor, denied continuation, oversized blob and malformed role each stop the operation with a bounded error. Cache directives can be returned without maintaining a cache. If an update hook ships, verify cleanup and explicit reread with the same authority checks.

## Idempotence and Recovery

Discard partial pages on error and let the caller decide whether to list again. Do not share private results across principals or grants. Closing a listener ends updates without closing other requests on the client.

## Interfaces and Dependencies

C1 is the sole hard prerequisite. C4 owns resource and prompt types, methods and projection helpers. No public function requires a C2 tool descriptor or a Shikumi registry. Prove acceptance with the client API and local fixture before exposing the modules in a release.
