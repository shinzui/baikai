---
title: MCP output contracts use a bounded in-package validator
status: accepted
date: 2026-11-30
---

# MCP output contracts use a bounded in-package validator

## Context

An MCP tool may declare an output schema, and a client checks a successful structured result against it. MCP 2026-07-28 makes JSON Schema 2020-12 the default dialect, permits composition and local references, forbids fetching network references by default, and asks validators to bound their work because the schema comes from a remote server. [Base protocol: JSON Schema usage](https://modelcontextprotocol.io/specification/2026-07-28/basic/index)

The only Hackage package advertising 2020-12 validation was `jsonschema` 0.3.0.1, inspected on 2026-11-30. It applies draft-07 `$ref` short-circuiting rather than 2020-12 semantics, evaluates `pattern` with POSIX instead of ECMA-262 semantics, and ignores keywords it does not implement. It bounds reference depth but not total work, and its source header and package metadata state different licenses. Any of these could report a broken contract as satisfied.

## Decision

`baikai-mcp` carries its own validator in `Baikai.Mcp.JsonSchema`. Evaluation is pure and spends fuel on every keyword and subschema application, with a nesting cap, so a hostile schema ends in `Unverifiable` instead of exhausting the process. Only same-document references resolve, and nothing is fetched.

The verdict has three values: `Conforms`, `Violates` and `Unverifiable`. Keywords whose semantics are not implemented make the verdict `Unverifiable`, as do anchors, nested `$id`, other dialects and `pattern` syntax outside the subset that means the same under the POSIX engine. They are never treated as annotations. `format` and the `content*` keywords stay annotations, as 2020-12 specifies.

`Baikai.Mcp.Tool.callTool` turns a violated contract into `ToolOutputViolatesSchema` and an unverifiable one into `ToolOutputUnverifiable`. Both carry the result, because the tool already ran.

## Consequences

An unsupported contract fails loudly. A host that trusts a server can still read the preserved result from the error. Extending coverage, for example with `unevaluated*`, means changing one module and its test suite. Adding a dependency is reconsidered only when a released library meets the same bounds and fails closed.
