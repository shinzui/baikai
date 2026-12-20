---
id: 108
slug: support-asynchronous-tool-results-and-the-wait-tool-on-claude-messages
title: "Support asynchronous tool results and the wait tool on Claude Messages"
kind: exec-plan
created_at: 2026-12-12T22:31:46Z
intention: "intention_01m9p64bgee70ac9xf110qkvkw"
provenance:
  created_by:
    model: "claude-opus-5-5"
    harness: "claude-code"
    at: 2026-12-12T22:31:46Z
  revisions:
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-13T06:45:13Z
      mode: "implement"
      note: "Implement milestones 2-4; milestone 1 probe blocked by an invalid API key"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-14T06:44:35Z
      mode: "update"
      note: "Record the switch to anthropic-version 2026-10-21 on every request, settling the version question"
    - model: "claude-opus-5-5"
      harness: "claude-code"
      at: 2026-12-20T04:23:23Z
      mode: "implement"
      note: "Milestones 1 and 5 accepted live; FRIC-11 resolved; retrospective and ADR 0033 written"
---

# Support asynchronous tool results and the wait tool on Claude Messages

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

On 2026-12-09 Anthropic made *async tools* generally available on the Claude Messages API.
Today a tool that takes minutes, such as a test suite or a build, holds the whole
conversation: baikai's tool loop calls the dispatcher, waits for it to finish, and only then
sends the result. With async tools the application answers a slow call at once with a
*running result*, a `tool_result` block carrying `"status": "running"`, and sends the real
*late result* for the same call in a later turn. Meanwhile Claude keeps working, ends its
turn, or calls a built-in client tool named `wait` to pause until something arrives.

After this plan a baikai caller can do the same thing through provider-neutral types.
A dispatcher can return "started, here is a running note, and here is the action that
completes it". A new `runAsyncToolLoop` sends the running result, answers Claude's `wait`
calls, and delivers late results as they finish. It also cancels unfinished work when the loop
stops. Models and providers that cannot carry async results refuse them locally with
`InvalidRequest` before any credential or network use, instead of sending a request the
provider would reject.

To see it working, run the live smoke case added in Milestone 5:

```bash
cd /Users/shinzui/Keikaku/bokuno/baikai
cabal test baikai-smoke:baikai-smoke --test-options='--case async-haiku55-loop --require-keys'
```

The case declares a `run_tests` tool that answers "still running" immediately and finishes
three seconds later with `227 passed, 1 failed: test_login`. It passes when Claude Haiku 5.5's
final answer names `test_login` and the saved context holds one running result and one
later final result for the same call.


## Progress

- [x] Milestone 1 (prototype, 2026-12-19): a live probe on `claude-haiku-5-5` under
  `anthropic-version: 2026-10-21`, the version baikai sends (Decision Log, 2026-12-13),
  returned HTTP 200 for all three requests. The running result and `wait_20261101` were
  accepted, the model called `wait`, and the final answer named the failing test. A wait turn
  streams only ordinary event types. Record: `docs/validation/plan-108/2026-12-probe.md`. The
  2026-12-12 attempt had stopped at HTTP 401
  ([FRIC-11](../friction-log/11-anthropic-async-tools-probe-rejected-the-session-api-key.md),
  resolved by a new key).
- [x] Milestone 2 (2026-12-12): core vocabulary and the catalog fact. `ToolProgress`,
  `WaitTool` and `Context.waitTool` exist, and `supportsAsyncTools` reaches the generated
  catalog for the nine supported models. OpenAI Chat, OpenAI Responses and both CLI providers
  refuse a declared wait tool and async history before dispatch. Evidence: `baikai-test` 882
  passed (new `AsyncToolsSpec`, 15 cases), `baikai-openai-test` 379 passed (new
  `AsyncHistorySpec`, 7 cases), `baikai-claude-test` 518 passed.
- [x] Milestone 3 (2026-12-12): Claude Messages sends the wait tool after the caller's tools
  and running results as raw `tool_result` blocks with `"status": "running"` and no
  `is_error`. `validateAsyncTools` refuses each protocol violation in the list below, plus a
  `maxWaitSeconds` outside 1 to 86400, before the driver or credentials. A streamed `wait`
  call assembles as an ordinary `ToolCall`. Evidence: `baikai-claude-test` 536 passed (new
  `AsyncToolsSpec`, 18 cases). The Claude Code CLI refusal is covered there too. The API
  version was `2023-06-01` then; since 2026-12-13 it is `2026-10-21` (Decision Log).
- [x] Milestone 4 (2026-12-12): `runAsyncToolLoop` holds and answers wait calls, delivers
  late results after `tool_use` and `end_turn` responses, kills unfinished workers on every
  exit, and reports the calls it abandoned. Evidence: 8 scripted-provider cases in
  `AsyncToolsSpec` pass, including the observed kill of an abandoned worker and of a worker
  whose caller was killed during a held wait. The full offline gate passes: `baikai-test` 890,
  `baikai-openai-test` 379, `baikai-claude-test` 536, `doc-shapes` and `smoke-options`.
- [x] Milestone 5 (2026-12-19): live acceptance on Haiku 5.5 and Fable 5.2 passed and is
  recorded. User documentation, CAP-4, the update-models skill and `CHANGELOG.md` describe the
  feature. Both `async-haiku55-loop` and `async-fable52-loop` passed in three calls:
  `run_tests`, `wait` after the running result, then the final answer. Neither abandoned a
  call, and each saved context held one running result and one later final result. Cost:
  0.000307 USD and 0.022816 USD. Under the same version, the sampling smoke cases on Sonnet
  4.6, Haiku 4.5 and Sonnet 5 passed with `temperature` dropped, and Haiku 4.5 budget
  thinking passed with signed replay. Records: `docs/validation/plan-108/smoke.md` and the
  two `2026-12-19-async-*-loop.json` summaries.

