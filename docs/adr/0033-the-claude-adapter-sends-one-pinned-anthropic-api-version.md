---
title: The Claude adapter sends one pinned Anthropic API version and follows that version's request rules
status: accepted
date: 2026-12-19
---

# The Claude adapter sends one pinned Anthropic API version and follows that version's request rules

## Context

Every Claude Messages request carries an `anthropic-version` header. Until 2026-12-13 the
Claude adapter sent `2023-06-01`, while `claude-hs` (`mori://shinzui/claude-hs`) already
defaulted to `2026-10-21` and checks requests against that version's rules before dispatch.
The two disagreed on what a valid request is.

`2026-10-21` changes the request surface. [Migration guide](https://platform.claude.com/docs/en/api/migration-2026-10-21)
- `temperature`, `top_p` and `top_k` are an HTTP 400 on every model, even at default values.
- A `document` block directly in an assistant message is a 400.
- A user `text` block with non-empty citations is a 400.
- Admin API fields are removed. baikai does not use the Admin API.

Plan 108 needed a version decision because asynchronous tool results and the
`wait_20261101` tool had to be accepted under whichever version baikai sends. Sending
`2026-10-21` only on requests that declare a wait tool was considered. It would have made one
conversation's requests follow different rules depending on which features were turned on.

## Decision

The adapter sends one version on every Messages request, the constant `anthropicApiVersion`
in `baikai-claude/src/Baikai/Provider/Claude/Internal/Stream.hs`, now `2026-10-21`. It does
not choose a version per request or per model.

`planRequest` in `baikai-claude/src/Baikai/Provider/Claude/Internal/Request.hs` builds
requests that are valid under that version:
- It never sends `temperature` or `top_p`. It records every sampling field the caller set as
  one `SamplingDroppedUnsupportedApi` adjustment, so the evidence says what was dropped and
  that the API version is the reason.
- It never builds an assistant `document` block or a user text block with citations.
- An empty conversation is refused locally by `claude-hs` as `InvalidRequest`.

A caller can still pin another version through `Model.headers` or `Options.headers`. Even
then, the adapter does not send sampling fields.

Moving to a newer version is a reviewed change:
1. Read the version's migration guide.
2. Change the constant.
3. Make the request planner obey every new rule.
4. Update the tests that pin the header and the dropped fields.
5. Run the keyed smoke cases in `baikai-smoke/test/ThinkingSmoke.hs` and
   `baikai-smoke/test/AsyncToolsSmoke.hs`.

## Consequences

- Models that accepted sampling under `2023-06-01` lose it: Opus 4.5 and 4.6, Sonnet 4.6, and
  Haiku 4.5. Their callers see a recorded adjustment instead of the sampled behaviour. The adjustment
  does not count as weakening thinking (`weakensThinking` is `False` for it), so a strict
  thinking request still succeeds.
- `AnthropicMessagesCompat.supportsSamplingParameters` stays in the catalog record
  ([0009](0009-provider-capability-facts-live-in-the-generated-catalog-record.md)), but it now
  describes a model under `2023-06-01`. The Claude adapter no longer reads it. Generation
  facts such as `supportsAsyncTools` still live in the catalog.
- One version means one set of rules to test, and the wire header is the same as the version
  `claude-hs` checks against.
- A live check on 2026-12-19 confirmed the version's behaviour.
  [Plan 108](../plans/108-support-asynchronous-tool-results-and-the-wait-tool-on-claude-messages.md)'s
  probe and async smoke cases passed, Sonnet 4.6, Haiku 4.5 and Sonnet 5 accepted requests
  whose sampling was dropped, and Haiku 4.5 budget thinking passed with signed replay
  ([records](../validation/plan-108/smoke.md)).

## Update: no JSON mode without a schema (2026-12-26)

The adapter used to send `ResponseFormat.JsonObject` as the schema `{"type":"object"}`. Under
`2026-10-21` the API returned HTTP 400 for that schema on all 16 Claude models in the catalog,
because every object must set `additionalProperties` to `false`. Adding that key would allow only
`{}`, so no schema expresses "any JSON object".

`mkAnthropicOutputConfig` therefore refuses `JsonObject` locally with `InvalidRequest` and names
`JsonSchema` as the alternative. The rule belongs to the API and applies to every model, so it is
in the adapter and is not a catalog fact under
[0009](0009-provider-capability-facts-live-in-the-generated-catalog-record.md). A caller's
`JsonSchema` is still sent unchanged, so a compatible host with looser rules stays reachable.
[Probe results](../validation/plan-109/smoke.md)
