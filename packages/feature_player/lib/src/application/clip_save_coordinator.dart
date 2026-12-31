import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:meta/meta.dart';

import 'clip_use_case.dart';

/// Deduplication identity preventing concurrent duplicate saves of the exact
/// same audio slice on the same media/library/DSP configuration (#131).
@immutable
final class ClipSaveDedupeKey {
  const ClipSaveDedupeKey({
    required this.libraryId,
    required this.mediaId,
    required this.startMs,
    required this.endMs,
    this.audioTrackId,
    this.delayMs = 0,
    this.gainDb = 0,
  });

  factory ClipSaveDedupeKey.fromCommand(CreateClipCommand command) {
    final normalizedTrack = command.audioTrackId?.trim();
    return ClipSaveDedupeKey(
      libraryId: command.libraryId,
      mediaId: command.mediaId.trim(),
      startMs: command.startMs,
      endMs: command.endMs,
      audioTrackId: (normalizedTrack == null || normalizedTrack.isEmpty)
          ? null
          : normalizedTrack,
      delayMs: command.delayMs,
      gainDb: command.gainDb,
    );
  }

  final StudyLibraryId libraryId;
  final String mediaId;
  final int startMs;
  final int endMs;
  final String? audioTrackId;
  final int delayMs;
  final int gainDb;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ClipSaveDedupeKey &&
          runtimeType == other.runtimeType &&
          libraryId == other.libraryId &&
          mediaId == other.mediaId &&
          startMs == other.startMs &&
          endMs == other.endMs &&
          audioTrackId == other.audioTrackId &&
          delayMs == other.delayMs &&
          gainDb == other.gainDb;

  @override
  int get hashCode => Object.hash(
        libraryId,
        mediaId,
        startMs,
        endMs,
        audioTrackId,
        delayMs,
        gainDb,
      );
}

/// Durable execution phase stored before returning from enqueue and updated
/// immediately once valid M4A audio has been extracted (#131).
enum ClipSaveTaskPhase {
  pending,
  extracted,
}

/// Immutable durable task record persisted to disk/global storage before
/// `enqueue()` returns so OS suspension or force-quit recovers cleanly (#131).
///
/// NOTE: Deliberately excludes plaintext HTTP auth headers; recovery resolves
/// remote credentials through the encrypted connection store via
/// [ClipSaveSourceResolver].
@immutable
final class PersistedClipSaveTask {
  const PersistedClipSaveTask({
    required this.taskId,
    required this.clipId,
    required this.cardId,
    required this.dictationId,
    required this.libraryId,
    required this.mediaId,
    required this.title,
    required this.startMs,
    required this.endMs,
    required this.transcriptText,
    required this.translationText,
    required this.segments,
    required this.sourceScheme,
    required this.sourceUri,
    required this.createdAtMs,
    required this.enqueuedAtMs,
    this.audioTrackId,
    this.delayMs = 0,
    this.gainDb = 0,
    this.preventClipping = true,
    this.phase = ClipSaveTaskPhase.pending,
    this.stagedAudioRef,
    this.extractedDurationMs,
    this.extractedPeakLimited = false,
    this.pendingDeleteMode,
    this.pendingSeriesContainerId,
  });

  final String taskId;
  final String clipId;
  final String cardId;
  final String dictationId;
  final StudyLibraryId libraryId;
  final String mediaId;
  final String title;
  final int startMs;
  final int endMs;
  final String transcriptText;
  final String translationText;
  final List<ClipTranscriptSegment> segments;
  final String? audioTrackId;
  final int delayMs;
  final int gainDb;
  final bool preventClipping;
  final String sourceScheme;
  final String sourceUri;
  final int createdAtMs;
  final int enqueuedAtMs;
  final ClipSaveTaskPhase phase;
  final String? stagedAudioRef;
  final int? extractedDurationMs;
  final bool extractedPeakLimited;
  final SmartDeleteMode? pendingDeleteMode;
  final String? pendingSeriesContainerId;

  ClipSaveDedupeKey get key {
    final normalizedTrack = audioTrackId?.trim();
    return ClipSaveDedupeKey(
      libraryId: libraryId,
      mediaId: mediaId.trim(),
      startMs: startMs,
      endMs: endMs,
      audioTrackId: (normalizedTrack == null || normalizedTrack.isEmpty)
          ? null
          : normalizedTrack,
      delayMs: delayMs,
      gainDb: gainDb,
    );
  }

  PersistedClipSaveTask copyWith({
    ClipSaveTaskPhase? phase,
    String? stagedAudioRef,
    int? extractedDurationMs,
    bool? extractedPeakLimited,
    SmartDeleteMode? pendingDeleteMode,
    String? pendingSeriesContainerId,
    bool clearPendingDelete = false,
  }) =>
      PersistedClipSaveTask(
        taskId: taskId,
        clipId: clipId,
        cardId: cardId,
        dictationId: dictationId,
        libraryId: libraryId,
        mediaId: mediaId,
        title: title,
        startMs: startMs,
        endMs: endMs,
        transcriptText: transcriptText,
        translationText: translationText,
        segments: segments,
        audioTrackId: audioTrackId,
        delayMs: delayMs,
        gainDb: gainDb,
        preventClipping: preventClipping,
        sourceScheme: sourceScheme,
        sourceUri: sourceUri,
        createdAtMs: createdAtMs,
        enqueuedAtMs: enqueuedAtMs,
        phase: phase ?? this.phase,
        stagedAudioRef: stagedAudioRef ?? this.stagedAudioRef,
        extractedDurationMs: extractedDurationMs ?? this.extractedDurationMs,
        extractedPeakLimited: extractedPeakLimited ?? this.extractedPeakLimited,
        pendingDeleteMode: clearPendingDelete
            ? null
            : (pendingDeleteMode ?? this.pendingDeleteMode),
        pendingSeriesContainerId: clearPendingDelete
            ? null
            : (pendingSeriesContainerId ?? this.pendingSeriesContainerId),
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'taskId': taskId,
        'clipId': clipId,
        'cardId': cardId,
        'dictationId': dictationId,
        'libraryId': libraryId.value,
        'mediaId': mediaId,
        'title': title,
        'startMs': startMs,
        'endMs': endMs,
        'transcriptText': transcriptText,
        'translationText': translationText,
        'segments': segments
            .map(
              (s) => <String, Object?>{
                'startMs': s.startMs,
                'endMs': s.endMs,
                'text': s.text,
                'translation': s.translation,
              },
            )
            .toList(growable: false),
        'audioTrackId': audioTrackId,
        'delayMs': delayMs,
        'gainDb': gainDb,
        'preventClipping': preventClipping,
        'sourceScheme': sourceScheme,
        'sourceUri': sourceUri,
        'createdAtMs': createdAtMs,
        'enqueuedAtMs': enqueuedAtMs,
        'phase': phase.name,
        'stagedAudioRef': stagedAudioRef,
        'extractedDurationMs': extractedDurationMs,
        'extractedPeakLimited': extractedPeakLimited,
        'pendingDeleteMode': pendingDeleteMode?.name,
        'pendingSeriesContainerId': pendingSeriesContainerId,
      };

