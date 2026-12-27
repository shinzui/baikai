-- | Tests that spawn the __built__ @baikai@ executable.
--
-- Every other case in this suite exercises the library in this test
-- binary's own process, under this test binary's own runtime system. A
-- test suite's @ghc-options@ are evidence about the suite and about
-- nothing else, so a suite compiled @-threaded@ can pass every runner
-- case while the installed executable, compiled without it, cannot keep
-- the same contract: in the non-threaded runtime a blocking operating
-- system call such as the @waitpid@ inside 'System.Process.waitForProcess'
-- stops every Haskell thread until it returns, so the timeout can never
-- fire and a child that fills a pipe deadlocks against its parent.
--
-- The cases here therefore run the real binary, as a user who typed
-- @cabal install baikai-agent@ would.
module BinaryTests (binaryTests) where

import Baikai.ToolPolicy
import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar (MVar, newEmptyMVar, newMVar, putMVar, takeMVar)
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KM
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Char8 qualified as BS8
import Data.ByteString.Lazy qualified as LBS
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding qualified as Text
import Data.Time.Clock (diffUTCTime, getCurrentTime)
import System.Directory
  ( createDirectoryIfMissing,
    doesFileExist,
    findExecutable,
    getPermissions,
    setOwnerExecutable,
    setPermissions,
  )
import System.Environment (lookupEnv)
import System.Exit (ExitCode (..))
import System.FilePath ((</>))
import System.IO (Handle)
import System.IO.Temp (withSystemTempDirectory)
import System.Process qualified as P
import System.Timeout qualified as Timeout
import Test.Tasty (TestTree, testGroup)
import Test.Tasty.HUnit (assertBool, assertFailure, testCase, (@?=))

binaryTests :: TestTree
binaryTests =
  testGroup
    "the built baikai binary"
    [ reportsTheThreadedRuntimeTest,
      timesOutAHungAgentTest,
      policyFileTest,
      reviewedFailureTest,
      persistentCodexTest,
      writesUtf8UnderCLocaleTest
    ]

-- --------------------------------------------------------------------
-- Locating and running the executable
-- --------------------------------------------------------------------

-- | The built executable.
--
-- Under @cabal test@ the @build-tool-depends: baikai-agent:baikai@ entry
-- on this suite makes cabal build the executable first and put its
-- directory on the @PATH@ of the process that runs this binary, so a
-- plain 'findExecutable' finds the freshly built one.
-- @BAIKAI_AGENT_TEST_EXECUTABLE@ overrides that for a test binary run by
-- hand, for example
-- @BAIKAI_AGENT_TEST_EXECUTABLE=$(cabal list-bin baikai-agent:exe:baikai)@.
--
-- Absence is a hard failure rather than a skip: a silent skip here would
-- turn the one case that proves what the binary ships with into no case
-- at all.
builtBaikai :: IO FilePath
builtBaikai = do
  override <- lookupEnv "BAIKAI_AGENT_TEST_EXECUTABLE"
  found <- maybe (findExecutable "baikai") (pure . Just) override
  maybe
    ( assertFailure
        "no baikai executable found: run this suite through `cabal test`, \
        \or set BAIKAI_AGENT_TEST_EXECUTABLE to the built binary"
    )
    pure
    found

-- | Run the executable and collect everything it wrote.
--
-- The environment is explicit: @PATH@ from this process (the child needs
-- @sh@, and under @cabal test@ that @PATH@ is also how the stub scripts
-- find their own tools), and @HOME@ and @XDG_CONFIG_HOME@ pointing at
-- the temporary directory so that a developer's real
-- @~\/.config\/baikai\/agents.kdl@ is never consulted. Anything a case
-- adds wins over those defaults.
--
-- Both output pipes are drained on forked threads before the wait, for
-- the same reason the runner itself does it: a pipe holds a bounded
-- amount of data and a parent that waits first deadlocks a chatty child.
runBaikai ::
  FilePath ->
  [String] ->
  [(String, String)] ->
  FilePath ->
  IO (ExitCode, ByteString, ByteString)
