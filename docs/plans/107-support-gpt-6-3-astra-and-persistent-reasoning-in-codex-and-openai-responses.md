---
id: 107
slug: support-gpt-6-3-astra-and-persistent-reasoning-in-codex-and-openai-responses
title: "Support GPT-6.3 Astra and persistent reasoning in Codex and OpenAI Responses"
kind: exec-plan
created_at: 2026-12-12T01:13:51Z
intention: "intention_01m9kx07t0er3vb7nprccvvtaw"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-12T01:13:51Z
  revisions:
    - model: "gpt-6.2-sol"
      harness: "codex-cli"
      at: 2026-12-12T01:41:09Z
      mode: "implement"
      note: "Implement Astra 6.3 catalog and persistent reasoning across Codex and Responses."
---

# Support GPT-6.3 Astra and persistent reasoning in Codex and OpenAI Responses

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

Let a Baikai caller select `gpt-6.3-astra` and explicitly ask it to keep working toward a goal across tool calls. A Codex job can set `model "gpt-6.3-astra"` and `effort "persistent"`. A Haskell caller can choose the generated model and set `Options.thinking` to `Just ThinkingPersistent`. Leaving the choice unset keeps the provider default.

Prove the feature with a captured Codex invocation and a two-request OpenAI Responses conversation. Save the first response, reload it, answer a local function call and check that the second request retains the original deadline. No test needs to wait a day.


## Progress

- [x] 2026-12-12 UTC. The generated Astra 6.3 binding routes to Responses with the verified limits, fixed reasoning choices and Standard prices. The fetched row matched the checked-in entry, regeneration was byte-identical, and the catalog and pricing tests passed at both sides of the 272,000-token boundary.
- [x] 2026-12-12 UTC. Codex batch, interactive, unattended and reviewed fixtures captured the Astra model and persistent override. The built agent delivered the prompt on stdin and honored its local timeout. Chat and Claude refused persistent requests before dispatch, including strict evidence paths.
- [x] 2026-12-12 UTC. The Responses fixture saved and reloaded the first response, then sent the original input and ordered output items with a single local tool result. Both requests carried the hosted clock and original deadline setting. Expiry preserved partial content and usage, and an HTTP rejection of a late result produced one failed dispatch.


## Surprises & Discoveries

The live model feed supplied the complete Astra 6.3 base row, so no rate or
limit override was needed. Normalization supplies the endpoint, cache capability,
persistent capability, and long-input pricing. The fetched Astra entry matched
the checked-in JSON value, and the regenerated module changed only for Astra.

The installed Codex 0.177.1 cache lists `persistent` for Astra 6.3. Its generated
app-server schema accepts a nonempty string for the optional turn effort. The
offline app-server fixture confirmed what Baikai transmits for both reviewed
entry points and retained the reported hook denial.


## Decision Log

On 2026-12-11, use one opt-in preference with two translations. Codex advertises `persistent` as an effort word. The Responses API makes its deadline mutually exclusive with fixed effort. Keep persistence out of numeric budgets and ordered effort selection so a caller choosing `max` can never start a persistent task, or vice versa.

On 2026-12-11, include the normal generated Responses binding as well as Codex. The former is how library users select a supported OpenAI model. Scope persistence to the existing foreground stream and caller-driven tool loop. Retain local timeouts, cancellation, permission checks and turn limits. Background job management, automatic deadline renewal, `ultra`, new media formats and changes to default models are outside this work.


## Outcomes & Retrospective

Astra 6.3 is available as `openai_gpt_6_3_astra`. Callers opt into persistent
reasoning with `ThinkingPersistent` in Haskell or `effort "persistent"` in a
Codex job. The wire protocol, saved replay, and digest behavior were verified
with offline fixtures. The two-request test ended with `done` and `Stop`.
The durable replay rules are documented in [ADR 0019](../adr/0019-reasoning-continuation-is-scoped-to-its-provider-and-model.md).

`cabal build all` passed. The required core (867 tests), OpenAI (372),
Claude (503), and agent (119) suites passed, along with `doc-shapes` and
`smoke-options`. Generator comparison, formatting, and whitespace checks
passed.