## Surprises & Discoveries

- `Message`, `ToolResultPayload` and `Context` derived `ToJSON` through `DeriveAnyClass`, so
  their default `toEncoding` encodes through `toJSON`, with keys in sorted order. The custom
  encoders that omit `progress` and `waitTool` therefore define only `toJSON`. A
  field-ordered `toEncoding` would have changed the bytes of a directly encoded legacy payload.
  `AsyncToolsSpec` pins the legacy bytes.

- The Claude adapter sends one user message per `ToolResultMessage`; `claude-hs` does not
  merge them, and Anthropic merges consecutive user messages on its side. So a wait answer
  and a late result reach the wire as two adjacent results-only user messages, and the
  ordering refusals reason about the run of consecutive user-role messages, not one message.
  The ordering refusals apply only when the context uses async features, so a context
  without them is refused exactly as before.

- `Baikai.Internal.JSON` is a hidden module, so tests decode a persisted message the public
  way, through the `partial` field of `StartPayload`.

- The Codex CLI and Claude Code CLI providers call the same history refusals as the HTTP
  adapters, in `baikai-openai/src/Baikai/Provider/OpenAI/Cli.hs` and
  `baikai-claude/src/Baikai/Provider/Claude/Cli.hs`. `baikai/src/Baikai/Provider/Cli/Internal.hs`
  calls none, so the async refusal sits beside the others at those call sites.


## Decision Log

- Decision: encode the wait tool and running results through `claude-hs`'s raw escape hatches
  `Messages.VersionedTool` and `Messages.VersionedBlock`. Do not wait for typed SDK support.
  Rationale: `claude-hs` 0.1.0.0 (`mori://shinzui/claude-hs`) has no `status` field on
  `Claude.Messages.Features.ToolResult` and no wait-tool constructor. Its
  `ToolResult` encoder always writes `is_error` when set, and baikai always sets it today.
  `VersionedBlock` already carries baikai's reasoning blocks in
  `baikai-claude/src/Baikai/Provider/Claude/Internal/Request.hs`, so this needs no new
  dependency bound or SDK release. Typed support can replace the raw objects later without
  changing baikai's public API.
  Date: 2026-12-12

- Decision: model async progress as a new `progress :: !ToolProgress` field
  (`ToolFinished | ToolRunning`) on `Baikai.Message.ToolResult` and `ToolResultPayload`,
  keeping `isError`. Do not replace `isError` with a three-way status.
  Rationale: `isError` has many readers (both OpenAI encoders, the CLI providers, the docs and
  persisted conversations), and a final failure already means `is_error: true` on every
  provider. The one invalid combination, running with `isError = True`, is refused by the
  Claude adapter, matching Anthropic's "`status` and `is_error` cannot be sent together". The
  smart constructors never build it. Both records export their constructors, so this is a
  breaking change, recorded under `### Changed (breaking)`.
  Date: 2026-12-12

- Decision: the wait-tool declaration lives on `Context` (`waitTool :: !(Maybe WaitTool)`),
  not on `Options`.
  Rationale: Anthropic requires the wait tool from the first request of a conversation and on
  every later request. Adding it later breaks the preserved-thinking prefix and the cache, so
  it belongs with `tools` and `systemPrompt`, which are also conversation-stable. `Context` is
  exported abstractly (`module Baikai.Context ( Context, ...`) and built from `emptyContext`
  with lenses, so the field is additive for construction.
  Date: 2026-12-12

- Decision: async capability is a catalog fact, `AnthropicMessagesCompat.supportsAsyncTools`.
  It is never a model-ID table or a runtime Models API lookup.
  Rationale: `docs/adr/0009-provider-capability-facts-live-in-the-generated-catalog-record.md`.
  The Models API's `capabilities.async_tools.supported` is a source a curator consults, not a
  request-time dependency.
  Date: 2026-12-12

- Decision: the loop does not send progress updates (a second running result). A caller who
  needs them drives the turns by hand with the Milestone 2 and 3 vocabulary.
  Rationale: progress updates need a second dispatcher protocol and are not required to
  complete a slow call. The wire encoder still supports them because a running late result
  has the same shape.
  Date: 2026-12-12


- Decision: name the loop result's fields `loopContext`, `loopResponse` and `abandonedCalls`,
  not `context` and `response` as first planned.
  Rationale: `Baikai` re-exports every record field selector. A selector named `context`
  made every module that imports `Baikai` and defines its own top-level `context` fail with
  an ambiguous occurrence; `baikai-claude/test/FableContractsSpec.hs` was the first. Caller
  code is just as likely to have such names.
  Date: 2026-12-12

- Decision: a final result that arrives for a call started in the same turn waits for the
  next turn instead of joining the current user turn.
  Rationale: Anthropic needs a model response between two results for one call. Such a call's
  running result is in the current turn, so its final result has to go in a later one.
  Date: 2026-12-12

