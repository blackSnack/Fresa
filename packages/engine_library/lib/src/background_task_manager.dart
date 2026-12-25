import 'dart:async';

import 'package:core_foundation/core_foundation.dart';

import 'library_ports.dart';

/// Scoped writeback facade passed to a running background task.
///
/// Always targets the task's immutable [BackgroundTaskBinding.libraryId] and
/// attaches its strict D24 [MediaTaskExpectation] so foreground library
/// switches, deletions, or same-path re-imports can never be polluted (D22–D24).
abstract interface class BackgroundTaskWriteback {
  BackgroundTaskBinding get binding;

  Future<Result<MediaItemRecord, EchoError>> validateTarget();

  Future<Result<void, EchoError>> updateMediaItem(MediaItemRecord item);

  Future<Result<void, EchoError>> saveSubtitleBinding(
    SubtitleBindingRecord subtitleBinding, {
    SubtitlePayloadRecord? payload,
    List<SubtitleFtsDocument>? ftsCues,
  });

  Future<Result<void, EchoError>> replaceSubtitleFtsCues(
    String mediaId,
    List<SubtitleFtsDocument> cues,
  );

  Future<Result<void, EchoError>> saveClip(ClipRecord clip);
}

/// Execution context handed to each runnable background task.
final class BackgroundTaskExecutionContext {
  const BackgroundTaskExecutionContext({
    required this.taskId,
    required this.binding,
    required this.cancelToken,
    required this.writeback,
    required bool Function() isPaused,
    required Future<void> Function() checkpoint,
    required void Function(TaskProgress progress) reportProgress,
  })  : _isPaused = isPaused,
        _checkpoint = checkpoint,
        _reportProgress = reportProgress;

  final String taskId;
  final BackgroundTaskBinding binding;
  final CancelToken cancelToken;
  final BackgroundTaskWriteback writeback;

  final bool Function() _isPaused;
  final Future<void> Function() _checkpoint;
  final void Function(TaskProgress progress) _reportProgress;

  bool get isPaused => _isPaused();

  /// Cooperatively waits while paused and returns promptly on cancellation.
  Future<void> checkpoint() => _checkpoint();

  /// Emits a [TaskProgress] update to listeners and updates the Task Center snapshot.
  void reportProgress(TaskProgress progress) => _reportProgress(progress);
}

typedef BackgroundTaskWork = Future<Result<void, EchoError>> Function(
  BackgroundTaskExecutionContext context,
);

/// Domain port for the global Task Center managing cross-library background
/// tasks (D22–D24) without switching or switching away from the foreground study library.
abstract interface class BackgroundTaskCenterPort {
  List<BackgroundTaskSnapshot> get tasks;

  BackgroundTaskSnapshot? snapshotOf(String taskId);

  Stream<List<BackgroundTaskSnapshot>> watchTasks();

  Stream<TaskProgress>? watchProgress(String taskId);

  TaskHandle<BackgroundTaskSnapshot> submit({
    required String taskType,
    required String title,
    required BackgroundTaskBinding binding,
    required BackgroundTaskWork work,
    bool autoStart = true,
    String? originDeviceId,
    String? taskId,
  });

  Result<void, EchoError> start(String taskId);

  Result<void, EchoError> pause(String taskId);

  Result<void, EchoError> resume(String taskId);

  Result<void, EchoError> cancel(String taskId, [String? reason]);

  Result<TaskHandle<BackgroundTaskSnapshot>, EchoError> retry(String taskId);

  Future<void> dispose();
}

final class _ManagedTaskEntry {
  _ManagedTaskEntry({
    required this.id,
    required this.taskType,
    required this.title,
    required this.binding,
    required this.work,
    required this.snapshot,
    required this.manualStartOnly,
    required this.originDeviceId,
    required this.cancelToken,
    required this.resultCompleter,
  }) : progressController = StreamController<TaskProgress>.broadcast();

  final String id;
  final String taskType;
  final String title;
  final BackgroundTaskBinding binding;
  final BackgroundTaskWork work;
  final String? originDeviceId;

  BackgroundTaskSnapshot snapshot;
  bool manualStartOnly;
  int runEpoch = 0;
  bool started = false;
  bool writeInFlight = false;
  EchoError? staleWriteError;
  CancelToken cancelToken;
  Completer<void>? pauseCompleter;
  StreamController<TaskProgress> progressController;
  Completer<Result<BackgroundTaskSnapshot, EchoError>> resultCompleter;

