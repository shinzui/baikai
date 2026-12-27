---
type: Guide
title: CLI Providers
description: Configure and use Claude and Codex batch subprocess providers.
docId: DOC-2
timestamp: "2026-12-27T06:05:18Z"
tags: [providers, cli, claude, codex, subprocess]
generated:
  by: human:nadeem
  at: 2026-08-27T23:10:08Z
---

# CLI Providers

baikai ships two CLI-backed providers that drive `claude -p` and
`codex exec` as subprocesses, exposing them through the same
`completeRequest` / `streamRequest` surface as the API providers.
The use case is narrow but important: running against a flat-rate
Claude.ai or ChatGPT subscription that doesn't bill per token, on
a developer machine where the CLI binary is already installed and
authenticated.

## When to use a CLI provider

| Pick the CLI provider when…                                              | Pick the API provider when…                              |
|--------------------------------------------------------------------------|----------------------------------------------------------|
| You're already paying for Claude Max / ChatGPT Plus / etc.               | You have an API key with per-token billing.              |
| You want to inherit the CLI's auth flow (`claude login`, `codex login`). | You can manage `ANTHROPIC_API_KEY` / `OPENAI_API_KEY`.   |
| You only need text in, text out.                                         | You need tools, images, or fine control over tokens.     |
| You want the tool's own cost accounting, not per-request billing.       | You need billing you control per request.                |

