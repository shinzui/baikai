-- | Pure core of the @baikai-fetch-models@ tool: parse a
-- models.dev-shaped payload, normalize it into baikai's catalog JSON
-- shape, and render that JSON with formatting matched to the
-- hand-maintained files under @baikai\/data\/models\/@.
--
-- This module is deliberately free of @IO@ and of any network
-- dependency so it can be unit-tested directly (see
-- @baikai\/test\/FetchModelsSpec.hs@) and so the network fetch lives
-- only in the thin executable wrapper @baikai\/fetch\/FetchModels.hs@.
--
-- == Curation policy
--
-- baikai's catalog is an intentionally curated short list, not an
-- exhaustive mirror of models.dev. Only models whose ids appear in the
-- per-provider include set ('openaiInclude', 'anthropicInclude') are
-- emitted, and only if upstream marks them @tool_call: true@. For
-- @openai@ this excludes Responses-API-only ids (@*-pro@, @*-codex@,
-- @*-deep-research@) because @baikai/data/models/openai.json@ speaks
-- @openai-chat-completions@ by default. Per-model API overrides allow
-- explicitly curated Responses models without changing the older routes.
--
-- == Override philosophy
--
-- models.dev is not fully trustworthy, so a small, explicit override
-- layer ('overrides') is applied after normalization. Each entry is a
-- per-@(provider, modelId)@ correction that overwrites only the fields
-- it sets, and each MUST carry a dated comment justifying why upstream
-- is wrong (mirroring pi-mono's @generate-models.ts@). Keep the table
-- minimal: prefer fixing upstream or curating ids out over piling on
-- overrides. Overrides that match no fetched model are warned about
-- ('staleOverrides') rather than silently kept.
--
-- Records follow the project convention: no field prefixes; field
-- access and updates go through generic-lens @#label@ optics rather
-- than bare selectors or record-update syntax.
module FetchModelsCore
  ( -- * Upstream shape (subset of models.dev fields we consume)
    UpstreamModel (..),
    parseUpstream,

    -- * Output catalog shape
    CatalogModel (..),
    CatalogCost (..),
    CatalogModelCompat (..),
    AnthropicGenerationFacts (..),
    Catalog (..),

    -- * Provider specs and normalization
    ProviderSpec (..),
    openaiSpec,
    anthropicSpec,
    openaiInclude,
    anthropicInclude,
    normalizeProvider,

    -- * Override layer
    Override (..),
    emptyOverride,
    overrides,
    applyOverrides,
    staleOverrides,

    -- * Rendering
    renderCatalog,
  )
where

import Baikai.Compat (AnthropicAssistantPrefillPolicy (..), AnthropicThinkingStyle (..), NativeCachePolicy (..), OpenAICompletionsCompat (..), OpenAIResponsesCompat (..), defaultOpenAICompletionsCompat, defaultOpenAIResponsesCompat)
import Baikai.Model (InputModality (..))
import Baikai.Model qualified as Model
import Baikai.Prelude
import Baikai.ThinkingLevel (ThinkingLevel (..), renderThinkingLevel)
import Data.Aeson (Value (String), eitherDecode, encode, withObject, (.!=), (.:), (.:?))
import Data.Aeson.Types (Parser)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as BSL
import Data.ByteString.Lazy qualified as LBS
import Data.Generics.Labels ()
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Scientific (FPFormat (Fixed), Scientific, formatScientific, fromRationalRepetendUnlimited)
import Data.Set qualified as Set
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)

-- * Upstream shape ----------------------------------------------------

-- | The subset of a models.dev model object that we consume. Every
-- optional field defaults the way pi-mono's scraper does: missing
-- numbers become 0 at normalization time, missing arrays become empty.
data UpstreamModel = UpstreamModel
  { modelId :: !Text,
    name :: !(Maybe Text),
    toolCall :: !Bool,
    reasoning :: !Bool,
    contextWindow :: !(Maybe Integer),
    maxOutputTokens :: !(Maybe Integer),
    inputCost :: !(Maybe Scientific),
    outputCost :: !(Maybe Scientific),
    cacheReadCost :: !(Maybe Scientific),
    cacheWriteCost :: !(Maybe Scientific),
    inputModalities :: ![Text]
  }
  deriving stock (Eq, Show, Generic)

