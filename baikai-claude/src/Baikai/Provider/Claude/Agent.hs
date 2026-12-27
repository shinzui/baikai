-- | Render the argument vector for an __unattended__ Claude Code run
-- from Baikai's provider-neutral unattended request type.
--
-- This module is intentionally separate from the other two Claude
-- surfaces. "Baikai.Provider.Claude.Cli" drives @claude -p@ as a batch
-- completion provider and returns a parsed response.
-- "Baikai.Provider.Claude.Interactive" starts the interactive terminal
-- UI and returns when the human quits. This module describes a run with
-- no terminal and no human, whose deliverable is the changed working
-- tree.
--
-- Every function here is pure: nothing is spawned, and the prompt is
-- carried as data rather than as an argument. A policy Claude Code
-- cannot express is refused with an 'AgentRenderError' before a process
-- would ever be created; it is never approximated with a near-miss
-- flag.
module Baikai.Provider.Claude.Agent
  ( ClaudeAgentConfig (executable, extraArgs, persistSession),
    defaultClaudeAgentConfig,
    claudeAgentCommand,
    claudeAgentThinking,
    claudePolicyArgs,
  )
where

import Baikai.Agent
  ( AgentCapability (..),
    AgentCommand (..),
    AgentOutputFormat (..),
    AgentPromptTransport (..),
    AgentProvider (..),
    AgentRenderError (..),
    AgentRunRequest,
    checkAbsolutePolicy,
    checkRawArgs,
  )
import Baikai.Evidence
  ( ThinkingAdjustment (..),
    ThinkingMode (..),
    ThinkingTranslation (..),
    noThinkingRequested,
  )
import Baikai.Prelude
import Baikai.ThinkingLevel (ThinkingLevel (..), renderThinkingLevel)
import Baikai.ToolPolicy (AgentPolicyInput (..))
import Data.Generics.Labels ()
import Data.Text qualified as Text

-- | Configuration for the unattended @claude@ process.
data ClaudeAgentConfig = ClaudeAgentConfig
  { -- | The program to run, either a bare name resolved on @PATH@ or
    -- an explicit path.
    executable :: !FilePath,
    -- | Raw provider defaults an application always wants. Rendered
    -- after every structured flag and before the request's own raw
    -- arguments.
    extraArgs :: ![Text],
    -- | Whether the run may leave a resumable session on disk.
    -- Defaults to 'False', which emits @--no-session-persistence@:
    -- automation runs are one-shot, and a session file nobody will
    -- clean up is just litter. The flag only works together with @-p@,
    -- which this renderer always emits.
    persistSession :: !Bool
  }
  deriving stock (Eq, Show, Generic)

defaultClaudeAgentConfig :: ClaudeAgentConfig
defaultClaudeAgentConfig =
  ClaudeAgentConfig
    { executable = "claude",
      extraArgs = mempty,
      persistSession = False
    }

-- | Render the executable, argument vector, and prompt transport for an
-- unattended Claude Code run, or refuse the request.
--
-- The prompt appears nowhere in the argument vector: the transport is
-- 'PromptOnStdin', so a prompt beginning with a dash cannot be mistaken
-- for a flag and cannot be swallowed by a preceding variadic flag such
-- as @--allowedTools@ or @--add-dir@.
--
-- No working-directory flag is rendered, because Claude Code has none.
-- The runner sets the child's working directory from the request's
-- @workingDir@ field.
--
-- The second half of the pair describes what the request's reasoning
-- effort became on that command line, including the one collapse this
-- renderer applies. The runner cannot derive it — it never imports a
-- vendor renderer — so it travels alongside the command.
claudeAgentCommand ::
  ClaudeAgentConfig ->
  AgentRunRequest ->
  Either AgentRenderError (AgentCommand, ThinkingTranslation)
