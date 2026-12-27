---
timestamp: "2026-12-27T06:05:18Z"
type: Guide
title: Tools
description: Define tools and implement blocking and streaming tool-call round trips.
docId: DOC-10
tags: [tools, tool-calling, context, streaming, providers]
generated:
  by: human:nadeem
  at: 2026-08-27T17:42:25Z
---

# Tools

baikai supports tool calling against Anthropic and OpenAI APIs.
Tools are declared on the `Context` (so they're part of the
conversation contract, not a per-call knob), the model emits tool
calls as `AssistantToolCall` content blocks, and the caller feeds
results back as `ToolResultMessage` entries in the next turn.

> CLI providers (`claude -p`, `codex exec`) do **not** support
> tools — `Context.tools` and `Options.toolChoice` are silently
> ignored when dispatching under `AnthropicMessagesCli` /
> `OpenAICompletionsCli`. If you need tools, dispatch under
> `AnthropicMessages` or `OpenAIChatCompletions` instead. See
> [CLI Providers](cli-providers.md) for the full set of CLI
> limitations.

## Define a tool

```haskell
import Baikai
import Data.Aeson ((.=))
import Data.Aeson qualified as Aeson
import Data.Vector qualified as V

getTime :: Tool
getTime =
  emptyTool
    { name = "get_time"
    , description = "Return the current UTC ISO-8601 timestamp."
    , parameters =
        Aeson.object
          [ "type" .= ("object" :: Text)
          , "properties" .= Aeson.object []
          , "required" .= ([] :: [Text])
          ]
    }
```

`parameters` is a JSON Schema, carried as `Data.Aeson.Value`. The
provider passes it through to the upstream API verbatim, so any
schema the upstream model accepts is fair game (nested objects,
unions via `oneOf`, descriptions, defaults, …).

## Wire tools into a Context

```haskell
mkContext :: IO Context
mkContext = do
  prompt <- userNow "What time is it? Use the tool."
  pure $
    emptyContext
      & #messages .~ V.singleton prompt
      & #tools .~ V.singleton getTime
```

The `tools` vector lives on `Context` because the same tool set
applies to every turn in a conversation. Forgetting to thread tools
through follow-up requests would silently drop them; keeping them
on the context makes that mistake impossible.

## Tool choice

`Options.toolChoice :: Maybe ToolChoice` controls how aggressively
the model picks a tool:

| `ToolChoice`              | Effect                                                                    |
|---------------------------|---------------------------------------------------------------------------|
| `Nothing` (default)       | Provider default (typically `auto`).                                      |
| `Just ToolChoiceAuto`     | Model decides whether to call a tool. Same as `Nothing` at most providers.|
| `Just ToolChoiceNone`     | Disable tool calling for this request. Anthropic: sends `tool_choice: {"type":"none"}` and keeps `tools`. |
| `Just ToolChoiceRequired` | Model must call some tool.                                                |
| `Just (ToolChoiceSpecific "name")` | Model must call this specific tool.                              |

For a deterministic test or a "you must use this tool" turn, set
`ToolChoiceRequired` (or `ToolChoiceSpecific`). On the *follow-up*
turn — once you've fed the tool result back — set the choice to
`Nothing` or `ToolChoiceAuto` so the model can produce a final
answer instead of being forced into another tool call.

## The tool loop

For ordinary agent loops, use `runToolLoop`: it calls the model,
dispatches every `AssistantToolCall`, appends the assistant/tool-result
exchange to the context, and repeats until the model stops asking for
tools, returns an error-shaped response, or the turn budget is spent.

```haskell
dispatcher :: ToolCall -> IO ToolResult
dispatcher tc = case tc ^. #name of
  "get_time" -> do
    now <- getCurrentTime
    pure (toolResultText (Text.pack (iso8601Show now)))
  other ->
    pure (toolResultErrorText ("unknown tool: " <> other))

runConversation :: IO Response
runConversation = do
  let ctx0 =
        contextOf [user "What time is it? Use the tool."]
          & #tools .~ V.singleton getTime
      opts = emptyOptions & #maxTokens .~ Just 1024

  (ctxDone, finalResp) <- runToolLoop 8 dispatcher model ctx0 opts
  -- ctxDone contains only fully resolved tool exchanges. Append the
  -- final assistant message yourself if you want a full transcript:
  let fullTranscript = addResponse finalResp ctxDone
  pure finalResp
```

`runToolLoopWith` is the explicit-registry variant. The same `Options`
are used for every model call, so avoid `ToolChoiceRequired` in a loop
unless exhausting the budget is intended. Unknown tools should be
returned as `toolResultErrorText` so the model can recover in-band.