## Context and Orientation

Baikai is a Haskell library. A provider adapter turns a common request into a process invocation or HTTP request. Codex is a separate executable with its own account-specific model list. In the local Codex 0.177.1 model cache, Astra 6.3 advertises `persistent` and Astra 6.2 does not. The local app-server schema accepts a nonempty effort string. These checks establish the advertised option and input type only.

The direct [Astra 6.3 model page](https://developers.openai.com/api/docs/models/gpt-6.3-astra) specifies the API limits, Standard pricing and fixed efforts. The [persistent reasoning guide](https://developers.openai.com/api/docs/guides/persistent-reasoning) describes the beta protocol, including timing items, stateless continuation and expiry. Check both again at implementation. The CLI's local context setting is separate from the API context window.

[Plan 104](104-preserve-responses-conversation-prefixes-and-replay-for-gpt-6-2-astra-and-sol.md) established the current Astra 6.2 implementation. Baikai sends the system prompt first as a developer message and asks OpenAI to return encrypted reasoning because the server is instructed to discard the conversation. Replay means sending the earlier output items back unchanged and in order on the next request. The existing stream assembler accepts messages, reasoning and function calls. It rejects all four timing item types required here.

The relevant architecture decisions constrain this work as follows.

[ADR 0009](../adr/0009-provider-capability-facts-live-in-the-generated-catalog-record.md) puts model-specific support in the generated catalog. [ADR 0020](../adr/0020-pricing-policies-and-calculation-bases-are-explicit.md) prices the whole request at the applicable input tier and distinguishes an estimate from a provider bill.

[ADR 0002](../adr/0002-requested-translated-observed-are-never-collapsed.md) separates the caller's choice, the setting sent and what the provider reports. [ADR 0003](../adr/0003-the-adapter-owns-the-translation-description.md) makes each adapter describe the request it builds. [ADR 0004](../adr/0004-two-digests-commitment-and-configuration.md) separates a hash of all content from a configuration-only hash. [ADR 0005](../adr/0005-what-baikai-deliberately-does-not-do.md) leaves retry decisions with the caller.

[ADR 0012](../adr/0012-the-unattended-policy-ceiling-gates-every-repository-settable-field.md) preserves operator limits on unattended jobs. [ADR 0017](../adr/0017-a-documented-example-compiles-in-the-test-suite.md) requires compiled copies of capability examples. [ADR 0018](../adr/0018-a-provider-stop-reason-with-no-baikai-equivalent-maps-to-the-nearest-truthful-one.md) uses the nearest truthful existing stop reason. [ADR 0019](../adr/0019-reasoning-continuation-is-scoped-to-its-provider-and-model.md) requires exact, private replay scoped to the original API and model.


## Plan of Work

### Milestone 1. Make Astra 6.3 selectable with ordinary reasoning

In `baikai/fetch/FetchModelsCore.hs`, extend `openaiInclude` and the `pricingPolicies` map. If the feed omits or misstates a verified price or limit, use the dated `overrides` table and test `applyOverrides` after `normalizeProvider`. Add the enabled row in `baikai/data/models/openai.json` and regenerate `baikai/src/Baikai/Models/Generated.hs`. Use the Astra 6.2 row as the structural example. Set the ID to `gpt-6.3-astra`, name to `GPT-6.3 Astra`, API to `openai-responses`, input to text and image, reasoning on, context to 1,050,000 and maximum output to 128,000. Preserve the initial developer message, omit sampling controls and use fixed efforts `low`, `medium`, `high`, `xhigh`, `max`. Keep the native cache settings consistent with the supported 30-minute and 12-hour writes. Verify cache controls against the API before enabling them.

Use exact Standard USD per million tokens. In input, output, cached read, 30-minute write and 12-hour write order, the rates are 8, 40, 0.40, 10 and 20. Above 272,000 total input tokens they become 16, 60, 0.80, 20 and 40 for the full request. Check the boundary at 272,000 and 272,001. Leave unrelated rows untouched, even if the external feed has drifted.

Extend `baikai/test/FetchModelsSpec.hs`, `baikai/test/GenModelsSpec.hs`, `baikai/test/CatalogSpec.hs` and `baikai/test/PricingPolicySpec.hs`. Feed a synthetic upstream row through normalization, JSON and generation. Check exactly one `openai_gpt_6_3_astra` binding in the catalog. In `baikai-openai/test/ResponsesSpec.hs` and `baikai-openai/test/NativeCacheSpec.hs`, exercise that actual binding with default and explicit cache settings, fixed reasoning, structured text and a function call. The first command group below must pass with ordinary Astra 6.3 requests and unchanged 6.2 behavior.

### Milestone 2. Carry the opt-in through Codex

Extend `ThinkingLevel`, `parseThinkingLevel` and `renderThinkingLevel` in `baikai/src/Baikai/ThinkingLevel.hs` with `ThinkingPersistent` and the exact lowercase spelling. Document that ordering only compares fixed levels meaningfully. Keep the existing total `thinkingTokenBudget` signature and return zero as a no-budget sentinel. Reject persistence before any provider converts a level into a budget, toggle or fixed effort. Reject `persistent` in fixed-effort arrays in both parsers in `baikai/gen/GenModelsCore.hs` and in runtime validation of manually constructed records. Preserve existing JSON spellings and distinguish absent, none, max and persistent.

Start with a test in `baikai-agent/test/ConfigTests.hs` loading a Codex job through `baikai-agent/src/Baikai/Agent/Config.hs` and checking the result of `agentJobRequest`. Exercise the same request values through `codexAgentCommand` in the OpenAI suite. The job file uses KDL, the project's configuration language. Use a job fixture with the following fields.

```kdl
jobs {
  astra {
    provider "codex"
    working-dir "."
    model "gpt-6.3-astra"
    effort "persistent"
    safety {
      capability "read-only"
    }
  }
}
```

Check the arguments emitted by `baikai-openai/src/Baikai/Provider/OpenAI/Agent.hs`, `baikai-openai/src/Baikai/Provider/OpenAI/Interactive.hs` and `baikai-openai/src/Baikai/Provider/OpenAI/Cli.hs`. Reuse their canonical renderer. Assert one `--model gpt-6.3-astra` selection and exactly one pair `-c`, `model_reasoning_effort=persistent`. Both precede the prompt separator on batch and interactive commands. Keep the unattended prompt on standard input. Batch completion takes the model ID from a model with API `OpenAICompletionsCli`. Interactive and unattended requests take a model ID directly. Preserve blank model omission and leave Codex's account-dependent model validation to Codex. Surface rejection from an older installation without retrying at a lower level.

Reviewed hooks use the Codex app server, a process exchanging JSON with Baikai. In `baikai-openai/src/Baikai/Provider/OpenAI/ReviewedHooks.hs`, check that `thread/start` gets the selected model and `turn/start` gets `"effort":"persistent"` for both reviewed paths. Use a fake server to capture the actual messages. Keep the existing review, one-turn and denial rules. Test subprocess arguments and evidence in `baikai-openai/test/Main.hs`, `baikai-openai/test/CliEvidenceSpec.hs` and `baikai-openai/test/HookEvidenceSpec.hs`. Build the fake server using `writeExecutable` from `baikai-openai/test/CliProcessFixture.hs`. Add an end-to-end job invocation to `baikai-agent/test/BinaryTests.hs`. Where evidence is emitted, report the field actually sent. Never fill observed effort or model from the arguments.

Prevent the shared parser from making unsupported requests possible. In `baikai-openai/src/Baikai/Provider/OpenAI/Internal/Request.hs` and `baikai-openai/src/Baikai/Provider/OpenAI/Shape.hs`, guard Chat and compatible hosts before effort resolution. In `baikai-claude/src/Baikai/Provider/Claude/Internal/Request.hs`, `baikai-claude/src/Baikai/Provider/Claude/Cli.hs`, `baikai-claude/src/Baikai/Provider/Claude/Agent.hs` and `baikai-claude/src/Baikai/Provider/Claude/Interactive.hs`, refuse the choice before HTTP or process launch. Add an unsupported effort case to `AgentRenderError` in `baikai/src/Baikai/Agent.hs` for fallible renderers. Guard the actual batch execution path even where a pure argument builder returns a tuple. Have the description report unsupported with the original request. Guard Responses in `baikai-openai/src/Baikai/Provider/OpenAI/Responses/Request.hs` too, pending milestone 3. Use total pattern matches and check every use of `ThinkingMax` for assumptions about the last level.

In `baikai/src/Baikai/Evidence.hs`, advance the evidence schema from 2.8 to 2.9 for the additive vocabulary and replay extension, retaining old decoding and unchanged hashes for old inputs. Check `baikai/src/Baikai/Evidence/Build.hs` for strict preflight, the check that rejects weakened requests before dispatch. Cover round trips in `baikai/test/ThinkingLevelSpec.hs` and `baikai/test/EvidenceSpec.hs`. Test both ordinary and strict refusal with no credentials or subprocess in `baikai-openai/test/ShapeSpec.hs`, `baikai-claude/test/ThinkingSpec.hs` and `baikai-claude/test/Main.hs`. Run the second command group.


### Milestone 3. Preserve a persistent Responses turn end to end

Start with a failing two-request test in `baikai-openai/test/ResponsesStreamSpec.hs`. Use the injectable driver of `openaiResponsesStreamWith` in `baikai-openai/src/Baikai/Provider/OpenAI/Responses/Stream.hs` to capture actual request bodies and supply simulated server events. Run the first response through the ordinary completion fold, JSON persistence and `appendToolResult` from `baikai/src/Baikai/Context.hs`. Use the reloaded history to prepare request two. Make this path work before expanding the individual malformed-input cases.

In `baikai/src/Baikai/Compat.hs`, add `supportsPersistentReasoning :: Bool` to `OpenAIResponsesCompat`. Default it to false in the default record, runtime decoder and catalog decoder. In the fetch and generation modules from milestone 1 carry the true value through curation, JSON, generated imports and record construction for Astra 6.3 only. Reject an enabled capability on a non-reasoning model. Re-run the catalog checks with the flag, including legacy JSON and a negative 6.2 example. Never select this behavior by matching a model name in the adapter.

In `baikai-openai/src/Baikai/Provider/OpenAI/Responses/Request.hs`, handle `ThinkingPersistent` before `resolveSupportedEffort`. Require both reasoning and the new capability. Refuse incompatible models even when the caller accepts ordinary effort adjustments. Make `thinkingFields` and `describeThinking` share the decision to emit these fields. Preserve the existing function definitions in order and append one hosted clock tool, even when the caller supplied no functions. The example shows the relevant subset with no local tools.

```json
{
  "model": "gpt-6.3-astra",
  "store": false,
  "stream": true,
  "include": ["reasoning.encrypted_content"],
  "reasoning": {"experimental": {"persistent": {"deadline": "24h"}}},
  "tools": [{"type": "clock"}]
}
```

Keep `reasoning.effort` absent. Accept omitted or automatic tool choice. Refuse disabled or forced tool choices locally for this mode with a message explaining the need for automatic clock access. Keep ordinary tool choice behavior unchanged. Repeat the same tools and reasoning settings on continuation. The server controls the absolute cutoff. Repeating `24h` with the saved items continues the turn without asking for an extension.

Add `ThinkingModePersistent` to the mode encoder and decoder in `baikai/src/Baikai/Evidence.hs`. Record the requested choice, mode `persistent` and wire field `reasoning.experimental.persistent.deadline`. Leave effort text and token budget unset for Responses. A supported request incurs no effort adjustment. Preserve independent sampling adjustments. Check `configurationProjection` and its tool summary so the declared clock and fixed deadline are recognizable configuration while returned timestamps, item IDs, encrypted bytes and user content stay private. The full response hash must change when a replay item changes. Cover both projections and the difference from Codex's literal override in `baikai-openai/test/ResponsesEvidenceSpec.hs`.

In `baikai/src/Baikai/Content.hs`, add a replay-only `AssistantContent` variant carrying `OutputItemReplay`, the existing record with original API, model ID and raw JSON. Give it a distinct JSON tag and opaque display. Preserve old serialized messages. Update exhaustive matches, including `baikai/src/Baikai/Message.hs`, `baikai/src/Baikai/Trace.hs` and the provider mappers. It contributes no visible answer, thinking summary or executable tool. Reject foreign or unsupported histories before sending them. Keep `validateReplayItems` strict for encrypted reasoning. Use a separate validator for timing items on receipt and replay.

In `baikai-openai/src/Baikai/Provider/OpenAI/Responses/Assembler.hs`, handle these four example items in `fromSnapshot`, snapshot merging and the ordered drain. Retain the complete final objects, including unknown fields. Handle added/done events followed by a final response as well as items delivered only in the terminal output. Advance the item index once per timing item without emitting text, thinking or function events. Preserve the blocks in the terminal message used by `baikai/src/Baikai/Stream.hs`. Apply the same separation in `closePartial` on stream failure. An interrupted timing item cannot be replayed as a completed one. Keep existing validation for other item types.

```json
[
  {"type":"reasoning_deadline","id":"rd1","deadline":"2026-12-12T18:00:00Z","reason":"activated"},
  {"type":"current_time_reminder","id":"t1","current_time":"2026-12-11T18:00:00Z"},
  {"type":"clock_call","id":"c1","call_id":"host1"},
  {"type":"clock_call_output","id":"o1","call_id":"host1","output":"2026-12-11T18:01:00Z"}
]
```

Require distinct nonempty item IDs, the shown type-specific fields and a matching earlier clock call for a clock output. Check pairs across the completed sequence, allowing the shared clock `call_id` while rejecting duplicate or orphaned results. The request mapper must preserve order and verify API, model and capability before replay. Reject replay of this persistent history with an incompatible mode. A continuation may lack a new deadline item. Preserve the original one in the preceding history. Clock events alone never produce `ToolUse`.

Handle `response.incomplete` with `incomplete_details.reason = reasoning_deadline_exceeded` as an exhausted generation limit. Return `Length` with the provider reason in the assistant message's `errorMessage` note, preserving partial content and usage. Carry the note from the assembler through `terminate` in the Responses stream module. A rejected late tool result remains an HTTP error. Never renew the deadline or resubmit the request. Cover these cases in `baikai-openai/test/ResponsesAssemblerSpec.hs` and the stream test. Preserve existing token-limit and transport-error behavior.

Update `docs/user/models-and-providers.md`, `docs/user/cli-providers.md`, `docs/user/interactive-launches.md`, `docs/user/unattended-agent-runs.md`, `docs/user/model-call-evidence.md` and `docs/capabilities/reasoning-effort-control.md`. Show how to choose the model, how persistence differs from fixed effort and how local limits can end a run early. Explain that longer work can cost more. Keep the compiled capability examples under `baikai-smoke/doc-shapes/` synchronized. Document public constructor additions in `CHANGELOG.md` for downstream exhaustive matches. Run all command groups below.


## Concrete Steps

Run from the repository root in the development shell. The commands use Cabal, the Haskell build and test tool. Enter the shell once with `nix develop` if it is not already active. Inspect current Codex metadata without starting a task. This check is optional on a machine without a populated local model cache.

```bash
codex --version
jq -r '.models[] | select(.slug == "gpt-6.3-astra") |
  .supported_reasoning_levels[].effort' "${CODEX_HOME:-$HOME/.codex}/models_cache.json"
schema_dir=$(mktemp -d)
codex app-server generate-json-schema --out "$schema_dir"
jq '.definitions.ReasoningEffort, .properties.effort' "$schema_dir/v2/TurnStartParams.json"
```

Look for `persistent` in the model list and a string-compatible turn field. The installed schema alone cannot prove account availability.

For milestone 1 and again after the capability change, fetch a candidate into a temporary directory. Review differences, copy only the verified model entry into the checked-in JSON and run the generator twice. If the external model feed is unavailable or missing Astra 6.3, use the documented values in milestone 1 and verify the refresh path with the synthetic row.

```bash
candidate_dir=$(mktemp -d)
cabal run baikai-fetch-models -- --provider openai --out-dir "$candidate_dir"
diff -u baikai/data/models/openai.json "$candidate_dir/openai.json"
```

A difference returns exit code 1. After reviewing the candidate and editing the source JSON, run the first group.

```bash
cabal run baikai-gen-models
cp baikai/src/Baikai/Models/Generated.hs "$candidate_dir/first.hs"
cabal run baikai-gen-models
cmp "$candidate_dir/first.hs" baikai/src/Baikai/Models/Generated.hs
cabal test baikai:baikai-test baikai-openai:baikai-openai-test --test-show-details=direct
```

For milestone 2 and final regression testing run the second group. Check for other consumers of the expanded public types.

```bash
rg -n 'ThinkingMax|AssistantThinking|ThinkingModeAdaptive|UnsupportedToolRestriction' --glob '*.hs' baikai*/
cabal test baikai:baikai-test baikai-openai:baikai-openai-test \
  baikai-agent:baikai-agent-test baikai-claude:baikai-claude-test --test-show-details=direct
```

For milestone 3 also compile all consumers and check the documentation examples.

```bash
cabal build all
cabal test baikai-smoke:doc-shapes baikai-smoke:smoke-options --test-show-details=direct
git diff --check
```

Expect silent `cmp` and whitespace checks, successful compilation and a PASS line for each selected suite. For example, Cabal reports the OpenAI suite as follows.

```text
Test suite baikai-openai-test: PASS
```


## Validation and Acceptance

All required behavior checks use offline fixtures. The optional catalog comparison uses the network. A successful build alone cannot establish behavior. Capture the arguments from a real Baikai job using a fake executable and the JSON sent to a simulated reviewed server. Check that `persistent` arrives unchanged, that omission sends no override, that `max` still sends `max`, and that unsupported transports never start work. Verify a configured local timeout still terminates a slow fixture. The CLI evidence must distinguish sending a flag from observing a model.

For the Responses test, have the first stream contain the timing sequence above interleaved with encrypted reasoning, an assistant progress message and one local function call. After saving and loading the history, assert that request two starts with the exact first input followed by all first response output objects in order, then the one local function result. Compare JSON values including original argument strings, message phases and IDs. The clock runs on OpenAI's side. Assert exactly one local dispatch and a second response with visible text `done` and stop reason `Stop`. Verify both calls carry one clock, the same deadline setting and no effort. A fixed `max` request instead carries only the fixed reasoning field and no hosted clock. Test wrong model, missing capability, invalid timing fields, mismatched clock pairs and deadline expiry. Record concise pass evidence in Progress.

A paid live task is optional. Keep it separate from the default suite. Do not claim provider execution from a fixture, local cache or successful command rendering.


## Idempotence and Recovery

Regenerate only from reviewed JSON. Repeating the generator must produce identical bytes. If the feed changes unrelated entries, leave those differences in the temporary directory. If a new record field prevents the generator from compiling, retain default-based construction for legacy rows and regenerate after fixing the parser and renderer. Keep unrelated work intact. Repeat a failing offline case with the same synthetic response before rerunning its suite. Never retry a paid persistent task automatically or store real conversation data in test fixtures.


## Interfaces and Dependencies

The public entry points remain `Options.thinking` in `baikai/src/Baikai/Options.hs`, `InteractiveLaunchRequest.effort` in `baikai/src/Baikai/Interactive.hs` and `AgentRunRequest.effort` in `baikai/src/Baikai/Agent.hs`. Each accepts `Maybe ThinkingLevel`, so a caller selects at most one preference. The generated model uses the provider registered by `baikai-openai/src/Baikai/Provider/OpenAI/Responses.hs`. Codex callers continue to select the CLI transport explicitly.

Use the existing Haskell SDK (`mori://MercuryTechnologies/openai/packages/openai`) for the ordinary request and function definitions. Its local Responses effort type lacks this mode. Apply the existing JSON overlay in the Responses mapper to the complete tools array and reasoning object. No dependency pin, new service, database migration or background worker is planned. Before closing the plan, distill the mode distinction and timing replay rules into the relevant local architecture records.
