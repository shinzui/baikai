---
timestamp: "2026-12-27T06:05:18Z"
type: Guide
title: MCP client
description: "Connect to Model Context Protocol servers over HTTP or a caller-owned stdio stream, call approved tools, read resources and prompts, and supply credentials safely."
docId: DOC-13
tags: [mcp, tools, resources, prompts, oauth, security]
generated:
  by: claude-code/claude-opus-5-5
  at: "2026-11-30T23:30:00Z"
---

# MCP client

`baikai-mcp` is a bounded client for the Model Context Protocol (MCP). It
targets the 2026-07-28 revision and still reaches handshake-era servers. The
current release is `baikai-mcp` 0.1.0.2 on Hackage, built against
`baikai ^>=0.12.0.0`. It works with crypton 1.0 and 1.1.

An `McpConnection` is a local handle. It owns the binding to one server, the
protocol era detected when it was opened and the request hook you supply. The
host decides which tools an agent may see and call. Discovery only reports what
the server offers. The design is recorded in
[ADR 0031](../adr/0031-remote-mcp-connections-are-local-client-handles.md).

## Connect

```haskell
import Baikai.Mcp.Client
import Baikai.Mcp.Tool

main :: IO ()
main = do
  r <- withMcpConnection (mcpServerConfig "weather" "https://mcp.example.com/mcp") $ \c -> do
    tools <- listTools c defaultDrainLimits
    ...
  either (print . renderMcpError) pure r
```

The default profile, `McpAuto`, sends `server/discover` first. A modern
server answers it. If the answer carries no recognized modern error, the
client falls back to the `initialize` handshake of 2025-11-25 and earlier. A
credential challenge, a network failure or a malformed success never causes a
fallback. `McpModernOnly` refuses legacy servers, and
`McpLegacyStreamableHttp` skips the probe. The deprecated 2024-11-05 HTTP+SSE
transport is used only when selected with `McpLegacyHttpSse`.

For a local server you start yourself, hand its pipes to the client:

```haskell
withMcpStream (mcpStreamConfig "git") (handleStream fromServerStdout toServerStdin) $ \c -> ...
```

The client launches nothing. Releasing the connection closes the server's
input; stopping the process remains your job.

## Bounds and the request hook

Every transmission first passes `requestHook`, including discovery, the
handshake, each page, each continuation round and the reply to a legacy
`ping`. The hook can refuse the send, in which case nothing is transmitted,
or add headers. Hooks compose with `<>`: put your policy first and credentials
second, so a denial always comes before a credential is used.

```haskell
policy = McpRequestHook $ \att ->
  pure $ case att.purpose of
    PurposeContinuation n | n > 2 -> SendDenied "too many rounds"
    _ | att.cursor /= Nothing -> SendDenied "one page per run"
    _ -> SendAllowed []
```

`McpLimits` bounds reply and frame sizes, the per-operation deadline and the
number of continuation rounds. `DrainLimits` bounds a full listing by pages,
items, bytes and time, and a repeated cursor stops it.

Every failure reports a `Delivery`:

- `NotSent`: nothing reached the server.
- `Answered`: the server refused the request.
- `Uncertain`: the reply was lost and the request may have run.

A tool call is never retried by the library. Decide what to do with
`Uncertain` yourself.

## Tools

`listTools` returns descriptors with the server's native name and its input
schema verbatim. `toBaikaiTool` turns a descriptor into a model-facing
`Baikai.Tool.Tool`. To invoke a tool, bind the descriptor you approved:

```haskell
r <- callTool c (mcpToolCall approvedTool arguments)
```

Parameter mirrors (`x-mcp-header`) and the output schema both come from that
bound descriptor. Invalid mirror annotations exclude a tool from the listing
and report it under `rejected`. The possible outcomes are:

- A completed `McpToolResult`. Check `isError` for a failure the tool reported.
- `McpUnfinished`: the server asked for input this client does not provide.
- `ToolRequestFailed`, carrying a `Delivery`.
- `ToolDescriptorDrift` for a `-32020` rejection. List tools again and decide
  whether the new descriptor is still approved; the library never swaps it.
- `ToolOutputViolatesSchema` or `ToolOutputUnverifiable`: the tool ran, but
  its output contract failed or could not be checked. The result is kept.

Output schemas are checked by a bounded JSON Schema 2020-12 validator that
never fetches references. See
[ADR 0032](../adr/0032-mcp-output-contracts-use-a-bounded-in-package-validator.md).
`projectToolResult` builds a Baikai tool result and lists the blocks it could
not carry.

## Resources and prompts

`listResources`, `listResourceTemplates` and `readResource` live in
`Baikai.Mcp.Resource`. A read keeps every item's URI, MIME type and text or
decoded bytes. `ResourceNotFound` is distinct from other failures. In
`Baikai.Mcp.Prompt`, `getPrompt` returns the prompt's ordered user and
assistant messages. `projectPromptMessage` converts text and images and
returns everything else as `Unprojectable`. Nothing is fetched or inserted
into a model's context unless you do it.

## Credentials

For static credentials, configure references, not values:

```haskell
Right creds = staticCredentialHook endpoint resolver
  StaticCredentials {bearer = Just (CredentialRef "weather-token"), headers = []}
cfg = (mcpServerConfig "weather" endpoint) {requestHook = policy <> creds}
```

The resolver runs on every send, so a rotated secret takes effect on the next
request.

For delegated OAuth, create a provider with `newOAuthProvider` and use
`oauthRequestHook provider`. When a request fails with 401 or 403:

1. Call `recoverFromChallenge`. It refreshes once when it can, reports
   `InsufficientScope`, or reports that authorization is needed.
2. If authorization is needed, call `authorizeFromChallenge` with the
   challenge.

The flow validates protected resource metadata and the exact issuer of the
authorization server's metadata, and it requires PKCE S256. It sends the
resource indicator and checks `state` and the RFC 9207 `iss` before it
redeems any code. Registration uses pre-registered clients first, then a
Client ID Metadata Document you host, then deprecated dynamic registration,
which you must allow explicitly. A host without an `authorizer` receives
`InteractionRequired` instead of a browser prompt. Scopes are never widened
without an explicit call.

## Security and redaction

- Secrets are `Secret` values. Their `Show` instance prints `<redacted>`, and
  configuration holds only `CredentialRef` names.
- `McpError` and the authentication errors never include request or response
  headers, bodies, tokens or codes. Text that comes from a server is clipped.
- An endpoint URL with embedded credentials is refused. Credentials are
  released only to the endpoint's own origin, and redirects are not followed.
- A hook cannot set protocol-controlled headers. Static credential headers
  cannot use `Authorization`, `Cookie` or protocol header names, and a value
  containing a line break is refused.
- An HTTP+SSE message endpoint on another origin is refused before any
  request is sent to it.
- Authorization-server endpoints must use HTTPS. Plain HTTP is allowed only
  for loopback hosts, and only while `allowLoopbackHttp` is on.
- The test suite scans every rendered error and outcome for its sentinel
  secrets.
