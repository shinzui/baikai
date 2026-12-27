# Bundle Update Log

## 2026-12-27
* **Release**: IR-14 ships in core 0.12, both adapters 0.8 and agent 0.4. Consumer rollout remains separate.
* **Update**: [IR-14](carry-caller-supplied-tool-policy-and-refusal-evidence-on-unattended-runs.md) completed its six source checks in plan 110. Package releases and consumer rollout remain open.

## 2026-11-30

* [IR-2](ship-the-mcp-client-tool-and-authentication-contracts.md) now targets modern remote MCP and names the consumer that still needs it. Its release gate remains open.

## 2026-11-23
* **Progress**: IR-14 added the native Codex review command and reviewed app-server transport for unattended runs and scoped batch completions.

## 2026-11-21
* IR-14 now records the app-server probe, scoped review behavior and limits on attributing a blocked call. Baikai owns the shared integration.
* **Update**: IR-14 records live Claude 2.1.330 and Codex 0.171.0 probe results, including the missing Codex JSON denial evidence.
* **Addition**: [IR-14](carry-caller-supplied-tool-policy-and-refusal-evidence-on-unattended-runs.md)
  requests typed caller policy inputs (a Claude settings file, Codex hooks and rules) and
  refusal evidence on unattended runs, so Seihou and Shikigami stop rendering vendor policy
  flags and parsing refusal output themselves. Three provider behaviours it depends on are
  unobserved and are probed by Seihou's plan 127.

## 2026-11-03
* **Completion**: [IR-13](deliver-aborted-call-evidence-through-the-effectful-binding.md) is completed by plan 102 and the tagged Hackage releases baikai 0.10.1.0 and baikai-effectful 0.5.0.0, including Haddock, isolated archive tests and a consumer resolving both from Hackage. Downstream adoption remains separate.
* **Addition**: [IR-13](deliver-aborted-call-evidence-through-the-effectful-binding.md)
  requests a traced stream collection in `baikai-effectful`, so an effectful retry owner can
  receive the `CallAborted` record when a collection is cancelled.

## 2026-10-25
* **Completion**: [IR-10](support-typesafe-system-one-judgment-models.md) is completed
  on the default branch by MasterPlan 14 and EP-83/99/84. Structured content and
  answer evidence survive streams, response persistence, traces and logs; neutral
  judgment/catalog APIs and the TypeSafe provider pass offline and isolated-sdist
  acceptance. Versions are prepared but unpublished. Explicit live verification
  was not selected and is reported separately.

## 2026-10-02
* **Completion**: IR-12 is `completed`, closed by
`docs/plans/88-let-a-kit-item-choose-tool-only-or-shared-visibility.md` as
`baikai-kit 0.4.0.0`: declared/overridable visibility, tracked Claude links,
Codex disabled-skill entries and session arguments, honest agent refusal,
requested/effective status and JSON, shared-name protection, and visibility
repair even for locally edited items. The isolated codex-cli 0.160.0 check
proves a tool-only skill absent from a plain session and present with the
returned launch arguments. Acceptance 7 is narrowed explicitly: standard kit
integration requires a dependency bump; Codex launchers also append
`codexSessionArgs`. Publishing and consumer migrations remain outside the plan.

## 2026-10-01
* **Addition**: IR-12: let a kit item choose tool-only or shared visibility, independently of user or project scope. Claude Code reaches shared visibility through tracked symlinks in `~/.claude/skills/` or `<root>/.claude/skills/`. Codex has no per-session skill directory, so tool-only either uses a `[[skills.config]]` disable entry that the tool's launcher re-enables with `-c` (pending a spike) or is refused rather than silently shared. Requested by `mori://shinzui/rei` for `rei-capture-session`. Status proposed.

## 2026-09-30
* **Completion**: IR-11 is `completed`, closed by
`docs/plans/87-pass-structured-output-schemas-through-the-claude-and-codex-cli-providers.md` and
released as `baikai 0.7.2.0`, `baikai-claude 0.7.1.0`, and `baikai-openai 0.7.1.0`. Both CLI
providers pass a `JsonSchema` through (`--json-schema`, `--output-schema`), the capability is
readable from `declaredStructuredOutput` and `ApiProvider.structuredOutput`, and a rejected flag
is an `InvalidRequest` error. The record's Status section maps each acceptance criterion to its
test.
* **Addition**: IR-11: pass structured-output schemas through the Codex and Claude CLI providers (--output-schema / --json-schema) and advertise the capability.

