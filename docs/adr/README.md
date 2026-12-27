# Architecture Decision Records

Durable decisions about how baikai is built: the ones that constrain
future work and that a reader should be able to find without knowing
which plan made them.

A decision that only governs one piece of work stays in that plan's
Decision Log under `docs/plans/`. A decision that outlives the plan is
promoted here.

[0001](0001-architecture-decision-record-convention.md) records the
format and why this corpus is plain files rather than a profiled OKF
bundle.

| # | Decision | Status |
|---|---|---|
| [0001](0001-architecture-decision-record-convention.md) | Record architecture decisions as plain Markdown files in `docs/adr` | accepted |
| [0002](0002-requested-translated-observed-are-never-collapsed.md) | Requested, translated, and observed are three separate facts and are never collapsed | accepted |
| [0003](0003-the-adapter-owns-the-translation-description.md) | The provider adapter owns the description of what it translated, and no layer re-derives it | accepted |
| [0004](0004-two-digests-commitment-and-configuration.md) | Emit two digests, because a commitment and a configuration fingerprint are different values | accepted |
| [0005](0005-what-baikai-deliberately-does-not-do.md) | Baikai does not sign, does not hold sanctioning policy, does not claim provider internals, and does not own retries | accepted |
| [0006](0006-a-process-spawning-executable-ships-on-the-threaded-runtime.md) | A process-spawning executable ships on the threaded runtime, and its suite proves it | accepted |
| [0007](0007-text-crossing-a-process-boundary-is-encoded-explicitly.md) | Text crossing a process boundary is encoded explicitly as UTF-8, never through the locale | accepted |
| [0008](0008-one-url-host-parser-and-every-consumer-uses-it.md) | There is one URL host parser and every consumer uses it | accepted |
| [0009](0009-provider-capability-facts-live-in-the-generated-catalog-record.md) | Provider capability facts such as thinking style and sampling support live in the generated catalog record and never in a hand table | accepted |
| [0010](0010-a-stream-consumer-that-stops-owns-cancelling-the-producer.md) | A stream consumer that stops owns cancelling the producer | accepted |
| [0011](0011-core-owns-transport-failure-classification.md) | Core owns transport failure classification, keyed on the phase the failure happened in | accepted |
| [0012](0012-the-unattended-policy-ceiling-gates-every-repository-settable-field.md) | The unattended policy ceiling gates every field a repository can set, and `allowedTools` is a grant | accepted |
| [0013](0013-library-code-never-calls-exitfailure.md) | Library code never calls `exitFailure`; process exit belongs to a command adapter | accepted |
| [0014](0014-strict-evidence-means-a-record-exists.md) | Strict evidence means a record exists, not merely that the sink did not throw | accepted |
| [0015](0015-trace-cleanup-is-bounded-and-abort-cleanup-is-gc-eventual.md) | Trace cleanup is bounded; fold owners finalize synchronously and general streams may rely on GC | accepted |
| [0016](0016-deprecated-names-are-removed-at-the-next-major.md) | A deprecated name is removed at the next major release after the one that deprecates it | accepted |
| [0017](0017-a-documented-example-compiles-in-the-test-suite.md) | A documented example compiles in the test suite, and the record and its compiled twin are checked against each other | accepted |
| [0018](0018-a-provider-stop-reason-with-no-baikai-equivalent-maps-to-the-nearest-truthful-one.md) | A provider stop reason with no baikai equivalent maps to the nearest truthful one, and the sum does not widen to hold it | accepted |
| [0019](0019-reasoning-continuation-is-scoped-to-its-provider-and-model.md) | Reasoning continuation is scoped to its provider API and originating model | accepted |
| [0020](0020-pricing-policies-and-calculation-bases-are-explicit.md) | Pricing policies and calculation bases are explicit | accepted |
| [0021](0021-kit-project-scope-is-one-resolved-root.md) | Kit project scope is one resolved root, and every project-scope path derives from it | accepted |
| [0022](0022-kit-status-and-update-share-one-local-edit-check.md) | Kit status and kit update share one local-edit check, and upstream drift and local edits are separate conditions | accepted |
| [0023](0023-the-kit-engine-ships-no-terminal-ui.md) | The kit engine ships no terminal UI; interactive choice is injected through `KitConfig` | accepted |
| [0024](0024-machine-readable-kit-output-is-a-versioned-contract.md) | Machine-readable kit output is a versioned contract written by explicit encoders, and stdout carries only the document | accepted |
| [0025](0025-kit-visibility-is-honoured-per-provider-or-refused.md) | Kit visibility is per item and honoured per provider or refused, with tracked ownership and repair | accepted |
| [0026](0026-batch-cli-cancellation-owns-process-groups-and-reader-workers.md) | Batch CLI cancellation owns process groups and reader workers until cleanup finishes | accepted |
| [0027](0027-structured-answer-evidence-is-content.md) | Structured answer evidence is content and survives independently of call evidence | accepted |
| [0028](0028-judgments-are-a-provider-neutral-core-protocol.md) | Judgments are a provider-neutral core protocol with catalog-owned capability facts | accepted |
| [0029](0029-typesafe-wire-validation-and-scoped-http-judgments.md) | TypeSafe owns wire checks and uses scoped HTTP with synthetic atomic streams | accepted |
| [0030](0030-codex-completed-messages-replace-the-final-answer.md) | Codex completed messages replace the final answer | accepted |
| [0031](0031-remote-mcp-connections-are-local-client-handles.md) | Remote MCP connections are local client handles | accepted |
| [0032](0032-mcp-output-contracts-use-a-bounded-in-package-validator.md) | MCP output contracts use a bounded in-package validator | accepted |
| [0033](0033-the-claude-adapter-sends-one-pinned-anthropic-api-version.md) | The Claude adapter sends one pinned Anthropic API version and follows that version's request rules | accepted |
| [0034](0034-tool-refusals-are-independent-of-completion.md) | Tool refusals and successful completion are independent observations | accepted |
