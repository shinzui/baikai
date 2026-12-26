{-# LANGUAGE OverloadedRecordDot #-}

-- | Unit tests for the pure core of @baikai-fetch-models@
-- ('FetchModelsCore'): filtering, curation, modality mapping, cost
-- defaulting, and rendering, exercised against a checked-in
-- models.dev-shaped fixture. No network is involved.
module FetchModelsSpec (tests) where

import Baikai.Compat (AnthropicAssistantPrefillPolicy (..), AnthropicThinkingStyle (..), defaultOpenAICompletionsCompat, defaultOpenAIResponsesCompat)
import Baikai.Compat qualified as C
import Baikai.Model (InputModality (..))
import Baikai.Model qualified
import Baikai.Model qualified as Model
import Baikai.Prelude
import Baikai.ThinkingLevel (ThinkingLevel (..))
import Control.Monad (forM_)
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Lazy qualified as BSL
import Data.Generics.Labels ()
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (listToMaybe)
import Data.Scientific (Scientific)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8)
import Data.Vector qualified as V
import FetchModelsCore
import GenModelsCore qualified as Gen
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

-- | Path to the fixture, relative to the @baikai@ package directory
-- (tests run with that as the working directory, as 'CatalogSpec'
-- relies on for its @src/...@ path).
fixturePath :: FilePath
fixturePath = "test/fixtures/models-dev-sample.json"

loadUpstream :: IO (Map Text (Map Text UpstreamModel))
loadUpstream = do
  raw <- BSL.readFile fixturePath
  case parseUpstream raw of
    Left err -> error ("fixture parse failed: " <> err)
    Right u -> pure u