## 2026-09-26
* **Addition**: IR-10 asks for a TypeSafe System One (Jev) provider plus provider-neutral structured-data content: an assistant data part carrying per-answer probability distributions and a user data part carrying a JSON state. Requested by mori://shinzui/shikumi/masterplans/12-support-typesafe-jev-and-probability-backed-decision-outputs; Shikumi's routing plan mori://shinzui/shikumi/plans/63-declare-decision-outputs-and-route-them-to-system-one-models is blocked on it. The wire facts come from DSPy 3.4.0's vendored lm15 provider.

## 2026-09-23
* **Completion**: IR-6, IR-7, IR-8, and IR-9 are `completed`, closed by the four ExecPlans of
`docs/masterplans/13-close-the-baikai-kit-consumer-gaps-from-ir-6-to-ir-9.md` and prepared
for release as `baikai-kit 0.3.0.0` (not yet uploaded to Hackage). Each record's Status
section maps every acceptance criterion to the test or document that shows it. IR-6's
criteria 4 and 5 are met by the new API's shape; the deletions they describe belong to
`mori://shinzui/rei` and `mori://shinzui/okf` and happen when those tools adopt
`baikai-kit ^>=0.3`. ADRs 0021–0024 record the durable decisions.
* **Planned**: IR-6, IR-7, IR-8, and IR-9 are `accepted`, each linked through `targetPlan` to
its ExecPlan under
`docs/masterplans/13-close-the-baikai-kit-consumer-gaps-from-ir-6-to-ir-9.md`, which ships
all four as `baikai-kit 0.3.0.0`. IR-8 is `docs/plans/78` and IR-7 is `docs/plans/79`; both
can proceed at once. IR-6 is `docs/plans/80` and follows IR-8, because both add a field to
`KitConfig` and the IR-8 plan introduces the `kitConfig` smart constructor the second field
extends. IR-9 is `docs/plans/81` and comes last, because its status document encodes IR-7's
new condition vocabulary and its `--json` flags extend IR-6's reshaped command type. One
correction is recorded against IR-8: a new `KitConfig` field cannot be additive for callers
that build the record literally, so "supplies nothing" is honoured through the smart
constructor and the release is a major version. IR-6's criteria 4 and 5 are met by the new
API's shape and closed when `mori://shinzui/rei` and `mori://shinzui/okf` adopt it.
* **Addition**: IR-6 asks `kit install` to take an optional name and `KitConfig` to take a
caller-supplied chooser, so a tool can offer an interactive picker without rebuilding the
command around the engine. Of the three tools that ship `kit` on `baikai-kit`, only
`mori://shinzui/mori` uses the engine's parser unchanged. `mori://shinzui/rei`
re-implements the command type, the parser, and the install flow to add an fzf picker,
and `mori://shinzui/okf` mirrors the parser verbatim to derive `Eq` and name its project
directory in help text. The request also asks `KitCommand` to derive `Eq` and the help to
be derived from `toolName`, which removes okf's reasons for its mirror.
* **Addition**: IR-7 asks `kit status` to report local edits. `status` compares the
sidecar's upstream-source hash with the cached checkout and calls a mismatch `dirty`,
which means the kit changed upstream without a version bump. The installed-file hash
that `kit update` checks through `locallyModified` is never read by `status`. An item
edited in place is therefore shown as `up-to-date` until `update` skips it. The behaviour
is documented, so this is a reporting gap rather than a defect. The request also asks
that `dirty` stop meaning upstream drift.
* **Addition**: IR-8 asks `KitConfig` to say how the project root is found, because every
project-scope path, including `agentDirsForSession`, is derived from the current
directory. A `--project` install from a subdirectory lands in that subdirectory, and a
session started from one finds no project skills. The request keeps the current behaviour
as the default and asks for a marker-walking resolver out of the box.
* **Addition**: IR-9 asks for `--json` output on `kit list`, `kit status`, and `kit update`,
backed by versioned encodings of the manifest, status report, and update report, all of
which are already structured types without `ToJSON` instances.

