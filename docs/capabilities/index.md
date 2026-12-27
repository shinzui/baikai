---
okf_version: "0.2"
---

# baikai capabilities

What the **baikai** family provides to a consumer today: what a Haskell project
can depend on, adopt, and verify against evidence it can open. Each record is one
capability — one thing a consumer adopts *and* verifies independently — backed by
at least one artifact (a test, a worked example, a module, or a guide) that a
reader can open. There is no roadmap here: a capability that does not yet exist
is an improvement request, not a record.

baikai is a unified Haskell interface for working with multiple AI providers. It
ships as nine packages that version independently, so `since` below names **the
version of the first package listed in that record** — the one whose release
gates availability. Comparing `since` across records is only meaningful within a
package; the package column says which one.

## Reading `stability`

Most records are `stable`, which here means exactly what the profile defines:
**breaking changes arrive with a PVP-major bump.** It does not mean the surface
is settled. baikai is pre-1.0 and every release train since 0.1 has carried
breaking changes to the core — they are enumerated in `CHANGELOG.md` and each one
took a major bump. A consumer should expect to read the changelog on every
upgrade and should pin accordingly.

For experimental records, check the package release notes before upgrading.
These include the unattended runner, kit installer, model-call evidence,
Responses and policy reporting.

## What baikai provides

