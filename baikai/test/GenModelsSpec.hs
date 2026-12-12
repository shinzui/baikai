{-# LANGUAGE OverloadedRecordDot #-}

module GenModelsSpec (tests) where

import Baikai.Api (Api (AnthropicMessages, OpenAIChatCompletions, OpenAIResponses))
import Baikai.Compat
  ( AnthropicThinkingStyle (AnthropicThinkingAdaptive),
    defaultAnthropicMessagesCompat,
    supportsFastMode,
    supportsSamplingParameters,
    supportsThinkingDisabled,
    thinkingStyle,
  )
import Baikai.Compat qualified as C
import Baikai.Model (InputModality (InputText))
import Baikai.Model qualified
import Control.Monad (forM_)
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KM
import Data.Text (Text)
import Data.Text qualified as Text
import GenModelsCore
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase)

tests :: TestTree
tests =
  testGroup
    "Baikai.GenModels"
    [ testCase "legacy OpenAI runtime JSON defaults missing native policy" $ do
        let legacy c = case Aeson.toJSON c of Aeson.Object o -> Aeson.Object (foldr KM.delete o ["nativeCachePolicy", "cacheControlFormat", "supportedReasoningEfforts", "supportsPersistentReasoning"]); v -> v
        case Aeson.fromJSON (legacy C.defaultOpenAIResponsesCompat) of
          Aeson.Success c -> assertBool "absent Responses policy" ((c :: C.OpenAIResponsesCompat).nativeCachePolicy == Nothing && not c.supportsPersistentReasoning)
          Aeson.Error err -> assertFailure err
        case Aeson.fromJSON (legacy C.defaultOpenAICompletionsCompat) of
          Aeson.Success c -> assertBool "absent Chat policy" ((c :: C.OpenAICompletionsCompat).nativeCachePolicy == Nothing)
          Aeson.Error err -> assertFailure err,
      testCase "native catalog rejects contradictory controls and unpriced Long naming model" $ do
        let conflicting = CatalogCompatOpenAI (C.defaultOpenAICompletionsCompat {C.cacheControlFormat = Just C.CacheControlFormatAnthropic, C.nativeCachePolicy = Just (C.NativeCacheModern False True)})
            unpriced = CatalogCompatResponses (C.defaultOpenAIResponsesCompat {C.nativeCachePolicy = Just (C.NativeCacheModern True True)})
            emptyLegacy = CatalogCompatResponses (C.defaultOpenAIResponsesCompat {C.nativeCachePolicy = Just (C.NativeCacheLegacy False False)})
        forM_ [conflicting, unpriced, emptyLegacy] $ \block -> do
          let c = collisionCatalog {models = [(model "invalid-cache-model") {entryCompatOverride = Just block}]}
          case checkNativeCacheCompat (flattenEntries c) of
            Left err -> assertBool "names model" ("invalid-cache-model" `Text.isInfixOf` err)
            Right () -> assertFailure "invalid policy accepted",
      testCase "legacy Anthropic model JSON does not invent disable support" $ do
        let raw = case Aeson.toJSON (defaultAnthropicMessagesCompat {supportsThinkingDisabled = True}) of
              Aeson.Object o -> Aeson.Object (KM.delete "supportsThinkingDisabled" o)
              other -> other
        case Aeson.fromJSON raw of
          Aeson.Error err -> assertFailure err
          Aeson.Success c -> assertBool "missing fact is conservative" (not (supportsThinkingDisabled c)),
      testCase "fast capability and rates must agree in both directions" $ do
        forM_ [(True, Nothing), (False, Just (CostEntry 10 50 1 12.5))] $ \(supported, rates) -> do
          let block = CatalogCompatAnthropic (defaultAnthropicMessagesCompat {supportsFastMode = supported})
              catalog = (anthropicCatalog CatalogCompatAuto (Just block)) {models = [(model "claude-x") {entryCompatOverride = Just block, entryFastModeCost = rates}]}
          case checkAnthropicCompat (flattenEntries catalog) of
            Left err -> assertBool "names model" ("claude-x" `Text.isInfixOf` err)
            Right () -> assertFailure "contradictory fast-mode catalog accepted",
      testCase "catalog rejects invalid policy thresholds and negative rates" $ do
        let cost n = Aeson.object ["input" Aeson..= (n :: Int), "output" Aeson..= (1 :: Int), "cacheRead" Aeson..= (0 :: Int), "cacheWrite" Aeson..= (0 :: Int)]
            tier n rate = Aeson.object ["inputAbove" Aeson..= (n :: Int), "rates" Aeson..= cost rate]
            policy tiers = Aeson.object ["inputTiers" Aeson..= tiers]
            entry p = Aeson.object ["id" Aeson..= ("test" :: Text), "name" Aeson..= ("Test" :: Text), "input" Aeson..= (["text"] :: [Text]), "cost" Aeson..= cost 1, "contextWindow" Aeson..= (1 :: Int), "maxOutputTokens" Aeson..= (1 :: Int), "pricingPolicy" Aeson..= p]
        forM_ [policy [Aeson.object ["inputAbove" Aeson..= (1 :: Int), "rates" Aeson..= Aeson.object ["input" Aeson..= (1 :: Int), "output" Aeson..= (1 :: Int)]]], policy [tier (-1) 1], policy [tier 1 1, tier 1 1], policy [tier 2 1, tier 1 1], policy [tier 1 (-1)], Aeson.object ["longCacheWriteCost" Aeson..= (-1 :: Int)]] $ \p ->
          case Aeson.fromJSON (entry p) :: Aeson.Result ModelEntry of
            Aeson.Error _ -> pure ()
            Aeson.Success _ -> assertFailure "invalid policy accepted",
      testCase "per-model API override changes only the selected binding" $ do
        let catalog = collisionCatalog {models = [model "legacy", (model "native") {entryApiOverride = Just OpenAIResponses}]}
            rendered = renderModule (flattenEntries catalog)
        assertBool "legacy inherits file API" ("api = OpenAIChatCompletions" `Text.isInfixOf` rendered)
        assertBool "native overrides API" ("api = OpenAIResponses" `Text.isInfixOf` rendered),
      testCase "Responses catalog compat parses and renders all endpoint facts" $ do
        let raw = Aeson.object ["kind" Aeson..= ("openai-responses" :: Text), "supportsSamplingParameters" Aeson..= False, "supportsLongCacheRetention" Aeson..= False, "supportsPromptCacheOptions" Aeson..= True, "supportedReasoningEfforts" Aeson..= (["low", "max"] :: [Text])]
        case Aeson.fromJSON raw of
          Aeson.Error err -> assertFailure err
          Aeson.Success block -> do
            let rendered = renderModule (flattenEntries collisionCatalog {models = [(model "native") {entryApiOverride = Just OpenAIResponses, entryCompatOverride = Just block}]})
            mapM_ (\expected -> assertBool (Text.unpack expected) (expected `Text.isInfixOf` rendered)) ["CompatOpenAIResponses", "supportsPromptCacheOptions = True", "supportsLongCacheRetention = False", "supportsSamplingParameters = False", "Just [ThinkingLow, ThinkingMax]"],
      testCase "OpenAI effort policy rejects empty, duplicate, unordered and unknown levels" $
        mapM_
          ( \(kind, levels) ->
              case Aeson.fromJSON (Aeson.object ["kind" Aeson..= kind, "supportedReasoningEfforts" Aeson..= levels]) :: Aeson.Result CatalogCompat of
                Aeson.Error _ -> pure ()
                Aeson.Success _ -> assertFailure "invalid effort policy accepted"
          )
          [(kind, levels) | kind <- ["openai-completions", "openai-responses"] :: [Text], levels <- [[], ["low", "low"], ["high", "low"], ["unknown"], ["low", "persistent"]] :: [[Text]]],
      testCase "catalog refuses persistent capability for a model without reasoning" $ do
        let block = Aeson.object ["kind" Aeson..= ("openai-responses" :: Text), "supportsPersistentReasoning" Aeson..= True]
            modelRow extras =
              Aeson.object $
                [ "id" Aeson..= ("test" :: Text),
                  "name" Aeson..= ("Test" :: Text),
                  "input" Aeson..= (["text"] :: [Text]),
                  "cost" Aeson..= Aeson.object ["input" Aeson..= (1 :: Int), "output" Aeson..= (1 :: Int), "cacheRead" Aeson..= (0 :: Int), "cacheWrite" Aeson..= (0 :: Int)],
                  "contextWindow" Aeson..= (1 :: Int),
                  "maxOutputTokens" Aeson..= (1 :: Int)
                ]
                  <> extras
            catalog c row = Aeson.object ["provider" Aeson..= ("openai" :: Text), "baseUrl" Aeson..= ("https://api.openai.com" :: Text), "api" Aeson..= ("openai-responses" :: Text), "compat" Aeson..= c, "models" Aeson..= [row]]
        forM_ [catalog block (modelRow []), catalog (Aeson.String "auto") (modelRow ["compat" Aeson..= block])] $ \raw ->
          case Aeson.fromJSON raw :: Aeson.Result CatalogFile of
            Aeson.Error _ -> pure ()
            Aeson.Success _ -> assertFailure "non-reasoning model accepted persistent capability",
      testCase "checkIdentifierCollisions rejects sanitized binding duplicates" $ do
        let entries = flattenEntries collisionCatalog
        case checkIdentifierCollisions entries of
          Right () -> assertFailure "expected duplicate generated identifier to be rejected"
          Left err -> do
            assertBool "mentions duplicate identifier" ("openai_a_b" `Text.isInfixOf` err)
            assertBool "mentions first origin" ("openai/a-b" `Text.isInfixOf` err)
            assertBool "mentions second origin" ("openai/a_b" `Text.isInfixOf` err),
      testCase "checkAnthropicCompat rejects an entry left at compat auto" $ do
        let entries = flattenEntries (anthropicCatalog CatalogCompatAuto Nothing)
        case checkAnthropicCompat entries of
          Right () ->
            assertFailure
              "expected an anthropic-messages entry with no compat block to be rejected"
          Left err -> do
            assertBool "names the entry" ("anthropic/claude-x" `Text.isInfixOf` err)
            assertBool "names the fix" ("thinkingStyle" `Text.isInfixOf` err)
            assertBool
              "names the sampling field"
              ("supportsSamplingParameters" `Text.isInfixOf` err),
      testCase "checkAnthropicCompat accepts an entry that states its facts" $ do
        let block =
              CatalogCompatAnthropic
                defaultAnthropicMessagesCompat
                  { thinkingStyle = AnthropicThinkingAdaptive,
                    supportsSamplingParameters = False
                  }
            entries = flattenEntries (anthropicCatalog CatalogCompatAuto (Just block))
        case checkAnthropicCompat entries of
          Right () -> pure ()
          Left err -> assertFailure ("unexpected rejection: " <> Text.unpack err),
      testCase "checkAnthropicCompat ignores an OpenAI catalog" $ do
        case checkAnthropicCompat (flattenEntries collisionCatalog) of
          Right () -> pure ()
          Left err -> assertFailure ("unexpected rejection: " <> Text.unpack err)
    ]

