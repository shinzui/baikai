{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedRecordDot #-}

-- | Internal request mapping for the OpenAI Chat Completions provider.
--
-- This module is exposed for provider tests and debugging but is not covered by PVP
-- compatibility guarantees. Import the public provider module for stable application code.
module Baikai.Provider.OpenAI.Internal.Request
  ( mapRequest,
  )
where

import Baikai.Compat
  ( OpenAICompletionsCompat (..),
    ThinkingFormat (..),
  )
import Baikai.Content qualified as Content
import Baikai.Context (Context (..))
import Baikai.Context qualified as Context
import Baikai.Error qualified as Error
import Baikai.Message qualified as Msg
import Baikai.Model (Model, openaiCompletionsCompatFor)
import Baikai.Options (Options (..))
import Baikai.Provider.OpenAI.Internal.Cache qualified as Cache
import Baikai.Provider.OpenAI.Shape (resolveSupportedEffort)
import Baikai.ResponseFormat (JsonSchemaFormat (..), ResponseFormat (..))
import Baikai.ThinkingLevel (ThinkingLevel (..))
import Baikai.Tool qualified as Tool
import Control.Lens ((^.))
import Control.Monad (unless, when)
import Data.Aeson qualified as Aeson
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Lazy qualified as BSL
import Data.Generics.Labels ()
import Data.List (nub, sort)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Vector (Vector)
import Data.Vector qualified as Vector
import OpenAI.V1.Chat.Completions qualified as Chat
import OpenAI.V1.Models qualified as OpenAIModels
import OpenAI.V1.ResponseFormat qualified as RF
import OpenAI.V1.Tool qualified as OpenAITool
import OpenAI.V1.ToolCall qualified as ToolCall

-- ============================================================
-- Request mapping: Context and Options onto the SDK's request record.
-- ============================================================

mapRequest ::
  Model -> Context -> Options -> Either Text Chat.CreateChatCompletion
mapRequest m ctx opts = do
  when (opts ^. #thinking == Just ThinkingPersistent) (Left "OpenAI Chat Completions does not support persistent reasoning")
  _ <- Cache.chatCachePlan m opts
  either (Left . Error.message) pure (Context.refuseAssistantDataHistory ctx >> Context.refuseAssistantReplayHistory ctx >> Context.refuseAsyncToolHistory ctx)
  let capability = openaiCompletionsCompatFor m
      forced = case opts ^. #toolChoice of
        Just Tool.ToolChoiceRequired -> True
        Just (Tool.ToolChoiceSpecific _) -> True
        _ -> False
  unless (capability.supportsToolCalls || (Vector.null (ctx ^. #tools) && not forced)) $
    Left "This model does not support tools on OpenAI Chat Completions; use OpenAI Responses for tool calling"
  case capability.supportedReasoningEfforts of
    Just levels
      | null levels || ThinkingPersistent `elem` levels || levels /= sort (nub levels) ->
          Left "supportedReasoningEfforts must be nonempty, unique, ordered fixed efforts"
    _ -> pure ()
  mapM_
    ( \msg -> case msg of
        Msg.AssistantMessage payload ->
          mapM_
            ( \block -> case block of
                Content.AssistantThinking th
                  | Just _ <- Content.replayState th ->
                      Left "This endpoint cannot replay provider-scoped reasoning state; use its originating API and model"
                _ -> pure ()
            )
            (payload ^. #content)
        _ -> pure ()
    )
    (ctx ^. #messages)
  body <- traverse mapMessage (Vector.toList (ctx ^. #messages))
  let compat = openaiCompletionsCompatFor m
      prefix = case ctx ^. #systemPrompt of
        Nothing -> []
        Just sp ->
          [ Chat.System
              { Chat.content = Vector.singleton Chat.Text {Chat.text = sp},
                Chat.name = Nothing
              }
          ]
      mt = fromMaybe (m ^. #maxOutputTokens) (opts ^. #maxTokens)
      maxTokensField =
        if mt == 0 then Nothing else Just mt
      toolsField =
        if Vector.null (ctx ^. #tools)
          then Nothing
          else Just (Vector.map (mkOpenAITool compat) (ctx ^. #tools))
      toolChoiceField = fmap mkOpenAIToolChoice (opts ^. #toolChoice)
      -- The model's capability is consulted before the host's wire
      -- shape, and for the same reason Shape.injectThinkingShape does
      -- it in that order: a host may speak a good reasoning dialect
      -- while the model selected on it cannot reason at all.
      reasoningEffortField =
        if m ^. #reasoning
          then applyThinkingFormat compat (opts ^. #thinking)
          else Nothing
      responseFormatField =
        fmap (mkOpenAIResponseFormat compat) (opts ^. #responseFormat)
  pure
    Chat._CreateChatCompletion
      { Chat.messages = Vector.fromList (prefix <> body),
        Chat.model = OpenAIModels.Model (m ^. #modelId),
        Chat.max_completion_tokens = maxTokensField,
        Chat.temperature = if compat.supportsSamplingParameters then opts ^. #temperature else Nothing,
        Chat.top_p = if compat.supportsSamplingParameters then opts ^. #topP else Nothing,
        Chat.stop = nonEmptyStops (opts ^. #stopSequences),
        Chat.seed = fmap fromIntegral (opts ^. #seed),
        Chat.frequency_penalty = opts ^. #frequencyPenalty,
        Chat.presence_penalty = opts ^. #presencePenalty,
        Chat.tools = toolsField,
        Chat.tool_choice = toolChoiceField,
        Chat.reasoning_effort = reasoningEffortField,
        Chat.response_format = responseFormatField
      }

-- | The wire wants an absent field for "no stop sequences", and
-- 'Baikai.Options.stopSequences' says that with an empty list — the one
-- representation, where @Nothing@ and @Just []@ used to be two.
nonEmptyStops :: [Text] -> Maybe (Vector.Vector Text)
nonEmptyStops [] = Nothing
nonEmptyStops xs = Just (Vector.fromList xs)

-- | Map a baikai 'ResponseFormat' onto the upstream OpenAI
-- 'RF.ResponseFormat'. 'JsonObject' becomes plain-JSON mode;
-- 'JsonSchema' becomes a named, optionally-strict schema. The
-- schema 'Value' is forwarded verbatim.
mkOpenAIResponseFormat :: OpenAICompletionsCompat -> ResponseFormat -> RF.ResponseFormat
mkOpenAIResponseFormat _ JsonObject = RF.JSON_Object
mkOpenAIResponseFormat compat (JsonSchema f) =
  RF.JSON_Schema
    { RF.json_schema =
        RF.JSONSchema
          { RF.description = Nothing,
            RF.name = f.name,
            RF.schema = Just f.schema,
            RF.strict = if supportsStrictMode compat then Just f.strict else Nothing
          }
    }

-- | Map a 'Baikai.ThinkingLevel.ThinkingLevel' onto the OpenAI SDK's
-- 'Chat.ReasoningEffort' enum. Returns 'Nothing' when the caller did
-- not request a level, when the host's 'thinkingFormat' is
-- 'ThinkingFormatNone', or when the host expects a non-OpenAI shape
-- the SDK does not support natively.
--
-- The non-OpenAI thinking formats (DeepSeek, OpenRouter, Together,
-- Z.ai, Qwen) need top-level JSON keys the upstream @openai@ Haskell
-- SDK does not expose, so this function returns 'Nothing' for them.
-- They are __not__ dropped: 'Baikai.Provider.OpenAI.Shape.injectThinkingShape'
-- injects each host's own keys into the serialized body afterwards,
-- and it is the function that records what the level became. Nothing
-- here needs to, which is why this one returns a bare 'Maybe'.
--
-- The caller gates this on 'Baikai.Model.reasoning': a level on a model
-- that does not advertise reasoning support is dropped and recorded by
-- 'Baikai.Provider.OpenAI.Shape.injectThinkingShape', which sees the
-- same flag.
applyThinkingFormat ::
  OpenAICompletionsCompat ->
  Maybe ThinkingLevel ->
  Maybe Chat.ReasoningEffort
applyThinkingFormat _ Nothing = Nothing
applyThinkingFormat _ (Just ThinkingPersistent) = Nothing
applyThinkingFormat compat (Just lvl) = case thinkingFormat compat of
  ThinkingFormatOpenAI -> toReasoningEffort (resolveSupportedEffort compat.supportedReasoningEfforts lvl)
  _ -> Nothing

toReasoningEffort :: ThinkingLevel -> Maybe Chat.ReasoningEffort
toReasoningEffort = \case
  ThinkingNone -> Just Chat.ReasoningEffort_None
  ThinkingMinimal -> Just Chat.ReasoningEffort_Minimal
  ThinkingLow -> Just Chat.ReasoningEffort_Low
  ThinkingMedium -> Just Chat.ReasoningEffort_Medium
  ThinkingHigh -> Just Chat.ReasoningEffort_High
  -- The SDK enum stops at High. Shape.injectThinkingShape restores
  -- the canonical xhigh/max string in the serialized native OpenAI body.
  ThinkingXHigh -> Just Chat.ReasoningEffort_High
  ThinkingMax -> Just Chat.ReasoningEffort_High
  ThinkingPersistent -> Nothing

-- | Map a baikai 'Tool.Tool' into the upstream OpenAI 'Tool_Function'
-- shape. The compat record's 'supportsStrictMode' flag controls
-- whether the @strict@ field is sent ('True') or dropped ('False');
-- some OpenAI-compatible hosts reject strict-mode tools entirely.
--
-- The default ('defaultOpenAICompletionsCompat') leaves strict
-- unset, which OpenAI treats as the default-permissive behaviour;
-- callers that want @strict: true@ on every tool can flip the field
-- on their compat record (a future enhancement; this function passes
-- 'Nothing' even when 'supportsStrictMode' is 'True').
mkOpenAITool :: OpenAICompletionsCompat -> Tool.Tool -> OpenAITool.Tool
mkOpenAITool _compat t =
  OpenAITool.Tool_Function
    { OpenAITool.function =
        OpenAITool.Function
          { OpenAITool.name = Tool.name t,
            OpenAITool.description = Just (Tool.description t),
            OpenAITool.parameters = Just (Tool.parameters t),
            OpenAITool.strict = Nothing
          }
    }

-- | Map a baikai 'Tool.ToolChoice' into the upstream OpenAI
-- 'ToolChoice'. OpenAI accepts @none@, @auto@, @required@, and a
-- specific function reference; the SDK's 'ToolChoiceTool' takes the
-- whole 'OpenAITool.Tool' value so we synthesise a stub function
-- tool carrying just the name (OpenAI ignores the schema in this
-- position).
mkOpenAIToolChoice :: Tool.ToolChoice -> OpenAITool.ToolChoice
mkOpenAIToolChoice = \case
  Tool.ToolChoiceAuto -> OpenAITool.ToolChoiceAuto
  Tool.ToolChoiceNone -> OpenAITool.ToolChoiceNone
  Tool.ToolChoiceRequired -> OpenAITool.ToolChoiceRequired
  Tool.ToolChoiceSpecific n ->
    OpenAITool.ToolChoiceTool
      ( OpenAITool.Tool_Function
          { OpenAITool.function =
              OpenAITool.Function
                { OpenAITool.name = n,
                  OpenAITool.description = Nothing,
                  OpenAITool.parameters = Nothing,
                  OpenAITool.strict = Nothing
                }
          }
      )

mapMessage :: Msg.Message -> Either Text (Chat.Message (Vector Chat.Content))
mapMessage = \case
  Msg.UserMessage Msg.UserPayload {Msg.content = uc} ->
    Right
      Chat.User
        { Chat.content = Vector.map userContentToPart uc,
          Chat.name = Nothing
        }
  Msg.AssistantMessage Msg.AssistantPayload {Msg.content = ac} ->
    let textBody = collectAssistantText ac
        toolCalls = collectToolCalls ac
        content
          | Text.null textBody = Nothing
          | otherwise = Just (Vector.singleton Chat.Text {Chat.text = textBody})
        toolCallVec
          | Vector.null toolCalls = Nothing
          | otherwise = Just toolCalls
     in Right
          Chat.Assistant
            { Chat.assistant_content = content,
              Chat.refusal = Nothing,
              Chat.name = Nothing,
              Chat.assistant_audio = Nothing,
              Chat.tool_calls = toolCallVec
            }
  Msg.ToolResultMessage
    Msg.ToolResultPayload
      { Msg.toolCallId = tid,
        Msg.content = trc,
        Msg.isError = err
      } ->
      case collectToolResultText trc of
        Left unsupported -> Left unsupported
        Right body ->
          let decorated = if err then "[error] " <> body else body
           in Right
                Chat.Tool
                  { Chat.content = Vector.singleton Chat.Text {Chat.text = decorated},
                    Chat.tool_call_id = tid
                  }

userContentToPart :: Content.UserContent -> Chat.Content
userContentToPart = \case
  Content.UserText (Content.TextContent t) -> Chat.Text {Chat.text = t}
  Content.UserData v -> Chat.Text {Chat.text = Content.canonicalDataText v}
  Content.UserImage img ->
    let encoded = Text.decodeUtf8 (Base64.encode (Content.imageData img))
        uri = "data:" <> Content.mimeType img <> ";base64," <> encoded
     in Chat.Image_URL
          { Chat.image_url = Chat.ImageURL {Chat.url = uri, Chat.detail = Nothing}
          }

collectAssistantText :: Vector Content.AssistantContent -> Text
collectAssistantText =
  Text.concat
    . Vector.toList
    . Vector.mapMaybe
      ( \case
          Content.AssistantText (Content.TextContent t) -> Just t
          Content.AssistantReplay _ -> Nothing
          Content.AssistantThinking _ -> Nothing
          Content.AssistantToolCall _ -> Nothing
          Content.AssistantData _ -> Nothing
      )

collectToolCalls :: Vector Content.AssistantContent -> Vector ToolCall.ToolCall
collectToolCalls =
  Vector.mapMaybe
    ( \case
        Content.AssistantToolCall tc ->
          Just
            ToolCall.ToolCall_Function
              { ToolCall.id = Content.id_ tc,
                ToolCall.function =
                  ToolCall.Function
                    { ToolCall.name = Content.name tc,
                      ToolCall.arguments =
                        Text.decodeUtf8 (BSL.toStrict (Aeson.encode (Content.arguments tc)))
                    }
              }
        _ -> Nothing
    )

collectToolResultText :: Vector Content.ToolResultContent -> Either Text Text
collectToolResultText =
  fmap (Text.concat . Vector.toList) . traverse oneBlock
  where
    oneBlock = \case
      Content.ToolResultText (Content.TextContent t) -> Right t
      Content.ToolResultImage _ ->
        Left "OpenAI Chat Completions cannot encode ToolResultImage blocks in tool-result messages"
