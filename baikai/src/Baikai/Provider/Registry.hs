{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE MultiWayIf #-}

-- | The provider registry — the dispatch surface that replaces the
-- prior 'Baikai.Provider' typeclass and 'SomeProvider' existential.
--
-- An 'ApiProvider' is the per-API handler, and 'stream' is its primary
-- method: every handler exposes a streaming producer that emits
-- 'AssistantMessageEvent' values, and 'complete' is the synchronous
-- draining wrapper (typically @streamingComplete . stream@).
-- Callers can use an explicit 'ProviderRegistry' handle to isolate handler
-- sets, or use the global convenience registry for simple scripts.
--
-- 'completeRequest' looks the handler up by the 'Model'\'s 'Api'
-- tag and dispatches; when no handler is registered it returns an
-- error-shaped 'Response' in the 'Baikai.Error.ProviderUnavailable'
-- category.
module Baikai.Provider.Registry
  ( ApiProvider (apiTag, stream, complete, describeThinking, strengthCeiling, structuredOutput),
    apiProviderWith,
    describeApi,
    ProviderRegistry,
    newProviderRegistry,
    newProviderRegistryFrom,
    globalProviderRegistry,
    registerApiProviderWith,
    registerApiProvider,
    assertRegistered,
    lookupApiProviderWith,
    evidenceRefusals,
    lookupApiProvider,
    completeRequestWith,
    completeRequest,
    requireEvidenceOnResponse,
    runToolLoopWith,
    runToolLoop,
    AsyncDispatch (..),
    AsyncToolLoopResult (..),
    runAsyncToolLoopWith,
    runAsyncToolLoop,
    completeText,
  )
where

import Baikai.Api (Api (..), normaliseApi, renderApi)
import Baikai.Content (AssistantContent (..), ToolCall (..), isCutOffToolCall)
import Baikai.Context (Context, addMessage, appendToolResult, contextOf, isWaitCall, waitTool)
import Baikai.Error (invalidRequest, providerUnavailable)
import Baikai.Error qualified as Error
import Baikai.Evidence (ThinkingTranslation)
import Baikai.Evidence qualified as Evidence
import Baikai.Evidence.Build qualified as Build
import Baikai.Message (AssistantPayload (..), ToolProgress (..), ToolResult (..), toolResultErrorText, toolResultFromCallNow, toolResultText, user)
import Baikai.Model (Model)
import Baikai.Model qualified as Model
import Baikai.Options (Options, emptyOptions)
import Baikai.Options qualified as Options
import Baikai.Response (Response (..), errorResponse, flattenAssistantBlocks, flattenAssistantText, responseError, responseMessage)
import Baikai.ResponseFormat (StructuredOutputSupport (..))
import Baikai.StopReason (StopReason (..))
import Baikai.Stream.Event (AssistantMessageEvent)
import Baikai.Tool (WaitTool (..))
import Control.Concurrent (ThreadId, forkIOWithUnmask, killThread)
import Control.Concurrent.STM (TQueue, atomically, flushTQueue, newTQueueIO, readTQueue, writeTQueue)
import Control.Exception qualified as Exception
import Control.Monad (forM, unless)
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Foldable (traverse_)
import Data.IORef (IORef, atomicModifyIORef', modifyIORef', newIORef, readIORef)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (getCurrentTime)
import Data.Vector (Vector)
import Data.Vector qualified as Vector
import GHC.Generics (Generic)
import Streamly.Data.Stream (Stream)
import System.IO.Unsafe (unsafePerformIO)
import System.Timeout (timeout)

-- | A per-API handler. 'stream' is the primary streaming
-- entry point; 'complete' is the synchronous draining wrapper,
-- typically @streamingComplete . stream@ from "Baikai.Stream".
--
-- Construction: the constructor is deliberately not exported. Start
-- from 'Baikai.Provider.apiProvider' and override fields by record
-- update, so that a field added in a later release cannot break a
-- registration site — as adding 'describeThinking' in 0.5.0.0 did.
data ApiProvider = ApiProvider
  { apiTag :: !Api,
    stream :: !(Model -> Context -> Options -> Stream IO AssistantMessageEvent),
    complete :: !(Model -> Context -> Options -> IO Response),
    -- | Describe, without sending anything, what this provider would do
    -- with the caller's reasoning-effort request.
    --
    -- Used only by the pre-dispatch strictness gate, which has to be
    -- able to refuse /before/ any request is built — so it cannot wait
    -- for the translation a provider returns alongside its mapped
    -- request. Implement it by calling the same function that builds
    -- that translation, never by writing a second one: two descriptions
    -- of one mapping diverge the first time either changes, and the
    -- divergence is silent.
    --
    -- Never called for a caller who set no @evidence@ request or who
    -- asked for best-effort evidence, which is every existing caller.
    describeThinking :: !(Model -> Options -> ThinkingTranslation),
    -- | The highest strength this provider's evidence can reach when
    -- everything goes well: a static declaration the pre-dispatch gate
    -- compares against a strict caller's requirement.
    --
    -- Only the provider knows this, which is why it is declared here
    -- rather than looked up by tag. 'Evidence.declaredStrength' is where
    -- the built-in providers get their value; a caller-supplied
    -- transport that observes a model was previously capped at
    -- 'Evidence.EvidenceRequestedOnly' by that table and so could never
    -- satisfy a strict 'Evidence.EvidenceCorrelated' caller.
    --
    -- Declaring more than the provider delivers is the one remaining way
    -- to make strict mode lie, so a declaration above
    -- 'Evidence.EvidenceRequestedOnly' needs a test that drives the
    -- provider to it. A provider that attaches no record at all must
    -- declare 'Evidence.EvidenceRequestedOnly', and will still fail a
    -- strict caller at the terminal — see
    -- @docs\/adr\/0014-strict-evidence-means-a-record-exists.md@.
    strengthCeiling :: !Evidence.EvidenceStrength,
    -- | Whether this provider forwards a 'Baikai.ResponseFormat.JsonSchema'
    -- request to a mechanism the host enforces: a static declaration a
    -- caller can read before dispatch.
    --
    -- Like 'strengthCeiling', declare only what the provider delivers.
    -- The built-in providers take their value from
    -- 'Baikai.ResponseFormat.declaredStructuredOutput'; a caller-supplied
    -- transport that honours schemas sets 'NativeJsonSchema' itself.
    structuredOutput :: !StructuredOutputSupport
  }
  deriving stock (Generic)

-- | Build an 'ApiProvider' from its three functions, leaving every
-- later-added field at a safe default.
--
-- This is the explicit builder: it takes the streaming producer /and/
-- the synchronous completer, because "Baikai.Provider.Registry" cannot
-- import 'Baikai.Stream.streamingComplete' without a module cycle.
-- Most callers want 'Baikai.Provider.apiProvider', which supplies the
-- completer by draining the stream.
--
-- 'describeThinking' defaults to reporting that nothing was requested
-- and nothing translated, which is honest for a transport with no
-- reasoning controls; 'strengthCeiling' defaults to
-- 'Evidence.EvidenceRequestedOnly', matching @declaredStrength (Custom _)@;
-- 'structuredOutput' defaults to 'NoStructuredOutput'. Override any of
-- them by record update.
apiProviderWith ::
  Api ->
  (Model -> Context -> Options -> Stream IO AssistantMessageEvent) ->
  (Model -> Context -> Options -> IO Response) ->
  ApiProvider
apiProviderWith tag producer completer =
  ApiProvider
    { apiTag = tag,
      stream = producer,
      complete = completer,
      describeThinking = \_ _ -> Evidence.noThinkingRequested,
      strengthCeiling = Evidence.EvidenceRequestedOnly,
      structuredOutput = NoStructuredOutput
    }

-- | How an 'Api' tag reads in a dispatch failure.
--
-- 'renderApi' everywhere except @Custom ""@, which renders as the empty
-- string and made "No provider registered for API: " the whole message.
-- A blank tag has one cause — 'Baikai.Model.emptyModel' whose @api@ was
-- never set — so the message says that instead of nothing.
describeApi :: Api -> Text
describeApi = \case
  Custom "" -> "<blank Custom tag — emptyModel.api was never set>"
  other -> renderApi other

-- | A mutable provider registry handle. Each handle owns its own handler map,
-- so tests and applications can maintain isolated provider sets in one process.
newtype ProviderRegistry = ProviderRegistry
  { registryRef :: IORef (Map Api ApiProvider)
  }

-- | Construct an empty provider registry.
newProviderRegistry :: IO ProviderRegistry
newProviderRegistry = ProviderRegistry <$> newIORef Map.empty

-- | Construct a registry pre-populated with the given providers. Later entries
-- win on tag collisions, matching 'registerApiProviderWith'.
newProviderRegistryFrom :: [ApiProvider] -> IO ProviderRegistry
newProviderRegistryFrom providers = do
  reg <- newProviderRegistry
  traverse_ (registerApiProviderWith reg) providers
  pure reg

-- | Process-global handler registry used by the legacy convenience functions.
-- The 'unsafePerformIO' + 'NOINLINE' pattern mirrors 'Baikai.Trace'\'s
-- @eventCounter@; this is a single shared handle for the lifetime of the
-- process.
globalProviderRegistry :: ProviderRegistry
globalProviderRegistry = unsafePerformIO newProviderRegistry
{-# NOINLINE globalProviderRegistry #-}

-- | Install (or replace) a handler. Idempotent for the same 'Api'
-- tag — calling 'registerApiProviderWith' twice for the same tag keeps only
-- the second handler.
--
-- The key is 'normaliseApi' of the provider's own tag, so registering
-- under @Custom \"anthropic-messages\"@ and under
-- 'Baikai.Api.AnthropicMessages' collide as one entry rather than
-- sitting side by side and dispatching by which spelling the model
-- happened to use.
registerApiProviderWith :: ProviderRegistry -> ApiProvider -> IO ()
registerApiProviderWith reg p =
  atomicModifyIORef' (registryRef reg) $ \m ->
    (Map.insert (normaliseApi (apiTag p)) p m, ())

-- | Install (or replace) a handler in the process-global registry.
registerApiProvider :: ApiProvider -> IO ()
registerApiProvider = registerApiProviderWith globalProviderRegistry

-- | Startup preflight: throw 'Baikai.Error.ProviderUnavailable' listing every
-- requested API tag that has no registered handler.
assertRegistered :: ProviderRegistry -> [Api] -> IO ()
assertRegistered reg tags = do
  missing <-
    fmap concat $
      forM tags $ \tag -> do
        found <- lookupApiProviderWith reg tag
        pure $ case found of
          Nothing -> [tag]
          Just _ -> []
  unless (null missing) $
    Exception.throwIO
      ( providerUnavailable
          ( "no provider registered for: "
              <> Text.intercalate ", " (renderApi <$> missing)
          )
      )

-- | Look up the handler registered for an 'Api' tag.
--
-- Both the stored key and the query go through 'normaliseApi', so a
-- handler registered under @Custom \"anthropic-messages\"@ answers a
-- model tagged 'Baikai.Api.AnthropicMessages', and the reverse.
lookupApiProviderWith :: ProviderRegistry -> Api -> IO (Maybe ApiProvider)
lookupApiProviderWith reg tag =
  Map.lookup (normaliseApi tag) <$> readIORef (registryRef reg)

-- | Look up the handler registered for an 'Api' tag in the process-global
-- registry.
lookupApiProvider :: Api -> IO (Maybe ApiProvider)
lookupApiProvider = lookupApiProviderWith globalProviderRegistry

-- | Dispatch a synchronous request through the registered handler
-- for the model's 'Api' tag. Returns an error-shaped 'Response' when
-- no handler is registered for that tag.
completeRequestWith :: ProviderRegistry -> Model -> Context -> Options -> IO Response
completeRequestWith reg m ctx opts = do
  mProvider <- lookupApiProviderWith reg (Model.api m)
  case mProvider of
    Just p -> case evidenceRefusals p m opts of
      [] -> requireEvidenceOnResponse opts <$> complete p m ctx opts
      refusals -> refusedResponse m opts (describeThinking p m opts) refusals
    Nothing -> do
      now <- getCurrentTime
      -- "No provider was registered" is a fact about the call, so a
      -- caller who asked for evidence gets a record of it. Nothing was
      -- sent, so the digests are over 'Build.dispatchEnvelope'.
      let detail = "No provider registered for API: " <> describeApi (Model.api m)
          err = providerUnavailable detail
      ev <-
        Build.minimalEvidence
          m
          opts
          (Build.transportForModel m)
          (Build.requestedTranslation opts)
          (Build.dispatchEnvelope m opts)
          now
          now
          Evidence.CallFailed
          (Just err)
      let resp = errorResponse m now 0 err
      pure resp {evidence = ev}

-- | The 'Response' twin of 'Baikai.Stream.requireEvidenceOnTerminal':
-- fail a strict call whose successful response carries no evidence
-- record.
--
-- Both dispatch points need the rule because the built-in providers'
-- @complete@ is @streamingComplete . stream@, which reassembles the
-- provider's own stream and never passes through
-- 'Baikai.Stream.streamRequestWith'. A caller using 'completeRequest'
-- with no sink at all therefore gets the same guarantee as a streaming
-- one: under 'Evidence.EvidenceRequired', a record exists or the call
-- failed.
--
-- A response that already failed keeps its own error, which is more
-- useful than this one and already satisfies the contract.
requireEvidenceOnResponse :: Options -> Response -> Response
requireEvidenceOnResponse opts resp = case Build.strictnessOf opts of
  Evidence.EvidenceRequired _ | recordMissing -> failResponse resp
  _ -> resp
  where
    recordMissing = case (responseError resp, resp) of
      (Nothing, Response {evidence = Nothing}) -> True
      _ -> False

    failResponse r@Response {message = msg} =
      r
        { errorInfo = Just Build.missingEvidenceError,
          message =
            msg
              { stopReason = ErrorReason,
                errorMessage = Just (Error.message Build.missingEvidenceError)
              }
        }

-- | Every reason strict evidence mode must refuse this call before it
-- is dispatched, or an empty list.
--
-- Short-circuits on the caller's own request twice over. A caller who
-- set no @evidence@ request pays one 'Maybe' test and never reaches the
-- gate; a caller who asked for best-effort evidence reaches it and the
-- gate returns @[]@ without forcing the translation, so
-- 'describeThinking' is not run for them either. Between them that is
-- every caller who existed before strict mode.
evidenceRefusals :: ApiProvider -> Model -> Options -> [Build.EvidenceRefusal]
evidenceRefusals p m opts = case Options.evidence opts of
  Nothing -> []
  Just req ->
    Build.checkEvidenceRequirements
      (Evidence.strictness req)
      (strengthCeiling p)
      (describeThinking p m opts)

-- | The error-shaped response a refused call returns.
--
-- The evidence it carries records the very translation that caused the
-- refusal, rather than 'Evidence.noThinkingRequested': a caller told
-- their request would be downgraded should be able to read exactly which
-- downgrade in the record, not just in the message. Nothing was sent, so
-- the digests are over 'Build.dispatchEnvelope'.
refusedResponse ::
  Model -> Options -> Evidence.ThinkingTranslation -> [Build.EvidenceRefusal] -> IO Response
refusedResponse m opts translation refusals = do
  now <- getCurrentTime
  let err = Build.refusalError refusals
  ev <-
    Build.minimalEvidence
      m
      opts
      (Build.transportForModel m)
      translation
      (Build.dispatchEnvelope m opts)
      now
      now
      Evidence.CallFailed
      (Just err)
  let resp = errorResponse m now 0 err
  pure resp {evidence = ev}

-- | Dispatch a synchronous request through the process-global registry.
completeRequest :: Model -> Context -> Options -> IO Response
completeRequest = completeRequestWith globalProviderRegistry

-- | Drive a tool-using conversation through the process-global registry.
--
-- The returned 'Context' contains the input context plus only fully resolved
-- assistant/tool-result exchanges, so it is always valid to replay. The final
-- 'Response' is not appended; callers that want the full transcript can use
-- 'Baikai.Context.addResponse'. 'Options' is passed unchanged each turn, so
-- forcing tools in options can exhaust the budget; loops should usually let
-- the provider choose tools automatically.
runToolLoop ::
  Int ->
  (ToolCall -> IO ToolResult) ->
  Model ->
  Context ->
  Options ->
  IO (Context, Response)
runToolLoop = runToolLoopWith globalProviderRegistry

-- | Drive a tool-using conversation through an explicit registry.
--
-- The turn budget is clamped to at least one model call. Synchronous dispatcher
-- exceptions become error tool results so the model can recover; asynchronous
-- exceptions are rethrown. Dispatchers should return 'toolResultErrorText' for
-- unknown tool names rather than throwing.
--
-- The loop also stops, with the response and its tool calls intact, when
-- any tool call was cut off by the output cap
-- ('Baikai.Content.isCutOffToolCall'). The model asked for something it
-- could not finish, and the only useful next step -- raise @maxTokens@
-- and retry -- is the caller's to take.
runToolLoopWith ::
  ProviderRegistry ->
  Int ->
  (ToolCall -> IO ToolResult) ->
  Model ->
  Context ->
  Options ->
  IO (Context, Response)
runToolLoopWith reg budget dispatcher model ctx0 opts =
  go (max 1 budget) ctx0
  where
    go remaining ctx = do
      resp <- completeRequestWith reg model ctx opts
      if shouldStop remaining resp
        then pure (ctx, resp)
        else do
          ctx' <- appendToolResult ctx resp (safeDispatcher dispatcher)
          go (remaining - 1) ctx'

    -- A cut-off call is normally a 'Length' stop, which the second
    -- clause already catches, but a compatible host that reports
    -- @finish_reason: tool_calls@ for truncated arguments would slip
    -- through it. Dispatching a call the model never finished asking
    -- for is the one outcome this loop must not have, so the check is
    -- on the calls themselves.
    shouldStop remaining resp =
      responseError resp /= Nothing
        || responseStopReason resp /= ToolUse
        || Vector.null (responseToolCalls resp)
        || Vector.any isCutOffToolCall (responseToolCalls resp)
        || remaining <= 1

-- ============================================================
-- Asynchronous tool loop
-- ============================================================

-- | What an asynchronous dispatcher did with one tool call.
--
-- * 'DispatchFinished' — the call finished; the result is sent as its
--   final result, exactly as 'runToolLoop' would send it.
-- * 'DispatchStarted' @note complete@ — the call is slow. @note@ is sent
--   at once as its running result (build it with
--   'Baikai.Message.toolResultRunningText'; the loop marks it running
--   either way), and @complete@ runs on a worker thread. Its result is
--   sent later as the call's final result.
data AsyncDispatch
  = DispatchFinished ToolResult
  | DispatchStarted ToolResult (IO ToolResult)

-- | What 'runAsyncToolLoop' returns.
--
-- @loopContext@ holds the input plus only resolved exchanges, as with
-- 'runToolLoop', and @loopResponse@ is the last model response, not
-- appended. @abandonedCalls@ are the started calls that have no final
-- result in @loopContext@, in the order they started: their workers were
-- killed when the loop stopped. Answer each with
-- 'Baikai.Message.toolResultStopped' before continuing the
-- conversation, because Claude still expects a final result for them.
data AsyncToolLoopResult = AsyncToolLoopResult
  { loopContext :: Context,
    loopResponse :: Response,
    abandonedCalls :: Vector ToolCall
  }
  deriving stock (Generic)

-- | 'runAsyncToolLoopWith' through the process-global registry.
runAsyncToolLoop ::
  Int ->
  (ToolCall -> IO AsyncDispatch) ->
  Model ->
  Context ->
  Options ->
  IO AsyncToolLoopResult
runAsyncToolLoop = runAsyncToolLoopWith globalProviderRegistry

-- | Drive a conversation whose tools may answer asynchronously: a slow
-- call is answered at once with a running result and its final result
-- is sent in a later turn, while the model keeps working, ends its
-- turn, or calls Claude's built-in @wait@ tool.
--
-- The context must declare 'Baikai.Context.waitTool' from the first
-- request; without it the loop returns an error-shaped
-- 'Baikai.Error.InvalidRequest' response and calls no provider. Only
-- Claude Messages models whose catalog record has
-- 'Baikai.Compat.supportsAsyncTools' accept the requests it builds;
-- every other adapter refuses them before dispatch, and the loop stops
-- on that error.
--
-- After a 'ToolUse' response the loop dispatches the calls other than
-- @wait@ in order, with 'runToolLoop'\'s rule for exceptions, then
-- answers each @wait@ call. When @wait@ is the only call and work is
-- running, it holds the answer until a final result arrives or the hold
-- bound elapses. The hold bound is the smallest of the call's
-- @timeout_seconds@, 'Baikai.Tool.maxWaitSeconds' and 600 seconds. It
-- appends the answers, then every final result that has arrived for a
-- call started in an earlier turn. A final result for a call started in
-- this turn waits for the next one, because Anthropic needs a model
-- response between two results for one call.
--
-- After a response that ends the turn while work runs, the loop waits
-- for the next final result within the bound (600 seconds, or
-- 'Baikai.Tool.maxWaitSeconds' if smaller) and sends what has arrived as
-- the next user turn. It stops on an error-shaped response, a cut-off
-- call, an exhausted budget, a turn that ends with nothing running, or
-- a bound that elapses after a turn ends. Each model call counts toward
-- the budget.
--
-- Workers are forked masked and killed on every exit, including an
-- asynchronous exception in the caller (ADR 0010). A worker's
-- synchronous exception becomes a final error result carrying the
-- exception text. The loop never sends a second running result for a
-- call; a caller who needs progress updates drives the turns by hand.
runAsyncToolLoopWith ::
  ProviderRegistry ->
  Int ->
  (ToolCall -> IO AsyncDispatch) ->
  Model ->
  Context ->
  Options ->
  IO AsyncToolLoopResult
runAsyncToolLoopWith reg budget dispatcher model ctx0 opts =
  case waitTool ctx0 of
    Nothing -> do
      now <- getCurrentTime
      let err = invalidRequest "runAsyncToolLoop requires Context.waitTool: declare the wait tool from the first request of the conversation"
      pure AsyncToolLoopResult {loopContext = ctx0, loopResponse = errorResponse model now 0 err, abandonedCalls = Vector.empty}
    Just declared -> do
      queue <- newTQueueIO
      Exception.bracket (newIORef []) killWorkers $ \workersRef -> do
        (ctx, resp) <- asyncLoop reg (max 1 budget) dispatcher model opts declared queue workersRef ctx0
        remaining <- readIORef workersRef
        pure AsyncToolLoopResult {loopContext = ctx, loopResponse = resp, abandonedCalls = Vector.fromList (map fst (reverse remaining))}
  where
    killWorkers ref = readIORef ref >>= traverse_ (killThread . snd)

-- | A final result delivered by a worker, with the call it answers.
type Completion = (ToolCall, ToolResult)

asyncLoop ::
  ProviderRegistry ->
  Int ->
  (ToolCall -> IO AsyncDispatch) ->
  Model ->
  Options ->
  WaitTool ->
  TQueue Completion ->
  -- | Live workers, most recent first.
  IORef [(ToolCall, ThreadId)] ->
  Context ->
  IO (Context, Response)
asyncLoop reg budget dispatcher model opts declared queue workersRef = go budget []
  where
    go remaining ready ctx = do
      resp <- completeRequestWith reg model ctx opts
      live <- readIORef workersRef
      let calls = responseToolCalls resp
          pending = not (null live)
      if
        | responseError resp /= Nothing || Vector.any isCutOffToolCall calls -> pure (ctx, resp)
        | responseStopReason resp == ToolUse && not (Vector.null calls) ->
            if remaining <= 1 then pure (ctx, resp) else toolTurn remaining ready ctx resp (Vector.toList calls)
        | responseStopReason resp == Stop && pending && remaining > 1 -> do
            drained <- atomically (flushTQueue queue)
            arrived <- case ready <> drained of
              [] -> awaitCompletions (holdBound Nothing)
              available -> pure available
            if null arrived
              then pure (ctx, resp)
              else do
                lateMsgs <- deliver arrived
                go (remaining - 1) [] (foldl (flip addMessage) (addMessage (responseMessage resp) ctx) lateMsgs)
        | otherwise -> pure (ctx, resp)

    toolTurn remaining ready ctx resp calls = do
      let isWait = isWaitCall ctx
      startedNow <- newIORef []
      answered <- forM [tc | tc <- calls, not (isWait tc)] $ \tc -> do
        outcome <- safeAsyncDispatch dispatcher tc
        case outcome of
          DispatchFinished r -> pure (callId tc, withProgress ToolFinished r)
          DispatchStarted note complete -> do
            startWorker tc complete
            modifyIORef' startedNow (callId tc :)
            pure (callId tc, withProgress ToolRunning note)
      thisTurn <- readIORef startedNow
      -- Final results for calls started this turn must wait for the
      -- next response; Anthropic needs one between two results.
      let deliverable (tc, _) = callId tc `notElem` thisTurn
          waitCalls = filter isWait calls
      drained <- atomically (flushTQueue queue)
      let available = ready <> drained
          (now, later) = (filter deliverable available, filter (not . deliverable) available)
      live <- readIORef workersRef
      let olderLive = [tc | (tc, _) <- live, callId tc `notElem` thisTurn]
      (arrived, waited) <- case (calls, now) of
        ([w], [])
          | isWait w,
            not (null olderLive) -> do
              let bound = holdBound (Just w)
              got <- awaitCompletions bound
              pure (got, bound)
        _ -> pure (now, 0)
      stillLive <- (not . null) <$> readIORef workersRef
      let waitText
            | not (null arrived) = "A result arrived."
            | stillLive = "No news. The wait ended after " <> Text.pack (show (round waited :: Integer)) <> " seconds."
            | otherwise = "No call is running."
          answers = answered <> [(callId w, toolResultText waitText) | w <- waitCalls]
      answerMsgs <-
        forM calls $ \tc -> case lookup (callId tc) answers of
          Just r -> toolResultFromCallNow tc r
          Nothing -> toolResultFromCallNow tc (toolResultErrorText "no result was produced for this call")
      lateMsgs <- deliver arrived
      let ctx' = foldl (flip addMessage) (addMessage (responseMessage resp) ctx) (answerMsgs <> lateMsgs)
      go (remaining - 1) later ctx'

    -- Remove delivered calls from the live set and build their messages.
    deliver arrived = do
      let ids = map (callId . fst) arrived
      atomicModifyIORef' workersRef (\ws -> ([w | w@(tc, _) <- ws, callId tc `notElem` ids], ()))
      forM arrived $ \(tc, r) -> toolResultFromCallNow tc (withProgress ToolFinished r)

    -- Block until one completion arrives or the bound elapses, then take
    -- every other completion already queued.
    awaitCompletions :: Double -> IO [Completion]
    awaitCompletions bound
      | bound <= 0 = atomically (flushTQueue queue)
      | otherwise = do
          first <- timeout (ceiling (bound * 1000000)) (atomically (readTQueue queue))
          rest <- atomically (flushTQueue queue)
          pure (maybe rest (: rest) first)

    holdBound :: Maybe ToolCall -> Double
    holdBound mCall =
      minimum
        ( [600]
            <> maybe [] (pure . fromIntegral) (maxWaitSeconds declared)
            <> maybe [] (maybe [] pure . timeoutArgument) mCall
        )

    startWorker tc complete =
      Exception.mask_ $ do
        tid <- forkIOWithUnmask $ \unmask -> do
          result <- trySync (unmask complete)
          let final = either (toolResultErrorText . Text.pack . Exception.displayException) id result
          atomically (writeTQueue queue (tc, final))
        atomicModifyIORef' workersRef (\ws -> ((tc, tid) : ws, ()))

callId :: ToolCall -> Text
callId ToolCall {id_ = i} = i

withProgress :: ToolProgress -> ToolResult -> ToolResult
withProgress p (ToolResult blocks err _) = ToolResult blocks err p

-- | The @timeout_seconds@ argument of a @wait@ call, when it is a
-- non-negative number.
timeoutArgument :: ToolCall -> Maybe Double
timeoutArgument ToolCall {arguments = Aeson.Object o}
  | Just (Aeson.Number n) <- KeyMap.lookup "timeout_seconds" o = Just (max 0 (realToFrac n))
timeoutArgument _ = Nothing

safeAsyncDispatch :: (ToolCall -> IO AsyncDispatch) -> ToolCall -> IO AsyncDispatch
safeAsyncDispatch dispatcher tc = do
  result <- trySync (dispatcher tc)
  case result of
    Right ok -> pure ok
    Left e -> pure (DispatchFinished (toolResultErrorText (Text.pack (Exception.displayException e))))

-- | One-shot text completion through the global registry. Throws the
-- 'Baikai.Error.BaikaiError' when the response is error-shaped.
completeText :: Model -> Text -> IO Text
completeText model prompt = do
  resp <- completeRequest model (contextOf [user prompt]) emptyOptions
  case responseError resp of
    Just err -> Exception.throwIO err
    Nothing -> pure (flattenAssistantText (flattenAssistantBlocks resp))

safeDispatcher :: (ToolCall -> IO ToolResult) -> ToolCall -> IO ToolResult
safeDispatcher dispatcher tc = do
  result <- trySync (dispatcher tc)
  case result of
    Right ok -> pure ok
    Left e -> pure (toolResultErrorText (Text.pack (Exception.displayException e)))

trySync :: IO a -> IO (Either Exception.SomeException a)
trySync action = do
  result <- Exception.try action
  case result of
    Left e
      | Just (Exception.SomeAsyncException _) <-
          (Exception.fromException e :: Maybe Exception.SomeAsyncException) ->
          Exception.throwIO e
      | otherwise -> pure (Left e)
    Right a -> pure (Right a)

responseStopReason :: Response -> StopReason
responseStopReason Response {message = AssistantPayload {stopReason = sr}} = sr

responseToolCalls :: Response -> Vector.Vector ToolCall
responseToolCalls Response {message = AssistantPayload {content = blocks}} =
  Vector.mapMaybe toolCallOf blocks
  where
    toolCallOf (AssistantToolCall tc) = Just tc
    toolCallOf _ = Nothing
