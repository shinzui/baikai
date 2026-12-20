---
title: Provider capability facts such as thinking style and sampling support live in the generated catalog record and never in a hand table
status: accepted
date: 2026-08-27
---

# Provider capability facts such as thinking style and sampling support live in the generated catalog record and never in a hand table

## Context

Two facts about an Anthropic model generation cannot be recovered from
anything baikai already knows. Which extended-thinking request shape the
generation accepts — the older budget shape
`{"type":"enabled","budget_tokens":N}` or the newer
`{"type":"adaptive"}` — is one; whether it accepts the sampling
parameters `temperature`, `top_p` and `top_k` is the other. Sending the
wrong answer is not a degraded call, it is an HTTP 400.

Neither fact is derivable from the base URL, which names a host and not a
generation, and neither is derivable from the model id, though baikai
tried. `defaultAnthropicThinkingStyle` in `baikai/src/Baikai/Compat.hs`
was a prefix table:

```haskell
defaultAnthropicThinkingStyle modelId
  | adaptive "claude-opus-4-6" = AnthropicThinkingAdaptive
  | adaptive "claude-opus-4-7" = AnthropicThinkingAdaptive
  | adaptive "claude-opus-4-8" = AnthropicThinkingAdaptive
  | adaptive "claude-fable-5" = AnthropicThinkingAdaptive
  | otherwise = AnthropicThinkingBudget
```

`Baikai.Model.anthropicMessagesCompatFor` overlaid it on every model
whose `compat` was `CompatNone`, which was every model in the generated
catalog. The table did not know `claude-sonnet-5`, so the newest Sonnet —
an id a caller reads straight out of `Baikai.Models.Generated` — got
`budget_tokens` and a 400 on any thinking request. It did not know
`claude-sonnet-4-6` either. Sampling support was worse: it was not
modelled at all, so `temperature` went to every Anthropic model
unconditionally.

The failure mode is structural, not clerical. The catalog is regenerated
from `baikai/data/models/*.json` whenever the model list is refreshed;
the table is a Haskell literal nobody refreshes at the same time. A new
generation therefore arrives in the catalog already carrying the wrong
wire facts, and nothing in the build says so. The 2026-08 review recorded
this as C.1 (`docs/reviews/correctness-and-api-review-follow-up.md`).

## Decision

A fact about what a provider or model generation accepts on the wire is a
field of the compatibility record carried by the model's generated
catalog entry. It is sourced from the catalog data and the fetcher's
curation, and no adapter consults a table keyed by model id.

Concretely:

- `Baikai.Compat.AnthropicMessagesCompat` carries both facts:
  `thinkingStyle` (already there) and `supportsSamplingParameters` (new,
  default `True`). The record is the right home because it already exists
  to carry per-host and per-generation wire quirks.
- `anthropicInclude` in `baikai/fetch/FetchModelsCore.hs` — the one place
  a human vets an Anthropic id into the catalog — is a
  `Map Text AnthropicGenerationFacts`, each entry carrying a dated
  comment naming its source, exactly as the `overrides` table does. An id
  cannot be curated in without its facts, and a wholesale refresh cannot
  lose them.
- The fetcher renders the facts as a per-model `"compat"` block in
  `baikai/data/models/anthropic.json`, so `git diff` on the JSON stays
  the review surface for a generation change.
- `baikai-gen-models` refuses an `anthropic-messages` entry that reaches
  it without such a block (`checkAnthropicCompat` in
  `baikai/gen/GenModelsCore.hs`). Falling back to host auto-detection
  would silently reintroduce the guess, so the generator dies instead.
- `Baikai.Model.anthropicMessagesCompatFor` returns the explicit record
  when there is one and host auto-detection otherwise. The model id is
  never consulted.
- `defaultAnthropicThinkingStyle` is deprecated and unused; it is removed
  at the next major (`docs/plans/67-freeze-the-public-surface.md`).

## Consequences

