---
timestamp: "2026-12-27T06:05:18Z"
type: Reference
title: Models & Providers
description: Reference model records, the generated catalog, provider registries, and compatibility.
docId: DOC-7
tags: [models, providers, catalog, registry, compatibility]
generated:
  by: human:nadeem
  at: 2026-08-27T23:10:08Z
---

# Models & Providers

A `Model` record is everything baikai needs to dispatch a request:
which API to use, which host to call, what the per-million-token
costs are, what the context window and output cap are, and which
compatibility quirks apply. The generated catalog
(`Baikai.Models.Generated`) ships one ready-made `Model` per
shipped catalog entry; you can also hand-roll one for a host the
catalog doesn't cover.

## The generated catalog

```haskell
import Baikai.Models.Generated qualified as Models

Models.anthropic_claude_opus_4_8
Models.anthropic_claude_sonnet_4_6
Models.anthropic_claude_haiku_4_5
Models.anthropic_claude_haiku_5_5
Models.anthropic_claude_fable_5
Models.anthropic_claude_fable_5_1
Models.anthropic_claude_fable_5_2
Models.anthropic_claude_sonnet_5_5
Models.deepseek_deepseek_chat
Models.deepseek_deepseek_reasoner
Models.openai_gpt_5_5
Models.openai_gpt_6_astra
Models.openai_gpt_6_1_sol
Models.openai_gpt_6_1_terra
Models.openai_gpt_5_mini
Models.openai_gpt_4o_mini
Models.openai_o3
Models.openrouter_anthropic_claude_sonnet_4
Models.openrouter_openai_gpt_4o_mini
```

That list is a sample, not the catalog: `Models.allModels` is the whole
of it, including every `deepseek_*` and
`openrouter_*` binding.

The identifiers are `<provider>_<modelId>` with non-identifier
characters (slashes, dashes, dots) replaced by underscores. Each
value is a fully populated `Model` carrying the right `Api` tag,
`baseUrl`, costs, context window, max-output cap, and compat
record. Use it directly or override fields with a record update:

```haskell
let model =
      Models.openai_gpt_4o_mini
        { maxOutputTokens = 256
        , baseUrl = "https://my-openai-proxy.example.com"
        }
```

The catalog is auto-generated. Source of truth: the JSON files
under `baikai/data/models/`. Regenerate after editing them:

```bash
cabal run baikai-gen-models
```

(Run from anywhere in the repo — the executable locates
`baikai.cabal` by walking up from the current directory.) The
`CatalogSpec` test in `cabal test all` catches drift between the
JSON sources and the committed `Baikai.Models.Generated`.

For a provider release refresh, use the repository's
[update-models skill](../../agents/skills/update-models/SKILL.md).