-- | Build a provider catalog from the fixture.
catalogFor :: Map Text (Map Text UpstreamModel) -> ProviderSpec -> Catalog
catalogFor upstream spec =
  normalizeProvider spec (Map.findWithDefault Map.empty (spec ^. #provider) upstream)

-- | Expected OpenAI catalog after normalization. @gpt-5-pro@ is
-- excluded by curation (Responses-API-only) and @gpt-legacy-nontool@
-- by the @tool_call@ filter; models sort by id, so @gpt-5-nano@
-- precedes @gpt-5.4@.
expectedOpenAI :: Catalog
expectedOpenAI =
  Catalog
    { provider = "openai",
      baseUrl = "https://api.openai.com",
      api = "openai-chat-completions",
      models =
        [ CatalogModel
            { modelId = "gpt-5-nano",
              name = "GPT-5 Nano",
              reasoning = True,
              input = [InputText, InputImage],
              outputKind = Baikai.Model.GenerativeOutput,
              cost = CatalogCost 0.05 0.4 0 0,
              fastModeCost = Nothing,
              pricingPolicy = Nothing,
              contextWindow = 400000,
              maxOutputTokens = 128000,
              apiOverride = Nothing,
              compat = Just (CatalogOpenAICompat (defaultOpenAICompletionsCompat & #supportedReasoningEfforts .~ Just [ThinkingMinimal, ThinkingLow, ThinkingMedium, ThinkingHigh]))
            },
          CatalogModel
            { modelId = "gpt-5.4",
              name = "GPT-5.4",
              reasoning = True,
              input = [InputText, InputImage],
              outputKind = Baikai.Model.GenerativeOutput,
              cost = CatalogCost 2.5 15 0.25 0,
              fastModeCost = Nothing,
              pricingPolicy = Just (Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 5 22.5 0.5 0) Nothing] Nothing),
              contextWindow = 1050000,
              maxOutputTokens = 128000,
              apiOverride = Nothing,
              compat = Nothing
            }
        ]
    }

-- | Expected Anthropic catalog after normalization. The one fixture
-- model carries the generation facts curated in 'anthropicInclude':
-- the budget thinking shape, sampling parameters accepted.
expectedAnthropic :: Catalog
expectedAnthropic =
  Catalog
    { provider = "anthropic",
      baseUrl = "https://api.anthropic.com",
      api = "anthropic-messages",
      models =
        [ CatalogModel
            { modelId = "claude-opus-4-5",
              name = "Claude Opus 4.5",
              reasoning = True,
              input = [InputText, InputImage],
              outputKind = Baikai.Model.GenerativeOutput,
              cost = CatalogCost 5 25 1.5 6.25,
              fastModeCost = Nothing,
              pricingPolicy = Just (Model.PricingPolicy [] (Just 10)),
              contextWindow = 200000,
              maxOutputTokens = 64000,
              apiOverride = Nothing,
              compat =
                Just
                  ( CatalogAnthropicCompat
                      ( AnthropicGenerationFacts
                          { thinkingStyle = AnthropicThinkingBudget,
                            supportsSamplingParameters = True,
                            supportsForcedToolChoice = True,
                            supportsThinkingDisabled = True,
                            assistantPrefillPolicy = AnthropicPrefillRequiresThinkingOff,
                            fastModeCost = Nothing,
                            supportsAsyncTools = False
                          }
                      )
                  )
            }
        ]
    }

tests :: TestTree
tests =
  testGroup
    "Baikai.FetchModels"
    [ testCase "curated native cache facts survive fetch rendering and generator parsing" $ do
        upstream <- loadUpstream
        let sample = head (Map.elems (Map.findWithDefault Map.empty "openai" upstream))
        forM_ [("gpt-6-luna", C.NativeCacheModern True True), ("gpt-5.6", C.NativeCacheModern False True), ("gpt-4.1", C.NativeCacheLegacy True True), ("gpt-5.5", C.NativeCacheLegacy False True)] $ \(mid, expected) -> do
          let cat = normalizeProvider openaiSpec (Map.singleton mid (sample & #modelId .~ mid & #toolCall .~ True))
          parsed <- either assertFailure pure (Aeson.eitherDecode (BSL.fromStrict (renderCatalog cat)))
          let entries = Gen.flattenEntries parsed
          case map (\(_, e) -> e.compat) entries of
            [Gen.CatalogCompatOpenAI c] -> c ^. #nativeCachePolicy @?= Just expected
            [Gen.CatalogCompatResponses c] -> c ^. #nativeCachePolicy @?= Just expected
            _ -> assertFailure "missing native compat"
          assertBool "generator renders policy" (Text.pack (show expected) `Text.isInfixOf` Gen.renderModule entries),
      testCase "per-model API and Responses compat survive normalization and rendering" $ do
        upstream <- loadUpstream
        let spec =
              openaiSpec
                & #apiFor
                .~ (\mid -> if mid == "gpt-5.4" then Just "openai-responses" else Nothing)
                & #compatFor
                .~ (\mid -> if mid == "gpt-5.4" then Just (CatalogResponsesCompat defaultOpenAIResponsesCompat) else Nothing)
            refreshed = catalogFor upstream spec
            raw = renderCatalog refreshed
        map (^. #apiOverride) (refreshed ^. #models) @?= [Nothing, Just "openai-responses"]
        case Aeson.eitherDecode (BSL.fromStrict raw) of
          Left err -> assertFailure err
          Right catalog -> do
            let generated = Gen.renderModule (Gen.flattenEntries catalog)
            assertBool "generator reads the rendered override" ("api = OpenAIResponses" `Text.isInfixOf` generated)
            assertBool "generator keeps the inherited default" ("api = OpenAIChatCompletions" `Text.isInfixOf` generated)

        case Aeson.eitherDecode (BSL.fromStrict raw) of
          Right (Aeson.Object root) -> case KeyMap.lookup "models" root of
            Just (Aeson.Array entries) -> case V.toList entries of
              [Aeson.Object legacy, Aeson.Object native] -> do
                KeyMap.lookup "api" legacy @?= Nothing
                KeyMap.lookup "api" native @?= Just (Aeson.String "openai-responses")
                case KeyMap.lookup "compat" native of
                  Just (Aeson.Object facts) -> KeyMap.lookup "kind" facts @?= Just (Aeson.String "openai-responses")
                  _ -> assertFailure "missing Responses compat"
              _ -> assertFailure "wrong entries"
            _ -> assertFailure "missing models"
          _ -> assertFailure "invalid rendered catalog",
      testCase "refresh and generation preserve which OpenAI models accept none" $ do
        upstream <- loadUpstream
        let sample = (upstream Map.! "openai") Map.! "gpt-5.4"
        forM_ [("gpt-5", "ThinkingMinimal"), ("o3", "ThinkingLow"), ("gpt-6-sol", "ThinkingNone"), ("gpt-6-luna", "ThinkingNone"), ("gpt-6-astra", "ThinkingLow"), ("gpt-6.1-sol", "ThinkingLow")] $ \(mid, lowest) -> do
          let refreshed = normalizeProvider openaiSpec (Map.singleton mid (sample & #modelId .~ mid))
          case Aeson.eitherDecode (BSL.fromStrict (renderCatalog refreshed)) of
            Left err -> assertFailure err
            Right catalog -> assertBool (Text.unpack mid <> " preserves its lowest effort") (("supportedReasoningEfforts = Just [" <> lowest <> ",") `Text.isInfixOf` Gen.renderModule (Gen.flattenEntries catalog)),
      testCase "refresh preserves Astra endpoint restrictions despite upstream tool support" $ do
        upstream <- loadUpstream
        let sample = (upstream Map.! "openai") Map.! "gpt-5.4"
            astra = sample & #modelId .~ "gpt-6-astra"
            refreshed = normalizeProvider openaiSpec (Map.singleton "gpt-6-astra" astra)
            expected = Map.lookup "gpt-6-astra" openaiInclude >>= id
        map (^. #apiOverride) (refreshed ^. #models) @?= [Just "openai-responses"]
        map (^. #compat) (refreshed ^. #models) @?= [expected]
        assertBool "explicit compat survives rendering" ("openai-responses" `Text.isInfixOf` decodeUtf8 (renderCatalog refreshed)),
      testCase "Astra 6.3 refresh preserves Responses persistence and fixed efforts" $ do
        upstream <- loadUpstream
        let mid = "gpt-6.3-astra"
            sample = (upstream Map.! "openai") Map.! "gpt-5.4"
            astra = sample & #modelId .~ mid
            refreshed = applyOverrides overrides (normalizeProvider openaiSpec (Map.singleton mid astra))
        case Aeson.eitherDecode (BSL.fromStrict (renderCatalog refreshed)) of
          Left err -> assertFailure err
          Right catalog -> do
            let generated = Gen.renderModule (Gen.flattenEntries catalog)
            mapM_
              (\expected -> assertBool (Text.unpack expected) (expected `Text.isInfixOf` generated))
              ["openai_gpt_6_3_astra", "api = OpenAIResponses", "supportsPersistentReasoning = True", "Just [ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax]"],
      testCase "fast rates and capability survive fetch and generator on curated models" $ do
        upstream <- loadUpstream
        let sample = (upstream Map.! "openai") Map.! "gpt-5.4"
        forM_ (Map.keys anthropicInclude) $ \mid -> do
          let refreshed = normalizeProvider anthropicSpec (Map.singleton mid (sample & #modelId .~ mid))
              expected
                | mid == "claude-opus-5-5" = Just (CatalogCost 8 40 0.4 10)
                | mid == "claude-fable-5-2" = Just (CatalogCost 16 80 0.4 20)
                | mid == "claude-opus-5" = Just (CatalogCost 10 50 1 12.5)
                | otherwise = Nothing
          map (^. #fastModeCost) (refreshed ^. #models) @?= [expected]
          case Aeson.eitherDecode (BSL.fromStrict (renderCatalog refreshed)) of
            Left err -> assertFailure err
            Right catalog -> Gen.checkAnthropicCompat (Gen.flattenEntries catalog) @?= Right (),
      testCase "curated pricing survives fetch rendering and generator parsing" $ do
        upstream <- loadUpstream
        let sample = (upstream Map.! "openai") Map.! "gpt-5.4"
        forM_
          [ (openaiSpec, "gpt-6.3-astra", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 16 60 0.8 20) (Just 40)] (Just 20)),
            (openaiSpec, "gpt-6-astra", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 20 75 2 25) Nothing] Nothing),
            (openaiSpec, "gpt-5.5", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 10 45 1 0) Nothing] Nothing),
            (openaiSpec, "gpt-5.4", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 5 22.5 0.5 0) Nothing] Nothing),
            (openaiSpec, "gpt-5.6-sol", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 10 45 1 12.5) Nothing] Nothing),
            (openaiSpec, "gpt-5.6", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 10 45 1 12.5) Nothing] Nothing),
            (openaiSpec, "gpt-6-sol", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 4 15 0.4 5) Nothing] Nothing),
            (openaiSpec, "gpt-6-luna", Model.PricingPolicy [Model.InputPriceTier 272000 (Model.ModelCost 0.2 0.75 0.02 0.25) (Just 0.5)] (Just 0.25)),
            (anthropicSpec, "claude-fable-5-1", Model.PricingPolicy [] (Just 20)),
            (anthropicSpec, "claude-fable-5-2", Model.PricingPolicy [] (Just 16)),
            (anthropicSpec, "claude-opus-5-5", Model.PricingPolicy [] (Just 8)),
            (anthropicSpec, "claude-opus-5-6", Model.PricingPolicy [] (Just 8)),
            (anthropicSpec, "claude-sonnet-5-6", Model.PricingPolicy [] (Just 4))
          ]
          $ \(spec, mid, policy) -> do
            let refreshed = normalizeProvider spec (Map.singleton mid (sample & #modelId .~ mid))
            map (^. #pricingPolicy) (refreshed ^. #models) @?= [Just policy]
            case Aeson.eitherDecode (BSL.fromStrict (renderCatalog refreshed)) of
              Left err -> assertFailure err
              Right catalog -> map (Gen.pricingPolicy . snd) (Gen.flattenEntries catalog) @?= [Just policy],
      testCase "OpenAI normalization filters, curates, and maps fields" $ do
        upstream <- loadUpstream
        catalogFor upstream openaiSpec @?= expectedOpenAI,
      testCase "tool_call: false model is excluded" $ do
        upstream <- loadUpstream
        let ids = map (^. #modelId) (catalogFor upstream openaiSpec ^. #models)
        assertBool "gpt-legacy-nontool must be filtered" ("gpt-legacy-nontool" `notElem` ids),
      testCase "Responses-API-only id is excluded by curation" $ do
        upstream <- loadUpstream
        let ids = map (^. #modelId) (catalogFor upstream openaiSpec ^. #models)
        assertBool "gpt-5-pro must be excluded" ("gpt-5-pro" `notElem` ids),
      testCase "pdf modality is dropped" $ do
        upstream <- loadUpstream
        let rendered = renderText (catalogFor upstream openaiSpec)
        assertBool
          "input renders as [\"text\", \"image\"] with no pdf"
          ("\"input\": [\"text\", \"image\"]" `Text.isInfixOf` rendered)
        assertBool "no pdf in rendered output" (not ("pdf" `Text.isInfixOf` rendered)),
      testCase "missing cache costs default to 0.0 in rendered output" $ do
        upstream <- loadUpstream
        let rendered = renderText (catalogFor upstream openaiSpec)
        assertBool
          "cacheRead 0.0 present (gpt-5-nano default)"
          ("\"cacheRead\": 0.0" `Text.isInfixOf` rendered)
        assertBool
          "cacheWrite 0.0 present"
          ("\"cacheWrite\": 0.0" `Text.isInfixOf` rendered),
      testCase "whole-number costs render with a trailing .0" $ do
        upstream <- loadUpstream
        let rendered = renderText (catalogFor upstream openaiSpec)
        assertBool
          "output 15 renders as 15.0"
          ("\"output\": 15.0" `Text.isInfixOf` rendered),
      testCase "renderCatalog escapes control characters as valid JSON strings" $ do
        let modelIdWithControls = "model-\n-tab\t-quote\"-slash\\"
            nameWithControls = "Name with \r carriage return"
            catalog =
              Catalog
                { provider = "openai",
                  baseUrl = "https://api.openai.com",
                  api = "openai-chat-completions",
                  models =
                    [ CatalogModel
                        { modelId = modelIdWithControls,
                          name = nameWithControls,
                          reasoning = False,
                          input = [InputText],
                          outputKind = Baikai.Model.GenerativeOutput,
                          cost = CatalogCost 0 0 0 0,
                          fastModeCost = Nothing,
                          pricingPolicy = Nothing,
                          contextWindow = 1,
                          maxOutputTokens = 1,
                          apiOverride = Nothing,
                          compat = Nothing
                        }
                    ]
                }
            rendered = renderText catalog
            raw = BSL.fromStrict (renderCatalog catalog)
            decoded = Aeson.eitherDecode raw :: Either String Aeson.Value
        case decoded of
          Left err -> assertFailure ("decode failed: " <> err)
          Right (Aeson.Object root) ->
            case KeyMap.lookup "models" root of
              Just (Aeson.Array models)
                | Just (Aeson.Object model) <- models V.!? 0 -> do
                    KeyMap.lookup "id" model @?= Just (Aeson.String modelIdWithControls)
                    KeyMap.lookup "name" model @?= Just (Aeson.String nameWithControls)
              _ -> assertFailure "decoded catalog did not contain a model object"
          Right other -> assertFailure ("decoded catalog was not an object: " <> show other)
        assertBool "newline escaped" ("\\n" `Text.isInfixOf` rendered)
        assertBool "tab escaped" ("\\t" `Text.isInfixOf` rendered),
      testCase "Anthropic curation keeps exactly the one fixture model" $ do
        upstream <- loadUpstream
        let ids = map (^. #modelId) (catalogFor upstream anthropicSpec ^. #models)
        ids @?= ["claude-opus-4-5"],
      testCase "Anthropic normalization carries the curated generation facts" $ do
        upstream <- loadUpstream
        catalogFor upstream anthropicSpec @?= expectedAnthropic,
      testCase "the generation facts render as a per-model compat block" $ do
        upstream <- loadUpstream
        let rendered = renderText (catalogFor upstream anthropicSpec)
        assertBool
          "compat block rendered"
          ( Text.unlines
              [ "      \"compat\": {",
                "        \"kind\": \"anthropic-messages\",",
                "        \"thinkingStyle\": \"budget\",",
                "        \"supportsSamplingParameters\": true,",
                "        \"supportsFastMode\": false,",
                "        \"supportsForcedToolChoice\": true,",
                "        \"supportsThinkingDisabled\": true,",
                "        \"supportsAsyncTools\": false,",
                "        \"assistantPrefillPolicy\": \"requires-thinking-off\"",
                "      },"
              ]
              `Text.isInfixOf` rendered
          ),
      testCase "an unconstrained OpenAI model renders no compat block" $ do
        upstream <- loadUpstream
        let catalog = catalogFor upstream openaiSpec
            rendered = renderText (catalog & #models .~ filter ((== "gpt-5.4") . (^. #modelId)) (catalog ^. #models))
        assertBool
          "no per-model compat block (the file-level \"compat\": \"auto\" stays)"
          (not ("\"compat\": {" `Text.isInfixOf` rendered)),
      testCase "\" (latest)\" suffix is stripped from display names" $ do
        upstream <- loadUpstream
        let cat = catalogFor upstream anthropicSpec
        map (^. #name) (cat ^. #models) @?= ["Claude Opus 4.5"],
      testCase "override corrects a deliberately-wrong upstream cache price" $ do
        upstream <- loadUpstream
        -- Fixture upstream reports cache_read 1.5 for claude-opus-4-5
        -- (the 3x wart); normalization alone preserves it, the override
        -- pins it to the published 0.5.
        let normalized = catalogFor upstream anthropicSpec
            corrected = applyOverrides overrides normalized
        opusCacheRead normalized @?= Just 1.5
        opusCacheRead corrected @?= Just 0.5
    ]

-- | The @claude-opus-4-5@ cacheRead cost in an Anthropic catalog.
opusCacheRead :: Catalog -> Maybe Scientific
opusCacheRead cat =
  listToMaybe
    [ m ^. #cost . #cacheReadCost
    | m <- cat ^. #models,
      m ^. #modelId == "claude-opus-4-5"
    ]

renderText :: Catalog -> Text
renderText = decodeUtf8 . renderCatalog
