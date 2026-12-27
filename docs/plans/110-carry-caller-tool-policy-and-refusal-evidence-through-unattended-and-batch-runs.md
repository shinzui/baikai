---
id: 110
slug: carry-caller-tool-policy-and-refusal-evidence-through-unattended-and-batch-runs
title: "Carry caller tool policy and refusal evidence through unattended and batch runs"
kind: exec-plan
created_at: 2026-12-27T02:55:05Z
intention: "intention_01matppbm0ek2te8mvzf7nhx34"
provenance:
  created_by:
    model: "gpt-6.3-astra"
    harness: "codex-cli"
    at: 2026-12-27T02:55:05Z
  reviews:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T04:19:10Z
      verdict: "changes-requested"
      note: "Close the raw batch settings bypass, protect unattended error evidence, preserve blocks on timeout, model incomplete Codex IDs and test stock reviewed dispatch."
  revisions:
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T04:48:18Z
      mode: "update"
      note: "Require typed Claude settings, safe failure evidence, retained Codex blocks on timeout, partial exec attribution and native stock batch coverage."
    - model: "gpt-6.3-astra"
      harness: "codex-cli"
      at: 2026-12-27T05:01:25Z
      mode: "implement"
      note: "Implement checked invocation policy, refusal reports, native and consumer probes and migration guidance."
---

# Carry caller tool policy and refusal evidence through unattended and batch runs

This ExecPlan is a living document. The sections Progress, Surprises & Discoveries,
Decision Log, and Outcomes & Retrospective must be kept up to date as work proceeds.
If durable project context changes, update or create ADRs in docs/adr/ in the same change.
Record friction met while implementing in the friction-log bundle as it occurs (see FRICTION.md).


## Purpose / Big Picture

A caller can give one unattended job or batch completion a Claude settings file or reviewed Codex hooks, then ask which tools the provider refused. A successful answer can accompany a blocked operation. For example, an exit-zero Claude run can say “done” while reporting that it refused to write a file. The caller should be able to recover the file name, keep the usage figures and decide whether to accept the work.

The goal is to finish [IR-14](../improvement-requests/carry-caller-supplied-tool-policy-and-refusal-evidence-on-unattended-runs.md). Prove it with recorded output, a fake Claude executable and the real Codex app-server talking to a local model fixture. No provider account or billable call is needed.


## Progress

- [x] Milestone 1 (2026-12-26). Verified Claude denials, partial capture recovery, usage, optional evidence, stream replay and old JSON with GHC 9.12.4. The four offline suites passed (895 core, 563 Claude, 379 OpenAI, 120 agent). The baseline loopback probe passed on Codex 0.180.0.
- [x] Milestone 2 (2026-12-26). Verified typed, ceiling-checked invocation inputs and checked builders. Offline core and adapter suites passed. Agent tests passed after correcting the operator fixture location and rerunning the launch-marker and redaction cases. Exact grants, separate paths and exit-7 diagnostics are covered.
- [x] Milestone 3 (2026-12-26). All four offline suites passed (896 core, 565 Claude, 380 OpenAI, 125 agent). Codex 0.180.0 passed the loopback probe on CLI, stock direct, streaming and scoped paths, including trust bytes, changed declarations, concurrent attribution, process cleanup and fresh retries. Binary replay retained a block on exits 75 and 77. Plain declines retained partial IDs.
- [x] Milestone 4 (2026-12-26). The public consumer passed for Claude, plain exec and reviewed Codex. On GHC 9.12.4 all 1,966 offline tests and the workspace build passed. Codex 0.180.0 passed the final loopback rerun. The documentation suite matched 30 Haskell blocks and resolved one KDL block, with four skips. GHCi checked both guide examples. IR-14, migration notes and the three validated bundles record source behavior and pending release work.


## Surprises & Discoveries

The review on 2026-12-26 found three places where existing behavior affects the design. In `baikai-agent/src/Baikai/Agent/Run.hs`, `evidenceStatus` copies the tail of stderr into a failed run's record. In `baikai-agent/src/Baikai/Agent/Cli.hs`, the timeout around the reviewed launch returns only `Nothing`, losing any blocks collected inside it. In `baikai/test/fixtures/codex-events.jsonl`, the thread and item have IDs but the turn has none.


## Decision Log

On 2026-12-26, keep the policy file selection local to one invocation. Only an operator or embedding program can select it. Default to denying Claude settings because they can run arbitrary hooks. Keep already reviewed Codex hooks available by default to preserve the shipped workflow, with an independent operator switch to disable them. Native review remains mandatory.

On 2026-12-26, separate a provider's report of blocked tools from its evidence that a turn completed. This lets a consumer reject a denial on a successful turn and require stronger proof for migrations. Keep both facts available when optional model-call logging is off.

On 2026-12-26, reuse the reviewed Codex thread for all policy-bearing Codex calls. The normal command-line event stream can omit a denial entirely. Do not infer a command from a hook identifier, use the global trust bypass, translate vendor rules or add per-run Codex rules files.

