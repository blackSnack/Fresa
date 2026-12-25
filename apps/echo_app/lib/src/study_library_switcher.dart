import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'composition_root.dart';
import 'providers.dart';

/// Immutable snapshot of the currently active media playback session, captured
/// before committing a `A -> B` study library switch.
final class ActivePlaybackSnapshot {
  const ActivePlaybackSnapshot({
    required this.mediaId,
    required this.positionMs,
    required this.durationMs,
    required this.isPlaying,
  });

  final String mediaId;
  final int positionMs;
  final int durationMs;
  final bool isPlaying;
}

/// Mutable shell-attached reader so `EchoShell` can register live playback
/// snapshot inspection without mutating Riverpod `StateProvider`s in `initState`.
final class ActivePlaybackRegistry {
  ActivePlaybackSnapshot? Function()? _reader;

  void attach(ActivePlaybackSnapshot? Function() reader) {
    _reader = reader;
  }

  void detach(ActivePlaybackSnapshot? Function() reader) {
    if (identical(_reader, reader)) {
      _reader = null;
    }
  }

  ActivePlaybackSnapshot? readSnapshot() => _reader?.call();
}

/// Bridge callbacks used by [StudyLibrarySwitchController] during commit.
final class ActivePlaybackBridge {
  const ActivePlaybackBridge({
    required this.readSnapshot,
    required this.stopPlayback,
    required this.closeMiniPlayer,
  });

  final ActivePlaybackSnapshot? Function() readSnapshot;
  final Future<void> Function() stopPlayback;
  final void Function() closeMiniPlayer;
}

/// Live UI state of a `A -> B` study library switch (drives confirm-button
/// loading indicator without adding new blocking modals).
final class StudyLibrarySwitchState {
  const StudyLibrarySwitchState({
    required this.activeLibraryId,
    this.pendingLibraryId,
    this.isSwitching = false,
    this.lastError,
  });

  final StudyLibraryId activeLibraryId;
  final StudyLibraryId? pendingLibraryId;
  final bool isSwitching;
  final EchoError? lastError;
}

/// Outcome returned when [StudyLibrarySwitchController.switchTo] completes.
final class StudyLibrarySwitchResult {
  const StudyLibrarySwitchResult({
    required this.previousLibraryId,
    required this.activeLibraryId,
    required this.savedMediaId,
    required this.savedPositionMs,
    required this.stoppedPlayback,
    required this.closedMiniPlayer,
    required this.levelLabel,
    required this.cefrLevel,
    required this.vocabPrefs,
  });

  final StudyLibraryId previousLibraryId;
  final StudyLibraryId activeLibraryId;
  final String? savedMediaId;
  final int? savedPositionMs;
  final bool stoppedPlayback;
  final bool closedMiniPlayer;
  final String levelLabel;
  final CefrLevel cefrLevel;
  final VocabRecognitionPrefs vocabPrefs;
}

/// Holds the active floating mini-player request rendered by `EchoShell`.
final echoMiniPlayerRequestProvider =
    StateProvider<PlayerLaunchRequest?>((ref) => null);

/// Bumped ONLY after a study library switch commits so `EchoShell` closes the
/// mini-player and clears stale media/container selections from the old library.
final librarySwitchResetTickProvider = StateProvider<int>((ref) => 0);

/// Shell playback snapshot registry read by [activePlaybackBridgeProvider].
final activePlaybackRegistryProvider = Provider<ActivePlaybackRegistry>(
  (ref) => ActivePlaybackRegistry(),
);

/// Composition-root playback bridge wired to `EchoShell`, `playerMediaEngineProvider`,
/// `casAudioBytesPlayerProvider`, and `pronunciationSpeakerProvider`.
final activePlaybackBridgeProvider = Provider<ActivePlaybackBridge>((ref) {
  final registry = ref.watch(activePlaybackRegistryProvider);
  return ActivePlaybackBridge(
    readSnapshot: registry.readSnapshot,
    stopPlayback: () async {
      await ref.read(playerMediaEngineProvider).pause();
      await ref.read(casAudioBytesPlayerProvider).stop();
      await ref.read(pronunciationSpeakerProvider).stop();
    },
    closeMiniPlayer: () {
      ref.read(echoMiniPlayerRequestProvider.notifier).state = null;
      ref.read(librarySwitchResetTickProvider.notifier).state++;
    },
  );
});