runBaikai exe args extraEnv workingDir = do
  parentPath <- fromMaybe "/usr/bin:/bin" <$> lookupEnv "PATH"
  let environment =
        [ ("PATH", parentPath),
          ("HOME", workingDir),
          ("XDG_CONFIG_HOME", workingDir)
        ]
          <> extraEnv
      spec =
        (P.proc exe args)
          { P.cwd = Just workingDir,
            P.env = Just environment,
            P.std_in = P.NoStream,
            P.std_out = P.CreatePipe,
            P.std_err = P.CreatePipe
          }
  P.withCreateProcess spec $ \_ mOut mErr ph -> do
    outVar <- drainAsync mOut
    errVar <- drainAsync mErr
    code <- P.waitForProcess ph
    out <- takeMVar outVar
    err <- takeMVar errVar
    pure (code, out, err)

-- | Read one handle to end of file on its own thread.
drainAsync :: Maybe Handle -> IO (MVar ByteString)
drainAsync Nothing = newMVar BS.empty
drainAsync (Just h) = do
  var <- newEmptyMVar
  _ <- forkIO (BS.hGetContents h >>= putMVar var)
  pure var

-- --------------------------------------------------------------------
-- The runtime probe
-- --------------------------------------------------------------------

-- | @+RTS --info@ prints the runtime the binary was linked against.
--
-- The @RTS way@ entry reads @rts_thr@ for the threaded runtime; a binary
-- built without @-threaded@ reads @rts_v@. Only the way name is asserted,
-- because the surrounding spacing of the printed pair is GHC's to change
-- (9.12.4 prints @(\"RTS way\", \"rts_thr\")@, with a space). The probe
-- itself is permitted under GHC's default @-rtsopts=some@, so the
-- executable needs no @-rtsopts@ of its own for this to work.
reportsTheThreadedRuntimeTest :: TestTree
reportsTheThreadedRuntimeTest =
  testCase "baikai +RTS --info reports the threaded runtime" $
    withSystemTempDirectory "baikai-agent-binary" $ \dir -> do
      exe <- builtBaikai
      (_, out, _) <- runBaikai exe ["+RTS", "--info"] [] dir
      assertBool
        ( "expected the threaded runtime in `baikai +RTS --info`; a stale or \
          \unthreaded binary reports rts_v. Output was:\n"
            <> BS8.unpack out
        )
        (BS8.pack "\"rts_thr\"" `BS.isInfixOf` out)

-- --------------------------------------------------------------------
-- The timeout, on the shipped runtime
-- --------------------------------------------------------------------

-- | A stub coding agent that outlives its timeout.
--
-- It records its own process id and the process id of a background
-- @sleep@ so the case can prove the whole process group was reached,
-- prints one line so the case can prove drained output survives, and
-- then waits for a child that will not return for two minutes.
hangingStub :: Text
hangingStub =
  Text.pack
    ( unlines
        [ "#!/bin/sh",
          -- Ignoring both polite signals is what makes this case prove
          -- the escalation rather than the first signal: SIGKILL is the
          -- only thing left that can end this shell, and the ignored
          -- disposition is inherited by the background sleep too.
          "trap '' INT TERM",
          "echo \"$$\" > \"$BAIKAI_TEST_PIDFILE\"",
          "printf 'partial output before the hang\\n'",
          "sleep 120 &",
          "echo \"$!\" >> \"$BAIKAI_TEST_PIDFILE\"",
          "wait"
        ]
    )

-- | An operator-scope job that runs the stub under a short deadline.
--
-- Operator scope rather than repository scope on purpose: the policy
-- ceiling is loaded from the operator file, so a job that names its own
-- @executable@ is safe here whatever the repository scope is later
-- allowed to set.
--
-- Three seconds rather than one. The deadline has to clear the time the
-- operating system takes to start @\/bin\/sh@ while the rest of this
-- suite runs in parallel, and one second does not: with @timeout \"1s\"@
-- this case fails on a loaded machine having never created the process
-- id file at all, because the stub's first line had not run when the
-- group was killed. Three seconds is still forty times shorter than the
-- stub's own sleep, so what the case proves — that the deadline stopped
-- the child rather than the child finishing — is unchanged.
captureJob :: String -> FilePath -> FilePath -> String -> String
captureJob jobName executable workspace deadline =
  unlines
    [ "jobs {",
      "  " <> jobName <> " {",
      "    provider \"claude\"",
      "    executable \"" <> executable <> "\"",
      "    working-dir \"" <> workspace <> "\"",
      "    output \"capture\"",
      "    timeout \"" <> deadline <> "\"",
      "    safety { capability \"read-only\" }",
      "  }",
      "}"
    ]

reviewedFailureTest :: TestTree
reviewedFailureTest = testCase "reviewed block survives timeout and broken stream" $
  withSystemTempDirectory "reviewed-partial" $ \dir -> do
    exe <- builtBaikai
    let work = dir </> "work"
        config = dir </> "agents.kdl"
        hooks = dir </> "hooks.json"
        stub = dir </> "codex"
        check ending expectedCode = do
          writeExecutable stub (Text.unlines (frames <> [ending <> " ;;", "esac", "done"]))
          (code, out, err) <- runBaikai exe ["agent", "run", "demo", "--user-config", config, "--prompt", "test", "--codex-hooks", hooks, "--json"] [] work
          assertBool (show (code, out, err)) (code == ExitFailure expectedCode)
          obj <- either assertFailure pure (Aeson.eitherDecodeStrict out)
          KM.lookup "toolReport" obj @?= Just (Aeson.toJSON (ToolReport (Incomplete [BlockedHook "t" "u" "r"]) Unconfirmed))
          KM.lookup "blockedHooks" obj @?= Aeson.decodeStrict "[{\"threadId\":\"t\",\"turnId\":\"u\",\"runId\":\"r\"}]"
    createDirectoryIfMissing True work
    writeFile hooks "{\"hooks\":{\"PreToolUse\":[{\"hooks\":[{\"type\":\"command\",\"command\":\"gate\"}]}]}}"
    writeFile config (unlines ["jobs {", " demo {", " provider \"codex\"", " executable \"" <> stub <> "\"", " working-dir \".\"", " timeout \"1s\"", " safety { capability \"read-only\" }", " }", "}"])
    check "exec sleep 30" 75
    check "exit 1" 77
  where
    frames =
      [ "#!/bin/sh",
        "while IFS= read -r line; do",
        "  printf '%s\\n' \"$line\" >> rpc.jsonl",
        "  case \"$line\" in",
        "    *\"\\\"method\\\":\\\"initialize\\\"\"*) echo '{\"id\":1,\"result\":{}}' ;;",
        "    *\"thread/start\"*)",
        "      sandbox=readOnly",
        "      case \"$line\" in *workspace-write*) sandbox=workspaceWrite ;; esac",
        "      printf '{\"id\":2,\"result\":{\"thread\":{\"id\":\"t\"},\"approvalPolicy\":\"never\",\"sandbox\":{\"type\":\"%s\"}}}\\n' \"$sandbox\" ;;",
        "    *\"hooks/list\"*) echo '{\"id\":3,\"result\":{\"data\":[{\"warnings\":[],\"errors\":[],\"hooks\":[{\"key\":\"gate\",\"currentHash\":\"digest\",\"source\":\"sessionFlags\",\"eventName\":\"preToolUse\",\"handlerType\":\"command\",\"trustStatus\":\"trusted\",\"enabled\":true,\"async\":false,\"command\":\"gate\",\"timeoutSec\":5}]}]}}' ;;",
        "    *\"turn/start\"*)",
        "      echo '{\"method\":\"hook/started\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"run\":{\"id\":\"r\",\"eventName\":\"preToolUse\"}}}'",
        "      echo '{\"method\":\"hook/completed\",\"params\":{\"threadId\":\"t\",\"turnId\":\"u\",\"run\":{\"id\":\"r\",\"eventName\":\"preToolUse\",\"status\":\"blocked\"}}}'",
        "      echo '{\"id\":4,\"result\":{\"turn\":{\"id\":\"u\"}}}'"
      ]

policyFileTest :: TestTree
policyFileTest = testCase "invocation files cannot bypass authority or leak into later jobs" $
  withSystemTempDirectory "baikai-policy" $ \dir -> do
    exe <- builtBaikai
    let workspace = dir </> "workspace"
        config = dir </> "agents.kdl"
        stub = dir </> "vendor"
        args = dir </> "args"
        caller = dir </> "caller"
        settings = caller </> "my settings.json"
        file = ["--claude-settings", "my settings.json"]
        hooks = ["--codex-hooks", "my settings.json"]
        invoke flags = runBaikai exe (["agent", "run", "demo", "--prompt", "--dash", "--user-config", config, "--json"] <> flags) [] caller
        configure provider allow raw =
          writeFile config $
            unlines
              [ "policy {",
                " allow-provider-args #true",
                " allowed-tools \"Bash(echo a,b)\"",
                " allow-claude-settings " <> allow,
                " allow-codex-hooks #false",
                "}",
                "jobs {",
                " demo {",
                " provider \"" <> provider <> "\"",
                " executable \"" <> stub <> "\"",
                " working-dir \"" <> workspace <> "\"",
                " output \"capture\"",
                " output-format \"json\"",
                " safety {",
                " capability \"edit-workspace\"",
                if provider == "claude" then " allowed-tools \"Read\" \"Bash(echo a,b)\"" else "",
                raw,
                " }",
                " }",
                "}"
              ]
        refused flags = do
          (code, out, err) <- invoke flags
          assertBool (show (code, out, err)) (code == ExitFailure 77)
          doesFileExist args >>= (@?= False)
    createDirectoryIfMissing True workspace
    createDirectoryIfMissing True caller
    writeFile settings "{}"
    writeExecutable stub (Text.pack ("#!/bin/sh\nprintf '%s\\n' \"$@\" > '" <> args <> "'\ncat >/dev/null\necho '{\"result\":\"done\",\"permission_denials\":[]}'\n"))
    configure "codex" "#true" ""
    mapM_ refused [file, hooks]
    configure "claude" "#false" ""
    writeFile (workspace </> "repo.kdl") "policy {\n allow-claude-settings #true\n}\n"
    refused (file <> ["--config", workspace </> "repo.kdl"])
    mapM_
      ( \raw -> do
          configure "claude" "#true" (" provider-args " <> raw)
          mapM_ refused [[], file]
      )
      ["\"--settings\" \"secret\"", "\"--settings=secret\""]
    configure "claude" "#true" ""
    mapM_ refused [hooks, file <> hooks, ["--claude-settings", "{}"], ["--claude-settings", "absent"]]
    (code, out, err) <- invoke file
    assertBool (show (out, err)) (code == ExitSuccess)
    received <- lines <$> readFile args
    dropWhile (/= "--settings") received @?= ["--settings", settings, "--allowedTools", "Read", "Bash(echo a,b)"]
    (again, _, _) <- invoke []
    again @?= ExitSuccess
    lines <$> readFile args >>= (@?= filter (\arg -> arg /= "--settings" && arg /= settings) received)
    writeFile settings "{\"private\":\"private-sentinel\"}"
    writeExecutable stub (Text.unlines ["#!/bin/sh", "if [ \"$1\" = --version ]; then echo fixture; exit; fi", "cat >/dev/null", "echo private-sentinel >&2", "echo '{\"result\":\"private-sentinel\",\"permission_denials\":[{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"a b\",\"content\":\"private-sentinel\"}}]}'", "exit 7"])
    (failed, bytes, _) <- invoke (file <> ["--run-id", "sensitive"])
    failed @?= ExitFailure 7
    envelope <- either assertFailure pure (Aeson.eitherDecodeStrict bytes)
    KM.lookup "stderr" envelope @?= Just (Aeson.String "private-sentinel\n")
    KM.lookup "toolReport" envelope @?= Just (Aeson.toJSON (ToolReport (Reported [RefusedTool (Just "Write") (Just (FileTarget "a b"))]) Unconfirmed))
    case KM.lookup "evidence" envelope of
      Just ev@(Aeson.Object _) -> assertBool "private failure evidence" (not (BS.isInfixOf "private-sentinel" (LBS.toStrict (Aeson.encode ev))))
      _ -> assertFailure "missing failure evidence"

persistentCodexTest :: TestTree
persistentCodexTest =
  testCase "Astra Codex job sends persistent once with its prompt on stdin" $
    withSystemTempDirectory "baikai-agent-persistent" $ \dir -> do
      exe <- builtBaikai
      let workspace = dir </> "workspace"
          configPath = dir </> "agents.kdl"
          stub = dir </> "codex"
          argvPath = dir </> "argv"
          stdinPath = dir </> "stdin"
      createDirectoryIfMissing True workspace
      writeExecutable stub (Text.unlines ["#!/bin/sh", "if [ \"$HANG_PERSISTENT\" = yes ]; then sleep 120; fi", "printf '%s\\n' \"$@\" > \"$CAPTURE_ARGV\"", "cat > \"$CAPTURE_STDIN\""])
      writeFile configPath $
        unlines
          [ "jobs {",
            "  astra {",
            "    provider \"codex\"",
            "    executable \"" <> stub <> "\"",
            "    working-dir \"" <> workspace <> "\"",
            "    model \"gpt-6.3-astra\"",
            "    effort \"persistent\"",
            "    output \"capture\"",
            "    timeout \"3s\"",
            "    safety { capability \"read-only\" }",
            "  }",
            "}"
          ]
      (code, _, err) <-
        runBaikai
          exe
          ["agent", "run", "astra", "--prompt", "test prompt", "--user-config", configPath]
          [("CAPTURE_ARGV", argvPath), ("CAPTURE_STDIN", stdinPath)]
          workspace
      assertBool (BS8.unpack err) (code == ExitSuccess)
      args <- lines <$> readFile argvPath
      let after arg = [v | (k, v) <- zip args (drop 1 args), k == arg]
      after "--model" @?= ["gpt-6.3-astra"]
      after "-c" @?= ["model_reasoning_effort=persistent"]
      readFile stdinPath >>= (@?= "test prompt")
      slow <-
        Timeout.timeout 15000000 $
          runBaikai
            exe
            ["agent", "run", "astra", "--prompt", "test prompt", "--user-config", configPath]
            [("HANG_PERSISTENT", "yes")]
            workspace
      case slow of
        Just (exitCode, _, _) -> exitCode @?= ExitFailure 75
        Nothing -> assertFailure "persistent job did not honor its timeout"

timesOutAHungAgentTest :: TestTree
timesOutAHungAgentTest =
  testCase "agent run stops a child that outlives its timeout, exit 75" $
    withSystemTempDirectory "baikai-agent-binary" $ \dir -> do
      exe <- builtBaikai
      let workspace = dir </> "workspace"
          stub = dir </> "hang.sh"
          pidFile = dir </> "pids"
          -- The operator file must lie outside the directory the command
          -- runs in, which is the repository as far as baikai is
          -- concerned: a ceiling file a checkout could have written is
          -- refused, and `--user-config` naming a path under the checkout
          -- is exactly that shape.
          repositoryRoot = dir </> "repo"
          configPath = dir </> "agents.kdl"
      createDirectoryIfMissing True workspace
      createDirectoryIfMissing True repositoryRoot
      writeExecutable stub hangingStub
      writeFile configPath (captureJob "hang" stub workspace "3s")
      started <- getCurrentTime
      -- Bounded so that the pre-fix behaviour — a timeout that can never
      -- fire — fails in thirty seconds instead of waiting out the
      -- stub's two-minute sleep.
      outcome <-
        Timeout.timeout 30000000 $
          runBaikai
            exe
            [ "agent",
              "run",
              "hang",
              "--prompt",
              "go",
              "--user-config",
              configPath
            ]
            [("BAIKAI_TEST_PIDFILE", pidFile)]
            repositoryRoot
      finished <- getCurrentTime
      let elapsed = diffUTCTime finished started
      case outcome of
        Nothing ->
          assertFailure
            "the run never returned: the configured timeout did not stop the \
            \child. This is what an executable built without -threaded does, \
            \because waitForProcess blocks every Haskell thread."
        Just (code, out, err) -> do
          assertBool
            ( "expected exit 75 (the timeout code). stdout:\n"
                <> BS8.unpack out
                <> "\nstderr:\n"
                <> BS8.unpack err
            )
            (code == ExitFailure 75)
          assertBool
            ( "expected the deadline plus the grace periods, not the stub's \
              \own two minutes; the run took "
                <> show elapsed
            )
            (elapsed < 20)
          -- The bytes the stub printed before the kill are reported
          -- rather than discarded, which for a real coding agent is the
          -- partial answer an operator most wants from a timed-out run.
          assertBool
            ("expected the drained line on standard output, got: " <> show out)
            (out == BS8.pack "partial output before the hang\n")
          pids <- recordedPids pidFile
          assertBool
            ( "the stub never recorded a process id, so the case proved \
              \nothing. stdout:\n"
                <> BS8.unpack out
                <> "\nstderr:\n"
                <> BS8.unpack err
            )
            (not (null pids))
          awaitAllGone pids

-- | The process ids the stub wrote, one per line.
recordedPids :: FilePath -> IO [String]
recordedPids path = do
  present <- doesFileExist path
  if not present
    then pure []
    else do
      contents <- readFile path
      pure [line | line <- lines contents, not (null line)]

-- | Fail unless every recorded process has stopped.
--
-- Polled rather than checked once: the runner returns as soon as it has
-- reaped the group's leader, and the kernel may take a moment longer to
-- stop a grandchild. Adopted zombies need not disappear in that interval.
awaitAllGone :: [String] -> IO ()
awaitAllGone pids = go (40 :: Int)
  where
    go n = do
      alive <- filterM' processAlive pids
      case (alive, n) of
        ([], _) -> pure ()
        (remaining, 0) ->
          assertFailure
            ( "these processes outlived the run: "
                <> unwords remaining
                <> " — the timeout did not reach the whole process group"
            )
        (_, _) -> threadDelay 50000 >> go (n - 1)
    filterM' p xs = concat <$> mapM (\x -> (\keep -> [x | keep]) <$> p x) xs

-- | A zombie is stopped even if its adoptive parent has not reaped it.
-- Null signals include zombies and would incorrectly fail on container PID 1.
processAlive :: String -> IO Bool
processAlive pid = do
  (code, state, err) <- P.readProcessWithExitCode "/bin/ps" ["-p", pid, "-o", "stat="] ""
  case code of
    ExitSuccess -> pure (not (null state) && 'Z' `notElem` state)
    ExitFailure 1 | null state && null err -> pure False
    _ -> assertFailure ("ps observation failed: " <> show (code, state, err))

-- --------------------------------------------------------------------
-- Small helpers
-- --------------------------------------------------------------------

-- | Write a shell script as UTF-8 bytes and make it executable.
--
-- Encoded explicitly rather than written with 'writeFile', which encodes
-- through this process's locale: a stub whose whole purpose is to print
-- non-ASCII text could not otherwise be written at all under @LANG=C@.
writeExecutable :: FilePath -> Text -> IO ()
writeExecutable path body = do
  BS.writeFile path (Text.encodeUtf8 body)
  perms <- getPermissions path
  setPermissions path (setOwnerExecutable True perms)

-- --------------------------------------------------------------------
-- Output encoding, on the shipped binary
-- --------------------------------------------------------------------

-- | What the stub prints, and therefore what the command must print
-- back: a Latin-1-representable letter, a character outside Latin-1, and
-- one outside the Basic Multilingual Plane's Latin range.
utf8Answer :: Text
utf8Answer = Text.pack "réconcilier — 文法"

-- | The command writes UTF-8 whatever the locale says.
--
-- @LANG=C@ is what cron, systemd units, and minimal containers give a
-- process. Before this was fixed the command encoded its output through
-- that locale, so a single non-ASCII character in the agent's answer
-- made the write throw @invalid argument@ /after/ the run had finished:
-- exit 1, and the answer lost.
--
-- The environment is set explicitly and contains no other @LC_@
-- variable, so nothing else can quietly restore a UTF-8 locale.
writesUtf8UnderCLocaleTest :: TestTree
writesUtf8UnderCLocaleTest =
  testCase "the command writes UTF-8 under LANG=C" $
    withSystemTempDirectory "baikai-agent-binary" $ \dir -> do
      exe <- builtBaikai
      let workspace = dir </> "workspace"
          stub = dir </> "say.sh"
          -- Outside the directory the command runs in; see the timeout
          -- case above for why.
          repositoryRoot = dir </> "repo"
          configPath = dir </> "agents.kdl"
      createDirectoryIfMissing True workspace
      createDirectoryIfMissing True repositoryRoot
      writeExecutable
        stub
        (Text.pack "#!/bin/sh\nprintf '" <> utf8Answer <> Text.pack "\\n'\n")
      writeFile configPath (captureJob "say" stub workspace "30s")
      (code, out, err) <-
        runBaikai
          exe
          ["agent", "run", "say", "--prompt", "go", "--user-config", configPath]
          [("LANG", "C"), ("LC_ALL", "C")]
          repositoryRoot
      assertBool
        ("expected a successful run; stderr was:\n" <> BS8.unpack err)
        (code == ExitSuccess)
      out @?= Text.encodeUtf8 (utf8Answer <> Text.pack "\n")
