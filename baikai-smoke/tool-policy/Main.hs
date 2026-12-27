-- | Offline public-API driver. Only the Python loopback fixture invokes batch mode.
module Main (main) where

import Baikai
import Baikai.Provider.OpenAI.Cli qualified as Codex
import Baikai.Provider.OpenAI.ReviewedHooks (answer, parseCodexHooks, reviewedThreadId)
import Consumer (consumer)
import Control.Lens ((&), (.~), (^.))
import Data.Aeson (Value, encode, object, (.=))
import Data.ByteString qualified as BS
import Data.ByteString.Lazy.Char8 qualified as LBS
import Data.Generics.Labels ()
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Text (Text)
import Streamly.Data.Stream qualified as Stream
import System.Environment (getArgs, lookupEnv)
import System.Timeout (timeout)

main :: IO ()
main =
  getArgs >>= \case
    ["consumer"] -> consumer
    ["batch", mode, dir, file] -> do
      cancel <- lookupEnv "BAIKAI_PROBE_CANCEL"
      let invoke = batch dir file mode
      case cancel of
        Nothing -> invoke >>= LBS.putStrLn . encode
        Just _ -> do
          result <- timeout 1500000 invoke
          LBS.putStrLn (encode (object ["cancelled" .= (result == Nothing)]))
    _ -> fail "expected consumer or batch stock|scoped DIR FILE"

batch :: FilePath -> FilePath -> String -> IO Value
batch dir file mode = case mode of
  route | route == "stock" || route == "stream" -> do
    let run streamed = do
          reg <- newProviderRegistryFrom [Codex.codexCliProvider (cfg & #policyInput .~ Just (CodexHooksFile file))]
          r <-
            if streamed
              then Stream.fold (reassembleResponse model) (streamRequestWith reg model ctx emptyOptions)
              else completeRequestWith reg model ctx emptyOptions
          pure (summary (r ^. #responseId) (responseError r == Nothing) (flattenAssistantText (r ^. #message . #content)) (r ^. #toolReport))
    direct <- run (route == "stream")
    streamed <- run True
    pure (object ["direct" .= direct, "stream" .= streamed])
  "scoped" -> do
    hooks <- BS.readFile file >>= either (fail . show) pure . parseCodexHooks
    entered <- newIORef False
    result <- Codex.withReviewedCodexCli cfg model [] hooks $ \session -> do
      writeIORef entered True
      (tools, turn) <- Codex.completeReviewedCodexCliDetailed session ctx emptyOptions
      pure (summary (Just (reviewedThreadId session)) (either (const False) (const True) turn) (either (const "") answer turn) tools)
    called <- readIORef entered
    pure (object ["entered" .= called, "scoped" .= either (const (summary Nothing False "" emptyToolReport)) id result])
  _ -> fail "unknown batch mode"
  where
    model = emptyModel & #api .~ OpenAICompletionsCli & #provider .~ "openai" & #modelId .~ "gpt-5.4"
    ctx = contextOf [user "Run the fixture."]
    cfg = Codex.defaultCodexCliConfig & #workingDir .~ Just dir
    summary :: Maybe Text -> Bool -> Text -> ToolReport -> Value
    summary thread ok body tools = object ["thread" .= thread, "ok" .= ok, "answer" .= body, "toolReport" .= tools]
