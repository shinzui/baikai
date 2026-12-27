-- | CAP-15, docs/capabilities/subscription-cli-backends.md.
module Shape.Cap15 (shape) where

import Baikai
import Baikai.Provider.Claude.Cli qualified as ClaudeCli
import Shape.Fixtures (ctx, modelWithCliTag, opts)

shape :: IO Response
shape = do
  -- BEGIN CAP-15
  let cfg =
        ClaudeCli.defaultClaudeCliConfig
          { ClaudeCli.policyInput = Just (ClaudeSettingsFile "/private/job settings.json"),
            ClaudeCli.policyPermissions = defaultPolicyPermissions {allowClaudeSettings = True},
            ClaudeCli.allowedTools = ["Read", "Bash(echo a,b)"]
          }
  reg <- newProviderRegistryFrom [ClaudeCli.claudeCliProvider cfg]
  completeRequestWith reg modelWithCliTag ctx opts

-- END CAP-15
