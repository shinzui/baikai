{-# LANGUAGE OverloadedRecordDot #-}

module ResponsesSpec (tests) where

import Baikai hiding (model, schema)
import Baikai.Models.Generated (openai_gpt_6_1_sol, openai_gpt_6_2_astra, openai_gpt_6_2_sol, openai_gpt_6_3_astra, openai_gpt_6_astra, openai_gpt_6_luna, openai_gpt_6_sol)
import Baikai.Provider.OpenAI.Responses.Request qualified as R
import Control.Lens ((&), (.~))
import Control.Monad (forM_)
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KM
import Data.Either (isLeft)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Vector qualified as V
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "Responses request mapping"
    [ testCase "none is preserved only for catalog models that accept it" $
        forM_ [(openai_gpt_6_sol, "none", []), (openai_gpt_6_luna, "none", []), (openai_gpt_6_astra, "low", [EffortClamped ThinkingNone "low"]), (openai_gpt_6_1_sol, "low", [EffortClamped ThinkingNone "low"])] $ \(m, wire, changes) -> do
          req <- mapped m emptyContext (emptyOptions & #thinking .~ Just ThinkingNone)
          field "reasoning" req.requestBody @?= Just (object ["effort" .= (wire :: Text)])
          req.translation.adjustments @?= changes,
      testCase "Astra 6.3, Sol, GPT-6.1 Sol, and Luna catalog bindings retain Responses shaping and replay identity" $
        forM_ [openai_gpt_6_3_astra, openai_gpt_6_sol, openai_gpt_6_1_sol, openai_gpt_6_luna] $ \m -> do
          m.api @?= OpenAIResponses
          let opts = emptyOptions & #thinking .~ Just ThinkingLow & #temperature .~ Just 0.5 & #topP .~ Just 0.8
              thoughtForModel = emptyThinkingContent & #replayState .~ Just (ThinkingReplay OpenAIResponses m.modelId (V.singleton reasoningItem))
              response = emptyResponse & #message . #content .~ V.fromList [AssistantThinking thoughtForModel, AssistantToolCall (ToolCall "call_7" "lookup" (object ["x" .= (1 :: Int)]))] & #message . #stopReason .~ ToolUse
              ctx = contextOf [user "go"] & #tools .~ V.singleton tool
          first <- mapped m ctx opts
          field "model" first.requestBody @?= Just (String m.modelId)
          field "reasoning" first.requestBody @?= Just (object ["effort" .= ("low" :: Text)])
          field "temperature" first.requestBody @?= Nothing
          field "top_p" first.requestBody @?= Nothing
          next <- appendToolResult ctx response (\_ -> pure (toolResultText "found"))
          second <- mapped m next opts
          let items = inputItems second
          items !! 1 @?= reasoningItem
          field "call_id" (items !! 2) @?= Just (String "call_7")
          field "call_id" (items !! 3) @?= Just (String "call_7"),
      testCase "GPT-6.2 and GPT-6.3 bindings put reusable instructions first with default or marked caching" $
        forM_ [openai_gpt_6_2_astra, openai_gpt_6_2_sol, openai_gpt_6_3_astra] $ \m -> do
          m.api @?= OpenAIResponses
          let ctx = systemUser "stable" "question"
              developer fields = object ["role" .= String "developer", "content" .= [object (["type" .= String "input_text", "text" .= String "stable"] <> fields)]]
              sample = emptyOptions & #temperature .~ Just 0.5 & #topP .~ Just 0.8
          forM_ [ThinkingNone, ThinkingMinimal] $ \effort -> do
            ordinary <- mapped m ctx (sample & #thinking .~ Just effort)
            field "instructions" ordinary.requestBody @?= Nothing
            field "temperature" ordinary.requestBody @?= Nothing
            field "top_p" ordinary.requestBody @?= Nothing
            field "reasoning" ordinary.requestBody @?= Just (object ["effort" .= String "low"])
            ordinary.translation.adjustments @?= [EffortClamped effort "low", SamplingDroppedUnsupportedModel ["temperature", "top_p"]]
            take 1 (inputItems ordinary) @?= [developer []]
          forM_ [(CacheRetentionShort, "30m"), (CacheRetentionLong, "12h")] $ \(duration, ttl) -> do
            marked <- mapped m ctx (emptyOptions & #cacheRetention .~ Just duration)
            field "instructions" marked.requestBody @?= Nothing
            field "prompt_cache_options" marked.requestBody @?= Just (object ["ttl" .= String ttl])
            take 1 (inputItems marked) @?= [developer ["prompt_cache_breakpoint" .= object ["mode" .= String "explicit"]]]
          absent <- mapped m (contextOf [user "question"]) emptyOptions
          field "instructions" absent.requestBody @?= Nothing
          map (field "role") (inputItems absent) @?= [Just (String "user")],
      testCase "persistent adds exactly one clock and requires compatible automatic tool choice" $ do
        let m = openai_gpt_6_3_astra
            persistent = emptyOptions & #thinking .~ Just ThinkingPersistent
        defaultReq <- mapped m emptyContext emptyOptions
        field "reasoning" defaultReq.requestBody @?= Nothing
        fixed <- mapped m emptyContext (emptyOptions & #thinking .~ Just ThinkingMax)
        field "reasoning" fixed.requestBody @?= Just (object ["effort" .= String "max"])
        field "tools" fixed.requestBody @?= Nothing
        structured <- mapped m (emptyContext & #tools .~ V.singleton tool) (emptyOptions & #responseFormat .~ Just JsonObject)
        field "text" structured.requestBody @?= Just (object ["format" .= object ["type" .= String "json_object"]])
        case field "tools" structured.requestBody of
          Just (Array tools) -> map (field "type") (V.toList tools) @?= [Just (String "function")]
          _ -> assertFailure "missing function declaration"
        let malformed = m & #compat .~ CompatOpenAIResponses (openaiResponsesCompatFor m & #supportedReasoningEfforts .~ Just [ThinkingPersistent])
        assertBool "persistent is not a fixed effort" (isLeft (R.mapRequest malformed emptyContext emptyOptions))
        forM_ [Nothing, Just ToolChoiceAuto] $ \choice -> do
          req <- mapped m emptyContext (persistent & #toolChoice .~ choice)
          field "tools" req.requestBody @?= Just (Aeson.toJSON [object ["type" .= String "clock"]])
          req.translation.mode @?= ThinkingModePersistent
        forM_ [ToolChoiceNone, ToolChoiceSpecific "lookup", ToolChoiceRequired] $ \choice ->
          assertBool "clock must be available" (isLeft (R.mapRequest m emptyContext (persistent & #toolChoice .~ Just choice)))
        forM_ [openai_gpt_6_2_astra, m & #reasoning .~ False] $ \unsupported ->
          assertBool "reject unsupported model" (isLeft (R.mapRequest unsupported emptyContext persistent)),
      testCase "legacy compatibility JSON retains top-level default instructions" $ do
        let old = object ["supportsSamplingParameters" .= True, "supportsLongCacheRetention" .= True, "supportsPromptCacheOptions" .= False]
        compat <- either assertFailure pure (Aeson.eitherDecode (Aeson.encode old))
        compat @?= defaultOpenAIResponsesCompat
        req <- mapped (model & #compat .~ CompatOpenAIResponses compat) (systemUser "legacy" "question") emptyOptions
        field "instructions" req.requestBody @?= Just (String "legacy")
        map (field "role") (inputItems req) @?= [Just (String "user")],
      testCase "generated GPT-6.2 routes strict answer schemas through text.format" $
        forM_ [openai_gpt_6_2_astra, openai_gpt_6_2_sol, openai_gpt_6_3_astra] $ \m -> do
          let pong =
                object
                  [ "type" .= String "object",
                    "properties" .= object ["answer" .= object ["type" .= String "string", "enum" .= [String "pong"]]],
                    "required" .= [String "answer"],
                    "additionalProperties" .= False
                  ]
              opts = emptyOptions & #responseFormat .~ Just (JsonSchema (jsonSchemaFormat "pong_answer" pong & #strict .~ True))
          req <- mapped m (contextOf [user "answer"]) opts
          field "text" req.requestBody @?= Just (object ["format" .= object ["type" .= String "json_schema", "name" .= String "pong_answer", "schema" .= pong, "strict" .= True]]),
      testCase "stateless request carries text, image, system, cap and metadata" $ do
        let ctx =
              (systemUser "system instruction" "hello")
                & #messages .~ V.singleton (UserMessage UserPayload {content = V.fromList [UserText (TextContent "hello"), UserImage (ImageContent "abc" "image/png")], timestamp = Nothing})
            opts = emptyOptions & #maxTokens .~ Just 321 & #metadata .~ Map.singleton "test" (String "value")
        req <- mapped model ctx opts
        field "model" req.requestBody @?= Just (String "renamed-responses-model")
        field "instructions" req.requestBody @?= Just (String "system instruction")
        field "store" req.requestBody @?= Just (Bool False)
        field "stream" req.requestBody @?= Just (Bool True)
        field "max_output_tokens" req.requestBody @?= Just (Number 321)
        field "include" req.requestBody @?= Just (Aeson.toJSON (["reasoning.encrypted_content"] :: [Text]))
        let rendered = Text.pack (show (field "input" req.requestBody))
        assertBool "image encoded inline" ("data:image/png;base64,YWJj" `Text.isInfixOf` rendered)
        assertBool "text is present" ("hello" `Text.isInfixOf` rendered)
        field "metadata" req.requestBody @?= Just (object ["test" .= ("value" :: Text)]),
      testCase "assistant plain text has a valid easy-message input shape" $ do
        req <- mapped model (contextOf [assistant "previous answer"]) emptyOptions
        inputItems req @?= [object ["role" .= ("assistant" :: Text), "content" .= ("previous answer" :: Text)]],
      testCase "empty summary and encrypted items persist into the next tool request" $ do
        let decoded = Aeson.eitherDecode (Aeson.encode thought)
        persisted <- either assertFailure pure decoded
        let response =
              emptyResponse
                & #message . #content .~ V.fromList [AssistantThinking persisted, AssistantToolCall (ToolCall "call_7" "lookup" (object ["x" .= (1 :: Int)]))]
                & #message . #stopReason .~ ToolUse
            ctx = contextOf [user "go"] & #tools .~ V.singleton tool
        next <- appendToolResult ctx response (\_ -> pure (toolResultText "found"))
        req <- mapped model next emptyOptions
        let items = inputItems req
        take 1 (drop 1 items) @?= [reasoningItem]
        field "call_id" (items !! 2) @?= Just (String "call_7")
        field "type" (items !! 2) @?= Just (String "function_call")
        field "call_id" (items !! 3) @?= Just (String "call_7")
        field "output" (items !! 3) @?= Just (String "found")
        field "previous_response_id" req.requestBody @?= Nothing
        req.translation @?= R.describeThinking model emptyOptions,
      testCase "every accepted effort survives; none and minimal adjust with evidence" $ do
        forM_ [ThinkingNone, ThinkingMinimal, ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax] $ \level -> do
          let opts = emptyOptions & #thinking .~ Just level
              clamped = level < ThinkingLow
              expected = if clamped then "low" else renderThinkingLevel level
          req <- mapped model emptyContext opts
          field "reasoning" req.requestBody @?= Just (object ["effort" .= expected])
          req.translation @?= R.describeThinking model opts
          req.translation.adjustments @?= [EffortClamped level "low" | clamped],
      testCase "sampling restriction is visible even without thinking" $ do
        let opts = emptyOptions & #temperature .~ Just 0.5 & #topP .~ Just 0.8
        req <- mapped model emptyContext opts
        field "temperature" req.requestBody @?= Nothing
        field "top_p" req.requestBody @?= Nothing
        req.translation.adjustments @?= [SamplingDroppedUnsupportedModel ["temperature", "top_p"]]
        supported <- mapped (model & #compat .~ CompatOpenAIResponses defaultOpenAIResponsesCompat) emptyContext opts
        field "temperature" supported.requestBody @?= Just (Number 0.5),
      testCase "function tools keep permissive schemas and supported choices" $ do
        let ctx = emptyContext & #tools .~ V.singleton tool
        forM_ [ToolChoiceAuto, ToolChoiceNone, ToolChoiceRequired, ToolChoiceSpecific "lookup"] $ \choice -> do
          req <- mapped model ctx (emptyOptions & #toolChoice .~ Just choice)
          field "tool_choice" req.requestBody @?= case choice of
            ToolChoiceAuto -> Nothing
            ToolChoiceNone -> Just (String "none")
            ToolChoiceRequired -> Just (String "required")
            ToolChoiceSpecific name -> Just (object ["type" .= ("function" :: Text), "name" .= name])
          case field "tools" req.requestBody of
            Just (Array tools) -> do
              field "type" (V.head tools) @?= Just (String "function")
              field "strict" (V.head tools) @?= Just (Bool False)
              field "parameters" (V.head tools) @?= Just schema
            _ -> assertFailure "missing tools"
        rejected emptyContext (emptyOptions & #toolChoice .~ Just ToolChoiceRequired)
        rejected ctx (emptyOptions & #toolChoice .~ Just (ToolChoiceSpecific "missing")),
      testCase "JSON schema and JSON object use Responses text.format" $ do
        strict <- mapped model emptyContext (emptyOptions & #responseFormat .~ Just (JsonSchema (jsonSchemaFormat "answer" schema & #strict .~ True)))
        field "text" strict.requestBody @?= Just (object ["format" .= object ["type" .= ("json_schema" :: Text), "name" .= ("answer" :: Text), "schema" .= schema, "strict" .= True]])
        plain <- mapped model emptyContext (emptyOptions & #responseFormat .~ Just JsonObject)
        field "text" plain.requestBody @?= Just (object ["format" .= object ["type" .= ("json_object" :: Text)]]),
      testCase "cache requests follow endpoint TTL contract" $ do
        req <- mapped model emptyContext (emptyOptions & #cacheRetention .~ Just CacheRetentionShort)
        field "prompt_cache_options" req.requestBody @?= Just (object ["ttl" .= ("30m" :: Text)])
        rejected emptyContext (emptyOptions & #cacheRetention .~ Just CacheRetentionLong),
      testCase "unsupported options fail instead of disappearing" $
        forM_ [emptyOptions & #seed .~ Just 1, emptyOptions & #stopSequences .~ ["stop"], emptyOptions & #frequencyPenalty .~ Just 1, emptyOptions & #presencePenalty .~ Just 1, emptyOptions & #metadata .~ Map.singleton "bad" (Number 1)] (rejected emptyContext),
      testCase "foreign, malformed and duplicate replay fails without exposing payload" $ do
        forM_ [replay & #replayApi .~ AnthropicMessages, replay & #replayModel .~ "other", replay & #replayItems .~ V.empty, replay & #replayItems .~ V.singleton (object []), replay & #replayItems .~ V.fromList [reasoningItem, reasoningItem]] $ \bad -> do
          let ctx = addResponse (emptyResponse & #message . #content .~ V.singleton (AssistantThinking (thought & #replayState .~ Just bad))) emptyContext
          case R.mapRequest model ctx emptyOptions of
            Left err -> assertBool "error contains no opaque data" (not ("SECRET" `Text.isInfixOf` err))
            Right _ -> assertFailure "invalid replay accepted",
      testCase "Anthropic state and incomplete calls cannot be replayed" $ do
        forM_ [AssistantThinking (emptyThinkingContent & #signature .~ Just "sig"), AssistantThinking emptyThinkingContent, AssistantToolCall (ToolCall "call_1" "lookup" (String "{"))] $ \block ->
          rejected (addResponse (emptyResponse & #message . #content .~ V.singleton block) emptyContext) emptyOptions
    ]
  where
    rejected ctx opts = case R.mapRequest model ctx opts of
      Left _ -> pure ()
      Right _ -> assertFailure "expected local rejection"

model :: Model
model =
  openai_gpt_6_astra
    & #api .~ OpenAIResponses
    & #modelId .~ "renamed-responses-model"
    & #compat
      .~ CompatOpenAIResponses
        ( defaultOpenAIResponsesCompat
            & #supportedReasoningEfforts .~ Just [ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax]
            & #supportsSamplingParameters .~ False
            & #supportsPromptCacheOptions .~ True
        )

schema :: Value
schema = object ["type" .= ("object" :: Text), "properties" .= object ["x" .= object ["type" .= ("integer" :: Text)]]]

tool :: Tool
tool = mkTool "lookup" "Look up x" schema

reasoningItem :: Value
reasoningItem = object ["type" .= ("reasoning" :: Text), "id" .= ("rs_7" :: Text), "summary" .= ([] :: [Value]), "encrypted_content" .= ("SECRET" :: Text), "status" .= ("completed" :: Text)]

replay :: ThinkingReplay
replay = ThinkingReplay OpenAIResponses "renamed-responses-model" (V.singleton reasoningItem)

thought :: ThinkingContent
thought = emptyThinkingContent & #replayState .~ Just replay

mapped :: Model -> Context -> Options -> IO R.PreparedRequest
mapped m ctx opts = either (assertFailure . Text.unpack) pure (R.mapRequest m ctx opts)

field :: Aeson.Key -> Value -> Maybe Value
field k (Object o) = KM.lookup k o
field _ _ = Nothing

inputItems :: R.PreparedRequest -> [Value]
inputItems req = case field "input" req.requestBody of
  Just (Array xs) -> V.toList xs
  _ -> []
