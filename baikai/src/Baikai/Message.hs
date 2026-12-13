{-# LANGUAGE OverloadedRecordDot #-}

-- | The conversation message ADT.
--
-- A 'Message' is one of three constructors:
--
-- * 'UserMessage' — caller input, carrying a 'UserPayload' (its
--   'content' is a vector of text and inline image blocks, plus an
--   optional creation timestamp).
-- * 'AssistantMessage' — model output, carrying an 'AssistantPayload'
--   (its 'content' holds 'AssistantText', 'AssistantThinking', and
--   'AssistantToolCall' blocks, alongside the call's 'Usage' (which now
--   embeds 'Cost' in-place), the 'StopReason' the model reported, an
--   optional 'errorMessage', and an optional timestamp).
-- * 'ToolResultMessage' — caller-supplied output for a model-issued
--   tool call, carrying a 'ToolResultPayload' (the tool-call id it
--   answers, the tool's name, the result 'content' (text or image), an
--   'isError' flag, a 'ToolProgress' saying whether the call is still
--   running, and an optional timestamp).
--
-- There is no 'system' constructor: a system prompt lives on
-- 'Baikai.Context.Context.systemPrompt', not in the message vector.
-- There is no 'Role' enum either — pattern-match on the constructor
-- instead.
--
-- Each constructor wraps a dedicated single-constructor payload record
-- ('UserPayload', 'AssistantPayload', 'ToolResultPayload') rather than
-- carrying record fields directly on the sum. This keeps every field
-- selector total: a partial selector defined across a multi-constructor
-- sum (e.g. an @assistantContent@ that throws on a 'UserMessage') is a
-- latent runtime hazard that @-Wpartial-fields@ flags. Splitting the
-- payloads out makes each field live in a single-constructor record
-- where selection cannot fail, and lets every payload reuse the clean
-- shared field name 'content' (via @DuplicateRecordFields@) instead of
-- the @userContent@/@assistantContent@/@toolResultContent@ workaround a
-- single data declaration would have forced.
module Baikai.Message
  ( Message (..),
    UserPayload (..),
    AssistantPayload (..),
    ToolResultPayload (..),
    ToolResult (..),
    ToolProgress (..),
    user,
    userData,
    userDataAt,
    userDataNow,
    userAt,
    userNow,
    userImage,
    userImageAt,
    userImageNow,
    assistant,
    assistantAt,
    assistantNow,
    toolResultMessage,
    toolResultMessageAt,
    toolResultMessageNow,
    toolResultFromCall,
    toolResultFromCallAt,
    toolResultFromCallNow,
    toolResult,
    toolResultAt,
    toolResultNow,
    toolResultText,
    toolResultErrorText,
    toolResultRunningText,
    toolResultStopped,
    stoppedToolCallSentence,
    toolResultImage,
    toolResultBlocks,
  )
where

import Baikai.Content
  ( AssistantContent (..),
    ImageContent,
    TextContent (TextContent),
    ToolCall (..),
    ToolResultContent (..),
    UserContent (..),
  )
import Baikai.StopReason (StopReason (..))
import Baikai.Usage (Usage, zeroUsage)
import Data.Aeson (FromJSON (..), ToJSON (..), Value (..), object, withText, (.=))
import Data.Text (Text)
import Data.Time (UTCTime, getCurrentTime)
import Data.Vector (Vector)
import Data.Vector qualified as V
import GHC.Generics (Generic)

data Message
  = UserMessage UserPayload
  | AssistantMessage AssistantPayload
  | ToolResultMessage ToolResultPayload
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON)

-- | Caller input: a vector of text and inline image blocks plus an
-- optional creation timestamp.
data UserPayload = UserPayload
  { content :: !(Vector UserContent),
    timestamp :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON)

