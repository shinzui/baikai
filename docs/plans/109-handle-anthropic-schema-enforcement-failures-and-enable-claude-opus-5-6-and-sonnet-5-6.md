---
id: 109
slug: handle-anthropic-schema-enforcement-failures-and-enable-claude-opus-5-6-and-sonnet-5-6
title: "Handle Anthropic schema enforcement failures and enable Claude Opus 5.6 and Sonnet 5.6"
kind: exec-plan
created_at: 2026-12-26T19:40:30Z
intention: "intention_01masxvemhe0crc5wwrpmyssrk"
provenance:
  created_by:
    model: "claude-opus-5-6"
    harness: "claude-code"
    at: 2026-12-26T19:40:30Z
  revisions:
    - model: "claude-opus-5-6"
      harness: "claude-code"
      at: 2026-12-26T20:18:37Z
      mode: "implement"
      note: "Implement the stop-reason mapping, both bindings and the live cases"
---

# Handle Anthropic schema enforcement failures and enable Claude Opus 5.6 and Sonnet 5.6

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

Anthropic released `claude-opus-5-6` and `claude-sonnet-5-6` on 2026-12-21. Both can end an
HTTP 200 response with a new stop reason, `schema_enforcement_failed`. It means the output did
not match the JSON schema the caller asked for, and Anthropic says to discard the response.
Baikai's Claude adapter reports that response as a normal success today, so a caller who asked
for schema-conforming JSON would receive incomplete or empty text with no error.

After this plan, such a response ends in an error the caller can see, with its usage and cost
still recorded. With that in place, the catalog offers `anthropic_claude_opus_5_6` and
`anthropic_claude_sonnet_5_6` with correct prices and request rules. To see it working, run the
live smoke cases in Concrete Steps. The text and tool cases succeed on both models, and the
recursive-schema case returns a terminal error naming `schema_enforcement_failed`.


## Progress

- [x] Milestone 1 (2026-12-26): a `schema_enforcement_failed` stop yields a `DecodeFailure` error on
  the streaming and blocking routes and in both tool loops, with usage and cost kept. Refusals stay
  `ContentFiltered`, and ADR 0018 records the rule. Five of the six new `SseSpec` cases failed before
  the change; all 525 Claude tests pass after it.
- [x] Milestone 2 (2026-12-26): both models are generated from curated facts and prices. The fetched
  candidate and the generated module each gained exactly two entries. The core (892), Claude and
  OpenAI (379) suites, `smoke-options` and `doc-shapes` pass.
- [x] Milestone 3 (2026-12-26): the live text, tool and schema-failure cases passed on the first
  attempt, and `JsonObject` is shown to fail on every Claude model and is now refused locally.
  [Results](../validation/plan-109/smoke.md)


## Surprises & Discoveries

- The audit on 2026-12-26 found that the released SDK, `claude-hs` 0.1.0.0, has no constructor for
  this stop reason. It decodes it as `UnknownStopReason "schema_enforcement_failed"`. The adapter's
  `mapStopReason` sends every `UnknownStopReason` to `Stop`, so the turn ends in `EventDone`.
- `runAsyncToolLoop` makes this worse. On `Stop` with a worker still running, `asyncLoop` appends the
  response to the conversation and continues, which keeps a response that must be discarded.
- No shipped binding is exposed. Anthropic returns this stop reason only on models later than
  Claude 5.5, and its migration guides say Opus 5.5 and earlier models do not return it.
- The `JsonObject` probe on 2026-12-26 found an existing defect. The API returned HTTP 400 for the
  schema `{"type":"object"}` on all 16 Claude catalog models: "For 'object' type,
  'additionalProperties' must be explicitly set to false". `JsonObject` therefore already failed on
  every shipped Claude binding.


## Decision Log

- Decision: leave both model IDs out of `anthropicInclude` until Milestone 1 is complete.
  Rationale: structured output is a supported Baikai feature, and enabling the models first would
  ship a silent false success. Plan 105 handled Fable 5.2's missing prefill guard the same way.
  Date: 2026-12-26