## The round-trip

The full pattern is two `completeRequest` calls with
`appendToolResult` between them:

```haskell
import Baikai
import Control.Lens ((&), (.~), (^.))
import Data.Generics.Labels ()
import Data.Text qualified as Text
import Data.Vector qualified as V

dispatcher :: ToolCall -> IO ToolResult
dispatcher tc = case tc ^. #name of
  "get_time" -> do
    now <- getCurrentTime
    pure (toolResultText (Text.pack (iso8601Show now)))
  other ->
    pure (toolResultErrorText ("unknown tool: " <> other))

runConversation :: IO Message
runConversation = do
  prompt <- userNow "What time is it?"
  let model = Models.openai_gpt_4o_mini
      ctx0 =
        emptyContext
          & #messages .~ V.singleton prompt
          & #tools .~ V.singleton getTime
      base =
        emptyOptions
          & #maxTokens .~ Just 1024
          & #temperature .~ Just 0.0
      turn1Opts = base & #toolChoice .~ Just ToolChoiceRequired
      turn2Opts = base & #toolChoice .~ Nothing

  -- Turn 1: model emits AssistantToolCall block(s).
  resp1 <- completeRequest model ctx0 turn1Opts

  -- Dispatch the tool calls, build the context for turn 2.
  ctx1 <- appendToolResult ctx0 resp1 dispatcher

  -- Turn 2: model speaks freely; should produce a final answer.
  resp2 <- completeRequest model ctx1 turn2Opts
  pure (responseMessage resp2)
```

`appendToolResult` does three things:

1. Pulls every `AssistantToolCall` block out of `resp1`'s message.
2. Runs your `dispatcher` once per call, collecting rich result content.
3. Returns a new `Context` with `resp1`'s message appended, then
   one `ToolResultMessage` per tool call.

The dispatcher's signature is `ToolCall -> IO ToolResult`. A
`ToolResult` carries a vector of text or image blocks plus an
`isError` flag. The common constructors are:

```haskell
toolResultText :: Text -> ToolResult
toolResultErrorText :: Text -> ToolResult
toolResultImage :: ImageContent -> ToolResult
toolResultBlocks :: Vector ToolResultContent -> Bool -> ToolResult
```

Use `toolResultErrorText` when the tool failed but you want the
model to recover from that failure in the next turn. Any exception
handling, timeouts, or sandboxing remains your responsibility. If
every tool returns one successful text block, `appendToolResultText`
is the shorthand:

```haskell
ctx1 <- appendToolResultText ctx0 resp1 (\_ -> pure "2026-05-14T15:09:00Z")
```

The core helper can carry `ToolResultImage` blocks in the context.
The current Anthropic Messages and OpenAI Chat Completions provider
mappings cannot encode image blocks in tool-result messages, so they
reject such requests with a provider error instead of silently
dropping the image content.

## Inspecting tool calls

`AssistantToolCall` carries a `ToolCall`:

```haskell
data ToolCall = ToolCall
  { id_ :: !Text         -- provider-assigned call id; pair with toolCallId in the result
  , name :: !Text
  , arguments :: !Value  -- parsed JSON, or raw text when the call was cut off
  }
```

Pull them out of a response:

```haskell
let blocks = flattenAssistantBlocks resp
    toolCalls =
      [ tc | AssistantToolCall tc <- V.toList blocks ]
```

### Cut-off tool calls

A model can run out of output budget in the middle of a tool call's
arguments. baikai keeps what it got rather than inventing something
well-formed: `arguments` is then a bare JSON **string** holding the raw
text, `isCutOffToolCall` is `True`, and the response's `stopReason` is
`Length`.

```haskell
case [tc | AssistantToolCall tc <- V.toList (flattenAssistantBlocks resp)
         , isCutOffToolCall tc] of
  []  -> dispatchNormally resp
  cut -> putStrLn ("truncated: " <> show (map name cut) <> " — raise maxTokens")
```

Such a call is **never dispatched**. `runToolLoop` stops and hands back
the response with its tool calls intact, so you can raise `maxTokens` and
retry; `appendToolResult`, the by-hand round trip, appends a
`ToolResultMessage` with `isError = True` explaining why instead of
calling your dispatcher. The same representation appears at every layer —
both provider assemblers and the stream reassembler produce it through
one function, `toolArgumentsFromText` — so the check means the same thing
wherever you make it.

## Streaming tool calls

When you call `streamRequest`, tool calls show up as
`ToolCallStart` → `ToolCallDelta`* → `ToolCallEnd`. The argument
JSON arrives in chunks; concatenating every `ToolCallDelta.delta`
for a given `contentIndex` yields the argument text. The
`ToolCallEnd.toolCall` field already has it parsed, which is usually all
you need.

