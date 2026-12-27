# baikai

> A unified Haskell interface for working with multiple AI providers.

baikai lets you write one set of calls — `completeRequest` and
`streamRequest` — and dispatch them against Anthropic Claude, OpenAI,
any OpenAI-compatible host (DeepSeek, OpenRouter, Together, …), or the
local `claude -p` / `codex exec` CLIs. Which backend runs is decided by
the `Model` value you pass, not by a different code path. Requests,
streamed events, token usage, and cost accounting flow through the same
provider-neutral types regardless of who is on the other side.

## Name

**baikai** is the romanization of the Japanese word **媒介** (*baikai*),
meaning *mediation*, *medium*, or *intermediary* — the thing that carries
something between two parties. The library sits between application code
and a variety of AI providers, so the name describes the role: a single
medium through which requests, responses, traces, and cost accounting
flow regardless of which provider is on the other side.

## Highlights

- **One dispatch surface, many backends.** `completeRequest` (blocking)
  and `streamRequest` (incremental) route by the model's `Api` tag
  through a process-global provider registry.
- **Models as data.** A `Model` record carries everything needed to
  dispatch: API tag, base URL, per-million-token costs, context window,
  output cap, and compatibility quirks. A generated catalog ships a
  ready-made value for every shipped model, and you can hand-roll one
  for any host the catalog doesn't cover.