On 2026-12-26, reserve Claude settings for the typed input on both surfaces. Even a single raw flag could otherwise bypass the permission check and the protection for private diagnostics. Keep the original captured bytes available to the caller.

On 2026-12-26, keep all three IDs mandatory for reviewed Codex events. Give plain exec declines a separate representation so missing IDs never erase a refusal or weaken reviewed event matching.

On 2026-12-26, keep the legacy reviewed projections conservative. Their return type can represent hook blocks but cannot describe a declined item. They continue to return an error on a decline. The detailed API and stock responses preserve both the answer and the decline.


## Outcomes & Retrospective

[IR-14](../improvement-requests/carry-caller-supplied-tool-policy-and-refusal-evidence-on-unattended-runs.md) now links all six source acceptance criteria to their checks. The key distinction was visible in both fixtures. Claude could omit the denial field while still supplying an answer, and Codex could block a command while completing the turn. The consumer made both decisions from public response fields without parsing either vendor's output.

The strong checks run independently of answer selection. A malformed reviewed item after a matched block leaves that block visible on failure. A new plain exec turn cannot borrow an earlier turn's answer for migration. The binary tests also distinguish private raw diagnostics from sanitized evidence.

The workspace built with tests enabled. GHCi 9.12.4 in `baikai-smoke:doc-shapes` resolved the new fields and compiled the two guide examples. Excerpts with record context and line wrapping elided follow.

```text
ghci> :info Baikai.ToolPolicy.ToolReport
data Baikai.ToolPolicy.ToolReport = Baikai.ToolPolicy.ToolReport
  { Baikai.ToolPolicy.refusals :: !Baikai.ToolPolicy.RefusalReport,
    Baikai.ToolPolicy.completion :: !Baikai.ToolPolicy.CompletionReport }
ghci> :info Baikai.Response.toolReport
Baikai.Response.toolReport :: !Baikai.ToolPolicy.ToolReport
ghci> :info Baikai.Agent.policyInput
Baikai.Agent.policyInput :: !(Maybe Baikai.ToolPolicy.AgentPolicyInput)
ghci> :t runClaude
runClaude :: FilePath -> Model -> Context -> Options -> IO Response
ghci> :t ordinary
ordinary :: Response -> Bool
ghci> :t migration
migration :: Response -> Bool
```

[ADR 0012](../adr/0012-the-unattended-policy-ceiling-gates-every-repository-settable-field.md) records file authority and [ADR 0034](../adr/0034-tool-refusals-are-independent-of-completion.md) records the separation of observations. The friction-log query returned no entries needing triage. Major versions, coordinated package bounds, publication and downstream migration remain separate release work. No live model calls were needed.

## Context and Orientation

The following describes the baseline before implementation.

An unattended job lets a program edit a working tree. A batch completion returns an assistant answer. Both start local programs. A provider is the Baikai adapter for one of those programs. This work leaves interactive terminals and HTTP providers alone. The original unattended work in [plan 50](50-ship-the-baikai-agent-cli-and-prove-the-unattended-fixture.md) and the authority checks in [plan 63](63-close-the-unattended-run-policy-ceiling.md) are in the tree. This is a standalone follow-up.

In `baikai/src/Baikai/Agent.hs`, `AgentSafety` requests authority and `AgentCeiling` limits what the operator permits. The command adapter in `baikai-agent/src/Baikai/Agent/Cli.hs` builds the request, checks it and renders a command. It currently handles `--codex-hooks` separately after rendering. The runner in `baikai-agent/src/Baikai/Agent/Run.hs` owns process output and timeout. Its `runAgentCommand` currently skips observation when no model-call evidence was requested. A nonzero child exit is still an `AgentRunResult`. A timeout carries partial output in `AgentTimedOut`.

The batch adapters in `baikai-claude/src/Baikai/Provider/Claude/Cli.hs` and `baikai-openai/src/Baikai/Provider/OpenAI/Cli.hs` return `Baikai.Response.Response`. The shared parser in `baikai/src/Baikai/Provider/Cli/Internal.hs` reads a Claude object or selects the first result in an event array. It drops `permission_denials`. The Claude adapter also discards stdout on nonzero exit. The Codex parser reads JSONL, one JSON value per line, and tolerates broken lines. Those choices hide information a migration needs.

The status paragraph in IR-14 predates some deliveries. `CHANGELOG.md`, [CAP-34](../capabilities/reviewed-codex-batch-hooks.md) and [CAP-35](../capabilities/reviewed-codex-agent-hooks.md) record the scoped batch API in `baikai-openai 0.7.4.0` and review command in `baikai-agent 0.3.0.0`. Codex's app-server is a local process exchanging JSON messages over pipes. A thread holds one session's configuration. A turn is one prompt and the resulting actions and answer. A synchronous `PreToolUse` hook runs before a tool and can block it. The separate review command presents the declaration before the operator grants trust. The existing loopback probe, including its optional Baikai binary checks, passed during planning on installed Codex 0.180.0. It does not exercise Baikai's Haskell batch entry point.

