import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/study_library_switcher.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'support/test_dictionary_port.dart';

/// Thin delegating spy around a real [StudyLibraryLifecyclePort] to pause or
/// observe `openAndVerifyLibrary` and `pinForegroundLibrary` calls.
final class _GateLifecyclePort implements StudyLibraryLifecyclePort {
  _GateLifecyclePort(this._delegate);

  final StudyLibraryLifecyclePort _delegate;
  final List<StudyLibraryId> openCalls = <StudyLibraryId>[];
  Completer<void>? openEntered;
  Completer<void>? allowOpenProceed;
  Completer<void>? openFinished;

  @override
  Future<Result<void, EchoError>> openAndVerifyLibrary(
    StudyLibraryId libraryId,
  ) async {
    openCalls.add(libraryId);
    if (openEntered != null && !openEntered!.isCompleted) {
      openEntered!.complete();
    }
    if (allowOpenProceed != null) {
      await allowOpenProceed!.future;
    }
    final res = await _delegate.openAndVerifyLibrary(libraryId);
    if (openFinished != null && !openFinished!.isCompleted) {
      openFinished!.complete();
    }
    return res;
  }

  @override
  Future<Result<void, EchoError>> pinForegroundLibrary(
    StudyLibraryId libraryId,
  ) =>
      _delegate.pinForegroundLibrary(libraryId);

  @override
  Future<Result<void, EchoError>> unpinForegroundLibrary(
    StudyLibraryId libraryId,
  ) =>
      _delegate.unpinForegroundLibrary(libraryId);

  @override
  bool isLibraryOpen(StudyLibraryId libraryId) =>
      _delegate.isLibraryOpen(libraryId);

  @override
  int activeLeaseCount(StudyLibraryId libraryId) =>
      _delegate.activeLeaseCount(libraryId);

  @override
  List<StudyLibraryId> openLibraryIds() => _delegate.openLibraryIds();

  @override
  Future<Result<void, EchoError>> closeAll() => _delegate.closeAll();

  @override
  Future<Result<LanguageProfileRecord?, EchoError>> getLanguageProfile(
    StudyLibraryId libraryId,
  ) =>
      _delegate.getLanguageProfile(libraryId);

  @override
  Future<Result<void, EchoError>> saveLanguageProfile(
    StudyLibraryId libraryId,
    LanguageProfileRecord profile,
  ) =>
      _delegate.saveLanguageProfile(libraryId, profile);

  @override
  Future<Result<String?, EchoError>> getLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) =>
      _delegate.getLibrarySetting(libraryId, key);

  @override
  Future<Result<void, EchoError>> setLibrarySetting(
    StudyLibraryId libraryId,
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) =>
      _delegate.setLibrarySetting(
        libraryId,
        key,
        valueJson,
        updatedAtMs: updatedAtMs,
      );

  @override
  Future<Result<void, EchoError>> deleteLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) =>
      _delegate.deleteLibrarySetting(libraryId, key);
}

