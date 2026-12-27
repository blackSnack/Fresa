import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart'
    show FakePronunciationSpeaker;
import 'package:engine_library/engine_library.dart' show CasAssetStorePort;
import 'package:engine_srs/engine_srs.dart' show FsrsReviewScheduler;
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_flashcard_ports.dart';

final class _ControlledCasAssetStore implements CasAssetStorePort {
  _ControlledCasAssetStore(this._delegate);

  final InMemoryCasAssetStorePort _delegate;
  Completer<Uint8List?>? nextReadCompleter;

  @override
  Future<Result<AssetBlobRecord, EchoError>> putBytes({
    required Uint8List bytes,
    required String mimeType,
    required String extension,
  }) =>
      _delegate.putBytes(
        bytes: bytes,
        mimeType: mimeType,
        extension: extension,
      );

  @override
  Future<Result<Uint8List?, EchoError>> readBytes(String sha256Hash) async {
    final completer = nextReadCompleter;
    if (completer != null) {
      nextReadCompleter = null;
      final value = await completer.future;
      return Ok<Uint8List?, EchoError>(value);
    }
    return _delegate.readBytes(sha256Hash);
  }

  @override
  Future<Result<int, EchoError>> releaseRef(String sha256Hash) =>
      _delegate.releaseRef(sha256Hash);
}