| Capability | Handle | Package | Since | Provides |
|---|---|---|---|---|
| [Provider-neutral model calls with registry dispatch](unified-provider-calls.md) | CAP-1 | `baikai` | 0.1.0.0 | One blocking call routed by the `Model`'s `Api` tag |
| [Typed incremental streaming](typed-streaming.md) | CAP-2 | `baikai` | 0.1.0.0 | The `AssistantMessageEvent` algebra with exactly one terminal |
| [Generated model catalog and its refresh pipeline](generated-model-catalog.md) | CAP-3 | `baikai` | 0.1.0.0 | A ready-made `Model` per shipped model, regenerable and pinned |
| [Typed tool calling and the two-turn round trip](tool-calling.md) | CAP-4 | `baikai` | 0.1.0.0 | Verbatim JSON Schema tools, `ToolChoice`, and `runToolLoop` |
| [Provider-neutral structured output](structured-output.md) | CAP-5 | `baikai` | 0.1.1.0 | One `ResponseFormat` onto both vendors' schema primitives |
| [Text embeddings over an OpenAI-compatible endpoint](text-embeddings.md) | CAP-6 | `baikai` | 0.1.1.0 | A small policy-free `/v1/embeddings` client |
| [Usage and cost accounting with an opt-in JSONL call log](usage-and-cost-accounting.md) | CAP-7 | `baikai` | 0.1.0.0 | Disjoint token classes, computed cost, off-path disk logging |
| [Categorised error model with retry classification](categorised-error-model.md) | CAP-8 | `baikai` | 0.2.0.0 | Nine categories, status, `Retry-After`, `isRetryable` |
| [Call tracing through a pluggable TraceSink](call-tracing.md) | CAP-9 | `baikai` | 0.1.0.0 | A composable streamly-fold sink over the call lifecycle |
| [OpenTelemetry span export](opentelemetry-span-export.md) | CAP-10 | `baikai-trace-otel` | 0.1.0.0 | One OTel span per call with GenAI semantic-convention attributes |
| [Cross-provider reasoning-effort control](reasoning-effort-control.md) | CAP-11 | `baikai` | 0.1.0.0 | One canonical level translated per transport, clamps recorded |
| [Prompt-cache retention control and cache accounting](prompt-cache-retention.md) | CAP-12 | `baikai` | 0.1.0.0 | A retention preference with host-aware downgrade and cache token split |
| [Anthropic Messages API backend](anthropic-messages-backend.md) | CAP-13 | `baikai-claude` | 0.1.0.0 | The Anthropic Messages provider over SSE |
| [OpenAI Chat Completions backend, including any OpenAI-compatible host](openai-chat-completions-backend.md) | CAP-14 | `baikai-openai` | 0.1.0.0 | One handler for OpenAI and every compatible host, quirks auto-detected |
| [Subscription-backed batch CLI backends](subscription-cli-backends.md) | CAP-15 | `baikai-claude`, `baikai-openai` | 0.1.0.0 | `claude -p` and `codex exec` as subprocess providers |
| [Interactive agent-session launches](interactive-launches.md) | CAP-16 | `baikai` | 0.1.0.0 | Real Claude Code / Codex sessions, inexpressible safety refused |
| [Unattended coding-agent runs](unattended-agent-runs.md) | CAP-17 | `baikai-agent` | 0.1.0.0 | No terminal, no human: capability profile, ceiling, process runner |
| [The `baikai agent` command and layered KDL job configuration](baikai-agent-command.md) | CAP-18 | `baikai-agent` | 0.1.0.0 | One stable command; provider and policy live in KDL, not the script |
| [Verifiable model-call evidence](model-call-evidence.md) | CAP-19 | `baikai` | 0.5.0.0 | What actually crossed the boundary, with two digests and honest strength |
| [effectful binding for the transport](effectful-binding.md) | CAP-20 | `baikai-effectful` | 0.1.0.0 | A dynamic `Baikai` effect for blocking and streaming calls with swappable interpreters |
| [Kit installer for agent skills and subagents](kit-installer.md) | CAP-21 | `baikai-kit` | 0.1.0.1 | The shared `kit` command lifecycle for git-hosted agent assets |
| [Provider-native agent-asset layouts](agent-asset-layouts.md) | CAP-22 | `baikai` | 0.1.0.0 | Pure path rules for where each tool discovers skills and agents |
| [OpenAI Responses API backend](openai-responses-backend.md) | CAP-23 | `baikai-openai` | 0.7.0.0 | The native Responses protocol, registered explicitly, with stateless reasoning replay |
| [Inference speed preference and speed-aware pricing](inference-speed-control.md) | CAP-24 | `baikai` | 0.7.0.0 | One `Options.speed`, catalog-gated fast mode, cost priced at the observed speed |
| [Batch cancellation with owned subprocess cleanup](batch-cli-cancellation.md) | CAP-25 | `baikai-claude`, `baikai-openai`, `baikai` | 0.7.1.1 | Owned POSIX groups stop, readers join, and direct children are reaped before cancellation propagates |
| [Context-tiered cache-write duration pricing](tiered-cache-write-pricing.md) | CAP-26 | `baikai` | 0.8.0.0 | A crossed input tier supplies its own long cache-write rate |
| [TypeSafe judgments with answer evidence](typesafe-judgments.md) | CAP-27 | `baikai-typesafe`, `baikai` | 0.1.0.0 | Closed-set state/schema calls with preserved probabilities and confidence |
| [Structured answer content and persistence](structured-answer-content.md) | CAP-28 | `baikai` | 0.9.0.0 | Preserve structured input and answer values, probabilities and confidence through atomic streams, response codecs, traces and call logs. |
| [Provider-neutral closed-set judgments](neutral-judgments.md) | CAP-29 | `baikai` | 0.9.0.0 | Compile closed-set schemas, order questions, refuse unsupported generation controls and validate provider-neutral judgment answers. |
| [Structured answer export through OpenTelemetry](structured-answer-span-export.md) | CAP-30 | `baikai-trace-otel`, `baikai` | 0.4.1.0 | Export structured answer values and probability evidence as canonical JSON on successful and failed provider spans. |
| [Explicit reasoning off with truthful fallback evidence](explicit-reasoning-off.md) | CAP-31 | `baikai`, `baikai-claude`, `baikai-openai` | 0.10.0.0 | Request off distinctly from provider defaults, with catalog-gated translation and strict refusal of substitutions. |
| [Traced effectful collection with abort acknowledgement](traced-effectful-collection.md) | CAP-32 | `baikai-effectful`, `baikai` | 0.5.0.0 | Collect with a sink and confirm bounded abort delivery before handling cancellation. |
| [Persisted Responses output-item replay](responses-output-item-replay.md) | CAP-33 | `baikai-openai`, `baikai` | 0.7.4.0 | Preserve complete assistant and function-call items across stateless tool turns. |
| [Codex batch completion with reviewed hooks](reviewed-codex-batch-hooks.md) | CAP-34 | `baikai-openai` | 0.7.4.0 | Check the effective hook inventory and return native pre-tool denials with the result. |
| [Reviewed Codex hooks for unattended jobs](reviewed-codex-agent-hooks.md) | CAP-35 | `baikai-agent`, `baikai-openai` | 0.3.0.0 | Review a native hooks file and collect reported denials from a named Codex job. |
| [Tool refusals and completion evidence](tool-refusal-reports.md) | CAP-36 | `baikai`, `baikai-claude`, `baikai-openai`, `baikai-agent` | 0.12.0.0 | Distinguish reported refusals from a successful answer and keep partial observations through failure. |
| [Asynchronous Claude tool results](asynchronous-tool-results.md) | CAP-37 | `baikai`, `baikai-claude` | 0.12.0.0 | Return a running result, deliver its final result later and handle waits in a bounded loop. |
| [Persistent reasoning on Responses](persistent-reasoning.md) | CAP-38 | `baikai-openai`, `baikai` | 0.8.0.0 | Request persistent reasoning with a hosted clock and carry the original deadline through tool calls. |
| [Opt-in Codex command rules for skills](kit-codex-rules.md) | CAP-39 | `baikai-kit` | 0.5.0.0 | Activate a bundled Codex rules file explicitly and track it across updates and removal. |

