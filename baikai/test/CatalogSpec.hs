{-# LANGUAGE OverloadedRecordDot #-}

-- | Regression test that locks down the contract between the JSON
-- catalog files under @baikai\/data\/models\/@ and the auto-generated
-- @baikai\/src\/Baikai\/Models\/Generated.hs@ module.
--
-- The test invokes the @baikai-gen-models@ executable (made available
-- on @PATH@ by the @build-tool-depends@ entry in @baikai.cabal@) with
-- @--out@ pointing at a fresh temp file, then asserts the regenerated
-- output is byte-identical to the committed module. If the test fails
-- the remediation is always:
--
-- @
-- cabal run baikai-gen-models
-- git add baikai\/src\/Baikai\/Models\/Generated.hs
-- @
--
-- A failure means either someone edited @Baikai.Models.Generated@ by
-- hand (the file says \"do not edit\" at the top) or a @data\/models@
-- JSON file changed without a paired regeneration.
module CatalogSpec (tests) where

import Baikai.Api (Api (AnthropicMessages, OpenAIResponses))
import Baikai.Compat
  ( AnthropicAssistantPrefillPolicy (..),
    AnthropicMessagesCompat,
    AnthropicThinkingStyle (..),
    OpenAIResponsesCompat (supportedReasoningEfforts, supportsLongCacheRetention, supportsPersistentReasoning, supportsPromptCacheOptions, supportsSamplingParameters),
    assistantPrefillPolicy,
    supportsAsyncTools,
    supportsFastMode,
    supportsForcedToolChoice,
    supportsSamplingParameters,
    supportsThinkingDisabled,
    thinkingStyle,
  )
import Baikai.Compat qualified as C
import Baikai.Model
  ( Compat (CompatAnthropicMessages, CompatOpenAIResponses),
    Model,
    api,
    compat,
    modelId,
  )
import Baikai.Model qualified as M
import Baikai.Models.Generated (allModels, openai_gpt_6_3_astra)
import Baikai.ThinkingLevel (ThinkingLevel (..))
import Data.ByteString qualified as BS
import Data.List (sort)
import Data.Text (Text)
import System.IO.Temp (withSystemTempDirectory)
import System.Process (callProcess)
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertEqual, assertFailure, testCase, (@?=))

tests :: TestTree
tests =
  testGroup
    "Baikai.Models.Generated"
    [ testCase "native cache facts enable verified Luna Long and keep Chat gated" $ do
        let findModel mid = case filter ((== mid) . modelId) allModels of [m] -> pure m; _ -> assertFailure "missing model"
        luna <- findModel "gpt-6-luna"
        chat <- findModel "gpt-5.6"
        both <- findModel "gpt-4.1"
        longOnly <- findModel "gpt-5.5"
        (M.openaiResponsesCompatFor luna).nativeCachePolicy @?= Just (C.NativeCacheModern True True)
        (M.openaiCompletionsCompatFor chat).nativeCachePolicy @?= Just (C.NativeCacheModern False True)
        (M.openaiCompletionsCompatFor both).nativeCachePolicy @?= Just (C.NativeCacheLegacy True True)
        (M.openaiCompletionsCompatFor longOnly).nativeCachePolicy @?= Just (C.NativeCacheLegacy False True),
      testCase "Astra selects Responses with explicit endpoint facts" $ do
        [api m | m <- allModels, modelId m == "gpt-6-astra"] @?= [OpenAIResponses]
        case [compat m | m <- allModels, modelId m == "gpt-6-astra"] of
          [CompatOpenAIResponses c] -> do
            c.supportsPromptCacheOptions @?= True
            c.supportsLongCacheRetention @?= False
            c.supportsSamplingParameters @?= False
            c.supportedReasoningEfforts @?= Just [ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax]
          _ -> assertFailure "Astra needs explicit OpenAI endpoint facts",
      testCase "Astra 6.3 ships exactly one native Responses binding and the persistent capability" $ do
        let m = openai_gpt_6_3_astra
            facts = M.openaiResponsesCompatFor m
        filter ((== "gpt-6.3-astra") . modelId) allModels @?= [m]
        api m @?= OpenAIResponses
        M.reasoning m @?= True
        M.contextWindow m @?= 1050000
        M.maxOutputTokens m @?= 128000
        facts.supportsPersistentReasoning @?= True
        facts.supportedReasoningEfforts @?= Just [ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax]
        [modelId old | old <- allModels, (M.openaiResponsesCompatFor old).supportsPersistentReasoning] @?= ["gpt-6.3-astra"],
      testCase "Sol, Luna, and Terra select Responses with explicit endpoint facts" $
        mapM_
          ( \mid -> do
              [api m | m <- allModels, modelId m == mid] @?= [OpenAIResponses]
              case [compat m | m <- allModels, modelId m == mid] of
                [CompatOpenAIResponses c] -> do
                  c.supportsPromptCacheOptions @?= True
                  c.supportsLongCacheRetention @?= (mid `elem` ["gpt-6-luna", "gpt-6.1-terra"])
                  c.supportsSamplingParameters @?= False
                  c.supportedReasoningEfforts @?= Just ([ThinkingNone | mid /= "gpt-6.1-sol"] <> [ThinkingLow, ThinkingMedium, ThinkingHigh, ThinkingXHigh, ThinkingMax])
                _ -> assertFailure "model needs explicit OpenAI Responses facts"
          )
          ["gpt-6-sol", "gpt-6-luna", "gpt-6.1-sol", "gpt-6.1-terra"],
      testCase "regenerating from data/models produces no diff" $
        withSystemTempDirectory "baikai-catalog-spec" $ \tmpDir -> do
          let regenPath = tmpDir <> "/Generated.hs"
              committedPath = "src/Baikai/Models/Generated.hs"
          callProcess "baikai-gen-models" ["--out", regenPath]
          committed <- BS.readFile committedPath
          regenerated <- BS.readFile regenPath
          assertEqual
            "Generated.hs is out of sync with data/models/*.json.\n\
            \Run `cabal run baikai-gen-models` and commit the result."
            committed
            regenerated,
      -- Which extended-thinking wire shape a generation accepts, and
      -- whether it accepts sampling parameters, cannot be recovered
      -- from the model id or the base URL. Every Anthropic catalog
      -- entry must therefore carry an explicit compat record stating
      -- both, and this table is where the shipped values are pinned:
      -- a catalog refresh that changes one has to change this row too.
      testCase "every Anthropic catalog entry carries an explicit thinking style and sampling flag" $ do
        assertEqual
          "the pinned table must cover exactly the catalog's Anthropic ids"
          (sort (map fst expectedAnthropicFacts))
          (sort (map modelId anthropicCatalogModels))
        mapM_ assertFacts anthropicCatalogModels
    ]

-- | Every Anthropic model in the generated catalog.
anthropicCatalogModels :: [Model]
anthropicCatalogModels = [m | m <- allModels, api m == AnthropicMessages]

-- | The shipped thinking style, sampling, forced-choice, fast-mode,
-- disabled-thinking, prefill and async-tool support of each Anthropic catalog id, written out by
-- hand from @baikai\/data\/models\/anthropic.json@.
expectedAnthropicFacts :: [(Text, (AnthropicThinkingStyle, Bool, Bool, Bool, Bool, Maybe AnthropicAssistantPrefillPolicy, Bool))]
expectedAnthropicFacts =
  [ ("claude-fable-5", (AnthropicThinkingAdaptive, False, True, False, False, Just AnthropicPrefillUnsupported, True)),
    ("claude-fable-5-1", (AnthropicThinkingAdaptive, False, False, False, False, Just AnthropicPrefillUnsupported, True)),
    ("claude-fable-5-2", (AnthropicThinkingAdaptive, False, False, True, False, Just AnthropicPrefillUnsupported, True)),
    ("claude-haiku-4-5", (AnthropicThinkingBudget, True, True, False, True, Just AnthropicPrefillRequiresThinkingOff, False)),
    ("claude-haiku-5-5", (AnthropicThinkingAdaptive, False, True, False, True, Just AnthropicPrefillUnsupported, True)),
    ("claude-opus-4-5", (AnthropicThinkingBudget, True, True, False, True, Just AnthropicPrefillRequiresThinkingOff, False)),
    ("claude-opus-4-6", (AnthropicThinkingAdaptive, True, True, False, True, Just AnthropicPrefillUnsupported, False)),
    ("claude-opus-4-7", (AnthropicThinkingAdaptive, False, True, False, True, Just AnthropicPrefillUnsupported, False)),
    ("claude-opus-4-8", (AnthropicThinkingAdaptive, False, True, False, True, Just AnthropicPrefillUnsupported, True)),
    ("claude-opus-5", (AnthropicThinkingAdaptive, False, True, True, True, Just AnthropicPrefillUnsupported, True)),
    ("claude-opus-5-5", (AnthropicThinkingAdaptive, False, False, True, False, Just AnthropicPrefillUnsupported, True)),
    ("claude-opus-5-6", (AnthropicThinkingAdaptive, False, False, False, False, Just AnthropicPrefillUnsupported, True)),
    ("claude-sonnet-4-6", (AnthropicThinkingAdaptive, True, True, False, True, Just AnthropicPrefillUnsupported, False)),
    ("claude-sonnet-5", (AnthropicThinkingAdaptive, False, True, False, True, Just AnthropicPrefillUnsupported, True)),
    ("claude-sonnet-5-5", (AnthropicThinkingAdaptive, False, False, False, False, Just AnthropicPrefillUnsupported, True)),
    ("claude-sonnet-5-6", (AnthropicThinkingAdaptive, False, False, False, False, Just AnthropicPrefillUnsupported, True))
  ]

assertFacts :: Model -> IO ()
assertFacts m = case compat m of
  CompatAnthropicMessages c -> case lookup (modelId m) expectedAnthropicFacts of
    Just expected -> facts c @?= expected
    Nothing ->
      assertFailure
        ("no pinned facts for Anthropic catalog model " <> show (modelId m))
  other ->
    assertFailure
      ( "Anthropic catalog model "
          <> show (modelId m)
          <> " must carry an explicit CompatAnthropicMessages record, not "
          <> show other
      )
  where
    facts :: AnthropicMessagesCompat -> (AnthropicThinkingStyle, Bool, Bool, Bool, Bool, Maybe AnthropicAssistantPrefillPolicy, Bool)
    facts c = (thinkingStyle c, c.supportsSamplingParameters, c.supportsForcedToolChoice, c.supportsFastMode, c.supportsThinkingDisabled, c.assistantPrefillPolicy, c.supportsAsyncTools)
