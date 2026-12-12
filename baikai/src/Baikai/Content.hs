{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE PatternSynonyms #-}

-- | Typed content blocks for user, assistant, and tool-result messages.
--
-- A message no longer carries a single opaque blob of text. Instead it
-- holds a vector of typed blocks. For user input the blocks can be text
-- or an inline base64-encoded image, or structured JSON. Assistant output can be
-- text, a thinking trace (for reasoning-capable models), or a tool
-- invocation or structured data with answer evidence. For tool-result messages (a caller-supplied reply to a
-- model-issued tool call) blocks can be text or image.
--
-- Image content is restricted to
-- inline base64 with an explicit @mimeType@: the caller is responsible
-- for the (small, reversible) work of base64-encoding bytes once, and
-- every provider can consume the same shape without a URL-fetch path
-- that varies in failure modes.
module Baikai.Content
  ( -- * Block primitives
    TextContent (..),
    DataContent (..),
    canonicalDataText,
    ThinkingContent (..),
    ThinkingReplay (..),
    OutputItemReplay (..),
    ToolCall (..),
    ImageContent (..),

    -- * Per-role block sums
    UserContent (..),
    AssistantContent (AssistantText, AssistantThinking, AssistantToolCall, AssistantData, AssistantReplay),
    outputItemReplay,
    withOutputItemReplay,
    ToolResultContent (..),

    -- * Tool-call arguments
    toolArgumentsFromText,
    isCutOffToolCall,

    -- * Smart defaults
    emptyTextContent,
    emptyThinkingContent,
    emptyToolCall,
    emptyImageContent,
  )
where

import Baikai.Api (Api)
import Baikai.Evidence (canonicalEncode)
import Data.Aeson
  ( FromJSON (parseJSON),
    Options (..),
    SumEncoding (..),
    ToJSON (toJSON),
    Value (Null),
    camelTo2,
    defaultOptions,
    genericParseJSON,
    genericToJSON,
    object,
    withObject,
    (.:),
    (.:?),
    (.=),
  )
import Data.Aeson qualified as Aeson
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Base64 qualified as Base64
import Data.Map.Strict (Map)
import Data.Scientific qualified as Scientific
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Vector (Vector)
import GHC.Generics (Generic)

-- | A plain-text block. The wire form is @{"text": "..."}@.
newtype TextContent = TextContent
  { text :: Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToJSON)

-- | Structured output and optional provider-reported answer evidence.
-- Probabilities need not sum to one. Confidence is never derived locally.
data DataContent = DataContent
  { value :: !Value,
    probabilities :: !(Maybe (Map Text (Map Text Double))),
    confidence :: !(Maybe (Map Text Double)),
    method :: !(Maybe Text)
  }
  deriving stock (Eq, Show, Generic)

instance ToJSON DataContent where
  toJSON d =
    object $
      ["value" .= value d]
        <> maybe [] (\x -> ["probabilities" .= x]) (probabilities d)
        <> maybe [] (\x -> ["confidence" .= x]) (confidence d)
        <> maybe [] (\x -> ["method" .= x]) (method d)

instance FromJSON DataContent where
  parseJSON = withObject "DataContent" $ \o -> do
    v <- o .: "value"
    ps <- o .:? "probabilities"
    cs <- o .:? "confidence"
    m <- o .:? "method"
    let check n
          | n < 0 || n > (1 :: Scientific.Scientific) = fail "expected a probability in [0,1]"
          | otherwise = pure (Scientific.toRealFloat n :: Double)
    DataContent v <$> traverse (traverse (traverse check)) ps <*> traverse (traverse check) cs <*> pure m

-- | A reasoning trace block produced by thinking-capable models. The
-- @signature@ field is an opaque continuation token returned by the
-- provider; it must be threaded back into the next request unchanged for
-- the model to resume from the same state. @redacted@ is 'True' when the
-- provider hid the underlying content (Anthropic flags this when its
-- safety system removes a thinking block from the wire response). When
-- @redacted@ is 'True', @thinking@ holds the provider's opaque encrypted
-- payload verbatim; callers must not display or edit it.
data ThinkingContent = ThinkingContent
  { thinking :: !Text,
    signature :: !(Maybe Text),
    redacted :: !Bool,
    -- | Provider-owned continuation, persisted but never rendered as text.
    replayState :: !(Maybe ThinkingReplay)
  }
  deriving stock (Eq, Show, Generic)

-- | Ordered opaque provider items needed to continue a reasoning turn.
-- The API and model identify where these items may be replayed. Providers
-- validate that scope before sending them. JSON persistence is lossless;
-- Show deliberately omits the opaque item payloads.
data ThinkingReplay = ThinkingReplay
  { replayApi :: !Api,
    replayModel :: !Text,
    replayItems :: !(Vector Value)
  }
  deriving stock (Eq, Generic)

instance Show ThinkingReplay where
  show _ = "ThinkingReplay <opaque>"

instance FromJSON ThinkingReplay where
  parseJSON = genericParseJSON snakeOptions

instance ToJSON ThinkingReplay where
  toJSON = genericToJSON snakeOptions

-- | A complete provider text or function-call item paired with its public
-- projection. The consuming adapter validates the scope and the projection
-- before replay. Persist the original item without exposing it through Show.
data OutputItemReplay = OutputItemReplay
  { outputReplayApi :: !Api,
    outputReplayModel :: !Text,
    outputReplayItem :: !Value
  }
  deriving stock (Eq, Generic)

instance Show OutputItemReplay where
  show _ = "OutputItemReplay <opaque>"

instance FromJSON OutputItemReplay where
  parseJSON = genericParseJSON snakeOptions

instance ToJSON OutputItemReplay where
  toJSON = genericToJSON snakeOptions

-- | A model-issued tool invocation. @id_@ has a trailing underscore in
-- Haskell to dodge a clash with @Prelude.id@; the JSON encoding strips
-- it back to @id@.
--
-- @arguments@ is the decoded JSON value the model sent — normally an
-- object. A bare 'Data.Aeson.String' is the __cut-off marker__: the
-- model's argument stream was truncated (by the output cap, or by a
-- transport failure mid-call) and the raw text is kept verbatim rather
-- than replaced by something well-formed that the model never asked
-- for. 'isCutOffToolCall' is the predicate; 'toolArgumentsFromText' is
-- the one rule that produces it. A cut-off call must not be dispatched:
-- 'Baikai.Provider.Registry.runToolLoop' stops on one and
-- 'Baikai.Context.appendToolResult' reports it as a tool-result error.
data ToolCall = ToolCall
  { id_ :: !Text,
    name :: !Text,
    arguments :: !Value
  }
  deriving stock (Eq, Show, Generic)

