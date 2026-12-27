---
timestamp: "2026-12-27T06:05:18Z"
title: "Asynchronous Claude tool results"
type: Capability
description: "Return a running result, deliver its final result later and handle waits in a bounded loop."
generated:
  by: codex/gpt-6
  at: "2026-12-27T06:05:18Z"
capabilityId: CAP-37
provider: mori://shinzui/baikai
status: shipped
stability: stable
since: "0.12.0.0"
packages: [baikai, baikai-claude]
interface: [Baikai.Message, Baikai.Context, Baikai.Provider.Registry]
requires: [CAP-4, CAP-13]
evidence:
  - kind: test
    resource: baikai/test/AsyncToolsSpec.hs
    proves: "Return a running result, deliver its final result later and handle waits in a bounded loop."
---

# Asynchronous Claude tool results

For [Claude Messages](anthropic-messages-backend.md) with `baikai-claude`
0.8.0.0, select a model supporting asynchronous tools. Extend the
[tool loop](tool-calling.md) with `runAsyncToolLoop` and a dispatcher
that can return `DispatchStarted`. Declare `Context.waitTool` when the
model may wait. Keep the synchronous path for unsupported transports.
See the [dispatcher contract](../user/tools.md#the-dispatcher-contract).