- Decision: the Claude adapter sends `anthropic-version: 2026-10-21` on every Messages
  request, not only on requests that declare a wait tool. `temperature` and `top_p` are
  dropped on every Claude model and recorded as `sampling_dropped_unsupported_api`.
  Rationale: the user asked on 2026-12-13 for the latest supported version and chose
  drop-and-record over keeping `2023-06-01` for sampling calls. claude-hs already defaults to
  and validates `2026-10-21`. This settles this plan's unresolved version question: the
  Milestone 1 probe now runs under `2026-10-21` (the version the adapter sends), and the
  wait-only header switch in the Milestone 1 plan is no longer needed. The constant is
  `anthropicApiVersion` in `baikai-claude/src/Baikai/Provider/Claude/Internal/Stream.hs`.
  Date: 2026-12-13

## Outcomes & Retrospective

Completed 2026-12-19. Callers can now return a running result for a slow tool, declare
Anthropic's `wait` tool, and deliver the final result later, on the nine catalog models with
`supportsAsyncTools`. `runAsyncToolLoop` drives the protocol, answers wait calls, and kills
unfinished workers on every exit. OpenAI Chat, OpenAI Responses and both CLI providers refuse
async features before dispatch. Live runs on Haiku 5.5 and Fable 5.2 passed (Milestone 5).

What changed from the plan:
- The API-version question was settled by a user decision, not by the probe. On 2026-12-13
  baikai began sending `2026-10-21` on every Messages request and dropping and recording
  `temperature` and `top_p` on every Claude model. The probe then confirmed that version.
  The wait-only header switch in the original Milestone 1 was never needed.
- Under `2026-10-21`, `claude-hs` refuses an empty conversation locally, so a test that
  streamed from an empty context now has one user message.
- The live milestones waited a week for a working key
  ([FRIC-11](../friction-log/11-anthropic-async-tools-probe-rejected-the-session-api-key.md),
  resolved: the user created a new key). The offline milestones did not depend on it.

Lessons:
- Running results stream as ordinary blocks. The streaming assembler needed no change, and a
  `wait` call is an ordinary `ToolCall`.
- Re-exported record selectors make field names part of every importer's namespace, which is
  why the loop result's fields are `loopContext`, `loopResponse` and `abandonedCalls`.

Durable context moved to ADRs:
- [0033](../adr/0033-the-claude-adapter-sends-one-pinned-anthropic-api-version.md): one pinned
  API version and its request rules.
- A dated section in
  [0009](../adr/0009-provider-capability-facts-live-in-the-generated-catalog-record.md):
  `supportsAsyncTools` as a catalog fact, and `supportsSamplingParameters` no longer read.

Left outside this plan: Anthropic retired `claude-sonnet-4-5` on 2026-11-30, and live calls
now return HTTP 404. It is still in `baikai/data/models/anthropic.json`, and the ordinary
smoke run's `claude-sonnet-4-5-thinking-budget` case still names it. Done on 2026-12-19: the
binding is removed and the smoke case runs on Haiku 4.5 (plan 89's Decision Log, ADR 0016's
exception).


## Context and Orientation

**The provider protocol.** This summary was verified on 2026-12-12 from these official pages:
- https://platform.claude.com/docs/en/agents-and-tools/tool-use/async-tools
- https://platform.claude.com/docs/en/agents-and-tools/tool-use/make-tool-calls-async
- https://platform.claude.com/docs/en/agents-and-tools/tool-use/manage-async-tool-calls
- https://platform.claude.com/docs/en/agents-and-tools/tool-use/async-tool-errors
- https://platform.claude.com/docs/en/agents-and-tools/tool-use/async-tools-with-other-features
- the `ToolResultBlockParam` entry of https://platform.claude.com/docs/en/api/messages

The feature is stable and documents no beta header. The application declares the wait tool as
`{"type": "wait_20261101", "name": "wait", "max_wait_seconds": 600}`. The last field is
optional, from 1 to 86400 seconds, and the API tells Claude the value but does not enforce it.
`cache_control` is allowed on it as on any tool. A custom tool named `wait` cannot coexist with
it.

A `tool_result` may carry `"status"` with the values `"running"`, `"completed"` or `"failed"`.
`running` is allowed only for a call to a custom tool the request defines, made directly by
the model. `status` and `is_error` cannot be sent together; even `is_error: false` triggers
the 400. A result without `status` is final: `failed` if `is_error` is true, `completed`
otherwise. A late result is an ordinary `tool_result` with the same `tool_use_id` in a later
user message, for example:

```json
{"role": "user", "content": [
  {"type": "tool_result", "tool_use_id": "toolu_02", "content": "A result arrived."},
  {"type": "tool_result", "tool_use_id": "toolu_01", "content": "227 passed, 1 failed: test_login"}]}
```

The ordering rules are these. Two results for one call need a Claude response between them.
Anthropic merges consecutive user messages, so separate messages do not count. A message
carries at most one result per call. `tool_result` blocks come before any other content in
the message. No result may follow a final one. The call, its first result, and the tool's
definition stay in every later request while a later result of the call remains in
`messages`.

Claude calls `wait` like any client tool, for example
`{"type": "tool_use", "id": "toolu_02", "name": "wait", "input": {"timeout_seconds": 120}}`.
`timeout_seconds` is optional and advisory. The application answers it with an ordinary,
never running, `tool_result`. The documented texts are:
- `A result arrived.`
- `No news. The wait ended after {seconds} seconds.`
- `No call is running.`

The application may hold its answer until a result arrives or
`min(timeout_seconds, max_wait_seconds)` elapses. It must not hold when the same response
also calls another tool. Claude may instead end its turn with `end_turn` while calls run, and
the application still sends the late results afterwards.