void main() {
  EchoV6IconKind playButtonIconKind(WidgetTester tester) {
    final btn = find.byKey(const ValueKey<String>('flashcard_play_audio_btn'));
    expect(btn, findsOneWidget);
    final icon = tester.widget<EchoV6Icon>(
      find.descendant(of: btn, matching: find.byType(EchoV6Icon)),
    );
    return icon.kind;
  }

  Future<({String hashA, String hashB})> seedTwoClipCards(
    InMemoryCasAssetStorePort casStore,
    InMemoryFlashcardRepository repository,
  ) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final blobA = (await casStore.putBytes(
      bytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
      mimeType: 'audio/mp4',
      extension: 'm4a',
    ))
        .valueOrNull!;
    final blobB = (await casStore.putBytes(
      bytes: Uint8List.fromList(<int>[5, 6, 7, 8]),
      mimeType: 'audio/mp4',
      extension: 'm4a',
    ))
        .valueOrNull!;

    repository.seedCard(
      FlashcardRecord(
        id: 'card-a',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'Clip A Title',
        backMeaning: 'A meaning',
        mediaId: 'm1',
        clipId: 'c1',
        timestampMs: 1000,
        audioBlobHash: blobA.sha256,
        dueAt: now,
        updatedAt: now,
      ),
    );
    repository.seedCard(
      FlashcardRecord(
        id: 'card-b',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'Clip B Title',
        backMeaning: 'B meaning',
        mediaId: 'm1',
        clipId: 'c2',
        timestampMs: 5000,
        audioBlobHash: blobB.sha256,
        dueAt: now + 1000,
        updatedAt: now + 1000,
      ),
    );
    return (hashA: blobA.sha256, hashB: blobB.sha256);
  }

  Widget buildHarness({
    required InMemoryAppSettingStorePort settingsStore,
    required CasAssetStorePort casStore,
    required DomainEventBus eventBus,
    required InMemoryFlashcardRepository repository,
    required ValueNotifier<bool> audioPlaying,
    required PlayAudioBytesCallback onPlayAudioBytes,
    required VoidCallback onStopAudio,
    bool isCardMode = true,
  }) {
    return ProviderScope(
      overrides: <Override>[
        flashcardsAppSettingStoreProvider.overrideWithValue(settingsStore),
        flashcardsEventBusProvider.overrideWithValue(eventBus),
        flashcardsCasAssetStoreProvider.overrideWithValue(casStore),
        flashcardsPronunciationProvider
            .overrideWithValue(FakePronunciationSpeaker()),
        flashcardRepositoryProvider.overrideWithValue(repository),
        flashcardCategoryProvider.overrideWith((_) => FlashcardCategory.clip),
        flashcardStatusFilterProvider.overrideWith(
          (_) => FlashcardStatusFilter.all,
        ),
        flashcardIsCardModeProvider.overrideWith((_) => isCardMode),
      ],
      child: EchoDeviceClassScope(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        child: MaterialApp(
          theme: ThemeData.light().copyWith(
            splashFactory: NoSplash.splashFactory,
            extensions: <ThemeExtension<dynamic>>[
              EchoStyleRegistry.cobaltLight,
            ],
          ),
          home: Scaffold(
            body: FlashcardsView(
              audioPlaying: audioPlaying,
              onPlayAudioBytes: onPlayAudioBytes,
              onStopAudio: onStopAudio,
            ),
          ),
        ),
      ),
    );
  }

  group('FlashcardsView playback state isolation by cardId (#132 Part B6)', () {
    testWidgets(
      'card B does not show pause when card A is playing or external audio is active',
      (tester) async {
        final settingsStore = InMemoryAppSettingStorePort();
        final casStore = InMemoryCasAssetStorePort();
        final eventBus = DomainEventBus();
        addTearDown(eventBus.dispose);
        final repository = InMemoryFlashcardRepository(
          scheduler: const FsrsReviewScheduler(),
          eventBus: eventBus,
        );
        await seedTwoClipCards(casStore, repository);

        final audioPlaying = ValueNotifier<bool>(false);
        addTearDown(audioPlaying.dispose);
        var stopCalls = 0;

        await tester.pumpWidget(
          buildHarness(
            settingsStore: settingsStore,
            casStore: casStore,
            eventBus: eventBus,
            repository: repository,
            audioPlaying: audioPlaying,
            onPlayAudioBytes: (_, __) async {
              audioPlaying.value = true;
            },
            onStopAudio: () {
              stopCalls++;
              audioPlaying.value = false;
            },
            isCardMode: false,
          ),
        );
        await tester.pumpAndSettle();

        // Open card A from queue list and start playback.
        await tester.tap(find.byKey(const ValueKey<String>('fc_queue_item_card-a')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.play);

        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.pause);

        // Flip card A while playing and flip back -> state stays attached to A.
        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_action_flip')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_action_flip')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.pause);

        // Switch to card B while A is still playing -> B MUST show Play, NOT Pause.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(FlashcardsView)),
        );
        container.read(flashcardIsCardModeProvider.notifier).state = false;
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('fc_queue_item_card-b')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.play);

        // Switch back to card A while still playing -> A still shows Pause.
        container.read(flashcardIsCardModeProvider.notifier).state = false;
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('fc_queue_item_card-a')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.pause);

        // Tapping Pause stops playback and clears state.
        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
        await tester.pumpAndSettle();
        expect(stopCalls, 1);
        expect(playButtonIconKind(tester), EchoV6IconKind.play);

        // External playback (e.g. Dictation/Settings) must NOT show Pause on A.
        audioPlaying.value = true;
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.play);
      },
    );

    testWidgets(
      'switching card while audio bytes load cancels stale playback request',
      (tester) async {
        final settingsStore = InMemoryAppSettingStorePort();
        final baseCas = InMemoryCasAssetStorePort();
        final casStore = _ControlledCasAssetStore(baseCas);
        final eventBus = DomainEventBus();
        addTearDown(eventBus.dispose);
        final repository = InMemoryFlashcardRepository(
          scheduler: const FsrsReviewScheduler(),
          eventBus: eventBus,
        );
        await seedTwoClipCards(baseCas, repository);

        final audioPlaying = ValueNotifier<bool>(false);
        addTearDown(audioPlaying.dispose);
        final played = <Uint8List>[];

        await tester.pumpWidget(
          buildHarness(
            settingsStore: settingsStore,
            casStore: casStore,
            eventBus: eventBus,
            repository: repository,
            audioPlaying: audioPlaying,
            onPlayAudioBytes: (bytes, _) async {
              played.add(bytes);
              audioPlaying.value = true;
            },
            onStopAudio: () {
              audioPlaying.value = false;
            },
            isCardMode: false,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey<String>('fc_queue_item_card-a')));
        await tester.pumpAndSettle();

        final readCompleter = Completer<Uint8List?>();
        casStore.nextReadCompleter = readCompleter;

        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
        await tester.pump();

        // Switch to card B before card A's CAS bytes finish loading.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(FlashcardsView)),
        );
        container.read(flashcardIsCardModeProvider.notifier).state = false;
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('fc_queue_item_card-b')));
        await tester.pumpAndSettle();

        readCompleter.complete(Uint8List.fromList(<int>[1, 2, 3, 4]));
        await tester.pumpAndSettle();

        expect(played, isEmpty);
        expect(playButtonIconKind(tester), EchoV6IconKind.play);
      },
    );

    testWidgets(
      'playback error and rating transition never leave pause icon stuck',
      (tester) async {
        final settingsStore = InMemoryAppSettingStorePort();
        final casStore = InMemoryCasAssetStorePort();
        final eventBus = DomainEventBus();
        addTearDown(eventBus.dispose);
        final repository = InMemoryFlashcardRepository(
          scheduler: const FsrsReviewScheduler(),
          eventBus: eventBus,
        );
        await seedTwoClipCards(casStore, repository);

        final audioPlaying = ValueNotifier<bool>(false);
        addTearDown(audioPlaying.dispose);
        var shouldThrow = true;

        await tester.pumpWidget(
          buildHarness(
            settingsStore: settingsStore,
            casStore: casStore,
            eventBus: eventBus,
            repository: repository,
            audioPlaying: audioPlaying,
            onPlayAudioBytes: (_, __) async {
              if (shouldThrow) {
                throw StateError('simulated audio failure');
              }
              audioPlaying.value = true;
            },
            onStopAudio: () {
              audioPlaying.value = false;
            },
          ),
        );
        await tester.pumpAndSettle();

        // Error during playBytes must leave button in Play state.
        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.play);

        // Successful playback followed by rating stops and resets cleanly.
        shouldThrow = false;
        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.pause);

        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_action_easy')));
        await tester.pumpAndSettle();
        expect(audioPlaying.value, isFalse);
        expect(playButtonIconKind(tester), EchoV6IconKind.play);
      },
    );

    testWidgets(
      'concurrent playback switch keeps card B playing when card A request fails late',
      (tester) async {
        final settingsStore = InMemoryAppSettingStorePort();
        final casStore = InMemoryCasAssetStorePort();
        final eventBus = DomainEventBus();
        addTearDown(eventBus.dispose);
        final repository = InMemoryFlashcardRepository(
          scheduler: const FsrsReviewScheduler(),
          eventBus: eventBus,
        );
        await seedTwoClipCards(casStore, repository);

        final audioPlaying = ValueNotifier<bool>(false);
        addTearDown(audioPlaying.dispose);
        final firstPlayCompleter = Completer<void>();
        var callCount = 0;

        await tester.pumpWidget(
          buildHarness(
            settingsStore: settingsStore,
            casStore: casStore,
            eventBus: eventBus,
            repository: repository,
            audioPlaying: audioPlaying,
            onPlayAudioBytes: (_, __) async {
              callCount++;
              if (callCount == 1) {
                await firstPlayCompleter.future;
                throw StateError('stale card A error');
              }
              audioPlaying.value = true;
            },
            onStopAudio: () {
              audioPlaying.value = false;
            },
            isCardMode: false,
          ),
        );
        await tester.pumpAndSettle();

        // Start card A (stays pending).
        await tester.tap(find.byKey(const ValueKey<String>('fc_queue_item_card-a')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
        await tester.pump();

        // Switch to card B and start card B.
        final container = ProviderScope.containerOf(
          tester.element(find.byType(FlashcardsView)),
        );
        container.read(flashcardIsCardModeProvider.notifier).state = false;
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('fc_queue_item_card-b')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('flashcard_play_audio_btn')));
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.pause);

        // Stale error from card A must NOT clear card B's pause state.
        firstPlayCompleter.complete();
        await tester.pumpAndSettle();
        expect(playButtonIconKind(tester), EchoV6IconKind.pause);
      },
    );
  });
}
