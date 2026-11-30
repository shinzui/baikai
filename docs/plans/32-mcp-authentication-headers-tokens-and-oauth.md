---
id: 32
slug: mcp-authentication-headers-tokens-and-oauth
title: "MCP authentication: headers, tokens, and OAuth"
kind: exec-plan
created_at: 2026-06-27T17:57:46Z
intention: "intention_01kw53ney9enqsnx9w2s55771p"
master_plan: "docs/masterplans/6-mcp-support-across-the-agent-stack.md"
provenance:
  revisions:
    - model: "gpt-6.2-astra"
      harness: "codex-cli"
      at: 2026-11-30T21:39:03Z
      mode: "update"
      note: "Refresh OAuth discovery, registration, issuer validation, credential binding and retry ownership."
    - model: "claude-fable-5-2"
      harness: "claude-code"
      at: 2026-11-30T21:45:40Z
      mode: "update"
      note: "Apply issuer validation to error responses and note the pending Client ID Metadata Document draft change."
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-11-30T23:09:30Z
      mode: "implement"
      note: "Implement static credential hooks and delegated OAuth with PKCE, RFC 9207 validation and serialized refresh"
---

# MCP authentication with headers, bearer tokens and OAuth

## Purpose / Big Picture

An operator can connect a Baikai MCP client to a protected HTTP endpoint with a static credential reference or delegated OAuth. The host controls consent and credential storage. A remote server's acceptance of an HTTP credential and the host's authorization of an agent action are distinct decisions. Complete the [client core](30-mcp-transport-and-json-rpc-client-core.md) before this plan.

## Progress

- [x] M1. A scoped static bearer token and custom header reference work without exposing their values. (2026-11-30) `AuthSpec` static: anonymous access gets 401, bearer and `X-Api-Key` references are accepted and re-resolved per send (rotation), and another origin is denied. Reserved, invalid and duplicate header names and embedded endpoint credentials are configuration errors. A CRLF value is refused, and a send cancelled while resolving transmits nothing.
- [x] M2. The discovery, registration and authorization-code fixtures reach the intended protected resource. (2026-11-30) The suite scripts a protected MCP server and a separate authorization server. It covers challenge and well-known discovery of resource metadata, exact-issuer metadata validation and PKCE S256 enforcement. Pre-registered, CIMD and dynamic (`application_type: native`) registration all work. The authorization request carries the resource, scope and S256 challenge; the token request carries the matching verifier and redirect URI. The suite then connects with the token.
- [x] M3. Rotation, refresh, consent failure, cancellation and redaction tests pass with a pluggable store. (2026-11-30) A wrong or missing (when advertised) `iss`, a wrong state, and an error response from the wrong issuer each cause zero code exchanges. Two parallel sends observe one refresh rotation. A revoked grant is deleted and asks for authorization. A 401 recovers by one refresh, and an unattended host gets `InteractionRequired`. Insufficient scope is reported, and other 403s stay denied. A host policy still denies the repeated page, and a broken tool response is one invocation. The loopback authorizer captures a redirect and releases its port. Every rendered value is scanned for `SENTINEL`. `cabal test baikai-mcp`: 132 tests pass.

## Surprises & Discoveries

The July revision specifies how clients validate the authorization response issuer and bind persisted client credentials to an authorization server. It deprecates dynamic client registration. These rules affect callback validation and storage keys as well as the login flow. [Authorization](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization) · [Client registration](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration)

The security page also requires refusing to proceed when authorization server metadata does not list `S256` in `code_challenge_methods_supported`, including for OpenID Connect providers. The provider enforces this before registration or consent. [Security considerations](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/security-considerations)

C1's hook is enough for credential delivery. A request with no grant goes out anonymously and the server's 401 challenge becomes the start of the flow (`authorizeFromChallenge`), so no change to C1 was needed. With a token lifetime shorter than the refresh skew, every send refreshes; the parallel-rotation fixture issues normal lifetimes after the first refresh.

## Decision Log

- **2026-06-27.** Provide anonymous, static and delegated OAuth modes. Keep the HTTP backend, token store and consent interaction injectable. Supply an in-memory store and an opt-in desktop loopback authorizer.
- **2026-11-30.** Put the credential implementation behind C1's per-send hook. Bind grants to resource and issuer, verify the issuer before exchanging the code, and return rejected or uncertain invocations to the host for reconciliation. [Retry ownership](../adr/0005-what-baikai-deliberately-does-not-do.md)
- **2026-11-30 (implementation).** Key grants by principal and canonical resource, and record in each grant the issuer and client that issued it. A refresh uses only that client's registration, and the new token set replaces the old only after a complete response. Default the client to a native public client. Allow plain HTTP only for loopback authorization-server hosts (`allowLoopbackHttp`, default on, for desktop and test fixtures). The library never generates the Client ID Metadata Document: the operator hosts it and configures its URL, so the draft-00 versus draft-03 field question stays with the operator. The loopback authorizer is a single-connection listener on the `network` package, which avoids a server dependency in the library.

## Outcomes & Retrospective

