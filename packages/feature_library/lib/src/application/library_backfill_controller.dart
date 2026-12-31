import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:riverpod/riverpod.dart';

import 'library_providers.dart';
import 'library_view_models.dart';

/// Lifecycle phase of background metadata/cover backfill for a library entry.
enum LibraryBackfillPhase {
  /// Not queued or already has complete metadata.
  idle,

  /// Queued or actively probing media duration and/or cover frame.
  processing,

  /// Background probe finished (metadata updated or confirmed unavailable).
  completed,

  /// Background probe failed with an error; clearly distinct from [processing].
  failed,
}

/// Immutable UI-facing backfill status snapshot scoped to the active study
/// library.
final class LibraryBackfillState {
  const LibraryBackfillState({
    required this.libraryCode,
    this.phasesByEntryId = const <String, LibraryBackfillPhase>{},
  });

  final String libraryCode;
  final Map<String, LibraryBackfillPhase> phasesByEntryId;

  LibraryBackfillPhase phaseFor(String entryId) =>
      phasesByEntryId[entryId] ?? LibraryBackfillPhase.idle;

  LibraryBackfillState withEntryPhase(
    String entryId,
    LibraryBackfillPhase phase,
  ) {
    final current = phasesByEntryId[entryId] ?? LibraryBackfillPhase.idle;
    if (current == phase) return this;
    final next = Map<String, LibraryBackfillPhase>.of(phasesByEntryId);
    if (phase == LibraryBackfillPhase.idle) {
      next.remove(entryId);
    } else {
      next[entryId] = phase;
    }
    return LibraryBackfillState(
      libraryCode: libraryCode,
      phasesByEntryId: Map<String, LibraryBackfillPhase>.unmodifiable(next),
    );
  }
}

/// Pure-Dart application coordinator that serializes background metadata/cover
/// backfill for the active study library while isolating state across library
/// switches and view lifecycle transitions (#228).
///
/// Reuses [LibraryUiActions.backfillEntry] (backed by
/// `libraryMetadataBackfillerProvider`) without introducing a parallel task
/// manager or synthetic progress timers.
/// Durable store tracking in-flight and quarantined metadata backfill keys
/// across process restarts so a native crash or Jetsam kill mid-probe cannot
/// trap the app in an endless startup crash loop (#334).
abstract interface class LibraryBackfillQuarantineStore {
  /// Returns `true` when persisted state loaded cleanly. When `false`
  /// (corrupt state file or unreadable storage), callers MUST fail closed and
  /// skip automatic startup probes.
  bool get isHealthy;

  Set<String> readInFlightKeys(String libraryCode);
  Set<String> readQuarantinedKeys(String libraryCode);

  /// Atomically promotes all stale in-flight keys for [libraryCode] into
  /// persistent quarantine in a single serialized write. Returns the promoted
  /// keys on success, or `null` if persistence failed (fail-closed).
  Future<Set<String>?> promoteInFlightToQuarantine(String libraryCode);

  /// Durably marks [key] as in-flight before a probe starts.
  /// Returns `true` ONLY when persistence succeeded; on `false`, the caller
  /// MUST NOT start the probe.
  Future<bool> markInFlight(String libraryCode, String key);

  Future<void> clearInFlight(String libraryCode, String key);
  Future<void> quarantine(String libraryCode, String key);
  Future<void> remove(String libraryCode, String key);
}