A hand-rolled model — one built from `emptyModel` or `mkModel` rather
than taken from the catalog — states its own facts or starts from a
catalog value. `CompatNone` now means the budget style with sampling
supported, which is what every generation before Opus 4.7 and every known
Anthropic-compatible host accepts; a hand-rolled model naming an
adaptive-era id and leaving `compat` at `CompatNone` gets the budget
shape and a 400, and must set
`CompatAnthropicMessages (defaultAnthropicMessagesCompat {thinkingStyle = AnthropicThinkingAdaptive, supportsSamplingParameters = False})`.
This is the deliberate trade: a wrong answer that a caller wrote is
better than a wrong answer baikai guessed on their behalf.

Adding a model generation is a reviewed catalog change rather than a code
change: an `anthropicInclude` entry with its dated source comment, a
fetch or a hand edit of the JSON, a regeneration, and a row in
`CatalogSpec`'s pinned table. The generator's refusal and that table are
what make a missing fact a build failure rather than a runtime 400.

The rule generalises past thinking and sampling. Any future
"this generation rejects X" fact belongs in the same place, and any
future adapter that wants to branch on the model id should add a field
instead.

Where the facts themselves are wrong — the curated table is written from
the Anthropic API reference, not from a live probe — the fix is one map
entry, a regeneration and a Decision Log note. The keyed smoke cases in
`baikai-smoke/test/ThinkingSmoke.hs` are where the table meets reality.

## OpenAI endpoint facts (2026-09-07)

The same contract now applies to OpenAI Chat Completions. Its compatibility
record carries `supportsToolCalls`, `supportsSamplingParameters`, and
`supportedReasoningEfforts`. Host defaults preserve unconstrained behavior;
an explicit effort list must be nonempty, unique, and ascending in catalog
JSON. The OpenAI curation map preserves per-model restrictions across refreshes,
and the generator renders them into the model record. Endpoint availability
and model-wide tool support are separate facts: Astra's Chat binding carries
`supportsToolCalls = False` even when the upstream model advertises tools.
The adapter validates tool requests before resolving credentials or dispatching.
Its shaping path both applies sampling/effort policy and supplies the translation
used by strict evidence, so the preflight description agrees with wire output.
Tests through complete and streaming registry dispatch prove local refusals;
catalog generation alone does not establish provider execution.

The catalog now supports a per-model `api` override, inherited from the file
when absent. Responses compatibility has its own catalog discriminator and
renderer. Fetch curation emits the override and endpoint facts together;
Astra selects Responses while older OpenAI entries retain the Chat default.
The fetch-to-generator round-trip test verifies both routes in one catalog.

Anthropic forced tool choice is another independent generation fact:
`supportsForcedToolChoice` is False for Fable 5.1 and explicitly True for the
curated predecessors. It is preserved by fetch/generation and checked before
request preparation. Adaptive thinking alone does not determine this flag.
Legacy persisted compat records default the new field to True; unsupported
required/named choices produce a local error naming auto/none alternatives.

## Anthropic fast mode (2026-09-07)

`supportsFastMode` follows the same catalog contract and defaults to False for
unannotated models and legacy persisted compat records. `Model.fastModeCost`
holds prices separately from wire facts. Fetch curation derives availability
from optional curated rates, and generation rejects disagreement in either
direction, naming the model. Request mapping, automatic beta headers and the
preflight evidence describer share `planSpeed`; unsupported fast preferences
produce a non-thinking adjustment. Model and caller header overrides retain
their existing precedence.

## Summarized thinking display (2026-09-07)

Adaptive thinking requests explicitly send `display: summarized`. The existing
catalog `thinkingStyle` selects those requests; no second flag duplicates it.
The current provider documentation permits display in both budget and adaptive
objects. Budget requests deliberately retain their existing shape and summary
default, and an absent thinking preference remains absent. This is a request
policy, not a claim that display is unsupported on budget models. If a future
provider needs a distinct display restriction, add an independently sourced
capability fact rather than a model-id test.

## Per-transport facts are declared by the provider (2026-09-30)

This record governs facts that vary by model generation. A fact that is
invariant across every model a transport can reach is not one of them and
does not belong in the catalog: it is declared on the registered
`ApiProvider`, with a pure table keyed by the `Api` tag for callers that
hold only a `Model`. `strengthCeiling` / `Evidence.declaredStrength` was
the first such pair; `structuredOutput` /
`ResponseFormat.declaredStructuredOutput` (whether a `JsonSchema` request
reaches a mechanism the host enforces) is the second
([plan 87](../plans/87-pass-structured-output-schemas-through-the-claude-and-codex-cli-providers.md)).
The provider's field is authoritative — for a caller-registered `Custom`
transport the table can only say `NoStructuredOutput` — and the table must
agree with the built-in providers, which set their field from it. Keying
on the transport tag is not the model-id branching this record forbids; if
such a fact ever starts varying by model, it moves into the compatibility
record like any other.