The September 2026 additions include `openai_gpt_6_astra` and
`anthropic_claude_fable_5_1`. [GPT-6 Astra](https://developers.openai.com/api/docs/models/gpt-6-astra)
uses `OpenAIResponses`, with a 1,050,000-token context and 128,000-token output
limit. Register `Baikai.Provider.OpenAI.Responses` to use this binding for text,
function tools and structured output. The existing `Baikai.Provider.OpenAI.Api`
registration continues to serve Chat Completions models. Temperature and top-p are omitted with adjustment
evidence; minimal reasoning becomes low, which strict evidence mode refuses.
Low through max are preserved. See the
[migration guidance](https://developers.openai.com/api/docs/guides/latest-model). Its catalog prices are standard base rates; long-context and service-tier
multipliers are not represented by the flat cost record alone. Its pricing policy
selects whole-request rates above 272,000 input tokens, counting fresh input,
cache reads and cache writes. Unsupported service products retain a standard-rate
estimate with an explicit cost-basis reason.
[Claude Fable 5.1](https://platform.claude.com/docs/en/models/fable-5-1/overview)
has a 1,000,000-token context, 128,000-token output limit, and $0.25/M cached-input
rate. The catalog uses its five-minute cache-write price, with a pricing-policy
override for one-hour writes when the shaped request actually uses that duration.

Fable 5.1 thinking is always on: leaving `Options.thinking` unset leaves the
provider default in effect. Use automatic tool choice; forced `any` or named
tool choice is rejected locally with `InvalidRequest`, before credentials or a
network worker are used. The catalog records this in
`supportsForcedToolChoice`; changing the model ID does not change the policy. Preserve thinking blocks unchanged and
keep conversation history append-only: editing earlier turns invalidates later
thinking blocks. See the [migration guide](https://platform.claude.com/docs/en/models/fable-5-1/migration-guide)
before switching existing conversations to this model.

The September 23 refresh also adds `openai_gpt_6_sol`,
`openai_gpt_6_luna`, and `anthropic_claude_opus_5_5`. Sol and Luna select
`OpenAIResponses` for function tools at their default reasoning effort; their
Chat Completions route supports function calling only with effort `none`.
They each have a 1,050,000-token context and 128,000-token output limit.
With `baikai 0.10.0.0` and `baikai-openai 0.7.3.0`, this Responses route
accepts `ThinkingNone` as well as low through max. Earlier releases cannot
request the models' optional no-reasoning mode. Sampling options are omitted
at the supported efforts and recorded as adjustments.
Their standard short-context prices per million input, cached input, cache
write, and output tokens are respectively $2/$0.20/$2.50/$10 for
[Sol](https://developers.openai.com/api/docs/models/gpt-6-sol) and
$0.10/$0.01/$0.125/$0.50 for
[Luna](https://developers.openai.com/api/docs/models/gpt-6-luna). Above
272,000 input tokens, whole-request rates double for input and cache and
rise 1.5 times for output. Baikai's pricing policy applies that threshold.

[Claude Opus 5.5](https://platform.claude.com/docs/en/models/opus-5-5/overview)
uses Messages, has a 1,000,000-token context and 128,000-token output limit,
and standard rates of $4/$0.20/$5/$20 in the same category order. One-hour
cache writes cost $8/M and the catalog selects that rate when the shaped
request uses it. Fast mode is supported with separate $8/$0.40/$10/$40 rates;
it requires account access. Thinking is always on and defaults to medium
effort when unset. Forced `any` and named tool choices are rejected locally;
preserve signed thinking blocks and append to conversation history for tool
replay. See the [migration guide](https://platform.claude.com/docs/en/models/opus-5-5/migration-guide).

The September 23 models.dev snapshot includes all three new IDs. The fetcher
renders them only after they enter the curated include sets; their facts and
prices were checked against the official pages. On 2026-09-23, all six new
live cases passed: Sol and Luna through Responses, and Opus 5.5 through
Messages. The [redacted ten-case record](../validation/plan-82/2026-09-23-complete.json)
also includes the existing Astra and Fable cases. It combines successful
selected reruns without repeating paid calls.

The replacement Anthropic key was not scoped to a workspace, so Anthropic
initially returned HTTP 400 requesting an `anthropic-workspace-id` header.
Set `ANTHROPIC_WORKSPACE_ID` to the workspace's
`wrkspc_...` ID when using such a key; the focused smoke runner sends it only
on Anthropic calls. A key scoped to one workspace needs no workspace variable.
The workspace ID is available in Claude Console
under Settings → Workspaces. The Default Workspace does not appear in the List
Workspaces API response, so an empty list does not mean this header is optional.
See [Anthropic's authentication guide](https://platform.claude.com/docs/en/manage-claude/authentication)
for workspace-scoped and multi-workspace keys.

The September 29 refresh adds `openai_gpt_6_1_sol` and
`anthropic_claude_sonnet_5_5`. Both are catalog entries on routes the existing
bindings already use. On 2026-09-30, all four new live cases passed: GPT-6.1
Sol through Responses and Sonnet 5.5 through Messages, each observed as the
requested model, with each tool case using two calls and one dispatch. The
[redacted four-case record](../validation/plan-85/2026-09-30-complete.json)
combines the first OpenAI runs with Sonnet 5.5 reruns after workspace selection
(see [plan 85](../plans/85-prove-gpt-6-1-sol-and-claude-sonnet-5-5-live-compatibility.md)).

[GPT-6.1 Sol](https://developers.openai.com/api/docs/models/gpt-6.1-sol)
supersedes `gpt-6-sol`, which remains in the catalog. It selects
`OpenAIResponses`: OpenAI supports its Chat Completions route only without
tool calling. It has a 1,050,000-token context and 128,000-token output limit,
and accepts efforts low through max; unlike GPT-6 Sol it has no `none` effort.
Sampling options are omitted and recorded as adjustments. Its standard prices
per million input, cached input, cache write, and output tokens are
$2/$0.10/$2.50/$10. Cached input costs half GPT-6 Sol's rate. The pricing
policy applies the same 272,000-token whole-request threshold, doubling input
and cache rates and raising output 1.5 times.

[Claude Sonnet 5.5](https://platform.claude.com/docs/en/models/sonnet-5-5/overview)
uses Messages, has a 1,000,000-token context and 128,000-token output limit,
and standard rates of $2/$0.10/$2.50/$10 in the same category order. Anthropic
lowered its cache-read price from $0.20 to $0.10 on 2026-10-07; the October 10
refresh carries the new rate. One-hour
cache writes cost $4/M; the catalog selects that rate when the shaped request
uses it. Sonnet 5.5 has no fast mode, so `SpeedFast` is dropped with
`fast_mode_dropped_unsupported_model`. Adaptive thinking is on by default at
`high` effort, and it defaults to omitted thinking display. As with Opus 5.5 and
Fable 5.1, forced `any` and named tool choices are rejected locally, sampling
options are dropped, and progress notes between tool calls arrive as
`thinking` blocks. Leaving `Options.thinking` unset returns those blocks empty.
Setting a level requests summarized display, which makes them readable. Baikai
never sends `thinking: {"type": "disabled"}`, which Sonnet 5.5 rejects. It
has no option for the new `between_tools` setting.

Sonnet 5.5 thinking blocks are bound to the model, the account, and the
conversation prefix. Replay them unchanged and keep history append-only. For
accounts created on or after 2026-08-31, editing an earlier turn before
replaying a later Sonnet 5.5 block returns HTTP 400. See the
[migration guide](https://platform.claude.com/docs/en/models/sonnet-5-5/migration-guide).

Opus 5.5 defaults to `medium` effort, and `ThinkingHigh` sends explicit
`high`, so Opus 5.5 honours it.

The October 2 refresh found no new models: the curated candidate matched the
committed JSON byte for byte, and neither provider's official model list had an
ID newer than GPT-6.1 Sol or Sonnet 5.5. Anthropic
[deprecated Claude Sonnet 4.5](https://platform.claude.com/docs/en/about-claude/model-deprecations)
on 2026-09-30 and retires it on 2026-11-30, after which requests through
`anthropic_claude_sonnet_4_5` fail. The binding has since been removed (see
"Claude Sonnet 4.5 removed" below). Move callers to `anthropic_claude_sonnet_5_5`,
which uses adaptive thinking, drops sampling options and rejects forced tool
choice locally (see above).

Claude Mythos 5 and Mythos 5.1 are not in the catalog: Anthropic offers them only
to approved [Project Glasswing](https://anthropic.com/glasswing) customers, and
models.dev omits them. Mythos 5.1 has Fable 5.1's API behaviour and
[standard prices](https://platform.claude.com/docs/en/about-claude/pricing), except
that it does not invalidate thinking blocks when earlier turns are edited. An
account with access can derive it from the Fable 5.1 binding:

```haskell
-- OverloadedLabels; Control.Lens ((&), (.~)); Data.Generics.Labels ()
mythos :: Model
mythos =
  Models.anthropic_claude_fable_5_1
    & #modelId .~ "claude-mythos-5-1"
    & #name .~ "Claude Mythos 5.1"
```

GPT-6 Astra gained an ultrafast service tier on 2026-09-29, and GPT-6.1 Sol on
2026-10-08. Baikai never requests a
service tier. If a project default routes a call to one, the reported tier other
than `default` or `standard` is recorded as an unsupported service tier, and the
cost remains a standard-rate estimate.

The October 10 refresh found one new model, Claude Haiku 5.5, which is curated
separately (see below). It also corrected two shipped values:

- **`anthropic_claude_sonnet_5_5`:** cache reads now cost $0.10/M, following
  Anthropic's 2026-10-07 price cut. Calls before this release overstated
  Sonnet 5.5 cache-read cost twofold from that date.
- **`anthropic_claude_sonnet_4_5`:** the context window is now 200,000 tokens.
  The 1,000,000 figure came from Anthropic's 1M-context beta, which ended on
  2026-04-30. The
  [Sonnet 4.5 page](https://platform.claude.com/docs/en/models/sonnet-4-5/overview)
  lists 200K.

At the October 10 refresh GPT-6.1 Sol was the newest OpenAI catalog entry.
The GPT-6 Luna Decisions API beta (2026-10-06) uses a separate endpoint from
the supported Responses route.

[Claude Haiku 5.5](https://platform.claude.com/docs/en/models/haiku-5-5/overview)
(`claude-haiku-5-5`, released 2026-10-07) was added on 2026-10-10 as
`anthropic_claude_haiku_5_5`. On 2026-10-10 both live cases passed, each
observed as `claude-haiku-5-5` with a standard cost basis, the tool case using
two calls and one dispatch (see the
[redacted record](../validation/plan-91/2026-10-10-haiku55.json)). It uses Messages,
has a 1,000,000-token context and 128,000-token output limit, and accepts text
and images.

Unlike every other curated Claude model, its price depends on prompt length.
Prompt length counts all input tokens, including cache reads and cache writes,
and each request is priced on its own. Up to 100,000 tokens, the rates per
million input, cached input, cache write and output tokens are
$0.10/$0.01/$0.125/$0.50. Above 100,000 tokens they are $0.50/$0.05/$0.625/$2.50
for every token in the request. One-hour cache writes cost $0.20/M up to the
threshold and $1/M above it; the catalog selects the long rate from the same tier
as the other rates when the shaped request uses the one-hour cache. Batch
discounts and US-only inference pricing do not apply, because baikai sends
neither. See [Anthropic's pricing page](https://platform.claude.com/docs/en/about-claude/pricing).

Adaptive thinking is on by default at `medium` effort, and baikai sends every
level explicitly. Sampling options are dropped and recorded as
`sampling_dropped_unsupported_api`, and `SpeedFast` is dropped because Haiku
5.5 has no fast mode. Unlike Sonnet 5.5, Opus 5.5 and Fable 5.1, Haiku 5.5
accepts forced tool choice: `ToolChoiceRequired` is sent as `{"type": "any"}`
and `ToolChoiceSpecific` as a named tool. The response then starts with the
tool call and carries no thinking block. A
[live request](../validation/plan-91/2026-10-10-forced-tool-choice.json) with
baikai's explicit adaptive thinking confirmed this on 2026-10-10. As with Sonnet 5.5, thinking blocks are
valid only for the producing account and an unchanged conversation prefix, so
replay them unchanged and keep history append-only. See the
[migration guide](https://platform.claude.com/docs/en/models/haiku-5-5/migration-guide).

### November 20 catalog refresh

The catalog bindings in this section ship in `baikai 0.11.0.0`. Use
`baikai-claude 0.7.3.1` for Claude Fable 5.2.

`openai_gpt_6_1_terra` selects `OpenAIResponses` for function tools. It takes
text and images, has a 1,050,000-token combined context, a 922,000-token input
limit, and a 128,000-token output limit. The provider accepts reasoning off and
low through max. Baikai omits sampling options and records the adjustment
across all efforts for this binding. [GPT-6.1 Terra](https://developers.openai.com/api/docs/models/gpt-6.1-terra)

On 2026-11-20, the focused text and tool cases passed on `/v1/responses`.
All three calls reported `gpt-6.1-terra` with standard token rates. The tool
case used two calls and one dispatch. These calls returned no reasoning
blocks and did not request extended cache retention.
[Redacted smoke results](../validation/model-refresh/2026-11-20-gpt-6.1-terra.json)

Terra's standard prices per million input, output, cache-read and 30-minute
cache-write tokens are $1, $5, $0.05 and $1.25. The 12-hour write price is
$2.50. Above 272,000 total input tokens, including reads and writes, the
policy doubles input and cache rates and multiplies output by 1.5 for the
whole request. Fast, Flex and Batch are separate service products. The
Responses adapter uses the standard rate as an estimate when it observes an
uncurated service tier. [OpenAI prompt caching](https://developers.openai.com/api/docs/guides/prompt-caching)

The refresh also adds the 272,000-token pricing tier for GPT-5.6 Sol and
its `gpt-5.6` alias, GPT-5.6 Terra, and GPT-5.6 Luna. The Sol and alias rates
reflected OpenAI's promotion through 2026-11-30; the December 12 refresh
restores the standard rates (see below). Messages estimates now use
the published one-hour cache-write prices for Fable 5, Haiku 4.5, Opus 4.5
through 4.7, and Sonnet 4.5, 4.6 and 5. [GPT-5.6 Sol pricing](https://developers.openai.com/api/docs/models/gpt-5.6-sol)
[GPT-5.6 Terra pricing](https://developers.openai.com/api/docs/models/gpt-5.6-terra)
[GPT-5.6 Luna pricing](https://developers.openai.com/api/docs/models/gpt-5.6-luna)
[Claude pricing](https://platform.claude.com/docs/en/about-claude/pricing)

`anthropic_claude_fable_5_2` selects Claude Fable 5.2 through Messages. It
supports streaming, `JsonSchema` output, and client function tools with
`ToolChoiceAuto`. Use `ToolChoiceNone` to disable tool use. Thinking is always
on and defaults to high effort when the caller leaves it unset. Baikai maps a request to disable
thinking to low effort and records the adjustment. It drops sampling settings
and rejects required or named tool choice locally. The binding has a 1M-token
context and a 128K-token output cap. Anthropic requires a workspace with
30-day data retention or explicit authorization. Organizations using
customer-managed encryption keys cannot use JSON output or strict tools with
this model. [Model overview](https://platform.claude.com/docs/en/models/fable-5-2/overview)
[Migration guide](https://platform.claude.com/docs/en/models/fable-5-2/migration-guide)

Fable 5.2 charges flat rates across the context window. In USD per million
tokens, standard rates are $8 for fresh input, $40 for output, $0.20 for
cache reads, $10 for five-minute cache writes, and $16 for one-hour cache
writes. On eligible usage tiers, fast mode doubles those rates to $16, $80,
$0.40, $20, and $32. Baikai uses fast rates when the response reports fast
speed. [Pricing](https://platform.claude.com/docs/en/about-claude/pricing)
[Fast mode](https://platform.claude.com/docs/en/build-with-claude/fast-mode)

An assistant prefill is a partial answer at the end of a request. Baikai
returns `InvalidRequest` before dispatch for a final assistant turn on
curated Claude 4.6 and later models, including Fable 5.2, Fable 5.1, and
Haiku 5.5. The Claude 4.5 bindings accept a prefill when the effective
request has thinking off. Use a final user turn or put instructions in the
system prompt. After a tool call, append the matching tool result.
[Claude API errors](https://platform.claude.com/docs/en/api/errors#prefill-not-supported)
[Thinking and prefills](https://platform.claude.com/docs/en/build-with-claude/thinking#response-prefill-and-forced-tool-use)

For Fable 5.2 tool continuation, preserve all signed thinking blocks,
including those with empty summaries. Keep prior messages, the system
prompt, and tools unchanged, and use the originating or a linked Anthropic
account. On the direct Claude API, a move from Fable 5.1 to 5.2 preserves
5.1 thinking. Rolling back to Fable 5.1 can continue the conversation after
the API drops the 5.2 thinking blocks.
[Migration guide](https://platform.claude.com/docs/en/models/fable-5-2/migration-guide#breaking-changes)

The focused live smoke verified text completion and a tool follow-up with
an unchanged signed thinking block. [Redacted results](../validation/plan-105/smoke.md)

OpenAI shut down `gpt-4.1-nano`, `o1`, `o3-mini` and `o4-mini` on 2026-10-23.
Their bindings compile and still appear in the catalog. Requests to the
standard OpenAI API fail. OpenAI schedules `gpt-5`, `gpt-5-mini`, `gpt-5-nano`
and `o3` for shutdown on 2026-12-11; that shutdown has now taken effect (see the
December 12 refresh below).
[Plan 89](../plans/89-carry-the-claude-sonnet-4-5-binding-through-its-retirement-without-silent-catalog-removal.md)
tracks compile-time warnings and compatibility through removal.
[OpenAI deprecations](https://developers.openai.com/api/docs/deprecations)

### December 12 catalog refresh

Neither provider released a model after GPT-6.3 Astra and Fable 5.2. The
OpenAI [model list](https://developers.openai.com/api/docs/models/all) and
[changelog](https://developers.openai.com/api/docs/changelog), and the Anthropic
[model overview](https://platform.claude.com/docs/en/models/overview) and
[release notes](https://platform.claude.com/docs/en/release-notes/overview),
were checked on 2026-12-12. The refresh corrects two shipped bindings:

- **`openai_gpt_5_6` and `openai_gpt_5_6_sol`:** OpenAI's promotion ended on
  2026-11-30. Standard rates per million input, output, cache-read and
  30-minute cache-write tokens are $5, $30, $0.50 and $6.25. Above 272,000
  input tokens the whole request costs $10, $45, $1 and $12.50. From
  2026-12-01 until this release, estimates for these bindings were too low:
  by 20% for input and cache tokens and by a third for output.
  [OpenAI pricing](https://developers.openai.com/api/docs/pricing)
- **`anthropic_claude_opus_4_8`:** Anthropic removed fast mode from Opus 4.8
  on 2026-11-30, and requests with `speed: "fast"` now return an error. The
  binding no longer advertises fast mode or fast rates. `SpeedFast` is now
  dropped and recorded as `fast_mode_dropped_unsupported_model`, so the request
  runs at standard speed instead of failing. Use Opus 5.5 for fast mode.
  [Fast mode](https://platform.claude.com/docs/en/build-with-claude/fast-mode)

Retirements reached several shipped bindings. They still compile, and requests
through them fail:

- `anthropic_claude_sonnet_4_5` has been retired since 2026-11-30. It has
  since been removed from the catalog (see below).
- `openai_gpt_5`, `openai_gpt_5_mini`, `openai_gpt_5_nano` and `openai_o3`
  have been shut down since 2026-12-11.
- `openai_gpt_4_1_nano`, `openai_o1`, `openai_o3_mini` and `openai_o4_mini`
  have been shut down since 2026-10-23.

Further shutdowns are scheduled. Anthropic deprecated
`anthropic_claude_opus_4_5` on 2026-11-23 and retires it on 2027-01-22.
OpenAI shuts down `gpt-4o`, `gpt-4o-mini`, `gpt-4.1` and `gpt-4.1-mini` on
2027-01-14, and `gpt-5.1` and `gpt-5.4-nano` on 2027-04-01.
[Anthropic deprecations](https://platform.claude.com/docs/en/about-claude/model-deprecations)
[OpenAI deprecations](https://developers.openai.com/api/docs/deprecations)

models.dev no longer lists any of the nine retired or shut-down IDs above, so
`baikai-fetch-models` omits them from its candidate output. The committed JSON
keeps them, so the bindings stay unchanged. Until
[plan 89](../plans/89-carry-the-claude-sonnet-4-5-binding-through-its-retirement-without-silent-catalog-removal.md)
adds retained entries and deprecation pragmas, a refresh must copy only the
verified changes rather than replacing the files with fetched output.

### December 26 catalog refresh

Anthropic released [Claude Opus 5.6](https://platform.claude.com/docs/en/models/opus-5-6/overview)
and [Claude Sonnet 5.6](https://platform.claude.com/docs/en/models/sonnet-5-6/overview)
on 2026-12-21. The catalog now has `anthropic_claude_opus_5_6` and
`anthropic_claude_sonnet_5_6`, described in the next section.

OpenAI released no new generally available text model after GPT-6.3 Astra. The
refresh corrects two shipped bindings:

- **`openai_gpt_5_5`:** above 272,000 input tokens the whole request costs $10,
  $45 and $1 per million input, output and cache-read tokens.
  [GPT-5.5](https://developers.openai.com/api/docs/models/gpt-5.5)
- **`openai_gpt_5_4`:** above the same threshold the rates are $5, $22.50 and
  $0.50. [GPT-5.4](https://developers.openai.com/api/docs/models/gpt-5.4)

Both bindings used the short-context rates at every length, so earlier
estimates for longer requests were half the actual input cost and two thirds of
the actual output cost.

OpenAI's [pricing page](https://developers.openai.com/api/docs/pricing) now lists
12-hour cache-write rates for GPT-6 Astra, GPT-6 Sol and GPT-6.1 Sol. Baikai
still refuses `CacheRetentionLong` on those bindings, because `12h` has not been
tested on them. See [Prompt Caching](prompt-caching.md).

Anthropic now recommends Opus 5.6 or Opus 5.5 to replace `claude-opus-4-5`, which
retires on 2027-01-22. Both have bindings. The scheduled OpenAI shutdowns are unchanged.

### Claude Opus 5.6 and Sonnet 5.6

Both models use Claude Messages for streaming text, JSON schema output, function
tools and asynchronous tool results. They accept text and images, with a
1,000,000-token context and a 128,000-token output limit.

| Model | Input | Output | Cache read | 5-minute write | 1-hour write |
| --- | ---: | ---: | ---: | ---: | ---: |
| Opus 5.6 | $4 | $20 | $0.20 | $5 | $8 |
| Sonnet 5.6 | $2 | $10 | $0.10 | $2.50 | $4 |

Prices are per million tokens and do not change with prompt length.
[Pricing](https://platform.claude.com/docs/en/about-claude/pricing)

- **Thinking:** it is always on. With no `Options.thinking`, Anthropic uses
  medium effort. `ThinkingNone` is sent as low effort and recorded as
  `effort_clamped`.
- **Tool choice and prefill:** a forced or named tool choice, or a final
  assistant message, fails locally with `InvalidRequest`.
- **Fast mode:** neither model has it on the Claude API. `SpeedFast` is dropped
  and recorded. Opus 5.6 has fast mode only on Google Cloud.
- **Data retention:** Opus 5.6 needs 30-day data retention unless your
  organization is eligible for zero data retention. Other requests return HTTP
  400. Sonnet 5.6 has no such requirement.
- **Structured output:** handle the
  [schema enforcement failure](#anthropic-schema-enforcement-failures). Schemas
  with nonstandard keywords such as `nullable` or `x-*` return HTTP 400.
- **Conversation history:** only append to it. Editing earlier messages, the
  system prompt or tools invalidates later thinking blocks and returns HTTP 400.
- **Changing models:** Opus 5.6 can read thinking from Sonnet 5.6, Fable 5.2 and
  Opus 5.5. Sonnet 5.6 thinking carries over only to Opus 5.6. Opus 5.6 thinking
  carries over to no other model.

Text, tool and structured-output requests passed live on both models on
2026-12-26. [Results](../validation/plan-109/smoke.md)
[Opus 5.6 migration](https://platform.claude.com/docs/en/models/opus-5-6/migration-guide)
[Sonnet 5.6 migration](https://platform.claude.com/docs/en/models/sonnet-5-6/migration-guide)

### Claude Sonnet 4.5 removed

`anthropic_claude_sonnet_4_5` is no longer in the catalog. Anthropic retired
`claude-sonnet-4-5` on 2026-11-30, and every request to it has returned HTTP 404
since then (checked live on 2026-12-19). Code that names the binding no longer
compiles, and `allModels` no longer contains it. Use `anthropic_claude_sonnet_5_5`. A caller who must keep the ID, for
example to read old evidence, can build the model by hand from another binding.

This removal does not wait out a deprecation release, which
[ADR 0016](../adr/0016-deprecated-names-are-removed-at-the-next-major.md) normally
requires: a binding for a model its provider has already retired can only fail at
runtime, so a compile error is the earlier and clearer failure. The other
bindings listed above as retired or shut down are unchanged for now.

Anthropic made *async tools* generally available on 2026-12-09. A tool result
can now carry `"status": "running"`, and Claude can call a built-in `wait` tool.
Anthropic compat records gain `supportsAsyncTools`, which is true for Fable 5.2,
5.1 and 5, Opus 5.5, 5 and 4.8, Sonnet 5.5 and 5, and Haiku 5.5. It is false
for Opus 4.7, 4.6 and 4.5, Sonnet 4.6 and 4.5, and Haiku 4.5. Records saved
without the key decode as false. The Claude adapter refuses a declared wait
tool or async history locally on a model whose record says false. See
[Asynchronous tool results](tools.md#asynchronous-tool-results).
[Async tools](https://platform.claude.com/docs/en/agents-and-tools/tool-use/async-tools)

Claude Mythos 5.2 (limited availability, 2026-11-09) and the
`gpt-6.3-astra-healthcare` configuration for eligible customers are not in the
catalog. Anthropic API version `2026-10-21` rejects every sampling parameter.
Since 2026-12-13 baikai sends that version, so it drops `temperature` and
`top_p` on every Claude model; see [Sampling parameters](#sampling-parameters).

### GPT-6.3 Astra

Use `baikai 0.12.0.0` and `baikai-openai 0.8.0.0` for persistent reasoning.

Select the `openai_gpt_6_3_astra` binding from `Baikai.Models.Generated` to
use OpenAI Responses with text or images. Its context window is 1,050,000
tokens with up to 128,000 output tokens. It supports function calling,
structured outputs, and 30-minute and 12-hour prompt-cache writes. The fixed
effort choices are `low`, `medium`, `high`, `xhigh` and `max`.
[OpenAI model details and Standard rates](https://developers.openai.com/api/docs/models/gpt-6.3-astra)

Set `Options.thinking` to `Just ThinkingPersistent` to give Astra up to
24 hours to work toward one goal across tool calls. Keep tool choice automatic
and preserve the original context and response items when replying to a
function call. Baikai includes the hosted clock and carries the API's original
deadline through saved history. Client timeouts, cancellation and tool-loop
turn limits can end a run earlier. If OpenAI exhausts the deadline during a
stream, Baikai returns `Length` with `reasoning_deadline_exceeded` and retains
partial content and reported usage. Longer work can consume more billable tokens.
[OpenAI persistent reasoning guide](https://developers.openai.com/api/docs/guides/persistent-reasoning)

### GPT-6.2 Astra and Sol

Use `baikai 0.11.0.0` and `baikai-openai 0.7.4.0` for these bindings and
stateless tool-turn replay.

`openai_gpt_6_2_astra` and `openai_gpt_6_2_sol` select OpenAI Responses
for streaming text, JSON schema output and function tools. Both accept text
and images, with a combined 1,050,000-token context and a 128,000-token
output cap. Reasoning efforts run from low through max. Baikai translates
none and minimal to low and records sampling options it drops.
[GPT-6.2 Astra](https://developers.openai.com/api/docs/models/gpt-6.2-astra)
[GPT-6.2 Sol](https://developers.openai.com/api/docs/models/gpt-6.2-sol)

Baikai sends a reusable `Context.systemPrompt` as the first developer item
and preserves completed output items when you continue with `appendToolResult`
or restore a saved response. Keep earlier messages, system prompt, tool
definitions, response format and effort stable across a tool loop. OpenAI can
drop later reasoning if you edit the history that precedes it.
[OpenAI prefix rules](https://developers.openai.com/api/docs/guides/keep-prefix-unchanged)
[Live replay checks](../validation/plan-104/replay.md)
[Generated binding smoke tests](../validation/plan-104/smoke.md)

#### Standard rates per million tokens

| Model | Input | Output | Cache read | 30-minute write | 12-hour write |
| --- | ---: | ---: | ---: | ---: | ---: |
| GPT-6.2 Astra | $8 | $40 | $0.40 | $10 | $20 |
| GPT-6.2 Sol | $2 | $10 | $0.10 | $2.50 | $5 |

Above 272,000 total input tokens, including cache reads and writes, the
whole request uses double input and cache prices and 1.5 times the output
price. Reported service products such as Batch, Fast and Ultrafast use
Standard-rate estimates with an explicit reason.
[GPT-6.2 Astra rates](https://developers.openai.com/api/docs/models/gpt-6.2-astra)
[GPT-6.2 Sol rates](https://developers.openai.com/api/docs/models/gpt-6.2-sol)

### Focused compatibility checks

Run the offline gate before making paid requests:

```bash
env -u OPENAI_KEY -u OPENAI_API_KEY TASTY_NUM_THREADS=1 cabal test baikai:baikai-test baikai-openai:baikai-openai-test baikai-claude:baikai-claude-test baikai-smoke:doc-shapes baikai-smoke:smoke-options
cabal test baikai-smoke:baikai-smoke --test-options='--new-models --require-keys'
```

The focused command selects Astra, Sol, Luna, GPT-6.1 Sol and Terra, and GPT-6.2 Astra and Sol through
Responses and Fable 5.1, Fable 5.2, Opus 5.5, Opus 5.6, Sonnet 5.5, Sonnet 5.6, and Haiku 5.5 through Messages. Each model gets one text case and a
deterministic tool conversation, with 4096 output tokens per request, a
120-second timeout, and at most four requests in the tool case. GPT-6.2,
Fable 5.2, Opus 5.6 and Sonnet 5.6 use high effort for their tool cases to exercise reasoning replay.
Other cases use low effort. The runner prints readable results and a
`baikai.new-model-smoke/1` JSON summary containing observed endpoint/model facts,
identifiers, cost bases, and actual call and tool-dispatch counts. It does not
print conversations or opaque thinking state. Missing required credentials fail
before any request; without `--require-keys`, missing cases are explicit skips.

To reproduce only a diagnosed failing case, append `--case` and one of
`astra-text`, `astra-tools`, `fable-text`, `fable-tools`, `fable52-text`, `fable52-tools`, `sol-text`,
`sol-tools`, `luna-text`, `luna-tools`, `opus55-text`, `opus55-tools`,
`sol61-text`, `sol61-tools`, `sonnet55-text`, `sonnet55-tools`, `haiku55-text`,
`haiku55-tools`, `opus56-text`, `opus56-tools`, `sonnet56-text`,
`sonnet56-tools`, `terra61-text`, or `terra61-tools` inside `--test-options`.
Only the selected provider's credentials are required. Preserve
each run's output separately: rerunning a live case can incur another charge.
Passing offline tests or a keyless skip does not establish live model access.
An HTTP 401 or workspace-selection HTTP 400 occurs before model execution and
does not establish compatibility. The [initial run](../validation/plan-82/2026-09-23-live-summary.json),
[authentication retry](../validation/plan-82/2026-09-23-opus55-retry.json),
and [workspace error](../validation/plan-82/2026-09-23-workspace-required.json)
retain those earlier failure boundaries.

## Adding a model to the catalog

Drop or extend a JSON file under `baikai/data/models/`. Each file
declares one provider with its `baseUrl`, `api` tag, optional
`compat` block (or `"auto"`), and a list of model entries:

```json
{
  "provider": "openai",
  "baseUrl": "https://api.openai.com",
  "api": "openai-chat-completions",
  "compat": "auto",
  "models": [
    {
      "id": "gpt-4o-mini",
      "name": "GPT-4o Mini",
      "input": ["text", "image"],
      "cost": { "input": 0.15, "output": 0.6 },
      "contextWindow": 128000,
      "maxOutputTokens": 16384,
      "enabled": true
    }
  ]
}
```

A per-model `compat` block overrides the file-level directive. Every
**Anthropic** entry carries one and must: `baseUrl` auto-detection knows
the host but cannot know the model generation, and which extended-thinking
wire shape a generation accepts — and whether it accepts sampling
parameters — is a fact of the generation:

```json
    {
      "id": "claude-sonnet-5",
      "name": "Claude Sonnet 5",
      "reasoning": true,
      "input": ["text", "image"],
      "cost": { "input": 2.0, "output": 10.0 },
      "contextWindow": 1000000,
      "maxOutputTokens": 128000,
      "compat": {
        "kind": "anthropic-messages",
        "thinkingStyle": "adaptive",
        "supportsSamplingParameters": false
      },
      "enabled": true
    }
```

Each block also states `supportsFastMode`, `supportsForcedToolChoice`,
`supportsThinkingDisabled`, `supportsAsyncTools` (running tool results and the
`wait_20261101` tool) and `assistantPrefillPolicy`. `baikai-gen-models`
**refuses** an `anthropic-messages` entry that arrives without a compat block. OpenAI models with endpoint-specific restrictions use a per-model
`api` override alongside a `compat` block. Models without an override inherit
the file-level API.

The facts come from `anthropicInclude` in
`baikai/fetch/FetchModelsCore.hs`, the one place a human vets an Anthropic
id into the catalog, so a wholesale refresh cannot lose them. Adding a
generation means adding an entry there with a dated comment naming its
source. See
[ADR 0009](../adr/0009-provider-capability-facts-live-in-the-generated-catalog-record.md).

After editing, re-run `cabal run baikai-gen-models` and commit both
the JSON change and the regenerated `Baikai.Models.Generated.hs`.

## Hand-rolled models

You don't need a catalog entry to dispatch against a host. A model needs
three things to dispatch — the `Api` tag the registry looks up, the model
id the host knows, and the base URL — and `mkModel` takes exactly those:

```haskell
mkModel :: Api -> Text -> Text -> Model

deepseek :: Model
deepseek = mkModel OpenAIChatCompletions "deepseek-chat" "https://api.deepseek.com"
```

`name` defaults to the model id and `provider` to `renderApi` of the tag.
For prices, context and output caps, or an explicit `compat`, start from
`emptyModel` and fill in the fields:

```haskell
import Baikai

llama :: Model
llama =
  emptyModel
    { modelId = "meta-llama/Meta-Llama-3-8B-Instruct-Turbo"
    , name = "Llama 3 8B Instruct Turbo"
    , api = OpenAIChatCompletions
    , provider = "together"
    , baseUrl = "https://api.together.xyz"
    , maxOutputTokens = 64
    }
```

Whichever you start from, set `api`: `emptyModel.api` is `Custom ""`,
which is registered to nothing and dispatches nowhere. That is the one
mistake a blank base makes easy, and the failure says so by name rather
than reporting an empty tag.

The OpenAI provider auto-detects the compat record from the
`baseUrl` (the `api.together.xyz` host name maps to
`ThinkingFormatTogether`, for example). Override `compat`
explicitly if you need something the auto-detection doesn't
cover.

Two things auto-detection cannot know, because they are facts about the
*model generation* rather than the host:

- **`reasoning` defaults to `False`.** `Options.thinking` reaches the
  wire only for a model that advertises reasoning support, on either API
  provider. A level on a hand-rolled model that left `reasoning` at its
  default is dropped, and the drop is recorded as
  `thinking_dropped_unsupported_model` in the call's evidence. Set
  `reasoning = True` if the model can reason.

- **A hand-rolled Anthropic model naming an adaptive-era id needs its
  compat record.** `CompatNone` means the budget thinking shape with
  sampling parameters supported, which every generation before Opus 4.7
  accepts. If your `modelId` is `claude-sonnet-5`, `claude-opus-4-7`,
  `claude-opus-4-8`, `claude-opus-5` or `claude-fable-5`, write:

  ```haskell
  compat =
    CompatAnthropicMessages
      defaultAnthropicMessagesCompat
        { thinkingStyle = AnthropicThinkingAdaptive
        , supportsSamplingParameters = False
        }
  ```

  or start from a catalog model's `compat` value. baikai does not guess
  this from the model id: it used to, from a hand-written prefix table,
  and the table did not know `claude-sonnet-5`. See
  [ADR 0009](../adr/0009-provider-capability-facts-live-in-the-generated-catalog-record.md).

## Base URLs

`baseUrl` is the **API root**: the host, or the prefix under which a host
mounts the API. baikai appends the endpoint path itself —
`/v1/chat/completions`, `/v1/messages`, `/v1/embeddings` — so you never
write it.

The catalog's own values show the shape: `https://api.openai.com`,
`https://api.anthropic.com`, `https://openrouter.ai/api`. A base URL that
already ends in `/v1` is accepted and that one segment is removed before
composing, so `https://api.deepseek.com/v1` — the spelling every OpenAI
SDK teaches — requests `/v1/chat/completions` rather than
`/v1/v1/chat/completions`. Only a trailing `/v1` is treated this way;
`/v10` and `/v1beta` are ordinary path segments.

The host name in this field decides two things beyond where the request
goes: which environment variable supplies the API key when you set none,
and which per-host compatibility record applies. Everything after the
first `/`, `?` or `#` is path, query or fragment and cannot change the
host — a base URL such as `https://proxy.example.com/v1?u=@api.openai.com`
names `proxy.example.com`, resolves no key and gets no vendor compat
record.

Some shapes are refused before anything is sent, each with a message
saying what to write instead:

- **No scheme, or a scheme other than `http`/`https`.** A scheme-less URL
  would otherwise be sent over plaintext HTTP with your key attached.
- **Credentials in the URL** (`https://user:pw@host/`). They are never
  sent. Use `Options.apiKey` for the API key, or `Options.headers` for a
  gateway's own header.
- **A query string.** baikai composes the request path itself and does
  not support per-host query parameters such as `?api-version=`. If a
  host needs one, front it with a gateway that adds it.
- **A fragment**, which is not part of a request at all.
- **A full endpoint URL as the base** (`https://h/v1/chat/completions`),
  which is the API root plus the path baikai is about to append.

The refusal arrives as a normal in-band error — an `EventStart` followed
by an `EventError` whose category is `InvalidRequest` — and it happens
*before* a key is read from the environment, so a refused base URL never
causes a credential to be looked up. The message renders the URL without
its userinfo or query, so it is safe to log.

Two more things a request will not do. It **never follows a redirect**: a
chat or messages POST has no legitimate 3xx, and following one would
re-send your bearer token to whatever host the `Location` header names, so
a 3xx is delivered as the terminal error carrying its status. And
`print`ing an `Options`, a `Model` or a `Response` **redacts** the value
of any header whose name looks credential-carrying, so a gateway key you
put in `headers` does not reach your logs.

## Compatibility policy

`Compat`, `OpenAICompletionsCompat`, and `AnthropicMessagesCompat`
describe provider quirks: each field says whether a host accepts one
request shape, such as OpenAI-style reasoning controls, Anthropic cache
markers, or long cache retention. The compat record constructors are not
exported; start from `defaultOpenAICompletionsCompat` or
`defaultAnthropicMessagesCompat` and update only the fields you need.

Most callers should leave `compat = CompatNone`; providers then call
`openaiCompletionsCompatFor` or `anthropicMessagesCompatFor` and
auto-detect the record from `baseUrl`. Hand-rolled models and catalog
entries can carry an explicit override:

```haskell
let compat =
      defaultOpenAICompletionsCompat
        { supportsStrictMode = False
        , thinkingFormat = ThinkingFormatNone
        }

let model =
      emptyModel
        { modelId = "custom-chat"
        , api = OpenAIChatCompletions
        , baseUrl = "https://proxy.example.com"
        , compat = CompatOpenAICompletions compat
        }
```

Prefer starting from `defaultOpenAICompletionsCompat` or
`defaultAnthropicMessagesCompat` and using record updates. New hosts
may require new fields or enum constructors in later versions, and
record updates keep those changes easier to absorb than spelling out
every field manually.

## Reasoning effort

API callers select a provider-neutral reasoning preference through
`Options.thinking`:

```haskell
let opts = emptyOptions & #thinking .~ Just ThinkingXHigh
```

`ThinkingNone` first ships in `baikai 0.10.0.0`; use `baikai-claude 0.7.3.0`
or `baikai-openai 0.7.3.0` for its provider mapping.

`ThinkingLevel` has seven ordered values: `ThinkingNone`,
`ThinkingMinimal`, `ThinkingLow`, `ThinkingMedium`, `ThinkingHigh`,
`ThinkingXHigh`, and `ThinkingMax`. Their canonical spellings are
`none`, `minimal`, `low`, `medium`, `high`, `xhigh`, and `max`. Leaving
`thinking = Nothing` omits the reasoning control and lets the provider
use its default, which on an adaptive Anthropic model such as Claude
Haiku 5.5 is to think. `ThinkingNone` asks for no reasoning instead.

To require that the adapter transmits your off request without substitution, use
strict evidence. This refuses unsupported translations before dispatch; it does
not prove that the server executed the setting:

```haskell
let opts = emptyOptions
      & #thinking .~ Just ThinkingNone
      & #evidence .~ Just (evidenceRequest "fast-call"
          & #strictness .~ EvidenceRequired EvidenceRequestedOnly)
```

For a local Ollama model, set `reasoning = True` and use its OpenAI-compatible
endpoint. `ThinkingNone` then sends `reasoning_effort: "none"`; no native Ollama
transport is required. Ollama 0.30.6 rejects `minimal`, so a custom model targeting
that version can supply `supportedReasoningEfforts = Just [ThinkingNone,
ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingMax]` in its OpenAI compatibility
record. Host versions and model capabilities vary; `ThinkingLow` is not off.

Providers translate this shared vocabulary according to the request
shape selected by the model's compatibility record:

| Destination | Mapping |
|-------------|---------|
| Native OpenAI | Uses `reasoning_effort` (Chat) or `reasoning.effort` (Responses). The catalog's accepted-effort policy controls the final value: GPT-5/o-series, Astra, GPT-6.1 Sol and GPT-6.2 Sol cannot disable reasoning; GPT-6 Sol/Luna accept `none`. Every replacement is recorded. |
| Anthropic, `none` | Sends `thinking: {"type": "disabled"}` with no effort and no display where the catalog's `supportsThinkingDisabled` says the model accepts it. Opus 5.5 and 5.6, Sonnet 5.5 and 5.6, and Fable 5, 5.1 and 5.2 reject it, so there `none` is sent as adaptive thinking at `low` effort and recorded as `effort_clamped`. |
| Anthropic adaptive thinking | Maps `minimal` to `low` and sends `low`, `medium`, `high`, `xhigh`, and `max` explicitly. The provider default differs by model (Opus 5.5 and 5.6, Sonnet 5.6 and Haiku 5.5 default to `medium`, the others to `high`), so no level relies on it. |
| Anthropic budget thinking | Uses token budgets of 1024, 2048, 8192, 16384, 24576, and 32768 respectively. |
| DeepSeek, OpenRouter, and Together | Maps `none` and `minimal` to `low` and clamps `xhigh` and `max` to `high`. |
| Z.ai and Qwen | Sends the host's boolean “enable thinking” control: `false` for `none`, `true` for every other level, whose depth is not represented. |
| `ThinkingFormatNone` | Omits the control. |

The chosen model must still support reasoning: on **both** API
providers, a level on a model whose catalog entry says `reasoning =
False` sends no reasoning control at all and records
`thinking_dropped_unsupported_model`. That check runs before the host's
wire shape is consulted, because a host may speak a perfectly good
reasoning dialect while the model selected on it cannot reason —
`gpt-4o-mini` on OpenAI's own host, or `deepseek-chat` on DeepSeek's.

Anthropic compatibility records without `supportsThinkingDisabled` default to
`False`; callers restoring older saved models should refresh their catalog or
supply the verified capability. A host without thinking controls may still run
a model that thinks by default, so a dropped off request fails strict evidence.
A model explicitly catalogued as non-reasoning can satisfy off by omission.
Sonnet 5.5's `between_tools` mode suppresses up-front reasoning but can still
return thinking blocks between tool calls; this full-off preference does not
claim that mode as exact disable.

Anthropic adaptive requests also send `thinking.display: summarized` and record
that exact setting as `thinking.display_text` in evidence. Budget requests keep
their previous shape and provider summary default. Leaving `Options.thinking`
unset still sends no thinking configuration. Display changes visibility; it
does not prove an effort level or change the reasoning-token accounting.

A successful call with requested reasoning and thinking blocks that are all
empty or redacted records `thinking_summary_unavailable` in the evidence
adjustments. It remains a successful call, and strict thinking checks do not
reject it. No thinking block is a legitimate adaptive outcome and receives no
such diagnostic. Signatures and redacted payloads remain available for replay
regardless of whether a summary is readable. See
[Anthropic's display documentation](https://platform.claude.com/docs/en/build-with-claude/thinking#controlling-thinking-display).

### Sampling parameters

`Options` carries five sampling controls. Which of them reach which API
is a fact of the API and of the model generation, and every drop is
recorded in the call's evidence rather than being silent:

| `Options` field | OpenAI Chat Completions | Anthropic Messages |
|---|---|---|
| `temperature` | sent | **rejected by the API version**, recorded as `sampling_dropped_unsupported_api` |
| `topP` | sent | **rejected by the API version**, same |
| `seed` | sent | **no such field**, same |
| `frequencyPenalty` | sent | **no such field**, same |
| `presencePenalty` | sent | **no such field**, same |

The Claude adapter sends `anthropic-version: 2026-10-21`, the latest API
version. That version returns a 400 for `temperature`, `top_p` and `top_k`
on every model, even at their default values, so baikai omits them and
records one `sampling_dropped_unsupported_api` adjustment naming every
field it dropped, in wire order. This includes the generations that
accepted sampling under `2023-06-01` (Opus 4.5 and 4.6, Sonnet 4.6,
Haiku 4.5): their catalog records still say `supportsSamplingParameters:
true`, which describes the model under that older version, but the adapter
no longer reads it. Before 2026-12-13 those generations received the values,
and the adaptive-era drop was recorded as `sampling_dropped_unsupported_model`.
A caller can send another version through `Model.headers` or
`Options.headers`; the sampling fields stay omitted either way.

The same API version also rejects a `document` block in an assistant
message and a user `text` block with citations, and requires at least one
message. baikai builds neither block, and the Claude client refuses all
three as an `InvalidRequest` before anything is sent.

`Options.speed` is an Anthropic Messages preference. `Nothing` omits the field;
`Just SpeedStandard` explicitly sends standard speed. `Just SpeedFast` sends fast
speed and the `fast-mode-2026-02-01` beta header when the model's compatibility
record has `supportsFastMode = True`. The current catalog enables Fable 5.2,
Opus 5.5, and Opus 5. Opus 4.8 lost fast mode on 2026-11-30. Other Anthropic models omit fast speed and record
`fast_mode_dropped_unsupported_model` in translation evidence; this does not
weaken thinking or trigger the strict thinking gate. OpenAI and CLI providers
omit this option. Model and caller header overrides still take precedence.

`Model.fastModeCost` carries premium token rates. `computeCostAtSpeed` selects
these explicitly; `SpeedStandard` agrees with `computeCost`, and missing fast
rates retain a standard-rate estimate with an `UnsupportedSpeed` reason.
Completed Anthropic calls select rates from **observed** usage speed, and apply
the shaped cache duration once. When a fast request has no speed observation,
the result retains standard pricing with `SpeedNotReported`; requesting fast
mode alone does not prove it ran. The provider's current availability and
pricing are documented in [Anthropic's fast-mode guide](https://platform.claude.com/docs/en/build-with-claude/fast-mode).

`Options.metadata` is forwarded by neither API provider. Anthropic's
`metadata` accepts only `user_id` and rejects other keys, so forwarding
an arbitrary map would trade a silent drop for a 400.

The batch `claude -p` and `codex exec` providers forward
`Options.thinking` as the app's reasoning-effort flag: `claude -p`
receives `--effort <level>` (mapping `none` and `minimal` to `low`, since the
`claude` CLI has neither) and `codex exec` receives `-c
model_reasoning_effort=<level>` for the fixed levels and `persistent`. Leaving `thinking =
Nothing` emits no effort flag. Interactive Claude Code and Codex
launches carry the same preference through
`InteractiveLaunchRequest.effort`; see
[Interactive Launches](interactive-launches.md#reasoning-effort).

## Multi-host on `openai-completions`

The same `Baikai.Provider.OpenAI.Api` handler serves every host
that speaks OpenAI Chat Completions. To target a second host,
register the handler once and pass a `Model` whose `api =
OpenAIChatCompletions` and `baseUrl` points at the host:

```haskell
import Baikai.Provider.OpenAI.Api qualified as OpenAIApi

main :: IO ()
main = do
  OpenAIApi.register     -- one registration; serves every openai-compat host

  let openai = Models.openai_gpt_4o_mini
      deepseek = Models.deepseek_deepseek_chat
      llama = -- the hand-rolled record above
        emptyModel { … }
      opts key = emptyOptions & #apiKey .~ Just (ApiKeyLiteral key)

  -- All three dispatch through the same registered handler.
  _ <- completeRequest openai   ctx (opts openaiKey)
  _ <- completeRequest deepseek ctx (opts deepseekKey)
  _ <- completeRequest llama    ctx (opts togetherKey)
  pure ()
```

The `MultiHostSmoke` module under `baikai-smoke/test/` is a working
example.

Each host wants its own credential, and `Options.apiKey` is an
`ApiKeySource` rather than a bare string so you can say where the
credential comes from without reading it yourself:

| `ApiKeySource` | Means |
|---|---|
| `ApiKeyLiteral key` | this exact credential |
| `ApiKeyEnv name` | read the named environment variable |
| `ApiKeyEnvChain names` | read the first variable in the list that is set |

`ApiKeyEnvChain` is what a program that must accept both `OPENAI_API_KEY`
and a house-specific spelling wants. A variable that is set but empty is
not a key: it fails as an `AuthError` naming the variable, rather than
sending a blank credential and reporting the host's 401. Leaving `apiKey`
unset falls back to the per-host default variable for the model's
`baseUrl`. `Show` and `ToJSON` on `Options` render `ApiKeyLiteral` as
`<redacted>`, so a key does not reach your logs by being printed.

## The registry

`Baikai.Provider.Registry` maps an `Api` tag to an `ApiProvider`.
Simple scripts can use the process-global convenience registry: each
vendor package's `register :: IO ()` installs itself under a specific
`Api` tag, and `completeRequest` / `streamRequest` dispatch through
that global registry.

Applications and tests that need isolated handler sets build the registry
from the provider values each vendor package exports —
`claudeMessagesProvider`, `openaiChatProvider`, `claudeCliProvider cfg`,
`codexCliProvider cfg` — and dispatch through
`completeRequestWith` / `streamRequestWith`:

```haskell
registry <-
  newProviderRegistryFrom
    [ ClaudeApi.claudeMessagesProvider
    , OpenAIApi.openaiChatProvider
    ]
assertRegistered registry [AnthropicMessages, OpenAIChatCompletions]
```

`newProviderRegistry` builds an empty one and `registerApiProviderWith reg`
adds a handler to it later, which is what a test that swaps a provider
mid-run wants. Within one registry, registering a second handler for the
same `Api` tag replaces the first. Keep multiple configured handler sets
alive by using multiple `ProviderRegistry` values and selecting the
registry at call time.

`assertRegistered reg tags` throws once, at startup, naming every tag with
no handler. Without it the same mistake surfaces per call, as the
`ProviderUnavailable` response described below — later, and inside
whatever error handling the call site happens to have.

| `Api` tag                  | Registered by                       |
|----------------------------|-------------------------------------|
| `AnthropicMessages`        | `Baikai.Provider.Claude.Api`        |
| `AnthropicMessagesCli`     | `Baikai.Provider.Claude.Cli`        |
| `OpenAIResponses`         | `Baikai.Provider.OpenAI.Responses`  |
| `OpenAIChatCompletions`    | `Baikai.Provider.OpenAI.Api`        |
| `OpenAICompletionsCli`     | `Baikai.Provider.OpenAI.Cli`        |
| `Custom !Text`             | Any caller — register your own.     |

Both global and explicit dispatch look the handler up by the model's
`api` tag. An unregistered tag returns an error-shaped `Response` for
blocking calls, or a terminal `EventError` for streams, with
`errorInfo.category = ProviderUnavailable`.

The two `*Cli` tags drive local subprocesses (`claude -p` and
`codex exec`) rather than HTTP calls; their semantics differ from
the API providers in important ways — see
[CLI Providers](cli-providers.md).

## Custom providers

Register a handler under a `Custom` tag for any API baikai doesn't
ship:

```haskell
import Baikai
import Baikai.Provider.Registry
  ( ApiProvider
  , apiProviderWith
  , completeRequestWith
  , newProviderRegistry
  , registerApiProvider
  , registerApiProviderWith
  )
import qualified Streamly.Data.Stream as Stream

myProvider :: ApiProvider
myProvider =
  apiProviderWith
    (Custom "my-llm-host")
    (\model ctx opts -> Stream.fromList (myStreamProducer model ctx opts))
    (\model ctx opts -> myCompleteProducer model ctx opts)
```

`ApiProvider` exports its field selectors and no constructor, so you
start from `apiProviderWith` — the tag, the streaming producer, the
synchronous completer — and override the rest by record update. That is
what keeps a field added in a later release from breaking your build.
The two fields it fills in for you:

```haskell
myProvider :: ApiProvider
myProvider =
  apiProviderWith (Custom "my-llm-host") myStream myComplete
    -- What this provider would do with Options.thinking, asked before
    -- any request is built. Only the strict-evidence gate calls it; a
    -- provider with no reasoning controls answers honestly with the
    -- default, which is this.
    & #describeThinking .~ (\_model _opts -> noThinkingRequested)
    -- The highest strength this provider's evidence can reach. Declaring
    -- more than you deliver is the one way to make strict mode lie, so
    -- the default is the weakest answer.
    & #strengthCeiling .~ EvidenceRequestedOnly

myModel :: Model
myModel = emptyModel
  { modelId = "my-llm-1"
  , api = Custom "my-llm-host"
  , baseUrl = "https://my-llm.example.com"
  }

main :: IO ()
main = do
  registerApiProvider myProvider
  resp <- completeRequest myModel ctx opts
  print resp
```

For an isolated registry, keep the handler out of global state:

```haskell
main :: IO ()
main = do
  registry <- newProviderRegistry
  registerApiProviderWith registry myProvider
  resp <- completeRequestWith registry myModel ctx opts
  print resp
```

Implementing `stream` is the primary work — the simplest path is
to write a synchronous `complete` and lift it with
`Baikai.Stream.liftCompleteToStream`:

```haskell
myProvider =
  apiProviderWith
    (Custom "my-llm-host")
    (liftCompleteToStream myCompleteProducer)
    myCompleteProducer
```

This produces a synthetic one-shot stream — `EventStart`, then
`TextStart`, `TextDelta` carrying the whole response, `TextEnd`, then
`EventDone` — matching how the CLI providers work. The `EventStart` of a
lifted stream carries the response's message skeleton with empty content
but the final usage, stop reason and error text already filled in,
because the response is complete before the stream begins.

Both fields exist because a provider can lie about itself in exactly two
ways, and each is answered by a field the builder defaults to the honest
value. `describeThinking :: Model -> Options -> ThinkingTranslation` says
what this provider would do with `Options.thinking`; it is called only by
the pre-dispatch strict-evidence gate, never on an ordinary call. If your
provider does translate `Options.thinking` onto a wire field, return a
`ThinkingTranslation` describing what it becomes — built by the same
function that builds the request, so the two cannot drift apart.
`strengthCeiling :: EvidenceStrength` is the highest evidence strength
your transport can reach; the strict gate compares a caller's requirement
against it rather than against a table keyed by `Api`, which is what used
to answer `EvidenceRequestedOnly` for every `Custom` tag whatever the
transport actually observed. `EvidenceRequestedOnly` is the honest answer
for a provider that attaches no record or a minimal one, and such a
provider will still fail a strict caller at the terminal. Declare more
only with a test that drives the provider to it. See
[Model-Call Evidence](model-call-evidence.md).

## Cost & usage

Every successful call's `Response.message` is an assistant payload
carrying a `Usage`:

```haskell
data Usage = Usage
  { inputTokens :: !Natural
  , outputTokens :: !Natural
  , cacheReadTokens :: !Natural
  , cacheWriteTokens :: !Natural
  , reasoningTokens :: !(Maybe Natural)
  , totalTokens :: !Natural
  , cost :: !Cost
  }
```

`Cost` is computed from the model's per-million-token rates
(`ModelCost.inputCost`, `outputCost`, `cacheReadCost`,
`cacheWriteCost`) and the token counts. CLI providers populate
everything with zero — they don't expose token usage.

`cacheReadTokens` and `cacheWriteTokens` are populated when you request
prompt caching via `Options.cacheRetention`. See
[Prompt Caching](prompt-caching.md) for the request-side preference, the
host-aware long/short downgrade, and a worked write-then-read example.

## Anthropic refusals

An Anthropic Messages refusal produces a terminal `EventError` with
`BaikaiError.category = ContentFiltered` and `isRetryable = False`.
`BaikaiError.refusalCategory` holds the provider's category when reported;
treat it as an open text value, including categories not previously seen.
The readable `message` includes that category and any provider explanation.
Without either detail, the original generic refusal message remains.
The JSON field is `refusal_category`; older error objects decode with no category.

Baikai does not enable Anthropic server-side fallbacks. Applications own any
subsequent call and model choice. Supporting provider-side model substitution
would require per-attempt model, billing, compatibility and replay handling;
see [ADR 0005](../adr/0005-what-baikai-deliberately-does-not-do.md).

## Anthropic schema enforcement failures

Claude Opus 5.6, Sonnet 5.6 and later models can fail to match the JSON schema
in `Options.responseFormat`. Anthropic then ends the response with the stop
reason `schema_enforcement_failed`. Baikai reports a terminal `EventError` with
`BaikaiError.category = DecodeFailure`, and the message names the stop reason.
The response keeps its usage and cost, because Anthropic bills it, and it can
hold partial text.

Read structured output only from a response without an error. Discard a failed
one: do not parse it or add it to the conversation. `runToolLoop` and
`runAsyncToolLoop` stop and leave it out of the returned context.

A retry can succeed, but `isRetryable` is `False` because some schemas fail
every time. If you retry, set a small limit.
[Schema enforcement failures](https://platform.claude.com/docs/en/build-with-claude/handling-stop-reasons#schema-enforcement-failed)

## Plain JSON mode on Claude

Anthropic has no mode for JSON without a schema, so the Claude Messages provider
refuses `ResponseFormat.JsonObject` locally with `InvalidRequest`. Use
`JsonSchema` and list the properties you need. Each object in the schema must set
`additionalProperties` to `false`. Baikai used to send `{"type":"object"}` for
`JsonObject`, which the API rejects with HTTP 400 on every Claude model in the
catalog (checked 2026-12-26).
[Schema rules](https://platform.claude.com/docs/en/build-with-claude/structured-outputs/schema-rules)