To give up on a call, send a final failed result whose content ends with
`This tool call was stopped before it finished. Its outcome is unknown.`

Every violation is a 400 `invalid_request_error`. Anthropic documents no new stop reason, no
new content type, and no async-specific usage field. The added reference text counts as input
tokens. Batches, compaction, HIPAA organizations, server tools, MCP connector tools and
Anthropic-schema tools cannot be async.

As of 2026-12-12, the curated catalog models the docs list as supported are:
- `claude-fable-5-2`, `claude-fable-5-1` and `claude-fable-5`
- `claude-opus-5-5`, `claude-opus-5` and `claude-opus-4-8`
- `claude-sonnet-5-5` and `claude-sonnet-5`
- `claude-haiku-5-5`

These curated models are not listed: `claude-opus-4-7`, `claude-opus-4-6`, `claude-opus-4-5`,
`claude-sonnet-4-6`, `claude-sonnet-4-5` and `claude-haiku-4-5`. Re-check the list on the
async-tools overview page when you curate the fact; this plan's copy was extracted from the
rendered page.

**Resolved 2026-12-13 (see Decision Log): baikai now sends `2026-10-21` on every request.**
The original question follows. The docs' cURL example sends `anthropic-version: 2026-10-21`, while
baikai sends `2023-06-01` (`baikai-claude/src/Baikai/Provider/Claude/Internal/Stream.hs`,
the `version = Just "2023-06-01"` line, and the header code in `Transport.hs` and `Sse.hs`).
Nothing says whether older versions accept `status`. Version `2026-10-21` also removes
`temperature`, `top_p` and `top_k`. Every supported model above already has
`supportsSamplingParameters = False`, so a version switch scoped to async requests would not
lose sampling. Milestone 1 settles the question with a live probe before any encoder is written.

**Baikai today.** These files matter, all relative to the repository root
`/Users/shinzui/Keikaku/bokuno/baikai`.

`baikai/src/Baikai/Message.hs` defines `Message` (`UserMessage`, `AssistantMessage`,
`ToolResultMessage`). `ToolResultPayload` holds `toolCallId`, `toolName`, `content`, `isError`
and `timestamp`, and `ToolResult` holds `content` and `isError`, with constructors such as
`toolResultText`, `toolResultErrorText` and `toolResultFromCallNow`. Persisted conversations
decode through `baikai/src/Baikai/Internal/JSON.hs`. Its `"ToolResultMessage"` branch reads
those five keys.

`baikai/src/Baikai/Context.hs` defines `Context` (`systemPrompt`, `messages`, `tools`),
`appendToolResult` and the history refusals `refuseAssistantDataHistory` and
`refuseAssistantReplayHistory`, which adapters call to reject history they cannot send.
`baikai/src/Baikai/Tool.hs` defines `Tool` and `ToolChoice`.

`baikai/src/Baikai/Provider/Registry.hs` defines `runToolLoop` and `runToolLoopWith`. They
call the model, stop unless the stop reason is `ToolUse` with uncut calls, dispatch every
call sequentially through `appendToolResult`, and repeat within a turn budget.

In `baikai-claude/src/Baikai/Provider/Claude/Internal/Request.hs`, `mapRequest` validates
and maps a request. Its local refusals (persistent reasoning, unsupported forced tool choice,
foreign replay state) become `InvalidRequest` before credentials are read. `mapMessage` turns
each `ToolResultMessage` into a user message holding one
`Messages.InputToolResult (Messages.ToolResult id payload (Just err) Nothing)`, so `is_error`
is always sent. `mkAnthropicTool` maps caller tools.

In `baikai-claude/src/Baikai/Provider/Claude/Shape.hs`, `shapeRequestBody` post-processes the
JSON body. `replaceToolSchemas` patches `input_schema` **by position** against
`Context.tools`, and `markLastTool` puts the tool cache breakpoint on the **last** tool, so
anything appended after the caller's tools is left alone by the first and receives the second.

The non-Claude encoders that must refuse async history are:
- `baikai-openai/src/Baikai/Provider/OpenAI/Internal/Request.hs` (Chat Completions)
- `baikai-openai/src/Baikai/Provider/OpenAI/Responses/Request.hs`
- `baikai/src/Baikai/Provider/Cli/Internal.hs` (CLI providers)

Catalog facts flow from `anthropicInclude` in `baikai/fetch/FetchModelsCore.hs` (the record
`AnthropicGenerationFacts` and the renderer `renderModelCompat`) into
`baikai/data/models/anthropic.json`. From there `baikai/gen/GenModelsCore.hs` generates
`baikai/src/Baikai/Models/Generated.hs` as `Baikai.Compat.AnthropicMessagesCompat` values. Its
`FromJSON` instance defaults optional facts for older persisted models. The facts are pinned
in `baikai/test/CatalogSpec.hs` (`expectedAnthropicFacts`), `baikai/test/FetchModelsSpec.hs`
and `baikai-claude/test/ThinkingSpec.hs` (`anthropicModels`).

Evidence: `baikai/src/Baikai/Evidence.hs` defines `evidenceSchemaVersion`, currently
`baikai.model-call-evidence/2.9`. It is unreleased as of 2026-12-12, per `CHANGELOG.md`.
Content commitments hash message JSON, and the request-configuration digest reduces each tool
to its name (`summariseTools`).

The live runner is `baikai-smoke/test/Smoke.hs` with selectors in
`baikai-smoke/test/SmokeOptions.hs`. Cache cases use `--case NAME` without `--new-models`,
which is the pattern the async cases follow.

