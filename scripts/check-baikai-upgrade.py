"""Check Seihou discovery and compile the upgrade prompt against local Baikai."""

import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from textwrap import dedent

ROOT = Path(__file__).resolve().parents[1]
BLUEPRINT = "blueprints/baikai-upgrade"
OLD, NEW = "0.11.0.0", "0.12.0.0"


def run(*args, cwd=ROOT, env=None):
    return subprocess.run(
        args, cwd=cwd, env=env, text=True, stdout=subprocess.PIPE, check=True
    ).stdout


def check(tmp):
    # Install exactly the working tree's registry, including uncommitted edits.
    home, registry, consumer = tmp / "home", tmp / "registry", tmp / "consumer"
    home.mkdir()
    consumer.mkdir()
    shutil.copytree(ROOT / BLUEPRINT, registry / BLUEPRINT)
    shutil.copy(ROOT / "seihou-registry.dhall", registry)
    env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home / ".config"))
    env["XDG_CACHE_HOME"] = str(home / ".cache")
    run("git", "init", "-q", cwd=registry, env=env)
    run("git", "add", ".", cwd=registry, env=env)
    run("git", "-c", "user.name=Fixture", "-c", "user.email=test@example.invalid",
        "commit", "-qm", "test: stage the local registry", cwd=registry, env=env)
    run("seihou", "install", registry.as_uri(), "--module", "baikai-upgrade",
        cwd=consumer, env=env)

    (consumer / "consumer.cabal").write_text(
        "cabal-version: 3.0\nname: consumer\nversion: 0.1.0.0\nlibrary\n"
        "  exposed-modules: Legacy\n  default-language: Haskell2010\n"
        "  build-depends: base, baikai ^>=0.11.0.0, baikai-claude ^>=0.7.3.1\n"
    )
    legacy = consumer / "Legacy.hs"
    legacy.write_text(
        "module Legacy where\nimport qualified Baikai.Provider.Claude.Cli as Claude\n"
        "preview cfg model ctx opts = fst (Claude.claudeCliCommand cfg model ctx opts)\n"
    )

    def preview(start, target):
        return run("seihou", "agent", "--debug", "--provider", "claude-cli",
                   "migrate", "baikai-upgrade", "--from", start, "--to", target,
                   cwd=consumer, env=env)

    before = {p: p.read_bytes() for p in consumer.iterdir()}
    prompt = preview(OLD, NEW)
    if prompt.count("Step 1 of 1") != 1 or "Upgrading a Baikai consumer" not in prompt:
        raise RuntimeError("expected one migration with shared guidance")
    if "No blueprint migrations" not in preview("0.10.0.0", OLD):
        raise RuntimeError("migration selected outside its version window")
    if {p: p.read_bytes() for p in consumer.iterdir()} != before:
        raise RuntimeError("preview modified the consumer")

    # Compile the exact snippets Seihou delivered, without a provider or a
    # second copy of the post-upgrade code in this test.
    examples = re.findall(r"```haskell\n(.*?)\n *```", prompt, re.DOTALL)
    if len(examples) != 2:
        raise RuntimeError("expected checked builder and settings examples")
    migrated = tmp / "Migrated.hs"
    migrated.write_text("module Migrated where\n" + "\n".join(map(dedent, examples)))
    run("cabal", "exec", "--", "ghc", "-fno-code", "-package", "baikai",
        "-package", "baikai-claude", str(migrated))


if __name__ == "__main__":
    subprocess.run(["seihou", "validate-blueprint", BLUEPRINT, "--lint"], cwd=ROOT, check=True)
    subprocess.run(["seihou", "registry", "validate"], cwd=ROOT, check=True)
    with tempfile.TemporaryDirectory(prefix="baikai-upgrade-") as directory:
        check(Path(directory))
    print("Baikai upgrade preview, window selection and Haskell examples passed.")