  void releasePauseWaiter() {
    final waiter = pauseCompleter;
    pauseCompleter = null;
    if (waiter != null && !waiter.isCompleted) {
      waiter.complete();
    }
  }

  TaskHandle<BackgroundTaskSnapshot> resetForRetry({
    required int updatedAtMs,
  }) {
    final token = CancelToken();
    final nextCompleter =
        Completer<Result<BackgroundTaskSnapshot, EchoError>>();
    if (!progressController.isClosed) {
      unawaited(progressController.close());
    }
    progressController = StreamController<TaskProgress>.broadcast();
    runEpoch++;
    started = false;
    writeInFlight = false;
    staleWriteError = null;
    manualStartOnly = false;
    pauseCompleter = null;
    cancelToken = token;
    resultCompleter = nextCompleter;
    snapshot = snapshot.copyWith(
      status: BackgroundTaskStatus.queued,
      completed: 0,
      stageMessage: '',
      clearErrorCode: true,
      clearErrorMessage: true,
      clearCompletedAtMs: true,
      updatedAtMs: updatedAtMs,
    );
    return TaskHandle<BackgroundTaskSnapshot>(
      progress: progressController.stream,
      result: nextCompleter.future,
      cancelToken: token,
    );
  }
}

final class _ScopedTaskWriteback implements BackgroundTaskWriteback {
  const _ScopedTaskWriteback({
    required this.binding,
    required MediaLibraryPort mediaLibrary,
    required LearningRecordPort learningRecords,
    required Future<void> Function() checkpoint,
    required CancelToken Function() readCancelToken,
    required void Function(bool inFlight) setWriteInFlight,
    required void Function(EchoError err) recordStaleWriteError,
  })  : _mediaLibrary = mediaLibrary,
        _learningRecords = learningRecords,
        _checkpoint = checkpoint,
        _readCancelToken = readCancelToken,
        _setWriteInFlight = setWriteInFlight,
        _recordStaleWriteError = recordStaleWriteError;

  @override
  final BackgroundTaskBinding binding;

  final MediaLibraryPort _mediaLibrary;
  final LearningRecordPort _learningRecords;
  final Future<void> Function() _checkpoint;
  final CancelToken Function() _readCancelToken;
  final void Function(bool inFlight) _setWriteInFlight;
  final void Function(EchoError err) _recordStaleWriteError;

  Future<Result<T, EchoError>> _guardAndRun<T>({
    required String? targetMediaId,
    required Future<Result<T, EchoError>> Function(
      MediaTaskExpectation expectation,
    ) action,
  }) async {
    await _checkpoint();
    final token = _readCancelToken();
    if (token.isCancelled) {
      return Err<T, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: token.reason ?? '已取消',
        ),
      );
    }
    if (targetMediaId != binding.mediaId) {
      return Err<T, EchoError>(
        const EchoError(
          code: EchoErrorCode.invalidInput,
          message: '后台任务写回目标 mediaId 与发起绑定不一致',
        ),
      );
    }
    _setWriteInFlight(true);
    try {
      final result = await action(binding.toExpectation());
      if (result.isErr) {
        final err = result.errorOrNull!;
        if (err.code == EchoErrorCode.staleTarget ||
            err.code == EchoErrorCode.notFound) {
          _recordStaleWriteError(err);
        }
      }
      return result;
    } finally {
      _setWriteInFlight(false);
    }
  }

  @override
  Future<Result<MediaItemRecord, EchoError>> validateTarget() => _guardAndRun(
        targetMediaId: binding.mediaId,
        action: (expectation) => _mediaLibrary.validateTaskTarget(
          binding.libraryId,
          expectation,
        ),
      );

  @override
  Future<Result<void, EchoError>> updateMediaItem(MediaItemRecord item) =>
      _guardAndRun(
        targetMediaId: item.id,
        action: (expectation) => _mediaLibrary.updateMediaItem(
          binding.libraryId,
          item,
          expectation: expectation,
        ),
      );

  @override
  Future<Result<void, EchoError>> saveSubtitleBinding(
    SubtitleBindingRecord subtitleBinding, {
    SubtitlePayloadRecord? payload,
    List<SubtitleFtsDocument>? ftsCues,
  }) =>
      _guardAndRun(
        targetMediaId: subtitleBinding.mediaId,
        action: (expectation) => _mediaLibrary.saveSubtitleBinding(
          binding.libraryId,
          subtitleBinding,
          payload: payload,
          ftsCues: ftsCues,
          expectation: expectation,
        ),
      );

  @override
  Future<Result<void, EchoError>> replaceSubtitleFtsCues(
    String mediaId,
    List<SubtitleFtsDocument> cues,
  ) =>
      _guardAndRun(
        targetMediaId: mediaId,
        action: (expectation) => _mediaLibrary.replaceSubtitleFtsCues(
          binding.libraryId,
          mediaId,
          cues,
          expectation: expectation,
        ),
      );

  @override
  Future<Result<void, EchoError>> saveClip(ClipRecord clip) => _guardAndRun(
        targetMediaId: clip.mediaId,
        action: (expectation) => _learningRecords.saveClip(
          binding.libraryId,
          clip,
          expectation: expectation,
        ),
      );
}

