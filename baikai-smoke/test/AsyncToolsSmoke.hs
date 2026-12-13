{-# LANGUAGE OverloadedRecordDot #-}

-- | Live acceptance for asynchronous tool results on Claude Messages
-- (plan 108). A @run_tests@ tool answers "still running" at once and
-- finishes three seconds later; 'runAsyncToolLoop' must carry the
-- running result, the model's wait or end of turn, and the late result
-- to a final answer that names the failing test.
--
-- The printed summary never contains conversation text, thinking,
-- signatures or credentials.
module AsyncToolsSmoke (runAsyncCase) where

import Baikai
import Baikai.Error qualified as Err
import Baikai.Evidence qualified as Ev
import Baikai.Models.Generated qualified as Models
import Baikai.Provider.Claude.Api (claudeMessagesProvider)
import Control.Concurrent (threadDelay)
import Control.Exception qualified as Exception
import Control.Lens ((&), (.~), (^.))
import Control.Monad (when)
import Data.Aeson ((.=))
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy.Char8 qualified as LBS
import Data.Generics.Labels ()
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Vector qualified as Vector
import SmokeOptions (keyPresent, keysFor)
import System.Environment (lookupEnv)
import System.Exit (exitFailure)
import System.IO (hPutStrLn, stderr)

-- | Run one selected async case. Exits non-zero on failure, and on a
-- missing key when keys are required.
runAsyncCase :: Bool -> String -> IO ()
runAsyncCase required name = do
  let keys = keysFor "anthropic"
  present <- any keyPresent <$> traverse lookupEnv keys
  case caseModel name of
    Nothing -> hPutStrLn stderr ("[baikai-smoke] unknown async case " <> name) >> exitFailure
    Just (model, effort)
      | not present -> do
          hPutStrLn stderr "[baikai-smoke] no Anthropic key; skipping async case."
          when required exitFailure
      | otherwise -> do
          (ok, summary) <- runCase name model effort keys
          LBS.putStrLn (Aeson.encode summary)
          if ok then pure () else exitFailure

caseModel :: String -> Maybe (Model, ThinkingLevel)
caseModel = \case
  "async-haiku55-loop" -> Just (Models.anthropic_claude_haiku_5_5, ThinkingLow)
  -- High effort, so signed thinking must survive the running and late
  -- results under the append-only rule.
  "async-fable52-loop" -> Just (Models.anthropic_claude_fable_5_2, ThinkingHigh)
  _ -> Nothing

failingTest :: Text
failingTest = "test_login"

runCase :: String -> Model -> ThinkingLevel -> [String] -> IO (Bool, Aeson.Value)
runCase name model effort keys = do
  workspace <- lookupEnv "ANTHROPIC_WORKSPACE_ID"
  observations <- newIORef ([] :: [Response])
  let counting =
        claudeMessagesProvider
          & #complete
            .~ ( \m ctx opts -> do
                   resp <- (claudeMessagesProvider ^. #complete) m ctx opts
                   modifyIORef' observations (<> [resp])
                   pure resp
               )
  registry <- newProviderRegistryFrom [counting]
  let opts =
        emptyOptions
          & #maxTokens .~ Just 4096
          & #thinking .~ Just effort
          & #timeoutMs .~ Just 120000
          & #apiKey .~ Just (ApiKeyEnvChain keys)
          & #headers .~ maybe Map.empty (\w -> if null w then Map.empty else Map.singleton "anthropic-workspace-id" (Text.pack w)) workspace
          & #evidence .~ Just (Ev.evidenceRequest "async-tools-smoke")
      runTests =
        mkTool
          "run_tests"
          "Start the project's test suite. The suite takes a while: the first result says it is running, and the final result arrives later."
          (Aeson.object ["type" .= ("object" :: Text), "properties" .= Aeson.object []])
      ctx =
        systemUser
          "You run the project's tests with run_tests. Its final result arrives after a running result; use wait to pause for it, then answer."
          "Run the tests, then tell me which test failed."
          & #tools .~ Vector.singleton runTests
          & #waitTool .~ Just (WaitTool (Just 600))
      dispatcher tc
        | tc ^. #name == "run_tests" =
            pure
              ( DispatchStarted
                  (toolResultRunningText "Started job 12. The tests are still running.")
                  (threadDelay 3000000 >> pure (toolResultText ("227 passed, 1 failed: " <> failingTest)))
              )
        | otherwise = pure (DispatchFinished (toolResultErrorText "unknown tool"))
  result <- Exception.try (runAsyncToolLoopWith registry 6 dispatcher model ctx opts) :: IO (Either Exception.SomeException AsyncToolLoopResult)
  responses <- readIORef observations
  let finalText = either (const "") (\r -> flattenAssistantText (flattenAssistantBlocks r.loopResponse)) result
      history = either (const []) (\r -> Vector.toList (r.loopContext ^. #messages)) result
      resultsFor = [(p ^. #toolCallId, p ^. #progress) | ToolResultMessage p <- history]
      runningThenFinal =
        or
          [ any (\(j, (c, pr)) -> j > i && c == cid && pr == ToolFinished) (zip [0 :: Int ..] resultsFor)
          | (i, (cid, ToolRunning)) <- zip [0 :: Int ..] resultsFor
          ]
      waitCalled = or [tc ^. #name == "wait" | AssistantMessage p <- history, AssistantToolCall tc <- Vector.toList (p ^. #content)]
      -- Whether the assistant turn just before the late result ended its
      -- turn rather than calling a tool.
      endTurnBeforeLate = case [i | (i, ToolResultMessage p) <- zip [0 :: Int ..] history, p ^. #progress == ToolFinished, isLate (p ^. #toolCallId) i] of
        i : _ -> case [p | (j, AssistantMessage p) <- zip [0 :: Int ..] history, j < i] of
          [] -> False
          ps -> (last ps) ^. #stopReason == Stop
        [] -> False
      isLate cid i = any (\(j, m) -> j < i && isRunning cid m) (zip [0 :: Int ..] history)
      isRunning cid = \case
        ToolResultMessage p -> p ^. #toolCallId == cid && p ^. #progress == ToolRunning
        _ -> False
      final = either (const Nothing) (Just . (.loopResponse)) result
      observedModel = final >>= (^. #evidence) >>= observedText . Ev.observedModel
      abandoned = either (const 0) (Vector.length . (.abandonedCalls)) result
      failure
        | Left _ <- result = Just "exception"
        | Just err <- final >>= responseError = Just ("provider_error:" <> Text.pack (show (Err.category err)))
        | not (failingTest `Text.isInfixOf` finalText) = Just "failing_test_not_named"
        | not runningThenFinal = Just "running_and_final_result_missing"
        | observedModel /= Just (model ^. #modelId) = Just "observed_model_mismatch"
        | abandoned /= 0 = Just "calls_abandoned"
        | otherwise = Nothing
      status = if isNothing failure then "passed" else "failed" :: Text
  hPutStrLn stderr ("[baikai-smoke] " <> name <> ": " <> Text.unpack status <> maybe "" (\f -> " (" <> Text.unpack f <> ")") failure)
  pure
    ( isNothing failure,
      Aeson.object
        [ "schema" .= ("baikai.async-tools-smoke/1" :: Text),
          "case" .= name,
          "status" .= status,
          "detail" .= maybe "ok" id failure,
          "requested_model" .= (model ^. #modelId),
          "observed_model" .= observedModel,
          "endpoint" .= (final >>= (^. #evidence) >>= (^. #endpoint . #endpoint)),
          "model_calls" .= length responses,
          "wait_called" .= waitCalled,
          "end_turn_before_late_result" .= endTurnBeforeLate,
          "running_then_final" .= runningThenFinal,
          "abandoned_calls" .= abandoned,
          "options" .= Aeson.object ["max_tokens" .= (4096 :: Int), "thinking" .= renderThinkingLevel effort, "timeout_ms" .= (120000 :: Int), "budget" .= (6 :: Int)],
          "responses" .= map responseSummary responses
        ]
    )
  where
    observedText = \case
      Ev.Observed t -> Just t
      _ -> Nothing

responseSummary :: Response -> Aeson.Value
responseSummary resp =
  Aeson.object
    [ "stop_reason" .= show (resp ^. #message . #stopReason),
      "tool_calls" .= [tc ^. #name | AssistantToolCall tc <- Vector.toList (flattenAssistantBlocks resp)],
      "thinking_blocks" .= length [() | AssistantThinking _ <- Vector.toList (flattenAssistantBlocks resp)],
      "error_category" .= fmap Err.category (responseError resp),
      "http_status" .= (responseError resp >>= Err.httpStatus),
      "cost" .= (resp ^. #message . #usage . #cost),
      "has_evidence" .= isJust (resp ^. #evidence)
    ]
