---
timestamp: "2026-12-27T06:05:18Z"
title: "Tool refusals and completion evidence"
type: Capability
description: "Distinguish reported refusals from a successful answer and keep partial observations through failure."
generated:
  by: codex/gpt-6
  at: "2026-12-27T06:05:18Z"
capabilityId: CAP-36
provider: mori://shinzui/baikai
status: shipped
stability: experimental
since: "0.12.0.0"
packages: [baikai, baikai-claude, baikai-openai, baikai-agent]
interface: [Baikai.ToolPolicy, Baikai.Response, Baikai.Agent]
requires: [CAP-15, CAP-17]
evidence:
  - kind: test
    resource: baikai-smoke/tool-policy/Consumer.hs
    proves: "Distinguish reported refusals from a successful answer and keep partial observations through failure."
---

# Tool refusals and completion evidence

With `baikai-claude` or `baikai-openai` 0.8.0.0, inspect `toolReport` on
[batch CLI responses](subscription-cli-backends.md) and stream terminals.
With `baikai-agent` 0.4.0.0, inspect it on [unattended runs](unattended-agent-runs.md)
and timeouts. `ClaudeSettingsFile` requires operator permission. A
`CodexHooksFile` requires native review on the checked thread.

`Reported []` describes only the observed scope. `Unavailable` provides no
such assurance. `Incomplete` can carry observed refusals on error. Keep
commands and file paths private. See the [two acceptance rules](../user/cli-providers.md#the-response-shape).
