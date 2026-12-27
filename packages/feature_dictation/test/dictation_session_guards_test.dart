import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_dictation_ports.dart';

final class _RecordingPerLibraryLearningRecordPort
    implements LearningRecordPort {
  final Map<StudyLibraryId, Map<String, FlashcardRecord>> _flashcards =
      <StudyLibraryId, Map<String, FlashcardRecord>>{};
  final Map<StudyLibraryId, Map<String, DictationItemRecord>> _dictationItems =
      <StudyLibraryId, Map<String, DictationItemRecord>>{};
  final Map<StudyLibraryId, List<ReviewLogRecord>> _reviewLogs =
      <StudyLibraryId, List<ReviewLogRecord>>{};

  final List<({StudyLibraryId libraryId, FlashcardRecord record})>
      flashcardWrites =
      <({StudyLibraryId libraryId, FlashcardRecord record})>[];
  final List<({StudyLibraryId libraryId, DictationItemRecord record})>
      dictationWrites =
      <({StudyLibraryId libraryId, DictationItemRecord record})>[];
  final List<({StudyLibraryId libraryId, ReviewLogRecord record})> reviewWrites =
      <({StudyLibraryId libraryId, ReviewLogRecord record})>[];

  final Map<StudyLibraryId, List<Completer<void>>> _listDictationGates =
      <StudyLibraryId, List<Completer<void>>>{};
  final Map<StudyLibraryId, List<Completer<void>>> _saveFlashcardGates =
      <StudyLibraryId, List<Completer<void>>>{};
  final Map<StudyLibraryId, List<Completer<void>>> _appendReviewGates =
      <StudyLibraryId, List<Completer<void>>>{};

  bool holdNextListDictationItems = false;
  EchoError? nextListDictationError;
  bool holdNextSaveFlashcard = false;
  bool holdNextAppendReviewLog = false;
  EchoError? nextAppendReviewError;
  EchoError? nextPostCommitAttemptError;

  List<Completer<void>> listDictationGatesFor(StudyLibraryId libraryId) =>
      _listDictationGates[libraryId] ?? const <Completer<void>>[];

  List<Completer<void>> saveFlashcardGatesFor(StudyLibraryId libraryId) =>
      _saveFlashcardGates[libraryId] ?? const <Completer<void>>[];

  List<Completer<void>> appendReviewGatesFor(StudyLibraryId libraryId) =>
      _appendReviewGates[libraryId] ?? const <Completer<void>>[];

  List<({StudyLibraryId libraryId, FlashcardRecord record})>
      flashcardWritesFor(StudyLibraryId libraryId) => flashcardWrites
          .where((entry) => entry.libraryId == libraryId)
          .toList(growable: false);

  List<({StudyLibraryId libraryId, DictationItemRecord record})>
      dictationWritesFor(StudyLibraryId libraryId) => dictationWrites
          .where((entry) => entry.libraryId == libraryId)
          .toList(growable: false);

  List<({StudyLibraryId libraryId, ReviewLogRecord record})> reviewWritesFor(
    StudyLibraryId libraryId,
  ) =>
      reviewWrites
          .where((entry) => entry.libraryId == libraryId)
          .toList(growable: false);

  void seedDictationItem(StudyLibraryId libraryId, DictationItemRecord item) {
    _dictationItems
        .putIfAbsent(libraryId, () => <String, DictationItemRecord>{})[item.id] =
        item;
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
    if (holdNextSaveFlashcard) {
      holdNextSaveFlashcard = false;
      final gate = Completer<void>();
      _saveFlashcardGates
          .putIfAbsent(libraryId, () => <Completer<void>>[])
          .add(gate);
      await gate.future;
    }
    _flashcards
        .putIfAbsent(libraryId, () => <String, FlashcardRecord>{})[card.id] =
        card;
    flashcardWrites.add((libraryId: libraryId, record: card));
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
    dictationWrites.add((libraryId: libraryId, record: item));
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
    final map = _dictationItems[libraryId];
    final snapshot = map == null
        ? <DictationItemRecord>[]
        : (map.values.where((d) {
            if (sourceKind != null && d.sourceKind != sourceKind) return false;
            if (mediaId != null && d.mediaId != mediaId) return false;
            return true;
          }).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)));

    final shouldHold = holdNextListDictationItems;
    final errAfterGate = shouldHold ? nextListDictationError : null;
    if (shouldHold) {
      holdNextListDictationItems = false;
      nextListDictationError = null;
      final gate = Completer<void>();
      _listDictationGates
          .putIfAbsent(libraryId, () => <Completer<void>>[])
          .add(gate);
      await gate.future;
    }
    if (errAfterGate != null) {
      return Err<List<DictationItemRecord>, EchoError>(errAfterGate);
    }
    return Ok<List<DictationItemRecord>, EchoError>(snapshot);
  }

  @override
  Future<Result<void, EchoError>> appendReviewLog(
    StudyLibraryId libraryId,
    ReviewLogRecord log,
  ) async {
    final shouldHold = holdNextAppendReviewLog;
    final err = nextAppendReviewError;
    if (err != null && !shouldHold) {
      nextAppendReviewError = null;
      return Err<void, EchoError>(err);
    }
    if (shouldHold) {
      holdNextAppendReviewLog = false;
      nextAppendReviewError = null;
      final gate = Completer<void>();
      _appendReviewGates
          .putIfAbsent(libraryId, () => <Completer<void>>[])
          .add(gate);
      await gate.future;
      if (err != null) {
        return Err<void, EchoError>(err);
      }
    }
    _reviewLogs.putIfAbsent(libraryId, () => <ReviewLogRecord>[]).add(log);
    reviewWrites.add((libraryId: libraryId, record: log));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> saveDictationAttemptAtomically(
    StudyLibraryId libraryId, {
    DictationItemRecord? dictationItem,
    required ReviewLogRecord reviewLog,
  }) async {
    final trimmedLogId = reviewLog.id.trim();
    if (trimmedLogId.isEmpty || reviewLog.id != trimmedLogId) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '复习日志 ID 不能为空或包含首尾空白',
        ),
      );
    }
    if (dictationItem != null &&
        dictationItem.languageCode.trim().toLowerCase() != libraryId.value) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '听写条目语言与目标学习语库不一致',
        ),
      );
    }
    if (reviewLog.targetKind == ReviewTargetKind.dictation &&
        dictationItem != null &&
        reviewLog.dictationItemId != dictationItem.id) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '听写复习日志目标 ID 与听写条目不一致',
        ),
      );
    }

    final shouldHold = holdNextAppendReviewLog;
    final rollbackErr = shouldHold ? null : nextAppendReviewError;
    if (rollbackErr != null) {
      nextAppendReviewError = null;
      return Err<void, EchoError>(rollbackErr);
    }
    if (shouldHold) {
      final errAfterGate = nextAppendReviewError;
      holdNextAppendReviewLog = false;
      nextAppendReviewError = null;
      final gate = Completer<void>();
      _appendReviewGates
          .putIfAbsent(libraryId, () => <Completer<void>>[])
          .add(gate);
      await gate.future;
      if (errAfterGate != null) {
        return Err<void, EchoError>(errAfterGate);
      }
    }

    final existingLogs = _reviewLogs[libraryId] ?? const <ReviewLogRecord>[];
    for (final existingLog in existingLogs) {
      if (existingLog.id == trimmedLogId) {
        final matchesExisting =
            existingLog.targetKind == reviewLog.targetKind &&
                existingLog.cardId == reviewLog.cardId &&
                existingLog.dictationItemId == reviewLog.dictationItemId &&
                existingLog.sourceModule == reviewLog.sourceModule &&
                existingLog.rating == reviewLog.rating;
        if (!matchesExisting) {
          return const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.invalidInput,
              message: '复习日志 ID 已存在但内容不一致',
            ),
          );
        }
        return const Ok<void, EchoError>(null);
      }
    }

    if (dictationItem != null) {
      _dictationItems.putIfAbsent(
        libraryId,
        () => <String, DictationItemRecord>{},
      )[dictationItem.id] = dictationItem;
      dictationWrites.add((libraryId: libraryId, record: dictationItem));
    }
    _reviewLogs.putIfAbsent(libraryId, () => <ReviewLogRecord>[]).add(reviewLog);
    reviewWrites.add((libraryId: libraryId, record: reviewLog));

    final postCommitErr = nextPostCommitAttemptError;
    if (postCommitErr != null) {
      nextPostCommitAttemptError = null;
      return Err<void, EchoError>(postCommitErr);
    }
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<ReviewLogRecord>, EchoError>> listReviewLogs(
    StudyLibraryId libraryId, {
    ReviewTargetKind? targetKind,
    String? targetId,
  }) async =>
      Ok<List<ReviewLogRecord>, EchoError>(
        List<ReviewLogRecord>.unmodifiable(
          _reviewLogs[libraryId] ?? const <ReviewLogRecord>[],
        ),
      );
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
  group('DictationTabView _startSession & summary write guards (#212)', () {
    late _RecordingPerLibraryLearningRecordPort learningRecords;
    late DomainEventBus eventBus;
    late StateProvider<StudyLibraryId> activeLibProvider;
    late ProviderContainer container;

    setUp(() {
      learningRecords = _RecordingPerLibraryLearningRecordPort();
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
      'Probe A: delayed EN non-empty _startSession cannot enter Zen after switching to empty JA',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-1',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        // ja stays empty.
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        final startBtn = find.byKey(const ValueKey<String>('dictation_start_btn'));
        final emptyHint =
            find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(emptyHint, findsNothing);

        // Hold EN _startSession read, then switch to empty JA.
        learningRecords.holdNextListDictationItems = true;
        await tester.tap(startBtn);
        await tester.pump();
        final gates = learningRecords.listDictationGatesFor(StudyLibraryId.en);
        expect(gates, hasLength(1));

        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();
        expect(emptyHint, findsOneWidget);

        // Release stale EN non-empty result; must stay on JA entry with zero writes.
        gates.single.complete();
        await tester.pumpAndSettle();

        expect(container.read(dictationZenModeProvider), isFalse);
        expect(
          find.byKey(const ValueKey<String>('dictation_exit_zen_btn')),
          findsNothing,
        );
        expect(emptyHint, findsOneWidget);
        expect(learningRecords.dictationWritesFor(StudyLibraryId.ja), isEmpty);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.ja), isEmpty);
        expect(learningRecords.flashcardWritesFor(StudyLibraryId.ja), isEmpty);
      },
    );

    testWidgets(
      'Probe B: delayed EN empty _startSession cannot overwrite ready JA entry hint',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.ja,
          DictationItemRecord(
            id: 'ja-1',
            languageCode: 'ja',
            sourceKind: 'intensive',
            sentenceText: 'こんにちは',
            updatedAt: now,
          ),
        );
        // en starts empty.
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        final emptyHint =
            find.byKey(const ValueKey<String>('dictation_empty_hint'));
        expect(emptyHint, findsOneWidget);

        // Hold EN empty _startSession read, then switch to non-empty JA.
        learningRecords.holdNextListDictationItems = true;
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pump();
        final gates = learningRecords.listDictationGatesFor(StudyLibraryId.en);
        expect(gates, hasLength(1));

        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();
        expect(emptyHint, findsNothing);

        // Release stale EN empty result; JA entry must remain ready.
        gates.single.complete();
        await tester.pumpAndSettle();
        expect(emptyHint, findsNothing);
        expect(container.read(dictationZenModeProvider), isFalse);
      },
    );

    testWidgets(
      'Probe C: delayed EN error _startSession cannot pop stale SnackBar after switching to JA',
      (tester) async {
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        learningRecords.holdNextListDictationItems = true;
        learningRecords.nextListDictationError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'stale EN error',
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pump();
        final gates = learningRecords.listDictationGatesFor(StudyLibraryId.en);
        expect(gates, hasLength(1));

        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        gates.single.complete();
        await tester.pumpAndSettle();

        expect(find.byType(SnackBar), findsNothing);
        expect(find.text('stale EN error'), findsNothing);
      },
    );

    testWidgets(
      'generation guard drops stale EN _startSession even after switching EN -> JA -> EN',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-gen',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        learningRecords.holdNextListDictationItems = true;
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pump();
        final gates = learningRecords.listDictationGatesFor(StudyLibraryId.en);
        expect(gates, hasLength(1));

        // Round-trip switch EN -> JA -> EN before releasing the old EN request.
        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();
        container.read(activeLibProvider.notifier).state = StudyLibraryId.en;
        container.read(dictationActiveLanguageProvider.notifier).state = 'en';
        await tester.pumpAndSettle();

        gates.single.complete();
        await tester.pumpAndSettle();

        expect(container.read(dictationZenModeProvider), isFalse);
        expect(
          find.byKey(const ValueKey<String>('dictation_start_btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'recordAttempt cross-library Err keeps Zen open, shows error SnackBar, and does not count as completed',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-attempt-err',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();
        expect(container.read(dictationZenModeProvider), isTrue);

        // Switch library and language while already in Zen.
        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();

        // Must NOT advance into Summary on Err.
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );
        expect(container.read(dictationZenModeProvider), isTrue);
        expect(
          find.byKey(const ValueKey<String>('echo_overlay_toast')),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);
        expect(learningRecords.dictationWritesFor(StudyLibraryId.ja), isEmpty);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.ja), isEmpty);
        expect(learningRecords.dictationWritesFor(StudyLibraryId.en), isEmpty);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.en), isEmpty);

        // Early exit must reflect 0 / 1 completed and 0%, not 1 / 1.
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        expect(find.text('0 / 1'), findsOneWidget);
        expect(find.text('0%'), findsOneWidget);
      },
    );

    testWidgets(
      'recordAttempt storage Err keeps Zen open, shows error SnackBar, and does not advance to Summary',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-storage-err',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        learningRecords.nextAppendReviewError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'review log write failed',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );
        expect(container.read(dictationZenModeProvider), isTrue);
        expect(find.text('review log write failed'), findsOneWidget);

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();
        expect(find.text('0 / 1'), findsOneWidget);
        expect(find.text('0%'), findsOneWidget);
      },
    );

    testWidgets(
      'recordAttempt reverse-order mismatch (lang=ja, lib=en) refuses writes and stays in Zen',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-reverse-attempt',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        // Update language only (library remains en).
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );
        expect(container.read(dictationZenModeProvider), isTrue);
        expect(
          find.byKey(const ValueKey<String>('echo_overlay_toast')),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);
        expect(learningRecords.dictationWrites, isEmpty);
        expect(learningRecords.reviewWrites, isEmpty);
      },
    );

    testWidgets(
      'Summary _saveMissedWord cannot write an EN missed word into study_ja.sqlite after switching to JA',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-missed',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Stay brave.',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        // Trigger a miss on 'Stay' and exit early to Summary while still in EN.
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'wrong ',
        );
        await tester.pump();
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        final saveBtn =
            find.byKey(const ValueKey<String>('dictation_save_missed_btn_stay'));
        expect(saveBtn, findsOneWidget);

        // Switch active library & language to JA, then tap '+ 收入闪卡'.
        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(learningRecords.flashcardWritesFor(StudyLibraryId.ja), isEmpty);
        expect(learningRecords.flashcardWritesFor(StudyLibraryId.en), isEmpty);
        expect(
          find.byKey(const ValueKey<String>('echo_overlay_toast')),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);
        expect(find.text('已将 stay 收入闪卡'), findsNothing);
      },
    );

    testWidgets(
      'Summary _saveMissedWord refuses reverse-order mismatch (lang=ja, lib=en) without writing to either library',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-missed-rev',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Stay brave.',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'wrong ',
        );
        await tester.pump();
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();

        // Only language changes to ja while libraryId remains en.
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey<String>('dictation_save_missed_btn_stay')),
        );
        await tester.pumpAndSettle();

        expect(learningRecords.flashcardWrites, isEmpty);
        expect(
          find.byKey(const ValueKey<String>('echo_overlay_toast')),
          findsOneWidget,
        );
        expect(find.byType(SnackBar), findsNothing);
        expect(find.text('已将 stay 收入闪卡'), findsNothing);
      },
    );

    testWidgets(
      'late _saveMissedWord completion after switching to JA suppresses stale SnackBar and never writes JA',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-missed-late',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Stay brave.',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'wrong ',
        );
        await tester.pump();
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();

        learningRecords.holdNextSaveFlashcard = true;
        await tester.tap(
          find.byKey(const ValueKey<String>('dictation_save_missed_btn_stay')),
        );
        await tester.pump();
        final saveGates =
            learningRecords.saveFlashcardGatesFor(StudyLibraryId.en);
        expect(saveGates, hasLength(1));

        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        saveGates.single.complete();
        await tester.pumpAndSettle();

        expect(learningRecords.flashcardWritesFor(StudyLibraryId.ja), isEmpty);
        expect(find.text('已将 stay 收入闪卡'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
      },
    );

    testWidgets(
      'Summary replay button respects _startSession guards and works when matching language stays active',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-replay',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );

        // Hold replay _startSession, switch to empty JA, release stale EN -> must stay on Summary (no wrong Zen).
        learningRecords.holdNextListDictationItems = true;
        await tester.tap(find.text('再来一轮'));
        await tester.pump();
        final gates = learningRecords.listDictationGatesFor(StudyLibraryId.en);
        expect(gates, hasLength(1));

        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        gates.single.complete();
        await tester.pumpAndSettle();
        expect(container.read(dictationZenModeProvider), isFalse);
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );

        // Switch back to EN and tap '再来一轮' -> normal replay still enters Zen.
        container.read(activeLibProvider.notifier).state = StudyLibraryId.en;
        container.read(dictationActiveLanguageProvider.notifier).state = 'en';
        await tester.pumpAndSettle();
        await tester.tap(find.text('再来一轮'));
        await tester.pumpAndSettle();
        expect(container.read(dictationZenModeProvider), isTrue);
        expect(find.text('1 / 1'), findsOneWidget);
      },
    );

    testWidgets(
      'late _completeCurrentSentence completion after exiting Zen does not overwrite early-exit Summary',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-late-complete',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        learningRecords.holdNextAppendReviewLog = true;
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump();
        final reviewGates =
            learningRecords.appendReviewGatesFor(StudyLibraryId.en);
        expect(reviewGates, hasLength(1));

        // Exit early while appendReviewLog is still in flight.
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
        await tester.pumpAndSettle();
        expect(find.text('本轮已提前结束'), findsOneWidget);
        expect(find.text('0 / 1'), findsOneWidget);

        reviewGates.single.complete();
        await tester.pumpAndSettle();

        expect(find.text('本轮已提前结束'), findsOneWidget);
        expect(find.text('0 / 1'), findsOneWidget);
        expect(find.text('本轮听写完成'), findsNothing);
      },
    );

    testWidgets(
      'in-flight recordAttempt returning Err after switching to JA suppresses stale SnackBar',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-switch-during-attempt',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        learningRecords.holdNextAppendReviewLog = true;
        learningRecords.nextAppendReviewError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'late EN attempt error',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump();
        final reviewGates =
            learningRecords.appendReviewGatesFor(StudyLibraryId.en);
        expect(reviewGates, hasLength(1));

        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        reviewGates.single.complete();
        await tester.pumpAndSettle();

        expect(find.text('late EN attempt error'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );
        expect(learningRecords.dictationWritesFor(StudyLibraryId.ja), isEmpty);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.ja), isEmpty);
      },
    );

    testWidgets(
      'in-flight recordAttempt returning Ok after switching to JA does not jump to Summary or write JA',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-switch-during-attempt-ok',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        learningRecords.holdNextAppendReviewLog = true;
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pump();
        final reviewGates =
            learningRecords.appendReviewGatesFor(StudyLibraryId.en);
        expect(reviewGates, hasLength(1));

        container.read(activeLibProvider.notifier).state = StudyLibraryId.ja;
        container.read(dictationActiveLanguageProvider.notifier).state = 'ja';
        await tester.pumpAndSettle();

        reviewGates.single.complete();
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );
        expect(container.read(dictationZenModeProvider), isTrue);
        expect(learningRecords.dictationWritesFor(StudyLibraryId.ja), isEmpty);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.ja), isEmpty);
      },
    );

    testWidgets(
      'word-by-word recordAttempt Err can be retried via next button once the error clears',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-retry-after-err',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        learningRecords.nextAppendReviewError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'transient review error',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();

        expect(find.text('transient review error'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );

        // Wait for the transient error SnackBar to auto-dismiss so it no
        // longer covers the bottom toolbar's Next button, then retry.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        expect(find.text('本轮听写完成'), findsOneWidget);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.en), hasLength(1));
      },
    );

    testWidgets(
      'P2: word-by-word wrong attempt retry after appendReviewLog failure does not double-increment mistakeCount or duplicate review_logs',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-p2-word',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        // Mark sentence wrong first, then complete it so recordAttempt(wasCorrect: false) runs.
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'wrong ',
        );
        await tester.pump();

        learningRecords.nextAppendReviewError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'review log write failed',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();

        expect(find.text('review log write failed'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        final mistakes = (await learningRecords.listDictationItems(
          StudyLibraryId.en,
          sourceKind: 'mistake',
        ))
            .valueOrNull!;
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.en), hasLength(1));
      },
    );

    testWidgets(
      'P2: full-sentence wrong attempt retry after appendReviewLog failure does not double-increment mistakeCount or duplicate review_logs',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-p2-full',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Stay brave.',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_zen_more_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('整句盲打'));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_full_sentence_field')),
          'Stay quiet',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        learningRecords.nextAppendReviewError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'full-sentence review log failed',
        );
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(find.text('full-sentence review log failed'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        final mistakes = (await learningRecords.listDictationItems(
          StudyLibraryId.en,
          sourceKind: 'mistake',
        ))
            .valueOrNull!;
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        expect(learningRecords.reviewWritesFor(StudyLibraryId.en), hasLength(1));
      },
    );

    testWidgets(
      'P2: post-commit lost-ack retry reuses stable attemptId so mistakeCount and review_logs stay at 1',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-p2-lost-ack',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'wrong ',
        );
        await tester.pump();

        // Simulate DB commit succeeded before the error crossed back to the UI.
        learningRecords.nextPostCommitAttemptError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'lost ack after commit',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();

        expect(find.text('lost ack after commit'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );

        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        final mistakes = (await learningRecords.listDictationItems(
          StudyLibraryId.en,
          sourceKind: 'mistake',
        ))
            .valueOrNull!;
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        expect(find.text('0%'), findsOneWidget);
        final logs = learningRecords.reviewWritesFor(StudyLibraryId.en);
        expect(logs, hasLength(1));
        expect(logs.single.record.rating, ReviewRating.forgot.value);
      },
    );

    testWidgets(
      'P2: full-sentence lost-ack retry after editing answer to correct replays original wrong attempt without conflict',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-p2-full-regrade',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Stay brave.',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_zen_more_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('整句盲打'));
        await tester.pumpAndSettle();

        // First grade wrong ('Stay quiet') and commit with lost ack.
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_full_sentence_field')),
          'Stay quiet',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        learningRecords.nextPostCommitAttemptError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'lost ack after full commit',
        );
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(find.text('lost ack after full commit'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('dictation_pending_retry_hint')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsNothing,
        );

        // User edits answer to the correct sentence and presses Enter to regrade.
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_full_sentence_field')),
          'Stay brave.',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        // Retry Next: must replay the original wrong attempt (rating=forgot),
        // advance without conflict, preserve 0% accuracy & missed word 'brave'.
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        expect(find.text('0%'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('dictation_save_missed_btn_brave')),
          findsOneWidget,
        );
        final mistakes = (await learningRecords.listDictationItems(
          StudyLibraryId.en,
          sourceKind: 'mistake',
        ))
            .valueOrNull!;
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        final logs = learningRecords.reviewWritesFor(StudyLibraryId.en);
        expect(logs, hasLength(1));
        expect(logs.single.record.rating, ReviewRating.forgot.value);
      },
    );

    testWidgets(
      'P2: switching to full-sentence mode while an attempt is pending does not deadlock Next retry',
      (tester) async {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        learningRecords.seedDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'en-p2-toggle-retry',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello',
            updatedAt: now,
          ),
        );
        await tester.pumpWidget(_buildHost(container: container));
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'wrong ',
        );
        await tester.pump();

        learningRecords.nextPostCommitAttemptError = const EchoError(
          code: EchoErrorCode.storageError,
          message: 'lost ack before mode toggle',
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('dictation_word_input_field')),
          'Hello ',
        );
        await tester.pump(const Duration(milliseconds: 800));
        await tester.pumpAndSettle();
        expect(find.text('lost ack before mode toggle'), findsOneWidget);

        // Wait for SnackBar to dismiss, then switch to full-sentence mode (clears _fullDiffSegments).
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('dictation_zen_more_btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('整句盲打'));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_pending_retry_hint')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_next')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('dictation_summary_view')),
          findsOneWidget,
        );
        expect(find.text('0%'), findsOneWidget);
        final mistakes = (await learningRecords.listDictationItems(
          StudyLibraryId.en,
          sourceKind: 'mistake',
        ))
            .valueOrNull!;
        expect(mistakes, hasLength(1));
        expect(mistakes.single.mistakeCount, 1);
        final logs = learningRecords.reviewWritesFor(StudyLibraryId.en);
        expect(logs, hasLength(1));
        expect(logs.single.record.rating, ReviewRating.forgot.value);
      },
    );
  });
}
