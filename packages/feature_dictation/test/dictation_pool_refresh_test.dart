import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_dictation_ports.dart';

final class _PerLibraryLearningRecordPort implements LearningRecordPort {
  final Map<StudyLibraryId, Map<String, FlashcardRecord>> _flashcards =
      <StudyLibraryId, Map<String, FlashcardRecord>>{};
  final Map<StudyLibraryId, Map<String, DictationItemRecord>> _dictationItems =
      <StudyLibraryId, Map<String, DictationItemRecord>>{};

  final List<StudyLibraryId> dictationListCalls = <StudyLibraryId>[];
  final Map<StudyLibraryId, List<Completer<void>>> _pendingGates =
      <StudyLibraryId, List<Completer<void>>>{};
  bool holdNextListDictationItems = false;

  List<Completer<void>> pendingGatesFor(StudyLibraryId libraryId) =>
      _pendingGates[libraryId] ?? const <Completer<void>>[];

  void clearDictationAndFlashcards(StudyLibraryId libraryId) {
    _flashcards.remove(libraryId);
    _dictationItems.remove(libraryId);
  }

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async =>
      throw UnimplementedError();

  @override
  Future<Result<void, EchoError>> saveClip(
    StudyLibraryId libraryId,
    ClipRecord clip, {
    MediaTaskExpectation? expectation,
  }) async =>
      throw UnimplementedError();

  @override
  Future<Result<ClipRecord?, EchoError>> getClip(
    StudyLibraryId libraryId,
    String clipId,
  ) async =>
      const Ok<ClipRecord?, EchoError>(null);

  @override
  Future<Result<List<ClipRecord>, EchoError>> listClips(
    StudyLibraryId libraryId, {
    String? mediaId,
  }) async =>
      const Ok<List<ClipRecord>, EchoError>(<ClipRecord>[]);

  @override
  Future<Result<void, EchoError>> saveFlashcard(
    StudyLibraryId libraryId,
    FlashcardRecord card,
  ) async {
    _flashcards.putIfAbsent(libraryId, () => <String, FlashcardRecord>{})[card.id] =
        card;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<FlashcardRecord?, EchoError>> getFlashcard(
    StudyLibraryId libraryId,
    String cardId,
  ) async =>
      Ok<FlashcardRecord?, EchoError>(_flashcards[libraryId]?[cardId]);

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  }) async {
    final map = _flashcards[libraryId];
    if (map == null) {
      return const Ok<List<FlashcardRecord>, EchoError>(<FlashcardRecord>[]);
    }
    final rows = map.values.where((c) {
      if (status != null && c.status != status) return false;
      if (cardType != null && c.cardType != cardType) return false;
      if (mediaId != null && c.mediaId != mediaId) return false;
      return true;
    }).toList()
      ..sort((a, b) => a.dueAt.compareTo(b.dueAt));
    return Ok<List<FlashcardRecord>, EchoError>(rows);
  }

  @override
  Future<Result<void, EchoError>> saveDictationItem(
    StudyLibraryId libraryId,
    DictationItemRecord item,
  ) async {
    _dictationItems
        .putIfAbsent(libraryId, () => <String, DictationItemRecord>{})[item.id] =
        item;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<DictationItemRecord?, EchoError>> getDictationItem(
    StudyLibraryId libraryId,
    String itemId,
  ) async =>
      Ok<DictationItemRecord?, EchoError>(_dictationItems[libraryId]?[itemId]);

  @override
  Future<Result<List<DictationItemRecord>, EchoError>> listDictationItems(
    StudyLibraryId libraryId, {
    String? sourceKind,
    String? mediaId,
  }) async {
    dictationListCalls.add(libraryId);
    // Snapshot rows when the request starts so delayed stale responses model
    // out-of-order returns faithfully.
    final map = _dictationItems[libraryId];
    final snapshot = map == null
        ? <DictationItemRecord>[]
        : (map.values.where((d) {
            if (sourceKind != null && d.sourceKind != sourceKind) return false;
            if (mediaId != null && d.mediaId != mediaId) return false;
            return true;
          }).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));

    if (holdNextListDictationItems) {
      holdNextListDictationItems = false;
      final gate = Completer<void>();
      _pendingGates.putIfAbsent(libraryId, () => <Completer<void>>[]).add(gate);
      await gate.future;
    }
    return Ok<List<DictationItemRecord>, EchoError>(snapshot);
  }

  @override
  Future<Result<void, EchoError>> appendReviewLog(
    StudyLibraryId libraryId,
    ReviewLogRecord log,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> saveDictationAttemptAtomically(
    StudyLibraryId libraryId, {
    DictationItemRecord? dictationItem,
    required ReviewLogRecord reviewLog,
  }) async {
    if (dictationItem != null) {
      await saveDictationItem(libraryId, dictationItem);
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<ReviewLogRecord>, EchoError>> listReviewLogs(
    StudyLibraryId libraryId, {
    ReviewTargetKind? targetKind,
    String? targetId,
  }) async =>
      const Ok<List<ReviewLogRecord>, EchoError>(<ReviewLogRecord>[]);
}

Widget _buildHost({
  required ProviderContainer container,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: EchoDeviceClassScope(
      deviceClass: const DeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
      ),
      child: MaterialApp(
        theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light)
            .copyWith(splashFactory: NoSplash.splashFactory),
        home: const Scaffold(
          body: DictationTabView(animateBreathing: false),
        ),
      ),
    ),
  );
}

