import 'dart:async';

import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_test/flutter_test.dart';

final class _InMemoryQuarantineStore implements LibraryBackfillQuarantineStore {
  final Map<String, Set<String>> inFlight = <String, Set<String>>{};
  final Map<String, Set<String>> quarantined = <String, Set<String>>{};

  @override
  Set<String> readInFlightKeys(String libraryCode) =>
      Set<String>.unmodifiable(inFlight[libraryCode] ?? const <String>{});

  @override
  Set<String> readQuarantinedKeys(String libraryCode) =>
      Set<String>.unmodifiable(quarantined[libraryCode] ?? const <String>{});

  @override
  Future<void> markInFlight(String libraryCode, String key) async {
    inFlight.putIfAbsent(libraryCode, () => <String>{}).add(key);
  }

  @override
  Future<void> clearInFlight(String libraryCode, String key) async {
    inFlight[libraryCode]?.remove(key);
  }

  @override
  Future<void> quarantine(String libraryCode, String key) async {
    quarantined.putIfAbsent(libraryCode, () => <String>{}).add(key);
  }

  @override
  Future<void> remove(String libraryCode, String key) async {
    inFlight[libraryCode]?.remove(key);
    quarantined[libraryCode]?.remove(key);
  }
}

final class _StubLibraryPort implements LibraryDataPort {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LibraryEntryVm _videoEntry({
  required String id,
  required String title,
  required String sourceUri,
  int durationMs = 0,
  String? coverBlobHash,
}) {
  return LibraryEntryVm(
    id: id,
    title: title,
    mediaType: 'video',
    sourceScheme: 'local',
    sourceLabel: '本地',
    durationMs: durationMs,
    lastPositionMs: 0,
    sourceUri: sourceUri,
    coverBlobHash: coverBlobHash,
    sourceStatus: LibrarySourceStatusVm.available,
    isContainer: false,
    episodeCount: 0,
    updatedAt: 1000,
  );
}

void main() {
  test(
      'crashed mid-probe entry is promoted to persistent quarantine on restart while healthy entries still backfill',
      () async {
    final store = _InMemoryQuarantineStore();
    final badEntry = _videoEntry(
      id: 'bad_long_video',
      title: 'Huge4K',
      sourceUri: 'phasset://BAD-LONG%2FL0%2F001/Huge4K.mov',
    );
    final goodShortEntry = _videoEntry(
      id: 'good_short_video',
      title: 'Short10s',
      sourceUri: 'phasset://GOOD-SHORT%2FL0%2F001/Short10s.mov',
    );

    // Simulate process #1 crashing/Jetsam-killed mid-probe on bad_long_video.
    await store.markInFlight('en', 'bad_long_video');

    // Process #2 starts fresh with an empty in-memory controller state.
    final probedIds = <String>[];
    final controller = LibraryBackfillController(
      initialLibraryCode: 'en',
      quarantineStore: store,
      readActions: () => LibraryUiActions(
        libraryPort: _StubLibraryPort(),
        backfiller: (entry, {cancelToken, onPartialUpdate}) async {
          probedIds.add(entry.id);
          return true;
        },
      ),
      onInvalidateCover: (_) {},
      onRefreshLibrary: () {},
    );
    addTearDown(controller.dispose);

    controller.scheduleForEntries(
      <LibraryEntryVm>[badEntry, goodShortEntry],
      libraryCode: 'en',
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // Bad entry was quarantined, skipped on startup, and surfaced as failed.
    expect(probedIds, <String>['good_short_video']);
    expect(store.readInFlightKeys('en'), isEmpty);
    expect(store.readQuarantinedKeys('en'), <String>{'bad_long_video'});
    expect(
      controller.state.phaseFor('bad_long_video'),
      LibraryBackfillPhase.failed,
    );
    expect(
      controller.state.phaseFor('good_short_video'),
      LibraryBackfillPhase.completed,
    );

    // Process #3 restarts again: bad_long_video stays quarantined.
    final probedOnLaunch3 = <String>[];
    final controller3 = LibraryBackfillController(
      initialLibraryCode: 'en',
      quarantineStore: store,
      readActions: () => LibraryUiActions(
        libraryPort: _StubLibraryPort(),
        backfiller: (entry, {cancelToken, onPartialUpdate}) async {
          probedOnLaunch3.add(entry.id);
          return true;
        },
      ),
      onInvalidateCover: (_) {},
      onRefreshLibrary: () {},
    );
    addTearDown(controller3.dispose);

    controller3.scheduleForEntries(<LibraryEntryVm>[badEntry], libraryCode: 'en');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(probedOnLaunch3, isEmpty);
    expect(
      controller3.state.phaseFor('bad_long_video'),
      LibraryBackfillPhase.failed,
    );
  });

  test('normal completion and library-switch cancellation clear inFlight without quarantining',
      () async {
    final store = _InMemoryQuarantineStore();
    final slowStarted = Completer<void>();
    final slowRelease = Completer<void>();
    final slowEntry = _videoEntry(
      id: 'slow_video',
      title: 'SlowClip',
      sourceUri: 'phasset://SLOW%2FL0%2F001/SlowClip.mov',
    );

    final controller = LibraryBackfillController(
      initialLibraryCode: 'en',
      quarantineStore: store,
      readActions: () => LibraryUiActions(
        libraryPort: _StubLibraryPort(),
        backfiller: (entry, {cancelToken, onPartialUpdate}) async {
          if (!slowStarted.isCompleted) slowStarted.complete();
          await slowRelease.future;
          return false;
        },
      ),
      onInvalidateCover: (_) {},
      onRefreshLibrary: () {},
    );
    addTearDown(controller.dispose);

    controller.scheduleForEntries(<LibraryEntryVm>[slowEntry], libraryCode: 'en');
    await slowStarted.future;
    expect(store.readInFlightKeys('en'), <String>{'slow_video'});

    // Switch library cancels work; once the task unwinds, inFlight is cleared.
    controller.syncActiveLibrary('es');
    slowRelease.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(store.readInFlightKeys('en'), isEmpty);
    expect(store.readQuarantinedKeys('en'), isEmpty);
  });
}