/// Callback invoked only at the commit point of a verified library switch.
typedef StudyLibraryCommitCallback = void Function({
  required StudyLibraryId targetLibraryId,
  required String levelLabel,
  required CefrLevel cefrLevel,
  required VocabRecognitionPrefs vocabPrefs,
});

/// Implements the strict "先验后切" (`A -> B`) study library switch use case
/// (ADR-0008, D28):
/// 1. Save `A`'s active playback progress (abort/rollback on error).
/// 2. Lazily open & verify `study_B.sqlite` on a background isolate (unused
///    languages are never pre-created).
/// 3. Pin `B`, read `B`'s authoritative profile & vocab prefs, and persist the
///    global active library pointer.
/// 4. ONLY after all verification succeeds and the switch is not cancelled,
///    stop `A`'s playback, close the mini-player, update foreground pointers,
///    refresh dependent tabs, unpin `A`, and emit [LanguageChangedEvent].
/// 5. On failure or cancellation at any point prior to commit, roll back cleanly
///    leaving `A`'s playback, mini-player, current page, and pointer untouched.
final class StudyLibrarySwitchController
    extends StateNotifier<StudyLibrarySwitchState> {
  StudyLibrarySwitchController({
    required StudyLibraryId initialLibraryId,
    required GlobalStoragePort globalStorage,
    required StudyLibraryLifecyclePort lifecycle,
    required MediaLibraryPort mediaLibrary,
    required ActivePlaybackBridge playbackBridge,
    required DomainEventBus eventBus,
    required StudyLibraryCommitCallback onCommitted,
    EchoLogger? logger,
  })  : _globalStorage = globalStorage,
        _lifecycle = lifecycle,
        _mediaLibrary = mediaLibrary,
        _playbackBridge = playbackBridge,
        _eventBus = eventBus,
        _onCommitted = onCommitted,
        _logger = logger,
        super(StudyLibrarySwitchState(activeLibraryId: initialLibraryId));

  final GlobalStoragePort _globalStorage;
  final StudyLibraryLifecyclePort _lifecycle;
  final MediaLibraryPort _mediaLibrary;
  final ActivePlaybackBridge _playbackBridge;
  final DomainEventBus _eventBus;
  final StudyLibraryCommitCallback _onCommitted;
  final EchoLogger? _logger;
  final StreamController<TaskProgress> _progressController =
      StreamController<TaskProgress>.broadcast();
  int _switchEpoch = 0;

  /// Broadcast progress stream covering the multi-step verify-then-switch flow.
  Stream<TaskProgress> get progressStream => _progressController.stream;

  @override
  void dispose() {
    unawaited(_progressController.close());
    super.dispose();
  }

  void _emitProgress(int completed, String message, {bool isDone = false}) {
    if (!_progressController.isClosed) {
      _progressController.add(
        TaskProgress(
          completed: completed,
          total: 5,
          message: message,
          isDone: isDone,
        ),
      );
    }
  }

  Future<Result<StudyLibrarySwitchResult, EchoError>> switchTo(
    StudyLibraryId targetLibraryId, {
    CancelToken? cancelToken,
  }) async {
    if (state.isSwitching) {
      return const Err<StudyLibrarySwitchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '正在切换学习语库，请稍候',
        ),
      );
    }

    final previousId = state.activeLibraryId;
    if (targetLibraryId == previousId) {
      final hydratedRes = await readLibraryProfileAndVocabPrefs(
        lifecycle: _lifecycle,
        libraryId: previousId,
      );
      if (hydratedRes.isErr) {
        return Err<StudyLibrarySwitchResult, EchoError>(
          hydratedRes.errorOrNull!,
        );
      }
      final hydrated = hydratedRes.valueOrNull!;
      return Ok<StudyLibrarySwitchResult, EchoError>(
        StudyLibrarySwitchResult(
          previousLibraryId: previousId,
          activeLibraryId: previousId,
          savedMediaId: null,
          savedPositionMs: null,
          stoppedPlayback: false,
          closedMiniPlayer: false,
          levelLabel: hydrated.levelLabel,
          cefrLevel: hydrated.cefrLevel,
          vocabPrefs: hydrated.vocabPrefs,
        ),
      );
    }

    final myEpoch = ++_switchEpoch;
    state = StudyLibrarySwitchState(
      activeLibraryId: previousId,
      pendingLibraryId: targetLibraryId,
      isSwitching: true,
    );

    Result<StudyLibrarySwitchResult, EchoError> rollback(EchoError error) {
      if (mounted && _switchEpoch == myEpoch) {
        state = StudyLibrarySwitchState(
          activeLibraryId: previousId,
          isSwitching: false,
          lastError: error,
        );
      }
      _emitProgress(0, error.code.name, isDone: true);
      return Err<StudyLibrarySwitchResult, EchoError>(error);
    }

    EchoError cancelledError() => EchoError(
          code: EchoErrorCode.cancelled,
          message: cancelToken?.reason ?? '已取消切换学习语库',
        );

    Future<Result<StudyLibrarySwitchResult, EchoError>> unpinAndRollback(
      EchoError error,
    ) async {
      final stillOwned = state.activeLibraryId != targetLibraryId &&
          (state.pendingLibraryId == targetLibraryId ||
              _switchEpoch == myEpoch);
      if (stillOwned) {
        final unpinRes =
            await _lifecycle.unpinForegroundLibrary(targetLibraryId);
        if (unpinRes.isErr) {
          unawaited(
            _logger?.error(
              'Failed to unpin ${targetLibraryId.value} during switch rollback',
              unpinRes.errorOrNull!.cause,
            ),
          );
        }
      }
      return rollback(error);
    }

    var pinnedTarget = false;
    var persistedPointer = false;
    var committed = false;

    try {
      if (cancelToken?.isCancelled ?? false) {
        return rollback(cancelledError());
      }

      // Step 1: Persist A's playback progress before opening B.
      _emitProgress(0, 'save_progress');
      String? savedMediaId;
      int? savedPositionMs;
      final activeSnapshot = _playbackBridge.readSnapshot();
      if (activeSnapshot != null && activeSnapshot.mediaId.isNotEmpty) {
        final saveFuture = _mediaLibrary.updatePlaybackPosition(
          previousId,
          activeSnapshot.mediaId,
          activeSnapshot.positionMs,
          durationMs: activeSnapshot.durationMs > 0
              ? activeSnapshot.durationMs
              : null,
        );
        final racedSave = await _raceWithCancel(saveFuture, cancelToken);
        if (racedSave.cancelled) {
          return rollback(cancelledError());
        }
        final saveRes = racedSave.value!;
        if (saveRes.isErr) {
          return rollback(saveRes.errorOrNull!);
        }
        savedMediaId = activeSnapshot.mediaId;
        savedPositionMs =
            activeSnapshot.positionMs < 0 ? 0 : activeSnapshot.positionMs;
      }

      if (cancelToken?.isCancelled ?? false) {
        return rollback(cancelledError());
      }

      // Step 2: Lazily open & verify study_B.sqlite on a background isolate.
      _emitProgress(1, 'open_and_verify');
      final verifyFuture = _lifecycle.openAndVerifyLibrary(targetLibraryId);
      final racedVerify = await _raceWithCancel(verifyFuture, cancelToken);
      if (racedVerify.cancelled) {
        return rollback(cancelledError());
      }
      final verifyRes = racedVerify.value!;
      if (verifyRes.isErr) {
        return rollback(verifyRes.errorOrNull!);
      }

      if (cancelToken?.isCancelled ?? false) {
        return rollback(cancelledError());
      }

      // Step 3: Pin target library; epoch-guard late unpin so a later switch
      // pinning the same library is never accidentally unpinned.
      _emitProgress(2, 'pin_target');
      final pinFuture = _lifecycle.pinForegroundLibrary(targetLibraryId);
      final racedPin = await _raceWithCancel(pinFuture, cancelToken);
      if (racedPin.cancelled) {
        unawaited(
          pinFuture.then((lateRes) {
            if (!lateRes.isOk) return;
            final stillNeeded = mounted &&
                (state.activeLibraryId == targetLibraryId ||
                    state.pendingLibraryId == targetLibraryId);
            if (!stillNeeded) {
              unawaited(_lifecycle.unpinForegroundLibrary(targetLibraryId));
            }
          }),
        );
        return rollback(cancelledError());
      }
      final pinRes = racedPin.value!;
      if (pinRes.isErr) {
        return rollback(pinRes.errorOrNull!);
      }
      pinnedTarget = true;

      // Step 4: Hydrate B's authoritative profile & vocab prefs before commit.
      _emitProgress(3, 'hydrate_target');
      final hydratedFuture = readLibraryProfileAndVocabPrefs(
        lifecycle: _lifecycle,
        libraryId: targetLibraryId,
      );
      final racedHydrated = await _raceWithCancel(hydratedFuture, cancelToken);
      if (racedHydrated.cancelled) {
        return await unpinAndRollback(cancelledError());
      }
      final hydratedRes = racedHydrated.value!;
      if (hydratedRes.isErr) {
        return await unpinAndRollback(hydratedRes.errorOrNull!);
      }
      final hydrated = hydratedRes.valueOrNull!;

      if (cancelToken?.isCancelled ?? false) {
        return await unpinAndRollback(cancelledError());
      }

      // Step 5: Persist global active library pointer BEFORE stopping A.
      _emitProgress(4, 'persist_pointer');
      final persistRes =
          await _globalStorage.setActiveLibraryId(targetLibraryId);
      if (persistRes.isErr) {
        return await unpinAndRollback(persistRes.errorOrNull!);
      }
      persistedPointer = true;
      if (cancelToken?.isCancelled ?? false) {
        if (_switchEpoch == myEpoch) {
          final restoreRes = await _globalStorage.setActiveLibraryId(previousId);
          if (restoreRes.isErr) {
            unawaited(
              _logger?.error(
                'Failed to restore active library pointer to ${previousId.value}',
                restoreRes.errorOrNull!.cause,
              ),
            );
            return await unpinAndRollback(restoreRes.errorOrNull!);
          }
        }
        return await unpinAndRollback(cancelledError());
      }

      // Step 6: Commit point — stop A playback, close mini-player, update
      // foreground state, unpin A, emit notification event, and sync mirror.
      committed = true;
      try {
        await _playbackBridge.stopPlayback();
      } catch (e) {
        unawaited(
          _logger?.error(
            'Stopping playback during library switch commit failed',
            e,
          ),
        );
      }
      _playbackBridge.closeMiniPlayer();
      _onCommitted(
        targetLibraryId: targetLibraryId,
        levelLabel: hydrated.levelLabel,
        cefrLevel: hydrated.cefrLevel,
        vocabPrefs: hydrated.vocabPrefs,
      );

      final unpinPrevRes = await _lifecycle.unpinForegroundLibrary(previousId);
      if (unpinPrevRes.isErr) {
        unawaited(
          _logger?.error(
            'Failed to unpin previous library ${previousId.value} after commit',
            unpinPrevRes.errorOrNull!.cause,
          ),
        );
      }

      _eventBus.emit(
        LanguageChangedEvent(
          languageCode: targetLibraryId.value,
          cefrLevel: hydrated.levelLabel,
        ),
      );

      final mirrorRes = await _globalStorage.upsertLevelMirror(
        LanguageLevelMirrorRecord(
          languageCode: targetLibraryId.value,
          levelLabel: hydrated.levelLabel,
          updatedAt: hydrated.profileUpdatedAt ??
              DateTime.now().toUtc().millisecondsSinceEpoch,
        ),
      );
      if (mirrorRes.isErr) {
        unawaited(
          _logger?.error(
            'Failed to sync level mirror for ${targetLibraryId.value} after switch',
            mirrorRes.errorOrNull!.cause,
          ),
        );
      }

      if (mounted && _switchEpoch == myEpoch) {
        state = StudyLibrarySwitchState(
          activeLibraryId: targetLibraryId,
          isSwitching: false,
        );
      }
      _emitProgress(5, 'completed', isDone: true);

      return Ok<StudyLibrarySwitchResult, EchoError>(
        StudyLibrarySwitchResult(
          previousLibraryId: previousId,
          activeLibraryId: targetLibraryId,
          savedMediaId: savedMediaId,
          savedPositionMs: savedPositionMs,
          stoppedPlayback: true,
          closedMiniPlayer: true,
          levelLabel: hydrated.levelLabel,
          cefrLevel: hydrated.cefrLevel,
          vocabPrefs: hydrated.vocabPrefs,
        ),
      );
    } catch (e) {
      if (!committed) {
        if (persistedPointer && _switchEpoch == myEpoch) {
          final restoreRes = await _globalStorage.setActiveLibraryId(previousId);
          if (restoreRes.isErr) {
            unawaited(
              _logger?.error(
                'Failed to restore active library pointer after unexpected error',
                restoreRes.errorOrNull!.cause,
              ),
            );
          }
        }
        final error = EchoError(
          code: EchoErrorCode.storageError,
          message: '切换学习语库失败',
          cause: e,
        );
        return pinnedTarget ? unpinAndRollback(error) : rollback(error);
      }
      if (mounted && _switchEpoch == myEpoch) {
        state = StudyLibrarySwitchState(
          activeLibraryId: targetLibraryId,
          isSwitching: false,
        );
      }
      _emitProgress(5, 'completed', isDone: true);
      return Err<StudyLibrarySwitchResult, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '切换提交后的清理步骤出现异常',
          cause: e,
        ),
      );
    }
  }
}

