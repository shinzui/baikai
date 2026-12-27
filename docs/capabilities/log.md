# Bundle Update Log

## 2026-12-27
* **Release**: CAP-36 through CAP-39 cover refusal reports, asynchronous tools, persistent reasoning and kit rules. CAP-15, CAP-17, CAP-18, CAP-34 and CAP-35 now name the releases adding typed policy inputs and detailed reports.
* **Update**: CAP-15, CAP-17, CAP-18, CAP-34 and CAP-35 describe typed policy inputs, checked commands and refusal reports on successful and interrupted calls. The changes are unreleased.

## 2026-12-26
* **Update**: CAP-5: Claude Messages refuses `JsonObject` locally, because the API rejects a schema without `additionalProperties: false`, and reports `schema_enforcement_failed` as a `DecodeFailure`. Live evidence is in `docs/validation/plan-109/smoke.md`. Unreleased; the since value is unchanged.

## 2026-12-19
* **Update**: CAP-13 and CAP-11 live evidence: under `anthropic-version: 2026-10-21`, Sonnet 4.6, Haiku 4.5 and Sonnet 5 accepted requests with sampling dropped, and Haiku 4.5 budget thinking passed with signed replay (`docs/validation/plan-108/smoke.md`). The generated catalog no longer contains `claude-sonnet-4-5`.

## 2026-12-13
* **Update**: CAP-13 and CAP-11: the Claude Messages adapter sends `anthropic-version: 2026-10-21`, so `temperature` and `top_p` are dropped on every Claude model and recorded as `sampling_dropped_unsupported_api`. Unreleased; since values are unchanged.

## 2026-12-12
* **Update**: CAP-4: document asynchronous tool results on Claude Messages (running results, the wait tool, `runAsyncToolLoop`) and the local refusals elsewhere, with offline evidence; live acceptance is pending (plan 108). The since value is unchanged.

## 2026-11-23

* **Release**: Add [CAP-33](responses-output-item-replay.md) and
  [CAP-34](reviewed-codex-batch-hooks.md) for `baikai-openai 0.7.4.0` and
  [CAP-35](reviewed-codex-agent-hooks.md) for `baikai-agent 0.3.0.0`.
  [CAP-3](generated-model-catalog.md) covers the new bindings in
  `baikai 0.11.0.0`. [CAP-13](anthropic-messages-backend.md) describes the
  Messages transport and assistant prefill rules in `baikai-claude 0.7.3.1`.

## 2026-11-14

* **Release**: CAP-15: core 0.10.1.1 and adapter 0.7.3.1, with documentation, are now published. Isolated core and adapter archive tests pass; the adapter resolves the fixed core from signed Hackage sources.

* **Update**: CAP-15: prepare correcting core 0.10.1.1 and adapter 0.7.3.1 release notes, preserving original since and requiring the fixed core. Publication awaits release confirmation.

## 2026-11-13
* **Update**: CAP-15: document final completed Codex message selection and positive parser, public completion/stream, and evidence regressions; preserve original since and keep release verification pending.

## 2026-11-03
* **Release**: Publish CAP-32 (traced effectful collection) in baikai-effectful 0.5.0.0 with baikai 0.10.1.0. Both archives pass isolated Hackage-only verification, and the published API consumer compiles. Existing capability since values remain unchanged.
* **Update**: Add CAP-32 for traced effectful collection and bounded abort acknowledgement; update CAP-20, CAP-9 and CAP-19 to distinguish fold ownership from general-stream abandonment.

## 2026-10-25

* **Release**: Add [CAP-31](explicit-reasoning-off.md) for explicit reasoning
  off in `baikai 0.10.0.0`, with `baikai-claude 0.7.3.0` and
  `baikai-openai 0.7.3.0`, and its compiled Shape. [CAP-11](reasoning-effort-control.md)
  keeps its original availability and links the new capability.
* **Release**: [CAP-12](prompt-cache-retention.md) records shared system-prefix
  markers, endpoint policies and verified Luna Long pricing in those versions.
  [CAP-19](model-call-evidence.md) names evidence schema 2.8. Existing `since`
  values remain unchanged. [CAP-3](generated-model-catalog.md),
  [CAP-14](openai-chat-completions-backend.md), [CAP-23](openai-responses-backend.md)
  and [CAP-26](tiered-cache-write-pricing.md) now name the published versions
  for their previously unreleased compatibility and native-cache evolution.

