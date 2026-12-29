import 'dart:async';
import 'dart:isolate';

import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

import 'blind_token_filter.dart';
import 'context_gloss_ports.dart';
import 'language_blind_adapter.dart';

/// Default forward priority window size computed immediately after Seek or
/// entering playback (`currentCue + next 20 cues` = up to 21 cues, ADR-0009).
const int kBlindGlossForwardWindowCueCount = 20;

/// Debug name assigned to the background pre-analysis worker Isolate.
const String kBlindGlossWorkerIsolateName = 'echo_blind_gloss_worker';

/// Pure cue tokenization callback producing exact UTF-16 spans.
typedef CueGlossTokenizer = List<CueTokenInput> Function(String cueText);

/// Language-scoped pure lemmatizer callback used when batch-loading
/// `personal_familiarity` so non-English libraries never invoke English rules.
typedef PreAnalysisLemmatizer = String Function(
  String surface, {
  StudyLibraryId? studyLanguage,
  String? pos,
});

/// Reads per-library `personal_familiarity` entries for canonical lemmas.
typedef FamiliarityMapLookup
    = Future<Result<Map<String, PersonalFamiliarityState>, EchoError>> Function(
  StudyLibraryId libraryId,
  Iterable<String> lemmas,
);

/// Reads cue IDs already stored in `cue_gloss_cache` for a 6-tuple revision.
typedef CachedCueIdsLookup = Future<Result<Set<String>, EchoError>> Function(
  StudyLibraryId libraryId,
  SubtitleRevision revision,
);

/// Reads a single cached snapshot for an exact 6-tuple revision.
typedef CachedCueSnapshotReader = Future<Result<CueGlossSnapshot?, EchoError>>
    Function(
  StudyLibraryId libraryId,
  SubtitleRevision revision,
  String cueId,
);

/// Writes a computed snapshot with optional D24 and live-subtitle verification.
typedef CachedCueSnapshotWriter = Future<Result<void, EchoError>> Function(
  StudyLibraryId libraryId,
  CueGlossSnapshot snapshot, {
  MediaTaskExpectation? expectation,
  bool verifyLiveSubtitle,
  String subtitleCefrLevel,
});

/// Deletes cached snapshots matching a single 6-tuple revision.
typedef CachedRevisionInvalidator = Future<Result<int, EchoError>> Function(
  StudyLibraryId libraryId,
  SubtitleRevision revision,
);

/// Returns the caller's live 6-tuple revision right before committing a cue.
typedef CurrentRevisionResolver = Future<SubtitleRevision?> Function();

/// Pure top-level or static factory executed strictly inside a background
/// Isolate to construct an isolated [ContextGlossPort] from sendable [config].
typedef ContextGlossIsolateFactory<C> = ContextGlossPort Function(C config);

/// Single cue descriptor passed into [PreAnalysisTrackInput].
@immutable
final class PreAnalysisCueInput {
  const PreAnalysisCueInput({
    required this.cueId,
    required this.cueIndex,
    required this.text,
  });

  final String cueId;
  final int cueIndex;
  final String text;
}

/// Complete track input submitted to [BlindGlossPreAnalyzer].
@immutable
final class PreAnalysisTrackInput {
  PreAnalysisTrackInput({
    required this.subtitleRevision,
    required this.userLevel,
    required List<PreAnalysisCueInput> cues,
    this.expectation,
    this.verifyLiveSubtitle = false,
    this.subtitleCefrLevel = 'B1',
  }) : cues = List<PreAnalysisCueInput>.unmodifiable(cues);

  final SubtitleRevision subtitleRevision;
  final ObjectiveCefrLevel userLevel;
  final List<PreAnalysisCueInput> cues;
  final MediaTaskExpectation? expectation;
  final bool verifyLiveSubtitle;
  final String subtitleCefrLevel;
}

/// Summary emitted when a pre-analysis task finishes, cancels, or goes stale.
@immutable
final class PreAnalysisRunSummary {
  const PreAnalysisRunSummary({
    required this.subtitleRevision,
    required this.totalCues,
    required this.computedCues,
    required this.skippedCachedCues,
    required this.discardedLateCues,
    required this.cancelled,
    required this.staleInvalidated,
  });

  final SubtitleRevision subtitleRevision;
  final int totalCues;
  final int computedCues;
  final int skippedCachedCues;
  final int discardedLateCues;
  final bool cancelled;
  final bool staleInvalidated;
}

/// Computes the deterministic cue visitation order for two-tier scheduling:
/// - `focusCueIndex == null`: sequential full-track order `[0 .. totalCues - 1]`.
/// - `focusCueIndex != null`: clamped priority window
///   `[focus .. min(last, focus + forwardWindowCount)]`, followed by remaining
///   cues ahead of the window, then cues before `focus`.
List<int> buildPreAnalysisOrder({
  required int totalCues,
  required int? focusCueIndex,
  int forwardWindowCount = kBlindGlossForwardWindowCueCount,
}) {
  if (totalCues <= 0) return const <int>[];
  if (focusCueIndex == null) {
    return List<int>.generate(totalCues, (i) => i, growable: false);
  }
  final safeForward = forwardWindowCount < 0 ? 0 : forwardWindowCount;
  final start = focusCueIndex < 0
      ? 0
      : (focusCueIndex >= totalCues ? totalCues - 1 : focusCueIndex);
  final rawWindowEnd = start + safeForward;
  final windowEnd = rawWindowEnd >= totalCues ? totalCues - 1 : rawWindowEnd;

  final order = <int>[];
  for (var i = start; i <= windowEnd; i++) {
    order.add(i);
  }
  for (var i = windowEnd + 1; i < totalCues; i++) {
    order.add(i);
  }
  for (var i = 0; i < start; i++) {
    order.add(i);
  }
  return List<int>.unmodifiable(order);
}

final RegExp _cueTokenPattern = RegExp(
  r"\[[^\]]+\]|\([^)]+\)|<[^>]+>|\{[^}]+\}|♪[^♪]+♪|♫[^♫]+♫|\*[^*]+\*|[\p{L}\p{N}]+(?:['\u2019][\p{L}\p{N}]+)*",
  unicode: true,
);

