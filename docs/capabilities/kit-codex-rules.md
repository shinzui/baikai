---
timestamp: "2026-12-27T06:05:18Z"
title: "Opt-in Codex command rules for skills"
type: Capability
description: "Activate a bundled Codex rules file explicitly and track it across updates and removal."
generated:
  by: codex/gpt-6
  at: "2026-12-27T06:05:18Z"
capabilityId: CAP-39
provider: mori://shinzui/baikai
status: shipped
stability: experimental
since: "0.5.0.0"
packages: [baikai-kit]
interface: [Baikai.Kit.Install, Baikai.Kit.Sidecar]
requires: [CAP-21]
evidence:
  - kind: test
    resource: baikai-kit/test/Main.hs
    proves: "Activate a bundled Codex rules file explicitly and track it across updates and removal."
---

# Opt-in Codex command rules for skills

List `codex.rules` in a skill manifest and opt in with
`--with-codex-rules` on [kit install](kit-installer.md). Rules apply to
all Codex sessions loading the selected scope. Without activation the
file stays bundled. The installer tracks the destination and digest.
See [Codex command approvals](../user/kit.md#codex-command-approvals).
