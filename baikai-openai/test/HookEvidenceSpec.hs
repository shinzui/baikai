module HookEvidenceSpec (tests) where

import Baikai
import Baikai.Agent (AgentProvider (AgentCodex), agentRunRequest, defaultAgentCeiling)
import Baikai.Provider.OpenAI.Agent qualified as Agent
import Baikai.Provider.OpenAI.Cli qualified as Cli
import Baikai.Provider.OpenAI.HookEvidence
import Baikai.Provider.OpenAI.ReviewedHooks (CodexHookTurn (..), parseCodexHooks)
import CliProcessFixture (writeExecutable)
import Control.Lens ((&), (.~), (^.))
import Control.Monad (forM_)
import Data.Aeson (Value (Bool, Object, String), object, (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (parseEither)
import Data.ByteString.Char8 qualified as BS
import Data.Either (isLeft)
import Data.Text (Text)
import Streamly.Data.Stream qualified as Stream
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "app-server pre-tool evidence"
    [ reviewedPersistent,
      testCase "check the reviewed gate within the thread's inventory" $
        verify (inventory [gate]) @?= Right (),
      testCase "missing, duplicate and partial inventories fail" $ do
        assertBool "missing" (isLeft (verify (inventory [])))
        assertBool "ambiguous" (isLeft (verify (inventory [gate, gate])))
        assertBool "inventory error" (isLeft (verify (object ["data" .= [object ["errors" .= [True], "hooks" .= [gate]]]]))),
      testCase "only the exact reviewed and executable session gate qualifies" $
        mapM_
          (\(key, val) -> assertBool (show key) (isLeft (verify (inventory [KeyMap.insert key val gate]))))
          [ ("currentHash", String "changed"),
            ("trustStatus", String "untrusted"),
            ("trustStatus", String "modified"),
            ("source", String "user"),
            ("handlerType", String "prompt"),
            ("eventName", String "postToolUse"),
            ("enabled", Bool False),
            ("async", Bool True)
          ],
      testCase "structured denial survives a successful turn" $
        parse (hook "preToolUse" "blocked") @?= Right (Just (CodexPreToolUse "t" "u" "r" Blocked)),
      testCase "exit 7 is ordinary command failure" $
        parse (object ["method" .= ("item/completed" :: Text), "params" .= object ["item" .= object ["status" .= ("failed" :: Text), "exitCode" .= (7 :: Int)]]]) @?= Right Nothing,
      testCase "a different hook can also report blocked" $
        parse (hook "postToolUse" "blocked") @?= Right Nothing,
      testCase "hook failure, stop and completion are distinct" $
        traverse (parse . hook "preToolUse") ["failed", "stopped", "completed"]
          @?= Right [Just (CodexPreToolUse "t" "u" "r" x) | x <- [Failed, Stopped, Completed]],
      testCase "unknown or malformed evidence cannot be treated as success" $ do
        assertBool "unexpected status" (isLeft (parse (hook "preToolUse" "running")))
        assertBool "missing run" (isLeft (parse (object ["method" .= ("hook/completed" :: Text), "params" .= object []])))
    ]
  where
    verify = parseEither (requireReviewedPreToolUseHook "gate" "digest")
    inventory hooks = object ["data" .= [object ["errors" .= ([] :: [Value]), "hooks" .= (map Object hooks)]]]
    gate =
      KeyMap.fromList
        [ ("key", String "gate"),
          ("currentHash", String "digest"),
          ("source", String "sessionFlags"),
          ("eventName", String "preToolUse"),
          ("handlerType", String "command"),
          ("trustStatus", String "trusted"),
          ("enabled", Bool True),
          ("async", Bool False)
        ]
    parse = parseEither parsePreToolUseCompletion
    hook :: Text -> Text -> Value
    hook event status =
      object
        [ "method" .= ("hook/completed" :: Text),
          "params" .= object ["threadId" .= ("t" :: Text), "turnId" .= ("u" :: Text), "run" .= object ["id" .= ("r" :: Text), "eventName" .= event, "status" .= status]]
        ]

reviewedPersistent :: TestTree
reviewedPersistent = testCase "both reviewed paths send the Astra model and persistent effort" $
  withSystemTempDirectory "baikai-reviewed-persistent" $ \dir -> do
    let capture = dir </> "rpc.jsonl"
    exe <- writeExecutable dir "codex" fakeServer
    hooks <-
      either (assertFailure . show) pure $
        parseCodexHooks "{\"hooks\":{\"PreToolUse\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"gate\"}]}]}}"
    let cfg = Agent.defaultCodexAgentConfig & #executable .~ exe
        req = agentRunRequest AgentCodex dir "run" & #modelId .~ Just "gpt-6.3-astra" & #effort .~ Just ThinkingPersistent
        cliCfg = Cli.defaultCodexCliConfig & #executable .~ exe & #workingDir .~ Just dir
        model = emptyModel & #modelId .~ "gpt-6.3-astra" & #api .~ OpenAICompletionsCli
        opts = emptyOptions & #thinking .~ Just ThinkingPersistent
    unattended <- Agent.runCodexAgentWithHooks cfg req hooks
    batch <- Cli.withReviewedCodexCli cliCfg model [] hooks $ \session ->
      Cli.completeReviewedCodexCli session (contextOf [user "run"]) opts
    forM_ [unattended, batch >>= id] $ \result ->
      result @?= Right (CodexHookTurn "done" [CodexPreToolUse "t" "u" "r" Blocked])
    writeFile (dir </> "decline") ""
    let file = dir </> "hooks.json"
        input = Just (CodexHooksFile file)
        expected = ToolReport (Reported [BlockedHook "t" "u" "r", DeclinedItem "t" "u" "d"]) ReviewedTurnSuccess
        typed = cliCfg & #policyInput .~ input
    BS.writeFile file "{\"hooks\":{\"PreToolUse\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"gate\"}]}]}}"
    (report, _) <- Agent.runCodexAgentWithPolicy defaultAgentCeiling cfg (req & #safety . #policyInput .~ input & #outputLimit .~ Just 4096)
    report @?= expected
    scoped <- Cli.withReviewedCodexCli cliCfg model [] hooks $ \session ->
      Cli.completeReviewedCodexCliDetailed session (contextOf [user "run"]) opts
    fmap fst scoped @?= Right expected
    reg <- newProviderRegistryFrom [Cli.codexCliProvider typed]
    direct <- completeRequestWith reg model (contextOf [user "run"]) opts
    streamed <- Stream.fold (reassembleResponse model) (streamRequestWith reg model (contextOf [user "run"]) opts)
    forM_ [direct, streamed] $ \r -> do
      r ^. #toolReport @?= expected
      r ^. #responseId @?= Just "t"
      flattenAssistantText (r ^. #message . #content) @?= "done"
    strict <- completeRequestWith reg model emptyContext (opts & #evidence .~ Just (evidenceRequest "strict" & #strictness .~ EvidenceRequired EvidenceRequestedOnly))
    assertBool "no synthetic evidence" (responseError strict /= Nothing && strict ^. #evidence == Nothing)
    writeFile (dir </> "broken") ""
    let partial = ToolReport (Incomplete [BlockedHook "t" "u" "r", DeclinedItem "t" "u" "d"]) Unconfirmed
    failed <- completeRequestWith reg model (contextOf [user "run"]) opts
    failed ^. #toolReport @?= partial
    assertBool "broken stream is a failure" (responseError failed /= Nothing)
    aborted <- Cli.withReviewedCodexCli cliCfg model [] hooks $ \session ->
      Cli.completeReviewedCodexCliDetailed session (contextOf [user "run"]) opts
    fmap (\(reporting, result) -> (reporting, isLeft result)) aborted @?= Right (partial, True)
    frames <- BS.lines <$> BS.readFile capture
    requests <- traverse (either assertFailure pure . Aeson.eitherDecodeStrict') frames
    let parameters methodName key =
          [ KeyMap.lookup key params
          | Object msg <- requests,
            KeyMap.lookup "method" msg == Just (String methodName),
            Just (Object params) <- [KeyMap.lookup "params" msg]
          ]
    parameters "thread/start" "model" @?= replicate 8 (Just (String "gpt-6.3-astra"))
    parameters "turn/start" "effort" @?= replicate 8 (Just (String "persistent"))
  where
    fakeServer =
      unlines
        [ "#!/bin/sh",
          "while IFS= read -r line; do",
          "  printf '%s\\n' \"$line\" >> rpc.jsonl",
          "  case \"$line\" in",
          "    *\"\\\"method\\\":\\\"initialize\\\"\"*) echo '{\"id\":1,\"result\":{}}' ;;",
          "    *\"thread/start\"*)",
          "      sandbox=readOnly",
          "      case \"$line\" in *workspace-write*) sandbox=workspaceWrite ;; esac",
          "      printf '{\"id\":2,\"result\":{\"thread\":{\"id\":\"t\"},\"approvalPolicy\":\"never\",\"sandbox\":{\"type\":\"%s\"}}}\\n' \"$sandbox\" ;;",
          "    *\"hooks/list\"*) echo '{\"id\":3,\"result\":{\"data\":[{\"warnings\":[],\"errors\":[],\"hooks\":[{\"key\":\"gate\",\"currentHash\":\"digest\",\"source\":\"sessionFlags\",\"eventName\":\"preToolUse\",\"handlerType\":\"command\",\"trustStatus\":\"trusted\",\"enabled\":true,\"async\":false,\"command\":\"gate\",\"timeoutSec\":5}]}]}}' ;;",
          "    *\"turn/start\"*)",
          "      echo '{\"method\":\"hook/started\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"run\":{\"id\":\"r\",\"eventName\":\"preToolUse\"}}}'",
          "      echo '{\"method\":\"hook/completed\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"run\":{\"id\":\"r\",\"eventName\":\"preToolUse\",\"status\":\"blocked\"}}}'",
          "      echo '{\"id\":4,\"result\":{\"turn\":{\"id\":\"u\"}}}'",
          "      test ! -f decline || echo '{\"method\":\"item/completed\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"item\":{\"type\":\"fileChange\",\"id\":\"d\",\"status\":\"declined\"}}}'",
          "      test ! -f broken || exit 1",
          "      echo '{\"method\":\"turn/completed\",\"params\":{\"threadId\":\"t\",\"turn\":{\"id\":\"u\",\"status\":\"completed\",\"items\":[{\"type\":\"agentMessage\",\"id\":\"a\",\"text\":\"done\"}]}}}' ;;",
          "  esac",
          "done"
        ]