final class LibraryBackfillController
    extends StateNotifier<LibraryBackfillState> {
  LibraryBackfillController({
    required String initialLibraryCode,
    required LibraryUiActions Function() readActions,
    required void Function(String coverHash) onInvalidateCover,
    required void Function() onRefreshLibrary,
    LibraryBackfillQuarantineStore? quarantineStore,
  })  : _readActions = readActions,
        _onInvalidateCover = onInvalidateCover,
        _onRefreshLibrary = onRefreshLibrary,
        _quarantineStore = quarantineStore,
        _activeLibraryCode = initialLibraryCode,
        super(LibraryBackfillState(libraryCode: initialLibraryCode));

  final LibraryUiActions Function() _readActions;
  final void Function(String coverHash) _onInvalidateCover;
  final void Function() _onRefreshLibrary;
  final LibraryBackfillQuarantineStore? _quarantineStore;

  final Map<String, Set<String>> _attemptedKeysByLibrary =
      <String, Set<String>>{};
  final Map<String, Map<String, LibraryBackfillPhase>> _phasesByLibrary =
      <String, Map<String, LibraryBackfillPhase>>{};
  final Set<String> _recoveredLibraries = <String>{};

  String _activeLibraryCode;
  int _generation = 0;
  CancelToken _activeCancelToken = CancelToken();
  Future<void> _chain = Future<void>.value();
  bool _disposed = false;
  bool _quarantineFailClosed = false;

  static String backfillKey(LibraryEntryVm entry) =>
      entry.isContainer ? '${entry.id}:${entry.episodeCount}' : entry.id;

  static bool isEligibleForBackfill(LibraryEntryVm entry) {
    if (entry.isHostedOnRemotePeer) return false;
    if (entry.sourceStatus != LibrarySourceStatusVm.available) return false;
    if ((entry.sourceUri ?? '').isEmpty) return false;
    if (entry.isContainer) return entry.mediaType == 'series';
    return true;
  }

  /// Whether [entry] visibly lacks metadata (cover or duration) so the card
  /// should surface a lightweight "解析中" indicator while probing.
  static bool needsVisibleProgress(LibraryEntryVm entry) {
    if (entry.durationMs <= 0) return true;
    final hasCoverHash = (entry.coverBlobHash ?? '').trim().isNotEmpty;
    if ((entry.mediaType == 'video' || entry.mediaType == 'series') &&
        !hasCoverHash) {
      return true;
    }
    return false;
  }

  /// Switches the active study library, immediately cancelling any in-flight
  /// probe for the previous library so stale callbacks can never mutate the
  /// newly active library.
  void syncActiveLibrary(String libraryCode) {
    if (_disposed || libraryCode == _activeLibraryCode) return;
    _cancelActiveWork('Switched active study library to $libraryCode');
    _activeLibraryCode = libraryCode;
    final saved = _phasesByLibrary[libraryCode];
    state = LibraryBackfillState(
      libraryCode: libraryCode,
      phasesByEntryId: saved == null
          ? const <String, LibraryBackfillPhase>{}
          : Map<String, LibraryBackfillPhase>.unmodifiable(saved),
    );
  }

  /// Schedules serial background metadata/cover backfill for any eligible
  /// entries in [entries] that have not yet been attempted in the active
  /// study library.
  void scheduleForEntries(
    List<LibraryEntryVm> entries, {
    String? libraryCode,
  }) {
    if (_disposed) return;
    final targetLibrary = libraryCode ?? _activeLibraryCode;
    if (targetLibrary != _activeLibraryCode) {
      syncActiveLibrary(targetLibrary);
    }

    final actions = _readActions();
    if (!actions.hasBackfiller) return;

    final attempted = _attemptedKeysByLibrary.putIfAbsent(
      targetLibrary,
      () => <String>{},
    );
    _recoverQuarantinedKeysIfNeeded(targetLibrary, attempted, entries);
    if (_quarantineFailClosed) {
      for (final entry in entries) {
        if (!isEligibleForBackfill(entry)) continue;
        final key = backfillKey(entry);
        attempted.add(key);
        if (needsVisibleProgress(entry)) {
          _setPhase(
            libraryCode: targetLibrary,
            generation: _generation,
            entryId: entry.id,
            phase: LibraryBackfillPhase.failed,
          );
        }
      }
      return;
    }
    final generation = _generation;
    final cancelToken = _activeCancelToken;

    for (final entry in entries) {
      if (!isEligibleForBackfill(entry)) continue;
      final key = backfillKey(entry);
      if (!attempted.add(key)) continue;

      final showProcessing = needsVisibleProgress(entry);
      if (showProcessing) {
        _setPhase(
          libraryCode: targetLibrary,
          generation: generation,
          entryId: entry.id,
          phase: LibraryBackfillPhase.processing,
        );
      }

      // Run metadata/cover probes sequentially so startup never spawns
      // multiple concurrent headless mpv/ANGLE instances.
      _chain = _chain.then((_) async {
        if (_isStale(generation, targetLibrary, cancelToken)) {
          attempted.remove(key);
          return;
        }
        var markedInFlight = false;
        try {
          if (_quarantineFailClosed) {
            _setPhase(
              libraryCode: targetLibrary,
              generation: generation,
              entryId: entry.id,
              phase: LibraryBackfillPhase.failed,
            );
            return;
          }

          final coverHash = entry.coverBlobHash;
          final coverPresent = coverHash != null &&
              coverHash.isNotEmpty &&
              await actions.hasCoverBytes(coverHash);
          if (_isStale(generation, targetLibrary, cancelToken)) {
            attempted.remove(key);
            return;
          }

          if (!entry.isContainer &&
              entry.durationMs > 0 &&
              (entry.mediaType != 'video' || coverPresent)) {
            _setPhase(
              libraryCode: targetLibrary,
              generation: generation,
              entryId: entry.id,
              phase: LibraryBackfillPhase.completed,
            );
            return;
          }

          // If an existing cover hash was dangling (missing CAS bytes), surface
          // processing now while re-extracting.
          if (!showProcessing &&
              (entry.mediaType == 'video' || entry.mediaType == 'series') &&
              !coverPresent) {
            _setPhase(
              libraryCode: targetLibrary,
              generation: generation,
              entryId: entry.id,
              phase: LibraryBackfillPhase.processing,
            );
          }

          final store = _quarantineStore;
          if (store != null) {
            final persisted = await store.markInFlight(targetLibrary, key);
            if (!persisted) {
              // Fail closed: never launch a potentially crashing probe if the
              // in-flight guard could not be durably persisted.
              _quarantineFailClosed = true;
              _setPhase(
                libraryCode: targetLibrary,
                generation: generation,
                entryId: entry.id,
                phase: LibraryBackfillPhase.failed,
              );
              return;
            }
            markedInFlight = true;
          }

          var refreshedByPartial = false;
          final needsDanglingCoverInvalidate =
              !coverPresent && coverHash != null && coverHash.isNotEmpty;
          var invalidatedDanglingCover = false;
          final changed = await actions.backfillEntry(
            entry,
            cancelToken: cancelToken,
            onPartialUpdate: () {
              if (_isStale(generation, targetLibrary, cancelToken)) return;
              refreshedByPartial = true;
              if (needsDanglingCoverInvalidate && !invalidatedDanglingCover) {
                invalidatedDanglingCover = true;
                _onInvalidateCover(coverHash);
              }
              _onRefreshLibrary();
            },
          );

          if (_isStale(generation, targetLibrary, cancelToken)) {
            attempted.remove(key);
            return;
          }

          if (changed) {
            if (needsDanglingCoverInvalidate && !invalidatedDanglingCover) {
              _onInvalidateCover(coverHash);
            }
            _onRefreshLibrary();
          } else if (refreshedByPartial) {
            // Partial updates already triggered refresh; no extra tick needed.
          }

          _setPhase(
            libraryCode: targetLibrary,
            generation: generation,
            entryId: entry.id,
            phase: LibraryBackfillPhase.completed,
          );
        } catch (_) {
          if (_isStale(generation, targetLibrary, cancelToken)) {
            attempted.remove(key);
            return;
          }
          _setPhase(
            libraryCode: targetLibrary,
            generation: generation,
            entryId: entry.id,
            phase: LibraryBackfillPhase.failed,
          );
        } finally {
          if (markedInFlight) {
            try {
              await _quarantineStore?.clearInFlight(targetLibrary, key);
            } catch (_) {
              // Best-effort cleanup must never block library rendering.
            }
          }
        }
      });
    }
  }

  /// Atomically promotes any in-flight keys left behind by a previous
  /// crashed/Jetsam'd process into persistent quarantine in a single serialized
  /// chain step before any probe can run.
  void _recoverQuarantinedKeysIfNeeded(
    String libraryCode,
    Set<String> attempted,
    List<LibraryEntryVm> entries,
  ) {
    final store = _quarantineStore;
    if (store == null) return;
    if (!store.isHealthy) {
      _quarantineFailClosed = true;
      return;
    }
    final firstVisit = _recoveredLibraries.add(libraryCode);
    final staleInFlight =
        firstVisit ? store.readInFlightKeys(libraryCode) : const <String>{};
    if (firstVisit && staleInFlight.isNotEmpty) {
      for (final key in staleInFlight) {
        attempted.add(key);
      }
      for (final entry in entries) {
        final key = backfillKey(entry);
        if (staleInFlight.contains(key)) {
          _setPhase(
            libraryCode: libraryCode,
            generation: _generation,
            entryId: entry.id,
            phase: LibraryBackfillPhase.failed,
          );
        }
      }
      _chain = _chain.then((_) async {
        final promoted = await store.promoteInFlightToQuarantine(libraryCode);
        if (promoted == null) {
          _quarantineFailClosed = true;
        }
      });
    }
    final quarantined = store.readQuarantinedKeys(libraryCode);
    if (quarantined.isEmpty) return;
    for (final entry in entries) {
      final key = backfillKey(entry);
      if (quarantined.contains(key)) {
        attempted.add(key);
        _setPhase(
          libraryCode: libraryCode,
          generation: _generation,
          entryId: entry.id,
          phase: LibraryBackfillPhase.failed,
        );
      }
    }
  }

  bool _isStale(int generation, String libraryCode, CancelToken token) =>
      _disposed ||
      generation != _generation ||
      libraryCode != _activeLibraryCode ||
      token.isCancelled;

  void _setPhase({
    required String libraryCode,
    required int generation,
    required String entryId,
    required LibraryBackfillPhase phase,
  }) {
    if (_disposed ||
        generation != _generation ||
        libraryCode != _activeLibraryCode) {
      return;
    }
    final map = _phasesByLibrary.putIfAbsent(
      libraryCode,
      () => <String, LibraryBackfillPhase>{},
    );
    if (phase == LibraryBackfillPhase.idle) {
      map.remove(entryId);
    } else {
      map[entryId] = phase;
    }
    state = state.withEntryPhase(entryId, phase);
  }

  void _cancelActiveWork(String reason) {
    _generation++;
    _activeCancelToken.cancel(reason);
    _activeCancelToken = CancelToken();

    // Any entries still marked processing in the previous library did not
    // finish; clear them back to idle so returning to that library can resume
    // cleanly without being stuck in loading.
    final prevMap = _phasesByLibrary[_activeLibraryCode];
    final prevAttempted = _attemptedKeysByLibrary[_activeLibraryCode];
    if (prevMap != null) {
      final stuckIds = prevMap.entries
          .where((e) => e.value == LibraryBackfillPhase.processing)
          .map((e) => e.key)
          .toList(growable: false);
      for (final id in stuckIds) {
        prevMap.remove(id);
        prevAttempted?.removeWhere((k) => k == id || k.startsWith('$id:'));
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _activeCancelToken.cancel('LibraryBackfillController disposed');
    super.dispose();
  }
}