## 2026-08-11
* **Addition**: IR-5 asks the interactive launchers to delegate Ctrl-C to the session they
start. Both inherit the terminal but neither takes itself out of the terminal's signal
path: the Claude launcher runs through cradle, whose `delegateCtlc` defaults to `False`
and which `launchClaudeInteractive` never sets, and the Codex launcher builds a
`System.Process` spec with `Inherit` streams and no `delegate_ctlc`. A terminal SIGINT
goes to the whole foreground process group, so the first Ctrl-C inside a session kills
the launching program and orphans the agent, which handles SIGINT itself and keeps
running. Measured, varying nothing but the flag: without delegation the parent exits 130
and the child survives; with it the child handles the interrupt and the parent reports
its exit status. The report comes from `mori://shinzui/okf`, whose assist command has
set `delegate_ctlc` since it shipped and which therefore adopted Baikai's command
builders while keeping its own spawn — the one part of the vendor abstraction it could
not take. Interrupting a turn is routine in an interactive session, so the failure is
worst in exactly the case the launchers exist for.
* **Addition**: IR-4 requests an explicit replace-or-append mode on the neutral
`systemPrompt` field, because the four subprocess renderers divide in two and the type
says nothing about which a caller will get: the Claude interactive and batch providers
render `--system-prompt`, which displaces Claude Code's own coding-agent harness prompt,
while the Codex ones route through `wrapSystemPrompt`, which leaves the harness prompt
intact and prepends a labelled block to the user turn. Both renderings are correct for
their vendor — verified against installed `claude` and `codex` help output, where Claude
exposes both `--system-prompt` and `--append-system-prompt` and Codex exposes neither —
so this is a modelling gap rather than a defect. It also leaves Claude's append flag
unreachable through the neutral type, which is what `mori://shinzui/okf` needs; its
assist command has appended since it shipped and its Baikai adoption currently smuggles
`--append-system-prompt` through `extraArgs`. The request leaves one question open for
review rather than presuming it: whether `ReplaceSystemPrompt` against Codex should be
refused with an `AgentRenderError`, following the existing `SafetyNotExpressible`
precedent in both launchers, or approximated and documented.

