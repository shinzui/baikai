# Plan 108 live smoke

Run on 2026-12-19 from `/Users/shinzui/Keikaku/bokuno/baikai` against
`https://api.anthropic.com/v1/messages`. baikai sends `anthropic-version: 2026-10-21`. The
summaries hold no message text, thinking text or credentials.

## Milestone 5: asynchronous tool loop

```bash
cabal test baikai-smoke:baikai-smoke --test-options='--case async-haiku55-loop --require-keys'
cabal test baikai-smoke:baikai-smoke --test-options='--case async-fable52-loop --require-keys'
```

| Case | Model | Thinking | Calls | Tool calls in order | Wait called | Abandoned | Cost (USD) | Status |
|---|---|---|---|---|---|---|---|---|
| `async-haiku55-loop` | `claude-haiku-5-5` | low | 3 | `run_tests`, `wait`, none | yes | 0 | 0.000307 | passed |
| `async-fable52-loop` | `claude-fable-5-2` | high | 3 | `run_tests`, `wait`, none | yes | 0 | 0.022816 | passed |

In both cases `running_then_final` is true (the saved context holds one running result and
one later final result for the same call), `end_turn_before_late_result` is false, and the
final answer named the failing test. The full summaries are
[2026-12-19-async-haiku55-loop.json](2026-12-19-async-haiku55-loop.json) and
[2026-12-19-async-fable52-loop.json](2026-12-19-async-fable52-loop.json).

## API version 2026-10-21: sampling dropped and recorded

Run from `cabal repl baikai-smoke:baikai-smoke` with `:module *ThinkingSmoke`, calling the
cases of `baikai-smoke/test/ThinkingSmoke.hs` directly, because the ordinary smoke run has no
selector for them. Each sets `temperature`, which `2026-10-21` rejects with a 400 on every
model, so a passing call shows the adapter left it out.

| Case | Model | Result |
|---|---|---|
| `runAnthropicSamplingCase` (temperature 0.2) | `claude-sonnet-4-6` | ok |
| `runAnthropicSamplingCase` (temperature 0.2) | `claude-haiku-4-5` | ok |
| `runAnthropicSamplingCase` (temperature 0.2) | `claude-sonnet-5` | ok |
| `runAnthropicCase` (budget thinking, temperature 1.0, signed replay) | `claude-haiku-4-5` | ok, replay accepted |
| `runAnthropicCase` (budget thinking, temperature 1.0, signed replay) | `claude-sonnet-4-5` | HTTP 404, model retired 2026-11-30 |

Sonnet 4.6 and Haiku 4.5 accepted sampling under `2023-06-01`, so they are the models whose
behaviour changed. The Sonnet 4.5 404 is unrelated to this plan: Anthropic retired
`claude-sonnet-4-5` on 2026-11-30, while `baikai/data/models/anthropic.json` and the
`claude-sonnet-4-5-thinking-budget` case in the ordinary smoke run still name it.
