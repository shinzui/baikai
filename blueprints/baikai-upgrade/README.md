# Upgrade a Baikai consumer

`baikai-upgrade` is an agent-guided Seihou migration for projects that use
Baikai libraries or the `baikai agent` command. Its first [migration](migrations/0.11.0.0-to-0.12.0.0.md)
covers the planned move from core 0.11.0.0 to 0.12.0.0. The target is
unreleased. Preview now and apply once your package source provides the
target family, or when deliberately testing a workspace that contains it.

## Install and preview

Use Seihou with blueprint migrations and a configured CLI provider. Once
this revision is available on the default branch, install the blueprint
from the Baikai repository.

```sh
seihou install https://github.com/shinzui/baikai.git --module baikai-upgrade
```

For a local preview before publication, run the following instead from a
Baikai checkout containing the committed blueprint.

```sh
seihou install "file://$PWD" --module baikai-upgrade
```

From the **consumer project root**, preview the exact prompt without
calling a provider, changing source or recording a receipt.

```sh
seihou agent --debug migrate baikai-upgrade --from 0.11.0.0 --to 0.12.0.0
```

The window uses the version of `baikai`. Use the same window for adapters
and the agent CLI built against that core. Their own versions advance
independently. Pass the window explicitly because an old build plan or a
range in a Cabal file cannot establish the intended target.

## Apply and verify

Use a clean, trusted checkout. Prepare the dependency cache and choose an
agent that can edit files. Review any project-specific permissions first.
For Claude the blueprint adds only `Bash(cabal build all --enable-tests --offline)`
to Seihou's base permissions. A build can execute project code. Approve
project-specific offline tests separately if needed. No Baikai settings,
hook review or model changes are authorized by running the migration.

```sh
seihou agent migrate baikai-upgrade --from 0.11.0.0 --to 0.12.0.0
git diff
```

Check the resolved versions, affected tests, operator actions and the
receipt in `.seihou/manifest.json`. The receipt records an agent outcome.
Verify the project builds before accepting the upgrade. An absent target,
transitive-only use or an already migrated project should produce a
not-applicable outcome with no source changes. Seihou skips applied edges
on repeat runs. Use `--rerun` for a deliberate recheck.

## Check the blueprint locally

From a Baikai workspace built with Cabal, run
`python3 scripts/check-baikai-upgrade.py`. This uses an isolated local
registry and a temporary legacy consumer. It checks the version window
and compiles the rendered examples without launching a model.
