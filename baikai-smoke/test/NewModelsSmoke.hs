-- | Bounded, explicitly selected live acceptance. Never renders conversations,
-- exceptions, credentials, signatures, or encrypted reasoning items.
module NewModelsSmoke (runNewModels, credentialGroups) where

import Baikai
import Baikai.Error qualified as Err
import Baikai.Evidence qualified as Ev
import Baikai.Provider.Claude.Api (claudeMessagesProvider)
import Baikai.Provider.Claude.Internal.Request (normalizeToolCallId)
import Baikai.Provider.Claude.Internal.Stream (claudeMessagesStreamWith, liveSseDriver)
import ClaudeReplayCheck (matchesSignedReplay, signedBlocks)
import Control.Exception qualified as Exception
import Control.Lens ((&), (.~), (^.))
import Control.Monad (forM, forM_, when)
import Data.Aeson ((.=))
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy.Char8 qualified as LBS
import Data.Generics.Labels ()
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Vector qualified as Vector
import SmokeOptions (keysFor, missingKeys, selectModelCases)
import System.Environment (lookupEnv)
import System.IO (hPutStrLn, stderr)

credentialGroups :: [[String]]
credentialGroups = map keysFor ["openai", "anthropic"]

runNewModels :: Bool -> Maybe String -> IO Bool
runNewModels required selected = do
  env <- traverse (\name -> (name,) <$> lookupEnv name) (concat credentialGroups)
  workspace <- lookupEnv "ANTHROPIC_WORKSPACE_ID"
  let selectedCases = selectModelCases selected
      missing = missingKeys env [keys | keys <- credentialGroups, any (\(_, _, group, _) -> group == keys) selectedCases]
      preflightFailed = required && not (null missing)
  if preflightFailed
    then hPutStrLn stderr ("[baikai-smoke] missing required environment alternatives: " <> show missing)
    else pure ()
  when (null selectedCases) (hPutStrLn stderr "[baikai-smoke] no new-model cases selected")
  results <- forM selectedCases $ \(_, model, keys, toolsCase) ->
    if preflightFailed || keys `elem` missing
      then do
        let status = if preflightFailed then "failed" else "skipped"
            reason = if preflightFailed then "required_credentials_missing" else "credentials_missing"
        report model toolsCase status False reason 0 0 [] [] Nothing
      else runCase model keys workspace toolsCase
  LBS.putStrLn (Aeson.encode (Aeson.object ["schema" .= ("baikai.new-model-smoke/1" :: Text), "results" .= map snd results, "missing_environment_alternatives" .= missing]))
  pure (not (null selectedCases) && all fst results)

