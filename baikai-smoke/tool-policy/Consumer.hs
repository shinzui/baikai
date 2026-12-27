-- | Decisions over public Baikai values. Fake executables supply all vendor
-- output. The application never reads a protocol frame.
module Consumer (consumer) where

import Baikai
import Baikai.Provider.Claude.Cli qualified as Claude
import Baikai.Provider.OpenAI.Cli qualified as Codex
import Baikai.Trace (withTraceWith)
import Baikai.Trace.Sink (fileSink)
import Control.Lens ((&), (.~), (^.))
import Control.Monad (forM_, unless)
import Data.Aeson (encode)
import Data.ByteString.Char8 qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Generics.Labels ()
import Data.Maybe (isJust)
import Data.Text qualified as Text
import System.Directory (getPermissions, setOwnerExecutable, setPermissions)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)

ordinary :: Response -> Bool
ordinary r = case refusals (r ^. #toolReport) of
  Reported (_ : _) -> False
  Incomplete (_ : _) -> False
  _ -> responseError r == Nothing && not (Text.null (Text.strip (flattenAssistantText (r ^. #message . #content))))

migration :: Response -> Bool
migration r =
  ordinary r && case r ^. #toolReport of
    ToolReport (Reported []) ClaudeSuccess -> True
    ToolReport Unavailable CodexExecSuccess -> True
    ToolReport (Reported []) ReviewedTurnSuccess -> True
    _ -> False

expect :: String -> (Bool, Bool) -> Response -> IO ()
expect label expected r = unless ((ordinary r, migration r) == expected) (fail label)

consumer :: IO ()
consumer = withSystemTempDirectory "baikai-consumer" $ \dir -> do
  let exe = dir </> "fixture"
      settings = dir </> "settings file"
      hookFile = dir </> "hooks.json"
      trace = dir </> "trace.jsonl"
      opts = emptyOptions & #evidence .~ Just (evidenceRequest "consumer")
      ctx = contextOf [user "work"]
      claudeModel = emptyModel & #api .~ AnthropicMessagesCli & #modelId .~ "sonnet" & #provider .~ "anthropic"
      codexModel = emptyModel & #api .~ OpenAICompletionsCli & #modelId .~ "fixture" & #provider .~ "openai"
      fake body = do
        writeFile exe ("#!/bin/sh\nif [ \"$1\" = --version ]; then echo fixture; exit; fi\n" <> body)
        getPermissions exe >>= setPermissions exe . setOwnerExecutable True
      replay body code = fake ("cat <<'END'\n" <> body <> "\nEND\n" <> if code == (0 :: Int) then "exit 0\n" else "echo private-sentinel >&2\nexit 7\n")
      claude selected body code = do
        replay body code
        let cfg =
              Claude.defaultClaudeCliConfig
                & #executable .~ exe
                & #policyPermissions . #allowClaudeSettings .~ True
                & #policyInput .~ (if selected then Just (ClaudeSettingsFile settings) else Nothing)
        reg <- newProviderRegistryFrom [Claude.claudeCliProvider cfg]
        sink <- fileSink trace
        r <- withTraceWith reg sink claudeModel ctx opts
        unless (isJust (r ^. #evidence)) (fail "missing subprocess record")
        let metadata = encode (r ^. #toolReport, responseError r, r ^. #evidence)
        unless (not (BS.isInfixOf "private-sentinel" (LBS.toStrict metadata))) (fail "private diagnostics")
        pure r
      codex input = do
        let cfg = Codex.defaultCodexCliConfig & #executable .~ exe & #workingDir .~ Just dir & #policyInput .~ input
        reg <- newProviderRegistryFrom [Codex.codexCliProvider cfg]
        completeRequestWith reg codexModel ctx emptyOptions
      plain lines' code = replay (unlines lines') code >> codex Nothing
      reviewed frames = fake (server frames) >> codex (Just (CodexHooksFile hookFile))
      yes = (True, True)
      loose = (True, False)
      no = (False, False)
      terminal = "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"done\",\"session_id\":\"fixture\",\"usage\":{\"input_tokens\":3,\"output_tokens\":2},\"extra\":1"
      clean = terminal <> ",\"permission_denials\":[]}"
      denied = "{\"type\":\"assistant\",\"permission_denials\":[{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"target.txt\",\"content\":\"private-sentinel\"}}]}"
  writeFile settings "{\"private\":\"private-sentinel\"}"
  free <- claude False clean 0
  checked <- claude True clean 0
  forM_ [free, checked] $ \r -> do
    expect "Claude clean" yes r
    unless (r ^. #responseId == Just "fixture" && r ^. #message . #usage . #inputTokens == 3 && r ^. #message . #usage . #outputTokens == 2) (fail "Claude observations")
  forM_ [terminal <> "}", "{\"result\":\"done\"}", "[{\"result\":\"done\"}]", "[{\"type\":\"system\",\"subtype\":1}," <> clean <> "]", "[null," <> clean <> "]", "[{\"type\":\"error\"}," <> clean <> "]"] $ \body ->
    claude True body 0 >>= expect "Claude incomplete" loose
  forM_ [0, 7] $ \code -> do
    r <- claude True ("[" <> denied <> "," <> clean <> "]") code
    expect "Claude refusal" no r
    unless (refusals (r ^. #toolReport) == Reported [RefusedTool (Just "Write") (Just (FileTarget "target.txt"))]) (fail "Claude target")
  forM_ ["{\"result\":\" \"}", "{\"result\":\"private-sentinel\",\"is_error\":true}", "[ " <> clean <> ", {} ]", "private-sentinel", "{\"result\":\"done\",\"permission_denials\":1}"] $ \body ->
    claude True body 0 >>= expect "Claude invalid" no
  claude True clean 7 >>= expect "Claude exit" no
  bytes <- BS.readFile trace
  unless (all (\v -> not (BS.isInfixOf v bytes)) ["private-sentinel", "target.txt"]) (fail "private trace")
  putStrLn "Consumer Claude passed."
  let answer = "{\"type\":\"item.completed\",\"item\":{\"type\":\"agent_message\",\"id\":\"a\",\"text\":\"done\"}}"
      end = "{\"type\":\"turn.completed\",\"extra\":1}"
      decline = "{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"status\":\"declined\"}}"
      done = [answer, end]
  plain done 0 >>= expect "exec success" yes
  plain [answer] 0 >>= expect "exec no terminal" loose
  plain [answer, "{\"type\":\"turn.started\"}", end] 0 >>= expect "exec different turn" loose
  plain [end] 0 >>= expect "exec no answer" no
  plain done 7 >>= expect "exec exit" no
  forM_ ["{", "{}", "{\"type\":\"turn.failed\"}", "{\"type\":\"error\"}", "{\"type\":\"item.completed\"}", "{\"type\":\"item.completed\",\"item\":{\"type\":\"error\",\"id\":\"e\"}}", "{\"type\":\"item.completed\",\"item\":{\"type\":\"command_execution\",\"id\":\"b\",\"status\":\"failed\"}}"] $ \bad ->
    plain (bad : done) 0 >>= expect "exec incomplete" loose
  forM_ [decline, "{\"type\":\"permission_denied\"}"] $ \bad ->
    forM_ [0, 7] $ \code -> do
      r <- plain (bad : done) code
      expect "exec refusal" no r
      unless (case refusals (r ^. #toolReport) of Incomplete [_] -> True; _ -> False) (fail "exec lost refusal")
  putStrLn "Consumer plain Codex passed."
  writeFile hookFile "{\"hooks\":{\"PreToolUse\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"gate\"}]}]}}"
  reviewed [commandExit, completed] >>= expect "reviewed command exit 7" yes
  let malformed = "{\"method\":\"item/completed\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"item\":{\"type\":\"commandExecution\",\"status\":\"failed\"}}}"
  interrupted <- reviewed [started, blocked, malformed, completed]
  expect "reviewed missing item ID" no interrupted
  unless (interrupted ^. #toolReport == ToolReport (Incomplete [BlockedHook "t" "u" "r"]) Unconfirmed) (fail "malformed item lost prior block")
  reviewed [started, blocked, completed] >>= expect "reviewed block" no
  reviewed [started, completed] >>= expect "reviewed missing hook" no
  broken <- reviewed [started, blocked]
  expect "reviewed interrupted" no broken
  unless (broken ^. #toolReport == ToolReport (Incomplete [BlockedHook "t" "u" "r"]) Unconfirmed) (fail "reviewed lost block")
  putStrLn "Consumer reviewed Codex passed."

server :: [String] -> String
server frames =
  unlines $
    [ "read -r init",
      "echo '{\"id\":1,\"result\":{}}'",
      "read -r ready",
      "read -r start",
      "echo '{\"id\":2,\"result\":{\"thread\":{\"id\":\"t\"},\"approvalPolicy\":\"never\",\"sandbox\":{\"type\":\"workspaceWrite\"}}}'",
      "read -r inventory",
      "echo '{\"id\":3,\"result\":{\"data\":[{\"warnings\":[],\"errors\":[],\"hooks\":[{\"key\":\"gate\",\"currentHash\":\"digest\",\"source\":\"sessionFlags\",\"eventName\":\"preToolUse\",\"handlerType\":\"command\",\"trustStatus\":\"trusted\",\"enabled\":true,\"async\":false,\"command\":\"gate\",\"timeoutSec\":5}]}]}}'",
      "read -r turn",
      "echo '{\"id\":4,\"result\":{\"turn\":{\"id\":\"u\"}}}'",
      "cat <<'END'"
    ]
      <> frames
      <> ["END"]

started, blocked, commandExit, completed :: String
started = "{\"method\":\"hook/started\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"run\":{\"id\":\"r\",\"eventName\":\"preToolUse\"}}}"
blocked = "{\"method\":\"hook/completed\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"run\":{\"id\":\"r\",\"eventName\":\"preToolUse\",\"status\":\"blocked\"}}}"
commandExit = "{\"method\":\"item/completed\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"item\":{\"type\":\"commandExecution\",\"id\":\"c\",\"status\":\"failed\",\"exitCode\":7}}}"
completed = "{\"method\":\"turn/completed\",\"params\":{\"threadId\":\"t\",\"turn\":{\"id\":\"u\",\"status\":\"completed\",\"items\":[{\"type\":\"agentMessage\",\"id\":\"a\",\"text\":\"done\"}]}}}"