- Decision: report `schema_enforcement_failed` as `ErrorReason` with category `DecodeFailure`, not
  `ContentFiltered` or `TransientError`.
  Rationale: the response could not be delivered in the requested shape, which is what
  `DecodeFailure` means, and the CLI providers already use it for missing structured output.
  Nothing was filtered. `TransientError` would make `isRetryable` true, and generic retry code
  would then repeat a billed request that some schemas fail every time. The message says that a
  limited retry can succeed.
  Date: 2026-12-26

- Decision: match the text in `UnknownStopReason` and keep the current SDK.
  Rationale: the released SDK preserves the exact string. A later `claude-hs` release may add a
  constructor, and the adapter's exhaustive match will then fail to compile until it is handled.
  Date: 2026-12-26

- Decision: other unrecognized stop reasons keep mapping to `Stop`.
  Rationale: their meaning is unknown, and ADR 0018 forbids reporting a failure without evidence of
  one. Changing that is a separate question from this release.
  Date: 2026-12-26

- Decision: refuse `JsonObject` in the adapter for every Claude model, not through a catalog fact.
  Rationale: Milestone 3 proposed a catalog fact for the models shown to reject it. All of them do,
  because the rule belongs to the API's schema validation. A flag with one value would describe
  nothing. ADR 0033 records the rule.
  Date: 2026-12-26


## Outcomes & Retrospective

Completed on 2026-12-26. A response that Anthropic says to discard now reaches the caller as a
`DecodeFailure` with its usage and cost, and neither tool loop keeps it. Opus 5.6 and Sonnet 5.6 are
in the catalog and passed live text, tool, signed-replay and structured-output checks. The recursive
schema produced the real stop reason and the expected error.

The live probe also showed that `JsonObject` had never worked on the current Claude API version. No
test had sent it to the provider. It is now refused locally with a message that names `JsonSchema`.

Not checked live: asynchronous tool results on the two new models, and Opus 5.6's data-retention
error, because the test account meets the requirement. The async path is the one plan 108 verified on
other models.

ADR 0018 records the stop-reason rule and ADR 0033 the JSON rule. No friction entries were recorded.


## Context and Orientation

Baikai is a multi-package Haskell library that sends requests to several model providers. The
generated catalog, `baikai/src/Baikai/Models/Generated.hs`, holds one exported record (a "binding")
per model. It is generated from `baikai/data/models/*.json` and must never be edited by hand.
`baikai/fetch/FetchModelsCore.hs` curates that JSON. Its `anthropicInclude` map gives each Claude
model its request rules, and `pricingPolicies` holds one-hour cache-write prices.

The Claude Messages adapter is in `baikai-claude/src/Baikai/Provider/Claude/`.
`Internal/Request.hs` builds requests. `Internal/Stream.hs` folds server events into an `Assembler`
record and emits Baikai events. A successful stream ends in `EventDone` and a failed one in
`EventError`, which carries a `BaikaiError` with a category. The blocking route folds the same
stream. In `Internal/Stream.hs`, `mapStopReason` translates the provider's stop reason. The
`MessageStop` branch then treats every `ErrorReason` as a refusal and builds a `ContentFiltered`
error, so changing the mapping alone would mislabel this failure as a refusal.

`baikai/src/Baikai/Provider/Registry.hs` holds `runToolLoop` and `runAsyncToolLoop`. Both return as
soon as a response carries an error, so neither needs its own change.

Structured output is requested with `Options.responseFormat`. `JsonSchema` sends the caller's
schema unchanged in `output_config.format`. Baikai never sends `strict` tool definitions, so the
strict-tool form of this failure cannot occur through this adapter.

Provider facts, verified 2026-12-26:

- Both models use the Messages API, accept text and images, and have a 1,000,000-token context and
  a 128,000-token output limit. Adaptive thinking is always on. Effort runs from low to max and
  defaults to medium. They support asynchronous tool results.