Usually, but not always: if the output cap cut the arguments off, the
concatenation is not valid JSON, and `ToolCallEnd.toolCall` then carries
`arguments` as a bare JSON **string** holding the raw partial text —
never an empty object, which would look like a call with no arguments and
dispatch cleanly into the wrong behaviour. Check the response's
`stopReason` for `Length`, or the call itself with `isCutOffToolCall`,
before dispatching anything a stream handed you.

## Caveats

- The model can rewrite tool-result text into prose. Don't assume
  the exact bytes you passed (`"2026-05-14T15:09:00Z"`) survive
  into the final answer — `gpt-4o-mini`, for example, may render
  it as "May 14, 2026 at 15:09 UTC". Assert on substring fragments
  if you need correctness checks.
- Tool-side `cache_control` is wired through on Anthropic. With
  `Options.cacheRetention` set, the provider marks the last tool
  definition — the breakpoint that covers the whole tool block — on hosts
  whose compat record sets `supportsCacheControlOnTools`. There is no API
  for marking individual tools.

## Responses reasoning continuation

GPT-6 Astra uses the native Responses provider. Register
`Baikai.Provider.OpenAI.Responses` before selecting `openai_gpt_6_astra`.
`runToolLoop` preserves the returned reasoning items and sends tool results with
matching function `call_id` values. The provider sends full history with
`store=false`; it does not require a server-stored conversation.

Keep `ThinkingContent.replayState` unchanged even when its visible summary is
empty. JSON persistence retains the opaque items, including unknown fields.
Replay is scoped to the same API and model; another provider rejects it rather
than treating it as an Anthropic signature. Image tool results, stop sequences,
seed and frequency/presence penalties are currently rejected by the Responses
mapper. Incomplete function arguments are never executed by `runToolLoop`.

## Fable 5.1 history and tool choice

Use `ToolChoiceAuto` (or leave the option unset) for Fable 5.1 tool loops.
`ToolChoiceNone` disables tools for that request. Required and named choices
fail locally with `InvalidRequest`; Baikai does not weaken them to automatic
choice. Other generations use their own catalog capability.

`runToolLoop` and `appendToolResult` retain signed thinking, including empty
summaries, redacted payloads and the ordering of earlier messages. Retain these
blocks unchanged when persisting the message vector. The visible summary is
not the continuation state and is not a signal that reasoning was absent.

Fable 5.1 binds thinking to the preceding system prompt, tool definitions and
messages. Rewriting that prefix, truncating history or switching models is a
caller-owned migration decision; the stateless adapter cannot detect arbitrary
past edits. Follow the provider's [history migration guidance](https://platform.claude.com/docs/en/models/fable-5-1/migration-guide).
A rejected signature remains a classified provider error. Baikai does not
repair or retry history automatically, or request summaries to reconstruct
opaque state.

## Asynchronous tool results

Use `baikai 0.12.0.0` with `baikai-claude 0.8.0.0`.

A tool that takes minutes, such as a test suite or a build, normally holds
the whole conversation: the loop waits for it before sending the result.
On Claude Messages models that support *async tools*, a slow call can
instead be answered at once with a *running result*, and its final
result, the *late result*, is sent in a later turn. Meanwhile Claude
keeps working, ends its turn, or calls Claude's built-in `wait` tool to
pause until something arrives.

Only models whose catalog record has `supportsAsyncTools` accept this. As
of 2026-12-26 those are Fable 5.2, 5.1 and 5; Opus 5.6, 5.5, 5 and 4.8;
Sonnet 5.6, 5.5 and 5; and Haiku 5.5. Every other model, the OpenAI Chat and
Responses providers, and both CLI providers refuse a declared wait tool
or async history locally with `InvalidRequest`, before credentials or the
network are used.

### Declare the wait tool

Set `Context.waitTool` from the **first** request of the conversation and
keep it on every later one. Anthropic requires it whenever a running or
late result is in the history. Adding it partway through changes the
cached prefix and the model's preserved thinking.

```haskell
let ctx0 =
      contextOf [user "Run the tests, then tell me which test failed."]
        & #tools .~ V.singleton runTests
        & #waitTool .~ Just (WaitTool (Just 600))
```

`WaitTool (Just n)` tells the model that one wait lasts at most `n`
seconds, from 1 to 86400. `defaultWaitTool` sets no limit. Anthropic tells
the model the value but does not enforce it. The loop below uses it to
bound how long it holds. A caller tool named `wait` cannot be declared
alongside the wait tool.