**Relevant ADRs.**
- [ADR 0009](../adr/0009-provider-capability-facts-live-in-the-generated-catalog-record.md):
  capability facts are fields of the generated catalog record, curated with dated sources.
- [ADR 0003](../adr/0003-the-adapter-owns-the-translation-description.md): the adapter that
  builds the wire request describes what it did. The Claude adapter alone decides what the
  wait tool and statuses become.
- [ADR 0019](../adr/0019-reasoning-continuation-is-scoped-to-its-provider-and-model.md): new
  content fields are omitted from JSON at their default, so legacy records re-encode
  identically and earlier content digests stay valid. `progress` follows that rule.
- [ADR 0010](../adr/0010-a-stream-consumer-that-stops-owns-cancelling-the-producer.md): whoever
  stops consuming owns cancelling the producer, using a masked fork, `bracket`/`killThread`,
  and a closed flag instead of sentinel writes. The async loop owns its completion workers in
  the same way.
- [ADR 0005](../adr/0005-what-baikai-deliberately-does-not-do.md): baikai does not own retries;
  the loop never re-runs a tool or a model call.
- [ADR 0017](../adr/0017-a-documented-example-compiles-in-the-test-suite.md): a `haskell` Shape
  in a capability record compiles in `baikai-smoke:doc-shapes`.
- [ADR 0016](../adr/0016-deprecated-names-are-removed-at-the-next-major.md) is not engaged:
  nothing is deprecated.

**Related work.** `docs/plans/105-guard-unsupported-assistant-prefills-on-claude-messages-and-enable-fable-5-2.md`
established the local-refusal pattern for Messages history. `claude-hs` plan
`mori://shinzui/claude-hs/plans/6-complete-claude-messages-request-and-tool-feature-coverage`
is where typed SDK support would belong. This plan does not depend on it.


## Plan of Work

**Milestone 1 (prototype).** Run the probe in Concrete Steps against `claude-haiku-5-5`, the
cheapest supported model, which also accepts forced tool choice and so calls `run_tests`
deterministically. The probe sends three requests:
1. It forces the `run_tests` call.
2. It returns a running result.
3. It answers the wait call, if any, together with the late result.

It then repeats the second request with `stream: true` and counts SSE event names. Since
2026-12-13 baikai sends `2026-10-21` on every request (Decision Log), so the probe runs under
that version by default and passes when request 2 returns HTTP 200; the fallback below is
kept only as history. Originally: the probe passed, and baikai kept `2023-06-01`, when
request 2 returned HTTP 200 under `2023-06-01`.
If request 2 returns a 400 that names the version or the `status` field, rerun with
`ANTHROPIC_VERSION_UNDER_TEST=2026-10-21`. If that passes, record the decision that the Claude
adapter sends `2026-10-21` on requests whose context declares a wait tool, and only on those.
Then add that header choice to Milestone 3 through the existing configurable version path in
`Transport.hs` and `Sse.hs`. If neither version accepts the request, stop and record the
response in Surprises & Discoveries. Save the summaries (status codes, stop reasons, block
types, tool names, event counts, no message text) to
`docs/validation/plan-108/2026-12-probe.md`. The model may call `wait` or end its turn after
the running result; both outcomes satisfy the probe, and the record says which occurred.

**Milestone 2: core vocabulary and catalog fact.**

In `baikai/src/Baikai/Message.hs`:
- Add `data ToolProgress = ToolFinished | ToolRunning` and the field `progress :: !ToolProgress`
  to `ToolResult` and `ToolResultPayload`.
- Existing constructors set `ToolFinished`. Add `toolResultRunningText :: Text -> ToolResult`
  and `toolResultStopped :: ToolResult`. The latter is a final error whose text ends with
  Anthropic's sentence, `This tool call was stopped before it finished. Its outcome is unknown.`
- `toolResultFromCallNow` copies `progress` through.
- Replace the derived `ToJSON` of `ToolResultPayload` with an encoder that omits `progress` at
  `ToolFinished`, and extend the decoder in `baikai/src/Baikai/Internal/JSON.hs` with
  `.:? "progress" .!= ToolFinished`. A legacy record then round-trips byte for byte.

In `baikai/src/Baikai/Tool.hs`, add `data WaitTool = WaitTool {maxWaitSeconds :: !(Maybe Natural)}`
and `defaultWaitTool` (no limit). In `baikai/src/Baikai/Context.hs`, add
`waitTool :: !(Maybe WaitTool)` to `Context` (`Nothing` in `emptyContext`). Check whether
`Context`'s JSON reaches any digest or persisted format; if it does, omit the key at `Nothing`.

Also add these to `baikai/src/Baikai/Context.hs`:
- `isWaitCall :: Context -> ToolCall -> Bool`: true when `waitTool` is set and the call is
  named `wait`. That is unambiguous because Milestone 3 refuses a caller tool named `wait`
  alongside the wait tool.
- `hasAsyncToolHistory :: Context -> Bool`: any running result, or any second result for one
  call ID.
- `refuseAsyncToolHistory :: Context -> Either BaikaiError ()`: refuses a set `waitTool` or
  async history with `InvalidRequest`. The message reads "this provider does not support
  asynchronous tool results; use a Claude Messages model whose catalog record has
  supportsAsyncTools".

Call `refuseAsyncToolHistory` from the OpenAI Chat, OpenAI Responses and CLI request paths
beside their existing `refuseAssistantReplayHistory` calls.