void main() {
  group('DictationTabView entry _poolEmpty reactive refresh (#209)', () {
    late _PerLibraryLearningRecordPort learningRecords;
    late DomainEventBus eventBus;
    late StateProvider<StudyLibraryId> activeLibProvider;
    late ProviderContainer container;

    setUp(() {
      learningRecords = _PerLibraryLearningRecordPort();
      eventBus = DomainEventBus();
      activeLibProvider = StateProvider<StudyLibraryId>((_) => StudyLibraryId.en);
      container = ProviderContainer(
        overrides: <Override>[
          ...buildFakeDictationOverrides(
            learningRecords: learningRecords,
            eventBus: eventBus,
          ),
          dictationLibraryIdProvider.overrideWith(
            (ref) => ref.watch(activeLibProvider),
          ),
        ],
      );
    });

    tearDown(() async {
      await eventBus.dispose();
      container.dispose();
    });

    testWidgets(
      'ClipCreatedEvent clears dictation_empty_hint for active language and ignores other languages',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsOneWidget);

        // Unrelated language clip should not refresh or clear the active pool hint.
        final callsBefore = learningRecords.dictationListCalls.length;
        eventBus.emit(
          ClipCreatedEvent(
            clipId: 'clip-ja',
            mediaId: 'm-ja',
            languageCode: 'ja',
          ),
        );
        await tester.pumpAndSettle();
        expect(learningRecords.dictationListCalls.length, callsBefore);
        expect(hint, findsOneWidget);

        // Matching language clip clears the stale empty hint without restart.
        await learningRecords.saveFlashcard(
          StudyLibraryId.en,
          FlashcardRecord(
            id: 'fc-clip-en',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'Saved clip',
            contextSentence: 'We made it safely.',
            mediaId: 'm-en',
            clipId: 'clip-en',
            dueAt: now,
            updatedAt: now,
          ),
        );
        eventBus.emit(
          ClipCreatedEvent(
            clipId: 'clip-en',
            mediaId: 'm-en',
            languageCode: 'en',
          ),
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      },
    );

    testWidgets(
      'FlashcardReviewedEvent clears dictation_empty_hint when active language gets a mistake item',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsOneWidget);

        // Review event for another language is ignored.
        final callsBefore = learningRecords.dictationListCalls.length;
        eventBus.emit(
          FlashcardReviewedEvent(
            cardId: 'card-ja',
            languageCode: 'ja',
            rating: 1,
          ),
        );
        await tester.pumpAndSettle();
        expect(learningRecords.dictationListCalls.length, callsBefore);
        expect(hint, findsOneWidget);

        // Mistake item created on active language clears hint.
        await learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'mis-en-1',
            languageCode: 'en',
            sourceKind: 'mistake',
            sentenceText: 'Keep trying steadily.',
            mistakeCount: 1,
            updatedAt: now,
          ),
        );
        eventBus.emit(
          FlashcardReviewedEvent(
            cardId: 'card-en',
            languageCode: 'en',
            rating: 1,
          ),
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      },
    );

    testWidgets(
      'MediaDetachedEvent refreshes entry hint for both delete-all and kept detached clip paths',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'int-en-attached',
            languageCode: 'en',
            sourceKind: 'intensive',
            mediaId: 'm1',
            sentenceText: 'Detaching removes me.',
            updatedAt: now,
          ),
        );

        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();
        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsNothing);

        // Smart Delete keeping detached clip leaves the pool non-empty.
        learningRecords.clearDictationAndFlashcards(StudyLibraryId.en);
        await learningRecords.saveFlashcard(
          StudyLibraryId.en,
          FlashcardRecord(
            id: 'fc-detached',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'Detached clip',
            contextSentence: 'Still playable offline.',
            mediaId: null,
            dueAt: now,
            updatedAt: now,
          ),
        );
        eventBus.emit(
          MediaDetachedEvent(mediaId: 'm1', keptLearningRecords: true),
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);

        // Smart Delete removing learning records reveals the empty hint.
        learningRecords.clearDictationAndFlashcards(StudyLibraryId.en);
        eventBus.emit(
          MediaDetachedEvent(mediaId: 'm1', keptLearningRecords: false),
        );
        await tester.pumpAndSettle();
        expect(hint, findsOneWidget);
      },
    );

    testWidgets(
      'LanguageChangedEvent refreshes active language and ignores non-active language events',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsOneWidget);

        // Unrelated LanguageChangedEvent must be ignored.
        final callsBefore = learningRecords.dictationListCalls.length;
        eventBus.emit(
          LanguageChangedEvent(languageCode: 'ja', cefrLevel: 'N5'),
        );
        await tester.pumpAndSettle();
        expect(learningRecords.dictationListCalls.length, callsBefore);
        expect(hint, findsOneWidget);

        // Matching LanguageChangedEvent triggers recomputation for active language.
        await learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'int-en-after-lang-evt',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Updated for current language.',
            updatedAt: now,
          ),
        );
        eventBus.emit(
          LanguageChangedEvent(languageCode: 'en', cefrLevel: 'B2'),
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      },
    );

    testWidgets(
      'switching study library and language recomputes _poolEmpty in both commit orders',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'int-en',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'English item ready.',
            updatedAt: now,
          ),
        );
        // ja starts empty.
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();
        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsNothing);

        // Normal StudyLibrarySwitcher commit order: libraryId first, then language.
        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();
        expect(hint, findsOneWidget);

        // Reverse order: language first, then libraryId.
        container.read(dictationActiveLanguageProvider.notifier).state = 'en';
        await tester.pumpAndSettle();
        // Mismatched (lang=en, lib=ja): must clear stale hint without falling back.
        expect(hint, findsNothing);

        container.read(activeLibProvider.notifier).state = StudyLibraryId.en;
        await tester.pumpAndSettle();
        expect(hint, findsNothing);

        // Verify reverse order when target (ja) is empty and previous (en) is non-empty:
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();
        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        await tester.pumpAndSettle();
        expect(hint, findsOneWidget);
      },
    );

    testWidgets(
      'mismatched language switch clears stale empty hint without falling back to previous language',
      (tester) async {
        // en is empty so hint starts visible.
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();
        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsOneWidget);

        // Switch language to ja while libraryId stays en (mismatch).
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      },
    );

    testWidgets(
      'stale delayed en response cannot overwrite fast ja empty result (async generation guard)',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'int-en',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'English item.',
            updatedAt: now,
          ),
        );
        // ja starts empty.
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();
        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsNothing);

        // Hold an in-flight en refresh returning non-empty.
        learningRecords.holdNextListDictationItems = true;
        eventBus.emit(
          ClipCreatedEvent(
            clipId: 'c-en',
            mediaId: 'm-en',
            languageCode: 'en',
          ),
        );
        await tester.pump();
        final staleEnGates = learningRecords.pendingGatesFor(StudyLibraryId.en);
        expect(staleEnGates, hasLength(1));

        // Switch to empty ja and let ja resolve first.
        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();
        expect(hint, findsOneWidget);

        // Complete the stale en response; ja empty hint MUST remain visible.
        staleEnGates.single.complete();
        await tester.pumpAndSettle();
        expect(hint, findsOneWidget);
      },
    );

    testWidgets(
      'stale delayed same-language empty response cannot overwrite newer non-empty response',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();
        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsOneWidget);

        // Start refresh #1 while en is still empty, held on a gate.
        learningRecords.holdNextListDictationItems = true;
        eventBus.emit(
          LanguageChangedEvent(languageCode: 'en', cefrLevel: 'B1'),
        );
        await tester.pump();
        final gates = learningRecords.pendingGatesFor(StudyLibraryId.en);
        expect(gates, hasLength(1));

        // Now add an item and emit ClipCreatedEvent so refresh #2 completes fast (non-empty).
        await learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'int-en-new',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Fresh item arrived.',
            updatedAt: now,
          ),
        );
        eventBus.emit(
          ClipCreatedEvent(
            clipId: 'c-en-new',
            mediaId: 'm-en',
            languageCode: 'en',
          ),
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);

        // Complete stale empty refresh #1; hint MUST stay hidden.
        gates.single.complete();
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      },
    );

    testWidgets(
      'active Zen dictation session is never interrupted by domain events or library switch',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'int-en-zen',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Stay focused.',
            updatedAt: now,
          ),
        );
        // ja is empty; switching during Zen must not disrupt the live en session.
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        // Start an in-flight entry refresh before entering Zen.
        learningRecords.holdNextListDictationItems = true;
        eventBus.emit(
          LanguageChangedEvent(languageCode: 'en', cefrLevel: 'B1'),
        );
        await tester.pump();
        final preZenGates = learningRecords.pendingGatesFor(StudyLibraryId.en);
        expect(preZenGates, hasLength(1));

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();
        expect(container.read(dictationZenModeProvider), isTrue);
        expect(find.text('1 / 1'), findsOneWidget);

        // Complete the pre-Zen in-flight refresh during Zen; wait for its
        // remaining in-flight read to drain before snapshotting call count.
        preZenGates.single.complete();
        await tester.pumpAndSettle();
        expect(container.read(dictationZenModeProvider), isTrue);
        expect(find.text('1 / 1'), findsOneWidget);
        final callsInZenBefore = learningRecords.dictationListCalls.length;

        eventBus.emit(
          ClipCreatedEvent(clipId: 'c1', mediaId: 'm1', languageCode: 'en'),
        );
        eventBus.emit(
          FlashcardReviewedEvent(cardId: 'f1', languageCode: 'en', rating: 1),
        );
        eventBus.emit(
          MediaDetachedEvent(mediaId: 'm1', keptLearningRecords: false),
        );
        eventBus.emit(
          LanguageChangedEvent(languageCode: 'en', cefrLevel: 'C1'),
        );
        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        expect(container.read(dictationZenModeProvider), isTrue);
        expect(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')),
            findsOneWidget);
        expect(find.text('1 / 1'), findsOneWidget);
        expect(learningRecords.dictationListCalls.length, callsInZenBefore);

        // Exiting Zen back to entry recomputes strictly for the new active language (ja -> empty).
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_finish_btn')));
        await tester.pumpAndSettle();
        expect(container.read(dictationZenModeProvider), isFalse);
        expect(find.byKey(const ValueKey<String>('dictation_empty_hint')),
            findsOneWidget);
      },
    );

    testWidgets(
      'swapping dictationEventBusProvider unsubscribes from old bus and binds to new bus',
      (tester) async {
        final busA = DomainEventBus();
        final busB = DomainEventBus();
        final busState = StateProvider<DomainEventBus>((_) => busA);
        final localRecords = _PerLibraryLearningRecordPort();
        final localContainer = ProviderContainer(
          overrides: <Override>[
            ...buildFakeDictationOverrides(
              learningRecords: localRecords,
              eventBus: busA,
            ),
            dictationEventBusProvider.overrideWith((ref) => ref.watch(busState)),
          ],
        );
        addTearDown(() async {
          await busA.dispose();
          await busB.dispose();
          localContainer.dispose();
        });

        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await tester.pumpWidget(_buildHost(container: localContainer));
        await tester.pumpAndSettle();
        final hint = find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(hint, findsOneWidget);

        // Swap to busB; old busA must no longer trigger refreshes.
        localContainer.read(busState.notifier).state = busB;
        await tester.pumpAndSettle();
        final callsAfterSwap = localRecords.dictationListCalls.length;
        busA.emit(
          ClipCreatedEvent(clipId: 'old', mediaId: 'm1', languageCode: 'en'),
        );
        await tester.pumpAndSettle();
        expect(localRecords.dictationListCalls.length, callsAfterSwap);

        // New busB triggers refresh.
        await localRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'int-en-bus-b',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Delivered on bus B.',
            updatedAt: now,
          ),
        );
        busB.emit(
          ClipCreatedEvent(clipId: 'new', mediaId: 'm1', languageCode: 'en'),
        );
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
      },
    );

    testWidgets(
      'dispose cancels all subscriptions and ignores late in-flight completions cleanly',
      (tester) async {
        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        try {
          await tester.pumpWidget(_buildHost(container: container));
          await tester.pumpAndSettle();

          // Trigger an in-flight refresh held on a gate.
          learningRecords.holdNextListDictationItems = true;
          eventBus.emit(
            ClipCreatedEvent(clipId: 'c1', mediaId: 'm1', languageCode: 'en'),
          );
          await tester.pump();
          final gates = learningRecords.pendingGatesFor(StudyLibraryId.en);
          expect(gates, hasLength(1));
          final callsBeforeDispose = learningRecords.dictationListCalls.length;

          // Dispose widget tree before completion and before emitting more events.
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();

          // Completing the already-running batch may finish its own remaining
          // source read, but must not throw or call setState after dispose.
          gates.single.complete();
          await tester.pumpAndSettle();
          final callsAfterInFlightSettled =
              learningRecords.dictationListCalls.length;

          // Subsequent events and library switches must produce zero refreshes.
          eventBus.emit(
            ClipCreatedEvent(clipId: 'c2', mediaId: 'm1', languageCode: 'en'),
          );
          eventBus.emit(
            FlashcardReviewedEvent(cardId: 'f2', languageCode: 'en', rating: 1),
          );
          eventBus.emit(
            MediaDetachedEvent(mediaId: 'm1', keptLearningRecords: false),
          );
          eventBus.emit(
            LanguageChangedEvent(languageCode: 'en', cefrLevel: 'C1'),
          );
          container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
          container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
          await tester.pumpAndSettle();

          expect(
            learningRecords.dictationListCalls.length,
            callsAfterInFlightSettled,
          );
          expect(callsBeforeDispose, lessThanOrEqualTo(callsAfterInFlightSettled));
          expect(tester.takeException(), isNull);
          expect(errors, isEmpty, reason: errors.map((e) => e.toString()).join('\n'));
        } finally {
          FlutterError.onError = prevOnError;
        }
      },
    );
  });
}