### The dispatcher contract

`runAsyncToolLoop` takes a dispatcher that returns an `AsyncDispatch`:

```haskell
dispatcher :: ToolCall -> IO AsyncDispatch
dispatcher tc = case tc ^. #name of
  "run_tests" ->
    pure $
      DispatchStarted
        (toolResultRunningText "Started job 12. The tests are still running.")
        (runSuite >>= pure . toolResultText)
  other -> pure (DispatchFinished (toolResultErrorText ("unknown tool: " <> other)))

main = do
  out <- runAsyncToolLoop 8 dispatcher model ctx0 opts
  print (out ^. #loopResponse . #message . #stopReason)
  -- Close out any call the loop stopped before it finished.
  let closed = foldl (\c tc -> addMessage (toolResultFromCall tc toolResultStopped) c) (out ^. #loopContext) (out ^. #abandonedCalls)
  ...
```

`DispatchFinished` behaves like `runToolLoop`'s result. `DispatchStarted
note complete` sends `note` as the call's running result and runs
`complete` on a worker thread. Its result is sent later as the call's
final result. A synchronous exception from the dispatcher or a worker
becomes a final error result that carries the exception text.

### What the loop does

After a response that calls tools, the loop dispatches every call except
`wait`, in order, and then answers each `wait` call:

- If `wait` is the only call and work is running, the loop *holds* its
  answer. It waits until a final result arrives or until the shortest of
  these elapses: the call's `timeout_seconds`, `WaitTool.maxWaitSeconds`,
  and 600 seconds.
- If the same response also calls another tool, `wait` is answered at
  once, as Anthropic requires.
- The answer is `A result arrived.` when a late result goes with it,
  `No news. The wait ended after N seconds.` when work is still running,
  and `No call is running.` otherwise.

The loop then appends every late result that has arrived. The exception
is a call started in this same turn: its late result waits for the next
turn, because Anthropic needs a model response between two results for
one call. All of these are tool-result messages, which Anthropic merges
into one user turn.

When Claude ends its turn while work runs, the loop waits for the next
late result. It waits at most 600 seconds, or `maxWaitSeconds` if that is
smaller, and then sends what arrived as the next user turn.

The loop stops on any of these: an error-shaped response, a cut-off call,
an exhausted budget, a turn that ends with nothing running, or that wait
elapsing. Each model call counts toward the budget. The returned
`loopContext` holds only resolved exchanges, as with `runToolLoop`, and
`loopResponse` is not appended to it.

On every exit, including an asynchronous exception in the caller, the
loop kills its unfinished workers. It returns their calls in
`abandonedCalls`. Claude still expects a final result for each of them,
so close each one with `toolResultStopped` before you continue the
conversation. That result is a final failed result whose text ends with
Anthropic's sentence `This tool call was stopped before it finished. Its
outcome is unknown.`

The loop never sends a second running result for a call; Anthropic calls
that a progress update. To send progress updates, drive the turns by
hand: build results with `toolResultRunningText` (running) and
`toolResultText` or `toolResultErrorText` (final), and append them with
`toolResultFromCall`.

### Rules the Claude adapter enforces locally

The Claude Messages adapter refuses each of these with `InvalidRequest`
before credentials are read or a request is sent. The message names the
offending `messages[i]` where there is one.

- A wait tool or async history on a model without `supportsAsyncTools`.
- A running result, or a second result for one call, without
  `Context.waitTool`.
- A caller tool named `wait` alongside the wait tool.
- A running result for a call that is not to a tool in `Context.tools`.
  This includes the `wait` call itself.
- A running result with `isError = True`. Anthropic refuses `status`
  together with `is_error`.
- Any result after a call's final result.
- Two results for one call with no assistant message between them.
- A tool result that follows a user message in the same run of user
  messages. Anthropic merges that run and requires tool results first.

On the wire, a running result is
`{"type": "tool_result", "tool_use_id": ..., "status": "running", "content": ...}`
with no `is_error`. The wait tool is appended after your tools as
`{"type": "wait_20261101", "name": "wait", "max_wait_seconds": ...}`.
With `cacheRetention` set, the tool cache breakpoint lands on the wait
tool, so it covers your tools as well.

### Costs and history

Keep the history append-only. The call, its running result and the
tool's definition must stay in every later request while a later result
of the call is in the history. Editing earlier turns also invalidates
the model's signed thinking. Anthropic adds reference text about async
calls to the request, and it is billed as input tokens. There is no new
stop reason or usage field. Batches, compaction, server tools, MCP
connector tools and Anthropic-schema tools cannot be async.