  static PersistedClipSaveTask? fromJson(Map<String, dynamic> map) {
    final taskId = (map['taskId'] as String?)?.trim() ?? '';
    final clipId = (map['clipId'] as String?)?.trim() ?? '';
    final cardId = (map['cardId'] as String?)?.trim() ?? '';
    final dictationId = (map['dictationId'] as String?)?.trim() ?? '';
    final rawLib = (map['libraryId'] as String?)?.trim() ?? '';
    final mediaId = (map['mediaId'] as String?)?.trim() ?? '';
    final title = (map['title'] as String?)?.trim() ?? '';
    final startMs = (map['startMs'] as num?)?.toInt();
    final endMs = (map['endMs'] as num?)?.toInt();
    final sourceScheme = (map['sourceScheme'] as String?)?.trim() ?? '';
    final sourceUri = (map['sourceUri'] as String?)?.trim() ?? '';
    if (taskId.isEmpty ||
        clipId.isEmpty ||
        cardId.isEmpty ||
        dictationId.isEmpty ||
        rawLib.isEmpty ||
        mediaId.isEmpty ||
        title.isEmpty ||
        startMs == null ||
        endMs == null ||
        endMs <= startMs ||
        sourceScheme.isEmpty) {
      return null;
    }
    final libRes = StudyLibraryId.parse(rawLib).valueOrNull;
    if (libRes == null) return null;

    final rawSegments = map['segments'];
    final segments = <ClipTranscriptSegment>[];
    if (rawSegments is List) {
      for (final item in rawSegments) {
        if (item is Map) {
          final sStart = (item['startMs'] as num?)?.toInt();
          final sEnd = (item['endMs'] as num?)?.toInt();
          final sText = (item['text'] as String?) ?? '';
          final sTrans = (item['translation'] as String?) ?? '';
          if (sStart != null && sEnd != null) {
            segments.add(
              ClipTranscriptSegment(
                startMs: sStart,
                endMs: sEnd,
                text: sText,
                translation: sTrans,
              ),
            );
          }
        }
      }
    }

    final rawPhase = map['phase'] as String?;
    final phase = rawPhase == ClipSaveTaskPhase.extracted.name
        ? ClipSaveTaskPhase.extracted
        : ClipSaveTaskPhase.pending;

    final rawDelete = map['pendingDeleteMode'] as String?;
    SmartDeleteMode? deleteMode;
    if (rawDelete != null && rawDelete.isNotEmpty) {
      for (final mode in SmartDeleteMode.values) {
        if (mode.name == rawDelete) {
          deleteMode = mode;
          break;
        }
      }
    }

    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    return PersistedClipSaveTask(
      taskId: taskId,
      clipId: clipId,
      cardId: cardId,
      dictationId: dictationId,
      libraryId: libRes,
      mediaId: mediaId,
      title: title,
      startMs: startMs,
      endMs: endMs,
      transcriptText: (map['transcriptText'] as String?) ?? '',
      translationText: (map['translationText'] as String?) ?? '',
      segments: List<ClipTranscriptSegment>.unmodifiable(segments),
      audioTrackId: map['audioTrackId'] as String?,
      delayMs: (map['delayMs'] as num?)?.toInt() ?? 0,
      gainDb: (map['gainDb'] as num?)?.toInt() ?? 0,
      preventClipping: (map['preventClipping'] as bool?) ?? true,
      sourceScheme: sourceScheme,
      sourceUri: sourceUri,
      createdAtMs: (map['createdAtMs'] as num?)?.toInt() ?? now,
      enqueuedAtMs: (map['enqueuedAtMs'] as num?)?.toInt() ?? now,
      phase: phase,
      stagedAudioRef: map['stagedAudioRef'] as String?,
      extractedDurationMs: (map['extractedDurationMs'] as num?)?.toInt(),
      extractedPeakLimited: (map['extractedPeakLimited'] as bool?) ?? false,
      pendingDeleteMode: deleteMode,
      pendingSeriesContainerId: map['pendingSeriesContainerId'] as String?,
    );
  }
}

/// Pure-Dart persistence seam for durable clip save task records and staged
/// extracted `.m4a` audio bytes (#131).
abstract interface class ClipSaveTaskStore {
  Future<Result<List<PersistedClipSaveTask>, EchoError>> loadAll();

  Future<Result<void, EchoError>> upsert(PersistedClipSaveTask task);

  Future<Result<void, EchoError>> remove(String taskId);

  Future<Result<String, EchoError>> stageExtractedAudio(
    String taskId,
    Uint8List m4aBytes,
  );

  Future<Result<Uint8List?, EchoError>> readStagedAudio(String stagedRef);

  Future<void> deleteStagedAudio(String stagedRef);
}

