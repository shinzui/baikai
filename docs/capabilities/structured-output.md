---
title: "Provider-neutral structured output"
type: Capability
description: "Set one ResponseFormat on Options — plain JSON-object mode or a named JSON schema — and have it map onto Anthropic's output_config and OpenAI's response_format, so a caller gets schema-constrained JSON back from either vendor without writing per-provider request shaping."
generated:
  by: claude-code/opus-5
  at: "2026-08-27T00:00:00Z"
capabilityId: CAP-5
provider: mori://shinzui/baikai
status: shipped
stability: stable
since: "0.1.1.0"
packages:
  - baikai
  - baikai-claude
  - baikai-openai
interface:
  - Baikai.ResponseFormat
requires:
  - CAP-1
evidence:
  - kind: test
    resource: baikai-openai/test/Main.hs
    proves: "The 'responseFormat JsonSchema maps onto OpenAI response_format' case asserts the schema Value, the schema name, and strict: true land in the OpenAI request exactly as given."
  - kind: test
    resource: baikai-claude/test/Main.hs
    proves: "responseFormatMappingTest asserts a JsonSchema on Options.responseFormat maps onto Anthropic's native output_config with the schema Value forwarded verbatim."
  - kind: test
    resource: baikai-claude/test/StructuredCliSpec.hs
    proves: "A fake claude receives --json-schema with the request's exact nested schema, the validated reply comes back byte for byte, a missing structured_output is a DecodeFailure, and claude rejecting the flag is InvalidRequest with the exit code."
  - kind: test
    resource: baikai-openai/test/StructuredCliSpec.hs
    proves: "A fake codex receives --output-schema naming a file holding the request's exact schema, the file is gone after both successful and failed runs, the reply comes back unchanged, the request commitment is reproducible, and codex rejecting the flag is InvalidRequest with the exit code."
  - kind: example
    resource: baikai-smoke/test/StructuredSmoke.hs
    proves: "Against a live provider, a request carrying only a JSON schema — with no formatting instruction in the prompt — comes back as a JSON object of exactly the described shape, which is the proof the host is enforcing the schema server-side."
  - kind: module
    resource: baikai/src/Baikai/ResponseFormat.hs
    proves: "The ResponseFormat vocabulary: the JSON-object mode and the named-schema mode both providers map."
---

# Provider-neutral structured output

`Options.responseFormat` takes a `ResponseFormat`: either plain JSON-object mode,
or a named schema carrying a JSON Schema `Value`. Each API provider maps it onto
its vendor's own primitive — Anthropic's `output_config`, OpenAI's
`response_format` with `strict: true` — so the caller writes the constraint once
and switches models without touching it.

The schema travels verbatim in both directions. baikai does not translate between
schema dialects or normalise the document; whatever the vendor accepts is what
you can send.

This builds on [CAP-1 — provider-neutral model calls with registry
dispatch](unified-provider-calls.md).

## Shape

```haskell
let opts =
      emptyOptions
        & #responseFormat .~ Just (JsonSchema (jsonSchemaFormat "person" personSchema))
completeRequest model ctx opts
```

## Limits

- **The subscription CLIs enforce `JsonSchema` only** (since `baikai-claude`
  0.7.1.0 / `baikai-openai` 0.7.1.0). `claude -p` receives `--json-schema`;
  `codex exec` receives `--output-schema` naming a temporary file baikai deletes
  after the call. `JsonObject`, `name` and `strict` are not forwarded to either.
  An installed CLI too old to know the flag yields an `InvalidRequest` error
  carrying its exit code rather than unconstrained text. Before those releases
  the CLI providers ignored the option entirely.
- **Ask before you send.** `declaredStructuredOutput (model ^. #api)` and a
  registered provider's `structuredOutput` field report `NativeJsonSchema` or
  `NoStructuredOutput` without calling anything. Every built-in transport is
  `NativeJsonSchema`; a `Custom` tag is `NoStructuredOutput` in the table, and a
  caller-registered provider's own field is authoritative.
- baikai ships **no JSON Schema validator**, deliberately. It does not check that
  the returned text validates against the schema you sent; enforcement is the
  host's. `StructuredSmoke` compensates by asserting the exact shape it asked
  for, which is a shape check rather than schema validation.
- The two vendors are not equivalent. Anthropic has no JSON mode without a
  schema, so the Claude Messages provider refuses `JsonObject` locally with
  `InvalidRequest`; use `JsonSchema` there. Anthropic's structured outputs are
  always schema-enforcing, so baikai's `strict` flag has no wire analog and is
  dropped.
- Claude Opus 5.6, Sonnet 5.6 and later models can fail to match the schema.
  Baikai reports that as a `DecodeFailure` error, and the caller must discard the
  response.
- Since baikai 0.6.0.0 the schema, its name and the `strict` flag live on a
  `JsonSchemaFormat` record inside the `JsonSchema` constructor rather than
  directly on it. As fields of a sum they were partial selectors: `name f` on a
  `JsonObject` crashed instead of failing to typecheck. Build one with
  `jsonSchemaFormat name schema` (which sets `strict = False`) and set `strict`
  by record update; the JSON encoding is unchanged.
- Schema support varies by host. Every OpenAI-compatible host reachable through
  [CAP-14](openai-chat-completions-backend.md) accepts the field syntactically;
  whether it *enforces* the schema is the host's business and is not something
  baikai can report.
