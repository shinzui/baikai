{-# LANGUAGE OverloadedRecordDot #-}

-- | Asynchronous tool results: the 'ToolProgress' vocabulary, its JSON
-- persistence, the context predicates adapters use to refuse async
-- history, and the catalog fact that gates them.
module AsyncToolsSpec (tests) where

import Baikai
import Baikai.Models.Generated (anthropic_claude_haiku_5_5, anthropic_claude_opus_4_7)
import Baikai.Prelude
import Control.Concurrent (forkIO, killThread, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Exception qualified as Exception
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Lazy qualified as BL
import Data.ByteString.Lazy.Char8 qualified as BL8
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Text qualified as Text
import Data.Time (UTCTime, diffUTCTime, getCurrentTime)
import Data.Vector qualified as Vector
import Streamly.Data.Stream qualified as Stream
import System.Timeout (timeout)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "Asynchronous tool results"
    [ vocabularyTests,
      persistenceTests,
      contextTests,
      catalogTests,
      loopTests
    ]

runTestsCall :: ToolCall
runTestsCall = emptyToolCall {id_ = "toolu_01", name = "run_tests", arguments = Aeson.object []}

waitCall :: ToolCall
waitCall = emptyToolCall {id_ = "toolu_02", name = "wait", arguments = Aeson.object ["timeout_seconds" Aeson..= (120 :: Int)]}

callTurn :: [ToolCall] -> Message
callTurn calls =
  AssistantMessage
    AssistantPayload
      { content = Vector.fromList (map AssistantToolCall calls),
        usage = zeroUsage,
        stopReason = ToolUse,
        errorMessage = Nothing,
        timestamp = Nothing
      }

running, late :: Message
running = toolResultFromCall runTestsCall (toolResultRunningText "Started job 12.")
late = toolResultFromCall runTestsCall (toolResultText "227 passed, 1 failed: test_login")

vocabularyTests :: TestTree
vocabularyTests =
  testGroup
    "vocabulary"
    [ testCase "existing constructors build finished results" $ do
        map progressOf [toolResultText "a", toolResultErrorText "b", toolResultBlocks Vector.empty False]
          @?= [ToolFinished, ToolFinished, ToolFinished],
      testCase "a running result is running and never an error" $ do
        let r = toolResultRunningText "started"
        (progressOf r, r ^. #isError) @?= (ToolRunning, False),
      testCase "a stopped result is a final error ending with Anthropic's sentence" $ do
        let r = toolResultStopped
        (progressOf r, r ^. #isError) @?= (ToolFinished, True)
        assertBool "ends with the documented sentence" (stoppedToolCallSentence `Text.isSuffixOf` resultText r)
        stoppedToolCallSentence @?= "This tool call was stopped before it finished. Its outcome is unknown.",
      testCase "toolResultFromCallNow copies progress through" $ do
        msg <- toolResultFromCallNow runTestsCall (toolResultRunningText "started")
        payloadProgress msg @?= Just ToolRunning
    ]
  where
    progressOf (ToolResult {progress = p}) = p
    resultText (ToolResult {content = blocks}) = Text.concat [t | ToolResultText (TextContent t) <- Vector.toList blocks]

payloadProgress :: Message -> Maybe ToolProgress
payloadProgress (ToolResultMessage ToolResultPayload {progress = p}) = Just p
payloadProgress _ = Nothing

persistenceTests :: TestTree
persistenceTests =
  testGroup
    "persistence"
    [ testCase "a legacy record decodes as finished and re-encodes byte for byte" $ do
        let legacy = "{\"contents\":{\"content\":[{\"data\":{\"text\":\"done\"},\"type\":\"tool_result_text\"}],\"isError\":false,\"timestamp\":null,\"toolCallId\":\"toolu_01\",\"toolName\":\"run_tests\"},\"tag\":\"ToolResultMessage\"}"
        msg <- decodeMessage legacy
        payloadProgress msg @?= Just ToolFinished
        Aeson.encode msg @?= legacy,
      testCase "a running result round-trips and carries its progress key" $ do
        let bytes = Aeson.encode running
        assertBool ("progress key present: " <> BL8.unpack bytes) ("\"progress\":\"running\"" `isInfixOf'` bytes)
        decoded <- decodeMessage bytes
        decoded @?= running,
      testCase "a finished result omits the progress key" $
        assertBool "no progress key" (not ("progress" `isInfixOf'` Aeson.encode late)),
      testCase "a context without a wait tool encodes no waitTool key" $ do
        case Aeson.toJSON (addUser "hi" emptyContext) of
          Aeson.Object o -> KeyMap.member "waitTool" o @?= False
          other -> assertFailure (show other)
        case Aeson.toJSON (emptyContext & #waitTool .~ Just (WaitTool (Just 600))) of
          Aeson.Object o -> KeyMap.lookup "waitTool" o @?= Just (Aeson.object ["maxWaitSeconds" Aeson..= (600 :: Int)])
          other -> assertFailure (show other)
    ]
  where
    -- Messages persist inside stream events; 'StartPayload' is the
    -- public decoder that reaches the message parser.
    decodeMessage bytes = case Aeson.eitherDecode bytes of
      Left err -> assertFailure err >> fail err
      Right (v :: Aeson.Value) -> case Aeson.fromJSON (Aeson.object ["partial" Aeson..= v]) of
        Aeson.Error err -> assertFailure err >> fail err
        Aeson.Success StartPayload {partial = m} -> pure m

contextTests :: TestTree
contextTests =
  testGroup
    "context predicates"
    [ testCase "isWaitCall needs a declared wait tool" $ do
        isWaitCall emptyContext waitCall @?= False
        isWaitCall waitCtx waitCall @?= True
        isWaitCall waitCtx runTestsCall @?= False,
      testCase "hasAsyncToolHistory sees a running result" $
        hasAsyncToolHistory (contextOf [user "go", callTurn [runTestsCall], running]) @?= True,
      testCase "hasAsyncToolHistory sees a second result for one call" $
        hasAsyncToolHistory (contextOf [user "go", callTurn [runTestsCall], late, assistant "ok", late]) @?= True,
      testCase "hasAsyncToolHistory is false for ordinary history" $
        hasAsyncToolHistory (contextOf [user "go", callTurn [runTestsCall], late]) @?= False,
      testCase "refuseAsyncToolHistory refuses a wait tool and async history, and nothing else" $ do
        problemOf (refuseAsyncToolHistory waitCtx) @?= Just (Just (UnsupportedFeature "waitTool"))
        problemOf (refuseAsyncToolHistory (contextOf [user "go", callTurn [runTestsCall], running])) @?= Just (Just (UnsupportedFeature "messages"))
        problemOf (refuseAsyncToolHistory (contextOf [user "go", callTurn [runTestsCall], late])) @?= Nothing
        case refuseAsyncToolHistory waitCtx of
          Left e -> do
            e ^. #category @?= InvalidRequest
            e ^. #message @?= "this provider does not support asynchronous tool results; use a Claude Messages model whose catalog record has supportsAsyncTools"
          Right () -> assertFailure "expected a refusal"
    ]
  where
    waitCtx = emptyContext & #waitTool .~ Just defaultWaitTool
    problemOf = either (\e -> Just (e ^. #requestProblem)) (const Nothing)

catalogTests :: TestTree
catalogTests =
  testGroup
    "catalog"
    [ testCase "Haiku 5.5 supports async tools and Opus 4.7 does not" $ do
        asyncOf anthropic_claude_haiku_5_5 @?= Just True
        asyncOf anthropic_claude_opus_4_7 @?= Just False,
      testCase "a legacy compat record without the key decodes as unsupported" $ do
        let raw = case Aeson.toJSON (defaultAnthropicMessagesCompat {supportsAsyncTools = True}) of
              Aeson.Object o -> Aeson.Object (KeyMap.delete "supportsAsyncTools" o)
              other -> other
        case Aeson.fromJSON raw of
          Aeson.Success c -> supportsAsyncTools c @?= False
          Aeson.Error err -> assertFailure err
    ]
  where
    asyncOf m = case m ^. #compat of
      CompatAnthropicMessages c -> Just (supportsAsyncTools c)
      _ -> Nothing

-- 'Data.ByteString.Lazy' has no infix search; strict is enough here.
infix 4 `isInfixOf'`

isInfixOf' :: BL.ByteString -> BL.ByteString -> Bool
isInfixOf' needle hay = Text.pack (BL8.unpack needle) `Text.isInfixOf` Text.pack (BL8.unpack hay)

-- Async tool loop ------------------------------------------------------

loopApi :: Api
loopApi = Custom "baikai-async-loop-test"

loopModel :: Model
loopModel = emptyModel & #modelId .~ "async-loop-model" & #api .~ loopApi & #provider .~ "async-loop"

epoch :: UTCTime
epoch = read "2026-12-12 00:00:00 UTC"

-- | A provider that answers from a script and records each context it
-- was asked to continue.
data Script = Script
  { registry :: ProviderRegistry,
    seen :: IORef [Context]
  }

newScript :: [Response] -> IO Script
newScript responses = do
  reg <- newProviderRegistry
  pending <- newIORef responses
  seenRef <- newIORef []
  registerApiProviderWith reg $
    apiProviderWith
      loopApi
      (\_ _ _ -> Stream.fromList [])
      ( \m ctx _ -> do
          -- A model call takes time; this also lets a worker forked in
          -- the previous turn start before the loop can stop and kill it.
          threadDelay 20000
          atomicModifyIORef' seenRef (\cs -> (cs <> [ctx], ()))
          next <- atomicModifyIORef' pending (\case [] -> ([], Nothing); r : rs -> (rs, Just r))
          pure (maybe (errorResponse m epoch 0 (providerError "script exhausted")) (stamp m) next)
      )
  pure Script {registry = reg, seen = seenRef}
  where
    stamp m r = r & #model .~ m & #api .~ (m ^. #api) & #provider .~ (m ^. #provider)

turn :: StopReason -> [AssistantContent] -> Response
turn sr blocks =
  emptyResponse
    & #message
    .~ AssistantPayload
      { content = Vector.fromList blocks,
        usage = zeroUsage,
        stopReason = sr,
        errorMessage = Nothing,
        timestamp = Just epoch
      }

calling :: [ToolCall] -> Response
calling = turn ToolUse . map AssistantToolCall

saying :: Text -> Response
saying t = turn Stop [AssistantText (TextContent t)]

waitFor :: Text -> Int -> ToolCall
waitFor ident secs = emptyToolCall {id_ = ident, name = "wait", arguments = Aeson.object ["timeout_seconds" Aeson..= secs]}

lookupCall :: ToolCall
lookupCall = emptyToolCall {id_ = "toolu_03", name = "lookup", arguments = Aeson.object []}

loopContext0 :: Maybe Natural -> Context
loopContext0 limit =
  addUser "Run the tests, then tell me which test failed." emptyContext
    & #tools
    .~ Vector.fromList [mkTool "run_tests" "Start the tests." (Aeson.object []), mkTool "lookup" "Look something up." (Aeson.object [])]
    & #waitTool
    .~ Just (WaitTool limit)

-- | @run_tests@ starts a worker that finishes after @delayMs@; anything
-- else finishes at once.
slowTests :: Int -> IO ToolResult -> ToolCall -> IO AsyncDispatch
slowTests delayMs finish tc
  | tc ^. #name == "run_tests" = pure (DispatchStarted (toolResultRunningText "Started job 12.") (threadDelay (delayMs * 1000) >> finish))
  | otherwise = pure (DispatchFinished (toolResultText "found"))

-- | Each tool-result message as (call id, progress, isError, text).
results :: Context -> [(Text, ToolProgress, Bool, Text)]
results ctx =
  [ (p.toolCallId, p.progress, p.isError, Text.concat [t | ToolResultText (TextContent t) <- Vector.toList p.content])
  | ToolResultMessage p <- Vector.toList (ctx ^. #messages)
  ]

-- | The role sequence, with tool results shown by call id.
shape :: Context -> [Text]
shape ctx = map role (Vector.toList (ctx ^. #messages))
  where
    role = \case
      UserMessage _ -> "user"
      AssistantMessage _ -> "assistant"
      ToolResultMessage p -> "result:" <> p.toolCallId

finished :: IO ToolResult
finished = pure (toolResultText "227 passed, 1 failed: test_login")

loopTests :: TestTree
loopTests =
  testGroup
    "runAsyncToolLoop"
    [ testCase "a held wait ends with the completion: one user turn of the wait answer and the late result" $ do
        script <- newScript [calling [runTestsCall], calling [waitFor "toolu_02" 5], saying "test_login failed"]
        out <- runAsyncToolLoopWith script.registry 6 (slowTests 200 finished) loopModel (loopContext0 Nothing) emptyOptions
        shape out.loopContext @?= ["user", "assistant", "result:toolu_01", "assistant", "result:toolu_02", "result:toolu_01"]
        results out.loopContext
          @?= [ ("toolu_01", ToolRunning, False, "Started job 12."),
                ("toolu_02", ToolFinished, False, "A result arrived."),
                ("toolu_01", ToolFinished, False, "227 passed, 1 failed: test_login")
              ]
        out.loopResponse ^. #message . #stopReason @?= Stop
        out.abandonedCalls @?= Vector.empty
        seenContexts <- readIORef script.seen
        length seenContexts @?= 3
        fmap shape (lastMaybe seenContexts) @?= Just (shape out.loopContext),
      testCase "after an end_turn with work running, the late result is sent alone" $ do
        script <- newScript [calling [runTestsCall], saying "The tests are running.", saying "test_login failed"]
        out <- runAsyncToolLoopWith script.registry 6 (slowTests 100 finished) loopModel (loopContext0 Nothing) emptyOptions
        shape out.loopContext @?= ["user", "assistant", "result:toolu_01", "assistant", "result:toolu_01"]
        map (\(i, p, _, _) -> (i, p)) (results out.loopContext) @?= [("toolu_01", ToolRunning), ("toolu_01", ToolFinished)]
        out.abandonedCalls @?= Vector.empty,
      testCase "a wait beside another call is answered at once, not held" $ do
        script <- newScript [calling [runTestsCall], calling [lookupCall, waitFor "toolu_02" 30], saying "still running"]
        started <- getCurrentTime
        out <- runAsyncToolLoopWith script.registry 3 (slowTests 60000 finished) loopModel (loopContext0 (Just 30)) emptyOptions
        elapsed <- (`diffUTCTime` started) <$> getCurrentTime
        assertBool ("not held: " <> show elapsed) (elapsed < 5)
        drop 1 (results out.loopContext)
          @?= [ ("toolu_03", ToolFinished, False, "found"),
                ("toolu_02", ToolFinished, False, "No news. The wait ended after 0 seconds.")
              ]
        out.abandonedCalls @?= Vector.singleton runTestsCall,
      testCase "a wait with nothing running says so" $ do
        script <- newScript [calling [waitFor "toolu_02" 5], saying "nothing to wait for"]
        out <- runAsyncToolLoopWith script.registry 6 (slowTests 0 finished) loopModel (loopContext0 Nothing) emptyOptions
        results out.loopContext @?= [("toolu_02", ToolFinished, False, "No call is running.")],
      testCase "a worker that throws produces a final error result" $ do
        script <- newScript [calling [runTestsCall], calling [waitFor "toolu_02" 5], saying "the suite crashed"]
        out <- runAsyncToolLoopWith script.registry 6 (slowTests 100 (Exception.throwIO (userError "suite crashed"))) loopModel (loopContext0 Nothing) emptyOptions
        case reverse (results out.loopContext) of
          (callId, ToolFinished, True, body) : _ -> do
            callId @?= "toolu_01"
            assertBool ("names the exception: " <> Text.unpack body) ("suite crashed" `Text.isInfixOf` body)
          other -> assertFailure (show other),
      testCase "an exhausted budget kills the pending worker and reports it abandoned" $ do
        killed <- newEmptyMVar
        script <- newScript [calling [runTestsCall], saying "waiting"]
        let slow tc = do
              d <- slowTests 0 finished tc
              pure $ case d of
                DispatchStarted note _ -> DispatchStarted note (threadDelay 30000000 `Exception.finally` putMVar killed () >> finished)
                other -> other
        out <- runAsyncToolLoopWith script.registry 2 slow loopModel (loopContext0 Nothing) emptyOptions
        out.abandonedCalls @?= Vector.singleton runTestsCall
        observed <- timeout 2000000 (takeMVar killed)
        observed @?= Just ()
        out.loopResponse ^. #message . #stopReason @?= Stop,
      testCase "killing the caller during a held wait kills the worker" $ do
        killed <- newEmptyMVar
        holding <- newEmptyMVar
        script <- newScript [calling [runTestsCall], calling [waitFor "toolu_02" 30]]
        let slow tc
              | tc ^. #name == "run_tests" = pure (DispatchStarted (toolResultRunningText "Started.") ((putMVar holding () >> threadDelay 30000000) `Exception.finally` putMVar killed () >> finished))
              | otherwise = slowTests 0 finished tc
        loopThread <- forkIO (() <$ runAsyncToolLoopWith script.registry 6 slow loopModel (loopContext0 Nothing) emptyOptions)
        takeMVar holding
        threadDelay 100000
        killThread loopThread
        observed <- timeout 2000000 (takeMVar killed)
        observed @?= Just (),
      testCase "a missing wait tool makes no provider call" $ do
        script <- newScript [saying "unreachable"]
        out <- runAsyncToolLoopWith script.registry 6 (slowTests 0 finished) loopModel (loopContext0 Nothing & #waitTool .~ Nothing) emptyOptions
        fmap (^. #category) (responseError out.loopResponse) @?= Just InvalidRequest
        readIORef script.seen >>= (@?= 0) . length
    ]
  where
    lastMaybe xs = if null xs then Nothing else Just (last xs)
