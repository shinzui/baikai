-- | Live acceptance for Anthropic's @schema_enforcement_failed@ stop reason
-- (plan 109). Anthropic documents the recursive schema below as one that
-- always produces it. The case passes only when the provider's own stream
-- carried that stop reason and baikai returned the matching error.
--
-- The printed summary never contains output text, thinking or credentials.
module SchemaFailureSmoke (runSchemaFailureCase) where

import Baikai
import Baikai.Error qualified as Err
import Baikai.Evidence qualified as Ev
import Baikai.Models.Generated qualified as Models
import Baikai.Provider.Claude.Api (claudeMessagesProvider)
import Baikai.Provider.Claude.Internal.Stream (claudeMessagesStreamWith, liveSseDriver)
import Claude.Messages qualified as Messages
import Claude.Streaming qualified as Messages
import Control.Lens ((&), (.~), (^.))
import Control.Monad (when)
import Data.Aeson ((.=))
import Data.Aeson qualified as Aeson
import Data.ByteString.Lazy.Char8 qualified as LBS
import Data.Generics.Labels ()
import Data.IORef
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import SmokeOptions (keyPresent, keysFor)
import System.Environment (lookupEnv)
import System.Exit (exitFailure)
import System.IO (hPutStrLn, stderr)

-- | Exits non-zero on failure, and on a missing key when keys are required.
runSchemaFailureCase :: Bool -> String -> IO ()
runSchemaFailureCase required name = do
  let keys = keysFor "anthropic"
  present <- any keyPresent <$> traverse lookupEnv keys
  if not present
    then do
      hPutStrLn stderr "[baikai-smoke] no Anthropic key; skipping schema failure case."
      when required exitFailure
    else do
      (ok, summary) <- runCase name keys
      LBS.putStrLn (Aeson.encode summary)
      if ok then pure () else exitFailure

runCase :: String -> [String] -> IO (Bool, Aeson.Value)
runCase name keys = do
  workspace <- lookupEnv "ANTHROPIC_WORKSPACE_ID"
  providerReason <- newIORef (Nothing :: Maybe Text)
  let observing call meta emit =
        liveSseDriver call meta $ \event -> do
          case event of
            Right (Messages.MessageDelta delta _)
              | Just (Messages.UnknownStopReason reason) <- delta ^. #stopReason -> writeIORef providerReason (Just reason)
            _ -> pure ()
          emit event
      produce = claudeMessagesStreamWith observing
      model = Models.anthropic_claude_sonnet_5_6
      recursiveSchema =
        Aeson.object
          [ "type" .= ("object" :: Text),
            "properties" .= Aeson.object ["next" .= Aeson.object ["$ref" .= ("#" :: Text)]],
            "required" .= (["next"] :: [Text]),
            "additionalProperties" .= False
          ]
      opts =
        emptyOptions
          & #maxTokens .~ Just 1024
          & #thinking .~ Just ThinkingLow
          & #timeoutMs .~ Just 120000
          & #responseFormat .~ Just (JsonSchema (jsonSchemaFormat "endless" recursiveSchema))
          & #apiKey .~ Just (ApiKeyEnvChain keys)
          & #headers .~ maybe Map.empty (\w -> if null w then Map.empty else Map.singleton "anthropic-workspace-id" (Text.pack w)) workspace
          & #evidence .~ Just (Ev.evidenceRequest "schema-failure-smoke")
  registry <- newProviderRegistryFrom [claudeMessagesProvider & #stream .~ produce & #complete .~ streamingComplete produce]
  resp <- completeRequestWith registry model (contextOf [user "Return the JSON."]) opts
  reason <- readIORef providerReason
  let err = responseError resp
      observedModel = case Ev.observedModel <$> resp ^. #evidence of
        Just (Ev.Observed t) -> Just t
        _ -> Nothing
      failure
        | reason /= Just "schema_enforcement_failed" = Just "provider_stop_reason_missing"
        | fmap Err.category err /= Just DecodeFailure = Just "wrong_error_category"
        | resp ^. #message . #stopReason /= ErrorReason = Just "wrong_stop_reason"
        | maybe True (not . Text.isInfixOf "schema_enforcement_failed" . (^. #message)) err = Just "stop_reason_not_named"
        | resp ^. #message . #usage . #cost . #usd <= 0 = Just "cost_missing"
        | observedModel /= Just (model ^. #modelId) = Just "observed_model_mismatch"
        | otherwise = Nothing
      status = maybe "passed" (const "failed") failure :: Text
  hPutStrLn stderr ("[baikai-smoke] " <> name <> ": " <> Text.unpack status <> maybe "" (\f -> " (" <> Text.unpack f <> ")") failure)
  pure
    ( failure == Nothing,
      Aeson.object
        [ "schema" .= ("baikai.schema-failure-smoke/1" :: Text),
          "case" .= name,
          "status" .= status,
          "detail" .= maybe ("ok" :: Text) id failure,
          "requested_model" .= (model ^. #modelId),
          "observed_model" .= observedModel,
          "endpoint" .= (resp ^. #evidence & fmap (^. #endpoint . #endpoint)),
          "provider_stop_reason" .= reason,
          "stop_reason" .= show (resp ^. #message . #stopReason),
          "error_category" .= fmap Err.category err,
          "retryable" .= fmap Err.isRetryable err,
          "output_tokens" .= (resp ^. #message . #usage . #outputTokens),
          "cost" .= (resp ^. #message . #usage . #cost),
          "options" .= Aeson.object ["max_tokens" .= (1024 :: Int), "thinking" .= renderThinkingLevel ThinkingLow, "timeout_ms" .= (120000 :: Int)]
        ]
    )