Add `supportsAsyncTools :: !Bool` to `Baikai.Compat.AnthropicMessagesCompat`, defaulting to
`False` in `defaultAnthropicMessagesCompat` and decoding with `.:? "supportsAsyncTools" .!= False`.
Add the same field to `AnthropicGenerationFacts` in `baikai/fetch/FetchModelsCore.hs`, set it
for the nine supported curated models with a dated source comment, and render
`"supportsAsyncTools"` in the Anthropic compat block. Teach `baikai/gen/GenModelsCore.hs` to
parse and emit it. The generator links the library that contains the stale `Generated.hs`, so
it cannot build after a record gains a field. Patch the generated `AnthropicMessagesCompat`
expressions just enough to compile, then run `cabal run baikai-gen-models` and confirm the
output matches. Plan 91 used the same procedure. Update `baikai/data/models/anthropic.json`
by refetching through the update-models procedure, or by hand-adding the one field per entry.
Do not copy fetched JSON wholesale: models.dev no longer lists `claude-sonnet-4-5` (see plan 89).

Extend the pinned facts in `baikai/test/CatalogSpec.hs`, `baikai/test/FetchModelsSpec.hs` and
`baikai-claude/test/ThinkingSpec.hs`. Add `baikai-test` cases for the legacy round trip, the
running round trip, `isWaitCall`, and `hasAsyncToolHistory`. Add `baikai-openai-test` cases
showing that Chat and Responses return `InvalidRequest` for a running result and for a set
`waitTool` without dispatching.

**Milestone 3: Claude Messages encoding and guards.**

In `baikai-claude/src/Baikai/Provider/Claude/Internal/Request.hs`, `mapRequest` refuses each
of these with `InvalidRequest`, before credentials, naming the message index where one exists:
- a set `waitTool` or async history on a model whose compat has `supportsAsyncTools = False`;
- async history without `waitTool`;
- a caller tool named `wait` while `waitTool` is set;
- a running result whose call is not a call to a tool in `Context.tools`, which includes the
  wait call itself;
- a running result with `isError = True`;
- a result for a call ID that already has a final result earlier in history;
- two results for one call ID with no assistant message between them;
- a `ToolResultMessage` that follows a `UserMessage` in the same run of consecutive user-role
  messages, because Anthropic merges the run and requires results first.

Encode results as follows:
- Running results go through `Messages.VersionedBlock` as
  `{"type": "tool_result", "tool_use_id": ..., "status": "running", "content": ...}`, without
  `is_error`, and with `content` omitted when empty.
- Final results keep today's `InputToolResult` encoding. A late final result is legal without
  `status`.
- Append the wait tool after the caller's tools as `Messages.VersionedTool` with `type`,
  `name` and `max_wait_seconds` when set. Positional schema patching then leaves it alone, and
  a tool cache breakpoint lands on it, which Anthropic allows.

If Milestone 1 chose the newer API version, send it only for requests whose context declares
the wait tool.

Confirm that `summariseTools` in `baikai/src/Baikai/Evidence.hs` reduces the wait tool to
`wait` without failing on a tool that has no `description` or `input_schema`.

Add request-capture tests in `baikai-claude/test/` for:
- the exact wire JSON of the wait tool, a running result, and a late final result in the
  same user turn as the wait answer;
- each refusal above;
- an unchanged body for a context without async features.

Add an SSE fixture in which a response calls `wait` with `{"timeout_seconds": 120}`, and
assert that it assembles to `ToolCall {name = "wait"}` with stop reason `ToolUse`.

**Milestone 4: the async tool loop.** In `baikai/src/Baikai/Provider/Registry.hs`, add:

```haskell
data AsyncDispatch
  = DispatchFinished ToolResult
  | DispatchStarted ToolResult (IO ToolResult)

data AsyncToolLoopResult = AsyncToolLoopResult
  { loopContext :: Context,
    loopResponse :: Response,
    abandonedCalls :: Vector ToolCall
  }

runAsyncToolLoop :: Int -> (ToolCall -> IO AsyncDispatch) -> Model -> Context -> Options -> IO AsyncToolLoopResult
runAsyncToolLoopWith :: ProviderRegistry -> Int -> (ToolCall -> IO AsyncDispatch) -> Model -> Context -> Options -> IO AsyncToolLoopResult
```

`DispatchStarted note complete` sends `note`, which must be running and should be built with
`toolResultRunningText`, then runs `complete` on a worker thread.

The loop behaves as follows:
1. If `Context.waitTool` is `Nothing`, the loop returns an error-shaped `Response` carrying
   `InvalidRequest` without calling the provider. Enabling the tool mid-conversation would
   break the thinking prefix, so the caller must declare it from the first request.
2. After a `ToolUse` response, the loop dispatches the non-wait calls in order, as
   `runToolLoop` does. It uses the same safe-dispatcher rule: a synchronous exception becomes
   an error result, and an asynchronous one is rethrown.
3. It answers the wait call last. If the wait call is the only call, the loop holds until a
   completion arrives or the hold bound elapses. Otherwise it answers immediately.
4. It appends the answers, then every completed late result. Because these are all
   `ToolResultMessage`s, Anthropic merges them into one results-only user turn.
5. After an `EndTurn` response with work pending, the loop waits for the next completion within
   the hold bound and appends it alone as the next turn.
6. It stops on an error-shaped response, a cut-off call, an exhausted budget, an `EndTurn`
   with nothing pending, or a hold bound that elapses after an `EndTurn` while work is
   still pending.