- Both reject disabled thinking, forced or named tool choice, sampling fields and assistant prefill
  (a partial answer placed last in the request).
- Prices per million input, output, cache-read, five-minute-write and one-hour-write tokens are
  $4, $20, $0.20, $5 and $8 for Opus 5.6, and $2, $10, $0.10, $2.50 and $4 for Sonnet 5.6. Neither
  has a long-context tier.
- Fast mode for Opus 5.6 is offered only on Google Cloud, and Sonnet 5.6 has none. Neither has it on
  `api.anthropic.com`, the host the catalog uses.
- Opus 5.6 requires 30-day data retention unless the organization is eligible for zero data
  retention. Other requests return HTTP 400. Sonnet 5.6 has no such requirement.
- Structured outputs on these models reject nonstandard schema keywords such as `nullable` and
  `x-*` with HTTP 400.
- Editing earlier turns invalidates later thinking blocks and returns HTTP 400. Baikai replays
  signed and redacted blocks unchanged and in order. Opus 5.6 can read thinking from Sonnet 5.6,
  Fable 5.2 and Opus 5.5. Sonnet 5.6 thinking carries over only to Opus 5.6, and Opus 5.6 thinking
  carries over to no other model.

Sources: [Opus 5.6 overview](https://platform.claude.com/docs/en/models/opus-5-6/overview),
[Opus 5.6 migration](https://platform.claude.com/docs/en/models/opus-5-6/migration-guide),
[Sonnet 5.6 overview](https://platform.claude.com/docs/en/models/sonnet-5-6/overview),
[Sonnet 5.6 migration](https://platform.claude.com/docs/en/models/sonnet-5-6/migration-guide),
[stop reasons](https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons#schema-enforcement-failed),
[schema troubleshooting](https://platform.claude.com/docs/en/build-with-claude/structured-outputs/troubleshooting),
[schema rules](https://platform.claude.com/docs/en/build-with-claude/structured-outputs/schema-rules#schema-keywords),
[pricing](https://platform.claude.com/docs/en/about-claude/pricing),
[fast mode](https://platform.claude.com/docs/en/build-with-claude/fast-mode#feature-availability) and
[data retention](https://platform.claude.com/docs/en/manage-claude/api-and-data-retention#model-specific-data-retention-requirements).

Relevant decisions:

- [ADR 0018](../adr/0018-a-provider-stop-reason-with-no-baikai-equivalent-maps-to-the-nearest-truthful-one.md)
  says a stop reason maps to the constructor that is truthful about whether the call failed, and
  that `Baikai.StopReason` does not widen without a behaviour that needs it.
- [ADR 0009](../adr/0009-provider-capability-facts-live-in-the-generated-catalog-record.md) puts model
  rules in the catalog, never in adapter tables keyed by model ID.
- [ADR 0002](../adr/0002-requested-translated-observed-are-never-collapsed.md) keeps requested,
  translated and observed facts separate.
- [ADR 0020](../adr/0020-pricing-policies-and-calculation-bases-are-explicit.md) prices cache writes by
  the duration actually sent.


## Plan of Work

### Milestone 1. Report the failure truthfully

In `baikai-claude/src/Baikai/Provider/Claude/Internal/Stream.hs`, map
`UnknownStopReason "schema_enforcement_failed"` to `ErrorReason`, before the general
`UnknownStopReason` case. Record in `Assembler` which failure occurred, so that `MessageStop` can
choose the error. A refusal keeps its current error, category and explanation. A schema failure uses
`decodeError` with a message that names `stop_reason=schema_enforcement_failed`, says the output did
not match the requested schema and must be discarded, and says a limited number of retries can
succeed. The rule depends on the stop reason alone and must not look at the model ID.

Keep the partial content, response ID, usage and cost on the error message, as refusals do. The
request is billed. A tool call left open when the message stops must not reach a dispatcher.

Add fixtures to `baikai-claude/test/SseSpec.hs` beside the existing refusal test. Use a Fable 5.2
binding, because the new models are not in the catalog yet. Cover these cases:

- partial JSON text, and no content at all, on the streaming and blocking routes. Assert the
  category, `isRetryable = False`, the observed usage and a nonzero cost;
- a refusal, which still yields `ContentFiltered` with its category;
- an invented unknown stop reason, which still yields `Stop`;
- `runToolLoopWith` and `runAsyncToolLoopWith` with a worker still running. The returned history must
  not contain the failed response, and the running call must appear in `abandonedCalls`.

Update ADR 0018 with this case and with the treatment of unknown reasons. Its text says there is no
wildcard, but the SDK's `UnknownStopReason` constructor now acts as one. In
`docs/user/models-and-providers.md`, describe the error next to the refusal section and tell callers
to use structured output only from a successful response.

### Milestone 2. Enable both models

Add both IDs to `anthropicInclude` with the facts below and a dated source comment.

```haskell
asyncTools (adaptiveNoSampling & #supportsForcedToolChoice .~ False & #supportsThinkingDisabled .~ False)
```

`adaptiveNoSampling` already marks prefill unsupported and leaves `fastModeCost` empty. Do not reuse `opus55Facts`, which includes fast rates. Add `PricingPolicy [] (Just 8)`
for Opus 5.6 and `PricingPolicy [] (Just 4)` for Sonnet 5.6. The models.dev values fetched on
2026-12-26 match the official base prices and limits, so no override is needed.

Extend `expectedAnthropicFacts` in `baikai/test/CatalogSpec.hs`, `anthropicModels` in
`baikai-claude/test/ThinkingSpec.hs`, and the pricing cases in `baikai/test/FetchModelsSpec.hs` and
`baikai/test/PricingPolicySpec.hs`. For both bindings, show that:

- thinking off becomes low effort with `EffortClamped`, and an unset preference sends no effort;
- forced and named tool choice and a final assistant turn fail before credentials are read;
- `SpeedFast` is dropped with `fast_mode_dropped_unsupported_model`;
- one million cache-write tokens cost $5 and $8 on Opus 5.6, and $2.50 and $4 on Sonnet 5.6, for the
  short and long durations;
- the two-round signed replay fixture in `baikai-claude/test/FableContractsSpec.hs` keeps every
  thinking block unchanged.

Update `docs/user/models-and-providers.md` with the prices, the medium default effort, the missing
fast mode, the Opus 5.6 retention requirement, the rejected schema keywords, append-only history and
the direction in which thinking carries between models. Add an Unreleased changelog entry.

### Milestone 3. Verify live

Add `opus56` and `sonnet56` stems to `modelCases` in `baikai-smoke/test/SmokeOptions.hs`, which
creates a text and a tools case for each. Extend the observed-model, endpoint and signed-replay
checks in `baikai-smoke/test/NewModelsSmoke.hs` from Fable 5.2 to these models. Add a standalone
`schema-failure-sonnet56` case that sends the schema below with at least 1,024 output tokens.
Anthropic documents this schema as one that always produces the new stop reason.

```json
{"type":"object","properties":{"next":{"$ref":"#"}},"required":["next"],"additionalProperties":false}
```

The case passes only if the provider's own response carries `schema_enforcement_failed` and Baikai
returns the Milestone 1 error. Update the case count and credential mapping in
`baikai-smoke/test/SmokeOptionsSpec.hs`.

One question is open. `ResponseFormat.JsonObject` sends the bare schema `{"type":"object"}`, while
Anthropic's schema rules require `additionalProperties: false` and say an object with no properties
can only return `{}`. Send one bounded `JsonObject` request to Sonnet 5.6 and one to Opus 5.5, and
record both results. If the provider rejects it, make `mkAnthropicOutputConfig` refuse `JsonObject`
locally with an `InvalidRequest` that recommends `JsonSchema`, for the models shown to reject it, by
way of a catalog fact. If it is accepted, document what it returns. Do not choose a fix before the
result is known.


## Concrete Steps

Run everything from the repository root. Milestone 1 needs only the Claude suite.

```bash
cabal test baikai-claude:baikai-claude-test
```

For Milestone 2, fetch into a temporary directory and compare.

```bash
candidate_dir=$(mktemp -d "${TMPDIR:-/tmp}/baikai-models.XXXXXX")
cabal run baikai-fetch-models -- --provider anthropic --out-dir "$candidate_dir"
diff -u baikai/data/models/anthropic.json "$candidate_dir/anthropic.json"
```

The diff should add exactly the two new entries. Copy only those, then regenerate and test.

```bash
cabal run baikai-gen-models
env -u OPENAI_KEY -u OPENAI_API_KEY TASTY_NUM_THREADS=1 cabal test baikai:baikai-test baikai-claude:baikai-claude-test baikai-smoke:doc-shapes baikai-smoke:smoke-options
fourmolu --mode check baikai/fetch/FetchModelsCore.hs baikai/test/CatalogSpec.hs
git diff --check
```

For Milestone 3, run each live case by name so that a failure does not repeat paid successes.

```bash
direnv exec . cabal test baikai-smoke:baikai-smoke --test-show-details=direct --test-options='--new-models --require-keys --case sonnet56-text'
direnv exec . cabal test baikai-smoke:baikai-smoke --test-show-details=direct --test-options='--new-models --require-keys --case sonnet56-tools'
direnv exec . cabal test baikai-smoke:baikai-smoke --test-show-details=direct --test-options='--new-models --require-keys --case opus56-text'
direnv exec . cabal test baikai-smoke:baikai-smoke --test-show-details=direct --test-options='--new-models --require-keys --case opus56-tools'
direnv exec . cabal test baikai-smoke:baikai-smoke --test-show-details=direct --test-options='--require-keys --case schema-failure-sonnet56'
```


## Validation and Acceptance

The new Milestone 1 tests fail before the change, because the terminal event is `EventDone`, and pass
after it. On both routes the caller sees a `DecodeFailure` whose message names the stop reason, with
usage and cost present.

For Milestone 2, the generated diff adds two bindings and changes no others, and the offline suites
pass.

For Milestone 3, each text and tool case reports `ran = true`, `status = "passed"`, the expected
observed model and the endpoint `https://api.anthropic.com/v1/messages`. Each tools case dispatches
the test tool, returns its timestamp and matches the signed blocks on the follow-up request. If a
tool turn has no signed block, keep that result and repeat only that case at higher effort. The
schema case returns the documented error. Save redacted output under `docs/validation/plan-109/`, one
file per attempt.

A missing key, a skipped case or a retention error on Opus 5.6 leaves that live acceptance open.
Offline tests do not replace it.


## Idempotence and Recovery

Fetching, generation and offline tests can be repeated safely. Never replace
`baikai/data/models/openai.json` with fetched output. models.dev no longer lists eight shut-down
OpenAI models that Baikai still ships, and
[plan 89](89-carry-the-claude-sonnet-4-5-binding-through-its-retirement-without-silent-catalog-removal.md)
owns their removal. Milestone 1 is safe to release alone. If live checks fail after Milestone 2,
remove the two unreleased entries and regenerate.


## Interfaces and Dependencies

This plan owns the stop-reason mapping in the Claude adapter and the two new bindings. It adds no
constructor to `Baikai.StopReason` or `Baikai.Error.ErrorCategory`, and it needs no dependency
change. The SDK is `mori://shinzui/claude-hs/repos/claude-hs`. Hackage's latest release was 0.1.0.0
on 2026-12-26. Check Hackage again before starting, in case a newer release has a constructor
for this stop reason. No other open plan has to finish first.

Revision 2026-12-26. Implementation replaced the proposed `JsonObject` catalog fact with an
adapter-wide refusal, after the probe showed that every Claude model rejects the schema.