* **Release**: [CAP-27](typesafe-judgments.md) ships in `baikai-typesafe 0.1.0.0`.
  Add [CAP-28](structured-answer-content.md) and [CAP-29](neutral-judgments.md)
  for core 0.9.0.0, and [CAP-30](structured-answer-span-export.md) for
  `baikai-trace-otel 0.4.1.0`. Earlier capability availability stays unchanged.

* **Update**: Add [CAP-27](typesafe-judgments.md) for default-branch TypeSafe judgment support, with `since: unreleased` and a compiled shape.

## 2026-10-10

* **Release**: Add [CAP-25](batch-cli-cancellation.md), first shipped in
  `baikai-claude 0.7.1.1` and `baikai-openai 0.7.1.1` with `baikai 0.8.0.0`.
  [CAP-15](subscription-cli-backends.md) retains its original `since` and links
  the independently versioned cancellation guarantee.
* **Release**: Add [CAP-26](tiered-cache-write-pricing.md), first shipped in
  `baikai 0.8.0.0`, for the tier-specific long cache-write rate that earlier
  policies cannot express. [CAP-7](usage-and-cost-accounting.md) retains its
  original `since` and describes the constructor migration.
* **Update**: [CAP-3](generated-model-catalog.md) records Haiku 5.5, corrected
  Sonnet rates/context, and the source-distribution fixture fix. Existing
  capability availability dates remain unchanged. Both new Haskell Shape blocks
  have compiled doc-shapes counterparts.

## 2026-10-06
* **Update**: [CAP-15](subscription-cli-backends.md). Add unreleased batch cancellation contract, real-process regression evidence, and explicit POSIX group/platform limits.

## 2026-10-02

* **Update**: CAP-21 (kit installer) records per-item visibility (IR-12),
  shipping as `baikai-kit 0.4.0.0`. An item is `tool-only` by default or
  `shared`, chosen in the manifest or by `kit install --shared`/`--tool-only`,
  and each provider honours it or the install refuses: Claude Code through
  tracked links, Codex skills through disabled `config.toml` entries that
  `codexSessionArgs` re-enables, and Codex custom agents only with explicit
  acceptance. `Baikai.Kit.CodexConfig` and `Baikai.Kit.Visibility` join the
  interface. A consumer pinned to 0.3 still has the whole lifecycle, only
  without the choice, so the record keeps `since: "0.1.0.1"`. The breaking
  surface change is in the stability note.

* **Correction**: CAP-7 (usage and cost accounting) said Astra's optional
  pricing policy and `computeCostForService` were "unreleased provider work";
  both shipped in `baikai 0.7.0.0`, and the paragraph now says so.

## 2026-09-30

* **Update**: CAP-3 (generated model catalog) and CAP-23 (OpenAI Responses API
  backend) record `baikai 0.7.2.0`, which adds `openai_gpt_6_1_sol` and
  `anthropic_claude_sonnet_5_5`. GPT-6.1 Sol carries the `OpenAIResponses`
  dispatch override, so CAP-23's upgrade note names it. No new `compat` field,
  so both records keep their `since`. The CAP-5 and CAP-15 entry below ships as
  `baikai-claude 0.7.1.0` and `baikai-openai 0.7.1.0`.

* **Update**: CAP-5 (structured output) and CAP-15 (subscription CLI backends)
  record that the CLI providers now pass a `JsonSchema` through —
  `claude -p --json-schema` and `codex exec --output-schema <temporary file>` —
  and that `StructuredOutputSupport`, `declaredStructuredOutput`, and
  `ApiProvider.structuredOutput` report it without a call (IR-11). CAP-5's
  "API providers only" limit is gone and its evidence names the two new
  hermetic `StructuredCliSpec` suites. Neither record's Shape block changed.

## 2026-09-23

* **Update**: CAP-3 (generated model catalog) and CAP-23 (OpenAI Responses API
  backend) record `baikai 0.7.1.0`, which adds `openai_gpt_6_sol`,
  `openai_gpt_6_luna`, and `anthropic_claude_opus_5_5`. Sol and Luna carry the
  `OpenAIResponses` dispatch override, so CAP-23's upgrade note now names them
  beside Astra. The catalog grew without a new `compat` field, so both records
  keep their `since`.