-- | Model output: the assistant content blocks ('AssistantText',
-- 'AssistantThinking', 'AssistantToolCall', and opaque replay), the call's
-- 'Usage' (which embeds 'Cost' in-place), the reported 'StopReason', an optional
-- 'errorMessage' (failure text or a non-fatal provider diagnostic;
-- use 'stopReason'/'Response.errorInfo' to detect failures), and a
-- optional creation timestamp.
data AssistantPayload = AssistantPayload
  { content :: !(Vector AssistantContent),
    usage :: !Usage,
    stopReason :: !StopReason,
    errorMessage :: !(Maybe Text),
    timestamp :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON)

-- | Whether a tool result is the final answer to its call or a note
-- that the call is still running.
--
-- 'ToolRunning' marks an asynchronous tool result: the application
-- answers a slow call at once, and sends the final result for the same
-- call id in a later turn. Only providers whose catalog record says so
-- (Claude Messages models with
-- 'Baikai.Compat.supportsAsyncTools') can carry one; every other
-- adapter refuses it locally with 'Baikai.Error.InvalidRequest'. A
-- running result is never an error: Claude Messages refuses
-- 'ToolRunning' together with @isError = True@.
data ToolProgress
  = -- | The call is finished; @isError@ says whether it failed.
    ToolFinished
  | -- | The call is still running; a final result follows later.
    ToolRunning
  deriving stock (Eq, Ord, Show, Generic)

instance ToJSON ToolProgress where
  toJSON ToolFinished = String "finished"
  toJSON ToolRunning = String "running"

instance FromJSON ToolProgress where
  parseJSON = withText "ToolProgress" $ \case
    "finished" -> pure ToolFinished
    "running" -> pure ToolRunning
    other -> fail ("unknown tool progress: " <> show other)