Future<({bool cancelled, T? value})> _raceWithCancel<T>(
  Future<T> future,
  CancelToken? cancelToken,
) async {
  if (cancelToken == null) {
    return (cancelled: false, value: await future);
  }
  if (cancelToken.isCancelled) {
    return (cancelled: true, value: null);
  }
  final cancelCompleter = Completer<void>();
  void onCancel() {
    if (!cancelCompleter.isCompleted) {
      cancelCompleter.complete();
    }
  }

  cancelToken.addListener(onCancel);
  try {
    final raced = await Future.any<({bool cancelled, T? value})>(
      <Future<({bool cancelled, T? value})>>[
        future.then((val) => (cancelled: false, value: val)),
        cancelCompleter.future.then((_) => (cancelled: true, value: null)),
      ],
    );
    return raced;
  } finally {
    cancelToken.removeListener(onCancel);
  }
}

/// Composition-root provider for [StudyLibrarySwitchController].
///
/// Uses `ref.read` for [activeStudyLibraryIdProvider] so updating the active
/// library pointer on commit does not dispose the notifier mid-transition.
final studyLibrarySwitcherProvider =
    StateNotifierProvider<StudyLibrarySwitchController, StudyLibrarySwitchState>(
  (ref) {
    return StudyLibrarySwitchController(
      initialLibraryId: ref.read(activeStudyLibraryIdProvider),
      globalStorage: ref.watch(globalStoragePortProvider),
      lifecycle: ref.watch(studyLibraryLifecyclePortProvider),
      mediaLibrary: ref.watch(mediaLibraryPortProvider),
      playbackBridge: ref.watch(activePlaybackBridgeProvider),
      eventBus: ref.watch(domainEventBusProvider),
      logger: ref.watch(echoLoggerProvider),
      onCommitted: ({
        required StudyLibraryId targetLibraryId,
        required String levelLabel,
        required CefrLevel cefrLevel,
        required VocabRecognitionPrefs vocabPrefs,
      }) {
        ref.read(activeStudyLibraryIdProvider.notifier).state = targetLibraryId;
        ref.read(settingsActiveLanguageProvider.notifier).state =
            targetLibraryId.value;
        ref.read(dictationActiveLanguageProvider.notifier).state =
            targetLibraryId.value;
        ref.read(flashcardActiveLanguageProvider.notifier).state =
            targetLibraryId.value;
        ref.read(activeCefrLevelProvider.notifier).state = cefrLevel;
        ref.read(settingsCefrLevelProvider.notifier).state = cefrLevel;
        ref.read(dictationCefrLevelProvider.notifier).state = cefrLevel;
        ref.read(vocabRecognitionPrefsProvider.notifier).state = vocabPrefs;
        ref.read(settingsVocabPrefsProvider.notifier).state = vocabPrefs;
        ref.read(libraryRefreshTickProvider.notifier).state++;
        ref.read(settingsRefreshTickProvider.notifier).state++;
      },
    );
  },
);