/// Pure-Dart default cue tokenizer preserving SFX tags, contractions, case,
/// exact UTF-16 half-open spans, and per-normalized-surface occurrence indices.
List<CueTokenInput> defaultTokenizeCue(String cueText) {
  if (cueText.trim().isEmpty) return const <CueTokenInput>[];

  final tokens = <CueTokenInput>[];
  final occurrenceCounts = <String, int>{};
  var tokenIndex = 0;

  for (final match in _cueTokenPattern.allMatches(cueText)) {
    final surface = match.group(0);
    if (surface == null || surface.isEmpty) continue;
    final spanRes = Utf16Span.create(start: match.start, end: match.end);
    if (spanRes.isErr) continue;

    final normalizedKey = BlindTokenFilter.normalizeTokenSurface(surface);
    final occKey = normalizedKey.isEmpty ? surface : normalizedKey;
    final occIndex = occurrenceCounts[occKey] ?? 0;
    occurrenceCounts[occKey] = occIndex + 1;

    final tokenRes = CueTokenInput.create(
      tokenIndex: tokenIndex,
      occurrenceIndex: occIndex,
      surface: surface,
      utf16Span: spanRes.valueOrNull!,
    );
    if (tokenRes.isOk) {
      tokens.add(tokenRes.valueOrNull!);
      tokenIndex++;
    }
  }
  return List<CueTokenInput>.unmodifiable(tokens);
}

/// Pure-Dart seam executing individual cue gloss requests off the main UI
/// Isolate with immediate preemption support.
abstract interface class CueGlossBatchExecutor {
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  });

  /// Interrupts or kills any in-flight work immediately on Seek or invalidation.
  Future<void> abortInFlight([String? reason]);

  Future<void> dispose();
}

/// Fail-closed executor used when no certified semantic resource pack or
/// worker factory is installed (strict blanking, zero fallback, ADR-0009).
final class UnavailableCueGlossBatchExecutor implements CueGlossBatchExecutor {
  const UnavailableCueGlossBatchExecutor();

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async {
    if (cancelToken?.isCancelled == true) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss analysis cancelled',
        ),
      );
    }
    return Err<CueGlossSnapshot, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message:
            'No semantic pre-analysis worker installed for "${request.subtitleRevision.studyLanguage.value}"',
        cause: ResourceUnavailableReason.tierUnavailable,
      ),
    );
  }

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

/// Asynchronous in-process [CueGlossBatchExecutor] delegating to a
/// [ContextGlossPort] off the current frame via `Future.microtask` with
/// cooperative [CancelToken] cancellation (used when a host wires an in-memory
/// or custom [BasicLexiconGlossPort] that cannot be opened by path inside a
/// separate Isolate).
final class InProcessCueGlossExecutor implements CueGlossBatchExecutor {
  InProcessCueGlossExecutor(this._port);

  final ContextGlossPort _port;
  bool _disposed = false;
  int _epoch = 0;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async {
    if (_disposed || cancelToken?.isCancelled == true) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss analysis cancelled',
        ),
      );
    }
    final entryEpoch = _epoch;
    await Future<void>.delayed(Duration.zero);
    if (_disposed || entryEpoch != _epoch || cancelToken?.isCancelled == true) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss analysis cancelled',
        ),
      );
    }
    final res = await _port.analyzeCue(request, cancelToken: cancelToken);
    if (_disposed || entryEpoch != _epoch || cancelToken?.isCancelled == true) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss analysis cancelled after completion',
        ),
      );
    }
    return res;
  }

  @override
  Future<void> abortInFlight([String? reason]) async {
    _epoch++;
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _epoch++;
  }
}

// ---------------------------------------------------------------------------
// Background Isolate worker protocol (sendable pure values only)
// ---------------------------------------------------------------------------

final class _IsolateLaunchArgs<C> {
  const _IsolateLaunchArgs({
    required this.replyPort,
    required this.factory,
    required this.config,
  });

  final SendPort replyPort;
  final ContextGlossIsolateFactory<C> factory;
  final C config;
}

final class _IsolateReadyMsg {
  const _IsolateReadyMsg(this.commandPort);

  final SendPort commandPort;
}

final class _IsolateInitErrorMsg {
  const _IsolateInitErrorMsg(this.message);

  final String message;
}

final class _IsolateRunCmd {
  const _IsolateRunCmd({
    required this.jobId,
    required this.request,
  });

  final int jobId;
  final CueGlossRequest request;
}

final class _IsolateCancelCmd {
  const _IsolateCancelCmd({
    required this.jobId,
    this.reason,
  });

  final int jobId;
  final String? reason;
}

final class _IsolateShutdownCmd {
  const _IsolateShutdownCmd();
}

final class _IsolateResultMsg {
  const _IsolateResultMsg({
    required this.jobId,
    required this.result,
  });

  final int jobId;
  final Result<CueGlossSnapshot, EchoError> result;
}

Object? _sanitizeErrorCause(Object? cause) {
  if (cause == null ||
      cause is String ||
      cause is num ||
      cause is bool ||
      cause is ResourceUnavailableReason) {
    return cause;
  }
  return cause.toString();
}

EchoError _sanitizeEchoError(EchoError err) => EchoError(
      code: err.code,
      message: err.message,
      cause: _sanitizeErrorCause(err.cause),
    );

void _cueGlossIsolateEntrypoint<C>(_IsolateLaunchArgs<C> args) {
  final ContextGlossPort port;
  try {
    port = args.factory(args.config);
  } catch (e) {
    args.replyPort.send(
      _IsolateInitErrorMsg('Blind gloss worker init failed: $e'),
    );
    return;
  }

  final commandPort = ReceivePort();
  final activeTokens = <int, CancelToken>{};
  final cancelledBeforeRun = <int>{};
  args.replyPort.send(_IsolateReadyMsg(commandPort.sendPort));

  commandPort.listen((Object? message) {
    if (message is _IsolateShutdownCmd) {
      for (final token in activeTokens.values.toList(growable: false)) {
        token.cancel('worker_shutdown');
      }
      activeTokens.clear();
      commandPort.close();
      return;
    }

    if (message is _IsolateCancelCmd) {
      final token = activeTokens.remove(message.jobId);
      if (token != null) {
        token.cancel(message.reason);
      } else {
        cancelledBeforeRun.add(message.jobId);
      }
      return;
    }

    if (message is _IsolateRunCmd) {
      if (cancelledBeforeRun.remove(message.jobId)) {
        args.replyPort.send(
          _IsolateResultMsg(
            jobId: message.jobId,
            result: const Err<CueGlossSnapshot, EchoError>(
              EchoError(
                code: EchoErrorCode.cancelled,
                message: 'Blind gloss job cancelled before start',
              ),
            ),
          ),
        );
        return;
      }

      final token = CancelToken();
      activeTokens[message.jobId] = token;
      unawaited(() async {
        Result<CueGlossSnapshot, EchoError> out;
        try {
          final raw = await port.analyzeCue(
            message.request,
            cancelToken: token,
          );
          out = raw.fold(
            onOk: Ok<CueGlossSnapshot, EchoError>.new,
            onErr: (err) =>
                Err<CueGlossSnapshot, EchoError>(_sanitizeEchoError(err)),
          );
        } catch (e) {
          out = Err<CueGlossSnapshot, EchoError>(
            EchoError(
              code: EchoErrorCode.unknown,
              message: 'Blind gloss worker threw during cue analysis: $e',
              cause: e.toString(),
            ),
          );
        } finally {
          activeTokens.remove(message.jobId);
        }
        args.replyPort.send(
          _IsolateResultMsg(
            jobId: message.jobId,
            result: out,
          ),
        );
      }());
    }
  });
}