void main() {
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_lib_switch_test_');
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  Widget wrapEchoAppWithIsolatedDictation(ProviderContainer c) {
    final dictationBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
    addTearDown(dictationBundle.closeAll);
    return UncontrolledProviderScope(
      container: c,
      child: ProviderScope(
        overrides: <Override>[
          dictationSchedulerProvider.overrideWith(
            (ref) => DictationScheduler.forStudyLibrary(
              libraryId: ref.watch(dictationLibraryIdProvider),
              learningRecords: dictationBundle.learningRecords,
              mediaLibrary: dictationBundle.mediaLibrary,
              containerAndGroup: dictationBundle.containerAndGroup,
              libraryLifecycle: dictationBundle.lifecycle,
              dictionaryPort: ref.watch(dictationDictionaryPortProvider),
              glossLanguage: ref.watch(dictationGlossLanguageProvider),
              eventBus: ref.watch(dictationEventBusProvider),
              snapshotPort: ref.watch(dictationSubtitleSnapshotPortProvider),
              cefrLevel: ref.watch(dictationCefrLevelProvider).label,
            ),
          ),
        ],
        child: const EchoApp(),
      ),
    );
  }

  Future<({EchoCompositionRoot root, String mediaId, FakeMediaEngine engine})>
      seedAndBootstrap({
    required WidgetTester tester,
    bool seedSpanishProfile = false,
  }) async {
    final engine = FakeMediaEngine();
    addTearDown(engine.dispose);
    late String mediaId;
    late EchoCompositionRoot root;

    await tester.runAsync(() async {
      final seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await seedBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
      await seedBundle.globalStorage.setSetting(
        SettingsRepository.onboardingCompletedKey,
        jsonEncode(true),
      );
      final imported = await seedBundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'Active English Lesson',
          sourceScheme: MediaSourceScheme.asset,
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          durationMs: 120000,
          lastPositionMs: 1000,
        ),
      );
      expect(imported.isOk, isTrue);
      mediaId = imported.valueOrNull!.id;
      if (seedSpanishProfile) {
        await seedBundle.lifecycle.saveLanguageProfile(
          StudyLibraryId.es,
          LanguageProfileRecord(
            languageCode: 'es',
            levelLabel: 'B2',
            updatedAt: now,
          ),
        );
      }
      await seedBundle.closeAll();

      root = await bootstrapEchoCompositionRoot(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: engine,
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
    });
    addTearDown(() => tester.runAsync(root.dispose));
    return (root: root, mediaId: mediaId, engine: engine);
  }

  Future<void> settleIsolateWork(
    WidgetTester tester, {
    StudyLibraryLifecyclePort? lifecycle,
    List<StudyLibraryId> drainLibraries = const <StudyLibraryId>[],
    List<StudyLibraryId> expectClosed = const <StudyLibraryId>[],
  }) async {
    // Real DriftIsolate queries triggered inside FakeAsync require alternating
    // real-event-loop yields and FakeAsync microtask pumps so every isolate
    // round-trip and its finally-block `_maybeReclaim` / `close()` completes.
    var quietTicks = 0;
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
      if (lifecycle == null) {
        quietTicks++;
        if (quietTicks >= 6) return;
        continue;
      }
      final hasLeases = drainLibraries.any(
        (id) => lifecycle.activeLeaseCount(id) > 0,
      );
      final stillOpen = expectClosed.any(lifecycle.isLibraryOpen);
      if (!hasLeases && !stillOpen) {
        quietTicks++;
        if (quietTicks >= 4) return;
      } else {
        quietTicks = 0;
      }
    }
  }

  Future<void> mountWithMiniPlayer(
    WidgetTester tester,
    EchoCompositionRoot root,
    FakeMediaEngine engine,
    String mediaId, {
    required int positionMs,
  }) async {
    await engine.open(
      'assets/demo/demo_sprite_fright.mp4',
      initialPosition: Duration(milliseconds: positionMs),
    );
    await engine.play();
    await tester.pumpWidget(wrapEchoAppWithIsolatedDictation(root.container));
    await tester.pump();
    root.container.read(echoMiniPlayerRequestProvider.notifier).state =
        PlayerLaunchRequest(
      mediaId: mediaId,
      title: 'Active English Lesson',
      sourceScheme: 'asset',
      sourceUri: 'assets/demo/demo_sprite_fright.mp4',
      initialPositionMs: positionMs,
      cues: const <PlayerCueItem>[],
    );
    await tester.pump();
    await settleIsolateWork(
      tester,
      lifecycle: root.bundle.lifecycle,
      drainLibraries: const <StudyLibraryId>[StudyLibraryId.en],
    );
    expect(
      find.byKey(const ValueKey<String>('echo_mini_player_bar')),
      findsOneWidget,
    );
    expect(engine.currentState.isPlaying, isTrue);
  }

  group('Verify-then-switch study library coordinator (F1-05)', () {
    testWidgets(
      'A -> B happy path saves A progress, pauses playback, closes mini-player, switches foreground pointer, and never pre-creates unused DBs',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        final ctx = await seedAndBootstrap(tester: tester);
        await mountWithMiniPlayer(
          tester,
          ctx.root,
          ctx.engine,
          ctx.mediaId,
          positionMs: 42000,
        );
        // Move to Import tab to confirm switch does not break workspace navigation.
        ctx.root.container.read(activeTabProvider.notifier).state =
            EchoNavTab.importCenter;
        await tester.pump();
        await settleIsolateWork(
          tester,
          lifecycle: ctx.root.bundle.lifecycle,
          drainLibraries: const <StudyLibraryId>[StudyLibraryId.en],
        );

        final events = <LanguageChangedEvent>[];
        final sub = ctx.root.container
            .read(domainEventBusProvider)
            .on<LanguageChangedEvent>()
            .listen(events.add);
        addTearDown(sub.cancel);
        final progressEvents = <TaskProgress>[];
        final progressSub = ctx.root.container
            .read(studyLibrarySwitcherProvider.notifier)
            .progressStream
            .listen(progressEvents.add);
        addTearDown(progressSub.cancel);
        final libTickBefore =
            ctx.root.container.read(libraryRefreshTickProvider);
        final settingsTickBefore =
            ctx.root.container.read(settingsRefreshTickProvider);

        final res = await tester.runAsync(
          () => ctx.root.container
              .read(studyLibrarySwitcherProvider.notifier)
              .switchTo(StudyLibraryId.es),
        );
        await tester.pump();
        await settleIsolateWork(
          tester,
          lifecycle: ctx.root.bundle.lifecycle,
          drainLibraries: const <StudyLibraryId>[
            StudyLibraryId.en,
            StudyLibraryId.es,
          ],
          expectClosed: (res?.isOk ?? false)
              ? const <StudyLibraryId>[StudyLibraryId.en]
              : const <StudyLibraryId>[],
        );

        expect(res!.isOk, isTrue, reason: '${res.errorOrNull}');
        expect(progressEvents.isNotEmpty, isTrue);
        expect(progressEvents.last.isDone, isTrue);
        expect(
          ctx.root.container.read(libraryRefreshTickProvider),
          libTickBefore + 1,
        );
        expect(
          ctx.root.container.read(settingsRefreshTickProvider),
          settingsTickBefore + 1,
        );
        expect(res.valueOrNull!.savedMediaId, ctx.mediaId);
        expect(res.valueOrNull!.savedPositionMs, 42000);
        expect(res.valueOrNull!.stoppedPlayback, isTrue);
        expect(res.valueOrNull!.closedMiniPlayer, isTrue);

        expect(
          ctx.root.container.read(activeStudyLibraryIdProvider),
          StudyLibraryId.es,
        );
        expect(ctx.engine.currentState.isPlaying, isFalse);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsNothing,
        );
        expect(
          ctx.root.container.read(studyLibrarySwitcherProvider).isSwitching,
          isFalse,
        );
        expect(events, hasLength(1));
        expect(events.single.languageCode, 'es');
        expect(events.single.cefrLevel, 'A1');

        await tester.runAsync(() async {
          final savedItem = (await ctx.root.bundle.mediaLibrary
                  .getMediaItem(StudyLibraryId.en, ctx.mediaId))
              .valueOrNull;
          expect(savedItem?.lastPositionMs, 42000);
          final globalPtr =
              (await ctx.root.bundle.globalStorage.getActiveLibraryId())
                  .valueOrNull;
          expect(globalPtr, StudyLibraryId.es);
          expect(ctx.root.bundle.lifecycle.isLibraryOpen(StudyLibraryId.es), isTrue);
          expect(ctx.root.bundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isFalse);
        });

        // Unused languages must NOT be pre-created.
        expect(File(p.join(tempDir.path, 'study_ja.sqlite')).existsSync(), isFalse);
        expect(File(p.join(tempDir.path, 'study_zh.sqlite')).existsSync(), isFalse);
        expect(File(p.join(tempDir.path, 'study_ko.sqlite')).existsSync(), isFalse);
      },
    );

    testWidgets(
      'corrupt target study_B.sqlite rolls back in place with A playback, mini-player, tab, and pointer untouched',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        final ctx = await seedAndBootstrap(tester: tester);
        await mountWithMiniPlayer(
          tester,
          ctx.root,
          ctx.engine,
          ctx.mediaId,
          positionMs: 15000,
        );
        ctx.root.container.read(activeTabProvider.notifier).state =
            EchoNavTab.flashcards;
        await tester.pump();
        // Per #151, switching top-level tabs pauses main playback; resume via
        // the mini-player transport before testing failed switch rollback.
        expect(ctx.engine.currentState.isPlaying, isFalse);
        await ctx.engine.play();
        await tester.pump();
        expect(ctx.engine.currentState.isPlaying, isTrue);

        final libTickBefore =
            ctx.root.container.read(libraryRefreshTickProvider);
        final settingsTickBefore =
            ctx.root.container.read(settingsRefreshTickProvider);

        // Corrupt study_es.sqlite on the real event loop so openAndVerifyLibrary fails cleanly.
        await tester.runAsync(() async {
          await File(p.join(tempDir.path, 'study_es.sqlite'))
              .writeAsString('corrupt-non-sqlite-bytes');
        });

        final res = await tester.runAsync(
          () => ctx.root.container
              .read(studyLibrarySwitcherProvider.notifier)
              .switchTo(StudyLibraryId.es),
        );
        await tester.pump();
        await settleIsolateWork(
          tester,
          lifecycle: ctx.root.bundle.lifecycle,
          drainLibraries: const <StudyLibraryId>[
            StudyLibraryId.en,
            StudyLibraryId.es,
          ],
          expectClosed: (res?.isOk ?? false)
              ? const <StudyLibraryId>[StudyLibraryId.en]
              : const <StudyLibraryId>[],
        );

        expect(res!.isErr, isTrue);
        expect(
          ctx.root.container.read(libraryRefreshTickProvider),
          libTickBefore,
        );
        expect(
          ctx.root.container.read(settingsRefreshTickProvider),
          settingsTickBefore,
        );
        final state = ctx.root.container.read(studyLibrarySwitcherProvider);
        expect(state.isSwitching, isFalse);
        expect(state.activeLibraryId, StudyLibraryId.en);
        expect(state.lastError, isNotNull);

        expect(
          ctx.root.container.read(activeStudyLibraryIdProvider),
          StudyLibraryId.en,
        );
        expect(ctx.root.container.read(activeTabProvider), EchoNavTab.flashcards);
        expect(ctx.engine.currentState.isPlaying, isTrue);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsOneWidget,
        );

        await tester.runAsync(() async {
          final globalPtr =
              (await ctx.root.bundle.globalStorage.getActiveLibraryId())
                  .valueOrNull;
          expect(globalPtr, StudyLibraryId.en);
        });
      },
    );

    testWidgets(
      'saving A progress failure aborts before opening B and leaves A untouched',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        final ctx = await seedAndBootstrap(tester: tester);
        // Point active mini-player at a missing media ID so updatePlaybackPosition returns notFound.
        await mountWithMiniPlayer(
          tester,
          ctx.root,
          ctx.engine,
          'missing-media-id',
          positionMs: 9000,
        );

        final res = await tester.runAsync(
          () => ctx.root.container
              .read(studyLibrarySwitcherProvider.notifier)
              .switchTo(StudyLibraryId.es),
        );
        await tester.pump();
        await settleIsolateWork(
          tester,
          lifecycle: ctx.root.bundle.lifecycle,
          drainLibraries: const <StudyLibraryId>[
            StudyLibraryId.en,
            StudyLibraryId.es,
          ],
          expectClosed: (res?.isOk ?? false)
              ? const <StudyLibraryId>[StudyLibraryId.en]
              : const <StudyLibraryId>[],
        );

        expect(res!.isErr, isTrue);
        expect(File(p.join(tempDir.path, 'study_es.sqlite')).existsSync(), isFalse);
        expect(ctx.engine.currentState.isPlaying, isTrue);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsOneWidget,
        );
        expect(
          ctx.root.container.read(activeStudyLibraryIdProvider),
          StudyLibraryId.en,
        );
      },
    );

    testWidgets(
      'cancelling mid-open exposes loading state, rolls back immediately, and ignores late completion',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        final initBundle = SqliteStorageBundle.open(rootDir: tempDir);
        final engine = FakeMediaEngine();
        addTearDown(engine.dispose);
        late SqliteStorageBundle seedBundle;
        late _GateLifecyclePort gate;

        late String mediaId;
        await tester.runAsync(() async {
          await initBundle.globalStorage.setActiveLibraryId(StudyLibraryId.en);
          await initBundle.globalStorage.setSetting(
            SettingsRepository.onboardingCompletedKey,
            jsonEncode(true),
          );
          final imported = await initBundle.mediaLibrary.importMediaItem(
            StudyLibraryId.en,
            const NewMediaItemRequest(
              mediaType: 'video',
              title: 'Cancelable Lesson',
              sourceScheme: MediaSourceScheme.asset,
              sourceUri: 'assets/demo/demo_sprite_fright.mp4',
              durationMs: 60000,
            ),
          );
          mediaId = imported.valueOrNull!.id;
          await initBundle.closeAll();

          seedBundle = SqliteStorageBundle.open(rootDir: tempDir);
          gate = _GateLifecyclePort(seedBundle.lifecycle)
            ..openEntered = Completer<void>()
            ..allowOpenProceed = Completer<void>()
            ..openFinished = Completer<void>();
          // Warm global.sqlite on the real event-loop zone (matching
          // bootstrapEchoCompositionRoot) so closeAll() never deadlocks on a
          // DriftIsolate connection first spawned inside FakeAsync.
          await seedBundle.globalStorage.getActiveLibraryId();
          await seedBundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
          await seedBundle.lifecycle.pinForegroundLibrary(StudyLibraryId.en);
        });
        addTearDown(() => tester.runAsync(seedBundle.closeAll));

        final container = ProviderContainer(
          overrides: <Override>[
            ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
              storageBundle: seedBundle,
              initialActiveLibraryId: StudyLibraryId.en,
              mediaEngine: engine,
              hostOs: HostOperatingSystem.windows,
              hostFormFactor: DeviceFormFactor.desktop,
              onboardingCompleted: true,
              seedBundledDemo: false,
            ),
            globalStoragePortProvider.overrideWithValue(seedBundle.globalStorage),
            studyLibraryLifecyclePortProvider.overrideWithValue(gate),
            mediaLibraryPortProvider.overrideWithValue(seedBundle.mediaLibrary),
            containerAndGroupPortProvider
                .overrideWithValue(seedBundle.containerAndGroup),
            learningRecordPortProvider
                .overrideWithValue(seedBundle.learningRecords),
            assetLedgerPortProvider.overrideWithValue(seedBundle.assetLedger),
            smartDeletePortProvider.overrideWithValue(seedBundle.smartDelete),
            personalFamiliarityStorePortProvider
                .overrideWithValue(seedBundle.personalFamiliarity),
            cueGlossCachePortProvider
                .overrideWithValue(seedBundle.cueGlossCache),
          ],
        );
        addTearDown(container.dispose);

        await engine.open(
          'assets/demo/demo_sprite_fright.mp4',
          initialPosition: const Duration(milliseconds: 21000),
        );
        await engine.play();
        await tester.pumpWidget(wrapEchoAppWithIsolatedDictation(container));
        await tester.pump();
        container.read(echoMiniPlayerRequestProvider.notifier).state =
            PlayerLaunchRequest(
          mediaId: mediaId,
          title: 'Cancelable Lesson',
          sourceScheme: 'asset',
          sourceUri: 'assets/demo/demo_sprite_fright.mp4',
          initialPositionMs: 21000,
          cues: const <PlayerCueItem>[],
        );
        await tester.pump();
        await settleIsolateWork(
          tester,
          lifecycle: seedBundle.lifecycle,
          drainLibraries: const <StudyLibraryId>[StudyLibraryId.en],
        );

        final cancelToken = CancelToken();
        final switchRes = await tester.runAsync(() async {
          final future = container
              .read(studyLibrarySwitcherProvider.notifier)
              .switchTo(StudyLibraryId.es, cancelToken: cancelToken);
          await gate.openEntered!.future;
          expect(container.read(studyLibrarySwitcherProvider).isSwitching, isTrue);
          expect(
            container.read(studyLibrarySwitcherProvider).pendingLibraryId,
            StudyLibraryId.es,
          );
          cancelToken.cancel('User dismissed dialog');
          final res = await future;
          // Now release the late open and ensure it does not commit or leak pin.
          gate.allowOpenProceed!.complete();
          await gate.openFinished!.future;
          return res;
        });
        await tester.pump();
        await settleIsolateWork(
          tester,
          lifecycle: seedBundle.lifecycle,
          drainLibraries: const <StudyLibraryId>[
            StudyLibraryId.en,
            StudyLibraryId.es,
          ],
          expectClosed: const <StudyLibraryId>[StudyLibraryId.es],
        );

        expect(switchRes!.errorOrNull?.code, EchoErrorCode.cancelled);
        expect(container.read(studyLibrarySwitcherProvider).isSwitching, isFalse);
        expect(container.read(activeStudyLibraryIdProvider), StudyLibraryId.en);
        expect(engine.currentState.isPlaying, isTrue);
        expect(
          find.byKey(const ValueKey<String>('echo_mini_player_bar')),
          findsOneWidget,
        );
        expect(seedBundle.lifecycle.isLibraryOpen(StudyLibraryId.es), isFalse);
        expect(seedBundle.lifecycle.isLibraryOpen(StudyLibraryId.en), isTrue);
      },
    );

    testWidgets(
      'schedulePostFrameMaintenance fires strictly after frame 1',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        final ctx = await seedAndBootstrap(tester: tester);
        final phases = <MaintenancePhase>[];
        // Override ports with instant pure-Dart spies so post-frame callback
        // completes cleanly in FakeAsync without spawning isolates.
        final spyContainer = ProviderContainer(
          overrides: <Override>[
            ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
              storageBundle: ctx.root.bundle,
              initialActiveLibraryId: StudyLibraryId.en,
              mediaEngine: ctx.engine,
              hostOs: HostOperatingSystem.windows,
              hostFormFactor: DeviceFormFactor.desktop,
              onboardingCompleted: true,
              seedBundledDemo: false,
            ),
            globalStoragePortProvider.overrideWithValue(
              _EmptyMirrorGlobalStorageSpy(ctx.root.bundle.globalStorage),
            ),
            studyLibraryLifecyclePortProvider.overrideWithValue(
              _NullProfileLifecycleSpy(ctx.root.bundle.lifecycle),
            ),
            mediaLibraryPortProvider.overrideWithValue(
              _NoDemoMediaSpy(ctx.root.bundle.mediaLibrary),
            ),
            containerAndGroupPortProvider
                .overrideWithValue(ctx.root.bundle.containerAndGroup),
            learningRecordPortProvider
                .overrideWithValue(ctx.root.bundle.learningRecords),
            assetLedgerPortProvider.overrideWithValue(
              _NoopAssetLedgerSpy(ctx.root.bundle.assetLedger),
            ),
            smartDeletePortProvider
                .overrideWithValue(ctx.root.bundle.smartDelete),
            personalFamiliarityStorePortProvider
                .overrideWithValue(ctx.root.bundle.personalFamiliarity),
            cueGlossCachePortProvider
                .overrideWithValue(ctx.root.bundle.cueGlossCache),
          ],
        );
        addTearDown(spyContainer.dispose);

        final phasesOrder = <String>[];
        late Future<PostFrameMaintenanceReport> maintenanceFuture;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          phasesOrder.add('frame_1_done');
          maintenanceFuture = executePostFrameMaintenance(
            storageRoot: tempDir,
            activeLibraryId: StudyLibraryId.en,
            globalStorage: spyContainer.read(globalStoragePortProvider),
            lifecycle: spyContainer.read(studyLibraryLifecyclePortProvider),
            mediaLibrary: spyContainer.read(mediaLibraryPortProvider),
            learningRecords: spyContainer.read(learningRecordPortProvider),
            assetLedger: spyContainer.read(assetLedgerPortProvider),
            smartDelete: spyContainer.read(smartDeletePortProvider),
            candidateMirrorLibraries: const <StudyLibraryId>[StudyLibraryId.en],
            onPhaseStarted: (phase) {
              phases.add(phase);
              phasesOrder.add('phase:${phase.code}');
            },
          );
        });

        expect(phases, isEmpty);
        await tester.pumpWidget(wrapEchoAppWithIsolatedDictation(spyContainer));
        final report = await maintenanceFuture;
        await settleIsolateWork(
          tester,
          lifecycle: ctx.root.bundle.lifecycle,
          drainLibraries: const <StudyLibraryId>[StudyLibraryId.en],
        );
        expect(report.isClean, isTrue);
        expect(phasesOrder.first, 'frame_1_done');
        expect(
          phases,
          <MaintenancePhase>[
            MaintenancePhase.demoCleanup,
            MaintenancePhase.levelMirrorBackfill,
            MaintenancePhase.orphanAssetSweep,
          ],
        );
      },
    );

    test(
      'same-library switchTo returns persisted vocabPrefs rather than defaults',
      () async {
        final bundle = SqliteStorageBundle.open(rootDir: tempDir);
        addTearDown(bundle.closeAll);
        await bundle.lifecycle.setLibrarySetting(
          StudyLibraryId.en,
          'vocab.prefs.en',
          jsonEncode(
            const VocabRecognitionPrefs(
              highlightUnfamiliar: false,
              blindRevealUnfamiliarOnly: false,
              autoAddToFlashcards: true,
            ).toJson(),
          ),
        );
        final container = ProviderContainer(
          overrides: buildRootProviderOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            storageBundle: bundle,
            initialActiveLibraryId: StudyLibraryId.en,
          ),
        );
        addTearDown(container.dispose);

        final res = await container
            .read(studyLibrarySwitcherProvider.notifier)
            .switchTo(StudyLibraryId.en);
        expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
        expect(res.valueOrNull!.vocabPrefs.highlightUnfamiliar, isFalse);
        expect(res.valueOrNull!.vocabPrefs.blindRevealUnfamiliarOnly, isFalse);
        expect(res.valueOrNull!.vocabPrefs.autoAddToFlashcards, isTrue);
      },
    );
  });
}

