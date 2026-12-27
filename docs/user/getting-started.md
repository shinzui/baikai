---
timestamp: "2026-12-27T06:05:18Z"
type: Tutorial
title: Getting Started
description: Install Baikai, register providers, and make first blocking and streaming calls.
docId: DOC-3
tags: [getting-started, installation, providers, requests, streaming]
generated:
  by: human:nadeem
  at: 2026-08-27T15:16:26Z
---

# Getting Started

baikai is a unified Haskell interface for AI providers. The same
`completeRequest` / `streamRequest` calls dispatch against Claude,
OpenAI, OpenAI-compatible hosts (DeepSeek, OpenRouter, Together, …)
or the `claude -p` / `codex exec` CLIs, depending on which `Model`
record you pass.

## Packages

| Package         | What's inside                                                                 |
|-----------------|-------------------------------------------------------------------------------|
| `baikai`        | The core surface: `Model`, `Context`, `Options`, `Tool`, the event stream, the registry, the generated model catalog. |
| `baikai-claude` | Anthropic Messages API + `claude -p` CLI providers. Exposes `register :: IO ()` per provider. |
| `baikai-openai` | OpenAI Chat Completions API, native Responses API, and `codex exec` CLI providers. Same `register` shape — each is registered separately. |
| `baikai-typesafe` | TypeSafe System One closed-set judgments with preserved probabilities and confidence; register `typesafeProvider` explicitly. |
| `baikai-trace-otel` | An opt-in OpenTelemetry `TraceSink` adapter (`otelSink`): one OTel span per provider call, with GenAI semantic-convention attributes plus baikai's cost and latency. |
| `baikai-effectful` | A thin, policy-free `effectful` binding: the dynamic `Baikai` effect and interpreters over a real or fake provider. |
| `baikai-kit`    | Shared kit installer for tools that install local AI-agent skills and subagents from a git repository. |
| `baikai-agent`  | Unattended coding-agent runs, and the `baikai` executable you install rather than depend on. |
| `baikai-smoke`  | Internal live test suite — useful as worked examples.                         |

You depend on `baikai` plus whichever vendor packages you need. A vendor
package adds nothing to the core vocabulary — the types you call with all
come from `baikai` — and exports its own provider values, configuration
records and launchers, plus a `register :: IO ()` that installs its
handlers into the central `Baikai.Provider.Registry`.

## Install

For an existing 0.11 project, the [Seihou migration](../../blueprints/baikai-upgrade/README.md)
covers the 0.12 core, both 0.8 adapters and matching companion versions.

baikai is on Hackage. Add what you need to your project's `.cabal`
file:

```cabal
build-depends:
  , baikai
  , baikai-claude
  , baikai-openai
```

If your application also exposes a `kit` command, add `baikai-kit`; see
[Kit Packages](kit.md).

To track unreleased work instead, pin the repository from
`cabal.project`:

```cabal
source-repository-package
    type: git
    location: https://github.com/shinzui/baikai
    tag: <commit>
    subdir: baikai baikai-claude baikai-openai
```

The unattended runner is a tool, not a library dependency.
`cabal install baikai-agent` puts a `baikai` binary on your `PATH`; see
[Unattended Agent Runs](unattended-agent-runs.md).

## Register providers

Each vendor package exposes a `register :: IO ()` convenience helper.
Call it once from `main` (or any equivalent startup point) before
dispatching a request through the global registry:

```haskell
import Baikai.Provider.Claude.Api qualified as ClaudeApi
import Baikai.Provider.Claude.Cli qualified as ClaudeCli
import Baikai.Provider.OpenAI.Api qualified as OpenAIApi
import Baikai.Provider.OpenAI.Cli qualified as CodexCli

main :: IO ()
main = do
  ClaudeApi.register
  ClaudeCli.register
  OpenAIApi.register
  CodexCli.register
  -- … your code …
```

Registration is idempotent per `Api` tag: calling `register` twice
keeps the second handler. Only register the providers you actually
use; an unregistered API tag returns an error-shaped `Response` for
blocking calls, or a terminal `EventError` for streams, with
`errorInfo.category = ProviderUnavailable`.

For isolated tests or applications with more than one handler set,
construct a `ProviderRegistry` with `newProviderRegistryFrom` and the
provider values — `ClaudeApi.claudeMessagesProvider`,
`OpenAIApi.openaiChatProvider`,
`ClaudeCli.claudeCliProvider defaultClaudeCliConfig` and
`CodexCli.codexCliProvider defaultCodexCliConfig` — then dispatch with
`completeRequestWith` or `streamRequestWith`. Use `assertRegistered` at
startup to fail fast when an expected `Api` tag has no handler.

## Your first call (text)

```haskell
import Baikai
import Baikai.Models.Generated qualified as Models
import Baikai.Provider.OpenAI.Api qualified as OpenAIApi
import Data.Text qualified as Text

main :: IO ()
main = do
  OpenAIApi.register
  text <- completeText Models.openai_gpt_4o_mini "Say hi."
  putStrLn (Text.unpack text)
```

`completeText` is the one-shot convenience wrapper: it builds a single
user-message context, uses `emptyOptions`, and returns
`flattenAssistantText (flattenAssistantBlocks resp)`. If the provider
returns an error-shaped response, it throws the `BaikaiError`.

## Your first call (blocking)

```haskell
import Baikai
import Baikai.Models.Generated qualified as Models
import Baikai.Provider.OpenAI.Api qualified as OpenAIApi
import Control.Lens ((&), (.~), (^.))
import Data.Generics.Labels ()
import Data.Vector qualified as V

main :: IO ()
main = do
  OpenAIApi.register
  prompt <- userNow "Say hi."
  let ctx =
        emptyContext
          & #systemPrompt .~ Just "You are terse."
          & #messages .~ V.singleton prompt
      opts =
        emptyOptions
          & #maxTokens .~ Just 32
          & #temperature .~ Just 0.0
  resp <- completeRequest Models.openai_gpt_4o_mini ctx opts
  print resp
```