final class _SpawnedWorker {
  _SpawnedWorker({
    required this.isolate,
    required this.commandPort,
    required this.replyPort,
    required this.errorPort,
    required this.exitPort,
  });

  final Isolate isolate;
  final SendPort commandPort;
  final ReceivePort replyPort;
  final ReceivePort errorPort;
  final ReceivePort exitPort;
  bool closed = false;

  void closePorts() {
    if (closed) return;
    closed = true;
    replyPort.close();
    errorPort.close();
    exitPort.close();
  }
}

/// Executes cue analysis on a real background Dart [Isolate] with immediate
/// cancellation and preemption killing for unresponsive work (ADR-0009).
final class IsolateCueGlossExecutor<C> implements CueGlossBatchExecutor {
  IsolateCueGlossExecutor({
    required ContextGlossIsolateFactory<C> factory,
    required C config,
    this.debugName = kBlindGlossWorkerIsolateName,
  })  : _factory = factory,
        _config = config;

  final ContextGlossIsolateFactory<C> _factory;
  final C _config;
  final String debugName;

  _SpawnedWorker? _worker;
  Future<_SpawnedWorker>? _spawning;
  int _nextJobId = 1;
  int _spawnEpoch = 0;
  bool _disposed = false;
  final Map<int, Completer<Result<CueGlossSnapshot, EchoError>>> _pending =
      <int, Completer<Result<CueGlossSnapshot, EchoError>>>{};

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async {
    if (_disposed) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss isolate executor disposed',
        ),
      );
    }
    if (cancelToken?.isCancelled == true) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss cue analysis cancelled before dispatch',
        ),
      );
    }

    final epochAtEntry = _spawnEpoch;
    final _SpawnedWorker worker;
    try {
      worker = await _ensureWorker();
    } on EchoError catch (e) {
      return Err<CueGlossSnapshot, EchoError>(e);
    } catch (e) {
      return Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Failed to start blind gloss worker isolate: $e',
          cause: e.toString(),
        ),
      );
    }

    if (_disposed ||
        epochAtEntry != _spawnEpoch ||
        cancelToken?.isCancelled == true ||
        worker.closed ||
        !identical(_worker, worker)) {
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss cue analysis cancelled before send',
        ),
      );
    }

    final jobId = _nextJobId++;
    final completer = Completer<Result<CueGlossSnapshot, EchoError>>();
    _pending[jobId] = completer;

    void onCancel() {
      final pending = _pending.remove(jobId);
      if (pending != null && !pending.isCompleted) {
        pending.complete(
          Err<CueGlossSnapshot, EchoError>(
            EchoError(
              code: EchoErrorCode.cancelled,
              message: cancelToken?.reason ?? 'Blind gloss cue cancelled',
            ),
          ),
        );
      }
      if (!worker.closed) {
        worker.commandPort.send(
          _IsolateCancelCmd(jobId: jobId, reason: cancelToken?.reason),
        );
      }
    }

    cancelToken?.addListener(onCancel);
    try {
      worker.commandPort.send(_IsolateRunCmd(jobId: jobId, request: request));
      final res = await completer.future;
      if (cancelToken?.isCancelled == true || _disposed) {
        return const Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: 'Blind gloss cue cancelled after completion',
          ),
        );
      }
      return res;
    } finally {
      cancelToken?.removeListener(onCancel);
      _pending.remove(jobId);
    }
  }

  @override
  Future<void> abortInFlight([String? reason]) async {
    _spawnEpoch++;
    _spawning = null;
    final cancelErr = Err<CueGlossSnapshot, EchoError>(
      EchoError(
        code: EchoErrorCode.cancelled,
        message: reason ?? 'Blind gloss worker aborted',
      ),
    );
    _failAllPending(cancelErr);

    final victim = _worker;
    _worker = null;
    if (victim != null) {
      if (!victim.closed) {
        try {
          victim.commandPort.send(const _IsolateShutdownCmd());
        } catch (_) {
          // Best effort before immediate kill.
        }
      }
      victim.isolate.kill(priority: Isolate.immediate);
      victim.closePorts();
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await abortInFlight('executor_disposed');
  }

  Future<_SpawnedWorker> _ensureWorker() async {
    final existing = _worker;
    if (existing != null && !existing.closed) {
      return existing;
    }
    final inflight = _spawning;
    if (inflight != null) {
      return inflight;
    }
    final future = _spawnWorker(_spawnEpoch);
    _spawning = future;
    try {
      return await future;
    } finally {
      if (identical(_spawning, future)) {
        _spawning = null;
      }
    }
  }

  Future<_SpawnedWorker> _spawnWorker(int expectedEpoch) async {
    final replyPort = ReceivePort();
    final errorPort = ReceivePort();
    final exitPort = ReceivePort();
    final readyCompleter = Completer<SendPort>();

    Isolate? isolate;
    _SpawnedWorker? workerRef;

    void handleFatal(EchoError err) {
      if (!readyCompleter.isCompleted) {
        readyCompleter.completeError(err);
      }
      if (workerRef != null) {
        if (identical(_worker, workerRef)) {
          _worker = null;
          _failAllPending(Err<CueGlossSnapshot, EchoError>(err));
        }
        workerRef.closePorts();
      } else {
        replyPort.close();
        errorPort.close();
        exitPort.close();
      }
    }

    replyPort.listen((Object? message) {
      if (message is _IsolateReadyMsg) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.complete(message.commandPort);
        }
        return;
      }
      if (message is _IsolateInitErrorMsg) {
        handleFatal(
          EchoError(
            code: EchoErrorCode.unknown,
            message: message.message,
          ),
        );
        return;
      }
      if (message is _IsolateResultMsg) {
        final pending = _pending.remove(message.jobId);
        if (pending != null && !pending.isCompleted) {
          pending.complete(message.result);
        }
      }
    });

    errorPort.listen((Object? message) {
      handleFatal(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Blind gloss worker isolate error: $message',
        ),
      );
    });

    exitPort.listen((Object? _) {
      if (workerRef != null && !workerRef.closed) {
        handleFatal(
          const EchoError(
            code: EchoErrorCode.unknown,
            message: 'Blind gloss worker isolate exited unexpectedly',
          ),
        );
      } else if (!readyCompleter.isCompleted) {
        readyCompleter.completeError(
          const EchoError(
            code: EchoErrorCode.unknown,
            message: 'Blind gloss worker isolate exited before ready',
          ),
        );
        replyPort.close();
        errorPort.close();
        exitPort.close();
      }
    });

    try {
      isolate = await Isolate.spawn<_IsolateLaunchArgs<C>>(
        _cueGlossIsolateEntrypoint<C>,
        _IsolateLaunchArgs<C>(
          replyPort: replyPort.sendPort,
          factory: _factory,
          config: _config,
        ),
        debugName: debugName,
        onError: errorPort.sendPort,
        onExit: exitPort.sendPort,
      );
      final commandPort = await readyCompleter.future;
      final worker = _SpawnedWorker(
        isolate: isolate,
        commandPort: commandPort,
        replyPort: replyPort,
        errorPort: errorPort,
        exitPort: exitPort,
      );
      workerRef = worker;

      if (_disposed || expectedEpoch != _spawnEpoch) {
        try {
          commandPort.send(const _IsolateShutdownCmd());
        } catch (_) {}
        isolate.kill(priority: Isolate.immediate);
        worker.closePorts();
        throw const EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Blind gloss worker spawn superseded before use',
        );
      }
      _worker = worker;
      return worker;
    } catch (e) {
      if (workerRef == null) {
        isolate?.kill(priority: Isolate.immediate);
        replyPort.close();
        errorPort.close();
        exitPort.close();
      }
      rethrow;
    }
  }

  void _failAllPending(Err<CueGlossSnapshot, EchoError> err) {
    final pending = _pending.values.toList(growable: false);
    _pending.clear();
    for (final completer in pending) {
      if (!completer.isCompleted) {
        completer.complete(err);
      }
    }
  }
}