/// Scoped playable media source resolved on recovery (e.g., fresh loopback SMB
/// proxy or iOS Security-Scoped Bookmark handle).
final class ClipSaveResolvedSource {
  const ClipSaveResolvedSource({
    required this.source,
    this.release,
  });

  final MediaSourceHandle source;
  final Future<void> Function()? release;
}

typedef ClipSaveSourceResolver = Future<Result<ClipSaveResolvedSource, EchoError>>
    Function(PersistedClipSaveTask task);

typedef ClipSaveDeferredDeleteExecutor = Future<Result<void, EchoError>>
    Function({
  required StudyLibraryId libraryId,
  required String mediaId,
  required SmartDeleteMode mode,
});

typedef ClipSaveDeferredSeriesDeleteExecutor = Future<Result<void, EchoError>>
    Function({
  required StudyLibraryId libraryId,
  required String containerId,
  required SmartDeleteMode mode,
});

/// Lifecycle state for an app-scoped background clip save task (#131).
enum ClipSaveStatus {
  queued,
  running,
  succeeded,
  failed,
  cancelled,
}

/// Terminal outcome emitted strictly AFTER atomic commit or failure/cancel.
@immutable
final class ClipSaveOutcome {
  const ClipSaveOutcome({
    required this.taskId,
    required this.key,
    required this.title,
    required this.sourceUri,
    required this.status,
    required this.queueWaitMs,
    required this.workElapsedMs,
    required this.totalElapsedMs,
    this.committed,
    this.error,
    this.recovered = false,
  });

  final String taskId;
  final ClipSaveDedupeKey key;
  final String title;
  final String sourceUri;
  final ClipSaveStatus status;
  final int queueWaitMs;
  final int workElapsedMs;
  final int totalElapsedMs;
  final AtomicClipCommitResult? committed;
  final EchoError? error;
  final bool recovered;

  bool get isSuccess => status == ClipSaveStatus.succeeded;
  bool get isFailure => status == ClipSaveStatus.failed;
  bool get isCancelled => status == ClipSaveStatus.cancelled;
}

/// Handle returned after durable task persistence succeeds (BEFORE extraction
/// finishes). Returning this ticket does NOT mean clip audio persistence has
/// completed; callers observe [result] or [ClipSaveCoordinator.outcomes].
final class ClipSaveTicket {
  const ClipSaveTicket({
    required this.taskId,
    required this.clipId,
    required this.key,
    required this.title,
    required this.sourceUri,
    required this.cancelToken,
    required this.result,
  });

  final String taskId;
  final String clipId;
  final ClipSaveDedupeKey key;
  final String title;
  final String sourceUri;
  final CancelToken cancelToken;
  final Future<ClipSaveOutcome> result;
}

final class _PendingMediaDelete {
  const _PendingMediaDelete({
    required this.libraryId,
    required this.mediaId,
    required this.mode,
  });

  final StudyLibraryId libraryId;
  final String mediaId;
  final SmartDeleteMode mode;
}

final class _PendingSeriesDelete {
  _PendingSeriesDelete({
    required this.libraryId,
    required this.containerId,
    required this.mode,
    required Set<String> episodeIds,
  }) : remainingEpisodeIds = Set<String>.from(episodeIds);

  final StudyLibraryId libraryId;
  final String containerId;
  final SmartDeleteMode mode;
  final Set<String> remainingEpisodeIds;
}

final class _QueuedClipSave {
  _QueuedClipSave({
    required this.task,
    required this.liveSource,
    required this.liveSourceUri,
    required this.cancelToken,
    required this.completer,
    required this.recovered,
    this.expectation,
    this.onProgress,
  });

  PersistedClipSaveTask task;
  final MediaSourceHandle? liveSource;
  final String liveSourceUri;
  final CancelToken cancelToken;
  final Completer<ClipSaveOutcome> completer;
  final bool recovered;
  final MediaTaskExpectation? expectation;
  final void Function(TaskProgress)? onProgress;
  ClipSaveStatus status = ClipSaveStatus.queued;

  ClipSaveDedupeKey get key => task.key;
  String get taskId => task.taskId;
  String get title => task.title;
}