-- | Turn a tool call's accumulated argument text into its @arguments@
-- value.
--
-- Empty text is an empty object: Anthropic opens a @tool_use@ block with
-- no input and streams no delta, and an empty object is exactly what the
-- model asked for. Non-empty text that does not decode is kept verbatim
-- as a 'Data.Aeson.String' — the call was cut off, and no byte of what
-- the model did send is dropped.
--
-- Both provider assemblers and core's stream-recovery path use this one
-- rule, so 'isCutOffToolCall' means the same thing at every layer.
-- Before it, the assemblers replaced malformed arguments with @{}@ and a
-- tool loop happily executed the call with no arguments at all.
toolArgumentsFromText :: Text -> Value
toolArgumentsFromText raw
  | Text.null (Text.strip raw) = Aeson.Object mempty
  | otherwise = case Aeson.eitherDecodeStrict (Text.encodeUtf8 raw) of
      Right v -> v
      Left _ -> Aeson.String raw

-- | 'True' when the call's argument stream was cut off: @arguments@ is
-- the raw text rather than a decoded value. See 'ToolCall'.
isCutOffToolCall :: ToolCall -> Bool
isCutOffToolCall ToolCall {arguments = Aeson.String _} = True
isCutOffToolCall _ = False

-- | An inline image block. Bytes are stored decoded; the JSON encoding
-- emits base64 under @data@ and the @mimeType@ camel-snakes to
-- @mime_type@.
data ImageContent = ImageContent
  { imageData :: !ByteString,
    mimeType :: !Text
  }
  deriving stock (Eq, Show, Generic)

-- | What a caller can put into a 'Baikai.Message.UserMessage'.
data UserContent
  = UserText !TextContent
  | UserImage !ImageContent
  | UserData !Value
  deriving stock (Eq, Show, Generic)

-- | What a provider can put into a 'Baikai.Message.AssistantMessage'.
data AssistantContent
  = AssistantTextBlock !TextContent !(Maybe OutputItemReplay)
  | AssistantThinking !ThinkingContent
  | AssistantToolCallBlock !ToolCall !(Maybe OutputItemReplay)
  | AssistantData !DataContent
  | -- | Opaque provider output retained solely for conversation replay.
    AssistantReplay !OutputItemReplay
  deriving stock (Eq, Generic)

pattern AssistantText :: TextContent -> AssistantContent
pattern AssistantText t <- AssistantTextBlock t _
  where
    AssistantText t = AssistantTextBlock t Nothing

pattern AssistantToolCall :: ToolCall -> AssistantContent
pattern AssistantToolCall call <- AssistantToolCallBlock call _
  where
    AssistantToolCall call = AssistantToolCallBlock call Nothing