instance FromJSON UpstreamModel where
  parseJSON = withObject "UpstreamModel" $ \o -> do
    mid <- o .: "id"
    nm <- o .:? "name"
    tc <- o .:? "tool_call" .!= False
    rs <- o .:? "reasoning" .!= False
    lim <- o .:? "limit" :: Parser (Maybe Limit)
    cst <- o .:? "cost" :: Parser (Maybe Cost)
    mods <- o .:? "modalities" :: Parser (Maybe Modalities)
    pure
      UpstreamModel
        { modelId = mid,
          name = nm,
          toolCall = tc,
          reasoning = rs,
          contextWindow = lim >>= (^. #context),
          maxOutputTokens = lim >>= (^. #output),
          inputCost = cst >>= (^. #input),
          outputCost = cst >>= (^. #output),
          cacheReadCost = cst >>= (^. #cacheRead),
          cacheWriteCost = cst >>= (^. #cacheWrite),
          inputModalities = maybe [] (^. #input) mods
        }

-- | @limit@ sub-object.
data Limit = Limit
  { context :: !(Maybe Integer),
    output :: !(Maybe Integer)
  }
  deriving stock (Show, Generic)

instance FromJSON Limit where
  parseJSON = withObject "limit" $ \o ->
    Limit <$> o .:? "context" <*> o .:? "output"

-- | @cost@ sub-object (US dollars per million tokens).
data Cost = Cost
  { input :: !(Maybe Scientific),
    output :: !(Maybe Scientific),
    cacheRead :: !(Maybe Scientific),
    cacheWrite :: !(Maybe Scientific)
  }
  deriving stock (Show, Generic)

instance FromJSON Cost where
  parseJSON = withObject "cost" $ \o ->
    Cost
      <$> o .:? "input"
      <*> o .:? "output"
      <*> o .:? "cache_read"
      <*> o .:? "cache_write"

-- | @modalities@ sub-object; we only read @input@.
newtype Modalities = Modalities {input :: [Text]}
  deriving stock (Show, Generic)

instance FromJSON Modalities where
  parseJSON = withObject "modalities" $ \o ->
    Modalities <$> o .:? "input" .!= []

-- | One provider object in the models.dev document. We only read the
-- @models@ map; every other provider field is ignored.
newtype UpstreamProvider = UpstreamProvider {models :: Map Text UpstreamModel}
  deriving stock (Generic)

instance FromJSON UpstreamProvider where
  parseJSON = withObject "UpstreamProvider" $ \o ->
    UpstreamProvider <$> o .:? "models" .!= Map.empty

-- | Parse a full models.dev document into @provider -> (modelId ->
-- model)@. The top-level document is a JSON object keyed by provider
-- id; each provider object carries a @models@ map keyed by model id.
parseUpstream :: BSL.ByteString -> Either String (Map Text (Map Text UpstreamModel))
parseUpstream bs =
  Map.map (^. #models) <$> (eitherDecode bs :: Either String (Map Text UpstreamProvider))

-- * Output catalog shape ---------------------------------------------

-- | Per-million-token cost rates, named to mirror
-- 'Baikai.Model.ModelCost'.
data CatalogCost = CatalogCost
  { inputCost :: !Scientific,
    outputCost :: !Scientific,
    cacheReadCost :: !Scientific,
    cacheWriteCost :: !Scientific
  }
  deriving stock (Eq, Show, Generic)

-- | Request-shaping facts every curated Anthropic model must state.
-- They travel through the catalog
-- JSON into the generated 'Baikai.Compat.AnthropicMessagesCompat'.
data AnthropicGenerationFacts = AnthropicGenerationFacts
  { thinkingStyle :: !AnthropicThinkingStyle,
    supportsSamplingParameters :: !Bool,
    supportsForcedToolChoice :: !Bool,
    -- | Whether the generation accepts @thinking: {"type": "disabled"}@.
    supportsThinkingDisabled :: !Bool,
    assistantPrefillPolicy :: !AnthropicAssistantPrefillPolicy,
    fastModeCost :: !(Maybe CatalogCost),
    -- | Whether the model accepts asynchronous tool results and the
    -- @wait_20261101@ tool.
    supportsAsyncTools :: !Bool
  }
  deriving stock (Eq, Show, Generic)

-- | Per-model endpoint facts preserved through catalog refreshes.
data CatalogModelCompat
  = CatalogAnthropicCompat !AnthropicGenerationFacts
  | CatalogOpenAICompat !OpenAICompletionsCompat
  | CatalogResponsesCompat !OpenAIResponsesCompat
  deriving stock (Eq, Show, Generic)

-- | One emitted catalog model. @enabled@ is always @true@ for emitted
-- models, so it is not stored here; the renderer writes it literally.
data CatalogModel = CatalogModel
  { modelId :: !Text,
    name :: !Text,
    reasoning :: !Bool,
    input :: ![InputModality],
    outputKind :: !Model.OutputKind,
    cost :: !CatalogCost,
    fastModeCost :: !(Maybe CatalogCost),
    pricingPolicy :: !(Maybe Model.PricingPolicy),
    contextWindow :: !Integer,
    maxOutputTokens :: !Integer,
    apiOverride :: !(Maybe Text),
    compat :: !(Maybe CatalogModelCompat)
  }
  deriving stock (Eq, Show, Generic)

-- | A whole catalog file: one provider and its curated models.
data Catalog = Catalog
  { provider :: !Text,
    baseUrl :: !Text,
    api :: !Text,
    models :: ![CatalogModel]
  }
  deriving stock (Eq, Show, Generic)

-- * Provider specs and normalization ---------------------------------

-- | What a provider needs to be normalized: its identity in the
-- catalog and the curation predicate selecting which upstream model
-- ids to keep.
data ProviderSpec = ProviderSpec
  { provider :: !Text,
    baseUrl :: !Text,
    api :: !Text,
    include :: !(Text -> Bool),
    -- | The per-model @compat@ block to render, if this provider needs
    -- one. 'const Nothing' for a provider whose file-level
    -- @"compat": "auto"@ directive says everything.
    apiFor :: !(Text -> Maybe Text),
    compatFor :: !(Text -> Maybe CatalogModelCompat)
  }
  deriving stock (Generic)

-- | Curation include set for OpenAI's current Chat and Responses lines.
-- Responses-only ids outside the text and function-tool scope
-- (@*-pro@, @*-codex@, @*-deep-research@) are deliberately absent.
openaiInclude :: Map Text (Maybe CatalogModelCompat)
openaiInclude =
  Map.union
    ( Map.fromList
        [ ("gpt-5.6", Just (CatalogOpenAICompat (defaultOpenAICompletionsCompat & #nativeCachePolicy .~ Just (NativeCacheModern False True)))),
          ("gpt-5.5", Just (CatalogOpenAICompat (defaultOpenAICompletionsCompat & #nativeCachePolicy .~ Just (NativeCacheLegacy False True)))),
          ("gpt-4.1", Just (CatalogOpenAICompat (defaultOpenAICompletionsCompat & #nativeCachePolicy .~ Just (NativeCacheLegacy True True)))),
          ("gpt-5", Just (CatalogOpenAICompat gpt5Facts)),
          ("gpt-5-mini", Just (CatalogOpenAICompat gpt5Facts)),
          ("gpt-5-nano", Just (CatalogOpenAICompat gpt5Facts)),
          ("o1", Just (CatalogOpenAICompat oSeriesFacts)),
          ("o3", Just (CatalogOpenAICompat oSeriesFacts)),
          ("o3-mini", Just (CatalogOpenAICompat oSeriesFacts)),
          ("o4-mini", Just (CatalogOpenAICompat oSeriesFacts)),
          ("gpt-6-astra", Just (CatalogResponsesCompat astraResponsesFacts)),
          ("gpt-6.1-sol", Just (CatalogResponsesCompat gpt61ResponsesFacts)),
          ("gpt-6.1-terra", Just (CatalogResponsesCompat terraResponsesFacts)),
          ("gpt-6.2-astra", Just (CatalogResponsesCompat gpt62ResponsesFacts)),
          ("gpt-6.3-astra", Just (CatalogResponsesCompat (gpt62ResponsesFacts & #supportsPersistentReasoning .~ True))),
          ("gpt-6.2-sol", Just (CatalogResponsesCompat gpt62ResponsesFacts)),
          ("gpt-6-sol", Just (CatalogResponsesCompat gpt6ResponsesFacts)),
          ("gpt-6-luna", Just (CatalogResponsesCompat lunaResponsesFacts))
        ]
    )
    $ Map.fromList
      [ (model, Nothing)
      | model <-
          [ "gpt-5.6",
            "gpt-5.6-luna",
            "gpt-5.6-sol",
            "gpt-5.6-terra",
            "gpt-5.5",
            "gpt-5.4",
            "gpt-5.4-mini",
            "gpt-5.4-nano",
            "gpt-5.2",
            "gpt-5.1",
            "gpt-5",
            "gpt-5-mini",
            "gpt-5-nano",
            "gpt-4.1",
            "gpt-4.1-mini",
            "gpt-4.1-nano",
            "gpt-4o",
            "gpt-4o-mini",
            "o3",
            "o3-mini",
            "o4-mini",
            "o1"
          ]
      ]
  where
    -- 2026-10-25: Endpoint cache facts from the caching guide and Chat/Responses
    -- references: https://developers.openai.com/api/docs/guides/prompt-caching
    -- Short and breakpoint support passed live pairs on Luna Responses and
    -- GPT-5.6 Chat. A funded Luna Responses 12h probe completed and reported
    -- ttl_12h_tokens; GPT-5.6 Chat rejected 12h with HTTP 400 (30m only).
    -- Enable Long only on the probed Luna endpoint, with its published rates.
    -- https://developers.openai.com/api/docs/pricing
    lunaResponsesFacts = gpt6ResponsesFacts & #nativeCachePolicy .~ Just (NativeCacheModern True True) & #supportsLongCacheRetention .~ True
    -- 2026-09-23: Sol and Luna require Responses for function calling at
    -- their default reasoning effort; Chat permits it only at effort none.
    -- https://developers.openai.com/api/docs/models/gpt-6-sol
    -- https://developers.openai.com/api/docs/models/gpt-6-luna
    gpt6ResponsesFacts = astraResponsesFacts & #supportedReasoningEfforts .~ Just [ThinkingNone, ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax]
    -- 2026-10-25: GPT-5 accepts minimal through high, o-series low through
    -- high. Neither accepts none; keep this fact through catalog refreshes.
    -- https://developers.openai.com/api/docs/models/gpt-5
    -- https://developers.openai.com/api/docs/guides/reasoning
    gpt5Facts = defaultOpenAICompletionsCompat & #supportedReasoningEfforts .~ Just [ThinkingMinimal, ThinkingLow, ThinkingMedium, ThinkingHigh]
    oSeriesFacts = defaultOpenAICompletionsCompat & #supportedReasoningEfforts .~ Just [ThinkingLow, ThinkingMedium, ThinkingHigh]
    -- 2026-09-29: as Astra, tool calling requires Responses; efforts low
    -- through max (no none or minimal); sampling removed; 30m cache TTL.
    -- https://developers.openai.com/api/docs/models/gpt-6.1-sol
    -- https://developers.openai.com/api/docs/guides/latest-model
    gpt61ResponsesFacts = astraResponsesFacts
    -- 2026-11-20: Terra requires Responses for tool calling, accepts none
    -- and low through max, and supports 30m and 12h cache retention. Keep
    -- the conservative sampling policy while reasoning can be enabled.
    -- https://developers.openai.com/api/docs/models/gpt-6.1-terra
    -- https://developers.openai.com/api/docs/guides/prompt-caching
    terraResponsesFacts = gpt6ResponsesFacts & #nativeCachePolicy .~ Just (NativeCacheModern True True) & #supportsLongCacheRetention .~ True
    -- 2026-11-20: GPT-6.2 puts reusable developer instructions in input
    -- and supports both modern cache durations.
    -- https://developers.openai.com/api/docs/guides/keep-prefix-unchanged
    -- https://developers.openai.com/api/docs/guides/prompt-caching
    gpt62ResponsesFacts = astraResponsesFacts & #nativeCachePolicy .~ Just (NativeCacheModern True True) & #supportsLongCacheRetention .~ True & #systemPromptInInput .~ True
    -- 2026-09-07: native tools require Responses; only modern 30m cache TTL.
    -- https://developers.openai.com/api/docs/guides/latest-model
    astraResponsesFacts =
      defaultOpenAIResponsesCompat
        { nativeCachePolicy = Just (NativeCacheModern False True),
          supportsPromptCacheOptions = True,
          supportsLongCacheRetention = False,
          supportsSamplingParameters = False,
          supportedReasoningEfforts = Just [ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax]
        }

-- | Curation include set for Anthropic: the current generations, each
-- keyed to the request-shaping facts of its generation.
--
-- This is the one place a human vets an Anthropic id, so it is also the
-- one place the facts are stated: no id can be curated in without them,
-- and a wholesale refresh cannot lose them. Each entry MUST carry a
-- dated comment naming its source, exactly as 'overrides' does. The
-- generator refuses an @anthropic-messages@ entry that reaches it
-- without a @compat@ block, so a hand edit cannot quietly drop one
-- back to host auto-detection.
--
-- 2026-10-02: @claude-mythos-5@ and @claude-mythos-5-1@ are deliberately
-- absent. Anthropic offers them only to approved Project Glasswing
-- customers, so no general key can prove them live, and models.dev omits
-- both from its @anthropic@ provider. Mythos 5.1 shares Fable 5.1's API
-- facts and standard prices; callers with access can record-update
-- @Baikai.Models.Generated.anthropic_claude_fable_5_1@ with the Mythos id.
-- https://platform.claude.com/docs/en/models/fable-5-1/migration-guide
-- https://platform.claude.com/docs/en/about-claude/pricing
anthropicInclude :: Map Text AnthropicGenerationFacts
anthropicInclude =
  Map.fromList
    [ -- 2026-08-27: adaptive-only, sampling parameters rejected with a
      -- 400 — Anthropic API reference cached 2026-06-24, as consulted
      -- by REV-2 C.1 (docs/reviews/correctness-and-api-review-follow-up.md).
      -- docs/plans/60-... named this id as the one the include set did not
      -- yet carry, and stated the facts it would have to arrive with.
      ("claude-opus-5", asyncTools fastAdaptive),
      -- 2026-09-23: always-on adaptive thinking; forced tool choice is
      -- rejected. Nondefault sampling is rejected on Claude 4.7 and later;
      -- fast mode is supported on the Claude API.
      -- https://platform.claude.com/docs/en/models/opus-5-5/whats-new-opus-5-5
      -- https://platform.claude.com/docs/en/claude_api_primer
      -- https://platform.claude.com/docs/en/build-with-claude/fast-mode
      ("claude-opus-5-5", asyncTools opus55Facts),
      -- 2026-12-26: always-on adaptive thinking; disabled thinking, forced
      -- tool choice, sampling and prefill return 400. Fast mode for this
      -- model is offered on Google Cloud only, not on the Claude API.
      -- https://platform.claude.com/docs/en/models/opus-5-6/migration-guide
      -- https://platform.claude.com/docs/en/build-with-claude/fast-mode#feature-availability
      ("claude-opus-5-6", asyncTools alwaysThinking),
      -- 2026-08-27: adaptive-only, sampling parameters rejected with a
      -- 400 — same source.
      -- 2026-12-12: fast mode removed on 2026-11-30; speed "fast" now
      -- returns an error. The fast-mode guide no longer lists this model.
      -- https://platform.claude.com/docs/en/release-notes/overview
      -- https://platform.claude.com/docs/en/build-with-claude/fast-mode
      ("claude-opus-4-8", asyncTools adaptiveNoSampling),
      -- 2026-08-27: adaptive-only, sampling parameters rejected — same source.
      ("claude-opus-4-7", adaptiveNoSampling),
      -- 2026-08-27: accepts both thinking shapes, but the budget shape is
      -- deprecated for this generation, so baikai sends the adaptive one;
      -- sampling parameters still accepted — same source.
      ("claude-opus-4-6", adaptiveWithSampling),
      -- 2026-08-27: budget shape, sampling parameters accepted — same source.
      ("claude-opus-4-5", budgetWithSampling),
      -- 2026-08-27: adaptive-only, sampling parameters rejected with a 400.
      -- This is the finding: the retired prefix table did not know this id
      -- and sent it budget_tokens — same source.
      ("claude-sonnet-5", asyncTools adaptiveNoSampling),
      -- 2026-09-29: adaptive thinking on by default; forced tool choice and
      -- nondefault sampling return 400; no fast mode. The "disabled" thinking
      -- type returns 400 too; its lowest setting is "between_tools".
      -- https://platform.claude.com/docs/en/models/sonnet-5-5/whats-new-sonnet-5-5
      -- https://platform.claude.com/docs/en/build-with-claude/fast-mode
      ("claude-sonnet-5-5", asyncTools (adaptiveNoSampling & #supportsForcedToolChoice .~ False & #supportsThinkingDisabled .~ False)),
      -- 2026-12-26: the same request rules as Opus 5.6; no fast mode.
      -- https://platform.claude.com/docs/en/models/sonnet-5-6/migration-guide
      ("claude-sonnet-5-6", asyncTools alwaysThinking),
      -- 2026-08-27: as claude-opus-4-6 — budget deprecated but functional,
      -- sampling accepted; baikai prefers the non-deprecated shape — same
      -- source. Plan 40 left this membership to a live check that never
      -- happened; docs/plans/60-... M4 is where it meets a real key.
      ("claude-sonnet-4-6", adaptiveWithSampling),
      -- 2026-08-27: budget shape, sampling parameters accepted — same source.
      ("claude-haiku-4-5", budgetWithSampling),
      -- 2026-10-10: adaptive thinking on by default, and manual budget
      -- thinking returns 400; nondefault sampling returns 400. Forced tool
      -- choice is accepted, and that response starts with the tool call
      -- and has no thinking block. No fast mode.
      -- https://platform.claude.com/docs/en/models/haiku-5-5/overview
      -- https://platform.claude.com/docs/en/models/haiku-5-5/migration-guide
      -- https://platform.claude.com/docs/en/build-with-claude/effort
      ("claude-haiku-5-5", asyncTools adaptiveNoSampling),
      -- 2026-08-27: adaptive-only, sampling parameters rejected — same source.
      ("claude-fable-5", asyncTools (adaptiveNoSampling & #supportsThinkingDisabled .~ False)),
      -- 2026-09-07: always-on adaptive thinking; omit sampling parameters.
      -- https://platform.claude.com/docs/en/models/fable-5-1/whats-new-fable-5-1
      ("claude-fable-5-1", asyncTools (adaptiveNoSampling & #supportsForcedToolChoice .~ False & #supportsThinkingDisabled .~ False)),
      -- 2026-11-20: always-on adaptive thinking, no sampling or forced
      -- tool choice, and double standard rates in fast mode.
      -- https://platform.claude.com/docs/en/models/fable-5-2/migration-guide
      -- https://platform.claude.com/docs/en/build-with-claude/fast-mode
      ("claude-fable-5-2", asyncTools (adaptiveNoSampling & #supportsForcedToolChoice .~ False & #supportsThinkingDisabled .~ False & #fastModeCost ?~ CatalogCost 16 80 0.4 20))
    ]
  where
    -- 2026-12-12: async tools (running tool results and the wait_20261101
    -- tool) are generally available on Fable 5.2, 5.1 and 5, Opus 5.5, 5
    -- and 4.8, Sonnet 5.5 and 5, and Haiku 5.5. The page's supportedModels
    -- list omits Opus 4.7, 4.6 and 4.5, Sonnet 4.6 and 4.5, and Haiku 4.5,
    -- which keep the False default. The Models API reports the same fact
    -- as capabilities.async_tools.supported.
    -- https://platform.claude.com/docs/en/agents-and-tools/tool-use/async-tools
    asyncTools = #supportsAsyncTools .~ True
    -- Opus 5.6 and Sonnet 5.6 joined the list on 2026-12-26.
    alwaysThinking = adaptiveNoSampling & #supportsForcedToolChoice .~ False & #supportsThinkingDisabled .~ False
    opus55Facts = adaptiveNoSampling & #supportsForcedToolChoice .~ False & #supportsThinkingDisabled .~ False & #fastModeCost ?~ CatalogCost 8 40 0.4 10
    -- 2026-09-23: Fable 5.1 and Opus 5.5 reject forced choice; older curated
    -- models accept it subject to their separate manual-thinking constraint.
    -- https://platform.claude.com/docs/en/api/errors
    -- https://platform.claude.com/docs/en/models/fable-5-1/migration-guide
    -- 2026-10-19: Opus 5.5, Sonnet 5.5, Fable 5 and Fable 5.1 reject
    -- thinking {"type": "disabled"} with a 400; every other curated model
    -- accepts it (Haiku 5.5 and Opus 5 only at effort high or below).
    -- https://platform.claude.com/docs/en/build-with-claude/thinking-troubleshooting
    -- 2026-09-07: Opus 5 (Opus 4.8 until 2026-11-30); cache multipliers
    -- stack on fast rates.
    -- https://platform.claude.com/docs/en/build-with-claude/fast-mode
    fastAdaptive = adaptiveNoSampling & #fastModeCost ?~ CatalogCost 10 50 1 12.5
    adaptiveNoSampling = AnthropicGenerationFacts AnthropicThinkingAdaptive False True True AnthropicPrefillUnsupported Nothing False
    adaptiveWithSampling = AnthropicGenerationFacts AnthropicThinkingAdaptive True True True AnthropicPrefillUnsupported Nothing False
    -- https://platform.claude.com/docs/en/api/errors#prefill-not-supported
    -- https://platform.claude.com/docs/en/build-with-claude/thinking#response-prefill-and-forced-tool-use
    budgetWithSampling = AnthropicGenerationFacts AnthropicThinkingBudget True True True AnthropicPrefillRequiresThinkingOff Nothing False

-- | OpenAI curation with a Chat default and explicit Responses overrides.
openaiSpec :: ProviderSpec
openaiSpec =
  ProviderSpec
    { provider = "openai",
      baseUrl = "https://api.openai.com",
      api = "openai-chat-completions",
      include = (`Map.member` openaiInclude),
      apiFor = \mid -> case Map.lookup mid openaiInclude >>= id of
        Just (CatalogResponsesCompat _) -> Just "openai-responses"
        _ -> Nothing,
      compatFor = \mid -> Map.lookup mid openaiInclude >>= id
    }

-- | Provider spec for Anthropic's first-party messages endpoint.
anthropicSpec :: ProviderSpec
anthropicSpec =
  ProviderSpec
    { provider = "anthropic",
      baseUrl = "https://api.anthropic.com",
      api = "anthropic-messages",
      include = (`Map.member` anthropicInclude),
      apiFor = const Nothing,
      compatFor = fmap CatalogAnthropicCompat . (`Map.lookup` anthropicInclude)
    }

-- | Normalize one provider's upstream models into a 'Catalog'. Keeps
-- only @tool_call == True@ models that pass the curation predicate,
-- maps each upstream model to a 'CatalogModel' (dropping @pdf@ and any
-- non-text/image modality; missing costs and limits default to 0 so a
-- human notices), and sorts by model id for deterministic output.
normalizeProvider :: ProviderSpec -> Map Text UpstreamModel -> Catalog
normalizeProvider spec upstream =
  Catalog
    { provider = spec ^. #provider,
      baseUrl = spec ^. #baseUrl,
      api = spec ^. #api,
      models = sortOn (^. #modelId) (map toCatalogModel kept)
    }
  where
    kept =
      [ m
      | m <- Map.elems upstream,
        m ^. #toolCall,
        (spec ^. #include) (m ^. #modelId)
      ]
    toCatalogModel m =
      CatalogModel
        { modelId = m ^. #modelId,
          name = normalizeName (fromMaybe (m ^. #modelId) (m ^. #name)),
          reasoning = m ^. #reasoning,
          outputKind = Model.GenerativeOutput,
          input =
            if "image" `elem` (m ^. #inputModalities)
              then [InputText, InputImage]
              else [InputText],
          cost =
            CatalogCost
              { inputCost = fromMaybe 0 (m ^. #inputCost),
                outputCost = fromMaybe 0 (m ^. #outputCost),
                cacheReadCost = fromMaybe 0 (m ^. #cacheReadCost),
                cacheWriteCost = fromMaybe 0 (m ^. #cacheWriteCost)
              },
          fastModeCost = case (spec ^. #compatFor) (m ^. #modelId) of
            Just (CatalogAnthropicCompat facts) -> facts ^. #fastModeCost
            _ -> Nothing,
          pricingPolicy = Map.lookup (spec ^. #provider, m ^. #modelId) pricingPolicies,
          contextWindow = fromMaybe 0 (m ^. #contextWindow),
          maxOutputTokens = fromMaybe 0 (m ^. #maxOutputTokens),
          apiOverride = (spec ^. #apiFor) (m ^. #modelId),
          compat = (spec ^. #compatFor) (m ^. #modelId)
        }

-- | Strip a trailing @" (latest)"@ display-name suffix that models.dev
-- attaches to the "latest" aliases (e.g. @"Claude Opus 4.5 (latest)"@).
-- This is a systematic upstream wart, so it is normalized for every
-- provider rather than via a per-model override.
normalizeName :: Text -> Text
normalizeName n = fromMaybe n (Text.stripSuffix " (latest)" n)

-- * Override layer ----------------------------------------------------

-- | A hand-maintained correction for one @(provider, modelId)@ pair.
-- Every field except the key is a @Maybe@: 'Nothing' leaves the
-- normalized value untouched, 'Just' overwrites it. Build entries from
-- 'emptyOverride' and set only the fields that need correcting.
data Override = Override
  { provider :: !Text,
    modelId :: !Text,
    name :: !(Maybe Text),
    reasoning :: !(Maybe Bool),
    inputCost :: !(Maybe Scientific),
    outputCost :: !(Maybe Scientific),
    cacheReadCost :: !(Maybe Scientific),
    cacheWriteCost :: !(Maybe Scientific),
    contextWindow :: !(Maybe Integer),
    maxOutputTokens :: !(Maybe Integer)
  }
  deriving stock (Eq, Show, Generic)

-- | An override that changes nothing, keyed by provider and model id.
emptyOverride :: Text -> Text -> Override
emptyOverride prov mid =
  Override
    { provider = prov,
      modelId = mid,
      name = Nothing,
      reasoning = Nothing,
      inputCost = Nothing,
      outputCost = Nothing,
      cacheReadCost = Nothing,
      cacheWriteCost = Nothing,
      contextWindow = Nothing,
      maxOutputTokens = Nothing
    }

-- | The hand-maintained correction table, applied after normalization.
-- Each entry MUST carry a dated comment explaining why upstream is
-- wrong, exactly as pi-mono's @generate-models.ts@ documents its
-- corrections. Order does not matter; entries are keyed by
-- @(provider, modelId)@.
overrides :: [Override]
overrides =
  [ -- 2026-06-21: models.dev has periodically reported Claude Opus
    -- cache_read at 3x the published rate (1.5 instead of 0.5 /Mtok) —
    -- the same wart pi-mono hard-corrects in generate-models.ts
    -- ("models.dev has 3x the correct pricing"). Pin cache_read to
    -- Anthropic's published 0.5 so an upstream regression cannot
    -- silently inflate cached-input cost.
    emptyOverride "anthropic" "claude-opus-4-5" & #cacheReadCost ?~ 0.5
  ]

-- | Apply all overrides matching this catalog's provider to its
-- models. A model with no matching override is returned unchanged.
applyOverrides :: [Override] -> Catalog -> Catalog
applyOverrides ovs cat = cat & #models %~ map applyMatching
  where
    prov = cat ^. #provider
    byKey =
      Map.fromList
        [((o ^. #provider, o ^. #modelId), o) | o <- ovs]
    applyMatching m =
      maybe m (`applyOne` m) (Map.lookup (prov, m ^. #modelId) byKey)

-- | Overwrite each 'CatalogModel' field for which the override carries
-- a 'Just'. 'Nothing' fields are left as normalized.
applyOne :: Override -> CatalogModel -> CatalogModel
applyOne o m =
  m
    & #name
    %~ overwrite (o ^. #name)
    & #reasoning
    %~ overwrite (o ^. #reasoning)
    & #cost
    . #inputCost
    %~ overwrite (o ^. #inputCost)
    & #cost
    . #outputCost
    %~ overwrite (o ^. #outputCost)
    & #cost
    . #cacheReadCost
    %~ overwrite (o ^. #cacheReadCost)
    & #cost
    . #cacheWriteCost
    %~ overwrite (o ^. #cacheWriteCost)
    & #contextWindow
    %~ overwrite (o ^. #contextWindow)
    & #maxOutputTokens
    %~ overwrite (o ^. #maxOutputTokens)
  where
    overwrite :: Maybe a -> a -> a
    overwrite = maybe id const

-- | Override keys @(provider, modelId)@ that match no model in any of
-- the given catalogs (restricted to providers actually present, so an
-- override for an unfetched provider is not falsely flagged). The tool
-- warns on these so stale overrides get noticed without failing.
staleOverrides :: [Override] -> [Catalog] -> [(Text, Text)]
staleOverrides ovs cats =
  [ (o ^. #provider, o ^. #modelId)
  | o <- ovs,
    (o ^. #provider) `Set.member` provs,
    (o ^. #provider, o ^. #modelId) `Set.notMember` present
  ]
  where
    provs = Set.fromList (map (^. #provider) cats)
    present =
      Set.fromList
        [ (cat ^. #provider, m ^. #modelId)
        | cat <- cats,
          m <- cat ^. #models
        ]

-- * Rendering ---------------------------------------------------------

-- | Render a 'Catalog' as catalog JSON, byte-for-byte in the style of
-- the hand-maintained files: 2-space indent, an inline @input@ array,
-- costs as decimal numbers with a trailing @.0@ on whole values, and a
-- trailing newline.
renderCatalog :: Catalog -> ByteString
renderCatalog cat = encodeUtf8 (Text.unlines (renderLines cat))

renderLines :: Catalog -> [Text]
renderLines cat =
  ["{"]
    ++ [ "  \"provider\": " <> jsonString (cat ^. #provider) <> ",",
         "  \"baseUrl\": " <> jsonString (cat ^. #baseUrl) <> ",",
         "  \"api\": " <> jsonString (cat ^. #api) <> ",",
         "  \"compat\": \"auto\","
       ]
    ++ modelsSection (cat ^. #models)
    ++ ["}"]

modelsSection :: [CatalogModel] -> [Text]
modelsSection [] = ["  \"models\": []"]
modelsSection ms =
  ["  \"models\": ["]
    ++ concat (addBlockCommas (map renderModel ms))
    ++ ["  ]"]

-- | Append a trailing comma to the last line of each block except the
-- final one, so emitted model objects are comma-separated.
addBlockCommas :: [[Text]] -> [[Text]]
addBlockCommas [] = []
addBlockCommas [b] = [b]
addBlockCommas (b : rest) = appendCommaToLast b : addBlockCommas rest
  where
    appendCommaToLast xs = case reverse xs of
      [] -> xs
      (lastLine : front) -> reverse ((lastLine <> ",") : front)

renderModel :: CatalogModel -> [Text]
renderModel m =
  [ "    {",
    "      \"id\": " <> jsonString (m ^. #modelId) <> ",",
    "      \"name\": " <> jsonString (m ^. #name) <> ",",
    "      \"reasoning\": " <> jsonBool (m ^. #reasoning) <> ",",
    "      \"input\": " <> renderInput (m ^. #input) <> ",",
    "      \"cost\": {",
    "        \"input\": " <> renderNum (c ^. #inputCost) <> ",",
    "        \"output\": " <> renderNum (c ^. #outputCost) <> ",",
    "        \"cacheRead\": " <> renderNum (c ^. #cacheReadCost) <> ",",
    "        \"cacheWrite\": " <> renderNum (c ^. #cacheWriteCost),
    "      },",
    "      \"contextWindow\": " <> Text.pack (show (m ^. #contextWindow)) <> ",",
    "      \"maxOutputTokens\": " <> Text.pack (show (m ^. #maxOutputTokens)) <> ","
  ]
    ++ ["      \"outputKind\": \"judgment\"," | m ^. #outputKind == Model.JudgmentOutput]
    ++ maybe [] (\a -> ["      \"api\": " <> jsonString a <> ","]) (m ^. #apiOverride)
    ++ maybe [] (\r -> ["      \"fastModeCost\": " <> renderFastCost r <> ","]) (m ^. #fastModeCost)
    ++ maybe [] (\p -> ["      \"pricingPolicy\": " <> renderPricingPolicy p <> ","]) (m ^. #pricingPolicy)
    ++ renderModelCompat (m ^. #compat)
    ++ [ "      \"enabled\": true",
         "    }"
       ]
  where
    c = m ^. #cost

-- | Provider documentation verified 2026-09-23; GPT-6.1 Sol and Sonnet 5.5
-- verified 2026-09-29. These rules supplement base
-- models.dev rates, which do not describe the full request billing policy.
-- https://developers.openai.com/api/docs/models/gpt-6-astra
-- https://developers.openai.com/api/docs/models/gpt-6-sol
-- https://developers.openai.com/api/docs/models/gpt-6-luna
-- https://developers.openai.com/api/docs/models/gpt-6.1-sol
-- https://platform.claude.com/docs/en/models/sonnet-5-5/overview
-- https://platform.claude.com/docs/en/models/fable-5-1/overview
-- https://platform.claude.com/docs/en/models/opus-5-5/overview
-- https://platform.claude.com/docs/en/build-with-claude/fast-mode
-- Claude Haiku 5.5 verified 2026-10-10: prompts over 100,000 tokens,
-- counting cache reads and writes, pay the higher rates on every category.
-- https://platform.claude.com/docs/en/about-claude/pricing#long-context-pricing
pricingPolicies :: Map (Text, Text) Model.PricingPolicy
pricingPolicies =
  Map.fromList
    [ (("anthropic", "claude-opus-5-5"), Model.PricingPolicy [] (Just 8)),
      -- 2026-12-26: flat rates and separate 1h cache-write rates.
      -- https://platform.claude.com/docs/en/about-claude/pricing#model-pricing
      (("anthropic", "claude-opus-5-6"), Model.PricingPolicy [] (Just 8)),
      (("anthropic", "claude-sonnet-5-6"), Model.PricingPolicy [] (Just 4)),
      (("anthropic", "claude-opus-5"), Model.PricingPolicy [] (Just 10)),
      (("anthropic", "claude-opus-4-8"), Model.PricingPolicy [] (Just 10)),
      -- 2026-11-20: Standard rates double for input and cache and increase
      -- 1.5x for output when input exceeds 272K.
      -- https://developers.openai.com/api/docs/models/gpt-6.2-astra
      -- https://developers.openai.com/api/docs/models/gpt-6.2-sol
      -- 2026-12-11: Astra 6.3 retains the same Standard tier and cache rates.
      -- https://developers.openai.com/api/docs/models/gpt-6.3-astra
      (("openai", "gpt-6.3-astra"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 16 60 0.8 20) (Just 40)] (Just 20)),
      (("openai", "gpt-6.2-astra"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 16 60 0.8 20) (Just 40)] (Just 20)),
      (("openai", "gpt-6.2-sol"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 4 15 0.2 5) (Just 10)] (Just 5)),
      (("openai", "gpt-6-astra"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 20 75 2 25) Nothing] Nothing),
      (("anthropic", "claude-sonnet-5-5"), Model.PricingPolicy [] (Just 4)),
      (("openai", "gpt-6.1-sol"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 4 15 0.2 5) Nothing] Nothing),
      (("openai", "gpt-6-sol"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 4 15 0.4 5) Nothing] Nothing),
      -- 2026-10-25: Luna Responses accepts 12h. The standard pricing table
      -- publishes 0.25/M below/at 272K and 0.50/M above, matching the
      -- guide's total 2.5x uncached-input rate (not an added surcharge).
      (("openai", "gpt-6-luna"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 0.2 0.75 0.02 0.25) (Just 0.5)] (Just 0.25)),
      (("anthropic", "claude-fable-5-1"), Model.PricingPolicy [] (Just 20)),
      -- 2026-11-20: Fable 5.2 has flat rates and a distinct 1h cache-write rate.
      -- https://platform.claude.com/docs/en/about-claude/pricing
      (("anthropic", "claude-fable-5-2"), Model.PricingPolicy [] (Just 16)),
      -- 2026-11-20: Terra doubles input and cache rates and charges 1.5x
      -- output above 272K. The 12h write rate also doubles in that tier.
      -- https://developers.openai.com/api/docs/models/gpt-6.1-terra
      (("openai", "gpt-6.1-terra"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 2 7.5 0.1 2.5) (Just 5)] (Just 2.5)),
      -- 2026-11-20: GPT-5.6 uses Sol's prices. The whole-request
      -- threshold also applies to the Terra and Luna GPT-5.6 models.
      -- 2026-12-12: the promotion ended on 2026-11-30. Standard Sol rates
      -- are $5/$30/$0.50/$6.25 and above 272K $10/$45/$1/$12.50.
      -- https://developers.openai.com/api/docs/pricing
      -- https://developers.openai.com/api/docs/models/gpt-5.6-sol
      -- https://developers.openai.com/api/docs/models/gpt-5.6-terra
      -- https://developers.openai.com/api/docs/models/gpt-5.6-luna
      (("openai", "gpt-5.6"), gpt56SolPricing),
      (("openai", "gpt-5.6-sol"), gpt56SolPricing),
      (("openai", "gpt-5.6-terra"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 4 18 0.4 5) Nothing] Nothing),
      (("openai", "gpt-5.6-luna"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 0.4 1.8 0.04 0.5) Nothing] Nothing),
      -- 2026-12-26: GPT-5.5 and GPT-5.4 double input and cached input and
      -- charge 1.5x output for the whole request above 272K input tokens.
      -- Neither bills cache writes. GPT-5.4 mini and nano have no long tier.
      -- https://developers.openai.com/api/docs/models/gpt-5.5
      -- https://developers.openai.com/api/docs/models/gpt-5.4
      -- https://developers.openai.com/api/docs/pricing
      (("openai", "gpt-5.5"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 10 45 1 0) Nothing] Nothing),
      (("openai", "gpt-5.4"), Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 5 22.5 0.5 0) Nothing] Nothing),
      -- 2026-11-20: Messages accepts 1h cache writes on these models.
      -- https://platform.claude.com/docs/en/about-claude/pricing#model-pricing
      (("anthropic", "claude-fable-5"), Model.PricingPolicy [] (Just 20)),
      (("anthropic", "claude-haiku-4-5"), Model.PricingPolicy [] (Just 2)),
      (("anthropic", "claude-opus-4-5"), Model.PricingPolicy [] (Just 10)),
      (("anthropic", "claude-opus-4-6"), Model.PricingPolicy [] (Just 10)),
      (("anthropic", "claude-opus-4-7"), Model.PricingPolicy [] (Just 10)),
      (("anthropic", "claude-sonnet-4-6"), Model.PricingPolicy [] (Just 6)),
      (("anthropic", "claude-sonnet-5"), Model.PricingPolicy [] (Just 4)),
      (("anthropic", "claude-haiku-5-5"), Model.PricingPolicy [Model.InputPriceTier 100000 (Model.ModelCost 0.5 2.5 0.05 0.625) (Just 1)] (Just 0.2))
    ]
  where
    gpt56SolPricing = Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 10 45 1 12.5) Nothing] Nothing

renderPricingPolicy :: Model.PricingPolicy -> Text
renderPricingPolicy p = "{\"inputTiers\": [" <> Text.intercalate ", " (map tier (Model.inputTiers p)) <> "]" <> long policyLong <> "}"
  where
    Model.PricingPolicy {Model.longCacheWriteCost = policyLong} = p
    num = renderNum . fst . fromRationalRepetendUnlimited
    long = maybe "" (\r -> ", \"longCacheWriteCost\": " <> num r)
    tier (Model.InputPriceTier above tierRates tierLong) = "{\"inputAbove\": " <> Text.pack (show above) <> ", \"rates\": " <> rates tierRates <> long tierLong <> "}"
    rates c = "{\"input\": " <> num (Model.inputCost c) <> ", \"output\": " <> num (Model.outputCost c) <> ", \"cacheRead\": " <> num (Model.cacheReadCost c) <> ", \"cacheWrite\": " <> num (Model.cacheWriteCost c) <> "}"

-- | Render the per-model @compat@ block, if the provider spec supplied
-- one. The block sits between @maxOutputTokens@ and @enabled@ so a
-- @git diff@ over the catalog shows a generation's wire facts next to
-- its limits.
renderModelCompat :: Maybe CatalogModelCompat -> [Text]
renderModelCompat Nothing = []
renderModelCompat (Just (CatalogAnthropicCompat facts)) =
  [ "      \"compat\": {",
    "        \"kind\": \"anthropic-messages\",",
    "        \"thinkingStyle\": "
      <> jsonString (renderThinkingStyle (facts ^. #thinkingStyle))
      <> ",",
    "        \"supportsSamplingParameters\": "
      <> jsonBool (facts ^. #supportsSamplingParameters)
      <> ",",
    "        \"supportsFastMode\": " <> jsonBool (maybe False (const True) (facts ^. #fastModeCost)) <> ",",
    "        \"supportsForcedToolChoice\": " <> jsonBool (facts ^. #supportsForcedToolChoice) <> ",",
    "        \"supportsThinkingDisabled\": " <> jsonBool (facts ^. #supportsThinkingDisabled) <> ",",
    "        \"supportsAsyncTools\": " <> jsonBool (facts ^. #supportsAsyncTools) <> ",",
    "        \"assistantPrefillPolicy\": " <> jsonString (renderPrefillPolicy (facts ^. #assistantPrefillPolicy)),
    "      },"
  ]
renderModelCompat (Just (CatalogOpenAICompat facts)) =
  [ "      \"compat\": {",
    "        \"kind\": \"openai-completions\",",
    "        \"supportsToolCalls\": " <> jsonBool (facts ^. #supportsToolCalls) <> ",",
    "        \"supportsSamplingParameters\": " <> jsonBool (facts ^. #supportsSamplingParameters) <> ",",
    "        \"nativeCachePolicy\": " <> maybe "null" (decodeUtf8 . LBS.toStrict . encode) (facts ^. #nativeCachePolicy) <> ",",
    "        \"supportedReasoningEfforts\": " <> maybe "null" (\xs -> "[" <> Text.intercalate ", " (map (jsonString . renderThinkingLevel) xs) <> "]") (facts ^. #supportedReasoningEfforts),
    "      },"
  ]
renderModelCompat (Just (CatalogResponsesCompat facts)) =
  [ "      \"compat\": {",
    "        \"kind\": \"openai-responses\",",
    "        \"supportsSamplingParameters\": " <> jsonBool (facts ^. #supportsSamplingParameters) <> ",",
    "        \"supportsLongCacheRetention\": " <> jsonBool (facts ^. #supportsLongCacheRetention) <> ",",
    "        \"supportsPromptCacheOptions\": " <> jsonBool (facts ^. #supportsPromptCacheOptions) <> ","
  ]
    <> ["        \"systemPromptInInput\": true," | facts ^. #systemPromptInInput]
    <> ["        \"supportsPersistentReasoning\": true," | facts ^. #supportsPersistentReasoning]
    <> [ "        \"nativeCachePolicy\": " <> maybe "null" (decodeUtf8 . LBS.toStrict . encode) (facts ^. #nativeCachePolicy) <> ",",
         "        \"supportedReasoningEfforts\": " <> maybe "null" (\xs -> "[" <> Text.intercalate ", " (map (jsonString . renderThinkingLevel) xs) <> "]") (facts ^. #supportedReasoningEfforts),
         "      },"
       ]

-- | The catalog dialect spells the thinking style as a word, as every
-- other catalog enum does. The derived JSON instance on
-- 'Baikai.Compat.AnthropicThinkingStyle' is part of 'Baikai.Model.Model'\'s
-- pinned round trip and is deliberately not reused here.
renderPrefillPolicy :: AnthropicAssistantPrefillPolicy -> Text
renderPrefillPolicy = \case
  AnthropicPrefillUnsupported -> "unsupported"
  AnthropicPrefillRequiresThinkingOff -> "requires-thinking-off"

renderThinkingStyle :: AnthropicThinkingStyle -> Text
renderThinkingStyle AnthropicThinkingBudget = "budget"
renderThinkingStyle AnthropicThinkingAdaptive = "adaptive"

renderInput :: [InputModality] -> Text
renderInput ms = "[" <> Text.intercalate ", " (map one ms) <> "]"
  where
    one InputText = "\"text\""
    one InputImage = "\"image\""
    one InputData = "\"data\""

jsonBool :: Bool -> Text
jsonBool True = "true"
jsonBool False = "false"

-- | Render a cost as a fixed-point decimal. Whole values gain a
-- trailing @.0@ (e.g. @15@ → @15.0@) to match the existing files;
-- fractional values keep their natural decimal form (e.g. @0.075@).
renderNum :: Scientific -> Text
renderNum = Text.pack . formatScientific Fixed Nothing

-- | Render a 'Text' as a JSON string literal. Delegate escaping to aeson so
-- control characters, quotes, and backslashes follow the JSON encoder exactly.
jsonString :: Text -> Text
jsonString = decodeUtf8 . LBS.toStrict . encode . String

renderFastCost :: CatalogCost -> Text
renderFastCost c = "{\"input\": " <> renderNum (c ^. #inputCost) <> ", \"output\": " <> renderNum (c ^. #outputCost) <> ", \"cacheRead\": " <> renderNum (c ^. #cacheReadCost) <> ", \"cacheWrite\": " <> renderNum (c ^. #cacheWriteCost) <> "}"
