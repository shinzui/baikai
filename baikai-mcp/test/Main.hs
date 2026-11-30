module Main (main) where

import ClientSpec qualified
import LegacySpec qualified
import ModernHttpSpec qualified
import ProtocolSpec qualified
import Test.Tasty (defaultMain, testGroup)

main :: IO ()
main =
  defaultMain $
    testGroup
      "baikai-mcp"
      [ ProtocolSpec.tests,
        ModernHttpSpec.tests,
        LegacySpec.tests,
        ClientSpec.tests
      ]