* **Update**: CAP-21 (kit installer) records `KitConfig.projectRoot`, the
  `kitConfig` smart constructor, and the `projectRootByMarkers` and
  `findProjectRoot` resolvers (IR-8). Project scope used to be whatever
  directory a command ran in, so an install from `src/` was invisible to
  `kit status` at the root; now every project-scope path derives from one
  resolved root. The Shape block builds the configuration with `kitConfig`,
  because `KitConfig` gained a strict field and a record literal must now set
  every field — the change is breaking and ships in `baikai-kit 0.3.0.0`.

* **Update**: CAP-21 (kit installer) records that `kit status` reports local
  edits (IR-7). The status vocabulary is now a list of composable conditions
  rather than one enumerated state, and `dirty` — which meant the upstream
  sources changed without a version bump, the opposite of what most readers
  assume — is renamed `changed-upstream`. `modified` comes from the very
  installed-file check `kit update` uses to skip an item, now exported as
  `checkLocalEdits`, so a test can assert that status and update agree.

* **Update**: CAP-21 (kit installer) records `baikai-kit 0.3.0.0`, which closes
  IR-6 through IR-9. `kit install` without a name asks a chooser the tool
  supplies through `KitConfig.chooseItem`; the engine still ships no terminal
  UI. `kit list`, `kit status` and `kit update` accept `--json` and print one
  versioned document written by the new `Baikai.Kit.Json` encoders, added to
  `interface`; the evidence now names the golden documents and the stdout
  discipline tests. The Limits bullet about the surface lists the 0.3 breaks,
  replacing the one about the 2026-08 hardening pass, and notes that the JSON
  documents are the one part with an explicit compatibility rule.

## 2026-09-08

* **New**: CAP-23 (OpenAI Responses API backend), `baikai-openai 0.7.0.0`. This
  is a second OpenAI protocol, not a better version of CAP-14: `/v1/responses`
  returns reasoning items — a plaintext summary plus an encrypted blob — and
  accepts them back on the next request, so a tool round trip resumes the model's
  own reasoning instead of restarting it. Chat Completions cannot express that at
  all, which is why this is a new record rather than growth of CAP-14: a consumer
  pinned to 0.6.x cannot do the thing, not merely do it less well. The provider is
  stateless by choice — it never sets `store` and never relies on a server-side
  conversation ID — so the `Context` stays the single source of truth. It is
  `experimental`: first release, no compatibility cycle, and the replay-state
  encoding is the part most likely to move. Registration is deliberately
  explicit, because making it automatic would mean core deciding which OpenAI
  protocol a consumer's models use; the practical consequence is that a program
  calling GPT-6 Astra must add `Responses.register` on upgrade or dispatch fails.

* **New**: CAP-24 (inference speed preference and speed-aware pricing),
  `baikai 0.7.0.0`. `Options.speed` is one provider-neutral knob over what is
  really three coupled problems — a request field plus a beta header, a catalog
  question about which models offer fast inference, and a billing question
  because fast tokens cost more. The asymmetry is the design decision worth
  recording: a model whose catalog entry sets `supportsFastMode` gets the field
  and the header, and one that does not gets **neither**, plus a
  `FastModeDroppedUnsupportedModel` adjustment on its CAP-19 record. Failing the
  call would make `speed` unusable in any program that talks to more than one
  model; sending an unrecognised field to a model that does not support it is
  the kind of thing a provider accepts today and rejects later. Pricing follows
  the same honesty rule as CAP-7: a request is a preference, only the usage
  report says which speed ran, and an unreported speed leaves the cost an
  explicit estimate rather than a standard-rate number presented as fact.

* **Update**: CAP-3 (generated model catalog) records that a `compat` block now
  carries `supportsForcedToolChoice`, `supportsFastMode` and per-endpoint
  capability facts that survive a refresh, and that a model entry gained an
  optional `pricingPolicy` with whole-request context tiers and fast rates. Each
  is curated rather than inferred, consistent with the existing rule that
  `baikai-gen-models` refuses an entry that omits a fact it cannot recover. GPT-6
  Astra and Claude Fable 5.1 are added, and Astra's entry carries the
  `OpenAIResponses` dispatch override CAP-23 describes. `since` is unchanged: the
  catalog capability itself dates to 0.1.0.0.