The hold bound is the smallest of:
- the call's `timeout_seconds` argument, if present;
- `WaitTool.maxWaitSeconds`, if set;
- 600 seconds.

Workers are forked under `mask` and released by `bracket` with `killThread`, as in ADR 0010.
Each delivers its result through an STM `TQueue`. A worker's synchronous exception becomes a
final error result with the exception text. On every exit, including an asynchronous exception
in the caller, live workers are killed and their calls are returned in `abandonedCalls`.
`toolResultStopped` lets a caller close them out. Use only `base` and `stm`, which `baikai`
already depends on.

Test with a scripted fake provider registered in a local `ProviderRegistry`, following the
existing `runToolLoop` tests in `baikai/test/`. Cover:
- a hold that ends with a completion, producing one user turn of the wait answer plus the
  late result;
- an `EndTurn` with pending work, followed by a late result sent alone;
- a wait alongside another call, which is not held;
- a worker that throws, which produces a final error result;
- budget exhaustion with a pending worker, which is killed (observe an `MVar` written in its
  `finally`) and reported in `abandonedCalls`;
- a missing `waitTool`, which makes no provider call.

**Milestone 5: live acceptance and documentation.** Add
`baikai-smoke/test/AsyncToolsSmoke.hs` with the cases `async-haiku55-loop` and
`async-fable52-loop`, selected like cache cases in `SmokeOptions.hs` and `Smoke.hs`. Each
runs `runAsyncToolLoop` with a budget of 6, `maxTokens` 4096 and a 120-second request timeout,
using the `run_tests` tool described in Purpose (three-second completion). Each asserts:
- the final text contains `test_login`;
- the context holds a running and a later final result for one call ID;
- the observed model equals the requested model;
- nothing is abandoned.

Each case prints a `baikai.async-tools-smoke/1` JSON summary with:
- the requested and observed model;
- the endpoint;
- the count of model calls;
- whether `wait` was called and whether `EndTurn` preceded the late result;
- the cost basis.

The summary excludes conversation text and thinking. The Fable 5.2 case uses high effort, so
signed thinking must survive the running and late results under the append-only rule.

Document the feature in a new "Asynchronous tool results" section of `docs/user/tools.md`.
Cover the declaration, the dispatcher contract, the loop's hold and stop rules, the local
refusals, the append-only rule, and the extra input tokens. Add the catalog fact to
`docs/user/models-and-providers.md`. Update CAP-4 (`docs/capabilities/tool-calling.md`) and its
`baikai-smoke/doc-shapes` twin if its Shape gains the async example. Name `supportsAsyncTools`
among the required Anthropic facts in `agents/skills/update-models/SKILL.md`. Record
`CHANGELOG.md` entries under `### Changed (breaking)` (the new record fields) and `### Added`.
Content commitments of running results change because they carry `progress`. If schema 2.9 is
still unreleased, fold that into its note; otherwise advance to 2.10 and document it in
`docs/user/model-call-evidence.md`. At completion, distill a new ADR if the
`ToolProgress`/refusal split proves durable.


## Concrete Steps

Run every command from `/Users/shinzui/Keikaku/bokuno/baikai`.

Milestone 1 probe. It needs `ANTHROPIC_API_KEY`, and `ANTHROPIC_WORKSPACE_ID` when the key
is not scoped to one workspace. It prints no secrets. Each run costs three or four small
Haiku 5.5 requests.

```bash
P=$(mktemp -d "${TMPDIR:-/tmp}/baikai-async-probe.XXXXXX")
V=${ANTHROPIC_VERSION_UNDER_TEST:-2026-10-21}
hdrs=(-H "x-api-key: $ANTHROPIC_API_KEY" -H "anthropic-version: $V" -H "content-type: application/json")
[ -n "${ANTHROPIC_WORKSPACE_ID:-}" ] && hdrs+=(-H "anthropic-workspace-id: $ANTHROPIC_WORKSPACE_ID")
tools='[{"name":"run_tests","description":"Start the test suite. It takes minutes; a running result arrives first.","input_schema":{"type":"object","properties":{}}},{"type":"wait_20261101","name":"wait","max_wait_seconds":600}]'
post() { curl -sS -o "$P/$1.json" -w "$1 HTTP %{http_code}\n" "${hdrs[@]}" https://api.anthropic.com/v1/messages -d @"$P/$1.req.json"; }
summary() { jq -c '{stop_reason, model, blocks: [.content[]? | {type, name}], error: .error.message}' "$P/$1.json"; }

jq -n --argjson tools "$tools" '{model:"claude-haiku-5-5",max_tokens:1024,tools:$tools,tool_choice:{type:"tool",name:"run_tests"},messages:[{role:"user",content:"Run the tests, then tell me which test failed."}]}' > "$P/r1.req.json"
post r1; summary r1
call=$(jq -r '.content[] | select(.type=="tool_use") | .id' "$P/r1.json")

jq --slurpfile r "$P/r1.json" --arg id "$call" '.tool_choice={type:"auto"} | .messages += [{role:"assistant",content:$r[0].content},{role:"user",content:[{type:"tool_result",tool_use_id:$id,content:"Started job 12. The tests are still running.",status:"running"}]}]' "$P/r1.req.json" > "$P/r2.req.json"
post r2; summary r2

jq '.stream=true' "$P/r2.req.json" > "$P/r2s.req.json"
curl -sS -N "${hdrs[@]}" https://api.anthropic.com/v1/messages -d @"$P/r2s.req.json" | sed -n 's/^event: //p' | sort | uniq -c

wait_id=$(jq -r '[.content[] | select(.type=="tool_use" and .name=="wait") | .id][0] // empty' "$P/r2.json")
late=$(jq -n --arg id "$call" '{type:"tool_result",tool_use_id:$id,content:"227 passed, 1 failed: test_login"}')
if [ -n "$wait_id" ]; then c=$(jq -n --arg w "$wait_id" --argjson l "$late" '[{type:"tool_result",tool_use_id:$w,content:"A result arrived."},$l]'); else c=$(jq -n --argjson l "$late" '[$l]'); fi
jq --slurpfile r "$P/r2.json" --argjson c "$c" '.messages += [{role:"assistant",content:$r[0].content},{role:"user",content:$c}]' "$P/r2.req.json" > "$P/r3.req.json"
post r3; summary r3
jq -r '[.content[]? | select(.type=="text") | .text] | join(" ")' "$P/r3.json" | grep -c test_login
```