claudeAgentCommand cfg req
  | req ^. #provider /= AgentClaude =
      Left (ProviderMismatch AgentClaude (req ^. #provider))
  | req ^. #effort == Just ThinkingPersistent = Left (UnsupportedEffort AgentClaude ThinkingPersistent)
  | otherwise = do
      checkRawArgs AgentClaude (req ^. #outputFormat == JsonFormat) (not (null (req ^. #safety . #allowedTools))) (cfg ^. #extraArgs <> req ^. #safety . #providerArgs)
      policy <- claudePolicyArgs (req ^. #safety . #policyInput) (req ^. #safety . #allowedTools)
      permission <- permissionModeArgs (req ^. #safety . #capability)
      pure
        ( AgentCommand
            { executable = cfg ^. #executable,
              arguments =
                ["-p"]
                  <> sessionArgs cfg
                  <> modelArgs req
                  <> effortArgs req
                  <> outputFormatArgs req
                  <> permission
                  <> policy
                  <> extraDirArgs req
                  <> fmap Text.unpack (cfg ^. #extraArgs)
                  <> fmap Text.unpack (req ^. #safety . #providerArgs),
              promptTransport = PromptOnStdin,
              promptText = req ^. #prompt
            },
          claudeAgentThinking req
        )

-- | What the request's reasoning effort became on the @claude@ command
-- line.
--
-- The adjustment is derived from 'claudeEffortValue' itself — recorded
-- exactly when the word that reaches @--effort@ differs from the
-- canonical level name — rather than from a table written beside it, so
-- the description cannot drift away from what the argument vector
-- actually carries. Today that is the single @minimal@ collapse, which
-- makes a run at @minimal@ and a run at @low@ produce byte-identical
-- command lines.
--
-- A request with no effort at all yields 'noThinkingRequested'. That is
-- a different fact from a request whose level the tool weakened: the
-- tool then applies its own default, and nothing was downgraded.
claudeAgentThinking :: AgentRunRequest -> ThinkingTranslation
claudeAgentThinking req = case req ^. #effort of
  Nothing -> noThinkingRequested
  Just lvl ->
    let wire = claudeEffortValue lvl
     in ThinkingTranslation
          { requested = Just lvl,
            mode = ThinkingModeFlag,
            effortText = Just wire,
            budgetTokens = Nothing,
            wireField = Just "--effort",
            displayText = Nothing,
            adjustments = [EffortClamped lvl wire | wire /= renderThinkingLevel lvl]
          }

-- | Map a capability profile onto Claude Code's @--permission-mode@.
--
-- The result is an 'Either' even though all three capabilities map
-- today. The type is the promise that an unmappable capability would be
-- refused rather than approximated: a later contributor adding a fourth
-- capability gets an incomplete-pattern warning pointing at this
-- decision instead of a silently missing flag.
permissionModeArgs :: AgentCapability -> Either AgentRenderError [String]
permissionModeArgs = \case
  -- Claude Code has no mode meaning exactly "may read, must not
  -- write". Of its six modes, `manual` and `dontAsk` can block waiting
  -- for a human and are unusable unattended, `acceptEdits` and
  -- `bypassPermissions` permit writes, and `auto` delegates the
  -- decision to a classifier whose behavior is not a stable contract.
  -- `plan` is the only mode that reliably does not modify the tree, at
  -- the documented cost of also framing the task as producing a plan.
  AgentReadOnly -> Right ["--permission-mode", "plan"]
  AgentEditWorkspace -> Right ["--permission-mode", "acceptEdits"]
  AgentFullAccess -> Right ["--permission-mode", "bypassPermissions"]

sessionArgs :: ClaudeAgentConfig -> [String]
sessionArgs cfg
  | cfg ^. #persistSession = []
  | otherwise = ["--no-session-persistence"]

-- | A blank model value must not produce @--model ""@, which Claude
-- rejects.
modelArgs :: AgentRunRequest -> [String]
modelArgs req = case Text.strip <$> req ^. #modelId of
  Nothing -> []
  Just "" -> []
  Just mid -> ["--model", Text.unpack mid]

-- | Claude's @--effort@ accepts @low|medium|high|xhigh|max@, but not
-- @minimal@ or @none@, so the two lowest Baikai levels map up to @low@.
-- This matches "Baikai.Provider.Claude.Interactive" exactly so the two
-- surfaces cannot drift.
effortArgs :: AgentRunRequest -> [String]
effortArgs req = case req ^. #effort of
  Nothing -> []
  Just lvl -> ["--effort", Text.unpack (claudeEffortValue lvl)]

claudeEffortValue :: ThinkingLevel -> Text
claudeEffortValue ThinkingNone = "low"
claudeEffortValue ThinkingMinimal = "low"
claudeEffortValue lvl = renderThinkingLevel lvl

-- | Ask @claude -p@ for a machine-readable result.
--
-- @--output-format@ takes @text@ (the default), @json@ (one result
-- object) or @stream-json@. Baikai models the first two: @text@ renders
-- nothing, because a flag that restates the default is noise a reader
-- has to check. The @json@ shape is the one
-- 'Baikai.Provider.Cli.Internal.decodeClaudeCliResult' already parses,
-- which is what lets an evidence record name the session and the model.
outputFormatArgs :: AgentRunRequest -> [String]
outputFormatArgs req = case req ^. #outputFormat of
  TextFormat -> []
  JsonFormat -> ["--output-format", "json"]

-- | Both Claude transports use the same argv boundaries. A grant may
-- contain spaces and commas. The path must still name the original file.
claudePolicyArgs :: Maybe AgentPolicyInput -> [Text] -> Either AgentRenderError [String]
claudePolicyArgs selected grants = do
  settings <- case selected of
    Nothing -> Right []
    Just (ClaudeSettingsFile path) -> do
      checkAbsolutePolicy AgentClaude path
      Right ["--settings", path]
    Just CodexHooksFile {} -> Left (SafetyNotExpressible AgentClaude "cannot use Codex hooks")
  if any invalid grants
    then Left (UnsupportedToolRestriction AgentClaude "expected nonblank grants that cannot be options")
    else Right (settings <> ["--allowedTools" | not (null grants)] <> map Text.unpack grants)
  where
    invalid t = Text.null (Text.strip t) || "-" `Text.isPrefixOf` Text.stripStart t || Text.any (== '\0') t

-- | Claude grants access here. Codex grants write access for its corresponding flag.
extraDirArgs :: AgentRunRequest -> [String]
extraDirArgs req =
  concatMap (\dir -> ["--add-dir", dir]) (req ^. #extraDirs)