* **Update**: CAP-7 (usage and cost accounting) records `Cost.basis` and
  `Usage.availability`, which make the *honesty* of a number inspectable — where
  a figure came from, why it might be wrong, and whether a provider reported zero
  or reported nothing. That distinction is exactly the mistake the record's
  existing "missing billing metadata is not proof of a free call" limit warns
  about, so it grows that limit rather than replacing it. `Model.pricingPolicy`
  is the one part that is not purely additive in effect: generated Astra pricing
  changes above 272000 input tokens, so a cost computed on 0.6.x for that model
  is wrong at the top of the context window rather than merely less detailed.
  `since` stays 0.1.0.0 — a consumer pinned there still gets usage and cost
  accounting, and that is who the field is for.

* **Update**: CAP-8 (categorised error model) records `refusalCategory`, which
  preserves an Anthropic refusal's own category alongside the shared
  `ContentFiltered` classification added in 0.6.0.0. Additive and optional: a
  consumer on 0.6.x loses granularity, not the classification, so `since` stays
  0.2.0.0.

* **Update**: CAP-10 (OpenTelemetry span export) records two new span attributes
  — `baikai.cost.basis` and `baikai.usage.availability` — and the fact that a
  *failed* span now carries token counts and a USD total, where it previously
  exported only latency and an error. The package's own Haskell API is still a
  single sink, unchanged since 0.1.0.0, which is why 0.4.0.1 is a patch. Noted as
  a limit: both new attributes are JSON strings, because OTel's attribute model
  has no nested type.

* **Update**: CAP-19 (verifiable model-call evidence) records the schema moving
  to 2.5 across this release train — 2.2 adding reasoning replay state and
  optional billing facts, 2.4 adding the thinking display setting and the
  `thinking_summary_unavailable` diagnosis, 2.5 adding `refusal_category`. None
  changed the digest inputs, so an older record still verifies under its own
  `schema_version`; the record now says so explicitly, since a verifier that
  assumes one rule set across versions is the failure mode this bundle exists to
  prevent.

* **Note**: no record's `since` moved. Two were added at 0.7.0.0 and five grew in
  place.

## 2026-08-27

* **Update**: CAP-13 (Anthropic Messages backend) and CAP-7 (usage and cost
  accounting) record what `claude 1.5` makes readable. `baikai-claude 0.6.0.0`
  moves its SDK bound to `^>=1.5` and adopts two response facts 1.4 did not
  expose: a thinking-token breakdown on `message_start` now fills
  `Usage.reasoningTokens`, which this provider hard-coded to `Nothing` for want
  of anything to read, and the final `message_delta` carries the prompt-side
  counts, so a call whose prompt grew mid-stream under a server-side tool is
  accounted for from the counts that ended it. Neither moves a total or a cost —
  reasoning tokens are an informational subset of the output tokens. The same
  bump added `Pause_Turn` to Anthropic's stop reasons, which
  `-Werror=incomplete-patterns` turned into a decision rather than a default: it
  maps to `Stop`, because `ErrorReason` would claim a failure where nothing
  failed and `Baikai.StopReason` has no constructor that says "resume me", so a
  caller cannot distinguish a paused turn from a finished one. CAP-13 carries
  that cost as a limit and
  `docs/adr/0018-a-provider-stop-reason-with-no-baikai-equivalent-maps-to-the-nearest-truthful-one.md`
  generalises the rule to every future provider stop reason.

* **Update**: CAP-5 (structured output) records that `ResponseFormat`'s schema
  fields moved onto a `JsonSchemaFormat` record inside the `JsonSchema`
  constructor, built with `jsonSchemaFormat`. As fields of a sum they were
  partial selectors that crashed on `JsonObject`; the JSON encoding is unchanged
  and pinned by a test.

* **Update**: CAP-8 (categorised error model) gains a tenth category,
  `ContentFiltered`. OpenAI's `finish_reason: "content_filter"` and Anthropic's
  `refusal` stop both landed in `OtherError`, so a caller wanting to branch on a
  filtered response had to match on the message text; both now carry their own
  category, and `isRetryable` is `False` for it because the content, not the
  transport, is the problem. `StopReason.Aborted` is gone in the same release:
  nothing produced it, and `responseError`, `eventsFor` and `runToolLoop` all
  treated it as success.