The downstream contract comes from [the consumer plan](mori://shinzui/seihou/plans/127-let-callers-supply-tool-policy-for-batch-blueprint-runs-and-migrations) and [the consumer CLI package](mori://shinzui/seihou/packages/seihou-cli). Its `registerValidatedCli` launches processes and rebuilds responses with zero usage. Its `AgentMigrationProtocol` distinguishes an ordinary run from a migration, where incomplete output could certify an unfinished edit. Milestone 4 spells out both decisions. No external checkout is required.

### Architecture decisions

[ADR 0001](../adr/0001-architecture-decision-record-convention.md) keeps decisions in numbered Markdown files indexed in `docs/adr/README.md`. The repository manifest still has no profiled decision bundle.

[ADR 0012](../adr/0012-the-unattended-policy-ceiling-gates-every-repository-settable-field.md) treats tool names as grants and confines operator policy to a file outside the repository. [ADR 0005](../adr/0005-what-baikai-deliberately-does-not-do.md) leaves acceptance, retries and receipts to the caller. [ADR 0013](../adr/0013-library-code-never-calls-exitfailure.md) reserves process exit for the command adapter. [ADR 0011](../adr/0011-core-owns-transport-failure-classification.md) concerns transport and model errors. A tool denial can accompany success and does not belong in the content-filter category.

[ADR 0002](../adr/0002-requested-translated-observed-are-never-collapsed.md) and [ADR 0003](../adr/0003-the-adapter-owns-the-translation-description.md) keep requests separate from observations and put translation in the adapter. [ADR 0004](../adr/0004-two-digests-commitment-and-configuration.md) protects existing evidence digest inputs. [ADR 0014](../adr/0014-strict-evidence-means-a-record-exists.md) requires an actual model-call record for strict evidence. A refusal report cannot satisfy it. [ADR 0027](../adr/0027-structured-answer-evidence-is-content.md) establishes named full-response persistence. Keep the new facts on the response, outside assistant history.

[ADR 0006](../adr/0006-a-process-spawning-executable-ships-on-the-threaded-runtime.md), [ADR 0007](../adr/0007-text-crossing-a-process-boundary-is-encoded-explicitly.md) and [ADR 0026](../adr/0026-batch-cli-cancellation-owns-process-groups-and-reader-workers.md) require a threaded executable, explicit UTF-8 and cleanup of owned processes and readers before cancellation returns. [ADR 0030](../adr/0030-codex-completed-messages-replace-the-final-answer.md) preserves only the last completed Codex answer. [ADR 0017](../adr/0017-a-documented-example-compiles-in-the-test-suite.md) requires executable checks for documented examples.

## Plan of Work

### Milestone 1. Return usable provider facts even when a call fails

Start with a failing public test in `baikai-claude/test/CliEvidenceSpec.hs`. A fake executable prints the following sanitized shape and exits zero. Use the existing `CliProcessFixture` helper in `baikai-claude/test/CliProcessFixture.hs`. Register `claudeCliProvider` in a fresh `newProviderRegistryFrom` and call `completeRequestWith`. Expect “done”, a successful response, usage and an ordered refusal with the exact target. Repeat with evidence off and on. Implement this case through the public response before broadening the parser.

```json
{"type":"result","subtype":"success","result":"done","is_error":false,"session_id":"fixture","usage":{"input_tokens":3,"output_tokens":2},"permission_denials":[{"tool_name":"Bash","tool_input":{"command":"echo a,b"}}]}
```

Create `baikai/src/Baikai/ToolPolicy.hs` for the types below, expose it in `baikai/baikai.cabal` and export the result vocabulary through `baikai/src/Baikai.hs`. Give `Response` in `baikai/src/Baikai/Response.hs`, `AgentRunResult` and `AgentTimedOut` a `toolReport`. Initialize every constructor, including `emptyResponse`, `errorResponse` and `agentRunResult`, with unavailable facts unless real observations exist. Update explicit record and positional uses across the workspace. Carry the report on success and error terminals in `baikai/src/Baikai/Stream/Event.hs` and through `eventsFor`, `TerminalSeen` and `finalizeState` in `baikai/src/Baikai/Stream.hs`. These events replay a completed subprocess call to stream consumers. Preserve it through `baikai/src/Baikai/Response/JSON.hs` and event JSON, accepting old documents with no field. Test both directions in `baikai/test/StreamSpec.hs` and `baikai/test/DataContentSpec.hs`. Omit default metadata from old encodings where needed to preserve existing output.

Decode the Claude document once in `baikai/src/Baikai/Provider/Cli/Internal.hs`. Return the report independently of success parsing so a missing answer or schema failure cannot erase a denial. Keep `decodeClaudeCliResult` as a projection. Scan every event in order, including events before the result. Preserve repetitions. Extract only nonblank `tool_name`, `tool_input.command` or `tool_input.file_path`. Retain an unattributed entry for a denial with unknown details. An explicit empty terminal array with no other denials is a reported empty list. Missing or null evidence alone is unavailable. A malformed non-null denial field still signals a refusal to the ordinary consumer. Retain it as unspecified and mark coverage incomplete. A missing terminal array cannot erase earlier entries or certify a clean run.

Track terminal facts separately. For Claude require a final result object with explicit `type=result`, `subtype=success`, `is_error=false`, nonblank text and no malformed, error or failed earlier events for positive completion. For ordinary use, accept the last object with a text result in the final position even if it omits type, subtype or `is_error`. Preserve explicit errors. Keep an array with no result body or result event as a decode error. Never fall back from an invalid final answer to a successful earlier one. Never manufacture a success indicator from an omitted field. Keep the stock answer, structured output, session and usage behavior for well-formed responses. In `runClaudeCli` attach the report to both success and failure, including parseable nonzero output. Preserve the process error and flag rejection precedence. Keep failure classification separate from the diagnostic text so milestone 2 can protect private settings without losing the error category or exit code.

In `runAgentCommand` collect observations from captured Claude JSON before the evidence opt-in branch. Reuse them for `observeToolOutput`. Keep existing stdout bytes, tee behavior, exit status and truncation indicators. Text or inherited output supplies no refusal report. Truncation, invalid JSON and timeout cannot produce a clean report. Retain any recoverable denials as incomplete. Extend `resultJson` and the timeout envelope in `baikai-agent/src/Baikai/Agent/Cli.hs`. Exercise the recorded `baikai/test/fixtures/claude-cli-result.json` and sanitized denial variants in `baikai/test/CliInternalSpec.hs` and `baikai-agent/test/EvidenceTests.hs`. Run the focused suites below. The same denial must survive direct completion, reassembled streaming and unattended capture without changing the process outcome.

### Milestone 2. Enforce operator choices before starting a provider

Add `policyInput` to `AgentSafety` and `policyPermissions` to `AgentCeiling` in `baikai/src/Baikai/Agent.hs`. Extend `ceilingViolations`, error rendering and the provider render checks. Reject mismatches with the selected provider and the input kind even when the ceiling would also refuse it. Avoid echoing private values. Add `policy.allow-claude-settings` and `policy.allow-codex-hooks` to `agentCeilingConfig` in `baikai-agent/src/Baikai/Agent/Config.hs` and both ceiling displays in the CLI. Neither full access nor permission for raw arguments implies permission for these inputs.

Add `--claude-settings FILE` alongside `--codex-hooks FILE` to `agent run` only. Reject both together. Resolve a relative invocation path against the caller's directory before switching to the job directory. Preserve the named file's parent, including symlinks. Check the kind and permissions before file access. Reject empty paths, embedded NULs, inline JSON and missing or unreadable files before launching. For pure library renderers require an absolute path, with an exported IO helper for resolving and checking it. Run that helper in the CLI and batch provider, and document it for callers assembling a command themselves. Do not parse, copy or fingerprint Claude settings. Never select a file through repository configuration, environment or `--set`. Attach the selection to the request before `ceilingGuard`. Split dispatch before `renderJobCommand` so the reviewed route never needs a dummy `codex exec` command. Preserve environment, working directory, timeout, output limits and existing evidence-option checks.

In `baikai-claude/src/Baikai/Provider/Claude/Agent.hs` and `baikai-claude/src/Baikai/Provider/Claude/Cli.hs` share one renderer for settings and grants. Pass `--settings` and the absolute named path as two arguments. Emit one `--allowedTools` followed by a separate argument per grant. Reject blank or option-like grants that would become flags. Preserve each `--add-dir`, the unattended prompt on stdin and the batch prompt after `--`. Offer typed batch grants so consumers can use this renderer.

Reserve `--settings` for the typed renderer. Reject even one raw `--settings FILE` or `--settings=FILE` in unattended `providerArgs` or the `extraArgs` of `ClaudeAgentConfig` or `ClaudeCliConfig`, with or without a typed file and regardless of permissions. Check the raw option lists before file access, rendering or version probing. In `agent show`, check the real arguments before replacing them with redacted placeholders for display. Leave prompt text and generated argument values alone. Reject conflicting output or grant overrides when structured options own them. Reject the hook-trust bypass in ordinary Codex launches too. Cover both split and equals flag spellings. Keep unrelated legacy raw options subject to their existing authority checks.

When a Claude settings file is selected, use a fixed diagnostic for provider failures in `runClaudeCli` and pass the policy selection from `buildEvidence` to `evidenceStatus` in `baikai-agent/src/Baikai/Agent/Run.hs`. Preserve the error category, exit code and any refusal report. Never copy stderr, echoed result text or parser excerpts into error summaries, model-call records or traces for these failures. Keep raw captured streams and tee output unchanged. Retain the bounded `stderrTail` behavior for policy-free jobs.

In `baikai-agent/test/EvidenceTests.hs` and `baikai-claude/test/CliEvidenceSpec.hs`, have the fake Claude echo a unique settings value on stderr, emit a parseable denial on stdout and exit 7. Assert that the unattended capture contains the original bytes, both reports retain the denial and both failure records omit the value. Repeat without settings to verify the existing bounded diagnostic.

Use the checked batch configuration described below. In this milestone route the existing unattended Codex flag through the new check. Until milestone 3 connects the stock batch provider, explicitly reject its typed hook input before launch. Test both wrong-provider directions at both entry points with fake programs that touch a launch marker even on a version probe. Exercise a disallowed input, a repository attempting to lift the ceiling, a settings path with spaces outside the job directory, two grants including `Bash(echo a,b)`, a subsequent run with no file and a dash-leading prompt. Pin exact arguments and absence of a launch on rejection in `baikai/test/AgentSpec.hs`, `baikai-agent/test/ConfigTests.hs`, `baikai-agent/test/CliTests.hs`, `baikai-agent/test/BinaryTests.hs`, `baikai-claude/test/Main.hs` and `baikai-openai/test/Main.hs`. Run the focused suites. The CLI must exit 77 for policy refusal and leave the marker absent.

### Milestone 3. Exercise each Codex transport through public calls

In `baikai-openai/src/Baikai/Provider/OpenAI/Agent.hs` refuse any file on the ordinary `codexAgentCommand` path. Add `runCodexAgentWithPolicy` taking an `AgentCeiling`, `CodexAgentConfig` and `AgentRunRequest`. Check the request, read the selected file once via `parseCodexHooks`, and share the checked turn implementation with `runCodexAgentWithHooks`. Call the new function from the CLI using `codexConfigFor`. Keep the existing parsed-hook API for callers that already hold those declarations. Reject competing sources. In `baikai-openai/src/Baikai/Provider/OpenAI/Cli.hs` use `withReviewedCodexCli` and the detailed variant of `completeReviewedCodexCli` for a configured hook file. Retain the scoped API so a caller can prepare its workspace after review and before the turn. Share the same result conversion between routes. Keep the ephemeral session, sandbox, requested writable roots, model, effort, schema and supported skills override. Reject incompatible raw arguments before launch. Never fall back to plain execution.

In `baikai-openai/src/Baikai/Provider/OpenAI/ReviewedHooks.hs` and `baikai-openai/src/Baikai/Provider/OpenAI/HookEvidence.hs`, preserve exact declaration matching against `hooks/list` on the active thread before `turn/start`. Refuse missing, duplicate, disabled, asynchronous, changed or untrusted gates. Only explicit terminal confirmation during standalone review can change trust. Keep delegation disabled and one turn per checked thread. Match starts and completions using thread, turn and opaque run ID, including events arriving before the start reply. Ignore unrelated threads. A blocked completion yields a refusal even with a successful final message. A declined command or file item is also a refusal, distinct from a command that executed and failed. Preserve the native IDs without inventing a tool, command or path. Preserve `CodexHookTurn.blockedHooks` and the CLI's `blockedHooks` JSON field for existing users. Keep incomplete streams, failed or stopped gates, malformed events and unmatched starts as errors. Retain previously seen denials in the detailed result. A completed, checked turn with balanced events can report zero blocks. This says nothing about calls the provider did not expose.

Move the reviewed job timeout from `execute` in `baikai-agent/src/Baikai/Agent/Cli.hs` into `runCodexAgentWithPolicy`. Move the existing `timeoutMicros` conversion to `baikai/src/Baikai/Agent.hs` and re-export it from `Baikai.Agent.Run` so both runners share the same limits without a package cycle. Allocate a per-invocation accumulator outside the timed region, then apply the job timeout once around app-server startup, review checks and the turn. Record each validated refusal as it is matched to this thread and turn, before waiting for another frame. Keep the accumulator through process cleanup. On deadline expiry return a distinct timeout failure with `Incomplete` observations in order and `Unconfirmed` completion. Include the report and any observed `blockedHooks` in the CLI failure envelope. Propagate external cancellation after cleanup. Only the job's own deadline maps to exit 75.

For ordinary `codex exec --json`, extend the existing streaming fold in `baikai/src/Baikai/Provider/Cli/Internal.hs`. Observe explicit permission denials and declined items if present. Silence is unavailable for hook refusals. Independently track a well-formed `turn.completed`, completed assistant text, malformed lines, provider or item errors, failed turns and failed items. Preserve the last completed answer and ordinary best-effort behavior. A failed item disqualifies a strict plain-exec migration without becoming a denial. Attach facts to both outcomes in `consume` and reuse the fold for captured unattended JSON. Avoid retaining the transcript.

In `baikai/test/CliInternalSpec.hs` insert a declined command item before the answer in `baikai/test/fixtures/codex-events.jsonl` using a test-local copy. Expect one `ExecDeclinedItem` with the observed thread and item IDs and no turn ID. Repeat without a thread-start event or item IDs. Both cases produce `Incomplete` with the refusal, leave the answer intact and fail migration acceptance. Round-trip both reports through response and event JSON. A missing ID on a reviewed frame remains a protocol error.

Start with `baikai-openai/test/HookEvidenceSpec.hs` and extend its fake app-server replay using sanitized native inventory, start, completion and turn frames. Run the same frames through the unattended, stock batch and scoped batch routes. In `baikai-agent/test/BinaryTests.hs` make the fake server send a matched blocked completion and then stall before the terminal frame. Verify exit 75, the exact block in both JSON fields, incomplete coverage and no confirmed completion. Repeat with a broken stream instead of a stall and expect exit 77 with the same partial report.

Add a small threaded test driver in `baikai-smoke/tool-policy/Main.hs`, declared as `executable tool-policy-probe` in `baikai-smoke/baikai-smoke.cabal`. Support `batch stock DIR FILE` and `batch scoped DIR FILE` and return machine-readable results. For `stock`, set the working directory and `policyInput = Just (CodexHooksFile file)` on `defaultCodexCliConfig`, register `codexCliProvider` in a fresh `newProviderRegistryFrom` and call `completeRequestWith`. Repeat with `streamRequestWith` and the `reassembleResponse` fold using a fresh registry and thread. For `scoped`, open `withReviewedCodexCli` with the parsed declarations, record callback entry and invoke the detailed completion there. Compare the final answer, completion status and refusal details within each run. Concurrent runs must have distinct thread IDs.

Extend `scripts/probe-codex-hook-policy.py` with `--batch-probe` to run it alongside `--baikai` using the existing temporary home and local server. Use the native command below to exercise the unattended CLI and both batch variants against the same scenarios. Verify all three refuse before any model request on changed trust, leave trust unchanged during runs, isolate concurrent thread IDs, stop owned processes on cancellation and succeed on an explicit fresh retry. Use a delayed local response and a bounded timeout inside the driver to exercise cancellation during the call. Check cleanup with the existing approach in `baikai-openai/test/CliCancellationSpec.hs`. Never signal unrelated processes.

### Milestone 4. Prove a consumer can drop its private adapter

Add an offline `consumer` mode to `baikai-smoke/tool-policy/Main.hs`. Use only public imports, temporary fake executables and fresh registries. Do not parse vendor output in the consumer, install a replacement handler, or change another checkout. Test the following decisions on the responses, including nonzero processes, using the command below.

An ordinary run rejects any refusal in either `Reported` or `Incomplete`, including a declined item with no IDs, then provider errors or blank answers. It can accept a usable answer when the provider omitted refusal evidence. In particular a Claude object or terminal object in a nonempty array may omit type, subtype, `is_error` or denials. A migration additionally needs an explicit successful terminal result, no broken or failed events and a nonblank answer. Claude needs a positively empty terminal denial array. Plain Codex needs a clean JSONL stream containing a completed assistant item and `turn.completed`. Reject a malformed nonblank line, missing required event or item fields, `error`, `turn.failed`, a permission denial, or a failed or declined item, even alongside an answer. Reviewed Codex needs the checked completed turn with no blocks. An ordinary command exiting 7 in that reviewed turn remains distinct from a hook failure. Accept unknown extra fields. Check an earlier denial followed by a clean result, missing evidence, a clean run and a failed run for each applicable transport.

Compare a policy-free Claude call to one with settings using the same recorded usage and session. Both must keep those observations and produce a subprocess record on request. Check that a private sentinel in the settings and unrelated tool input never appears in the new report, error summaries, serialized model-call evidence or traces. Check the failure case with the fake provider echoing the sentinel. Inspect the evidence field separately from the raw output fields in the CLI envelope. The caller receives command or path details in its explicit results and must protect them as sensitive. Preserve the existing captured stdout and stderr contract.

Update `README.md`, `docs/user/cli-providers.md`, `docs/user/unattended-agent-runs.md`, `docs/capabilities/subscription-cli-backends.md`, `docs/capabilities/unattended-agent-runs.md`, `docs/capabilities/baikai-agent-command.md`, `docs/capabilities/reviewed-codex-agent-hooks.md` and `docs/capabilities/reviewed-codex-batch-hooks.md` where affected. Correct the joined-grants claim. Show how to migrate raw batch `--settings` to the typed input with explicit permission. Explain partial IDs on plain Codex and how to inspect blocks after a reviewed timeout. Show a Claude job with `output "capture"`, `output-format "json"`, operator opt-in and `--claude-settings FILE --json`. Explain that the outer JSON switch alone does not change the child's output. Show review, changed-declaration rejection, the limits of native attribution and how to interpret both report fields. Explain that review covers the hook declaration, not the contents of an external script. A Codex hook can block a command but cannot approve it. A Codex allow rule would change sandbox authority. Keep policy files, receipts and their digests with the caller.

Update changed examples and their compiled twins under `baikai-smoke/doc-shapes/Shape/`, bundle timestamps and logs in `docs/user/log.md`, `docs/capabilities/log.md` and `docs/improvement-requests/log.md`. Record API migration instructions in `CHANGELOG.md`. Update the linked IR-14 with this plan and evidence for all six criteria. Distinguish verified source behavior from package publication and downstream rollout. Record outstanding release work explicitly. Do not publish packages or claim downstream adoption during this plan. Review durable changes against ADR 0012 and the existing plain Markdown convention in `docs/adr/README.md`. Run the final checks below before declaring completion.


## Concrete Steps

Run commands from the repository root in the project's development shell with GHC, Cabal, Python 3 and the local validation tools available. Use `nix develop` from the root if needed. The native probe needs POSIX, Codex on PATH and permission to listen on localhost. First establish the existing baseline.

```bash
cabal build baikai-agent:exe:baikai
python3 scripts/probe-codex-hook-policy.py --baikai "$(cabal list-bin baikai-agent:exe:baikai)"
```

Expected baseline excerpts from this checkout follow.

```text
Fresh hook requires review before the first model request.
Reviewed gate blocked the call. Turn completed, marker absent.
Changed hook requires review before another model request.
Fresh thread ran the command and reported exit 7. No hook denial.
Baikai CLI passed review, repeat, modified hook rejection, incomplete evidence, concurrent attribution, exit-7 control and timeout.
```

For milestones 1 through 3, run the affected offline suites after each change. Each suite should report PASS. Use the initial failing public case to distinguish the new behavior from a build that still drops denials.

```bash
env -u ANTHROPIC_KEY -u ANTHROPIC_API_KEY -u OPENAI_KEY -u OPENAI_API_KEY \
  TASTY_NUM_THREADS=1 cabal test baikai:baikai-test baikai-claude:baikai-claude-test \
  baikai-openai:baikai-openai-test baikai-agent:baikai-agent-test --test-show-details=direct
```

After adding the driver and script option in milestone 3, run the extended probe. After milestone 4, run the consumer check. Require zero exits from the checks and separate success lines for stock direct, stock streaming, scoped and consumer scenarios. Print only scenario names and results.

```bash
cabal build baikai-agent:exe:baikai baikai-smoke:exe:tool-policy-probe
python3 scripts/probe-codex-hook-policy.py \
  --baikai "$(cabal list-bin baikai-agent:exe:baikai)" \
  --batch-probe "$(cabal list-bin baikai-smoke:exe:tool-policy-probe)"
cabal run baikai-smoke:exe:tool-policy-probe -- consumer
```

Build all packages to detect public record changes. Run only the named offline documentation suite here. The unfiltered smoke suite can invoke installed coding agents. Resolve names in changed guide examples in the documentation suite's interactive compiler using `:info` with qualified names and record a short transcript.

```bash
cabal build all --enable-tests
cabal test baikai-smoke:doc-shapes --test-show-details=direct
cabal repl baikai-smoke:doc-shapes
```

```text
import qualified Baikai.ToolPolicy
import qualified Baikai.Response
import qualified Baikai.Agent
:info Baikai.ToolPolicy.ToolReport
:info Baikai.Response.toolReport
:info Baikai.Agent.policyInput
:quit
```

Run the documentation checks. Expect no validation errors or whitespace diagnostics.

```bash
mori validate
okf validate docs/capabilities --profile docs/capabilities/profile.dhall --profile-enforce --log-enforce
okf validate docs/user --strict --profile mori/user-documentation-profile.dhall --profile-enforce --log-enforce
okf validate docs/improvement-requests --profile mori/improvement-requests-profile.dhall --profile-enforce
git diff --check
```


## Validation and Acceptance

The proof for IR-14 criteria 1 and 2 is the captured argument vector and the missing launch marker for the wrong provider or a disabled input. Test both raw settings spellings alone and alongside a typed file, with permission disabled and enabled. Require exit 77 for unattended policy rejection and an invalid request for direct and streamed batch dispatch, with no launch marker even when evidence is requested.

Native review failure may start an app-server to inspect trust. For changed declarations require zero additional model requests on the CLI and each batch path, and no callback entry on the scoped path. For a trusted blocking declaration require an unchanged workspace marker, a successful answer, `ReviewedTurnSuccess` and a reported block on every path. A plain exec fallback cannot satisfy these checks.

For criteria 3 and 4, replay Claude Bash and Write denials, absent, empty, malformed and truncated output, and a reviewed Codex block on both surfaces. Check the exact reported command or path, all three IDs for a reviewed block, only the available IDs for a plain exec decline and the unchanged assistant answer on successful calls. Verify that an unrelated hook, a plain command failure and a trust warning create no false denials. A block followed by a timeout or broken stream must survive as `Incomplete [BlockedHook …]` with `Unconfirmed` completion and exit 75 or 77 respectively. Compare trust configuration bytes before and after every ordinary run.

For criteria 5 and 6, the consumer check must demonstrate both decisions on the same Claude response with missing denial evidence. The ordinary rule accepts it and the migration rule rejects it. Both reject a reported block. Both accept an explicit clean success. The guide must show how to obtain exactly those values using tested public names. Record the actual compiler and Codex versions and concise results in Progress when verified.


## Idempotence and Recovery

Use new temporary directories, isolated home and configuration files, fixed fake answers and a fresh registry for every test. Keep the probe's loopback provider and credential-free environment. Never bootstrap approval from an observed hash or write real user trust. On native protocol drift, record the installed version and the first mismatching sanitized frame, reproduce against the supported fixture and keep the gate closed until verified. Never weaken the review check to make a fixture pass.

On interruption, allow the existing process owner to finish cleanup. Treat missing evidence as incomplete, inspect partial edits and retry only by explicit caller action with a fresh thread. A change to the declaration requires another review. Rerun the focused checks and rebuild the binary before repeating native tests. Removing the optional input restores the old policy-free path. Do not silently do so on an error.


## Interfaces and Dependencies

Use the following public vocabulary in `Baikai.ToolPolicy`. The constructors distinguish the scope of an observation from the number of entries. A tool target is the reported command or file path. Codex IDs are opaque values that belong to a single native event.

```haskell
data AgentPolicyInput = ClaudeSettingsFile FilePath | CodexHooksFile FilePath
data PolicyPermissions = PolicyPermissions
  { allowClaudeSettings :: Bool, allowCodexHooks :: Bool }
data ToolTarget = Command Text | FileTarget FilePath
data ToolRefusal
  = RefusedTool (Maybe Text) (Maybe ToolTarget)
  | BlockedHook Text Text Text  -- thread, turn, hook run
  | DeclinedItem Text Text Text -- reviewed thread, turn, item
  | ExecDeclinedItem (Maybe Text) (Maybe Text) (Maybe Text) -- thread, turn, item
data RefusalReport
  = Unavailable | Reported [ToolRefusal] | Incomplete [ToolRefusal]
data CompletionReport
  = Unconfirmed | ClaudeSuccess | CodexExecSuccess | ReviewedTurnSuccess
data ToolReport = ToolReport
  { refusals :: RefusalReport, completion :: CompletionReport }
```

Use `Unavailable` and `Unconfirmed` for an unobserved result. Use `Incomplete` for explicit plain Codex refusals. Encode absent exec IDs as JSON null and decode them as `Nothing`. Never substitute an empty string or a generated ID. A successful terminal event cannot override a process or protocol failure. For Claude keep the terminal success fact separate from the required empty denial array. Use a tagged JSON representation for `toolReport`, with distinct statuses and an ordered array for reported or incomplete observations. Keep the named response and event codecs backward readable. Never add the report to model input, model-call evidence digests or automatic telemetry.

Expose `policyInput :: Maybe AgentPolicyInput` on `AgentSafety`, `ClaudeCliConfig` and `CodexCliConfig`, defaulting to `Nothing`. Give batch configs the same `policyPermissions :: PolicyPermissions` defaults as the operator ceiling. The embedding application owns those permissions. Keep the pure shared provider and permission check separate from file access. Reject invalid configurations in both direct and streamed dispatch before spawning. Make the exported pure batch command builders return `Either AgentRenderError (FilePath, [String])` so callers cannot accidentally render a reviewed request as plain execution. Update `codexCliCommandWith` and all callers together, including `baikai-claude/test/StructuredCliSpec.hs`, `baikai-claude/test/DataInputSpec.hs`, `baikai-openai/test/StructuredCliSpec.hs` and `baikai-openai/test/DataInputSpec.hs`. Keep the stock provider constructors returning `ApiProvider`. Map preflight errors to invalid requests, with the input and provider named.

For reviewed calls add a detailed result alongside the existing scoped functions. Return a `ToolReport` paired with `Either Text CodexHookTurn` so an error can carry partial observations. For the new unattended `runCodexAgentWithPolicy`, pair the report with `Either ReviewedAgentFailure CodexHookTurn`. Define `ReviewedAgentFailure` in `baikai-openai/src/Baikai/Provider/OpenAI/Agent.hs` with distinct constructors for job timeout, configuration error and refusal so the CLI can retain exits 75, 78 and 77 without parsing those messages. Use a separate branch for the app-server before calling the plain command builders. Project the same checked turn into the stock response and unattended report. Keep the existing `Either Text CodexHookTurn` functions as compatibility projections. Use the checked thread and actual observed turn metadata. Preserve the existing refusal of unsupported model-call evidence options for reviewed jobs and reject unsatisfiable strict batch evidence before the turn. Never synthesize an exec argument vector, usage observation or successful call record for an app-server turn.

Use the existing Aeson JSON library, process owner in `baikai/src/Baikai/Provider/Cli/Process/Internal.hs` and local test helpers. No new third-party dependencies or version pins are required. Public record fields and changed command signatures require major-version release preparation. Document migration from tuple destructuring to handling rejection and from explicit constructors to defaults. Coordinate any future package bounds and publication through the repository release workflow.


Revision on 2026-12-26. The review exposed ways to bypass settings checks or lose refusal evidence. The plan now requires typed Claude settings, sanitized failure records, retained blocks on timeout, partial plain Codex attribution and independent tests of stock batch dispatch.