// ---------------------------------------------------------------------------
// Two-tier pre-analysis orchestrator (ADR-0009)
// ---------------------------------------------------------------------------

final class _ActiveRun {
  _ActiveRun({
    required this.generation,
    required this.revision,
    required this.token,
  });

  final int generation;
  final SubtitleRevision revision;
  final CancelToken token;
  bool purgeIfLateWrite = false;
}

/// Orchestrates non-blocking two-tier background blind-gloss pre-analysis
/// keyed strictly by the 6-tuple [SubtitleRevision] (ADR-0009).
///
/// Guarantees:
/// - Full-track low-priority background pre-analysis on import/track bind.
/// - Immediate `CancelToken` preemption on Seek prioritizing current cue + next
///   20 cues, then resuming remaining uncomputed cues.
/// - Strict blanking (`null`) whenever unready, cancelled, unavailable, or
///   revision-mismatched (zero fallback to manual dictionary or stale cache).
/// - Pre-commit and post-commit late-write guards plus D24 writeback hook.
final class BlindGlossPreAnalyzer {
  BlindGlossPreAnalyzer({
    required this.packPort,
    required this.executor,
    this.basicLexiconPort,
    this.adapterRegistry,
    this.tokenizer = defaultTokenizeCue,
    this.lemmatizer,
    this.familiarityLookup,
    this.writeSnapshot,
    this.readSnapshot,
    this.listCachedCueIds,
    this.deleteByRevision,
    this.currentRevisionResolver,
    this.onWarning,
    this.onEnhancedHealthDegraded,
  });

  final LanguageResourcePackPort packPort;
  final CueGlossBatchExecutor executor;
  final BasicLexiconGlossPort? basicLexiconPort;
  final LanguageBlindAdapterRegistry? adapterRegistry;
  final CueGlossTokenizer tokenizer;
  final PreAnalysisLemmatizer? lemmatizer;
  final FamiliarityMapLookup? familiarityLookup;
  final CachedCueSnapshotWriter? writeSnapshot;
  final CachedCueSnapshotReader? readSnapshot;
  final CachedCueIdsLookup? listCachedCueIds;
  final CachedRevisionInvalidator? deleteByRevision;
  final CurrentRevisionResolver? currentRevisionResolver;
  final void Function(String message, Object? cause)? onWarning;
  final void Function(
          StudyLibraryId studyLanguage, String? enhancedPackVersion)?
      onEnhancedHealthDegraded;

  SubtitleRevision? _activeRevision;
  int _generation = 0;
  _ActiveRun? _activeRun;
  final Map<String, CueGlossSnapshot> _readyByCueId =
      <String, CueGlossSnapshot>{};
  bool _disposed = false;
  String? _glossRevision;
  BlindGlossRunStatus _runStatus = BlindGlossRunStatus.idle;
  int _hydratedCount = 0;
  int _recomputedCount = 0;
  int _failedCount = 0;
  EchoErrorCode? _lastErrorCode;

  /// Current active 6-tuple revision, or `null` when cleared/unavailable.
  SubtitleRevision? get activeRevision => _activeRevision;

  /// Current run's [CancelToken], if any.
  CancelToken? get activeCancelToken => _activeRun?.token;

  /// Lightweight read-only runtime summary exported in diagnostic logs
  /// (zero UI toggles, Ref #315).
  BlindGlossDiagnosticSummary get diagnosticSummary =>
      BlindGlossDiagnosticSummary(
        glossRevision: _glossRevision,
        status: _runStatus,
        hydrated: _hydratedCount,
        recomputed: _recomputedCount,
        failed: _failedCount,
        lastErrorCode: _lastErrorCode,
      );

  String _diagnosticRevisionOf(SubtitleRevision revision) {
    final packVersion = revision.activeResourcePackVersion?.trim();
    if (packVersion != null && packVersion.isNotEmpty) {
      return packVersion;
    }
    return revision.canonicalKey;
  }

  void _resetDiagnosticsForRevision(SubtitleRevision revision) {
    _glossRevision = _diagnosticRevisionOf(revision);
    _hydratedCount = 0;
    _recomputedCount = 0;
    _failedCount = 0;
    _lastErrorCode = null;
  }