* **Update**: CAP-13 (Anthropic Messages backend), CAP-14 (OpenAI Chat
  Completions backend) and CAP-7 (usage and cost accounting) record the
  0.6 surface freeze. Each provider's streaming machinery — the `SseDriver`
  seam, the assembler, the event translator, and on the OpenAI side the chunk
  decoders, the reasoning-tag scanner and the usage mapping — moved from
  `Baikai.Provider.<P>.Api` to `Baikai.Provider.<P>.Internal.Stream`, which is
  exposed for the test suites and carries no stability guarantee; `Api` keeps
  exactly the three public entry points (`register`, the provider value and the
  live stream function). CAP-7's call-log example now starts from
  `callLogConfig`, because `CallLogConfig`'s constructor — like those of
  `ApiProvider`, `ModelCallEvidence`, `EvidenceRequest`, `Tool`,
  `EmbeddingModel`, `OtelSinkOptions` and the three `baikai-agent` records — is
  no longer exported: each is built from an exported base value and refined by
  record update, so a field added in a later release cannot break a call site,
  as `ApiProvider.describeThinking` did in 0.5.0.0.

* **Update**: CAP-9 (call tracing) and CAP-10 (OpenTelemetry span export) record
  the 2026-08 trace-sink hardening. A sink that *blocks* can no longer hold a
  call: `withTrace` waits at most one second for the worker, abandons it rather
  than killing it, reports the stall on stderr and fails the call under
  `EvidenceRequired`. `multiSink` runs each member on its own drain thread, so a
  member that throws or blocks cannot stop delivery to its siblings or skip their
  end-of-stream action — an OpenTelemetry span paired with an unwritable file
  sink used to be opened, never ended and never exported — and a failure names
  each failed member by zero-based index. The terminal event and its evidence
  record are committed as one unit against asynchronous exceptions. CAP-9 now
  states, where a reader meets it, that the synthetic abort terminal is delivered
  from a garbage-collection hook and is not guaranteed before process exit, with
  the drain-to-the-terminal pattern for callers who need the record
  (`docs/adr/0015-trace-cleanup-is-bounded-and-abort-cleanup-is-gc-eventual.md`).
  CAP-10 gains `OtelSinkOptions.parentContext`, which nests the call span under a
  span the caller supplies; it is fixed per sink because the fold runs on the
  trace worker thread, where the caller's thread-local context is invisible.

* **Update**: CAP-19 (model-call evidence) records one strength rule where there
  were three, and a provider-declared ceiling. An observed response id now
  counts as correlation, so a host naming its model and response id on every
  chunk but sending no header reaches `model_observed` rather than landing below
  a host that sent only a header. `ApiProvider` gains
  `strengthCeiling :: EvidenceStrength` and the pre-dispatch gate compares
  against it instead of a table keyed by the API tag, which had capped every
  caller-supplied transport at `requested_only`
  (`docs/adr/0003-the-adapter-owns-the-translation-description.md`, revised).

* **Update**: CAP-19 (model-call evidence) and CAP-10 (OpenTelemetry span export)
  record the 2026-08 evidence-truthfulness pass. Records are now
  `baikai.model-call-evidence/2.0`, because two digests cover different bytes:
  `response_commitment` no longer covers baikai's computed cost, which comes
  from the caller's catalog rather than the response, and
  `request_configuration` now summarises `output_config` and `response_format`
  as it already summarised `tools` — a structured-output JSON schema is
  author-written content wherever it appears. An evidence `endpoint` names the
  host the call actually went to rather than `null` when the model carried no
  base URL. On the span side, `gen_ai.response.model` is set only by the
  evidence branch: the terminal branch set it from the requested id and, because
  evidence is pushed first and `addAttributes` replaces a key, overwrote the
  value a provider really did report.

* **Update**: CAP-19 (model-call evidence) records two rules strict mode did not
  have. A caller's thinking level is now recorded on every evidence path — the
  consumer abort, an unregistered provider, a `complete` handler that threw, and
  each provider's `immediateError` — with the abort path asking the registered
  adapter's own describer and the rest spelling the new `not_translated` mode;
  all four used to record the request as `absent`, which
  `docs/adr/0002-requested-translated-observed-are-never-collapsed.md` forbids.
  And a strict call whose provider attaches no record now fails, rather than
  returning a silent success with zero `call_evidence` lines
  (`docs/adr/0014-strict-evidence-means-a-record-exists.md`). The `proves`
  sentences for `StrictEvidenceSpec` and `TraceSpec` are rewritten to what the
  suite actually pins, and the Limits list no longer says `onSinkFailure` awaits
  a replacement — it shipped in 0.5.0.0 — and states the two strict-mode failure
  rules instead.

