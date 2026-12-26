# Claude Opus 5.6 and Sonnet 5.6 live results

Run on 2026-12-26 against `https://api.anthropic.com/v1/messages` with
`anthropic-version: 2026-10-21`. Each case ran once and passed. Response and
request identifiers are redacted, and the files hold no message or thinking text.

| Case | Effort | Calls | Tool dispatches | Signed replay | Cost |
| --- | --- | ---: | ---: | --- | ---: |
| [sonnet56-text](2026-12-26-sonnet56-text.json) | low | 1 | 0 | not applicable | $0.000116 |
| [sonnet56-tools](2026-12-26-sonnet56-tools.json) | high | 2 | 1 | 1 block, equal | $0.009362 |
| [opus56-text](2026-12-26-opus56-text.json) | low | 1 | 0 | not applicable | $0.000152 |
| [opus56-tools](2026-12-26-opus56-tools.json) | high | 2 | 1 | 1 block, equal | $0.018724 |
| [schema-failure-sonnet56](2026-12-26-schema-failure-sonnet56.json) | low | 1 | 0 | not applicable | $0.002492 |

Both tool cases returned the test timestamp `2041-03-17T09:26:53Z`. In the
schema case the provider's stream carried `schema_enforcement_failed`, and Baikai
returned `ErrorReason` with category `decode_failure`, not retryable, and a
nonzero cost.

A successful structured-output request also passed on both models, run from
`cabal repl baikai-smoke:test:baikai-smoke` with `StructuredSmoke.runStructuredCase`.
Each returned a JSON object with the string `name` and integer `age` that the
schema requires.

## `JsonObject` probe

One request per catalog model sent `output_config.format.schema` as
`{"type":"object"}`, the value the adapter used for `JsonObject`. All 16 models
returned HTTP 400 with the same message:

```text
output_config.format.schema: For 'object' type, 'additionalProperties' must be explicitly set to false
```

The models were Fable 5, 5.1 and 5.2; Haiku 4.5 and 5.5; Opus 4.5, 4.6, 4.7, 4.8,
5, 5.5 and 5.6; and Sonnet 4.6, 5, 5.5 and 5.6. The adapter now refuses
`JsonObject` before sending anything.