A passing run looks like this. The r2 stop reason may instead be `end_turn` with no `wait`
block, and the event counts vary:

```text
r1 HTTP 200
{"stop_reason":"tool_use","model":"claude-haiku-5-5","blocks":[{"type":"tool_use","name":"run_tests"}],"error":null}
r2 HTTP 200
{"stop_reason":"tool_use","model":"claude-haiku-5-5","blocks":[{"type":"thinking","name":null},{"type":"tool_use","name":"wait"}],"error":null}
r3 HTTP 200
1
```

If r2 calls a tool other than `wait`, or returns an empty `content`, the script cannot build
r3. Record that response and rerun; the version question is already answered by r2's status
code.

Milestones 2 to 4 offline gate:

```bash
env -u OPENAI_KEY -u OPENAI_API_KEY TASTY_NUM_THREADS=1 cabal test baikai:baikai-test baikai-openai:baikai-openai-test baikai-claude:baikai-claude-test baikai-smoke:doc-shapes baikai-smoke:smoke-options
fourmolu --mode check $(git diff --name-only -- '*.hs' | grep -v Models/Generated.hs)
git diff --check
```

Milestone 5 live acceptance. Each case makes up to six model calls:

```bash
cabal test baikai-smoke:baikai-smoke --test-options='--case async-haiku55-loop --require-keys'
cabal test baikai-smoke:baikai-smoke --test-options='--case async-fable52-loop --require-keys'
```


## Validation and Acceptance

Milestone 1 is accepted when the recorded probe shows HTTP 200 for the running-result request
under the version baikai will send, and the Decision Log names that version.

Milestone 2 is accepted when these all hold, and the offline gate passes:
- A legacy tool-result JSON record (no `progress` key) decodes to `ToolFinished` and
  re-encodes byte for byte.
- A running result round-trips.
- `Models.anthropic_claude_haiku_5_5` reports `supportsAsyncTools = True` and
  `Models.anthropic_claude_opus_4_7` reports `False`.
- A Chat or Responses request whose context holds a running result returns `InvalidRequest`
  with the documented message and no dispatch.

Milestone 3 is accepted when the captured request body for a context with
`waitTool = Just (WaitTool (Just 600))` and one running result contains, after the caller's
tools,
`{"type": "wait_20261101", "name": "wait", "max_wait_seconds": 600}`, and a `tool_result`
with `"status": "running"` and no `is_error`. Each refusal listed in Milestone 3 must return
`InvalidRequest` before the transport is reached, which the test proves with a transport that
fails if called. A context without async features must produce a body byte-identical to
before.

Milestone 4 is accepted by the scripted-provider cases listed in its section, in particular
the observed killing of an abandoned worker.

Milestone 5 is accepted only by passing live runs of both cases, saved as redacted records
under `docs/validation/plan-108/`. A missing key or a skip leaves the acceptance outstanding.
An HTTP 401 or a workspace-selection 400 does not count either, since both occur before model
execution.


## Idempotence and Recovery

Every offline step can be repeated. Regeneration is deterministic, and the stale-generator
patch is repeatable because `cabal run baikai-gen-models` overwrites it. The probe and the
smoke cases are paid requests. Rerun only a failing case, and keep each run's output
separately. Workers started by the loop or the smoke cases are killed on exit. A crashed test
process leaves no external state, because `run_tests` is a local timer.


## Interfaces and Dependencies

No new package dependencies. `baikai` uses only `base` and `stm`, and `baikai-claude` uses
`claude-hs ==0.1.0.0` through its raw `VersionedBlock`/`VersionedTool` constructors.

This plan owns these public interfaces:
- `Baikai.Message.ToolProgress` (`ToolFinished`, `ToolRunning`), the `progress` field on
  `ToolResult` and `ToolResultPayload`, `toolResultRunningText` and `toolResultStopped`;
- `Baikai.Tool.WaitTool` and `defaultWaitTool`;
- `Baikai.Context.waitTool`, `isWaitCall`, `hasAsyncToolHistory` and
  `refuseAsyncToolHistory`;
- `Baikai.Compat.AnthropicMessagesCompat.supportsAsyncTools`;
- `Baikai.Provider.Registry.AsyncDispatch`, `AsyncToolLoopResult` (`loopContext`,
  `loopResponse`, `abandonedCalls`), `runAsyncToolLoop` and `runAsyncToolLoopWith`.

The catalog JSON gains a per-model `"supportsAsyncTools"` key in Anthropic compat blocks.

Plan 89 changes the same fetch and generator files to retain retired models. Whichever lands
second rebases its curation edits onto the other's, and neither changes the other's semantics.