* **Update**: CAP-21 (kit installer) records the 2026-08 hardening pass. The
  manifest is now checked physically as well as lexically: a source path that
  crosses a symbolic link, or whose canonical form lies outside the kit
  checkout, is refused at install, at the content hash and at status, which
  gains a `refused` state — `git` recreates committed symbolic links, and a kit
  is meant to be plain files. Every library function returns
  `Either KitError a` and only `runKit` exits, so a tool embedding the library
  is no longer terminated by a missing manifest or an offline first clone
  (`docs/adr/0013-library-code-never-calls-exitfailure.md`). Install fidelity is
  fixed in four places: an agent that lists several files installs all of them,
  a failure while renaming files into place restores what was there, temporary
  files carry unique names, and an unsupported manifest `version` is refused.
  `kit update` skips an item whose installed files were edited locally unless
  `--force` is given, using two new sidecar fields. The `interface` list gains
  the four modules the guide tells consumers to use, and Limits gains the honest
  residuals: the check-then-read window, `readSidecar`'s stderr warning, and the
  race between two concurrent installs of one item.

* **Update**: CAP-8 (categorised error model) records that a transport failure
  is classified by *where* it happened rather than what type it is, and that the
  rule is core's — `Baikai.Provider.Transport.Classify`, shared by both HTTP
  providers and available to a third-party one. The Limits list gains three
  entries and loses one: a mid-body reset, a mid-chunk close and a TLS
  termination are `TransientError` while a failed handshake is not; HTTP 413 is
  `ContextOverflow` from the status alone; and an HTTP-date `Retry-After` is now
  converted against the response's `Date` header rather than ignored. Three test
  files are added as evidence — `baikai/test/TransportClassifySpec.hs` and both
  `MidStreamSpec.hs` — and the two provider `ErrorClassSpec` `proves` sentences
  no longer describe a `servant-client` entry point neither package has on the
  chat path.
  `docs/adr/0011-core-owns-transport-failure-classification.md` records why the
  table moved to core and why the phase, not the type, is the key.

* **Update**: CAP-13 (Anthropic Messages backend) no longer says transport
  classification comes from a `servant-client` `ClientError`. It comes from a
  baikai-owned `http-client` SSE transport: a non-2xx from status, `Retry-After`
  and body, and a mid-stream failure from the shared core classifier.

* **Update**: CAP-2 (typed incremental streaming) records what stopping early
  does to the connection, which was previously stated as one guarantee and is
  really three. Abandoning a stream stops the socket read within a bounded
  number of further frames — the hand-off between the provider's worker and the
  consumer is now a bounded queue rather than an unbounded channel — and
  releases the connection at the next major garbage collection; cancelling the
  draining thread, or draining to the terminal, releases it immediately.
  `baikai-claude/test/LifecycleSpec.hs` is added as evidence: it proves each
  strength separately, including the no-GC case.
  `docs/adr/0010-a-stream-consumer-that-stops-owns-cancelling-the-producer.md`
  records why they differ and why a liveness flag or a stall deadline cannot
  replace them.

* **Update**: CAP-4 (typed tool calling) records that a tool call cut off by the
  output cap is never dispatched. `ToolCall.arguments` keeps the raw text as a
  JSON string rather than being replaced by an empty object, `isCutOffToolCall`
  names that state, `runToolLoop` stops with the response intact, and
  `appendToolResult` appends an `isError` result. The three layers that close a
  tool call — both provider assemblers and the stream reassembler — now share one
  rule, `Baikai.Content.toolArgumentsFromText`.

* **Update**: CAP-17 (unattended coding-agent runs) and CAP-18 (the `baikai
  agent` command) now describe the timeout as an escalation — interrupt, then
  terminate, then kill, each stage bounded by a grace period and ended early
  once the leader is reaped and no group member remains — and record that the
  output drained before the kill travels back with the failure rather than being
  discarded. Both gain `baikai-agent/test/BinaryTests.hs` as evidence: the first
  cases in this repository that spawn the __built__ executable, which is the
  only way to prove what runtime it ships with. Behind them,
  `docs/adr/0006-a-process-spawning-executable-ships-on-the-threaded-runtime.md`
  records why a suite's own `ghc-options` are never evidence about a binary.