## Judgment output (2026-10-25)

`Model.outputKind` carries `GenerativeOutput` or `JudgmentOutput`; `isJudgmentOnly`
reads that fact. Old JSON defaults to generative. The generator and fetch renderer
preserve the field and the `InputData` modality. The TypeSafe aliases declare
judgment output explicitly; no caller infers it from their names. See
[0028](0028-judgments-are-a-provider-neutral-core-protocol.md) for protocol ownership.

## Thinking off is an independent capability (2026-10-25)

The shared `ThinkingNone` preference does not follow from reasoning support or
adaptive thinking style. `supportsThinkingDisabled` explicitly records whether
an Anthropic model accepts `thinking.type: disabled`; its false default keeps
legacy persisted and caller-built records from inventing support. Curated
catalog entries carry the checked fact through fetch and generation. Existing
OpenAI accepted-effort lists include or exclude none per model; no adapter
branches on a model identifier.

Sonnet 5.5's `between_tools` suppresses up-front thinking but still permits
thinking blocks between calls. Full disable does not silently mean that
partial mode. It remains a recorded best-effort substitution, rejected by
strict evidence, until a distinct partial-thinking preference is designed.

## Native cache policies are endpoint facts (2026-10-25)

An optional `NativeCachePolicy` belongs to each OpenAI compatibility record.
The sum distinguishes explicit unsupported, independently accepted legacy
`in_memory`/`24h` values, and modern `30m` with optional `12h` and explicit prefix
breakpoints. Modern and Anthropic-style controls cannot share a binding. Explicit
policy overrides old flags; absent policy preserves prior Responses mappings and
leaves native Chat controls disabled. Runtime preparation validates caller-built
models before credentials, and catalog generation validates curated facts and
modern Long prices. No adapter infers these capabilities from model identifiers.

A supported requested duration permits the adapter to mark one non-empty stable
system prefix while keeping implicit conversation caching enabled. Responses
moves the original text into one developer input block because `instructions`
cannot carry a breakpoint; Chat retains its instruction role. Unrequested controls
preserve wire shape. API documentation disagreement does not establish capability:
modern Long remains disabled until endpoint acceptance and prices are verified.
A funded 2026-10-25 probe and shared-prefix pair establish Luna Responses `12h`;
that binding enables Long with its base and tier rates. GPT-5.6 Chat returned
HTTP 400 for `12h` and stays Short-only. Evidence for one binding never grants
Long to another model or endpoint.

## Anthropic assistant prefills (2026-11-20)

`assistantPrefillPolicy` records whether a Messages binding rejects a final
assistant turn unconditionally or only when thinking is enabled. An omitted
policy preserves pass-through for persisted and caller-built records.
Apply the policy to the last mapped role after dropping empty assistant
artifacts. Use the effective thinking field after applying output caps.
Earlier assistant history can still be replayed. Appending a matching tool
result produces the user turn needed to continue after a tool call.
[Claude API errors](https://platform.claude.com/docs/en/api/errors#prefill-not-supported)

## Async tools and the 2026-10-21 API version (2026-12-19)

`supportsAsyncTools` records whether an Anthropic model accepts running tool results and the
`wait_20261101` tool. It follows this record's contract: it is curated with a source, rendered
into `anthropic.json` and generated. The Models API's `capabilities.async_tools.supported`
is a source for curators, never a request-time lookup.

Since the Claude adapter sends `anthropic-version: 2026-10-21`
([0033](0033-the-claude-adapter-sends-one-pinned-anthropic-api-version.md)), that API version
forbids sampling on every model, whatever this field says. `supportsSamplingParameters` stays
in the record as a fact about the model under `2023-06-01`, and the Claude adapter no longer
reads it. A rule the API version imposes on every model belongs to the adapter and its pinned
version, not to the catalog.
