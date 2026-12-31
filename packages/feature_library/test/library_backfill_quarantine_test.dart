import 'dart:async';

import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_test/flutter_test.dart';

final class _InMemoryQuarantineStore implements LibraryBackfillQuarantineStore {
  _InMemoryQuarantineStore({
    this.isHealthy = true,
    this.failMarkInFlight = false,
    this.failPromote = false,
  });

  @override
  bool isHealthy;
  bool failMarkInFlight;
  bool failPromote;
  int promoteCalls = 0;

  final Map<String, Set<String>> inFlight = <String, Set<String>>{};
  final Map<String, Set<String>> quarantined = <String, Set<String>>{};

  @override
  Set<String> readInFlightKeys(String libraryCode) =>
      Set<String>.unmodifiable(inFlight[libraryCode] ?? const <String>{});

  @override
  Set<String> readQuarantinedKeys(String libraryCode) =>
      Set<String>.unmodifiable(quarantined[libraryCode] ?? const <String>{});

  @override
  Future<Set<String>?> promoteInFlightToQuarantine(String libraryCode) async {
    promoteCalls++;
    if (!isHealthy || failPromote) return null;
    final stale = inFlight.remove(libraryCode);
    if (stale == null || stale.isEmpty) return const <String>{};
    quarantined.putIfAbsent(libraryCode, () => <String>{}).addAll(stale);
    return Set<String>.unmodifiable(stale);
  }

  @override
  Future<bool> markInFlight(String libraryCode, String key) async {
    if (!isHealthy || failMarkInFlight) return false;
    inFlight.putIfAbsent(libraryCode, () => <String>{}).add(key);
    return true;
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
      'crashed mid-probe entry is atomically promoted to persistent quarantine on restart while healthy entries still backfill',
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

    await store.markInFlight('en', 'bad_long_video');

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

    expect(store.promoteCalls, 1);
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
  });

  test('markInFlight persistence failure fails closed and NEVER starts probe',
      () async {
    final store = _InMemoryQuarantineStore(failMarkInFlight: true);
    final entry = _videoEntry(
      id: 'risky_video',
      title: 'Risky4K',
      sourceUri: 'phasset://RISKY%2FL0%2F001/Risky4K.mov',
    );
    var probeStarted = false;
    final controller = LibraryBackfillController(
      initialLibraryCode: 'en',
      quarantineStore: store,
      readActions: () => LibraryUiActions(
        libraryPort: _StubLibraryPort(),
        backfiller: (entry, {cancelToken, onPartialUpdate}) async {
          probeStarted = true;
          return true;
        },
      ),
      onInvalidateCover: (_) {},
      onRefreshLibrary: () {},
    );
    addTearDown(controller.dispose);

    controller.scheduleForEntries(<LibraryEntryVm>[entry], libraryCode: 'en');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(probeStarted, isFalse);
    expect(
      controller.state.phaseFor('risky_video'),
      LibraryBackfillPhase.failed,
    );
  });

  test('unhealthy corrupt quarantine store fails closed and skips all auto-probes',
      () async {
    final store = _InMemoryQuarantineStore(isHealthy: false);
    final entry = _videoEntry(
      id: 'any_video',
      title: 'AnyClip',
      sourceUri: 'phasset://ANY%2FL0%2F001/AnyClip.mov',
    );
    var probeStarted = false;
    final controller = LibraryBackfillController(
      initialLibraryCode: 'en',
      quarantineStore: store,
      readActions: () => LibraryUiActions(
        libraryPort: _StubLibraryPort(),
        backfiller: (entry, {cancelToken, onPartialUpdate}) async {
          probeStarted = true;
          return true;
        },
      ),
      onInvalidateCover: (_) {},
      onRefreshLibrary: () {},
    );
    addTearDown(controller.dispose);

    controller.scheduleForEntries(<LibraryEntryVm>[entry], libraryCode: 'en');
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(probeStarted, isFalse);
    expect(
      controller.state.phaseFor('any_video'),
      LibraryBackfillPhase.failed,
    );
  });

  test('promoteInFlightToQuarantine failure fails closed before any subsequent probe',
      () async {
    final store = _InMemoryQuarantineStore(failPromote: true);
    store.inFlight['en'] = <String>{'stale_bad'};
    final goodEntry = _videoEntry(
      id: 'good_video',
      title: 'Good',
      sourceUri: 'phasset://GOOD%2FL0%2F001/Good.mov',
    );
    var probeStarted = false;
    final controller = LibraryBackfillController(
      initialLibraryCode: 'en',
      quarantineStore: store,
      readActions: () => LibraryUiActions(
        libraryPort: _StubLibraryPort(),
        backfiller: (entry, {cancelToken, onPartialUpdate}) async {
          probeStarted = true;
          return true;
        },
      ),
      onInvalidateCover: (_) {},
      onRefreshLibrary: () {},
    );
    addTearDown(controller.dispose);

    controller.scheduleForEntries(
      <LibraryEntryVm>[goodEntry],
      libraryCode: 'en',
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(probeStarted, isFalse);
    expect(
      controller.state.phaseFor('good_video'),
      LibraryBackfillPhase.failed,
    );
  });

  test('normal library-switch cancellation clears inFlight without quarantining',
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

    controller.syncActiveLibrary('es');
    slowRelease.complete();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(store.readInFlightKeys('en'), isEmpty);
    expect(store.readQuarantinedKeys('en'), isEmpty);
  });
}