* **Update**: CAP-16 (interactive launches) records that the refusal now also
  covers an approval policy the installed `codex` generation rejects.
  `codex --help` at 0.149.1 accepts only `on-request` and `never` for
  `--ask-for-approval`; the older `untrusted` and `on-failure` spellings made the
  CLI exit with a usage error, which reached a caller as a session that ran and
  failed rather than as a refusal.

* **Update**: CAP-22 (agent asset layouts) records that a Codex custom agent's
  instructions body is now rendered as a TOML *literal* multi-line string, so a
  backslash in the body is a backslash. Rendered as a basic string, a body
  containing `\d+` made Codex refuse to load the file with an unknown-escape
  error; `tomllib` rejects the old output the same way. A body a literal string
  cannot hold falls back to a fully escaped basic string.

* **Update**: CAP-6 (text embeddings) records that `EmbeddingModel.apiKey` is now
  `Maybe ApiKeySource`, resolved through the same per-host table as chat calls,
  and that an unknown host refuses rather than sending `OPENAI_API_KEY` to
  whichever host the base URL named. The client also shares the process-global
  connection cache with the chat providers instead of allocating a TLS manager
  per call. The key-resolution and cache-sharing cases in
  `baikai/test/EmbeddingSpec.hs` are added to the record's evidence, which
  narrows — though does not close — the gap the 2026-08-10 entry recorded.

* **Update**: CAP-2 (OpenAI Chat Completions backend) and CAP-3 (Anthropic
  Messages backend) record three transport changes. The base URL is the API
  root, without the version segment: baikai appends the endpoint path itself and
  removes one trailing `/v1` rather than doubling it, and the shapes it will not
  send to — no scheme, a foreign scheme, credentials in the URL, a query string,
  a fragment, or a full endpoint path — are refused as an `InvalidRequest`
  before any key is read from the environment. A redirect is never followed: a
  3xx is the terminal error, because following one would re-send the credential
  to whatever host the `Location` names. And the `ClientEnv` cache is now one
  process-global cache in `Baikai.Http`, shared by both backends and the
  embeddings client and keyed per normalised base URL.

* **Change**: every `## Shape` block is now compiled. `baikai-smoke` gained a
  second test-suite, `doc-shapes`, whose twenty `Shape.CapN` modules hold each
  record's fenced `haskell` block between `-- BEGIN CAP-N` / `-- END CAP-N`
  markers, and whose checker compares the two and fails naming the record, the
  module and the first differing line. The review found twelve blocks that did
  not compile; all twelve were rewritten against the current exports — CAP-4's
  `#tools` on `Context` and `runToolLoop`'s budget-first argument order, CAP-9's
  and CAP-19's missing `Baikai.Trace` / `Baikai.Trace.Sink` imports and
  `fileSink`'s `IO`, CAP-12's usage under `#message`, CAP-13's unexported
  `registerWith`, CAP-14's `mkModel` and host-root base URL, CAP-16's and
  CAP-17's refusal branches (neither `AgentRenderError` nor `AgentRunFailure` has
  an `Exception` instance), CAP-20's `Eff es Response`, CAP-22's
  `InteractiveProjectScope`, and CAP-18's KDL, which the same suite resolves
  through `Baikai.Agent.Config` because configuration is data. CAP-3's Shape is a
  `console` transcript and is skipped. Every block was then regenerated from its
  formatted module, so no record shows Haskell the repository's formatter would
  rewrite. The convention is stated in `index.md` under "Shape blocks".

* **Update**: CAP-17 (unattended coding-agent runs) records that the shipped
  `baikai` executable links the threaded runtime — without it a job's `timeout`
  never fired and a chatty agent could deadlock the run on a full pipe — and that
  the command writes UTF-8 bytes rather than encoding through the locale. CAP-17
  and CAP-18 both move to `baikai-agent 0.2.0.0`.

* **Update**: CAP-2 (typed incremental streaming) records that `EventStart` is
  first without exception: both HTTP providers pre-seed the skeleton before their
  first wire read, so a 401, a rate limit, an in-band error frame and an EOF
  before the first frame each produce `EventStart` then `EventError`.