/// Pure-Dart coordinator executing background tasks bound to explicit
/// `(libraryId, mediaId, sourceIdentity)` tuples (D22–D24).
///
/// Never reads a global foreground library pointer; switching study libraries
/// never pauses, cancels, or redirects running tasks. Writes always address
/// the originating [StudyLibraryId] with strict D24 [MediaTaskExpectation].
final class BackgroundTaskManager implements BackgroundTaskCenterPort {
  BackgroundTaskManager({
    required MediaLibraryPort mediaLibrary,
    required LearningRecordPort learningRecords,
    DomainEventBus? eventBus,
    int Function()? nowMs,
    this.maxConcurrentTasks = 2,
  })  : assert(maxConcurrentTasks >= 1, 'maxConcurrentTasks must be >= 1'),
        _mediaLibrary = mediaLibrary,
        _learningRecords = learningRecords,
        _eventBus = eventBus,
        _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  final MediaLibraryPort _mediaLibrary;
  final LearningRecordPort _learningRecords;
  final DomainEventBus? _eventBus;
  final int Function() _nowMs;
  final int maxConcurrentTasks;

  final List<_ManagedTaskEntry> _order = <_ManagedTaskEntry>[];
  final Map<String, _ManagedTaskEntry> _entries = <String, _ManagedTaskEntry>{};
  final Set<String> _activeRunKeys = <String>{};
  final StreamController<List<BackgroundTaskSnapshot>> _tasksController =
      StreamController<List<BackgroundTaskSnapshot>>.broadcast();
  bool _disposed = false;

  @override
  List<BackgroundTaskSnapshot> get tasks =>
      _order.map((e) => e.snapshot).toList(growable: false);

  @override
  BackgroundTaskSnapshot? snapshotOf(String taskId) =>
      _entries[taskId]?.snapshot;

  @override
  Stream<List<BackgroundTaskSnapshot>> watchTasks() => _tasksController.stream;

  @override
  Stream<TaskProgress>? watchProgress(String taskId) =>
      _entries[taskId]?.progressController.stream;

