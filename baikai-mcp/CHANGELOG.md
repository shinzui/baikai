# Changelog

## Unreleased

- `Baikai.Mcp.Client`, `Baikai.Mcp.Protocol`, `Baikai.Mcp.Transport`: an MCP
  client for revision 2026-07-28 over stateless Streamable HTTP, with
  handshake-era Streamable HTTP (2025-03-26 to 2025-11-25) and the deprecated
  2024-11-05 HTTP+SSE transport (`Baikai.Mcp.Transport.HttpSse`) as explicit
  profiles. A composable request hook approves every transmission. Failures
  carry a `NotSent`/`Answered`/`Uncertain` delivery state. State-only interim
  results are continued under a round limit. Pages, drains and
  `subscriptions/listen` streams are bounded.
- `Baikai.Mcp.Tool`: tool discovery with `x-mcp-header` validation,
  descriptor-bound invocation with parameter mirrors, descriptor-drift
  reporting, rich results and projection into Baikai tool results.
- `Baikai.Mcp.JsonSchema`: a fuel-bounded JSON Schema 2020-12 validator that
  never fetches references and reports unsupported contracts as unverifiable.
- `Baikai.Mcp.Auth`: static credential references and delegated OAuth 2.1
  with PKCE, RFC 9207 issuer validation, issuer-bound registrations and
  grants, serialized refresh and an optional loopback authorizer.
- `Baikai.Mcp.Resource`, `Baikai.Mcp.Prompt`, `Baikai.Mcp.Content`:
  resources, templates, reads, resource updates, prompts and explicit
  projection.
- `Baikai.Mcp.Transport.Stream`: the same client over a caller-owned byte
  stream (stdio), with era probing and `notifications/cancelled`.