{-# COMPLETE AssistantText, AssistantThinking, AssistantToolCall, AssistantData, AssistantReplay #-}

instance Show AssistantContent where
  showsPrec p = \case
    AssistantText t -> field "AssistantText" t
    AssistantThinking t -> field "AssistantThinking" t
    AssistantToolCall call -> field "AssistantToolCall" call
    AssistantData d -> field "AssistantData" d
    AssistantReplay _ -> showString "AssistantReplay <opaque>"
    where
      field :: (Show a) => String -> a -> ShowS
      field label x = showParen (p > 10) (showString label . showChar ' ' . showsPrec 11 x)

outputItemReplay :: AssistantContent -> Maybe OutputItemReplay
outputItemReplay = \case
  AssistantTextBlock _ state -> state
  AssistantToolCallBlock _ state -> state
  _ -> Nothing

-- | Attach an original output item to its text or tool projection. Thinking
-- uses its own continuation state, and structured data has no output item.
withOutputItemReplay :: OutputItemReplay -> AssistantContent -> AssistantContent
withOutputItemReplay state = \case
  AssistantText t -> AssistantTextBlock t (Just state)
  AssistantToolCall call -> AssistantToolCallBlock call (Just state)
  block -> block

-- | What a caller can put into a 'Baikai.Message.ToolResultMessage'.
data ToolResultContent
  = ToolResultText !TextContent
  | ToolResultImage !ImageContent
  deriving stock (Eq, Show, Generic)

emptyTextContent :: TextContent
emptyTextContent = TextContent {text = Text.empty}

emptyThinkingContent :: ThinkingContent
emptyThinkingContent =
  ThinkingContent
    { thinking = Text.empty,
      signature = Nothing,
      redacted = False,
      replayState = Nothing
    }

emptyToolCall :: ToolCall
emptyToolCall =
  ToolCall
    { id_ = Text.empty,
      name = Text.empty,
      arguments = Null
    }

emptyImageContent :: ImageContent
emptyImageContent =
  ImageContent
    { imageData = BS.empty,
      mimeType = Text.empty
    }

-- Aeson plumbing ---------------------------------------------------------

snakeOptions :: Options
snakeOptions = defaultOptions {fieldLabelModifier = camelTo2 '_'}

instance FromJSON ThinkingContent where
  parseJSON = withObject "ThinkingContent" $ \o ->
    ThinkingContent <$> o .: "thinking" <*> o .:? "signature" <*> o .: "redacted" <*> o .:? "replay_state"

instance ToJSON ThinkingContent where
  toJSON c =
    object $
      ["thinking" .= thinking c, "signature" .= signature c, "redacted" .= redacted c]
        <> maybe [] (\r -> ["replay_state" .= r]) (replayState c)

-- Strip the trailing underscore on @id_@ so the wire form is @id@; the
-- other fields keep their natural names.
toolCallOptions :: Options
toolCallOptions =
  defaultOptions
    { fieldLabelModifier = \case
        "id_" -> "id"
        s -> camelTo2 '_' s
    }

instance FromJSON ToolCall where
  parseJSON = genericParseJSON toolCallOptions

instance ToJSON ToolCall where
  toJSON = genericToJSON toolCallOptions

-- ImageContent is encoded manually so the bytes round-trip through
-- base64 on the wire under @data@ while staying decoded in Haskell.
instance ToJSON ImageContent where
  toJSON c =
    object
      [ "data" .= Text.decodeUtf8 (Base64.encode (imageData c)),
        "mime_type" .= mimeType c
      ]

instance FromJSON ImageContent where
  parseJSON = withObject "ImageContent" $ \o -> do
    encoded <- o .: "data"
    mt <- o .: "mime_type"
    case Base64.decode (Text.encodeUtf8 encoded) of
      Left err -> fail ("ImageContent.data is not base64: " <> err)
      Right raw -> pure ImageContent {imageData = raw, mimeType = mt}

contentSumOptions :: Options
contentSumOptions =
  defaultOptions
    { sumEncoding = TaggedObject {tagFieldName = "type", contentsFieldName = "data"},
      constructorTagModifier = camelTo2 '_'
    }

instance FromJSON UserContent where
  parseJSON = genericParseJSON contentSumOptions

instance ToJSON UserContent where
  toJSON = genericToJSON contentSumOptions

instance FromJSON AssistantContent where
  parseJSON = withObject "AssistantContent" $ \o -> do
    kind <- o .: "type"
    case (kind :: Text) of
      "assistant_text" -> AssistantTextBlock <$> o .: "data" <*> o .:? "replay_state"
      "assistant_thinking" -> AssistantThinking <$> o .: "data"
      "assistant_tool_call" -> AssistantToolCallBlock <$> o .: "data" <*> o .:? "replay_state"
      "assistant_data" -> AssistantData <$> o .: "data"
      "assistant_replay" -> AssistantReplay <$> o .: "data"
      _ -> fail "Unknown assistant content type"

instance ToJSON AssistantContent where
  toJSON block =
    object $
      fields block <> maybe [] (\state -> ["replay_state" .= state]) (outputItemReplay block)
    where
      fields = \case
        AssistantText t -> tagged "assistant_text" t
        AssistantThinking t -> tagged "assistant_thinking" t
        AssistantToolCall call -> tagged "assistant_tool_call" call
        AssistantData d -> tagged "assistant_data" d
        AssistantReplay state -> tagged "assistant_replay" state
      tagged kind payload = ["type" .= (kind :: Text), "data" .= payload]

instance FromJSON ToolResultContent where
  parseJSON = genericParseJSON contentSumOptions

instance ToJSON ToolResultContent where
  toJSON = genericToJSON contentSumOptions

-- | Deterministic UTF-8 JSON text for a structured input block.
canonicalDataText :: Value -> Text
canonicalDataText = Text.decodeUtf8 . canonicalEncode
