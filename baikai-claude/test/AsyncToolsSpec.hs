{-# LANGUAGE OverloadedRecordDot #-}

-- | Claude Messages asynchronous tool results: the wire encoding of the
-- wait tool and running results, every local refusal, and assembly of a
-- streamed @wait@ call.
module AsyncToolsSpec (tests) where

import Baikai hiding (delta, messages, model)
import Baikai.Models.Generated (anthropic_claude_haiku_5_5, anthropic_claude_opus_4_7)
import Baikai.Provider.Claude.Cli qualified as Cli
import Baikai.Provider.Claude.Internal.Stream (claudeMessagesStreamWith)
import Claude.Streaming qualified as C
import Contract (assertErrorContract)
import Control.Exception (try)
import Control.Lens ((%~), (&), (.~), (^.))
import Control.Monad (forM_)
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson.Key (Key)
import Data.Aeson.KeyMap qualified as KM
import Data.IORef (atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Text (Text)
import Data.Text qualified as T
import Data.Vector qualified as V
import Streamly.Data.Stream qualified as Stream
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "asynchronous tool results"
    [ wireTests,
      refusalTests,
      testCase "a streamed wait call assembles as an ordinary tool call" $ do
        response <- streamingComplete (claudeMessagesStreamWith (\_ _ emit -> send waitTurn emit)) model asyncContext options
        responseError response @?= Nothing
        response ^. #message . #stopReason @?= ToolUse
        [tc | AssistantToolCall tc <- V.toList (response ^. #message . #content)]
          @?= [ToolCall "toolu_02" "wait" (object ["timeout_seconds" .= (120 :: Int)])]
        isWaitCall asyncContext (ToolCall "toolu_02" "wait" (object [])) @?= True
    ]

model :: Model
model = anthropic_claude_haiku_5_5

options :: Options
options = emptyOptions & #apiKey .~ Just (ApiKeyLiteral "offline-key")

runTests :: Tool
runTests = mkTool "run_tests" "Start the test suite." (object ["type" .= ("object" :: Text), "properties" .= object []])

callTurn :: [ToolCall] -> Message
callTurn calls =
  AssistantMessage
    ( (emptyResponse ^. #message)
        & #content .~ V.fromList (map AssistantToolCall calls)
        & #stopReason .~ ToolUse
    )

runCall, waitCall :: ToolCall
runCall = ToolCall "toolu_01" "run_tests" (object [])
waitCall = ToolCall "toolu_02" "wait" (object ["timeout_seconds" .= (120 :: Int)])

running, late, waitAnswer :: Message
running = toolResultFromCall runCall (toolResultRunningText "Started job 12.")
late = toolResultFromCall runCall (toolResultText "227 passed, 1 failed: test_login")
waitAnswer = toolResultFromCall waitCall (toolResultText "A result arrived.")

-- | The request after the running result: tools, a wait tool limited to
-- 600 seconds, the forced call, and its running result.
asyncContext :: Context
asyncContext =
  systemUser "be brief" "Run the tests, then tell me which test failed."
    & #tools .~ V.singleton runTests
    & #waitTool .~ Just (WaitTool (Just 600))
    & #messages %~ (<> V.fromList [callTurn [runCall], running])

-- | The request after the wait call: its answer and the late result.
lateContext :: Context
lateContext = asyncContext & #messages %~ (<> V.fromList [callTurn [waitCall], waitAnswer, late])

capture :: Model -> Context -> IO (Value, Int)
capture selected ctx = do
  body <- newIORef Null
  calls <- newIORef (0 :: Int)
  let driver call _ emit = do
        atomicModifyIORef' calls (\n -> (n + 1, ()))
        writeIORef body (call ^. #requestBody)
        send (textTurn ["done"]) emit
  _ <- streamingComplete (claudeMessagesStreamWith driver) selected ctx options
  (,) <$> readIORef body <*> readIORef calls

wireTests :: TestTree
wireTests =
  testGroup
    "wire"
    [ testCase "the wait tool follows the caller's tools and a running result has status and no is_error" $ do
        (raw, _) <- capture model asyncContext
        let tools = arr (field "tools" raw)
        V.length tools @?= 2
        (tools V.!? 0 >>= field "name") @?= Just (String "run_tests")
        tools V.!? 1 @?= Just (object ["type" .= ("wait_20261101" :: Text), "name" .= ("wait" :: Text), "max_wait_seconds" .= (600 :: Int)])
        contentAt 2 (messages raw)
          @?= V.singleton (object ["type" .= ("tool_result" :: Text), "tool_use_id" .= ("toolu_01" :: Text), "status" .= ("running" :: Text), "content" .= ("Started job 12." :: Text)]),
      testCase "the wait answer and the late result follow the wait call as results-only user messages" $ do
        (raw, _) <- capture model lateContext
        let msgs = messages raw
        V.length msgs @?= 6
        V.map (field "role") (V.drop 3 msgs) @?= V.fromList (map (Just . String) ["assistant", "user", "user"])
        contentAt 4 msgs @?= V.singleton (object ["type" .= ("tool_result" :: Text), "tool_use_id" .= ("toolu_02" :: Text), "content" .= ("A result arrived." :: Text), "is_error" .= False])
        contentAt 5 msgs @?= V.singleton (object ["type" .= ("tool_result" :: Text), "tool_use_id" .= ("toolu_01" :: Text), "content" .= ("227 passed, 1 failed: test_login" :: Text), "is_error" .= False]),
      testCase "a wait tool without a limit sends only its type and name" $ do
        (raw, _) <- capture model (emptyContext & #waitTool .~ Just defaultWaitTool & addUser "hi")
        field "tools" raw @?= Just (Array (V.singleton (object ["type" .= ("wait_20261101" :: Text), "name" .= ("wait" :: Text)]))),
      testCase "an empty running result omits content" $ do
        let ctx = asyncContext & #messages %~ (\ms -> V.init ms `V.snoc` toolResultFromCall runCall (toolResultRunningText ""))
        (raw, _) <- capture model ctx
        contentAt 2 (messages raw) @?= V.singleton (object ["type" .= ("tool_result" :: Text), "tool_use_id" .= ("toolu_01" :: Text), "status" .= ("running" :: Text)]),
      testCase "the tool cache breakpoint lands on the wait tool" $ do
        body <- newIORef Null
        let driver call _ emit = writeIORef body (call ^. #requestBody) >> send (textTurn ["done"]) emit
        _ <- streamingComplete (claudeMessagesStreamWith driver) model asyncContext (options & #cacheRetention .~ Just CacheRetentionShort)
        raw <- readIORef body
        let tools = arr (field "tools" raw)
        (tools V.!? 0 >>= field "cache_control") @?= Nothing
        (tools V.!? 1 >>= field "cache_control") @?= Just (object ["type" .= ("ephemeral" :: Text)]),
      testCase "a context without async features sends no wait tool and no status" $ do
        let plain = systemUser "be brief" "Run the tests." & #tools .~ V.singleton runTests & #messages %~ (<> V.fromList [callTurn [runCall], late])
        (raw, _) <- capture model plain
        V.length (arr (field "tools" raw)) @?= 1
        contentAt 2 (messages raw)
          @?= V.singleton (object ["type" .= ("tool_result" :: Text), "tool_use_id" .= ("toolu_01" :: Text), "content" .= ("227 passed, 1 failed: test_login" :: Text), "is_error" .= False])
        -- The same context on a model without async support is not refused.
        (_, calls) <- capture anthropic_claude_opus_4_7 plain
        calls @?= 1
    ]

refusalTests :: TestTree
refusalTests =
  testGroup
    "local refusals before the driver"
    [ refused "a wait tool on a model without async support" anthropic_claude_opus_4_7 (emptyContext & #waitTool .~ Just defaultWaitTool & addUser "hi") "supportsAsyncTools",
      refused "async history on a model without async support" anthropic_claude_opus_4_7 asyncContext "supportsAsyncTools",
      refused "async history without the wait tool" model (asyncContext & #waitTool .~ Nothing) "requires Context.waitTool",
      refused "a caller tool named wait beside the wait tool" model (asyncContext & #tools .~ V.fromList [runTests, mkTool "wait" "mine" (object ["type" .= ("object" :: Text)])]) "named wait",
      refused "a running answer to the wait call" model (lateContext & #messages %~ (\ms -> V.take 4 ms <> V.fromList [toolResultFromCall waitCall (toolResultRunningText "hold")])) "messages[4]: a running result must answer a call to a tool declared in Context.tools",
      refused "a running result marked as an error" model (asyncContext & #messages %~ (\ms -> V.init ms `V.snoc` toolResultFromCall runCall (toolResultRunningText "x" & #isError .~ True))) "messages[2]: a running result cannot be an error",
      refused "a result after a final result" model (lateContext & #messages %~ (<> V.fromList [assistant "noted", late])) "messages[7]: call toolu_01 already has a final result",
      refused "two results for one call with no response between them" model (asyncContext & #messages %~ (`V.snoc` late)) "messages[3]: call toolu_01 already has a result in this user turn",
      refused "a tool result after a user message in the same user turn" model (asyncContext & #messages %~ (\ms -> V.init ms <> V.fromList [user "any news?", running])) "messages[3]: a tool result follows a user message",
      refused "a wait limit outside 1 to 86400 seconds" model (asyncContext & #waitTool .~ Just (WaitTool (Just 0))) "maxWaitSeconds",
      testCase "the Claude Code CLI refuses a wait tool before spawning" $ do
        let cfg = Cli.defaultClaudeCliConfig & #executable .~ "/nonexistent-baikai-async-test"
        result <- try ((Cli.claudeCliProvider cfg ^. #complete) model asyncContext emptyOptions) :: IO (Either BaikaiError Response)
        case result of
          Left e -> e ^. #requestProblem @?= Just (UnsupportedFeature "waitTool")
          Right r -> assertFailure (show r)
    ]
  where
    refused label selected ctx needle = testCase label $ do
      sent <- newIORef (0 :: Int)
      let never _ _ _ = atomicModifyIORef' sent (\n -> (n + 1, ()))
          opts = options & #apiKey .~ Just (ApiKeyEnvChain [])
      events <- Stream.toList (claudeMessagesStreamWith never selected ctx opts)
      assertErrorContract events
      response <- streamingComplete (claudeMessagesStreamWith never) selected ctx opts
      fmap (.category) (responseError response) @?= Just InvalidRequest
      let message = maybe "" (.message) (responseError response)
      assertBool ("message names the problem: " <> T.unpack message) (needle `T.isInfixOf` message)
      readIORef sent >>= (@?= 0)

-- Stream fixtures -----------------------------------------------------

send :: [Value] -> (Either BaikaiError C.StreamPayload -> IO ()) -> IO ()
send frames emit = forM_ frames $ \raw -> case C.decodeStreamEvent raw of
  Left err -> assertFailure err
  Right (Left _) -> assertFailure "expected a successful stream event"
  Right (Right ev) -> emit (Right (C.eventPayload ev))

start :: Value
start = object ["type" .= ("message_start" :: Text), "message" .= object ["id" .= ("msg" :: Text), "type" .= ("message" :: Text), "role" .= ("assistant" :: Text), "model" .= model.modelId, "content" .= ([] :: [Value]), "usage" .= object ["input_tokens" .= (5 :: Int), "output_tokens" .= (0 :: Int)]]]

block :: Int -> Value -> Value
block n b = object ["type" .= ("content_block_start" :: Text), "index" .= n, "content_block" .= b]

delta :: Int -> Value -> Value
delta n d = object ["type" .= ("content_block_delta" :: Text), "index" .= n, "delta" .= d]

stopBlock :: Int -> Value
stopBlock n = object ["type" .= ("content_block_stop" :: Text), "index" .= n]

end :: Text -> [Value]
end reason = [object ["type" .= ("message_delta" :: Text), "delta" .= object ["stop_reason" .= reason], "usage" .= object ["output_tokens" .= (5 :: Int)]], object ["type" .= ("message_stop" :: Text)]]

textTurn :: [Text] -> [Value]
textTurn deltas =
  [start, block 0 (object ["type" .= String "text", "text" .= String ""])]
    <> [delta 0 (object ["type" .= String "text_delta", "text" .= d]) | d <- deltas]
    <> [stopBlock 0]
    <> end "end_turn"

-- | A response that calls @wait@ with @{"timeout_seconds": 120}@.
waitTurn :: [Value]
waitTurn =
  [ start,
    block 0 (object ["type" .= ("tool_use" :: Text), "id" .= ("toolu_02" :: Text), "name" .= ("wait" :: Text), "input" .= object []]),
    delta 0 (object ["type" .= ("input_json_delta" :: Text), "partial_json" .= ("{\"timeout_" :: Text)]),
    delta 0 (object ["type" .= ("input_json_delta" :: Text), "partial_json" .= ("seconds\": 120}" :: Text)]),
    stopBlock 0
  ]
    <> end "tool_use"

-- JSON access ---------------------------------------------------------

field :: Key -> Value -> Maybe Value
field k (Object o) = KM.lookup k o
field _ _ = Nothing

arr :: Maybe Value -> V.Vector Value
arr (Just (Array xs)) = xs
arr _ = V.empty

messages :: Value -> V.Vector Value
messages raw = arr (field "messages" raw)

contentAt :: Int -> V.Vector Value -> V.Vector Value
contentAt n xs = arr (xs V.!? n >>= field "content")