* **Update**: CAP-3 (generated model catalog) no longer says DeepSeek,
  OpenRouter and Together have JSON but no generated bindings. Every file under
  `baikai/data/models/` is generated; the curation is which models each file
  carries. Its prose also named `Models.claude_sonnet_5`, which is
  `Models.anthropic_claude_sonnet_5`.

* **Update**: CAP-12 (prompt-cache retention) and CAP-14 (OpenAI Chat
  Completions backend) drop the OpenAI Responses 24-hour bucket, which no code
  emits. The OpenAI-compatible provider marks a request only where the host's
  compat record sets `cacheControlFormat` — OpenRouter in the shipped table —
  and `api.openai.com` gets no marker, because Chat Completions caches
  automatically and offers no retention control.

* **Update**: CAP-15 (subscription CLI backends) corrects the `--version` probe
  bound from two seconds to five, which is what `versionProbeMicros` has always
  been. CAP-4 (typed tool calling) adds `Baikai.Context` and
  `Baikai.Provider.Registry` to its `interface` list, without which the Shape
  block names modules the record does not declare. CAP-19 (model-call evidence)
  names `assertEvidencePrecedesTerminal` as the ordering assertion its evidence
  line claimed, and records that the surface freeze reviewed `ErrorCategory` and
  added no evidence case.

## 2026-08-10

* **Add**: Adopt the shared OKF capability profile (okf-profiles
  `coordination/capabilities`, pinned at v0.9.0) and author the initial baikai
  capability catalog: 22 capabilities (CAP-1 … CAP-22) derived from the eight
  packages in `cabal.project`, their exposed modules, the offline test suites,
  the `baikai-smoke` live cases, the ten user guides, and the release history in
  `CHANGELOG.md` and the git tags.

* **Note**: `since` names the version of the **first package listed** in each
  record, because the eight packages version independently and the profile's
  `since` is a single scalar. The convention is stated in `index.md`.

* **Note**: `stability` is mixed rather than uniform. Eighteen records are
  `stable` under the profile's definition — baikai carries every breaking change
  on a PVP-major bump, which the changelog documents release by release. Four are
  `experimental` because their surface sits outside that promise: CAP-17 and
  CAP-18 (`baikai-agent` at 0.1.0.0), CAP-21 (`baikai-kit` at 0.1.0.x), and
  CAP-19, which rests substantially on `Baikai.Provider.Cli.Internal`. `index.md`
  spells out that `stable` here means "breaks come with a major bump", not
  "settled".

* **Note**: gaps the evidence requirement exposed, recorded in the records that
  own them —
  * **CAP-6 (text embeddings)** is the weakest record in the catalog: one
    hermetic request-mapping test, a live test gated behind
    `BAIKAI_EMBEDDING_LIVE=1` that no default run executes, no smoke case, and no
    user guide. `Baikai.Embedding` also sits outside the registry entirely, so
    tracing, cost accounting, and evidence do not cover it.
  * **`fully_observed` is unreachable on every shipped transport** (CAP-19). No
    Anthropic or OpenAI-compatible host echoes the reasoning configuration it
    applied, so the top of the evidence strength scale is currently aspirational
    rather than achievable.
  * **Live behaviour is under-proven by construction.** Everything requiring a
    real provider is in `baikai-smoke`, which skips without credentials. A
    default `cabal test all` proves mappings and mechanics, not round trips.
  * **`baikai-kit 0.1.0.0` was never released** — confirmed against Hackage,
    which lists exactly `0.1.0.1` … `0.1.0.4` for the package; no git tag exists
    either, and the version was bumped to `0.1.0.1` during the first release
    sweep that included it. CAP-21 records `0.1.0.1` as the earliest depend-able
    version and explains why. Every other record's `since` was checked against
    the same registry listing.

* **Note**: two repository-hygiene gaps found while inventorying, since fixed in
  `mori.dhall`: it listed five of the eight packages in `cabal.project`
  (`baikai-trace-otel`, `baikai-kit`, and `baikai-agent` were absent) and nine of
  the eleven files in `docs/user/` (`model-call-evidence.md` and
  `unattended-agent-runs.md` were absent). The capability records cited the real
  paths throughout, so no record changed.