  void _recordDiagnosticFailure(EchoError error) {
    _failedCount++;
    _lastErrorCode = error.code;
  }

  /// Synchronously returns an exact-revision ready snapshot, or `null` (blank).
  CueGlossSnapshot? getReadySnapshot(
    SubtitleRevision requestedRevision,
    String cueId,
  ) {
    if (_disposed || _activeRevision != requestedRevision) return null;
    final snapshot = _readyByCueId[cueId];
    if (snapshot == null ||
        snapshot.subtitleRevision != requestedRevision ||
        snapshot.cueId != cueId) {
      return null;
    }
    return snapshot;
  }

  /// Reads from in-memory ready cache or persisted `cue_gloss_cache` strictly
  /// matching the active 6-tuple [requestedRevision]; returns `Ok(null)` when
  /// inactive, unready, or mismatched (ADR-0009 fail-closed blanking).
  Future<Result<CueGlossSnapshot?, EchoError>> readCachedOrBlank(
    SubtitleRevision requestedRevision,
    String cueId,
  ) async {
    final memHit = getReadySnapshot(requestedRevision, cueId);
    if (memHit != null) {
      return Ok<CueGlossSnapshot?, EchoError>(memHit);
    }
    final reader = readSnapshot;
    if (reader == null || _disposed || _activeRevision != requestedRevision) {
      return const Ok<CueGlossSnapshot?, EchoError>(null);
    }
    final generationAtStart = _generation;
    final res = await reader(
      requestedRevision.studyLanguage,
      requestedRevision,
      cueId,
    );
    if (res.isErr) {
      if (!_disposed &&
          generationAtStart == _generation &&
          _activeRevision == requestedRevision) {
        _recordDiagnosticFailure(res.errorOrNull!);
      }
      return res;
    }
    final loaded = res.valueOrNull;
    if (loaded == null ||
        _disposed ||
        generationAtStart != _generation ||
        _activeRevision != requestedRevision ||
        loaded.subtitleRevision != requestedRevision ||
        loaded.cueId != cueId) {
      return const Ok<CueGlossSnapshot?, EchoError>(null);
    }
    _readyByCueId[cueId] = loaded;
    _hydratedCount++;
    return Ok<CueGlossSnapshot?, EchoError>(loaded);
  }

  /// Starts low-priority full-track background pre-analysis.
  TaskHandle<PreAnalysisRunSummary> startFullTrack(
    PreAnalysisTrackInput track, {
    CancelToken? externalCancelToken,
  }) {
    return _scheduleRun(
      track: track,
      focusCueIndex: null,
      forwardWindowCount: kBlindGlossForwardWindowCueCount,
      cancelReason: 'superseded_by_full_track',
      externalCancelToken: externalCancelToken,
    );
  }

  /// Immediately cancels any prior window and prioritizes
  /// `currentCueIndex .. currentCueIndex + forwardWindowCount`, then resumes
  /// remaining uncomputed cues for the same track revision.
  TaskHandle<PreAnalysisRunSummary> prioritizeSeek(
    PreAnalysisTrackInput track, {
    required int currentCueIndex,
    int forwardWindowCount = kBlindGlossForwardWindowCueCount,
    CancelToken? externalCancelToken,
  }) {
    return _scheduleRun(
      track: track,
      focusCueIndex: currentCueIndex,
      forwardWindowCount: forwardWindowCount,
      cancelReason: 'preempted_by_seek',
      externalCancelToken: externalCancelToken,
    );
  }

  /// Cancels active work and immediately invalidates in-memory (and optionally
  /// persisted) snapshots for [revision].
  Future<Result<int, EchoError>> invalidateRevision({
    SubtitleRevision? revision,
    bool purgeCache = true,
  }) async {
    _generation++;
    final prevRun = _activeRun;
    _activeRun = null;
    if (_runStatus == BlindGlossRunStatus.running) {
      _runStatus = BlindGlossRunStatus.cancelled;
    }
    if (prevRun != null) {
      if (purgeCache && (revision == null || prevRun.revision == revision)) {
        prevRun.purgeIfLateWrite = true;
      }
      prevRun.token.cancel('revision_invalidated');
    }

    if (revision == null || _activeRevision == revision) {
      _readyByCueId.clear();
      _activeRevision = null;
    }

    final abortFuture = executor.abortInFlight('revision_invalidated');
    await abortFuture;

    if (purgeCache && revision != null && deleteByRevision != null) {
      return deleteByRevision!(revision.studyLanguage, revision);
    }
    return const Ok<int, EchoError>(0);
  }

  /// Cancels the active run and aborts in-flight worker execution.
  Future<void> cancel([String? reason]) async {
    _generation++;
    final prevRun = _activeRun;
    _activeRun = null;
    if (_runStatus == BlindGlossRunStatus.running) {
      _runStatus = BlindGlossRunStatus.cancelled;
    }
    prevRun?.token.cancel(reason ?? 'cancelled');
    final abortFuture = executor.abortInFlight(reason ?? 'cancelled');
    await abortFuture;
  }

