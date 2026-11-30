---
type: Improvement Request
title: Ship the MCP client tool and authentication contracts
description: >-
  Complete and release Baikai's planned MCP transport, tool discovery/invocation, and credential
  contracts so authorized runtimes can connect without inventing a private protocol client.
timestamp: 2026-11-30T21:39:03Z
requestId: IR-2
status: proposed
origin: mori://shinzui/shikigami
---

# Improvement Request: Ship the MCP Client, Tool, and Authentication Contracts

## Status

Proposed. This request tracks the Baikai release needed by the [Shikumi adapter](mori://shinzui/shikumi/plans/30-mcp-to-tool-adapter-surfacing-mcp-tools-into-the-registry) and [Shikigami remote provider](mori://shinzui/shikigami/plans/142-run-approved-remote-mcp-tools-through-the-existing-declared-tool-provider).

## Context

The [MCP MasterPlan](../masterplans/6-mcp-support-across-the-agent-stack.md) targets remote servers. Shikigami already qualifies approved local stdio tools. A remote Skill provider needs released client, tool and credential APIs. [Local capability evidence](mori://shinzui/shikigami/okf/capabilities/concepts/CAP-35)

## Requested Change

Deliver the planned `baikai-mcp` package with stateless 2026-07-28 Streamable HTTP, separately tested legacy handshake/HTTP+SSE profiles, bounded discovery and calls, and opaque credential resolution. The host must be able to deny individual requests and abort a lease. [Current wire contract](https://modelcontextprotocol.io/specification/2026-07-28)

## Acceptance

1. Local fixtures demonstrate modern discovery, paged tool listing, descriptor-bound invocation and cancellation. Legacy fixtures separately prove initialization, session handling when applicable and cleanup.
2. The public API preserves native schemas, structured output, tool-reported errors and uncertain outcomes. Each discovery page passes the host's pre-send check.
3. Credentials resolve only at the client boundary. Redaction and OAuth issuer/resource binding tests pass.
4. A tagged Hackage release exposes the tested APIs for downstream dependency selection.

## Requested Deliverables

- MCP package/modules and hermetic conformance tests.
- Security/redaction documentation.
- Tagged release and changelog.
