module Main (main) where

import AuthSpec qualified
import ClientSpec qualified
import JsonSchemaSpec qualified
import LegacySpec qualified
import ModernHttpSpec qualified
import ProtocolSpec qualified
import ResourcePromptSpec qualified
import StreamSpec qualified
import Test.Tasty (defaultMain, testGroup)
import ToolSpec qualified

main :: IO ()
main =
  defaultMain $
    testGroup
      "baikai-mcp"
      [ ProtocolSpec.tests,
        ModernHttpSpec.tests,
        LegacySpec.tests,
        ClientSpec.tests,
        JsonSchemaSpec.tests,
        ToolSpec.tests,
        AuthSpec.tests,
        ResourcePromptSpec.tests,
        StreamSpec.tests
      ]