  /// Releases all resources, cancels active work, and kills the worker Isolate.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    final prevRun = _activeRun;
    _activeRun = null;
    if (_runStatus == BlindGlossRunStatus.running) {
      _runStatus = BlindGlossRunStatus.cancelled;
    }
    prevRun?.token.cancel('disposed');
    _readyByCueId.clear();
    _activeRevision = null;
    await executor.dispose();
  }

  TaskHandle<PreAnalysisRunSummary> _scheduleRun({
    required PreAnalysisTrackInput track,
    required int? focusCueIndex,
    required int forwardWindowCount,
    required String cancelReason,
    required CancelToken? externalCancelToken,
  }) {
    final prevRun = _activeRun;
    final prevRevision = _activeRevision;
    final nextRevision = track.subtitleRevision;

    // Synchronously invalidate previous token, generation, and stale memory cache.
    _generation++;
    final generation = _generation;

    SubtitleRevision? staleSameMediaToPurge;
    if (prevRevision != nextRevision) {
      _readyByCueId.clear();
      if (prevRevision != null &&
          prevRevision.studyLanguage == nextRevision.studyLanguage &&
          prevRevision.mediaId == nextRevision.mediaId) {
        staleSameMediaToPurge = prevRevision;
        if (prevRun != null && prevRun.revision == prevRevision) {
          prevRun.purgeIfLateWrite = true;
        }
      }
      _activeRevision = nextRevision;
      _resetDiagnosticsForRevision(nextRevision);
    } else {
      _glossRevision ??= _diagnosticRevisionOf(nextRevision);
    }
    _runStatus = BlindGlossRunStatus.running;
    prevRun?.token.cancel(cancelReason);

    final token = CancelToken();
    final run = _ActiveRun(
      generation: generation,
      revision: nextRevision,
      token: token,
    );
    _activeRun = run;

    void forwardExternalCancel() {
      token.cancel(externalCancelToken?.reason ?? 'external_cancel');
    }

    if (externalCancelToken != null) {
      if (externalCancelToken.isCancelled) {
        token.cancel(externalCancelToken.reason ?? 'external_cancel');
      } else {
        externalCancelToken.addListener(forwardExternalCancel);
      }
    }

    final abortFuture =
        _disposed ? Future<void>.value() : executor.abortInFlight(cancelReason);

    final progressController = StreamController<TaskProgress>.broadcast();
    final resultCompleter =
        Completer<Result<PreAnalysisRunSummary, EchoError>>();

    unawaited(
      _executeRun(
        run: run,
        track: track,
        focusCueIndex: focusCueIndex,
        forwardWindowCount: forwardWindowCount,
        abortBeforeStart: abortFuture,
        staleSameMediaToPurge: staleSameMediaToPurge,
        progressController: progressController,
        resultCompleter: resultCompleter,
      ).whenComplete(() {
        externalCancelToken?.removeListener(forwardExternalCancel);
        if (!progressController.isClosed) {
          unawaited(progressController.close());
        }
      }),
    );

    return TaskHandle<PreAnalysisRunSummary>(
      progress: progressController.stream,
      result: resultCompleter.future,
      cancelToken: token,
    );
  }

  Future<void> _safePurgeRevision(SubtitleRevision revision) async {
    final invalidator = deleteByRevision;
    if (invalidator == null) return;
    try {
      final res = await invalidator(revision.studyLanguage, revision);
      if (res.isErr) {
        onWarning?.call(
          'Failed to purge stale cue_gloss_cache revision '
          '(${revision.mediaId}): ${res.errorOrNull!.message}',
          res.errorOrNull!.cause,
        );
      }
    } catch (error) {
      onWarning?.call(
        'Unexpected error purging stale cue_gloss_cache revision '
        '(${revision.mediaId})',
        error,
      );
    }
  }

  bool _isStale(_ActiveRun run) =>
      _disposed ||
      run.generation != _generation ||
      run.token.isCancelled ||
      _activeRevision != run.revision;

  Future<void> _executeRun({
    required _ActiveRun run,
    required PreAnalysisTrackInput track,
    required int? focusCueIndex,
    required int forwardWindowCount,
    required Future<void> abortBeforeStart,
    required SubtitleRevision? staleSameMediaToPurge,
    required StreamController<TaskProgress> progressController,
    required Completer<Result<PreAnalysisRunSummary, EchoError>>
        resultCompleter,
  }) async {
    final rev = run.revision;
    final token = run.token;
    final total = track.cues.length;
    var computedCues = 0;
    var skippedCachedCues = 0;
    var discardedLateCues = 0;
    var processed = 0;

    void emitProgress(String message, {bool isDone = false}) {
      if (!progressController.isClosed) {
        progressController.add(
          TaskProgress(
            completed: processed,
            total: total,
            message: message,
            isDone: isDone,
          ),
        );
      }
    }

    Future<void> finish(Result<PreAnalysisRunSummary, EchoError> out) async {
      if (identical(_activeRun, run) && !resultCompleter.isCompleted) {
        if (out.isErr) {
          _runStatus = BlindGlossRunStatus.failed;
          _recordDiagnosticFailure(out.errorOrNull!);
        } else {
          _runStatus = out.valueOrNull!.cancelled
              ? BlindGlossRunStatus.cancelled
              : BlindGlossRunStatus.completed;
        }
      }
      if (!progressController.isClosed) {
        await progressController.close();
      }
      if (!resultCompleter.isCompleted) {
        resultCompleter.complete(out);
      }
    }

    PreAnalysisRunSummary summary({
      bool cancelled = false,
      bool staleInvalidated = false,
    }) =>
        PreAnalysisRunSummary(
          subtitleRevision: rev,
          totalCues: total,
          computedCues: computedCues,
          skippedCachedCues: skippedCachedCues,
          discardedLateCues: discardedLateCues,
          cancelled: cancelled,
          staleInvalidated: staleInvalidated,
        );

    Future<void> finishStale({
      bool countLate = false,
      bool purgeIfFlagged = false,
    }) async {
      if (countLate) discardedLateCues++;
      if (purgeIfFlagged && run.purgeIfLateWrite) {
        await _safePurgeRevision(rev);
      }
      await finish(
        Ok<PreAnalysisRunSummary, EchoError>(summary(cancelled: true)),
      );
    }

    try {
      // Yield one microtask so callers immediately listening to handle.progress
      // receive every emitted event from the start.
      await Future<void>.delayed(Duration.zero);

      if (staleSameMediaToPurge != null) {
        await _safePurgeRevision(staleSameMediaToPurge);
      }

      if (_isStale(run)) {
        await finishStale();
        return;
      }

      await abortBeforeStart;
      if (_isStale(run)) {
        await finishStale();
        return;
      }

      // Verify readiness for the requested execution mode (basic lexicon vs
      // enhanced semantic pack) before spawning any worker Isolate (ADR-0010).
      final requestedMode = GlossCapabilitySnapshot.parseModeFromFingerprint(
        rev.activeResourcePackVersion,
      );
      if (requestedMode == GlossExecutionMode.basic) {
        final basicPort = basicLexiconPort;
        if (basicPort == null) {
          _readyByCueId.clear();
          await finish(
            Err<PreAnalysisRunSummary, EchoError>(
              EchoError(
                code: EchoErrorCode.resourceUnavailable,
                message:
                    'Basic lexicon port is not bound for "${rev.studyLanguage.value}"',
                cause: ResourceUnavailableReason.packMissing,
              ),
            ),
          );
          return;
        }
        final basicRes = await basicPort.inspectBasicLexicon(rev.studyLanguage);
        if (_isStale(run)) {
          await finishStale();
          return;
        }
        if (basicRes.isErr) {
          _readyByCueId.clear();
          await finish(
            Err<PreAnalysisRunSummary, EchoError>(basicRes.errorOrNull!),
          );
          return;
        }
        final basicStatus = basicRes.valueOrNull!;
        if (!basicStatus.isAvailable) {
          _readyByCueId.clear();
          final reason = basicStatus.unavailableReason ??
              ResourceUnavailableReason.packMissing;
          await finish(
            Err<PreAnalysisRunSummary, EchoError>(
              EchoError(
                code: EchoErrorCode.resourceUnavailable,
                message:
                    'Basic lexicon unavailable for "${rev.studyLanguage.value}": '
                    '${reason.dbValue}',
                cause: reason,
              ),
            ),
          );
          return;
        }
      } else {
        final packRes = await packPort.inspectPack(rev.studyLanguage);
        if (_isStale(run)) {
          await finishStale();
          return;
        }
        if (packRes.isErr) {
          _readyByCueId.clear();
          if (requestedMode == GlossExecutionMode.enhanced) {
            onEnhancedHealthDegraded?.call(
              rev.studyLanguage,
              GlossCapabilitySnapshot.parseEnhancedPackVersion(
                rev.activeResourcePackVersion,
              ),
            );
          }
          await finish(
            Err<PreAnalysisRunSummary, EchoError>(packRes.errorOrNull!),
          );
          return;
        }
        final availability = packRes.valueOrNull!;
        if (!availability.isAvailable) {
          _readyByCueId.clear();
          if (requestedMode == GlossExecutionMode.enhanced) {
            onEnhancedHealthDegraded?.call(
              rev.studyLanguage,
              GlossCapabilitySnapshot.parseEnhancedPackVersion(
                rev.activeResourcePackVersion,
              ),
            );
          }
          final reason = availability.unavailableReason ??
              ResourceUnavailableReason.packMissing;
          await finish(
            Err<PreAnalysisRunSummary, EchoError>(
              EchoError(
                code: EchoErrorCode.resourceUnavailable,
                message:
                    'Semantic resource pack unavailable for "${rev.studyLanguage.value}": '
                    '${reason.dbValue}',
                cause: reason,
              ),
            ),
          );
          return;
        }
        if (availability.studyLanguage != rev.studyLanguage ||
            (availability.manifest != null &&
                availability.manifest!.glossLanguage != rev.glossLanguage) ||
            !GlossCapabilitySnapshot.matchesEnhancedPackVersion(
              rev.activeResourcePackVersion,
              availability.version,
            )) {
          _readyByCueId.clear();
          if (requestedMode == GlossExecutionMode.enhanced) {
            onEnhancedHealthDegraded?.call(
              rev.studyLanguage,
              GlossCapabilitySnapshot.parseEnhancedPackVersion(
                rev.activeResourcePackVersion,
              ),
            );
          }
          await finish(
            const Err<PreAnalysisRunSummary, EchoError>(
              EchoError(
                code: EchoErrorCode.staleTarget,
                message:
                    'Active semantic resource pack no longer matches SubtitleRevision',
              ),
            ),
          );
          return;
        }
      }

      if (total == 0) {
        emitProgress('无字幕句需要预分析', isDone: true);
        await finish(Ok<PreAnalysisRunSummary, EchoError>(summary()));
        return;
      }

      final cachedIds = <String>{};
      if (listCachedCueIds != null) {
        final cachedRes = await listCachedCueIds!(rev.studyLanguage, rev);
        if (_isStale(run)) {
          await finishStale();
          return;
        }
        if (cachedRes.isErr) {
          await finish(
            Err<PreAnalysisRunSummary, EchoError>(cachedRes.errorOrNull!),
          );
          return;
        }
        cachedIds.addAll(cachedRes.valueOrNull!);
      }

      final orderedIndices = buildPreAnalysisOrder(
        totalCues: total,
        focusCueIndex: focusCueIndex,
        forwardWindowCount: forwardWindowCount,
      );
      final int priorityLimit;
      if (focusCueIndex == null) {
        priorityLimit = 0;
      } else {
        final safeForward = forwardWindowCount < 0 ? 0 : forwardWindowCount;
        final clampedStart = focusCueIndex < 0
            ? 0
            : (focusCueIndex >= total ? total - 1 : focusCueIndex);
        final rawEnd = clampedStart + safeForward;
        final clampedEnd = rawEnd >= total ? total - 1 : rawEnd;
        priorityLimit = clampedEnd - clampedStart + 1;
      }

      for (var step = 0; step < orderedIndices.length; step++) {
        if (_isStale(run)) {
          await finishStale(countLate: true);
          return;
        }

        final cue = track.cues[orderedIndices[step]];
        final isHighPriority = step < priorityLimit;

        if (cachedIds.contains(cue.cueId)) {
          final existing = _readyByCueId[cue.cueId];
          if (existing != null &&
              existing.subtitleRevision == rev &&
              existing.cueId == cue.cueId) {
            skippedCachedCues++;
            processed++;
            emitProgress('复用已缓存字幕句 ${cue.cueId}');
            continue;
          }
          if (readSnapshot == null) {
            skippedCachedCues++;
            processed++;
            emitProgress('复用已缓存字幕句 ${cue.cueId}');
            continue;
          }
          final readRes =
              await readSnapshot!(rev.studyLanguage, rev, cue.cueId);
          if (_isStale(run)) {
            await finishStale(countLate: true);
            return;
          }
          if (readRes.isOk) {
            final hydrated = readRes.valueOrNull;
            if (hydrated != null &&
                hydrated.subtitleRevision == rev &&
                hydrated.cueId == cue.cueId) {
              _readyByCueId[cue.cueId] = hydrated;
              if (identical(_activeRun, run)) {
                _hydratedCount++;
              }
              skippedCachedCues++;
              processed++;
              emitProgress('复用已缓存字幕句 ${cue.cueId}');
              continue;
            }
            onWarning?.call(
              'Cached cue gloss missing or mismatched for ${cue.cueId}; recomputing',
              hydrated?.subtitleRevision.canonicalKey,
            );
          } else {
            final err = readRes.errorOrNull!;
            if (identical(_activeRun, run)) {
              _recordDiagnosticFailure(err);
            }
            onWarning?.call(
              'Failed to hydrate cached cue gloss ${cue.cueId}; recomputing: ${err.message}',
              err,
            );
          }
          // Fall through to recompute and overwrite corrupted/missing cache.
        }

        final langAdapter = adapterRegistry?.forLanguage(rev.studyLanguage);
        final tokens = langAdapter != null
            ? langAdapter.tokenizeCue(cue.text)
            : tokenizer(cue.text);
        CueGlossSnapshot snapshot;
        if (tokens.isEmpty) {
          final emptyRes = CueGlossSnapshot.create(
            subtitleRevision: rev,
            cueId: cue.cueId,
            entries: const <CueGlossTokenSnapshot>[],
            computedAtMs: DateTime.now().toUtc().millisecondsSinceEpoch,
          );
          if (emptyRes.isErr) {
            await finish(
              Err<PreAnalysisRunSummary, EchoError>(emptyRes.errorOrNull!),
            );
            return;
          }
          snapshot = emptyRes.valueOrNull!;
        } else {
          final familiarityMap = <String, PersonalFamiliarityState>{};
          if (familiarityLookup != null) {
            final lookupKeys = <String>{};
            for (final tok in tokens) {
              final normalized =
                  BlindTokenFilter.normalizeTokenSurface(tok.surface);
              if (normalized.isNotEmpty) {
                lookupKeys.add(normalized);
              }
              final lem = (langAdapter != null
                      ? langAdapter.lemmatize(tok.surface, pos: tok.pos)
                      : lemmatizer?.call(
                          tok.surface,
                          studyLanguage: rev.studyLanguage,
                          pos: tok.pos,
                        ))
                  ?.trim()
                  .toLowerCase();
              if (lem != null && lem.isNotEmpty) {
                lookupKeys.add(lem);
              }
            }
            if (lookupKeys.isNotEmpty) {
              final famRes =
                  await familiarityLookup!(rev.studyLanguage, lookupKeys);
              if (_isStale(run)) {
                await finishStale(countLate: true);
                return;
              }
              if (famRes.isErr) {
                await finish(
                  Err<PreAnalysisRunSummary, EchoError>(famRes.errorOrNull!),
                );
                return;
              }
              familiarityMap.addAll(famRes.valueOrNull!);
            }
          }

          final reqRes = CueGlossRequest.create(
            subtitleRevision: rev,
            cueId: cue.cueId,
            cueText: cue.text,
            userLevel: track.userLevel,
            tokens: tokens,
            familiarityByLemma: familiarityMap,
          );
          if (reqRes.isErr) {
            await finish(
              Err<PreAnalysisRunSummary, EchoError>(reqRes.errorOrNull!),
            );
            return;
          }

          final analyzeRes = await executor.analyzeCue(
            reqRes.valueOrNull!,
            cancelToken: token,
            highPriority: isHighPriority,
          );

          // Strict synchronous post-await late-result discard guard (no extra
          // microtask yield between staleness check and subsequent write).
          if (_isStale(run)) {
            await finishStale(countLate: true);
            return;
          }
          if (analyzeRes.isErr) {
            final err = analyzeRes.errorOrNull!;
            if (err.code == EchoErrorCode.cancelled) {
              discardedLateCues++;
              await finish(
                Ok<PreAnalysisRunSummary, EchoError>(summary(cancelled: true)),
              );
              return;
            }
            if (err.code == EchoErrorCode.resourceUnavailable ||
                err.code == EchoErrorCode.staleTarget) {
              _readyByCueId.clear();
              if (requestedMode == GlossExecutionMode.enhanced) {
                onEnhancedHealthDegraded?.call(
                  rev.studyLanguage,
                  GlossCapabilitySnapshot.parseEnhancedPackVersion(
                    rev.activeResourcePackVersion,
                  ),
                );
              }
            }
            await finish(Err<PreAnalysisRunSummary, EchoError>(err));
            return;
          }

          snapshot = analyzeRes.valueOrNull!;
          if (snapshot.subtitleRevision != rev || snapshot.cueId != cue.cueId) {
            discardedLateCues++;
            _readyByCueId.clear();
            await finish(
              const Err<PreAnalysisRunSummary, EchoError>(
                EchoError(
                  code: EchoErrorCode.staleTarget,
                  message:
                      'Worker returned CueGlossSnapshot mismatched with SubtitleRevision',
                ),
              ),
            );
            return;
          }
        }

        // Check live 6-tuple revision resolver before committing to SQLite.
        if (currentRevisionResolver != null) {
          final liveRev = await currentRevisionResolver!();
          if (_isStale(run)) {
            await finishStale(countLate: true);
            return;
          }
          if (liveRev != rev) {
            discardedLateCues++;
            _readyByCueId.clear();
            if (_activeRevision == rev) {
              _activeRevision = null;
            }
            await finish(
              const Err<PreAnalysisRunSummary, EchoError>(
                EchoError(
                  code: EchoErrorCode.staleTarget,
                  message:
                      'SubtitleRevision drifted before cue_gloss_cache writeback',
                ),
              ),
            );
            return;
          }
        }

        if (writeSnapshot != null) {
          final writeRes = await writeSnapshot!(
            rev.studyLanguage,
            snapshot,
            expectation: track.expectation,
            verifyLiveSubtitle: track.verifyLiveSubtitle,
            subtitleCefrLevel: track.subtitleCefrLevel,
          );

          // Strict synchronous post-write guard: never expose in memory if
          // invalidated while committing; purge persisted rows ONLY when
          // invalidation explicitly requested purging (`purgeCache: true` or
          // same-media superseding revision).
          if (_isStale(run)) {
            await finishStale(countLate: true, purgeIfFlagged: true);
            return;
          }

          if (writeRes.isErr) {
            final err = writeRes.errorOrNull!;
            if (err.code == EchoErrorCode.staleTarget ||
                err.code == EchoErrorCode.notFound) {
              discardedLateCues++;
              _readyByCueId.clear();
              if (_activeRevision == rev) {
                _activeRevision = null;
              }
            }
            await finish(Err<PreAnalysisRunSummary, EchoError>(err));
            return;
          }
        } else if (_isStale(run)) {
          await finishStale(countLate: true);
          return;
        }

        _readyByCueId[cue.cueId] = snapshot;
        cachedIds.add(cue.cueId);
        if (identical(_activeRun, run)) {
          _recomputedCount++;
        }
        computedCues++;
        processed++;
        emitProgress(
          isHighPriority ? '优先预分析 ${cue.cueId}' : '后台预分析 ${cue.cueId}',
        );
      }

      if (_isStale(run)) {
        await finishStale();
        return;
      }
      emitProgress('预分析完成', isDone: true);
      await finish(Ok<PreAnalysisRunSummary, EchoError>(summary()));
    } catch (e) {
      await finish(
        Err<PreAnalysisRunSummary, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: 'Blind gloss pre-analysis failed: $e',
            cause: e.toString(),
          ),
        ),
      );
    }
  }
}