-- | A one-model @anthropic-messages@ catalog, with the file-level
-- compat directive and the per-model override both under the caller's
-- control.
anthropicCatalog :: CatalogCompat -> Maybe CatalogCompat -> CatalogFile
anthropicCatalog fileCompat override =
  CatalogFile
    { provider = "anthropic",
      baseUrl = "https://api.anthropic.com",
      api = AnthropicMessages,
      compat = fileCompat,
      models = [(model "claude-x") {entryCompatOverride = override}]
    }

collisionCatalog :: CatalogFile
collisionCatalog =
  CatalogFile
    { provider = "openai",
      baseUrl = "https://api.openai.com",
      api = OpenAIChatCompletions,
      compat = CatalogCompatAuto,
      models =
        [ model "a-b",
          model "a_b"
        ]
    }

model :: Text -> ModelEntry
model mid =
  ModelEntry
    { entryId = mid,
      entryName = mid,
      entryReasoning = False,
      entryInput = [InputText],
      entryOutputKind = Baikai.Model.GenerativeOutput,
      entryCost =
        CostEntry
          { costInput = 0,
            costOutput = 0,
            costCacheRead = 0,
            costCacheWrite = 0
          },
      entryFastModeCost = Nothing,
      entryPricingPolicy = Nothing,
      entryContextWindow = 1,
      entryMaxOutputTokens = 1,
      entryEnabled = True,
      entryApiOverride = Nothing,
      entryCompatOverride = Nothing
    }
