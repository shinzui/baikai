---
timestamp: "2026-12-27T06:05:18Z"
title: "Unattended coding-agent runs"
type: Capability
description: "Run Claude Code or Codex with no terminal and no human from Haskell: a provider-neutral capability profile, a pure operator ceiling that refuses an over-broad request instead of quietly weakening it, and a runner that delivers the prompt on stdin, bounds captured output, and on timeout interrupts, terminates, then kills the whole process group while keeping what it drained."
generated:
  by: claude-code/opus-5
  at: "2026-08-27T00:00:00Z"
capabilityId: CAP-17
provider: mori://shinzui/baikai
status: shipped
stability: experimental
since: "0.1.0.0"
packages:
  - baikai-agent
  - baikai
  - baikai-claude
  - baikai-openai
interface:
  - Baikai.Agent
  - Baikai.Agent.Run
  - Baikai.Provider.Claude.Agent
  - Baikai.Provider.OpenAI.Agent
evidence:
  - kind: test
    resource: baikai/test/AgentSpec.hs
    proves: "The pure policy algebra: the default ceiling accepts read-only and edit-workspace unchanged, refuses each closed channel with the exact violation, reports every violation for a request that breaks several rules, treats an empty allowedProviders list as permitting no provider, bounds tool grants against the capability's implied set plus the operator allow-list with exact matching, refuses a timeout above a finite maximum and one absent under it, refuses an unlimited output capture under the default maximum, and never clamps — violation text names both the requested and the permitted value."
  - kind: test
    resource: baikai-agent/test/ConfigTests.hs
    proves: "The provenance-dependent half of the ceiling: a repository file cannot set executable or a non-empty extra-dirs, a repository working-dir must resolve inside the repository root after following symbolic links, the operator file may set all three, no environment variable names the executable, the operator policy keys load, an operator file inside the repository is refused with no ceiling established, and an unrecognised key under policy is an error."
  - kind: test
    resource: baikai-agent/test/Main.hs
    proves: "The runner against real subprocesses: the prompt is delivered on stdin, stdout and stderr stay separate, a non-zero exit is a successful run carrying that code, a missing working directory and unset declared variables are caught before any spawn, output truncates at the byte limit, inherit mode captures nothing, a timeout terminates the process group including grandchildren, a child that ignores INT and TERM is killed within the grace periods, a timed-out run reports the bytes it drained before the kill, and a pipe held open from outside the group is interrupted rather than waited on."
  - kind: test
    resource: baikai-agent/test/BinaryTests.hs
    proves: "The built executable rather than the test binary: it reports the threaded runtime, and `baikai agent run` against a stub agent that ignores INT and TERM exits 75 within the grace periods, leaves no process of the group alive, reports the output drained before the kill, and writes its result as UTF-8 under LANG=C."
  - kind: test
    resource: baikai-claude/test/Main.hs
    proves: "claudeAgentCommand's rendering: capability profile onto --permission-mode, one --allowedTools with a separate argument per grant, repeated --add-dir, always -p, --output-format json only when the request asks for it, and a prompt that appears nowhere in the argument vector even when it starts with a dash."
  - kind: test
    resource: baikai-openai/test/Main.hs
    proves: "codexAgentCommand's rendering, --json only when the request asks for it, and that a request carrying tool grants is refused with UnsupportedToolRestriction rather than run without them."
  - kind: guide
    resource: docs/user/unattended-agent-runs.md
    proves: "The whole unattended surface, including the capability mapping tables for both tools and how an unattended run differs from an interactive launch."
---

# Unattended coding-agent runs

An unattended run has no terminal and no human. The agent owns its own tool loop,
may change files inside directories the caller authorized, and returns a process
result rather than a `Response`. `Baikai.Agent` is the vocabulary:
`AgentRunRequest` with a required `workingDir`, the `AgentCapability` profile
(`read-only`, `edit-workspace`, `full-access`), `AgentSafety`, the output
discipline, and the render/run boundary.

Two properties carry the design. First, **the operator ceiling never clamps.**
`applyAgentCeiling` returns a request unchanged when it is within the ceiling and
reports *every* violation when it is not; it does not quietly downgrade
`full-access` to `edit-workspace`. Second, **a policy a provider cannot express
is refused before process creation** — Codex has no tool allow-list flag, so a
request carrying tool grants is rejected rather than run without them.

**The ceiling gates every field a repository can set.** A job description comes
from a file the repository owns, which is untrusted input, so each of its
settings gets one of three treatments: bounded by a ceiling maximum
(`provider`, `safety.capability`, `safety.allowed-tools`,
`safety.provider-args`, `timeout`, `output-limit`), refused from repository
scope entirely (`executable`, `extra-dirs`), or confined to the repository root
(`working-dir`). `AgentSafety.allowedTools` is a **grant**, not a narrowing: on
Claude Code it renders `--allowedTools`, which pre-approves tools the permission
mode would otherwise raise a request for, and in an unattended run a request
nobody answers is denied. `toolGrantsImpliedBy` says which grants a capability
implies on its own; anything else needs the operator's `policy.allowed-tools`.
See [docs/adr/0012](../adr/0012-the-unattended-policy-ceiling-gates-every-repository-settable-field.md).