The CLI providers exist so the rest of baikai's surface (Context,
Options-as-data, the event stream, the registry, the trace bridge)
works uniformly across "API call" and "CLI subprocess." They're
not a tool-equivalent feature path — see [Limitations](#limitations).

## Invocation policy and tool reports

Use `baikai 0.12.0.0` and version `0.8.0.0` of either CLI adapter
for typed file inputs and `toolReport`.
Use a fresh registry for each job so a later invocation cannot inherit its
settings. The embedding application owns `policyPermissions`. Keep private
settings, hook scripts, receipts and file digests under your control.

To migrate a raw Claude `--settings` argument, remove both the flag and its
value from `extraArgs`. The split and equals spellings are reserved, even
with raw arguments enabled. The named file can run hooks, so opt in only
for a trusted file. Baikai resolves the path from the invoking directory,
preserves symlinks and passes the original location to Claude. Rules can
depend on that parent directory. Claude can approve or deny a tool call.
Each entry in `allowedTools` is a separate grant, even with spaces or commas.

## Codex batch completion with reviewed hooks

The scoped API shipped in `baikai-openai 0.7.4.0`. For a single completion
on `baikai-openai 0.8.0.0`, set `CodexCli.policyInput = Just (CodexHooksFile file)`
on `CodexCli.defaultCodexCliConfig` and register `CodexCli.codexCliProvider cfg`
in a fresh registry. Set `workingDir` to the reviewed workspace and use
`extraDirs` for additional writable roots. The stock provider always uses a
fresh ephemeral workspace-write thread for this input. A changed declaration
fails before a model request. The only supported raw override here is
`["-c", "skills.config=…"]`. Disable this input with `allowCodexHooks = False`.
Review remains mandatory when the switch is on.

For work that must happen between verification and the prompt, leave
`policyInput` unset and supply parsed declarations instead.

Use `Baikai.Provider.OpenAI.ReviewedHooks.parseCodexHooks` to validate a caller
file and `Baikai.Provider.OpenAI.Cli.withReviewedCodexCli` to preflight a native
ephemeral thread. Run `completeReviewedCodexCli` inside that scope. The result
includes the final assistant answer and native PreToolUse denials. The application
decides whether a reported denial fails its operation. Keep the callback inside
the scope so it shares the thread whose hooks were checked.
Use `completeReviewedCodexCliDetailed` for the pair
`(ToolReport, Either Text CodexHookTurn)`. It keeps observed blocks on
protocol errors and reports declined items separately. Each thread permits
one turn. Reviewed turns have no exec usage or model-call record. A strict
evidence request fails before the turn. A hook can veto a call. It cannot
approve one or change the sandbox. A Codex allow rule could grant that
authority, so Baikai accepts no per-run Codex rules file.

An operator reviews changed declarations separately with
`baikai agent review-codex-hooks FILE` in the working directory. See
[Use reviewed Codex hooks](unattended-agent-runs.md#use-reviewed-codex-hooks).

## Batch subprocesses vs interactive launches vs unattended runs

The providers described on this page are batch subprocess providers.
They call `claude -p`, `codex exec` or the reviewed app-server, wait for the command to finish,
and return a normal `Response` through `completeRequest` or synthetic
events through `streamRequest`.

Interactive local agent sessions are a separate surface. The core
`Baikai.Interactive` module defines the provider-neutral request and
result types for launching a real Claude Code or Codex terminal session:
a rendered system prompt, an initial user prompt, optional model,
working directory, extra readable directories, safety preferences, and
extra provider arguments. Vendor packages consume that request type and
translate it into their CLI's flags.

There is a third surface, and it is neither of those two: an
**unattended run**. The coding agent starts with no terminal and no
human present, drives its own tool loop, changes files inside
directories you explicitly authorized, and finishes with a process
result. The deliverable is the changed working tree, not the text. That
surface is driven from a shell script by the `baikai agent` command,
with the provider chosen in a configuration file rather than in the
script — see `docs/user/unattended-agent-runs.md`.

Use the batch providers when your program needs a single response value.
Use the interactive launch surface when your program wants to hand
control to the local CLI so the provider can own its terminal UI, tool
loop, approvals, session state, and final process exit code.
See `docs/user/interactive-launches.md` for the concrete
`launchClaudeInteractive` and `launchCodexInteractive` APIs. Use the
unattended surface when nobody is watching and the run is expected to
edit the tree.

## Smallest example

```haskell
import Baikai
import Baikai.Provider.Claude.Cli qualified as ClaudeCli
import Baikai.Provider.OpenAI.Cli qualified as CodexCli
import Control.Lens ((&), (.~))
import Data.Generics.Labels ()
import Data.Vector qualified as V

main :: IO ()
main = do
  ClaudeCli.register
  CodexCli.register

  let claudeModel =
        emptyModel
          { modelId = "sonnet"               -- passed to claude -p --model
          , api = AnthropicMessagesCli
          , provider = "anthropic"
          }
      codexModel =
        emptyModel
          { modelId = ""                     -- empty = let codex pick its default
          , api = OpenAICompletionsCli
          , provider = "openai"
          }
      ctx =
        emptyContext
          & #systemPrompt .~ Just "Reply with the single word: pong."
  prompt <- userNow "ping"
  let ctx' = ctx & #messages .~ V.singleton prompt

  resp1 <- completeRequest claudeModel ctx' emptyOptions
  resp2 <- completeRequest codexModel  ctx' emptyOptions
  print (resp1, resp2)
```

`register` calls install the handlers under their `Api` tags
(`AnthropicMessagesCli` for `claude -p`, `OpenAICompletionsCli`
for `codex exec`). The model record's `api` tag is the only thing
the registry looks at when dispatching — the same
`completeRequest` call routes to the subprocess based on the tag.

The CLI providers do not use the generated catalog
(`Baikai.Models.Generated`). Build a `Model` record by hand and set
`api = AnthropicMessagesCli` / `OpenAICompletionsCli`. The
`modelId` is forwarded verbatim as `--model <id>`; pass an empty
string to let the CLI pick its own default.

## Configuration

The defaults assume the binary is on `PATH` and don't pass any
extra flags. To override:

Each package exports a provider value — `claudeCliProvider cfg` and
`codexCliProvider cfg` — so one path covers both registries:
`registerApiProvider (claudeCliProvider cfg)` for the process-global one,
and for an explicit `ProviderRegistry` either
`registerApiProviderWith reg (claudeCliProvider cfg)` or listing the same
value in `newProviderRegistryFrom`.

### `claude -p`

```haskell
import Baikai
import Baikai.Provider.Claude.Cli qualified as ClaudeCli

runClaude :: FilePath -> Model -> Context -> Options -> IO Response
runClaude file model ctx opts = do
  let cfg =
        ClaudeCli.defaultClaudeCliConfig
          { ClaudeCli.policyInput = Just (ClaudeSettingsFile file),
            ClaudeCli.policyPermissions = defaultPolicyPermissions {allowClaudeSettings = True},
            ClaudeCli.allowedTools = ["Read", "Bash(echo a,b)"]
          }
  reg <- newProviderRegistryFrom [ClaudeCli.claudeCliProvider cfg]
  completeRequestWith reg model ctx opts
```

Use a model tagged `AnthropicMessagesCli`. The example requires
`OverloadedStrings`. To inspect a command without launching it, supply an
absolute file path and handle `Left AgentRenderError` from `claudeCliCommand`.
`codexCliCommand` and `codexCliCommandWith` have the same checked return type.
They refuse a hooks file because a plain exec command cannot enforce it.

### `codex exec`

```haskell
import Baikai.Provider (registerApiProvider)
import Baikai.Provider.OpenAI.Cli
  ( CodexCliConfig
  , codexCliProvider
  , defaultCodexCliConfig
  , ephemeral
  , executable
  , extraArgs
  , skipGitRepoCheck
  , workingDir
  )

main :: IO ()
main = do
  registerApiProvider $
    codexCliProvider
      defaultCodexCliConfig
        { executable = "/opt/homebrew/bin/codex"
        , extraArgs = []
        , workingDir = Just "/path/to/project"
        , skipGitRepoCheck = True   -- default; passes --skip-git-repo-check
        , ephemeral = True          -- default; passes --ephemeral
        }
```

The Codex defaults (`skipGitRepoCheck = True`, `ephemeral = True`)
exist because Codex refuses to run outside a git working tree and
persists session state by default — neither is useful when driving
it as a library subprocess. Flip them to `False` if you actually
want the default Codex behaviour.

## The response shape

Read `toolReport` on both successful and failed responses. Reassembling
`streamRequestWith` using `reassembleResponse` preserves the same facts.
A consumer can apply both decisions to a single response.

```haskell
import Baikai
import Control.Lens ((^.))
import Data.Generics.Labels ()
import Data.Text qualified as Text

ordinary :: Response -> Bool
ordinary r = case refusals (r ^. #toolReport) of
  Reported (_ : _) -> False
  Incomplete (_ : _) -> False
  _ -> responseError r == Nothing
    && not (Text.null (Text.strip (flattenAssistantText (r ^. #message . #content))))

migration :: Response -> Bool
migration r = ordinary r && case r ^. #toolReport of
  ToolReport (Reported []) ClaudeSuccess -> True
  ToolReport Unavailable CodexExecSuccess -> True
  ToolReport (Reported []) ReviewedTurnSuccess -> True
  _ -> False
```

The example uses `OverloadedLabels`. `Unavailable` means no report was
available. `Incomplete` retains observations without certifying coverage.
`Reported []` means the provider explicitly reported no refusals within
its observable scope. Claude needs a successful terminal result and an
explicit empty denial array for migration. A usable answer alone can pass
`ordinary`. Plain exec can confirm a completed message and turn while
remaining silent about hooks. An `ExecDeclinedItem` keeps whatever thread,
turn and item IDs were present, with absent IDs encoded as JSON null.
A failed command disqualifies an exec migration. In a checked app-server
turn an ordinary nonzero command is distinct from a failed gate.

Protect the explicit report as sensitive data. `RefusedTool` can carry a
command or file path. A `BlockedHook` carries only native thread, turn
and hook run IDs, and a `DeclinedItem` carries the item ID in the last
position. The report stays outside model history, traces and call evidence.
With Claude settings, failure summaries omit child diagnostics.

The ordinary subprocess transports also return these fields.

1. **`usage` carries whatever the tool reported.** Both CLIs do
   expose token counts, and baikai now carries them through:
   `claude -p`'s result event supplies Anthropic-shaped counts
   (already disjoint, so nothing is subtracted) plus a
   `total_cost_usd` that populates `Usage.cost` exactly, and
   `codex exec --json` supplies OpenAI-style inclusive counts whose
   cached tokens are subtracted out of `inputTokens`. A tool that
   reports nothing still yields zeroes, which is an accurate record
   of its silence rather than a claim the call was free.

   > **Changed in `baikai-claude` 0.5.0.0 / `baikai-openai` 0.5.0.0.**
   > These providers used to hardcode `zeroUsage` on every call, so a
   > cost dashboard saw them as consuming no tokens and costing
   > nothing. Real tokens and, for `claude`, a real dollar figure now
   > appear where zeroes used to. Totals over historical data will not
   > match totals over new data.

   Note that `cost` is what the *tool* reported, not necessarily what
   you were billed: under a flat-rate subscription `claude` still
   reports the equivalent API cost.
2. **`responseId` carries the tool's own conversation handle.**
   `claude -p`'s `session_id` and `codex exec`'s `thread_id` — the
   handles each vendor's support tooling looks a run up by. Before
   `0.5.0.0` this was permanently `Nothing`, even though `claude`'s
   was already decoded and then discarded.
3. **`latencyMs` is wall-clock.** Measured from process spawn to
   process exit. Includes JSON decode time, which is negligible
   relative to the model call.
4. **`evidence` is present only if you asked for one.** Setting
   `Options.evidence` gets you a `ModelCallEvidence` record
   describing what crossed the boundary — including the resolved
   executable, its `--version` string, and a digest of the exact
   argument vector. See
   [Model-Call Evidence](model-call-evidence.md). Leaving it unset
   costs nothing.

The assistant message carries exactly one `AssistantText` block
holding the full response. `stopReason` is always `Stop` on
success. Failures return an error-shaped `Response` with
`stopReason = ErrorReason` and structured `errorInfo`: non-zero exits
use the `processError` smart constructor, malformed JSON uses
`decodeError`, and CLI-reported provider failures use `providerError`.

## Streaming

`streamRequest` works against CLI providers, but the stream is
synthetic. The whole response arrives in one chunk:

```text
EventStart   { partial = <empty AssistantMessage skeleton> }
TextStart    { contentIndex = 0 }
TextDelta    { contentIndex = 0, delta = "<entire response>" }
TextEnd      { contentIndex = 0, content = "<entire response>" }
EventDone    { reason = Stop, message = <full AssistantMessage>, toolReport = <observations> }
```

Baikai waits for `claude -p` and `codex exec --json` to finish before
replaying the selected response as a single text block
after the model finishes. baikai wraps that batch output with
`Baikai.Stream.liftCompleteToStream` so callers that iterate over
events don't have to special-case the CLI path. If you want true
incremental output, use the API providers.

## Multi-message contexts

`Context.messages` can carry an arbitrary conversation. The CLI
providers handle the common case (one user message, one text
block) by passing the text straight through to the CLI. Anything
more complex gets flattened into a tagged transcript:

```text
[user]: What did I just ask?
[assistant]: You asked about your last question.
[user]: And what did you say?
```

This is necessarily lossy: image content and assistant tool calls
are dropped from the rendered prompt, since neither CLI can
re-ingest them through stdin. If you need multi-turn fidelity with
tool round-trips, use the API providers.

`Context.systemPrompt` is forwarded differently per CLI. The Claude
batch provider passes it with `--system-prompt`. `codex exec` exposes no
system-prompt flag, so the Codex batch provider prepends it to the
prompt text as:

```text
System instructions:
<system prompt>

User request:
<rendered prompt>
```

## Structured output

Both CLI providers honour a JSON schema on `Options.responseFormat`,
so a typed caller gets schema-enforced output on a subscription the
same way it does on the metered APIs:

```haskell
import Baikai
import Baikai.Provider.Claude.Cli qualified as ClaudeCli
import Control.Lens ((&), (.~), (^.))
import Data.Aeson qualified as Aeson
import Data.Generics.Labels ()
import Data.Text (Text)
import Data.Vector qualified as V

main :: IO ()
main = do
  ClaudeCli.register
  let schema =
        Aeson.object
          [ "type" Aeson..= ("object" :: Text),
            "properties" Aeson..= Aeson.object ["answer" Aeson..= Aeson.object ["type" Aeson..= ("string" :: Text)]],
            "required" Aeson..= (["answer"] :: [Text]),
            "additionalProperties" Aeson..= False
          ]
      model = emptyModel & #modelId .~ "sonnet" & #api .~ AnthropicMessagesCli
      opts = emptyOptions & #responseFormat .~ Just (JsonSchema (jsonSchemaFormat "answer" schema))
      ctx = emptyContext & #messages .~ V.singleton (user "What is 2+2?")
  resp <- completeRequest model ctx opts
  print (flattenAssistantText (resp ^. #message . #content))
```

What each tool receives:

- **`claude -p`** gets `--json-schema '<schema>'`, the schema as
  compact JSON. The tool answers through an internal
  `StructuredOutput` tool and adds a `structured_output` field to its
  result event. The response text is the result event's `result`
  string, byte for byte, when it is a JSON copy of
  `structured_output`, and otherwise the compact encoding of
  `structured_output`. A successful run without `structured_output`
  is a `DecodeFailure` error, never the tool's prose.
- **`codex exec`** gets `--output-schema <file>`. baikai writes the
  schema as UTF-8 JSON to a fresh file in the system temporary
  directory and deletes it when the call ends, whether it succeeded,
  failed or threw. The response text is the last completed agent message,
  which the tool has constrained to the schema. Earlier complete messages,
  including commentary, are excluded. Started and updated items do not replace
  the answer. Plain-text calls use the same selection rule, and synthetic streams
  replay only that final answer. Baikai preserves the final body even if it is
  empty or malformed JSON; it does not recover an earlier valid object or
  validate the schema itself. Outer whitespace is trimmed as for other Codex
  responses. Thread identity and usage still come from the entire event stream.
  Codex submits the
  schema in strict mode, so it must satisfy OpenAI's strict rules —
  every object needs `"additionalProperties": false` and every
  property listed in `required`.

The multiple-message correction ships in `baikai 0.10.1.1` and
`baikai-openai 0.7.3.1`; the adapter requires that fixed core or a later compatible
version. Earlier releases can concatenate complete messages and corrupt JSON.

With evidence requested, the Codex request commitment digests the
argument vector with the schema's compact JSON where the temporary
path went, so it is reproducible and still commits to the schema.

**An installed CLI too old to know the flag** produces an
error-shaped `Response` whose `BaikaiError` has category
`InvalidRequest` (not `ProcessFailure`), keeps `exitCode`, and whose
message begins `claude does not accept --json-schema` or
`codex does not accept --output-schema` followed by the tool's
stderr. baikai never retries without the flag: unconstrained text is
what you asked not to get.

Only `JsonSchema` is forwarded. `JsonObject` renders nothing (the
CLIs have no schema-less JSON mode), and the schema's `name` and
`strict` fields have no CLI analogue. A request with no response
format, or with `JsonObject`, produces exactly the argument vector
it did before.

To decide between native schema output and a prompt-based fallback
without naming providers, ask the transport:

```haskell
declaredStructuredOutput (model ^. #api) == NativeJsonSchema
-- or, from a registered provider value:
ClaudeCli.claudeCliProvider ClaudeCli.defaultClaudeCliConfig ^. #structuredOutput
```

`declaredStructuredOutput` is `NativeJsonSchema` for every built-in
transport and `NoStructuredOutput` for `Custom _`; a caller-registered
`Custom` provider's own `structuredOutput` field is authoritative.
`codexCliCommand` never renders `--output-schema`, because the file
exists only while a call runs; `codexCliCommandWith cfg (Just path)`
renders the vector a schema call spawns.

## Limitations

Three things the CLI providers do **not** do, even though the
types compile:

1. **No tool calling.** `Context.tools` and `Options.toolChoice`
   are silently ignored. The CLIs don't expose a way for an
   external orchestrator to feed tool results back into an
   in-progress turn, and faking it would lose the CLI's own
   session state. The masterplan's Decision Log records the
   rationale.
2. **No image input.** `UserImage` content blocks are dropped
   when the prompt is rendered. Neither CLI accepts inline
   image bytes via stdin.
3. **Most `Options` fields are ignored.** `maxTokens`,
   `temperature`, `apiKey`, `timeoutMs`, `headers`, `metadata`,
   `cacheRetention` — none of these are forwarded. `Options` is
   accepted to keep the dispatch signature uniform, not because the
   CLI providers consume most of it. There are three exceptions.
   `Options.thinking` is forwarded as the app's reasoning-effort flag —
   `claude -p` receives `--effort <level>` (with `none` and `minimal` collapsed to
   `low`, since the `claude` CLI has neither) and `codex exec`
   receives `-c model_reasoning_effort=<level>` (all fixed levels and `persistent`
   verbatim); leaving `thinking = Nothing` emits no effort flag.
   `Options.responseFormat` is forwarded when it is a `JsonSchema`
   (see [Structured output](#structured-output)). And
   `Options.evidence` requests a `ModelCallEvidence` record for
   `claude -p` and `codex exec`, as described in
   [Model-Call Evidence](model-call-evidence.md). Reviewed Codex
   turns have no such record. Every other field can be left at `emptyOptions`.

For batch Codex, use a CLI model with `api = OpenAICompletionsCli` and
`modelId = "gpt-6.3-astra"`, then set `Options.thinking` to
`Just ThinkingPersistent`. Codex validates the model and effort for the
installed version and account. Local cancellation still applies, and a longer
run can consume more billable tokens.

If your code needs to handle both API and CLI providers
generically, *don't* assume `Options` settings will take effect —
gate those expectations on `Model.api` not being
`AnthropicMessagesCli` / `OpenAICompletionsCli`. Token counts are
now safe to read from either, but treat a zero as "the tool said
nothing" rather than "the call was free".

## Common gotchas

- **`claude` / `codex` not on `PATH`.** The default
  `executable = "claude"` (or `"codex"`) only resolves through the
  shell's `PATH`. Hard-code an absolute path via
  `executable = "/Users/me/.local/bin/claude"` if the parent
  process has a stripped `PATH` (cron, systemd, some test
  runners). The smoke tests skip the CLI cases when
  `findExecutable` returns `Nothing`; you should do the same in
  production-adjacent code.
- **`claude -p` session persistence.** baikai passes
  `--no-session-persistence` by default so successive calls don't
  share state. If you want the opposite (a long-lived CLI
  session), this provider is the wrong abstraction — drive
  `claude` directly.
- **`codex exec` outside a git repo.** Codex refuses to run when
  it can't find a git working tree. baikai passes
  `--skip-git-repo-check` by default; flip
  `skipGitRepoCheck = False` only if you want the check.
- **Long responses & subprocess buffering.** Both providers
  consume stdout to EOF before returning. Very long responses
  hold the subprocess open for the full duration — the synthetic
  stream emits its single `TextDelta` only after the CLI exits.
- **Extra arguments and dash-leading prompts.** baikai renders
  provider/config extra args before a `--` separator, then the prompt.
  Prompts that start with `-` are therefore safe. Keep `extraArgs` to
  real flags and their values; anything intended as prompt text belongs
  in `Context.messages`.

## Cancellation and subprocess ownership

The fix in `baikai 0.8.0.0`, `baikai-claude 0.7.1.1`, and
`baikai-openai 0.7.1.1` for [BUG-1](../bug-reports/batch-cli-cancellation-leaves-child-alive.md)
uses the same process ownership scope for both batch providers and their optional
`--version` evidence probe. On Darwin and Linux, cancelling a running complete
call or a thread actively consuming the synthetic stream stops the invocation's
process group, joins its pipe readers, and reaps its direct children before
propagating the original asynchronous exception. Cancellation never becomes an
ordinary error-shaped `Response`. Codex's temporary schema file stays available
during process cleanup and is removed afterwards. The version probe's five-second
timeout is followed by cleanup before it returns, so finishing can take longer
than five seconds.

Cleanup escalates through SIGINT, SIGTERM, and SIGKILL. The guarantee covers
children that inherit the invocation's process group; a program deliberately
creating another group or session can escape it. Adopted descendant zombies have
stopped running and are reaped by their parent or the operating system. A process
stuck in uninterruptible kernel I/O has no unconditional time bound for reaping.
Windows performs direct-child cleanup without a descendant guarantee. POSIX
cleanup requires `/bin/ps` to distinguish running processes from zombies, and
executables using these providers must link the threaded Haskell runtime.

Adapters through 0.7.1.0 still have BUG-1; upgrade both adapters and core. See
[plan 90](../plans/90-terminate-owned-batch-cli-process-groups-before-acknowledging-cancellation.md)
for the offline regression evidence. Simply abandoning an unevaluated stream
starts no batch process; active cancellation is the operation verified here.