  Result<_ManagedTaskEntry, EchoError> _requireEntry(String taskId) {
    final entry = _entries[taskId];
    if (entry == null) {
      return const Err<_ManagedTaskEntry, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '任务不存在'),
      );
    }
    return Ok<_ManagedTaskEntry, EchoError>(entry);
  }

  TaskHandle<BackgroundTaskSnapshot> _rejectedHandle(EchoError error) {
    final token = CancelToken()..cancel(error.message);
    return TaskHandle<BackgroundTaskSnapshot>(
      progress: const Stream<TaskProgress>.empty(),
      result: Future<Result<BackgroundTaskSnapshot, EchoError>>.value(
        Err<BackgroundTaskSnapshot, EchoError>(error),
      ),
      cancelToken: token,
    );
  }

  @override
  TaskHandle<BackgroundTaskSnapshot> submit({
    required String taskType,
    required String title,
    required BackgroundTaskBinding binding,
    required BackgroundTaskWork work,
    bool autoStart = true,
    String? originDeviceId,
    String? taskId,
  }) {
    if (_disposed) {
      return _rejectedHandle(
        const EchoError(code: EchoErrorCode.cancelled, message: '任务中心已释放'),
      );
    }
    final resolvedId = (taskId != null && taskId.trim().isNotEmpty)
        ? taskId.trim()
        : UuidV7.generate();
    if (_entries.containsKey(resolvedId)) {
      return _rejectedHandle(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '任务 ID 已存在：$resolvedId',
        ),
      );
    }

    final now = _nowMs();
    final token = CancelToken();
    final resultCompleter =
        Completer<Result<BackgroundTaskSnapshot, EchoError>>();
    final entry = _ManagedTaskEntry(
      id: resolvedId,
      taskType: taskType,
      title: title,
      binding: binding,
      work: work,
      originDeviceId: originDeviceId,
      manualStartOnly: !autoStart,
      cancelToken: token,
      resultCompleter: resultCompleter,
      snapshot: BackgroundTaskSnapshot(
        id: resolvedId,
        taskType: taskType,
        title: title,
        binding: binding,
        status: BackgroundTaskStatus.queued,
        originDeviceId: originDeviceId,
        createdAtMs: now,
        updatedAtMs: now,
      ),
    );
    _entries[resolvedId] = entry;
    _order.insert(0, entry);
    _emitTasks();
    if (autoStart) {
      _drainQueue();
    }
    return TaskHandle<BackgroundTaskSnapshot>(
      progress: entry.progressController.stream,
      result: resultCompleter.future,
      cancelToken: token,
    );
  }

  @override
  Result<void, EchoError> start(String taskId) {
    final res = _requireEntry(taskId);
    if (res.isErr) return Err<void, EchoError>(res.errorOrNull!);
    final entry = res.valueOrNull!;
    if (!entry.snapshot.canStart) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '当前任务状态不支持开始'),
      );
    }
    entry.manualStartOnly = false;
    _drainQueue();
    return const Ok<void, EchoError>(null);
  }

  @override
  Result<void, EchoError> pause(String taskId) {
    final res = _requireEntry(taskId);
    if (res.isErr) return Err<void, EchoError>(res.errorOrNull!);
    final entry = res.valueOrNull!;
    if (!entry.snapshot.canPause) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '当前任务状态不支持暂停'),
      );
    }
    entry.pauseCompleter ??= Completer<void>();
    entry.snapshot = entry.snapshot.copyWith(
      status: BackgroundTaskStatus.paused,
      stageMessage: '已暂停',
      updatedAtMs: _nowMs(),
    );
    _emitTasks();
    return const Ok<void, EchoError>(null);
  }

  @override
  Result<void, EchoError> resume(String taskId) {
    final res = _requireEntry(taskId);
    if (res.isErr) return Err<void, EchoError>(res.errorOrNull!);
    final entry = res.valueOrNull!;
    if (!entry.snapshot.canResume) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '当前任务状态不支持继续'),
      );
    }
    entry.releasePauseWaiter();
    entry.snapshot = entry.snapshot.copyWith(
      status: BackgroundTaskStatus.running,
      stageMessage: '继续执行中',
      updatedAtMs: _nowMs(),
    );
    _emitTasks();
    return const Ok<void, EchoError>(null);
  }

  @override
  Result<void, EchoError> cancel(String taskId, [String? reason]) {
    final res = _requireEntry(taskId);
    if (res.isErr) return Err<void, EchoError>(res.errorOrNull!);
    final entry = res.valueOrNull!;
    if (!entry.snapshot.canCancel) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '当前任务状态不支持取消'),
      );
    }
    final cancelMsg = reason ?? '已取消';
    entry.cancelToken.cancel(cancelMsg);
    entry.releasePauseWaiter();

    // Never falsify cancellation while a target SQLite writeback tx is active;
    // the in-flight tx resolves honestly as completed or stale once it exits.
    if (entry.writeInFlight) {
      return const Ok<void, EchoError>(null);
    }

    final activeEpoch = entry.runEpoch;
    _activeRunKeys.remove('${entry.id}:$activeEpoch');
    entry.runEpoch++;
    _finalizeEntry(
      entry,
      status: BackgroundTaskStatus.cancelled,
      error: EchoError(code: EchoErrorCode.cancelled, message: cancelMsg),
    );
    _drainQueue();
    return const Ok<void, EchoError>(null);
  }

  @override
  Result<TaskHandle<BackgroundTaskSnapshot>, EchoError> retry(String taskId) {
    if (_disposed) {
      return const Err<TaskHandle<BackgroundTaskSnapshot>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '任务中心已释放'),
      );
    }
    final res = _requireEntry(taskId);
    if (res.isErr) {
      return Err<TaskHandle<BackgroundTaskSnapshot>, EchoError>(
        res.errorOrNull!,
      );
    }
    final entry = res.valueOrNull!;
    if (entry.snapshot.status == BackgroundTaskStatus.stale) {
      return const Err<TaskHandle<BackgroundTaskSnapshot>, EchoError>(
        EchoError(
          code: EchoErrorCode.staleTarget,
          message: '结果已过期，无法重试',
        ),
      );
    }
    if (!entry.snapshot.canRetry) {
      return const Err<TaskHandle<BackgroundTaskSnapshot>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '当前任务状态不支持重试'),
      );
    }

    final handle = entry.resetForRetry(updatedAtMs: _nowMs());
    _emitTasks();
    _drainQueue();
    return Ok<TaskHandle<BackgroundTaskSnapshot>, EchoError>(handle);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final entry in _order) {
      if (entry.snapshot.canCancel) {
        entry.cancelToken.cancel('任务中心已释放');
        entry.releasePauseWaiter();
        entry.runEpoch++;
        // Always complete resultCompleter on dispose so no caller hangs forever,
        // even if a SQLite writeback was still in flight.
        _finalizeEntry(
          entry,
          status: BackgroundTaskStatus.cancelled,
          error: const EchoError(
            code: EchoErrorCode.cancelled,
            message: '任务中心已释放',
          ),
          emitTasksUpdate: false,
        );
      }
      if (!entry.progressController.isClosed) {
        await entry.progressController.close();
      }
    }
    _activeRunKeys.clear();
    await _tasksController.close();
  }

  void _drainQueue() {
    if (_disposed) return;
    // Start oldest eligible queued tasks first while keeping UI newest-first.
    for (final entry in _order.reversed) {
      if (_activeRunKeys.length >= maxConcurrentTasks) break;
      if (entry.snapshot.status == BackgroundTaskStatus.queued &&
          !entry.manualStartOnly &&
          !entry.started) {
        _launchEntry(entry);
      }
    }
  }

  void _launchEntry(_ManagedTaskEntry entry) {
    final epoch = ++entry.runEpoch;
    final runKey = '${entry.id}:$epoch';
    final token = entry.cancelToken;
    entry.started = true;
    entry.staleWriteError = null;
    _activeRunKeys.add(runKey);
    entry.snapshot = entry.snapshot.copyWith(
      status: BackgroundTaskStatus.running,
      updatedAtMs: _nowMs(),
    );
    _emitTasks();

    Future<void> checkpoint() async {
      while (entry.runEpoch == epoch && !token.isCancelled) {
        final waiter = entry.pauseCompleter;
        if (waiter == null) return;
        await waiter.future;
      }
    }

    final writeback = _ScopedTaskWriteback(
      binding: entry.binding,
      mediaLibrary: _mediaLibrary,
      learningRecords: _learningRecords,
      checkpoint: checkpoint,
      readCancelToken: () => token,
      setWriteInFlight: (inFlight) {
        if (entry.runEpoch == epoch) entry.writeInFlight = inFlight;
      },
      recordStaleWriteError: (err) {
        if (entry.runEpoch == epoch) entry.staleWriteError = err;
      },
    );

    final ctx = BackgroundTaskExecutionContext(
      taskId: entry.id,
      binding: entry.binding,
      cancelToken: token,
      writeback: writeback,
      isPaused: () =>
          entry.runEpoch == epoch &&
          entry.snapshot.status == BackgroundTaskStatus.paused,
      checkpoint: checkpoint,
      reportProgress: (progress) => _emitProgress(entry, epoch, token, progress),
    );

    unawaited(_executeAttempt(entry, epoch, runKey, token, ctx));
  }

  Future<void> _executeAttempt(
    _ManagedTaskEntry entry,
    int epoch,
    String runKey,
    CancelToken token,
    BackgroundTaskExecutionContext ctx,
  ) async {
    Result<void, EchoError> outcome;
    try {
      outcome = await entry.work(ctx);
    } catch (e) {
      outcome = Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: '后台任务执行失败',
          cause: e,
        ),
      );
    } finally {
      _activeRunKeys.remove(runKey);
    }

    if (_disposed || entry.runEpoch != epoch || entry.snapshot.isFinished) {
      _drainQueue();
      return;
    }
    _resolveAttemptOutcome(entry, token, outcome);
    _drainQueue();
  }

  void _emitProgress(
    _ManagedTaskEntry entry,
    int epoch,
    CancelToken token,
    TaskProgress progress,
  ) {
    if (_disposed || entry.runEpoch != epoch || token.isCancelled) return;
    entry.snapshot = entry.snapshot.copyWith(
      completed: progress.completed,
      total: progress.total,
      stageMessage: progress.message,
      updatedAtMs: _nowMs(),
    );
    if (!entry.progressController.isClosed) {
      entry.progressController.add(progress);
    }
    _emitTasks();
  }

  void _resolveAttemptOutcome(
    _ManagedTaskEntry entry,
    CancelToken token,
    Result<void, EchoError> outcome,
  ) {
    // Only D24 writeback rejections (staleTarget or notFound from writeback)
    // or explicit staleTarget errors mark the task non-retryably stale.
    // Unrelated work-phase notFound errors (e.g. missing input file) stay failed.
    final staleErr = entry.staleWriteError ??
        (outcome.isErr && outcome.errorOrNull!.code == EchoErrorCode.staleTarget
            ? outcome.errorOrNull!
            : null);

    if (staleErr != null) {
      final msg = staleErr.message.contains('结果已过期')
          ? staleErr.message
          : '结果已过期：${staleErr.message}';
      _finalizeEntry(
        entry,
        status: BackgroundTaskStatus.stale,
        error: EchoError(
          code: staleErr.code,
          message: msg,
          cause: staleErr.cause,
        ),
      );
      return;
    }
    if (outcome.isOk) {
      final total = entry.snapshot.total > 0 ? entry.snapshot.total : 1;
      _finalizeEntry(
        entry,
        status: BackgroundTaskStatus.completed,
        completed: total,
        total: total,
      );
      return;
    }
    final err = outcome.errorOrNull!;
    if (err.code == EchoErrorCode.cancelled || token.isCancelled) {
      _finalizeEntry(
        entry,
        status: BackgroundTaskStatus.cancelled,
        error: EchoError(
          code: EchoErrorCode.cancelled,
          message: token.reason ?? err.message,
        ),
      );
      return;
    }
    _finalizeEntry(
      entry,
      status: BackgroundTaskStatus.failed,
      error: err,
    );
  }

  void _finalizeEntry(
    _ManagedTaskEntry entry, {
    required BackgroundTaskStatus status,
    EchoError? error,
    int? completed,
    int? total,
    bool emitTasksUpdate = true,
  }) {
    final now = _nowMs();
    final finalCompleted = completed ?? entry.snapshot.completed;
    final finalTotal = total ?? entry.snapshot.total;
    final message = switch (status) {
      BackgroundTaskStatus.completed => '已完成',
      BackgroundTaskStatus.stale => error?.message ?? '结果已过期',
      BackgroundTaskStatus.cancelled => error?.message ?? '已取消',
      BackgroundTaskStatus.failed => error?.message ?? '执行失败',
      _ => entry.snapshot.stageMessage,
    };

    entry.pauseCompleter = null;
    entry.snapshot = entry.snapshot.copyWith(
      status: status,
      completed: finalCompleted,
      total: finalTotal,
      stageMessage: message,
      errorCode: error?.code,
      clearErrorCode: error == null,
      errorMessage: error?.message,
      clearErrorMessage: error == null,
      updatedAtMs: now,
      completedAtMs: now,
    );

    final progressCtrl = entry.progressController;
    if (!progressCtrl.isClosed) {
      progressCtrl.add(
        TaskProgress(
          completed: finalCompleted,
          total: finalTotal,
          message: message,
          isDone: true,
        ),
      );
      unawaited(progressCtrl.close());
    }

    if (!entry.resultCompleter.isCompleted) {
      if (status == BackgroundTaskStatus.completed) {
        entry.resultCompleter.complete(
          Ok<BackgroundTaskSnapshot, EchoError>(entry.snapshot),
        );
      } else {
        entry.resultCompleter.complete(
          Err<BackgroundTaskSnapshot, EchoError>(
            error ??
                EchoError(
                  code: status == BackgroundTaskStatus.cancelled
                      ? EchoErrorCode.cancelled
                      : EchoErrorCode.unknown,
                  message: message,
                ),
          ),
        );
      }
    }

    if (emitTasksUpdate) {
      _emitTasks();
    }

    // Emit strictly library-scoped notification; never touch active library.
    _eventBus?.emit(
      BackgroundTaskCompletedEvent(
        taskId: entry.id,
        libraryId: entry.binding.libraryId,
        mediaId: entry.binding.mediaId,
        status: status,
      ),
    );
  }

  void _emitTasks() {
    if (!_tasksController.isClosed) {
      _tasksController.add(tasks);
    }
  }
}