## Deliberately excluded

These surfaces exist in the repository but are **not** capability records, with
the reason under the three rules (evidence; provision-not-composition; one
independently-adopted-and-verified thing):

- **`baikai-smoke`** — the live smoke suite is internal, unpublished, and
  consumed here as *evidence* for other capabilities rather than as something a
  consumer adopts. The README describes it as useful worked examples, which is
  how the records cite it.
- **`Baikai.Prelude`** — a convenience re-export of `lens` + `generic-lens`,
  explicitly documented as outside the PVP stability contract. It is an ergonomic
  shortcut inside CAP-1, not a capability.
- **`.Internal` modules** (`Baikai.Provider.Cli.Internal`,
  `Baikai.Provider.*.Internal.*`) — exposed for provider tests and debugging with
  no compatibility guarantee. They are cited as evidence and named in limits, but
  a consumer does not adopt them.
- **`baikai-fetch-models` / `baikai-gen-models`** — not separate records. They are
  the refresh pipeline *of* CAP-3 and nobody adopts them without the catalog.
- **Composition claims** — anything true only when baikai cooperates with a
  separate repository (`mori://shinzui/seihou`'s launch integration, for
  instance) belongs to the consuming repository as a use-case feature, not here
  (rule 2).

## Evidence discipline

`evidence[].resource` paths are repository-wide and are not checked by `okf`;
every path in this bundle was confirmed to exist at authoring time. The strongest
evidence is the offline test surface, which is substantial: request shaping,
event reassembly, error classification, policy algebra, and argument-vector
rendering are all proven without contacting a provider or spawning a coding
agent.

Two honest weaknesses run through the catalog and are repeated in the records
that own them:

- **Live behaviour is under-proven by construction.** Everything that requires a
  real provider lives in `baikai-smoke`, which skips when API keys are absent, or
  in gated cases like `EmbeddingSpec`'s `BAIKAI_EMBEDDING_LIVE`. A default
  `cabal test all` proves the mappings, not the round trips.
- **CAP-6 (text embeddings) is the weakest record here.** One hermetic
  request-mapping test, a live test that does not run by default, no smoke case,
  and no user guide — the module header is its documentation. The record says so.


## Shape blocks

A record's `## Shape` block is the shortest thing a consumer copies to adopt the
capability: the call, not a program. It refers to free names — `model`, `ctx`,
`opts`, `registry`, a tool dispatcher — without defining them, because a reader
who has the capability already has those, and fixture noise would bury the one
line that matters.

A block is either a sequence of top-level declarations or the body of an `IO`
`do` block. It may begin with a preamble of `import` lines followed by one blank
line; those are the imports a reader actually needs. `&`, `.~` and `^.`
(`Control.Lens`), the `#field` labels (`Data.Generics.Labels ()`) and
`Data.Vector qualified as V` are assumed in scope, as in the README's quick
taste, and are not repeated in every record.

Every `haskell` Shape is compiled by `cabal test baikai-smoke:test:doc-shapes`,
which also fails when a record and its `baikai-smoke/doc-shapes/Shape/CapN.hs`
twin diverge — edit both together. The suite compares the block with the region
between `-- BEGIN CAP-N` and `-- END CAP-N` in that module, stripping a uniform
two-space indent, and requires each preamble import to appear verbatim in the
module, which may import more. Blocks are compiled, never executed: every
fixture in `Shape/Fixtures.hs` is an `error` thunk that says so. CAP-18's Shape
is `kdl` rather than Haskell, so the suite resolves it through
`Baikai.Agent.Config` instead — configuration is data, and resolving it is the
honest equivalent of compiling it.