`emptyContext` and `emptyOptions` are empty bases for record updates; the
`#field .~ value` syntax comes from `generic-lens`. `apiKey` is left
unset, so the OpenAI handler reads `OPENAI_API_KEY` and the Anthropic
handler reads `ANTHROPIC_API_KEY`. Pass
`#apiKey .~ Just (ApiKeyLiteral key)` explicitly to override with a
literal credential, or use `ApiKeyEnvChain ["OPENAI_API_KEY", "FALLBACK_KEY"]`
to try several environment variables in order.

An environment variable set to the empty string, or to nothing but
whitespace, counts as **unset**: an empty key cannot authenticate, so
baikai reports an `AuthError` naming the variable rather than sending an
empty bearer token and handing you a provider's 401. A chain skips such a
variable and moves to the next. A key with real content is passed through
exactly as it was set, whitespace and all.

Printing is safe. The `Show` and JSON instances of `Options`, `Model` and
`Response` redact literal keys, and they also redact the *value* of any
header whose name looks credential-carrying — `Authorization`,
`x-api-key`, `api-key`, `cookie`, anything ending in `-key`, and similar
— replacing it with `<redacted>`. That matters because `#headers` is the
documented place to put a gateway's own credential, and because this
guide tells you to `print resp`. Only the rendering changes: the field
still holds what you put there, and the header is still sent exactly as
written.

### Did it fail?

`completeRequest` does not throw on a provider failure; it returns a
`Response` shaped like one. `responseError` is the one question to ask:

```haskell
responseError :: Response -> Maybe BaikaiError
```

It is `Just` exactly when the response's `stopReason` is `ErrorReason`,
and it carries the provider's classified `errorInfo` — the category, the
HTTP status, any `Retry-After` hint. A provider that sets `ErrorReason`
but omits the structured detail does not become a silent success:
`responseError` synthesises an `OtherError` from the response's own
`errorMessage`. That is why it, rather than `resp ^. #errorInfo`, is what
to branch on. `completeText` and `runToolLoop` use it themselves.

```haskell
case responseError resp of
  Just err | isRetryable err -> backOff (retryAfterSeconds err) >> retry
  Just err -> giveUp err
  Nothing -> use resp
```

The categories — `RateLimited`, `AuthError`, `TransientError`,
`ContextOverflow`, `InvalidRequest`, `ProviderUnavailable`,
`ContentFiltered`, `ProcessFailure`, `DecodeError`, `OtherError` — are
documented on `Baikai.Error.ErrorCategory`; `isRetryable` is derived from
the category, so you do not classify by hand. See
[Streaming](streaming.md#failure-modes) for the terminal event that carries
the same failure on a stream.

The result is a `Response`. `resp ^. #message` is the assistant
payload. Use `responseMessage resp` when you need it wrapped as a
conversation `Message`, and use `flattenAssistantBlocks` for text
extraction:

```haskell
let blocks = flattenAssistantBlocks resp     -- Vector AssistantContent
    text = flattenAssistantText blocks       -- Text
```

## Your first call (streaming)

`completeRequest` is really `Stream.fold` over a stream of typed
events. To work directly with the deltas, call `streamRequest`:

```haskell
import qualified Streamly.Data.Stream as Stream

main :: IO ()
main = do
  OpenAIApi.register
  events <- Stream.toList $
    streamRequest Models.openai_gpt_4o_mini ctx opts
  -- events :: [AssistantMessageEvent]
  mapM_ print events
```

You'll see something like:

```text
EventStart   { partial = AssistantMessage {…, content = []} }
TextStart    { contentIndex = 0 }
TextDelta    { contentIndex = 0, delta = "Hi" }
TextDelta    { contentIndex = 0, delta = " there" }
TextDelta    { contentIndex = 0, delta = "." }
TextEnd      { contentIndex = 0, content = "Hi there." }
EventDone    { reason = Stop, message = AssistantMessage {…} }
```

The stream always ends in exactly one `EventDone` (success) or
`EventError` (failure); see [Streaming](streaming.md).

## Picking a model

`Baikai.Models.Generated` ships a ready-made `Model` value for
every entry in `baikai/data/models/`. The identifiers are
`<provider>_<modelId>` with non-alphanumerics replaced by
underscores:

```haskell
Models.anthropic_claude_sonnet_4_6
Models.anthropic_claude_haiku_4_5
Models.openai_gpt_4o_mini
Models.openai_o1
Models.deepseek_deepseek_chat
Models.openrouter_openai_gpt_4o_mini
```

Adjust per-call defaults (cost limits, max output tokens) with a
record update:

```haskell
Models.openai_gpt_4o_mini { maxOutputTokens = 256 }
```

You can also hand-roll a `Model` for a host the catalog doesn't
cover — see [Models & Providers](models-and-providers.md).

## Where next

- [Streaming](streaming.md) — the event protocol, folds, error
  recovery.
- [Tools](tools.md) — tool definitions, the two-turn round-trip
  pattern.
- [Models & Providers](models-and-providers.md) — the generated
  catalog, hand-built models, multi-host OpenAI-compat targets.
- [Prompt Caching](prompt-caching.md) — the `cacheRetention` knob and
  reading the cache token/cost split back from `Usage`.
- [CLI Providers](cli-providers.md) — driving `claude -p` and
  `codex exec` as subprocess providers (use your existing Claude
  Max / ChatGPT Plus subscription instead of an API key).
- [Kit Packages](kit.md) — installing provider-native skills and
  subagents from a git-hosted kit repository.