Completed 2026-11-30 in the unreleased `baikai-mcp` 0.1.0.0 workspace package. `Baikai.Mcp.Auth` exports `Secret`, `CredentialRef`, `CredentialResolver`, `StaticCredentials`/`staticCredentialHook`, `parseChallenge`, `OAuthConfig`, `ClientRegistration`, `InteractiveAuthorizer`, `TokenStore`/`newInMemoryTokenStore`, `OAuthProvider`, `oauthRequestHook`, `authorizeFromChallenge`, `recoverFromChallenge` and `loopbackAuthorizer`. Operator path: configure references, compose `hostPolicy <> staticCredentialHook …` or `hostPolicy <> oauthRequestHook provider`, and on a 401 or 403 call `recoverFromChallenge`, then `authorizeFromChallenge`. Unattended hosts set no authorizer and surface `InteractionRequired`. The authenticated public client works against local fixtures only; no real accounts were used. No friction met the logging threshold.

## Context and Orientation

Add `baikai-mcp/src/Baikai/Mcp/Auth.hs` to the package created by C1. Inspect `baikai/src/Baikai/Auth.hs` for existing credential sourcing and `baikai/src/Baikai/Url.hs` for endpoint validation. Reuse their safe parts. Secret-bearing values must stay opaque throughout this new API, including its public configuration, errors, test transcripts and any derived instances. A protected resource is the MCP service. An authorization server issues access tokens for it. [Client boundary](../adr/0031-remote-mcp-connections-are-local-client-handles.md)

## Plan of Work

**M1 — Static credentials.** Export configuration for no auth, bearer references and custom header references plus a resolver supplied at the composition boundary. Materialize headers only for an approved destination. Refuse invalid header names/values and collisions with protocol-controlled routing, authentication or framing headers. Forbid credential-bearing endpoint URLs. Recheck origin on redirects and the legacy SSE advertised message endpoint. Verify the local service rejects anonymous access, accepts the scoped header and never forwards the sentinel to a second origin. Test cancellation before the first send. [URL parsing decision](../adr/0008-one-url-host-parser-and-every-consumer-uses-it.md)

**M2 — Delegated authorization.** From a 401 Bearer challenge use its protected-resource metadata URL, or the well-known discovery fallback. Validate the resource identifier and the authorization server metadata issuer. Support RFC 8414 and OpenID Connect discovery as specified, including issuers with path components. Select pre-registered information for that issuer when configured. For an unknown server prefer an operator-hosted HTTPS Client ID Metadata Document when advertised. The July release cites draft 00 of that document and the unreleased MCP draft has moved to draft 03, so check which one the target authorization servers implement before fixing the document's fields. A supported legacy dynamic-registration fallback must send the appropriate `application_type`; report missing registration configuration clearly. Key registrations by issuer. Validate endpoint schemes, redirects and permitted destinations throughout discovery. [Authorization server discovery](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/authorization-server-discovery) · [Registration order](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration)

Use authorization code with PKCE S256, a fresh verifier and state, and the same registered redirect URI at authorization and redemption. Pass the canonical MCP resource indicator in authorization and token requests. Bind the validated issuer to the pending flow. Validate state and any returned `iss` by exact comparison before sending a code to a token endpoint. Reject a missing `iss` when advertised as supported. Apply the same check to error responses, and on a mismatch neither act on nor display `error`, `error_description` or `error_uri`. Select scopes from the challenge or protected-resource metadata and preserve a typed insufficient-scope challenge for explicit consent. Unattended hosts receive an interaction-required outcome. The optional interactive authorizer owns the browser and bounded loopback listener.

**M3 — Refresh and failure.** Bind token storage to principal/grant, issuer, client and protected resource. Handle expiry and refresh-token rotation atomically, serializing concurrent refreshes for the same grant. Support absent refresh tokens and revoked grants by requesting interaction. On a definitive 401 during read-only discovery, allow the host to authorize one fresh attempt after refreshing. Every actual send passes C1's hook. Never replay an uncertain tool call, send secrets to a new issuer or silently widen scopes after a 403. Close pending listeners on cancellation or deadline. Document the operator/interactive and unattended paths.

## Concrete Steps

Expose the auth module in the package descriptor, register `McpAuthSpec` and run from the repository root:

```bash
nix develop --command cabal build baikai-mcp
nix develop --command cabal test baikai-mcp --test-show-details=direct
```

## Validation and Acceptance

Script a protected MCP endpoint and a separate authorization server. Capture PKCE challenge/verifier, resource, issuer, redirect URI, scope and destination in test assertions without printing token material. Demonstrate the successful consent and refresh flow, plus mismatched/missing issuer, wrong state, changed issuer, invalid grant, wrong resource, denial on the repeated page and two parallel requests observing one rotation. A callback with the wrong issuer produces zero code exchanges. A 403 without an insufficient-scope challenge stays denied. A broken tool response produces one invocation. Scan rendered diagnostics for sentinel bearer, custom-header, code, access-token and refresh-token values. Tests run without real accounts or an interactive browser.

## Idempotence and Recovery

Consume authorization state once. A failed callback cannot redeem the code, and a failed refresh cannot partially replace a token set. A new issuer requires fresh registration/consent as applicable. Secret rotation at the same operator reference need not change the agent declaration.

## Interfaces and Dependencies

`Baikai.Mcp.Auth` owns the auth modes, credential resolver, `TokenStore`, `InteractiveAuthorizer` and provider construction. C1 owns sending, per-attempt hooks, deadlines and close. The config contains references, never resolved token/header text. C7 must consume a released credential API and exercise it through a real HTTP request. Verify OAuth/crypto dependencies with Mori, Hackage and upstream tags before selecting bounds.