## 2026-08-05
* **Review**: IR-3 records an Anthropic Claude review with claude-opus-5 after in-repository
verification against the trace and cost-log surfaces, both API providers, both subprocess
completion providers, the unattended agent surface, the local SSE transports, and the
`MercuryTechnologies/claude` SDK source. Every premise the request asserts was verified true,
and two are stronger than stated: no observed model exists anywhere in the codebase, because
both API providers build their assistant skeleton from the caller's own `Model` record; and the
silent thinking-downgrade surface is six distinct sites across three packages, two of which are
model-capability and token-budget interactions rather than effort mappings. Approved with nine
corrections. Four resolve ambiguities the request left open — which CLI surface acceptance
criterion 1 means, the internally inconsistent single request digest, the trace-sink failure
policy under strict mode, and the ownership of retries. Five are findings the request did not
anticipate, including a call-id generator that is not unique across processes, a trace path that
elides token and cost fidelity the cost log keeps, and an Anthropic translation record that is
already computed and discarded. A sixth finding was raised and withdrawn: the OpenAI-native
effort mapping was reported as a wire bug on the strength of a stale Haddock, but
`compatibleEffort` is scoped to the non-native shapes and `ShapeSpec` guards the native values
reaching the wire intact, so the behaviour is deliberate and only the comment needs correcting.
The accepted design changes no wire behaviour on any transport.
* **Planned**: IR-3 is `planned`. The accepted design is
`docs/masterplans/9-verifiable-model-call-evidence-at-the-provider-boundary.md`, which
decomposes the work into seven ExecPlans (`docs/plans/51` through `docs/plans/57`): the evidence
vocabulary and canonical hashing core, the adapter-to-trace channel, one plan per provider
family, a separate plan for the unattended agent surface — which has no observability of any
kind today — and a final plan for strict evidence mode, the migration guidance, the repository's
first ADRs, and the coordinated release across five packages.
* **Completion**: IR-3 is `completed`. Verifiable model-call evidence is built, tested, and
documented in `mori://shinzui/baikai` across the seven ExecPlans of
`docs/masterplans/9-verifiable-model-call-evidence-at-the-provider-boundary.md`: the
`Baikai.Evidence` vocabulary and canonical hashing core, the adapter-to-trace channel, the
Anthropic and OpenAI-compatible API providers, both subprocess completion providers, the
unattended agent surface, and strict evidence mode with the migration guidance, the
repository's first ADRs, and the release.Five of the seven acceptance criteria are met as stated. Criterion 1: all four completion
transports emit schema-valid terminal evidence for successful and failed calls, proved against
recorded fixtures and fake executables with no credentials. Criterion 2: every canonical
thinking level's translation is pinned per transport, including a forty-two-row table across
the seven OpenAI-compatible wire shapes and both Anthropic thinking styles. Criterion 3: a
provider-returned model and correlation identifier are preserved independently of the
configured model, and an absent one reads as `"unobserved"` rather than being backfilled — the
gap here was larger than the request stated, since no observed model existed anywhere in the
codebase before this work. Criterion 5: strict evidence mode refuses before dispatch, both when
a transport's declared strength is too low and when the request would be downgraded, with a
named test per downgrade site. Criterion 6: golden tests pin both digests and prove no
credential, prompt body, thinking text, or tool payload appears in the configuration envelope.Two are met in the modified form the review agreed. Criterion 4's "hash of the redacted request
envelope" became two digests, because a commitment to content and a redaction-stable
configuration fingerprint are different values and the request asked for both under one name;
and its retry clause is caller-supplied provenance, because baikai has no retry loop and
acquiring one was out of scope. Correlation does survive streaming, early consumer termination,
and trace-sink failure without emitting two terminal records — and under strict mode a sink
failure now fails the call, which the review established is what that criterion is for.
Criterion 7's migration guidance is `docs/user/model-call-evidence.md`, which is explicit that
the record is a contemporaneous logbook rather than a claim about provider internals; it also
has to carry three unconditional behaviour changes the request did not anticipate, the loudest
being that the two CLI providers reported `zeroUsage` on every call and now report real tokens
and, for `claude`, a real cost.Outside the request: baikai signs nothing, holds no sanctioned-model policy, claims no
knowledge of provider internals, and owns no retry loop. Those exclusions are recorded in
`docs/adr/0005-what-baikai-deliberately-does-not-do.md`. Publishing to Hackage remains
outside it.
* **Completion**: IR-1 is `completed`. The unattended coding-agent surface is built, tested,
and documented in `mori://shinzui/baikai` across the six ExecPlans of
`docs/masterplans/8-unattended-coding-agent-runs-through-a-configurable-cli.md`: the
`Baikai.Agent` vocabulary and pure policy ceiling, both vendor argument-vector renderers, the
repaired interactive launchers, the `baikai-agent` package with its process runner and
layered KDL configuration, and the `baikai` executable with `agent run`, `agent show`, and
`agent list`. All seven acceptance criteria are proved by tests that invoke no live model and
require no coding-agent binary. Criterion 7 is met with the one pre-approved exception the
review recorded. Publishing to Hackage and migrating
`mori://shinzui/keiro-syntax`'s `scripts/sync-keiro-dsl.sh` remain outside the request.

## 2026-08-02
* **Addition**: IR-3 requests provider-boundary model-call evidence for sanctioned agent-run
attestations in `mori://shinzui/kikan/okf/use-cases/concepts/UC-8`.

## 2026-07-30
* **Addition**: IR-2 requests the planned MCP client, tool, and authentication contracts as a
coherent public release for Shikumi and Shikigami.
* **Review**: IR-1 records an Anthropic Claude review with claude-opus-5 after in-repository
verification against Baikai's three coding-agent surfaces, the cradle and settei dependency
sources, and installed Claude Code 2.1.220 and codex-cli 0.146.0 help output. Approved with
four corrections; accepted design is
`docs/masterplans/8-unattended-coding-agent-runs-through-a-configurable-cli.md`.

## 2026-07-29
* **Addition**: IR-1: add a configurable CLI for unattended coding-agent runs.