- **Typed streaming event protocol.** Streams of `AssistantMessageEvent`
  (`EventStart`, `TextStart/Delta/End`, tool-call events, `EventDone` /
  `EventError`) built on [`streamly`](https://hackage.haskell.org/package/streamly),
  always terminated by exactly one done-or-error event.
- **Typed content blocks & tools.** Structured user/assistant content
  (text, images), tool definitions, and the two-turn tool round-trip on
  the API providers.
- **Provider-neutral call-time options.** One `Options` record carries
  structured output (`responseFormat`: JSON-object mode or a named JSON
  schema), reasoning effort (`thinking`), and prompt-cache retention
  (`cacheRetention`), and each transport maps them onto its vendor's own
  primitive — Anthropic's `output_config` and `cache_control`, OpenAI's
  `response_format` and `reasoning_effort`. A host that cannot honour
  long cache retention is downgraded to short rather than rejected, and
  a reasoning level a backend cannot express — clamped, collapsed, or
  dropped because its budget will not fit — is surfaced as a
  `ThinkingTranslation` rather than silently lost.
- **Usage & cost accounting.** Every successful call returns a `Usage`
  with disjoint input / output / cache-read / cache-write / reasoning
  token counts and a `Cost` computed from the model's rates. `Usage` and
  `Cost` are monoids, so per-call values roll up to a session without a
  hand-written fold, and `Baikai.Cost.Log` adds an opt-in JSONL sink
  whose worker thread drains to disk, so logging never pads the latency
  of the call it records.
- **Categorised errors.** A failure arrives as an error-shaped
  `Response` or a terminal `EventError` carrying an `ErrorCategory`
  (`AuthError`, `RateLimited`, `ContextOverflow`, `ContentFiltered`,
  `ProviderUnavailable`, …). `isRetryable` decides from the category, so
  nobody has to match on message text.
- **Subscription-backed CLI providers.** Drive `claude -p` and
  `codex exec` as subprocesses through the same surface — useful when you
  pay a flat-rate Claude Max / ChatGPT subscription instead of per token.
- **Interactive launches & agent assets.** Provider-neutral helpers for
  opening a real Claude Code / Codex terminal session with explicit
  model and reasoning-effort controls, and pure layout/path helpers for
  provider-native skills and custom agents.
- **Unattended agent runs from a shell script.** The `baikai` executable
  gives a script one stable command —
  `printf '%s' "$prompt" | baikai agent run <job> --prompt-stdin` — and
  the choice of Claude Code or Codex lives in a configuration file rather
  than in the script. `agent show` prints the effective configuration,
  the file and line every value came from, and the exact argument vector
  that would be spawned, without starting anything. The agent's own exit
  code propagates so `set -e` scripts behave.
- **Unattended agent-run vocabulary.** `Baikai.Agent` describes a
  coding-agent run with no terminal and no human: a working directory it
  is authorized to modify, a provider-neutral capability profile, and a
  pure operator ceiling that refuses an over-broad request instead of
  quietly weakening it. A policy a provider cannot express is refused
  before process creation rather than quietly becoming a weaker policy.
- **Repository-owned agent jobs.** `Baikai.Agent.Config` resolves a named
  job from layered KDL configuration — built-in defaults, the operator
  file, the repository file, the environment, then command-line
  overrides — and reports the file, line, and column every value came
  from. The safety ceiling is read from the operator's own file and from
  nowhere else, so an untrusted checkout cannot raise it.
- **Pluggable observability.** A `TraceSink` interface with an optional
  OpenTelemetry adapter that emits one span per provider call.
- **Verifiable model-call evidence.** Opt a call in and get one record
  of what actually crossed the boundary: the model the provider said it
  ran, the correlation identifier, what the reasoning request became on
  the wire, and two canonical digests — with an honest strength that a
  2xx or a zero exit status never raises on its own. Experimental.
- **Text embeddings.** `Baikai.Embedding` is a small policy-free client
  for the OpenAI-shaped `/v1/embeddings` endpoint that resolves its key
  through the same per-host table as chat calls and shares their
  connection cache.
- **Custom providers.** Register your own handler under a `Custom` tag
  for any API baikai doesn't ship.

### Caller policy and tool reports (unreleased)

For one [unattended run](docs/user/unattended-agent-runs.md#pass-a-claude-settings-file-for-one-run)
use `--claude-settings FILE` with operator permission or `--codex-hooks FILE`
after native review. [Batch providers](docs/user/cli-providers.md#invocation-policy-and-tool-reports)
accept the same typed inputs. Check `toolReport` even on success. An answer
can coexist with a denied write. Protect reported commands and paths as
sensitive data. The caller owns acceptance, retries and receipts.

### Codex hook evidence

Codex app-server clients can use the source version of
`Baikai.Provider.OpenAI.HookEvidence` in `baikai-openai`. Before a turn, pass the
thread's `hooks/list` result and each reviewed handler's key and hash to
`requireReviewedPreToolUseHook`. During the turn, `parsePreToolUseCompletion`
distinguishes a blocked hook from an ordinary command failure. Run
`python3 scripts/probe-codex-hook-policy.py` to exercise the installed server with
a local model fixture.
[Integration evidence and limits](docs/improvement-requests/carry-caller-supplied-tool-policy-and-refusal-evidence-on-unattended-runs.md#codex-app-server-integration)

## Upgrading from Baikai 0.11

The [Seihou upgrade blueprint](blueprints/baikai-upgrade/README.md) helps
existing projects migrate to the planned 0.12 core API. Preview the changes
to command builders, record construction and tool policy before running
the migration. The core version selects the migration. Adapter packages
keep their own versions.

## Packages

This is a multi-package project. Depend on `baikai` plus whichever vendor
packages you need. A vendor package adds nothing to the core vocabulary —
the types you call with come from `baikai` — and exports its own provider
values, configuration records and launchers, plus a `register :: IO ()`
that installs its handlers into the shared registry.

The table is in publish order — a dependency reaches Hackage before its
dependents.

| Package              | Hackage    | What's inside |
|----------------------|------------|---------------|
| **`baikai`**         | [0.11.0.0](https://hackage.haskell.org/package/baikai) | The core abstraction: `Model`, `Context`, `Options`, typed `Content`, `Tool`, the streaming event protocol, the provider registry, `Usage`/`Cost`, the error model, interactive-launch and agent-asset types, and the generated model catalog (`Baikai.Models.Generated`). The public surface is the top-level `Baikai` module; opt-in subsystems with their own vocabularies — tracing (`Baikai.Trace`), embeddings (`Baikai.Embedding`), the JSONL call log (`Baikai.Cost.Log`), pricing lookup, and the catalog — are imported directly. `Baikai.Prelude` re-exports `lens` + `generic-lens`. |
| **`baikai-claude`**  | [0.7.3.1](https://hackage.haskell.org/package/baikai-claude) | Anthropic providers: the Messages **API** provider and the `claude -p` **CLI** provider, plus the Claude Code **interactive** launcher (`launchClaudeInteractive`). |
| **`baikai-openai`**  | [0.7.4.0](https://hackage.haskell.org/package/baikai-openai) | OpenAI providers: the Chat Completions **API** provider (also serves every OpenAI-compatible host), the native **Responses API** provider (`Baikai.Provider.OpenAI.Responses`, registered explicitly), and the `codex exec` **CLI** provider, plus the Codex **interactive** launcher (`launchCodexInteractive`). |
| **`baikai-typesafe`** | [0.1.0.2](https://hackage.haskell.org/package/baikai-typesafe) | Explicitly registered TypeSafe System One provider for closed-set judgments, with strict request/reply validation, atomic streaming, and preserved answer distributions and confidence. |
| **`baikai-trace-otel`** | [0.4.1.2](https://hackage.haskell.org/package/baikai-trace-otel) | An opt-in OpenTelemetry `TraceSink` adapter (`otelSink`). Wiring it into `Baikai.Trace.withTrace` produces one OTel span per provider call with GenAI semantic-convention attributes plus baikai-specific cost and latency. |
| **`baikai-effectful`** | [0.5.0.1](https://hackage.haskell.org/package/baikai-effectful) | A thin, policy-free [`effectful`](https://hackage.haskell.org/package/effectful) binding over baikai's transport: the dynamic `Baikai` effect (`Complete` / `StreamCollect` / `StreamCollectTraced` / `StreamEach`) and interpreters over a real or fake provider. |
| **`baikai-kit`**     | [0.4.0.4](https://hackage.haskell.org/package/baikai-kit) | Shared kit installer for command-line tools that ship a git-hosted kit of local AI-agent skills and subagents: listing, install (by name or through a tool-supplied chooser) with per-item tool-only or shared visibility, update, uninstall, status with local-edit and visibility detection, versioned JSON output, and the discovery helpers an interactive session mounts. |
| **`baikai-mcp`**     | [0.1.0.1](https://hackage.haskell.org/package/baikai-mcp) | Bounded Model Context Protocol client (MCP 2026-07-28, with handshake-era and deprecated HTTP+SSE profiles): remote Streamable HTTP and caller-owned stdio streams, a per-send host hook, tool discovery and descriptor-bound invocation, resources and prompts, static and OAuth credentials. See [MCP Client](docs/user/mcp-client.md). |
| **`baikai-agent`**   | [0.3.0.0](https://hackage.haskell.org/package/baikai-agent) | **Unattended** coding-agent runs, plus the **`baikai` executable** (`agent run`, `agent show`, `agent list`, `agent review-codex-hooks`). `runAgentCommand` spawns `claude` or `codex` with no terminal and no human, delivers the prompt on standard input, drains both output streams within a byte limit, and on timeout terminates the whole process group. `Baikai.Agent.Config` resolves a named job from layered KDL files with per-value provenance, and loads the operator policy ceiling from user scope only. |
| `baikai-smoke`       | internal   | Live smoke tests across every shipped provider. API cases skip when their keys are absent; batch CLI cases run whenever `claude` or `codex` is on `PATH`. Not published — useful as worked examples. |

Packages version independently, so the numbers above move at different
rates; each carries its own `baikai-<package>-<version>` git tag.

## Quick taste

```haskell
import Baikai
import Baikai.Models.Generated qualified as Models
import Baikai.Provider.OpenAI.Api qualified as OpenAIApi
import Control.Lens ((&), (.~), (^.))
import Data.Generics.Labels ()
import Data.Vector qualified as V

main :: IO ()
main = do
  OpenAIApi.register                       -- install the handler once
  prompt <- userNow "Say hi."
  let ctx =
        emptyContext
          & #systemPrompt .~ Just "You are terse."
          & #messages .~ V.singleton prompt
      opts = emptyOptions & #maxTokens .~ Just 32
  resp <- completeRequest Models.openai_gpt_4o_mini ctx opts
  print (flattenAssistantText (flattenAssistantBlocks resp))
```

`emptyContext` / `emptyOptions` / `emptyModel` are empty bases you fill with
`generic-lens` record updates. `apiKey` left unset falls back to the
provider's environment variable (`OPENAI_API_KEY`, `ANTHROPIC_API_KEY`,
…). Set `#apiKey .~ Just (ApiKeyLiteral key)` to override with an
explicit credential. Swap `completeRequest` for `streamRequest` to fold
over typed events instead of a single `Response`. See
[Getting Started](docs/user/getting-started.md) for the streaming
walkthrough.

## How it fits together

- **Registry.** `Baikai.Provider.Registry` maps each `Api` tag to a
  handler. A simple program calls each vendor package's
  `register :: IO ()`, which installs that handler into the process-global
  registry. Tests and larger applications build their own
  `ProviderRegistry` from the provider values instead —

  ```haskell
  registry <-
    newProviderRegistryFrom
      [ ClaudeApi.claudeMessagesProvider
      , OpenAIApi.openaiChatProvider
      , ClaudeCli.claudeCliProvider defaultClaudeCliConfig
      , CodexCli.codexCliProvider defaultCodexCliConfig
      ]
  assertRegistered registry [AnthropicMessages, OpenAIChatCompletions]
  ```

  — and dispatch with `completeRequestWith` / `streamRequestWith`. A
  configured provider goes into the global registry with
  `registerApiProvider (claudeCliProvider cfg)`, or into an explicit one
  with `registerApiProviderWith reg`. `assertRegistered` throws once, at
  startup, when an expected tag has no handler; without it, an
  unregistered tag returns an error-shaped `Response` or terminal
  `EventError` with category `ProviderUnavailable` at call time, which is
  later and quieter than you want. Dispatch looks the handler up by
  `Model.api`.

  | `Api` tag                | Registered by                  | Backend |
  |--------------------------|--------------------------------|---------|
  | `AnthropicMessages`      | `Baikai.Provider.Claude.Api`   | Anthropic Messages HTTP API |
  | `AnthropicMessagesCli`   | `Baikai.Provider.Claude.Cli`   | `claude -p` subprocess |
  | `OpenAIChatCompletions`  | `Baikai.Provider.OpenAI.Api`   | OpenAI + any OpenAI-compatible host |
  | `OpenAICompletionsCli`   | `Baikai.Provider.OpenAI.Cli`   | `codex exec` subprocess |
  | `Custom !Text`           | any caller                     | your handler |

- **API vs CLI providers.** API providers give you tokens, tools,
  images, true incremental streaming, and per-call cost. CLI providers
  trade those for running against a flat-rate subscription: text in,
  text out, synthetic one-shot streams. Both tools do report token
  counts and baikai carries them, so a zero in `Usage` means the tool
  said nothing rather than that the call was free. See
  [CLI Providers](docs/user/cli-providers.md).

- **Batch vs interactive.** Batch providers return a single `Response`.
  The interactive launchers hand the terminal to a real Claude Code /
  Codex session that owns its own tool loop, approvals, and exit code.
  A safety policy the chosen tool cannot express — a Codex sandbox on
  Claude, a Claude tool allow-list on Codex — is refused before launch
  rather than silently dropped, so a caller who asks to be constrained
  either is constrained or gets an error.
  See [Interactive Launches](docs/user/interactive-launches.md).

- **Attended vs unattended.** An interactive launch hands a terminal to
  a human. An unattended run has neither terminal nor human: the agent
  owns its tool loop, edits a working tree you authorized, and returns a
  process result. That is what the `baikai agent` command drives, with
  the provider, permissions, paths, and limits all coming from a KDL
  file that an operator-owned policy ceiling caps.
  See [Unattended Agent Runs](docs/user/unattended-agent-runs.md).

## Install

Every package above is on Hackage, so ordinary dependencies are all you
need:

```cabal
build-depends:
  , baikai
  , baikai-claude
  , baikai-openai
  , baikai-typesafe     -- optional, for TypeSafe judgments
  , baikai-trace-otel   -- optional, for OpenTelemetry
  , baikai-effectful    -- optional, for the effectful binding
  , baikai-kit          -- optional, if your tool ships a kit command
  , baikai-mcp          -- optional, for Model Context Protocol servers
```

The unattended runner is a tool rather than a library dependency.
Installing it puts a `baikai` binary on your `PATH`:

```console
$ cabal install baikai-agent
$ baikai agent --help
```

To track unreleased work instead, pin the repository from
`cabal.project`:

```cabal
source-repository-package
  type: git
  location: https://github.com/shinzui/baikai
  tag: <commit>
  subdir: baikai baikai-claude baikai-openai
```

## Documentation

- [Getting Started](docs/user/getting-started.md) — install, register
  providers, first blocking and streaming calls.
- [Models & Providers](docs/user/models-and-providers.md) — the
  generated catalog, hand-rolled models, multi-host OpenAI-compat
  targets, reasoning effort, the registry, custom providers, usage &
  cost.
- [Streaming](docs/user/streaming.md) — the `AssistantMessageEvent`
  algebra, event stability policy, fold patterns, and partial output
  recovery.
- [Tools](docs/user/tools.md) — declaring tools, tool-choice options,
  and the two-turn tool-result round trip.
- [Prompt Caching](docs/user/prompt-caching.md) — the `CacheRetention`
  preference, the host-aware long/short downgrade, and reading the cache
  token and cost split back off `Usage`.
- [CLI Providers](docs/user/cli-providers.md) — driving `claude -p` and
  `codex exec` as subprocess providers.
- [Interactive Launches](docs/user/interactive-launches.md) — opening
  real Claude Code / Codex sessions.
- [Unattended Agent Runs](docs/user/unattended-agent-runs.md) — the
  `baikai agent run|show|list` command, the KDL job format, layer
  precedence, the operator policy ceiling, and migrating a script that
  embeds provider flags today.
- [Agent Assets](docs/user/agent-assets.md) — provider-native skill and
  custom-agent layout helpers.
- [Kit Packages](docs/user/kit.md) — the shared installer lifecycle for a
  git-hosted kit of agent skills and subagents.
- [Model-Call Evidence](docs/user/model-call-evidence.md) — what
  actually crossed the boundary to the provider: the
  requested/translated/observed split, the two digests, how much a
  record proves, strict mode, and what this deliberately is not.

For what the family provides today rather than how to use it, the
[capability records](docs/capabilities/index.md) list each shipped
capability with its stability, the packages that carry it, the release it
landed in, and the tests or examples that prove it. Design decisions live
in [`docs/adr/`](docs/adr/README.md).

## Develop

The project ships a Nix flake (built on `haskell-nix-dev`) that pins the
toolchain and provides the dev shell. It targets **GHC 9.12.4** with
`default-language: GHC2024`, the project's standard warning set, and the
default extensions `DeriveAnyClass`, `DuplicateRecordFields`,
`OverloadedLabels`, and `OverloadedStrings`.

```bash
nix develop          # or: direnv allow, if you use direnv
cabal build all
cabal test all       # includes live smoke cases when credentials or CLIs are available
nix fmt              # fourmolu + cabal-fmt + nixpkgs-fmt
nix flake check
```

`baikai-smoke` has two independent live gates: API cases require their
provider keys, while batch CLI cases run whenever the corresponding
`claude` or `codex` executable is discoverable on `PATH` and use its
ambient authentication. Account for both when you need a fully offline
test run.

### Refreshing the model catalog

The catalog has two representations: hand-reviewable JSON under
`baikai/data/models/` and the generated Haskell module
`baikai/src/Baikai/Models/Generated.hs`. Refreshing is two steps —
fetch (network → JSON), then generate (JSON → Haskell) — and you review
the `git diff` before committing:

```bash
cabal run baikai-fetch-models   # fetch models.dev, rewrite anthropic.json + openai.json
cabal run baikai-gen-models     # regenerate Generated.hs from the JSON
git --no-pager diff baikai/data/models baikai/src/Baikai/Models/Generated.hs
cabal test baikai               # CatalogSpec proves JSON and Generated.hs agree
```

`baikai-fetch-models` pulls `https://models.dev/api.json`, keeps the
curated, tool-capable Anthropic and OpenAI models, normalizes them to
the catalog shape, and applies a small hand-maintained override layer
(see the header of `baikai/fetch/FetchModelsCore.hs`). Useful flags:
`--from-file PATH` (offline, e.g. a saved `api.json`), `--stdout` (print
instead of writing), and `--provider {openai|anthropic|all}`. To edit a
single price by hand, change the JSON and run only `baikai-gen-models`.

## License

[BSD-3-Clause](./LICENSE) — (c) 2026 Nadeem Bitar.

TypeSafe System One judgments are available on Hackage through
`baikai-typesafe`. See [the guide](docs/user/typesafe-judgments.md) for one-state
closed-set requests, answer distributions and confidence, explicit registry setup,
and the generation-default refusal policy. Use `baikai-typesafe 0.1.0.0` with
`baikai 0.9.0.0` or compatible versions.
