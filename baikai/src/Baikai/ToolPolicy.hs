-- | Invocation-local authority and provider observations. Targets can contain
-- sensitive data. Keep reports out of model history and automatic telemetry.
module Baikai.ToolPolicy
  ( AgentPolicyInput (..),
    PolicyPermissions (..),
    defaultPolicyPermissions,
    ToolTarget (..),
    ToolRefusal (..),
    RefusalReport (..),
    CompletionReport (..),
    ToolReport (..),
    emptyToolReport,
    incompleteReport,
  )
where

import Data.Aeson (FromJSON, ToJSON)
import Data.Text (Text)
import GHC.Generics (Generic)

data AgentPolicyInput = ClaudeSettingsFile FilePath | CodexHooksFile FilePath
  deriving stock (Eq, Show, Generic)

data PolicyPermissions = PolicyPermissions
  {allowClaudeSettings :: !Bool, allowCodexHooks :: !Bool}
  deriving stock (Eq, Show, Generic)

defaultPolicyPermissions :: PolicyPermissions
defaultPolicyPermissions = PolicyPermissions False True

data ToolTarget = Command Text | FileTarget FilePath
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON, FromJSON)

-- | Native IDs are thread, turn and hook run (or item), in that order.
data ToolRefusal
  = RefusedTool (Maybe Text) (Maybe ToolTarget)
  | BlockedHook Text Text Text
  | DeclinedItem Text Text Text
  | ExecDeclinedItem (Maybe Text) (Maybe Text) (Maybe Text)
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON, FromJSON)

-- | Only 'Reported' certifies coverage of the provider's exposed events.
data RefusalReport = Unavailable | Reported [ToolRefusal] | Incomplete [ToolRefusal]
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON, FromJSON)

data CompletionReport = Unconfirmed | ClaudeSuccess | CodexExecSuccess | ReviewedTurnSuccess
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON, FromJSON)

data ToolReport = ToolReport
  {refusals :: !RefusalReport, completion :: !CompletionReport}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON, FromJSON)

emptyToolReport :: ToolReport
emptyToolReport = ToolReport Unavailable Unconfirmed

incompleteReport :: ToolReport -> ToolReport
incompleteReport report = ToolReport partial Unconfirmed
  where
    partial = case refusals report of
      Reported xs -> Incomplete xs
      other -> other
