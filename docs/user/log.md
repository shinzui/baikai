# Bundle Update Log

## 2026-12-27
* **Release**: Updated the 0.12 upgrade path in Getting Started and the version requirements for CLI policy, asynchronous tools, persistent reasoning, Codex rules and MCP.
* **Update**: [CLI Providers](cli-providers.md) and [Unattended Agent Runs](unattended-agent-runs.md) explain per-call permissions, native review, refusal evidence and migration checks.

## 2026-12-26
* **Update**: [Models & Providers](models-and-providers.md) covers Claude Opus 5.6 and Sonnet 5.6, `schema_enforcement_failed` errors, the refusal of `JsonObject` on Claude Messages, and long-context rates for GPT-5.5 and GPT-5.4. [Tools](tools.md) lists the new models for asynchronous tool results.

## 2026-12-19
* **Update**: [Models & Providers](models-and-providers.md): `anthropic_claude_sonnet_4_5` is removed from the catalog, since Anthropic retired the model on 2026-11-30; the sampling passage names the generations that accepted sampling under `2023-06-01`.

## 2026-12-01

* **Release**: [MCP Client](mcp-client.md) now names `baikai-mcp` 0.1.0.1, which builds with crypton 1.0 and 1.1.

## 2026-11-30

* **Release**: [MCP Client](mcp-client.md) now describes the published `baikai-mcp` 0.1.0.0 package.

* **Update**: Add [MCP Client](mcp-client.md), covering connection profiles, the request hook and delivery states, tools, resources, prompts, static and OAuth credentials, and the security and redaction guarantees of the unreleased `baikai-mcp` package.

## 2026-11-23

* **Release**: [CLI Providers](cli-providers.md) and
  [Unattended Agent Runs](unattended-agent-runs.md) identify the first releases
  with reviewed Codex hooks. [Models & Providers](models-and-providers.md)
  identifies the releases for the new model bindings and Responses replay.

## 2026-11-14

* **Release**: CLI Providers: prepared core 0.10.1.1 and adapter 0.7.3.1 guidance now describes published packages and documentation.

* **Update**: CLI Providers: prepare correcting core 0.10.1.1 and adapter 0.7.3.1 version guidance; publication awaits release confirmation.

## 2026-11-13
* **Update**: CLI Providers: explain final completed-message selection, excluded commentary and incomplete items, faithful malformed/empty answers, and independent observations.

## 2026-10-25

* **Release**: [Models & Providers](models-and-providers.md) names core
  0.10.0.0 and provider 0.7.3.0 for explicit reasoning off and corrects the
  older Sol/Luna paragraph that said no off value existed.
  [Prompt Caching](prompt-caching.md) names the same versions for shared-prefix
  markers and native endpoint policies.

* **Release**: TypeSafe Judgments now installs `baikai-typesafe 0.1.0.0` with
  `baikai 0.9.0.0` from Hackage; Getting Started lists the new provider.

* **Update**: Add [TypeSafe Judgments](typesafe-judgments.md), documenting the closed-set schema, refusal policy, evidence, transport and consumer migration.

## 2026-10-10
* **Release**: [CLI Providers](cli-providers.md) names the fixed core and batch
  adapter versions and their cancellation contract. [Models & Providers](models-and-providers.md)
  clarifies that Sonnet 4.5 removal remains future work after core 0.8.0.0.

## 2026-10-02
* **Update**: Kit Packages documents item visibility, shared Claude links,
  guarded Codex config entries, the required Codex launcher session arguments,
  explicit custom-agent acceptance, ownership and legacy migration, visibility
  status/JSON/sidecars, repair with local edits, and isolated smoke checks.

## 2026-09-30
* **Update**: CLI Providers adds a Structured output section: a `JsonSchema`
  reaches `claude -p` as `--json-schema` and `codex exec` as
  `--output-schema <temporary file>`, where the response text comes from, the
  `InvalidRequest` error for a CLI too old for the flag, what is not forwarded,
  and how to ask `declaredStructuredOutput`. Limitations item 3 lists
  `responseFormat` among the honoured fields.

* **Update**: Models & Providers adds GPT-6.1 Sol and Claude Sonnet 5.5 with
  their live acceptance result, and Model-Call Evidence and Models & Providers
  describe adaptive `ThinkingHigh` sending an explicit `high` effort, retiring
  the Opus 5.5 medium-effort caveat.

## 2026-09-23
* **Update**: Kit Packages builds `KitConfig` with `kitConfig`, documents the
  `projectRoot` field, and adds a Project Scope section: how the root is located
  (`projectRootByMarkers`, `findProjectRoot`, or the current directory by
  default), and that install, status, update, uninstall and session discovery
  all use it.

* **Update**: Kit Packages documents `kit status` conditions: they compose,
  `dirty` is renamed `changed-upstream`, `modified` and `edits-unknown` report
  local edits, and the two checks (upstream and local-edit) are described with
  the command that acts on each.

* **Update**: Kit Packages documents `kit install` without a name: the
  `chooseItem` field, what the chooser receives and returns, the cancel and
  missing-chooser behaviour, and that `kitCommandParser` now takes the
  configuration so its help names `.<tool>/agents`.

* **Update**: Kit Packages adds Machine-Readable Output: `--json` on `kit list`,
  `kit status`, and `kit update`, the three document shapes and every key, the
  `formatVersion` rule, the stdout contract (one document on success, nothing on
  failure, warnings on stderr), and the `Baikai.Kit.Json` encoders.

## 2026-09-08
* **Update**: Getting Started's package table lists `baikai-openai`'s native
  Responses API provider alongside Chat Completions and `codex exec`, and says
  the three are registered separately. The provider itself, its `Api` tag, the
  reasoning-continuation round trip and the `Options.speed` control were already
  documented in Models & Providers and Tools during development; this closes the
  one summary line that still described the package as Chat Completions only.

## 2026-08-28
* **Migration**: Adopt the shared user-documentation profile and assign stable document handles.
