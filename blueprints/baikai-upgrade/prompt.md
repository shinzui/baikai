# Upgrading a Baikai consumer

Use the version of the core `baikai` package for the migration window.
The adapters and companion packages have independent versions. Inspect
the consumer's dependency declarations, resolver, lock files, source,
fixtures and job configuration. Include tests, examples and local wrappers.
If invoked without a migration edge, give a read-only inventory and suggest
the appropriate `seihou agent migrate` command.

Preserve the project's build workflow and caller authority. Verify the
target family against the selected package source and public exports.
For a published upgrade, check Hackage and upstream tags before changing
bounds or pins. For a workspace upgrade, verify the requested source
revision and its APIs. Use the project's existing dependency ranges and
lock workflow where possible. Never invent a release, force a solver
override or silently substitute an unpublished checkout. If the target
is unavailable, leave the project untouched and report the unmet
precondition through Seihou so the edge remains eligible for retry.

Keep unrelated edits intact. Do not commit, publish, edit Seihou receipts,
grant trust, inspect private policy contents or call live model providers.
Use offline fixtures for verification. Report the selected versions,
edits, test results and any unresolved decisions without quoting private
commands, paths, prompts or credentials.
