---
title: Tool refusals and successful completion are independent observations
status: accepted
date: 2026-12-26
---

# Tool refusals and successful completion are independent observations

## Context

Claude can return an answer after denying a write. Codex can finish a turn
after a hook blocked a command, or lose the connection after reporting a
block. Plain Codex exec may omit hook events entirely. A process exit code
alone cannot tell a caller whether a required operation ran.

## Decision

Carry a `ToolReport` on the explicit response, stream terminal and unattended
result, independently of optional model-call evidence. Record observed
refusals as they arrive, outside the scope discarded on a reviewed timeout.
Preserve their order and mark partial coverage after interruption.
`Reported []` describes the provider's reporting scope. It cannot establish
that the requested work took place. Require positive terminal evidence for
a confirmed completion and keep that fact separate from the refusal list.

Bind reviewed blocks to the checked thread, turn and opaque hook run.
Plain exec can report fewer IDs. Never infer a command from an ID.
Treat reported commands and paths as sensitive and keep them out of
automatic telemetry and model-call records.

## Consequences

A caller can reject a blocked operation while retaining the answer and usage.
A caller certifying a migration can additionally require a clean terminal
and provider-specific coverage. Callers own acceptance, receipts and retries.
Old serialized responses and stream terminals without observations decode
with `Unavailable` and `Unconfirmed`.

The [operator ceiling](0012-the-unattended-policy-ceiling-gates-every-repository-settable-field.md) governs who can select a policy file.