-- | Caller-supplied output for a model-issued tool call: the tool-call
-- id it answers, the tool's name, the result 'content' (text or
-- image), an 'isError' flag, whether the call is still running
-- ('progress'), and an optional creation timestamp.
--
-- The JSON encoding omits @progress@ at 'ToolFinished', so a record
-- written before asynchronous results existed re-encodes byte for byte
-- and its content digests stay valid (ADR 0019). Like the derived
-- instance it replaces, it encodes through 'toJSON'.
data ToolResultPayload = ToolResultPayload
  { toolCallId :: !Text,
    toolName :: !Text,
    content :: !(Vector ToolResultContent),
    isError :: !Bool,
    progress :: !ToolProgress,
    timestamp :: !(Maybe UTCTime)
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON ToolResultPayload where
  toJSON p =
    object
      ( [ "toolCallId" .= p.toolCallId,
          "toolName" .= p.toolName,
          "content" .= p.content,
          "isError" .= p.isError
        ]
          <> ["progress" .= p.progress | p.progress /= ToolFinished]
          <> ["timestamp" .= p.timestamp]
      )

-- | A caller-produced result for one model-issued tool call.
--
-- The result can contain one or more text or image blocks, and
-- @isError@ tells the model whether the tool execution failed in a
-- recoverable way. Use the smart constructors below for the common
-- cases.
data ToolResult = ToolResult
  { content :: !(Vector ToolResultContent),
    isError :: !Bool,
    -- | 'ToolRunning' for an asynchronous running result; see
    -- 'toolResultRunningText'. Every other constructor sets
    -- 'ToolFinished'.
    progress :: !ToolProgress
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON ToolResult where
  toJSON r =
    object
      ( ["content" .= r.content, "isError" .= r.isError]
          <> ["progress" .= r.progress | r.progress /= ToolFinished]
      )

-- | Build a one-text-block user message without recording a timestamp.
-- Prefer 'userAt' when the timestamp matters, or 'userNow' when the
-- timestamp should be sampled in 'IO'.
user :: Text -> Message
user t =
  UserMessage
    UserPayload
      { content = V.singleton (UserText (TextContent t)),
        timestamp = Nothing
      }

-- | Build a one-text-block user message at an explicit timestamp.
userAt :: UTCTime -> Text -> Message
userAt ts t =
  UserMessage
    UserPayload
      { content = V.singleton (UserText (TextContent t)),
        timestamp = Just ts
      }

-- | Build a one-text-block user message using the current time.
userNow :: Text -> IO Message
userNow t = do
  now <- getCurrentTime
  pure (userAt now t)

-- | Build a user message carrying one inline image alongside optional
-- preceding text, without recording a timestamp.
userImage :: ImageContent -> Maybe Text -> Message
userImage img mPrefix =
  let prefix = case mPrefix of
        Nothing -> V.empty
        Just t -> V.singleton (UserText (TextContent t))
   in UserMessage
        UserPayload
          { content = prefix <> V.singleton (UserImage img),
            timestamp = Nothing
          }

-- | Build a user image message at an explicit timestamp. Bytes are
-- stored decoded; the JSON encoding base64-encodes them on the wire.
userImageAt :: UTCTime -> ImageContent -> Maybe Text -> Message
userImageAt ts img mPrefix =
  let prefix = case mPrefix of
        Nothing -> V.empty
        Just t -> V.singleton (UserText (TextContent t))
   in UserMessage
        UserPayload
          { content = prefix <> V.singleton (UserImage img),
            timestamp = Just ts
          }

-- | Build a user image message using the current time.
userImageNow :: ImageContent -> Maybe Text -> IO Message
userImageNow img mPrefix = do
  now <- getCurrentTime
  pure (userImageAt now img mPrefix)

-- | Build one structured user block, without a timestamp.
userData :: Value -> Message
userData v = UserMessage (UserPayload (V.singleton (UserData v)) Nothing)

-- | Build one structured user block at an explicit timestamp.
userDataAt :: UTCTime -> Value -> Message
userDataAt ts v = UserMessage (UserPayload (V.singleton (UserData v)) (Just ts))

-- | Build one structured user block using the current time.
userDataNow :: Value -> IO Message
userDataNow v = (\ts -> userDataAt ts v) <$> getCurrentTime

-- | Build a one-text-block assistant message with zero usage, a @stop@
-- stop reason, and no recorded timestamp.
assistant :: Text -> Message
assistant t =
  AssistantMessage
    AssistantPayload
      { content = V.singleton (AssistantText (TextContent t)),
        usage = zeroUsage,
        stopReason = Stop,
        errorMessage = Nothing,
        timestamp = Nothing
      }

-- | Build a one-text-block assistant message at an explicit timestamp.
assistantAt :: UTCTime -> Text -> Message
assistantAt ts t =
  AssistantMessage
    AssistantPayload
      { content = V.singleton (AssistantText (TextContent t)),
        usage = zeroUsage,
        stopReason = Stop,
        errorMessage = Nothing,
        timestamp = Just ts
      }

-- | Build a one-text-block assistant message using the current time.
assistantNow :: Text -> IO Message
assistantNow t = do
  now <- getCurrentTime
  pure (assistantAt now t)

-- | Build a tool-result message answering a prior 'AssistantToolCall'
-- using rich content blocks, without recording a timestamp.
toolResultMessage :: Text -> Text -> ToolResult -> Message
toolResultMessage callId name ToolResult {content = blocks, isError = err, progress = prog} =
  ToolResultMessage
    ToolResultPayload
      { toolCallId = callId,
        toolName = name,
        content = blocks,
        isError = err,
        progress = prog,
        timestamp = Nothing
      }

-- | Build a tool-result message at an explicit timestamp.
toolResultMessageAt :: UTCTime -> Text -> Text -> ToolResult -> Message
toolResultMessageAt ts callId name ToolResult {content = blocks, isError = err, progress = prog} =
  ToolResultMessage
    ToolResultPayload
      { toolCallId = callId,
        toolName = name,
        content = blocks,
        isError = err,
        progress = prog,
        timestamp = Just ts
      }

-- | Build a tool-result message using the current time.
toolResultMessageNow :: Text -> Text -> ToolResult -> IO Message
toolResultMessageNow callId name result = do
  now <- getCurrentTime
  pure (toolResultMessageAt now callId name result)

-- | Build a rich tool-result message from the original tool call.
toolResultFromCall :: ToolCall -> ToolResult -> Message
toolResultFromCall ToolCall {id_ = callId, name = toolName} =
  toolResultMessage callId toolName

-- | Build a rich tool-result message from the original tool call at
-- an explicit timestamp.
toolResultFromCallAt :: UTCTime -> ToolCall -> ToolResult -> Message
toolResultFromCallAt ts ToolCall {id_ = callId, name = toolName} =
  toolResultMessageAt ts callId toolName

-- | Build a rich tool-result message from the original tool call using
-- the current time.
toolResultFromCallNow :: ToolCall -> ToolResult -> IO Message
toolResultFromCallNow ToolCall {id_ = callId, name = toolName} =
  toolResultMessageNow callId toolName

-- | Build a one-text-block tool-result message. This is the
-- text-only compatibility shorthand; prefer 'toolResultMessage'
-- when the result has multiple blocks or image content.
toolResult :: Text -> Text -> Text -> Bool -> Message
toolResult callId name body err =
  toolResultMessage
    callId
    name
    ( ToolResult
        { content = V.singleton (ToolResultText (TextContent body)),
          isError = err,
          progress = ToolFinished
        }
    )

-- | Build a one-text-block tool-result message at an explicit timestamp.
toolResultAt :: UTCTime -> Text -> Text -> Text -> Bool -> Message
toolResultAt ts callId name body err =
  toolResultMessageAt
    ts
    callId
    name
    ( ToolResult
        { content = V.singleton (ToolResultText (TextContent body)),
          isError = err,
          progress = ToolFinished
        }
    )

-- | Build a one-text-block tool-result message using the current time.
toolResultNow :: Text -> Text -> Text -> Bool -> IO Message
toolResultNow callId name body err = do
  now <- getCurrentTime
  pure (toolResultAt now callId name body err)

-- | Successful one-text-block tool result.
toolResultText :: Text -> ToolResult
toolResultText body =
  ToolResult
    { content = V.singleton (ToolResultText (TextContent body)),
      isError = False,
      progress = ToolFinished
    }

-- | Error one-text-block tool result.
toolResultErrorText :: Text -> ToolResult
toolResultErrorText body =
  ToolResult
    { content = V.singleton (ToolResultText (TextContent body)),
      isError = True,
      progress = ToolFinished
    }

-- | A running one-text-block tool result: the call has started and a
-- final result for the same call follows in a later turn. Only Claude
-- Messages models whose catalog record has
-- 'Baikai.Compat.supportsAsyncTools' accept one; see
-- 'Baikai.Provider.Registry.runAsyncToolLoop'.
toolResultRunningText :: Text -> ToolResult
toolResultRunningText body =
  ToolResult
    { content = V.singleton (ToolResultText (TextContent body)),
      isError = False,
      progress = ToolRunning
    }

-- | The final failed result that gives up on a running call. Its text
-- ends with 'stoppedToolCallSentence', the wording Anthropic documents
-- for a call whose outcome is unknown. Use it to close out the calls
-- 'Baikai.Provider.Registry.runAsyncToolLoop' reports as abandoned.
toolResultStopped :: ToolResult
toolResultStopped = toolResultErrorText stoppedToolCallSentence

-- | @This tool call was stopped before it finished. Its outcome is unknown.@
stoppedToolCallSentence :: Text
stoppedToolCallSentence = "This tool call was stopped before it finished. Its outcome is unknown."

-- | Successful one-image-block tool result.
toolResultImage :: ImageContent -> ToolResult
toolResultImage img =
  ToolResult
    { content = V.singleton (ToolResultImage img),
      isError = False,
      progress = ToolFinished
    }

-- | Tool result with explicit content blocks and error flag.
toolResultBlocks :: Vector ToolResultContent -> Bool -> ToolResult
toolResultBlocks blocks err =
  ToolResult
    { content = blocks,
      isError = err,
      progress = ToolFinished
    }