/// Pure-Dart, app-scoped single-worker FIFO coordinator for durable,
/// non-blocking clip saving (#131).
///
/// Guarantees:
/// - [enqueue] validates, deduplicates synchronously, **persists the task
///   record first** (when [taskStore] is wired), and returns without waiting
///   for audio extraction.
/// - Runs strictly one extraction/commit at a time so concurrent saves never
///   thrash libmpv, SMB loopback throughput, or iOS memory.
/// - Stages extracted `.m4a` bytes durably before SQLite commit; if the app is
///   suspended/killed or the source disappears after extraction, the already-
///   extracted audio still commits idempotently on resume or next launch.
/// - Auto-recovers pending/extracted tasks on next launch via
///   [recoverPendingTasks] with pre-generated `clipId` idempotency.
/// - Defers in-app SmartDelete strictly while an active save needs that source
///   and executes the original delete semantics immediately upon completion or
///   cancellation (zero permanent retention).
/// - Emits [ClipSaveOutcome] on [outcomes] strictly AFTER atomic commit,
///   failure, or cancellation, with zero unplayable/orphan clips on error.
final class ClipSaveCoordinator {
  ClipSaveCoordinator({
    required ClipUseCase useCase,
    ClipSaveTaskStore? taskStore,
    ClipSaveSourceResolver? sourceResolver,
    ClipSaveDeferredDeleteExecutor? deferredDeleteExecutor,
    ClipSaveDeferredSeriesDeleteExecutor? deferredSeriesDeleteExecutor,
    int Function()? nowMs,
    void Function(String line)? onDiagnostic,
  })  : _useCase = useCase,
        _taskStore = taskStore,
        _sourceResolver = sourceResolver,
        _deferredDeleteExecutor = deferredDeleteExecutor,
        _deferredSeriesDeleteExecutor = deferredSeriesDeleteExecutor,
        _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch),
        _onDiagnostic = onDiagnostic;

  final ClipUseCase _useCase;
  final ClipSaveTaskStore? _taskStore;
  final ClipSaveSourceResolver? _sourceResolver;
  final ClipSaveDeferredDeleteExecutor? _deferredDeleteExecutor;
  final ClipSaveDeferredSeriesDeleteExecutor? _deferredSeriesDeleteExecutor;
  final int Function() _nowMs;
  final void Function(String line)? _onDiagnostic;

  final List<_QueuedClipSave> _queue = <_QueuedClipSave>[];
  final Map<String, _QueuedClipSave> _activeById =
      <String, _QueuedClipSave>{};
  final Set<ClipSaveDedupeKey> _inFlightKeys = <ClipSaveDedupeKey>{};
  final Map<String, List<Completer<void>>> _uriIdleWaiters =
      <String, List<Completer<void>>>{};
  final List<Completer<void>> _allIdleWaiters = <Completer<void>>[];
  final Map<String, _PendingMediaDelete> _pendingMediaDeletes =
      <String, _PendingMediaDelete>{};
  final Map<String, _PendingSeriesDelete> _pendingSeriesDeletes =
      <String, _PendingSeriesDelete>{};
  final StreamController<ClipSaveOutcome> _outcomesController =
      StreamController<ClipSaveOutcome>.broadcast();

  bool _draining = false;
  bool _disposed = false;
  bool _recoveryStarted = false;
  int _seq = 0;

  static String _mediaKey(StudyLibraryId libraryId, String mediaId) =>
      '${libraryId.value}|${mediaId.trim()}';

  /// Broadcast stream of terminal clip save outcomes.
  Stream<ClipSaveOutcome> get outcomes => _outcomesController.stream;

  /// Total queued + running clip save tasks.
  int get inFlightCount => _activeById.length;

  bool get isIdle => _activeById.isEmpty;

  bool get isDisposed => _disposed;

  /// True if any queued or running save currently depends on [sourceUri].
  bool hasInFlightForSourceUri(String sourceUri) {
    if (sourceUri.isEmpty) return false;
    for (final entry in _activeById.values) {
      if (entry.liveSourceUri == sourceUri ||
          entry.task.sourceUri == sourceUri) {
        return true;
      }
    }
    return false;
  }

  /// True if any queued or running save belongs to `(libraryId, mediaId)`.
  bool hasInFlightForMedia(StudyLibraryId libraryId, String mediaId) {
    final normalized = mediaId.trim();
    if (normalized.isEmpty) return false;
    for (final entry in _activeById.values) {
      if (entry.task.libraryId == libraryId &&
          entry.task.mediaId.trim() == normalized) {
        return true;
      }
    }
    return false;
  }

  /// Defers an in-app media SmartDelete if any save for `(libraryId, mediaId)`
  /// is currently queued or running. Returns `false` when caller should delete
  /// immediately using original semantics.
  bool deferDeleteIfInFlight({
    required StudyLibraryId libraryId,
    required String mediaId,
    required SmartDeleteMode mode,
  }) {
    final normalized = mediaId.trim();
    if (!hasInFlightForMedia(libraryId, normalized)) return false;
    final k = _mediaKey(libraryId, normalized);
    _pendingMediaDeletes[k] = _PendingMediaDelete(
      libraryId: libraryId,
      mediaId: normalized,
      mode: mode,
    );
    _persistDeleteFlagOnActiveTasks(
      libraryId: libraryId,
      mediaIds: <String>{normalized},
      mode: mode,
    );
    _onDiagnostic?.call(
      '[E131_DELETE_DEFER] lib=${libraryId.value} media=$normalized '
      'mode=${mode.name} inFlight=$inFlightCount',
    );
    return true;
  }

  /// Defers an in-app series SmartDelete until all in-flight clip saves for
  /// episodes inside [containerId] finish or cancel. Returns `false` when no
  /// episode has an active save.
  bool deferSeriesDeleteIfInFlight({
    required StudyLibraryId libraryId,
    required String containerId,
    required Iterable<String> episodeIds,
    required SmartDeleteMode mode,
  }) {
    final activeEpisodes = <String>{};
    for (final id in episodeIds) {
      final norm = id.trim();
      if (norm.isNotEmpty && hasInFlightForMedia(libraryId, norm)) {
        activeEpisodes.add(norm);
      }
    }
    if (activeEpisodes.isEmpty) return false;
    final key = '${libraryId.value}|series|$containerId';
    _pendingSeriesDeletes[key] = _PendingSeriesDelete(
      libraryId: libraryId,
      containerId: containerId,
      mode: mode,
      episodeIds: activeEpisodes,
    );
    _persistDeleteFlagOnActiveTasks(
      libraryId: libraryId,
      mediaIds: activeEpisodes,
      mode: mode,
      seriesContainerId: containerId,
    );
    _onDiagnostic?.call(
      '[E131_DELETE_DEFER_SERIES] lib=${libraryId.value} '
      'container=$containerId episodes=${activeEpisodes.length} mode=${mode.name}',
    );
    return true;
  }

  void _persistDeleteFlagOnActiveTasks({
    required StudyLibraryId libraryId,
    required Set<String> mediaIds,
    required SmartDeleteMode mode,
    String? seriesContainerId,
  }) {
    final store = _taskStore;
    if (store == null) return;
    for (final entry in _activeById.values) {
      if (entry.task.libraryId == libraryId &&
          mediaIds.contains(entry.task.mediaId.trim())) {
        entry.task = entry.task.copyWith(
          pendingDeleteMode: mode,
          pendingSeriesContainerId: seriesContainerId,
        );
        unawaited(store.upsert(entry.task));
      }
    }
  }

  /// Resolves immediately when no queued/running task depends on [sourceUri].
  Future<void> waitForSourceUriIdle(String sourceUri) {
    if (!hasInFlightForSourceUri(sourceUri)) {
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _uriIdleWaiters
        .putIfAbsent(sourceUri, () => <Completer<void>>[])
        .add(completer);
    return completer.future;
  }

  /// Resolves immediately when the queue is completely empty and idle.
  Future<void> waitForIdle() {
    if (isIdle) return Future<void>.value();
    final completer = Completer<void>();
    _allIdleWaiters.add(completer);
    return completer.future;
  }

  /// Validates, deduplicates synchronously, **persists the task durably
  /// first** (when [taskStore] is configured), and schedules background
  /// execution. Returns [Err] without queuing when invalid, disposed,
  /// already cancelled, duplicating an in-flight range, or failing to persist
  /// the task record.
  Future<Result<ClipSaveTicket, EchoError>> enqueue(
    CreateClipCommand command,
  ) async {
    if (_disposed) {
      return const Err<ClipSaveTicket, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '切片后台保存队列已关闭',
        ),
      );
    }
    final trimmedTitle = command.title.trim();
    if (trimmedTitle.isEmpty) {
      return const Err<ClipSaveTicket, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片名称不能为空',
        ),
      );
    }
    final trimmedMediaId = command.mediaId.trim();
    if (trimmedMediaId.isEmpty) {
      return const Err<ClipSaveTicket, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '媒体标识不能为空',
        ),
      );
    }
    if (command.endMs <= command.startMs) {
      return const Err<ClipSaveTicket, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '结束时间必须大于开始时间',
        ),
      );
    }
    if (command.cancelToken?.isCancelled ?? false) {
      return const Err<ClipSaveTicket, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '切片保存已取消',
        ),
      );
    }

    final key = ClipSaveDedupeKey.fromCommand(command);
    if (_inFlightKeys.contains(key)) {
      return const Err<ClipSaveTicket, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '该片段正在后台保存中，请勿重复提交',
        ),
      );
    }

    // Reserve key synchronously before awaiting durable task persistence so
    // rapid double-taps cannot slip through.
    _inFlightKeys.add(key);

    final now = _nowMs();
    final taskId = 'clip_save_${++_seq}_$now';
    final clipId = UuidV7.generate();
    final cardId = UuidV7.generate();
    final dictationId = UuidV7.generate();

    final persistedTask = PersistedClipSaveTask(
      taskId: taskId,
      clipId: clipId,
      cardId: cardId,
      dictationId: dictationId,
      libraryId: command.libraryId,
      mediaId: trimmedMediaId,
      title: trimmedTitle,
      startMs: command.startMs,
      endMs: command.endMs,
      transcriptText: command.transcriptText,
      translationText: command.translationText,
      segments: List<ClipTranscriptSegment>.unmodifiable(command.segments),
      audioTrackId: command.audioTrackId,
      delayMs: command.delayMs,
      gainDb: command.gainDb,
      preventClipping: command.preventClipping,
      sourceScheme: command.source.scheme.name,
      sourceUri: command.source.uri,
      createdAtMs: now,
      enqueuedAtMs: now,
    );

    final store = _taskStore;
    if (store != null) {
      final persistRes = await store.upsert(persistedTask);
      if (persistRes.isErr) {
        _inFlightKeys.remove(key);
        return Err<ClipSaveTicket, EchoError>(persistRes.errorOrNull!);
      }
      if (_disposed) {
        _inFlightKeys.remove(key);
        return const Err<ClipSaveTicket, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: '切片后台保存队列已关闭',
          ),
        );
      }
    }

    final taskToken = CancelToken();
    final callerToken = command.cancelToken;
    if (callerToken != null) {
      callerToken.addListener(() {
        taskToken.cancel(callerToken.reason ?? 'caller_cancelled');
      });
    }

    final entry = _QueuedClipSave(
      task: persistedTask,
      liveSource: command.source,
      liveSourceUri: command.source.uri,
      cancelToken: taskToken,
      completer: Completer<ClipSaveOutcome>(),
      recovered: false,
      expectation: command.expectation,
      onProgress: command.onProgress,
    );
    _activeById[taskId] = entry;
    _queue.add(entry);
    _scheduleDrain();

    return Ok<ClipSaveTicket, EchoError>(
      ClipSaveTicket(
        taskId: taskId,
        clipId: clipId,
        key: key,
        title: trimmedTitle,
        sourceUri: entry.liveSourceUri,
        cancelToken: taskToken,
        result: entry.completer.future,
      ),
    );
  }

  /// Auto-recovers pending and already-extracted tasks persisted before OS
  /// suspension or force-quit. Safe to call once per app launch.
  Future<int> recoverPendingTasks() async {
    if (_disposed || _recoveryStarted) return 0;
    _recoveryStarted = true;
    final store = _taskStore;
    if (store == null) return 0;

    final loadRes = await store.loadAll();
    if (loadRes.isErr || _disposed) {
      return 0;
    }
    final tasks = loadRes.valueOrNull ?? const <PersistedClipSaveTask>[];
    var recoveredCount = 0;
    for (final task in tasks) {
      if (_activeById.containsKey(task.taskId) ||
          _inFlightKeys.contains(task.key)) {
        continue;
      }
      if (task.pendingDeleteMode != null) {
        if (task.pendingSeriesContainerId != null &&
            task.pendingSeriesContainerId!.isNotEmpty) {
          final sKey =
              '${task.libraryId.value}|series|${task.pendingSeriesContainerId}';
          final existing = _pendingSeriesDeletes[sKey];
          if (existing != null) {
            existing.remainingEpisodeIds.add(task.mediaId.trim());
          } else {
            _pendingSeriesDeletes[sKey] = _PendingSeriesDelete(
              libraryId: task.libraryId,
              containerId: task.pendingSeriesContainerId!,
              mode: task.pendingDeleteMode!,
              episodeIds: <String>{task.mediaId.trim()},
            );
          }
        } else {
          final mKey = _mediaKey(task.libraryId, task.mediaId);
          _pendingMediaDeletes[mKey] = _PendingMediaDelete(
            libraryId: task.libraryId,
            mediaId: task.mediaId.trim(),
            mode: task.pendingDeleteMode!,
          );
        }
      }
      _inFlightKeys.add(task.key);
      final entry = _QueuedClipSave(
        task: task,
        liveSource: null,
        liveSourceUri: task.sourceUri,
        cancelToken: CancelToken(),
        completer: Completer<ClipSaveOutcome>(),
        recovered: true,
      );
      _activeById[task.taskId] = entry;
      _queue.add(entry);
      recoveredCount++;
    }
    if (recoveredCount > 0) {
      _onDiagnostic?.call('[E131_SAVE_RECOVER] queued=$recoveredCount');
      _scheduleDrain();
    }
    return recoveredCount;
  }

  /// Cooperatively cancels a queued or running save task by [taskId].
  Result<void, EchoError> cancelTask(
    String taskId, [
    String reason = 'user_cancelled',
  ]) {
    final entry = _activeById[taskId];
    if (entry == null) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message: '未找到进行中的切片保存任务',
        ),
      );
    }
    entry.cancelToken.cancel(reason);
    if (entry.status == ClipSaveStatus.queued) {
      _queue.remove(entry);
      final now = _nowMs();
      unawaited(_cleanupPersistedTask(entry.task));
      _finishEntry(
        entry,
        ClipSaveOutcome(
          taskId: entry.taskId,
          key: entry.key,
          title: entry.title,
          sourceUri: entry.liveSourceUri,
          status: ClipSaveStatus.cancelled,
          queueWaitMs: (now - entry.task.enqueuedAtMs).clamp(0, 1 << 30),
          workElapsedMs: 0,
          totalElapsedMs: (now - entry.task.enqueuedAtMs).clamp(0, 1 << 30),
          error: EchoError(
            code: EchoErrorCode.cancelled,
            message: reason,
          ),
          recovered: entry.recovered,
        ),
      );
    }
    return const Ok<void, EchoError>(null);
  }

  /// Cooperatively cancels every queued and running clip save task.
  ///
  /// When [purgePersistedTasks] is `false` (default on app teardown/dispose),
  /// persisted task records remain on disk so the next launch auto-recovers
  /// them idempotently (#131).
  void cancelAll([
    String reason = 'coordinator_disposed',
    bool purgePersistedTasks = false,
  ]) {
    final queuedCopy = List<_QueuedClipSave>.from(_queue);
    _queue.clear();
    final now = _nowMs();
    for (final entry in queuedCopy) {
      entry.cancelToken.cancel(reason);
      if (purgePersistedTasks) {
        unawaited(_cleanupPersistedTask(entry.task));
      }
      _finishEntry(
        entry,
        ClipSaveOutcome(
          taskId: entry.taskId,
          key: entry.key,
          title: entry.title,
          sourceUri: entry.liveSourceUri,
          status: ClipSaveStatus.cancelled,
          queueWaitMs: (now - entry.task.enqueuedAtMs).clamp(0, 1 << 30),
          workElapsedMs: 0,
          totalElapsedMs: (now - entry.task.enqueuedAtMs).clamp(0, 1 << 30),
          error: EchoError(
            code: EchoErrorCode.cancelled,
            message: reason,
          ),
          recovered: entry.recovered,
        ),
        executeDeferredDeletes: purgePersistedTasks,
      );
    }
    for (final entry in _activeById.values.toList(growable: false)) {
      entry.cancelToken.cancel(reason);
    }
  }

  Future<void> _cleanupPersistedTask(PersistedClipSaveTask task) async {
    final store = _taskStore;
    if (store == null) return;
    final stagedRef = task.stagedAudioRef;
    if (stagedRef != null && stagedRef.isNotEmpty) {
      await store.deleteStagedAudio(stagedRef);
    }
    await store.remove(task.taskId);
  }

  void _scheduleDrain() {
    if (_draining || _disposed) return;
    _draining = true;
    scheduleMicrotask(() {
      unawaited(_drainLoop());
    });
  }

  Future<void> _drainLoop() async {
    try {
      while (_queue.isNotEmpty) {
        final entry = _queue.removeAt(0);
        if (_disposed || entry.cancelToken.isCancelled) {
          final now = _nowMs();
          if (!_disposed) {
            await _cleanupPersistedTask(entry.task);
          }
          _finishEntry(
            entry,
            ClipSaveOutcome(
              taskId: entry.taskId,
              key: entry.key,
              title: entry.title,
              sourceUri: entry.liveSourceUri,
              status: ClipSaveStatus.cancelled,
              queueWaitMs: (now - entry.task.enqueuedAtMs).clamp(0, 1 << 30),
              workElapsedMs: 0,
              totalElapsedMs: (now - entry.task.enqueuedAtMs).clamp(0, 1 << 30),
              error: EchoError(
                code: EchoErrorCode.cancelled,
                message: entry.cancelToken.reason ?? '已取消',
              ),
              recovered: entry.recovered,
            ),
            executeDeferredDeletes: !_disposed,
          );
          continue;
        }

        entry.status = ClipSaveStatus.running;
        final startedAtMs = _nowMs();
        final queueWaitMs =
            (startedAtMs - entry.task.enqueuedAtMs).clamp(0, 1 << 30);

        final outcome = await _runSingleTask(entry, startedAtMs, queueWaitMs);
        // Preserve durable record on app teardown so next launch recovers it.
        final shouldPreserveForRecovery = _disposed && outcome.isCancelled;
        if (!shouldPreserveForRecovery) {
          await _cleanupPersistedTask(entry.task);
        }
        _finishEntry(
          entry,
          outcome,
          executeDeferredDeletes: !shouldPreserveForRecovery,
        );
      }
    } finally {
      _draining = false;
      if (_queue.isNotEmpty && !_disposed) {
        _scheduleDrain();
      }
    }
  }

  Future<ClipSaveOutcome> _runSingleTask(
    _QueuedClipSave entry,
    int startedAtMs,
    int queueWaitMs,
  ) async {
    final task = entry.task;
    final store = _taskStore;

    ClipSaveOutcome makeFailure(EchoError error) {
      final finishedAtMs = _nowMs();
      final isCancel = error.code == EchoErrorCode.cancelled ||
          entry.cancelToken.isCancelled;
      return ClipSaveOutcome(
        taskId: entry.taskId,
        key: entry.key,
        title: entry.title,
        sourceUri: entry.liveSourceUri,
        status: isCancel ? ClipSaveStatus.cancelled : ClipSaveStatus.failed,
        queueWaitMs: queueWaitMs,
        workElapsedMs: (finishedAtMs - startedAtMs).clamp(0, 1 << 30),
        totalElapsedMs: (finishedAtMs - task.enqueuedAtMs).clamp(0, 1 << 30),
        error: error,
        recovered: entry.recovered,
      );
    }

    // Idempotency guard: if a previous run committed right before force-quit,
    // acknowledge without inserting a duplicate clip row.
    if (entry.recovered) {
      final existingRes = await _useCase.findClipById(
        task.libraryId,
        task.clipId,
      );
      if (existingRes.isOk && existingRes.valueOrNull != null) {
        final finishedAtMs = _nowMs();
        return ClipSaveOutcome(
          taskId: entry.taskId,
          key: entry.key,
          title: existingRes.valueOrNull!.title,
          sourceUri: entry.liveSourceUri,
          status: ClipSaveStatus.succeeded,
          queueWaitMs: queueWaitMs,
          workElapsedMs: (finishedAtMs - startedAtMs).clamp(0, 1 << 30),
          totalElapsedMs: (finishedAtMs - task.enqueuedAtMs).clamp(0, 1 << 30),
          recovered: true,
        );
      }
    }

    ExtractedAudioClip? extracted;
    var extractMs = 0;

    // Step 1: If audio was already extracted and durably staged, reuse it
    // directly even if the original source file or remote share is gone (#131).
    if (task.phase == ClipSaveTaskPhase.extracted &&
        task.stagedAudioRef != null &&
        task.stagedAudioRef!.isNotEmpty &&
        store != null) {
      final readRes = await store.readStagedAudio(task.stagedAudioRef!);
      final bytes = readRes.valueOrNull;
      if (readRes.isOk &&
          bytes != null &&
          Mp4ContainerHeader.isValidFtypHeader(bytes)) {
        extracted = ExtractedAudioClip(
          m4aBytes: bytes,
          durationMs: task.extractedDurationMs ??
              (task.endMs - task.startMs).clamp(1, 600000),
          peakLimited: task.extractedPeakLimited,
        );
      } else {
        // Staged file vanished/corrupt; fall back to re-extraction below.
        entry.task = task.copyWith(phase: ClipSaveTaskPhase.pending);
      }
    }

    // Step 2: Extract audio from live source or resolved durable source.
    if (extracted == null) {
      MediaSourceHandle? sourceToUse = entry.liveSource;
      Future<void> Function()? releaseResolvedSource;
      try {
        if (sourceToUse == null) {
          final resolver = _sourceResolver;
          if (resolver != null) {
            final resolvedRes = await resolver(entry.task);
            if (resolvedRes.isErr) {
              return makeFailure(resolvedRes.errorOrNull!);
            }
            sourceToUse = resolvedRes.valueOrNull!.source;
            releaseResolvedSource = resolvedRes.valueOrNull!.release;
          } else {
            final scheme = MediaSourceScheme.tryParse(entry.task.sourceScheme);
            if (scheme == null) {
              return makeFailure(
                const EchoError(
                  code: EchoErrorCode.fileMoved,
                  message: '原媒体来源无法恢复，切片未能完成，请重试',
                ),
              );
            }
            final fallbackRes = MediaSourceHandle.create(
              uri: entry.task.sourceUri,
              scheme: scheme,
              bookmarkRef: MediaSourceHandle.isManagedLocalReference(
                entry.task.sourceUri,
              )
                  ? entry.task.sourceUri
                  : null,
            );
            if (fallbackRes.isErr) {
              return makeFailure(fallbackRes.errorOrNull!);
            }
            sourceToUse = fallbackRes.valueOrNull!;
          }
        }

        final extractSw = Stopwatch()..start();
        final extractRes = await _useCase.extractAudio(
          CreateClipCommand(
            libraryId: entry.task.libraryId,
            mediaId: entry.task.mediaId,
            source: sourceToUse,
            title: entry.task.title,
            startMs: entry.task.startMs,
            endMs: entry.task.endMs,
            transcriptText: entry.task.transcriptText,
            translationText: entry.task.translationText,
            segments: entry.task.segments,
            audioTrackId: entry.task.audioTrackId,
            delayMs: entry.task.delayMs,
            gainDb: entry.task.gainDb,
            preventClipping: entry.task.preventClipping,
            expectation: entry.expectation,
            cancelToken: entry.cancelToken,
            onProgress: entry.onProgress,
          ),
        );
        extractMs = extractSw.elapsedMilliseconds;
        if (extractRes.isErr) {
          return makeFailure(extractRes.errorOrNull!);
        }
        if (entry.cancelToken.isCancelled) {
          return makeFailure(
            EchoError(
              code: EchoErrorCode.cancelled,
              message: entry.cancelToken.reason ?? '切片保存已取消',
            ),
          );
        }
        extracted = extractRes.valueOrNull!;

        // Durably stage extracted audio bytes and checkpoint phase=extracted
        // so subsequent crash/delete still commits the playable clip.
        if (store != null) {
          final stageRes = await store.stageExtractedAudio(
            entry.taskId,
            extracted.m4aBytes,
          );
          if (stageRes.isOk) {
            final updatedTask = entry.task.copyWith(
              phase: ClipSaveTaskPhase.extracted,
              stagedAudioRef: stageRes.valueOrNull!,
              extractedDurationMs: extracted.durationMs,
              extractedPeakLimited: extracted.peakLimited,
            );
            entry.task = updatedTask;
            await store.upsert(updatedTask);
          }
        }
      } catch (e) {
        return makeFailure(
          EchoError(
            code: EchoErrorCode.storageError,
            message: '保存精听切片失败',
            cause: e,
          ),
        );
      } finally {
        if (releaseResolvedSource != null) {
          try {
            await releaseResolvedSource();
          } catch (_) {}
        }
      }
    }

    // Step 3: Commit already-extracted audio atomically with pre-generated IDs
    // (skipping media existence expectation because valid extracted audio MUST
    // still persist even if the source was removed concurrently — #131).
    final commitRes = await _useCase.commitExtractedClip(
      libraryId: entry.task.libraryId,
      mediaId: entry.task.mediaId,
      sourceScheme: entry.task.sourceScheme,
      title: entry.task.title,
      startMs: entry.task.startMs,
      endMs: entry.task.endMs,
      transcriptText: entry.task.transcriptText,
      translationText: entry.task.translationText,
      segments: entry.task.segments,
      extracted: extracted,
      clipId: entry.task.clipId,
      cardId: entry.task.cardId,
      dictationId: entry.task.dictationId,
      createdAtMs: entry.task.createdAtMs,
      extractMs: extractMs,
    );

    final finishedAtMs = _nowMs();
    return commitRes.fold<ClipSaveOutcome>(
      onOk: (committed) => ClipSaveOutcome(
        taskId: entry.taskId,
        key: entry.key,
        title: committed.clip.title,
        sourceUri: entry.liveSourceUri,
        status: ClipSaveStatus.succeeded,
        queueWaitMs: queueWaitMs,
        workElapsedMs: (finishedAtMs - startedAtMs).clamp(0, 1 << 30),
        totalElapsedMs:
            (finishedAtMs - entry.task.enqueuedAtMs).clamp(0, 1 << 30),
        committed: committed,
        recovered: entry.recovered,
      ),
      onErr: (error) => makeFailure(error),
    );
  }

  void _finishEntry(
    _QueuedClipSave entry,
    ClipSaveOutcome outcome, {
    bool executeDeferredDeletes = true,
  }) {
    entry.status = outcome.status;
    _activeById.remove(entry.taskId);
    _inFlightKeys.remove(entry.key);
    _onDiagnostic?.call(
      '[E131_SAVE_BG] task=${entry.taskId} status=${outcome.status.name} '
      'recovered=${outcome.recovered} lib=${entry.key.libraryId.value} '
      'media=${entry.key.mediaId} range=${entry.key.startMs}..${entry.key.endMs}ms '
      'queueWaitMs=${outcome.queueWaitMs} workMs=${outcome.workElapsedMs} '
      'totalMs=${outcome.totalElapsedMs}'
      '${outcome.error != null ? ' errCode=${outcome.error!.code.name}' : ''}',
    );
    if (!entry.completer.isCompleted) {
      entry.completer.complete(outcome);
    }
    if (!_outcomesController.isClosed) {
      _outcomesController.add(outcome);
    }
    if (!hasInFlightForSourceUri(entry.liveSourceUri)) {
      final waiters = _uriIdleWaiters.remove(entry.liveSourceUri);
      if (waiters != null) {
        for (final w in waiters) {
          if (!w.isCompleted) w.complete();
        }
      }
    }
    if (executeDeferredDeletes) {
      _maybeExecuteDeferredDeletes(entry.task.libraryId, entry.task.mediaId);
    }
    if (isIdle && _allIdleWaiters.isNotEmpty) {
      final waiters = List<Completer<void>>.from(_allIdleWaiters);
      _allIdleWaiters.clear();
      for (final w in waiters) {
        if (!w.isCompleted) w.complete();
      }
    }
  }

  void _maybeExecuteDeferredDeletes(
    StudyLibraryId libraryId,
    String mediaId,
  ) {
    final norm = mediaId.trim();
    if (hasInFlightForMedia(libraryId, norm)) return;

    final mKey = _mediaKey(libraryId, norm);
    final pendingMedia = _pendingMediaDeletes.remove(mKey);
    if (pendingMedia != null) {
      final exec = _deferredDeleteExecutor;
      if (exec != null) {
        unawaited(
          exec(
            libraryId: pendingMedia.libraryId,
            mediaId: pendingMedia.mediaId,
            mode: pendingMedia.mode,
          ).then((res) {
            _onDiagnostic?.call(
              '[E131_DELETE_DEFERRED_DONE] lib=${pendingMedia.libraryId.value} '
              'media=${pendingMedia.mediaId} ok=${res.isOk}',
            );
          }),
        );
      }
    }

    final seriesKeys = _pendingSeriesDeletes.keys.toList(growable: false);
    for (final sKey in seriesKeys) {
      final pendingSeries = _pendingSeriesDeletes[sKey];
      if (pendingSeries == null || pendingSeries.libraryId != libraryId) {
        continue;
      }
      pendingSeries.remainingEpisodeIds.remove(norm);
      if (pendingSeries.remainingEpisodeIds.isEmpty) {
        _pendingSeriesDeletes.remove(sKey);
        final exec = _deferredSeriesDeleteExecutor;
        if (exec != null) {
          unawaited(
            exec(
              libraryId: pendingSeries.libraryId,
              containerId: pendingSeries.containerId,
              mode: pendingSeries.mode,
            ).then((res) {
              _onDiagnostic?.call(
                '[E131_DELETE_DEFERRED_SERIES_DONE] '
                'lib=${pendingSeries.libraryId.value} '
                'container=${pendingSeries.containerId} ok=${res.isOk}',
              );
            }),
          );
        }
      }
    }
  }

  /// Stops pending/running tasks on teardown while keeping persisted records on
  /// disk so the next launch recovers them cleanly.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    cancelAll('coordinator_disposed');
    try {
      await waitForIdle().timeout(const Duration(seconds: 2));
    } catch (_) {
      // Do not hang app teardown if a native call is unwinding.
    }
    if (!_outcomesController.isClosed) {
      await _outcomesController.close();
    }
  }
}
