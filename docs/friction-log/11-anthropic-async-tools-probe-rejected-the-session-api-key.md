---
type: Friction Entry
title: "Anthropic async-tools probe rejected the session API key"
description: "The environment's ANTHROPIC_API_KEY returned HTTP 401 invalid x-api-key, blocking the plan 108 live probe before any model execution."
generated:
  by: "claude-code/claude-opus-5-5"
  at: "2026-12-13T06:45:19Z"
frictionId: FRIC-11
status: "resolved"
impact: blocked
kind: environment
origin: "mori://shinzui/baikai"
affects: "https://api.anthropic.com/v1/messages"
plan: "docs/plans/108-support-asynchronous-tool-results-and-the-wait-tool-on-claude-messages.md"
workaround: "Proceed with offline milestones 2-4; leave the API-version decision and live acceptance outstanding"
resolution: "The user created a new Anthropic API key in .envrc.local on 2026-12-19; the probe and both live smoke cases then passed."
amended:
  - by: "claude-code/claude-opus-5-5"
    at: "2026-12-20T04:22:06Z"
    change: "Resolved: a new key replaced the invalid one and the blocked live steps ran"
---
# Anthropic async-tools probe rejected the session API key

## Attempted

Run the Milestone 1 three-request async-tools probe against claude-haiku-5-5 with anthropic-version 2023-06-01

## Encountered

All requests returned HTTP 401 before model execution

```text
r1 HTTP 401 {"error":"invalid x-api-key"}
```

## Workaround

Proceed with offline milestones 2-4; leave the API-version decision and live acceptance outstanding