runCase :: Model -> [String] -> Maybe String -> Bool -> IO (Bool, Aeson.Value)
runCase model keys workspace toolsCase = do
  dispatched <- newIORef (0 :: Int)
  attempted <- newIORef (0 :: Int)
  observations <- newIORef ([] :: [Aeson.Value])
  historyValid <- newIORef True
  pendingReplay <- newIORef Nothing
  comparisons <- newIORef ([] :: [(Int, Bool)])
  let gpt62 = isGPT62 model
      checkedClaude = isCheckedClaude model
      checkClaudeReplay = checkedClaude && toolsCase
      checkDriver call meta emit = do
        pending <- atomicModifyIORef' pendingReplay (Nothing,)
        forM_ pending $ \(toolIds, blocks) -> do
          let matched = matchesSignedReplay toolIds blocks (call ^. #requestBody)
              count = length blocks
          -- Evaluate the comparison now so the summary retains no request data.
          count `seq` matched `seq` modifyIORef' comparisons (<> [(count, matched)])
        liveSseDriver call meta emit
      produce = claudeMessagesStreamWith checkDriver
  complete <-
    if checkClaudeReplay
      then do
        registry <- newProviderRegistryFrom [claudeMessagesProvider & #stream .~ produce & #complete .~ streamingComplete produce]
        pure (completeRequestWith registry)
      else pure completeRequest
  let opts =
        emptyOptions
          & #maxTokens .~ Just 4096
          & #thinking .~ Just (smokeEffort model toolsCase)
          & #responseFormat .~ (if gpt62 && not toolsCase then Just pongFormat else Nothing)
          & #timeoutMs .~ Just 120000
          & #apiKey .~ Just (ApiKeyEnvChain keys)
          & #headers .~ case (model ^. #api, workspace) of
            (AnthropicMessages, Just value) | not (null value) -> Map.singleton "anthropic-workspace-id" (Text.pack value)
            _ -> Map.empty
          & #evidence .~ Just (Ev.evidenceRequest "new-model-smoke")
      timestamp = "2041-03-17T09:26:53Z" :: Text
      timeTool =
        emptyTool
          { name = "get_time",
            description = "Return the test clock's exact UTC timestamp.",
            parameters = Aeson.object ["type" .= ("object" :: Text), "properties" .= Aeson.object [], "required" .= ([] :: [Text])]
          }
      ctx
        | toolsCase =
            let prompt = "Call get_time to read the test clock. Reply with its exact timestamp, unchanged. Do not guess the time."
                puzzle = "Before calling the clock, solve this synthetic check and give the count in a short progress message. Count the length-12 strings of digits 0, 1, and 2 with exactly five 1s, no equal neighbors, and a digit sum divisible by 7. "
                base = if gpt62 || checkClaudeReplay then systemUser "Use the synthetic test clock as the source of truth." (puzzle <> prompt) else contextOf [user prompt]
             in base & #tools .~ Vector.singleton timeTool
        | gpt62 = contextOf [user "Return a JSON object with answer set to pong."]
        | otherwise = contextOf [user "Reply with the single word pong."]
      dispatcher tc
        | tc ^. #name == "get_time" = modifyIORef' dispatched (+ 1) >> pure (toolResultText timestamp)
        | otherwise = pure (toolResultErrorText "unknown tool")
      loop remaining context = do
        modifyIORef' attempted (+ 1)
        resp <- complete model context opts
        modifyIORef' observations (<> [responseSummary resp])
        let valid = maybe False validEvidence (resp ^. #evidence) && all replayValid (Vector.toList (flattenAssistantBlocks resp))
        modifyIORef' historyValid (&& valid)
        if valid && resp ^. #message ^. #stopReason == ToolUse && responseError resp == Nothing && remaining > (1 :: Int)
          then do
            let calls = [tc | AssistantToolCall tc <- Vector.toList (flattenAssistantBlocks resp)]
            if null calls || any isCutOffToolCall calls
              then pure resp
              else do
                when checkClaudeReplay $
                  writeIORef pendingReplay (Just (map (normalizeToolCallId . (^. #id_)) calls, signedBlocks resp))
                appendToolResult context resp dispatcher >>= loop (remaining - 1)
          else pure resp
      validEvidence evidence =
        not checkedClaude
          || ( Ev.observedModel evidence == Ev.Observed (model ^. #modelId)
                 && evidence ^. #endpoint . #endpoint == Just "https://api.anthropic.com/v1/messages"
             )
  result <- trySync (loop (if toolsCase then 4 else 1) ctx)
  count <- readIORef dispatched
  attempts <- readIORef attempted
  observed <- readIORef observations
  validHistory <- readIORef historyValid
  replayChecks <- readIORef comparisons
  let observedTimestamp = case result of
        Right resp
          | toolsCase && timestamp `Text.isInfixOf` flattenAssistantText (flattenAssistantBlocks resp) -> Just timestamp
        _ -> Nothing
  let failure = case result of
        Left _ -> Just "exception"
        Right resp
          | responseError resp /= Nothing -> Just "provider_error"
          | not validHistory -> Just "missing_evidence_or_invalid_continuation"
          | resp ^. #message ^. #stopReason /= Stop -> Just "unfinished_response"
          | not (all replayValid (Vector.toList (flattenAssistantBlocks resp))) -> Just "invalid_reasoning_continuation"
          | toolsCase && count == 0 -> Just "dispatcher_not_called"
          | gpt62 && toolsCase && (count /= 1 || attempts < 2) -> Just "unexpected_tool_round_count"
          | toolsCase && not (isJust observedTimestamp) -> Just "timestamp_missing"
          | checkClaudeReplay && (length replayChecks /= attempts - 1 || any (not . snd) replayChecks) -> Just "signed_replay_mismatch"
          | checkClaudeReplay && not (any ((> 0) . fst) replayChecks) -> Just "signed_replay_missing"
          | gpt62 && not toolsCase && not (pongAnswer (flattenAssistantText (flattenAssistantBlocks resp))) -> Just "structured_answer_invalid"
          | not toolsCase && Text.null (flattenAssistantText (flattenAssistantBlocks resp)) -> Just "text_missing"
          | otherwise -> Nothing
  report model toolsCase (if isJust failure then "failed" else "passed") (attempts > 0) (maybe "ok" id failure) attempts count observed replayChecks observedTimestamp

isGPT62 :: Model -> Bool
isGPT62 model = model ^. #modelId `elem` ["gpt-6.2-astra", "gpt-6.2-sol"]

-- | Claude models whose observed model, endpoint and signed replay are checked.
isCheckedClaude :: Model -> Bool
isCheckedClaude model = model ^. #modelId `elem` ["claude-fable-5-2", "claude-opus-5-6", "claude-sonnet-5-6"]

smokeEffort :: Model -> Bool -> ThinkingLevel
smokeEffort model toolsCase
  | toolsCase && (isGPT62 model || isCheckedClaude model) = ThinkingHigh
  | otherwise = ThinkingLow

pongFormat :: ResponseFormat
pongFormat =
  JsonSchema $
    jsonSchemaFormat "pong_answer" schema & #strict .~ True
  where
    schema =
      Aeson.object
        [ "type" .= Aeson.String "object",
          "properties" .= Aeson.object ["answer" .= Aeson.object ["type" .= Aeson.String "string", "enum" .= [Aeson.String "pong"]]],
          "required" .= [Aeson.String "answer"],
          "additionalProperties" .= False
        ]

pongAnswer :: Text -> Bool
pongAnswer text =
  Aeson.decodeStrict (Text.encodeUtf8 text) == Just (Aeson.object ["answer" .= Aeson.String "pong"])

-- Keep opaque state opaque. A summary may be empty; its continuation must still
-- be suitable for the provider that emitted it.
replayValid :: AssistantContent -> Bool
replayValid (AssistantThinking t) = case t ^. #replayState of
  Just replay -> not (Vector.null (replay ^. #replayItems))
  Nothing -> t ^. #redacted || maybe False (not . Text.null) (t ^. #signature)
replayValid _ = True

responseSummary :: Response -> Aeson.Value
responseSummary resp =
  Aeson.object
    [ "observed_model" .= fmap Ev.observedModel (resp ^. #evidence),
      "endpoint" .= fmap (^. #endpoint) (resp ^. #evidence),
      "thinking_translation" .= fmap Ev.thinking (resp ^. #evidence),
      "response_id" .= (resp ^. #responseId),
      "provider_request_id" .= fmap Ev.providerRequestId (resp ^. #evidence),
      "error_category" .= fmap Err.category (responseError resp),
      "http_status" .= (responseError resp >>= Err.httpStatus),
      "stop_reason" .= show (resp ^. #message ^. #stopReason),
      "cost" .= (resp ^. #message ^. #usage ^. #cost),
      "reasoning_blocks" .= length [() | AssistantThinking _ <- Vector.toList (flattenAssistantBlocks resp)],
      "reasoning_continuation_valid" .= all replayValid (Vector.toList (flattenAssistantBlocks resp)),
      "signed_reasoning_blocks" .= length (signedBlocks resp)
    ]

report :: Model -> Bool -> Text -> Bool -> Text -> Int -> Int -> [Aeson.Value] -> [(Int, Bool)] -> Maybe Text -> IO (Bool, Aeson.Value)
report model toolsCase status ran detail attempts dispatches observations comparisons observedTimestamp = do
  let caseName = if toolsCase then "tools" else "text" :: Text
  hPutStrLn stderr ("[baikai-smoke] " <> Text.unpack (model ^. #modelId) <> " " <> Text.unpack caseName <> ": " <> Text.unpack status <> " (" <> Text.unpack detail <> ")")
  pure
    ( status /= "failed",
      Aeson.object
        [ "requested_model" .= (model ^. #modelId),
          "api" .= show (model ^. #api),
          "case" .= caseName,
          "status" .= status,
          "ran" .= ran,
          "detail" .= detail,
          "call_count" .= attempts,
          "tool_dispatch_count" .= dispatches,
          "options" .= Aeson.object ["max_tokens" .= (4096 :: Int), "thinking" .= renderThinkingLevel (smokeEffort model toolsCase), "timeout_ms" .= (120000 :: Int), "max_turns" .= (if toolsCase then 4 else 1 :: Int)],
          "responses" .= observations,
          "verified_test_timestamp" .= observedTimestamp,
          "signed_replay_checks" .= [Aeson.object ["signed_block_count" .= count, "equal" .= equal] | (count, equal) <- comparisons]
        ]
    )

trySync :: IO a -> IO (Either Exception.SomeException a)
trySync action = do
  result <- Exception.try action
  case result of
    Left err | Just (_ :: Exception.SomeAsyncException) <- Exception.fromException err -> Exception.throwIO err
    _ -> pure result