The shipped `baikai` executable links the **threaded runtime**, which is what
makes the rest of this true: on the single-threaded runtime a job's `timeout`
never fired and a chatty agent could deadlock the run on a full pipe, because
the concurrent drain and the timer had no capability to run on. A
process-spawning executable ships threaded — see
[docs/adr/0006](../adr/0006-a-process-spawning-executable-ships-on-the-threaded-runtime.md).
It also writes its output as UTF-8 bytes rather than encoding through the
locale, so a run under `LANG=C` does not mangle an agent's answer.

The runner is deliberately blind to vendors. `runAgentCommand` consumes an
already-rendered `AgentCommand` and imports no vendor renderer, which is why it
can be exercised entirely with hand-written argument vectors. It delivers the
prompt on standard input and closes the handle, drains both streams concurrently
so a chatty agent cannot deadlock on a full pipe, retains at most `outputLimit`
bytes per stream, and on timeout interrupts the child's whole process group,
then terminates it, then kills it — each stage bounded by a grace period and
ended early once the leader is reaped and no group member is left, so the
agent's own children go with it and a grandchild gets the same grace the agent
does. `SIGKILL` is the last stage because it is the only signal a process
cannot ignore, and a coding agent that ignores the polite ones is exactly the
run a deadline exists for. What each stream drained before the kill travels
back in `RunTimedOut`'s `AgentTimedOut` record rather than being discarded.

`AgentRunOutcome` pairs the `Either AgentRunFailure AgentRunResult` with the
evidence built for the run. The evidence is a sibling of the outcome rather than
a field on the result, because the run that most needs a record is the one that
produced no result: a timeout reports `Left (RunTimedOut …)`, and a record
hanging off the `Right` would be unreachable exactly there. See
[CAP-19 — verifiable model-call evidence](model-call-evidence.md).

In `baikai-agent 0.4.0.0`, set `AgentSafety.policyInput` only at invocation.
`AgentCeiling.policyPermissions` defaults to rejecting `ClaudeSettingsFile`
and permitting `CodexHooksFile` subject to native review. Apply the ceiling,
check raw arguments and call `resolvePolicyInput` before rendering Claude.
Use `runCodexAgentWithPolicy` for a reviewed job. Plain command builders
refuse reviewed input. A JSON capture carries `toolReport` on the result
or timeout even when model-call logging is off. See the
[runbook](../user/unattended-agent-runs.md#pass-a-claude-settings-file-for-one-run).

## Shape

```haskell
import Baikai.Agent
import Baikai.Agent.Run (runAgentCommand)
import Baikai.Provider.Claude.Agent (claudeAgentCommand)
import System.Exit (exitWith)

case claudeAgentCommand config request of
  Left refusal -> reportRefusal (renderAgentRenderError refusal) -- nothing was started
  Right (cmd, thinking) -> do
    outcome <- runAgentCommand Nothing thinking request cmd
    case outcome ^. #outcome of
      Right result -> exitWith (result ^. #exitCode)
      Left failure -> reportFailure (renderAgentRunFailure failure)
```

## Limits

- **A non-zero exit code is a successful run**, not a failure. `Left` is reserved
  for baikai's own failures — spawn, timeout, precondition, evidence refusal. A
  caller that treats `Left` and a non-zero exit as the same thing is wrong about
  both.
- The implied grant lists in `toolGrantsImpliedBy` are Claude Code's built-in
  tool names at version 2.1.247, and they fail closed. A name that is not listed
  can only ever be refused unless the maximum capability is `full-access` or the
  operator names it, so a coding agent that grows a new tool can never widen an
  existing ceiling by accident — the cost is that adopting a new tool requires
  saying so.
- `RepositoryScopeForbidden` and `WorkingDirOutsideRepository` are never produced
  by `applyAgentCeiling`: they depend on which file supplied a value, and a
  request carries no provenance. `Baikai.Agent.Config.repositoryScopeViolations`
  produces them from the resolution report, and a caller concatenates the two
  lists.
- The safety ceiling only constrains what baikai renders. Once the agent is
  running it is bounded by the tool's own enforcement, not by baikai.
- Capability profiles are not portable in substance. `read-only` maps to Claude's
  `plan` and Codex's `--sandbox read-only`; those are similar intentions with
  different enforcement, and baikai cannot equalise them.
- `runAgentCommand`'s signature gained two leading arguments in the 0.5.0.0 wave.
  A caller wanting the previous behaviour passes `Nothing` and
  `noThinkingRequested` and reads the `outcome` field; that path is byte-for-byte
  and cost-for-cost what it was.
- POSIX signal escalation on timeout is conditional on a non-Windows build.
  Without POSIX signals only the leader can be reached, so a survivor that
  ignored the interrupt is missed, as it always was on such a platform.
- `baikai-agent` is at 0.2.0.0. Its surface has not been through a compatibility
  cycle yet, which is why this capability is marked `experimental` while the core
  library's are not.
