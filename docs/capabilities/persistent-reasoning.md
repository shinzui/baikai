---
timestamp: "2026-12-27T06:05:18Z"
title: "Persistent reasoning on Responses"
type: Capability
description: "Request persistent reasoning with a hosted clock and carry the original deadline through tool calls."
generated:
  by: codex/gpt-6
  at: "2026-12-27T06:05:18Z"
capabilityId: CAP-38
provider: mori://shinzui/baikai
status: shipped
stability: stable
since: "0.8.0.0"
packages: [baikai-openai, baikai]
interface: [Baikai.ThinkingLevel, Baikai.Provider.OpenAI.Responses]
requires: [CAP-11, CAP-23]
evidence:
  - kind: test
    resource: baikai-openai/test/ResponsesSpec.hs
    proves: "Request persistent reasoning with a hosted clock and carry the original deadline through tool calls."
---

# Persistent reasoning on Responses

With `baikai` 0.12.0.0 set [reasoning effort](reasoning-effort-control.md)
to `ThinkingPersistent` on [OpenAI Responses](openai-responses-backend.md)
for GPT-6.3 Astra. Keep tool choice automatic and preserve replay items.
The 24-hour provider deadline leaves local cancellation and turn limits
in force. See [GPT-6.3 Astra](../user/models-and-providers.md#gpt-63-astra).