final class _EmptyMirrorGlobalStorageSpy implements GlobalStoragePort {
  _EmptyMirrorGlobalStorageSpy(this._inner);
  final GlobalStoragePort _inner;
  @override
  Future<Result<List<LanguageLevelMirrorRecord>, EchoError>>
      listLevelMirrors() async =>
          const Ok<List<LanguageLevelMirrorRecord>, EchoError>(
            <LanguageLevelMirrorRecord>[],
          );
  @override
  Future<Result<void, EchoError>> upsertLevelMirror(
    LanguageLevelMirrorRecord mirror,
  ) async =>
      const Ok<void, EchoError>(null);
  @override
  dynamic noSuchMethod(Invocation invocation) => _inner.noSuchMethod(invocation);
}

final class _NoDemoMediaSpy implements MediaLibraryPort {
  _NoDemoMediaSpy(this._inner);
  final MediaLibraryPort _inner;
  @override
  Future<Result<MediaItemRecord?, EchoError>> getMediaItem(
    StudyLibraryId libraryId,
    String mediaId,
  ) async =>
      const Ok<MediaItemRecord?, EchoError>(null);
  @override
  dynamic noSuchMethod(Invocation invocation) => _inner.noSuchMethod(invocation);
}

final class _NoopAssetLedgerSpy implements AssetLedgerPort {
  _NoopAssetLedgerSpy(this._inner);
  final AssetLedgerPort _inner;
  @override
  Future<Result<OrphanAssetSweepReport, EchoError>> sweepOrphanAssetFiles(
    StudyLibraryId libraryId, {
    Duration minAge = const Duration(minutes: 5),
    CancelToken? cancelToken,
  }) async =>
      const Ok<OrphanAssetSweepReport, EchoError>(
        OrphanAssetSweepReport(
          scannedFileCount: 0,
          deletedOrphanFileCount: 0,
          deletedZeroRefBlobCount: 0,
          deletedOrphanPayloadCount: 0,
          preservedActiveBlobCount: 0,
          skippedRecentFileCount: 0,
          deletedBytes: 0,
        ),
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => _inner.noSuchMethod(invocation);
}

final class _NullProfileLifecycleSpy implements StudyLibraryLifecyclePort {
  _NullProfileLifecycleSpy(this._inner);
  final StudyLibraryLifecyclePort _inner;
  @override
  Future<Result<LanguageProfileRecord?, EchoError>> getLanguageProfile(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<LanguageProfileRecord?, EchoError>(null);
  @override
  dynamic noSuchMethod(Invocation invocation) => _inner.noSuchMethod(invocation);
}
