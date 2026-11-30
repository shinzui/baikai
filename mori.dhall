let Schema =
      https://raw.githubusercontent.com/shinzui/mori-schema/9899d4544790da7120e8150c73e56cb53fe35191/package.dhall
        sha256:4024df757a0178e37fb0b5f04d7deb284dc3ee9bfea89a6610b793338101e284

in  Schema.Project::{
    , project = Schema.ProjectIdentity::{
      , name = "baikai"
      , namespace = "shinzui"
      , type = Schema.PackageType.Library
      , language = Schema.Language.Haskell
      , lifecycle = Schema.Lifecycle.Active
      , description = Some
          "Unified Haskell interface for working with multiple AI providers"
      , domains = [ "AI", "Provider Abstraction" ]
      , owners = [ "shinzui" ]
      }
    , repos = [ Schema.Repo::{ name = "baikai" } ]
    , packages =
      [ Schema.Package::{
        , name = "baikai"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai"
        , description = Some
            "Core abstraction: Provider class, Request/Response, Usage, Cost, error model"
        }
      , Schema.Package::{
        , name = "baikai-claude"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai-claude"
        , description = Some
            "Anthropic Claude providers (API and claude -p CLI) for the Baikai abstraction"
        , dependencies =
          [ Schema.Dependency.ByName "shinzui/baikai:baikai"
          , Schema.Dependency.ByName "shinzui/claude-hs:claude-hs"
          ]
        }
      , Schema.Package::{
        , name = "baikai-openai"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai-openai"
        , description = Some
            "OpenAI providers (Chat Completions API and codex CLI) for the Baikai abstraction"
        , dependencies = [ Schema.Dependency.ByName "shinzui/baikai:baikai" ]
        }
      , Schema.Package::{
        , name = "baikai-typesafe"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai-typesafe"
        , description = Some "TypeSafe System One judgments with structured answer evidence"
        -- Wire client: mori://shinzui/typesafe-hs/packages/typesafe-hs
        , dependencies = [ Schema.Dependency.ByName "shinzui/baikai:baikai", Schema.Dependency.ByName "shinzui/typesafe-hs:typesafe-hs" ]
        }
      , Schema.Package::{
        , name = "baikai-trace-otel"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai-trace-otel"
        , description = Some
            "Opt-in OpenTelemetry TraceSink adapter: one OTel span per provider call"
        , dependencies = [ Schema.Dependency.ByName "shinzui/baikai:baikai" ]
        }
      , Schema.Package::{
        , name = "baikai-effectful"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai-effectful"
        , description = Some
            "effectful binding for the baikai transport: the Baikai effect and interpreters"
        , dependencies = [ Schema.Dependency.ByName "shinzui/baikai:baikai" ]
        }
      , Schema.Package::{
        , name = "baikai-kit"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai-kit"
        , description = Some
            "Shared installer lifecycle for git-hosted kits of AI-agent skills and subagents"
        , dependencies = [ Schema.Dependency.ByName "shinzui/baikai:baikai" ]
        }
      , Schema.Package::{
        , name = "baikai-agent"
        , type = Schema.PackageType.Tool
        , language = Schema.Language.Haskell
        , path = Some "baikai-agent"
        , description = Some
            "Unattended coding-agent runs, and the baikai executable (agent run, show, list)"
        , dependencies =
          [ Schema.Dependency.ByName "shinzui/baikai:baikai"
          , Schema.Dependency.ByName "shinzui/baikai:baikai-claude"
          , Schema.Dependency.ByName "shinzui/baikai:baikai-openai"
          ]
        }
      , Schema.Package::{
        , name = "baikai-mcp"
        , type = Schema.PackageType.Library
        , language = Schema.Language.Haskell
        , path = Some "baikai-mcp"
        , description = Some
            "Bounded Model Context Protocol client: remote HTTP, caller-owned stdio streams, tools, resources, prompts and credentials"
        , dependencies = [ Schema.Dependency.ByName "shinzui/baikai:baikai" ]
        }
      , Schema.Package::{
        , name = "baikai-smoke"
        , type = Schema.PackageType.Other "TestSuite"
        , language = Schema.Language.Haskell
        , path = Some "baikai-smoke"
        , description = Some
            "Live smoke tests across every shipped Baikai provider"
        , visibility = Schema.Visibility.Internal
        , dependencies =
          [ Schema.Dependency.ByName "shinzui/baikai:baikai"
          , Schema.Dependency.ByName "shinzui/baikai:baikai-claude"
          , Schema.Dependency.ByName "shinzui/baikai:baikai-openai"
          , Schema.Dependency.ByName "shinzui/baikai:baikai-typesafe"
          ]
        }
      ]
    , dependencies =
      [ "MercuryTechnologies/claude"
      , "MercuryTechnologies/openai"
      , "garnix-io/cradle"
      , "composewell/streamly"
      , "haskell-servant/servant"
      , "snoyberg/http-client"
      -- mori://shinzui/typesafe-hs
      , "shinzui/typesafe-hs"
      , "ekmett/lens"
      ]
    , docs =
      [ Schema.DocRef::{
        , key = "typesafe-judgments"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some "TypeSafe closed-set judgments and structured answer evidence"
        , location = Schema.DocLocation.LocalFile "docs/user/typesafe-judgments.md"
        }
      , Schema.DocRef::{
        , key = "mcp-client"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "Connect to MCP servers, call approved tools, read resources and prompts, and supply credentials"
        , location = Schema.DocLocation.LocalFile "docs/user/mcp-client.md"
        }
      , Schema.DocRef::{
        , key = "getting-started"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "Install baikai, register providers, make your first blocking and streaming calls."
        , location = Schema.DocLocation.LocalFile "docs/user/getting-started.md"
        }
      , Schema.DocRef::{
        , key = "streaming"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "The AssistantMessageEvent algebra, fold patterns, and recovering partial output on failure."
        , location = Schema.DocLocation.LocalFile "docs/user/streaming.md"
        }
      , Schema.DocRef::{
        , key = "tools"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "Declaring tools, the ToolChoice options, and the two-turn round-trip pattern with appendToolResult."
        , location = Schema.DocLocation.LocalFile "docs/user/tools.md"
        }
      , Schema.DocRef::{
        , key = "models-and-providers"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "The generated catalog, hand-rolled Model records, the registry, and multi-host OpenAI-compat targets."
        , location =
            Schema.DocLocation.LocalFile "docs/user/models-and-providers.md"
        }
      , Schema.DocRef::{
        , key = "cli-providers"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "Driving claude -p and codex exec as subprocess providers: when to use them, configuration, response shape, and limitations."
        , location = Schema.DocLocation.LocalFile "docs/user/cli-providers.md"
        }
      , Schema.DocRef::{
        , key = "interactive-launches"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "Launching a local interactive agent CLI (Claude Code, Codex) that owns the terminal, tool loop, and session, versus the batch CLI providers."
        , location =
            Schema.DocLocation.LocalFile "docs/user/interactive-launches.md"
        }
      , Schema.DocRef::{
        , key = "unattended-agent-runs"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "The baikai agent run/show/list command, the KDL job format, layer precedence, the operator policy ceiling, and migrating a script that embeds provider flags today."
        , location =
            Schema.DocLocation.LocalFile "docs/user/unattended-agent-runs.md"
        }
      , Schema.DocRef::{
        , key = "agent-assets"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "Baikai.AgentAssets: pure provider-native path rules for local agent assets like skills and custom agents."
        , location = Schema.DocLocation.LocalFile "docs/user/agent-assets.md"
        }
      , Schema.DocRef::{
        , key = "kit"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "baikai-kit: the shared installer lifecycle for git-hosted kits of agent skills and subagents — clone/update, manifest parsing, install/uninstall, status, and session directories."
        , location = Schema.DocLocation.LocalFile "docs/user/kit.md"
        }
      , Schema.DocRef::{
        , key = "prompt-caching"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "The CacheRetention preference, host-aware long/short downgrade, and reading the cache read/write token and cost split back from Usage."
        , location = Schema.DocLocation.LocalFile "docs/user/prompt-caching.md"
        }
      , Schema.DocRef::{
        , key = "model-call-evidence"
        , kind = Schema.DocKind.Guide
        , audience = Schema.DocAudience.User
        , description = Some
            "What actually crossed the boundary to the provider: the requested/translated/observed split, the two digests, how much a record proves, strict mode, and what this deliberately is not."
        , location =
            Schema.DocLocation.LocalFile "docs/user/model-call-evidence.md"
        }
      ]
    , okfBundles =
      [ Schema.OkfBundle::{
        , name = "friction-log"
        , path = "docs/friction-log"
        , okfVersion = "0.2"
        , profile = Some "docs/friction-log/profile.dhall"
        , description = Some "Friction met while implementing plans, before triage into bug reports and requests"
        }
      , Schema.OkfBundle::{
        , name = "bug-reports"
        , path = "docs/bug-reports"
        , profile = Some "mori/bug-reports-profile.dhall"
        , okfVersion = "0.2"
        , description = Some "Defect reports against Baikai's shipped behavior"
        }
      , Schema.OkfBundle::{
        , name = "improvement-requests"
        , path = "docs/improvement-requests"
        , profile = Some "mori/improvement-requests-profile.dhall"
        , okfVersion = "0.1"
        , description = Some "Baikai-owned improvement requests"
        }
      , Schema.OkfBundle::{
        , name = "capabilities"
        , path = "docs/capabilities"
        , profile = Some "docs/capabilities/profile.dhall"
        , okfVersion = "0.2"
        , description = Some
            "What baikai provides today, one concept per capability, with evidence"
        }
      , Schema.OkfBundle::{
        , name = "reviews"
        , path = "docs/reviews"
        , profile = Some "docs/reviews/profile.dhall"
        , okfVersion = "0.2"
        , description = Some
            "Commit-pinned records of what was reviewed, by whom, and what came of it"
        }
      , Schema.OkfBundle::{
        , name = "user-documentation"
        , path = "docs/user"
        , profile = Some "mori/user-documentation-profile.dhall"
        , profileBinding = Some
            ( Schema.ProfileBinding.Published
                Schema.PinnedImport::{
                , publisher = "shinzui/okf-profiles"
                , publisherRef = Some
                    Schema.MoriRef::{ namespace = "shinzui", name = "okf-profiles" }
                , export = Some "documentation.userDocumentation"
                , version = Some "v0.13.1"
                , pin = Some
                    "sha256:3be4c39d128ef8a21e39d7ae4eaef29097801b343ab5672caaf7e30186a8f91a"
                }
            )
        , okfVersion = "0.2"
        , description = Some "Reader-facing Baikai product documentation"
        }
      ]
    }
