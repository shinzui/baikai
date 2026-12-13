-- | OpenAI Chat Completions, OpenAI Responses and the Codex CLI cannot
-- carry asynchronous tool results or Claude's wait tool. Each refuses
-- them locally, before any driver call or process spawn.
module AsyncHistorySpec (tests) where

import Baikai
import Baikai.Prelude
import Baikai.Provider.OpenAI.Cli qualified as Cli
import Baikai.Provider.OpenAI.Internal.Request qualified as R
import Baikai.Provider.OpenAI.Internal.Stream qualified as S
import Baikai.Provider.OpenAI.Responses.Request qualified as RR
import Baikai.Provider.OpenAI.Responses.Stream qualified as RS
import Control.Exception (try)
import Data.Aeson qualified as A
import Data.IORef
import Data.Text qualified as T
import Data.Vector qualified as V
import Streamly.Data.Stream qualified as Stream
import Test.Tasty
import Test.Tasty.HUnit

chatModel, responsesModel :: Model
chatModel = emptyModel & #modelId .~ "fixture" & #api .~ OpenAIChatCompletions
responsesModel = chatModel & #api .~ OpenAIResponses

runTestsCall :: ToolCall
runTestsCall = emptyToolCall {id_ = "call_1", name = "run_tests", arguments = A.object []}

runningHistory, waitDeclared :: Context
runningHistory =
  contextOf
    [ user "run the tests",
      AssistantMessage ((emptyResponse ^. #message) & #content .~ V.singleton (AssistantToolCall runTestsCall) & #stopReason .~ ToolUse),
      toolResultFromCall runTestsCall (toolResultRunningText "still running")
    ]
waitDeclared = addUser "hi" emptyContext & #waitTool .~ Just defaultWaitTool

refusal :: Text
refusal = "this provider does not support asynchronous tool results; use a Claude Messages model whose catalog record has supportsAsyncTools"

tests :: TestTree
tests =
  testGroup
    "asynchronous tool history"
    [ testGroup "Chat Completions" [chatCase "running result" runningHistory "messages", chatCase "wait tool" waitDeclared "waitTool"],
      testGroup "Responses" [responsesCase "running result" runningHistory "messages", responsesCase "wait tool" waitDeclared "waitTool"],
      testGroup "Codex CLI" [cliCase "running result" runningHistory "messages", cliCase "wait tool" waitDeclared "waitTool"],
      testCase "the request mappers refuse with the documented message" $ do
        R.mapRequest chatModel runningHistory emptyOptions `refusedWith` refusal
        either Left (Right . const ()) (RR.mapRequest responsesModel waitDeclared emptyOptions) @?= Left refusal
    ]
  where
    refusedWith (Left msg) expected = msg @?= expected
    refusedWith (Right _) _ = assertFailure "expected a local refusal"

    expectRefusal es path = case [e | EventError p <- es, Just e <- [p ^. #errorInfo]] of
      [e] -> do
        e ^. #category @?= InvalidRequest
        e ^. #requestProblem @?= Just (UnsupportedFeature path)
        e ^. #message @?= refusal
      _ -> assertFailure (show es)

    chatCase label ctx path = testCase (label <> " is refused with zero driver calls") $ do
      calls <- newIORef (0 :: Int)
      es <- Stream.toList (S.openaiChatStreamWith (\_ _ _ _ _ -> modifyIORef' calls (+ 1)) chatModel ctx emptyOptions)
      readIORef calls >>= (@?= 0)
      expectRefusal es path

    responsesCase label ctx path = testCase (label <> " is refused with zero driver calls") $ do
      calls <- newIORef (0 :: Int)
      es <- Stream.toList (RS.openaiResponsesStreamWith (\_ _ _ _ _ -> modifyIORef' calls (+ 1)) responsesModel ctx emptyOptions)
      readIORef calls >>= (@?= 0)
      expectRefusal es path

    cliCase label ctx path = testCase (label <> " is refused before spawning") $ do
      let cfg = Cli.defaultCodexCliConfig & #executable .~ "/nonexistent-baikai-async-test"
      result <- try ((Cli.codexCliProvider cfg ^. #complete) chatModel ctx emptyOptions) :: IO (Either BaikaiError Response)
      case result of
        Left e -> e ^. #requestProblem @?= Just (UnsupportedFeature path)
        Right r -> assertFailure (show r)
