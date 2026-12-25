import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeSnapshotPort implements SubtitleSnapshotPort {
  _FakeSnapshotPort(this.snapshots);

  final Map<String, EffectiveSubtitleSnapshot> snapshots;

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    final snap = snapshots[mediaId];
    if (snap == null) {
      return const Err<EffectiveSubtitleSnapshot, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'missing snapshot'),
      );
    }
    return Ok<EffectiveSubtitleSnapshot, EchoError>(snap);
  }

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async =>
      const Ok<void, EchoError>(null);
}

final class _InMemoryLearningRecordPort implements LearningRecordPort {
  final Map<String, FlashcardRecord> flashcards = <String, FlashcardRecord>{};
  final Map<String, DictationItemRecord> dictationItems =
      <String, DictationItemRecord>{};
  final List<ReviewLogRecord> reviewLogs = <ReviewLogRecord>[];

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
    flashcards[card.id] = card;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<FlashcardRecord?, EchoError>> getFlashcard(
    StudyLibraryId libraryId,
    String cardId,
  ) async =>
      Ok<FlashcardRecord?, EchoError>(flashcards[cardId]);

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? status,
    String? cardType,
    String? mediaId,
  }) async {
    final rows = flashcards.values.where((c) {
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
    dictationItems[item.id] = item;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<DictationItemRecord?, EchoError>> getDictationItem(
    StudyLibraryId libraryId,
    String itemId,
  ) async =>
      Ok<DictationItemRecord?, EchoError>(dictationItems[itemId]);

  @override
  Future<Result<List<DictationItemRecord>, EchoError>> listDictationItems(
    StudyLibraryId libraryId, {
    String? sourceKind,
    String? mediaId,
  }) async {
    final rows = dictationItems.values.where((d) {
      if (sourceKind != null && d.sourceKind != sourceKind) return false;
      if (mediaId != null && d.mediaId != mediaId) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return Ok<List<DictationItemRecord>, EchoError>(rows);
  }

  @override
  Future<Result<void, EchoError>> appendReviewLog(
    StudyLibraryId libraryId,
    ReviewLogRecord log,
  ) async {
    // Enforce the same referential & exclusivity guarantees as StudyReviewLogs.
    if (log.targetKind == ReviewTargetKind.flashcard) {
      if (log.cardId == null ||
          log.dictationItemId != null ||
          !flashcards.containsKey(log.cardId)) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'FK violation for flashcard review log',
          ),
        );
      }
    } else {
      if (log.dictationItemId == null ||
          log.cardId != null ||
          !dictationItems.containsKey(log.dictationItemId)) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'FK violation for dictation review log',
          ),
        );
      }
    }
    reviewLogs.add(log);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<List<ReviewLogRecord>, EchoError>> listReviewLogs(
    StudyLibraryId libraryId, {
    ReviewTargetKind? targetKind,
    String? targetId,
  }) async {
    final rows = reviewLogs.where((log) {
      if (targetKind != null && log.targetKind != targetKind) return false;
      if (targetId != null) {
        if (targetKind == ReviewTargetKind.dictation) {
          return log.dictationItemId == targetId;
        }
        if (targetKind == ReviewTargetKind.flashcard) {
          return log.cardId == targetId;
        }
        return log.cardId == targetId || log.dictationItemId == targetId;
      }
      return true;
    }).toList();
    return Ok<List<ReviewLogRecord>, EchoError>(rows);
  }
}

final class _InMemoryLifecyclePort implements StudyLibraryLifecyclePort {
  final Map<String, String> settings = <String, String>{};

  @override
  Future<Result<String?, EchoError>> getLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) async =>
      Ok<String?, EchoError>(settings['${libraryId.value}:$key']);

  @override
  Future<Result<void, EchoError>> setLibrarySetting(
    StudyLibraryId libraryId,
    String key,
    String valueJson, {
    int? updatedAtMs,
  }) async {
    settings['${libraryId.value}:$key'] = valueJson;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> deleteLibrarySetting(
    StudyLibraryId libraryId,
    String key,
  ) async {
    settings.remove('${libraryId.value}:$key');
    return const Ok<void, EchoError>(null);
  }

  @override
  int activeLeaseCount(StudyLibraryId libraryId) => 1;

  @override
  Future<Result<void, EchoError>> closeAll() async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<LanguageProfileRecord?, EchoError>> getLanguageProfile(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<LanguageProfileRecord?, EchoError>(null);

  @override
  bool isLibraryOpen(StudyLibraryId libraryId) => true;

  @override
  Future<Result<void, EchoError>> openAndVerifyLibrary(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  List<StudyLibraryId> openLibraryIds() => const <StudyLibraryId>[];

  @override
  Future<Result<void, EchoError>> pinForegroundLibrary(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> saveLanguageProfile(
    StudyLibraryId libraryId,
    LanguageProfileRecord profile,
  ) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> unpinForegroundLibrary(
    StudyLibraryId libraryId,
  ) async =>
      const Ok<void, EchoError>(null);
}

final class _FakeMediaLibraryPort implements MediaLibraryPort {
  _FakeMediaLibraryPort({
    required this.entries,
    required this.seriesEpisodes,
    required this.bindingsByMedia,
  });

  final List<LibraryEntrySummary> entries;
  final Map<String, List<LibrarySeriesEpisode>> seriesEpisodes;
  final Map<String, List<SubtitleBindingRecord>> bindingsByMedia;

  @override
  Future<Result<List<LibraryEntrySummary>, EchoError>> listLibraryEntries(
    StudyLibraryId libraryId, {
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async =>
      Ok<List<LibraryEntrySummary>, EchoError>(entries);

  @override
  Future<Result<List<SubtitleBindingRecord>, EchoError>> listSubtitleBindings(
    StudyLibraryId libraryId,
    String mediaId,
  ) async =>
      Ok<List<SubtitleBindingRecord>, EchoError>(
        bindingsByMedia[mediaId] ?? const <SubtitleBindingRecord>[],
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeContainerPort implements ContainerAndGroupPort {
  _FakeContainerPort(this.details);

  final Map<String, LibrarySeriesDetail> details;

  @override
  Future<Result<LibrarySeriesDetail, EchoError>> loadSeriesDetail(
    StudyLibraryId libraryId,
    String containerId,
  ) async {
    final detail = details[containerId];
    if (detail == null) {
      return const Err<LibrarySeriesDetail, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'missing series'),
      );
    }
    return Ok<LibrarySeriesDetail, EchoError>(detail);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
      'forStudyLibrary schedules 3 sources, never inserts fake dictation-anchor-* flashcards, and satisfies review_logs targetKind contracts',
      () async {
    final now = DateTime.utc(2026, 6, 1, 10, 0).millisecondsSinceEpoch;
    final learningRecords = _InMemoryLearningRecordPort();
    final lifecycle = _InMemoryLifecyclePort();

    await learningRecords.saveFlashcard(
      StudyLibraryId.en,
      FlashcardRecord(
        id: 'card-clip-1',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'Detached Clip',
        contextSentence: 'Keep going forward.',
        dueAt: now,
        updatedAt: now + 30,
      ),
    );
    await learningRecords.saveDictationItem(
      StudyLibraryId.en,
      DictationItemRecord(
        id: 'int-1',
        languageCode: 'en',
        sourceKind: 'intensive',
        sentenceText: 'Brave hearts endure storms.',
        updatedAt: now + 20,
      ),
    );
    await learningRecords.saveDictationItem(
      StudyLibraryId.en,
      DictationItemRecord(
        id: 'mis-1',
        languageCode: 'en',
        sourceKind: 'mistake',
        sentenceText: 'Practice makes steady progress.',
        mistakeCount: 2,
        updatedAt: now + 10,
      ),
    );

    final snapshot = buildEffectiveSubtitleSnapshot(
      libraryId: StudyLibraryId.en,
      mediaId: 'ep-1',
      cefrLevel: 'B1',
      primary: const RawSubtitleTrackData(
        bindingId: 'pb-ep-1',
        languageCode: 'en',
        originType: 'local_file',
        offsetMs: 0,
        timelineMap: SubtitleTimelineMap(
          scale: 1.0,
          segments: <SubtitleTimelineSegment>[],
        ),
        rawCues: <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 0,
            startMs: 0,
            endMs: 2500,
            text: 'Snapshot cue arrives safely.',
          ),
        ],
        patches: <SubtitleCuePatchRecord>[],
      ),
      secondary: null,
    );

    final mediaLib = _FakeMediaLibraryPort(
      entries: <LibraryEntrySummary>[
        LibraryEntrySummary(
          id: 'series-1',
          isContainer: true,
          mediaType: 'series',
          title: 'Show',
          sourceScheme: MediaSourceScheme.local,
          durationMs: 0,
          lastPositionMs: 0,
          updatedAt: now,
          sourceAvailability: MediaSourceAvailability.available,
        ),
      ],
      seriesEpisodes: const <String, List<LibrarySeriesEpisode>>{},
      bindingsByMedia: <String, List<SubtitleBindingRecord>>{
        'ep-1': <SubtitleBindingRecord>[
          SubtitleBindingRecord(
            id: 'pb-ep-1',
            mediaId: 'ep-1',
            slot: SubtitleSlot.primaryTarget,
            originType: SubtitleOriginType.localFile.dbValue,
            languageCode: 'en',
            updatedAt: now + 5,
          ),
        ],
      },
    );
    final containerPort = _FakeContainerPort(<String, LibrarySeriesDetail>{
      'series-1': LibrarySeriesDetail(
        container: MediaContainerRecord(
          id: 'series-1',
          kind: MediaContainerKind.series,
          title: 'Show',
          createdAt: now,
          updatedAt: now,
        ),
        resumeEpisodeIndex: 0,
        words: const <FlashcardRecord>[],
        clips: const <ClipRecord>[],
        episodes: <LibrarySeriesEpisode>[
          LibrarySeriesEpisode(
            item: MediaItemRecord(
              id: 'ep-1',
              mediaType: 'video',
              title: 'Ep 1',
              sourceScheme: MediaSourceScheme.local,
              sourceUri: '/tmp/ep1.mp4',
              createdAt: now,
              updatedAt: now,
            ),
            sourceAvailability: MediaSourceAvailability.available,
            primaryLanguageCode: 'en',
          ),
        ],
      ),
    });

    final scheduler = DictationScheduler.forStudyLibrary(
      libraryId: StudyLibraryId.en,
      learningRecords: learningRecords,
      mediaLibrary: mediaLib,
      containerAndGroup: containerPort,
      libraryLifecycle: lifecycle,
      snapshotPort: _FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'ep-1': snapshot,
      }),
    );

    final batchRes = await scheduler.scheduleBatch('en');
    expect(batchRes.isOk, isTrue);
    final batch = batchRes.valueOrNull!;
    expect(
      batch.map((e) => e.sentenceText),
      containsAll(<String>[
        'Keep going forward.',
        'Brave hearts endure storms.',
        'Practice makes steady progress.',
        'Snapshot cue arrives safely.',
      ]),
    );

    // 1. Snapshot cue correct -> creates real intensive dictation item, logs dictation targetKind.
    final snapItem = batch
        .singleWhere((e) => e.sentenceText == 'Snapshot cue arrives safely.');
    expect(
      (await scheduler.recordAttempt(
        item: snapItem,
        wasCorrect: true,
        elapsedMs: 1100,
      ))
          .isOk,
      isTrue,
    );

    // 2. Snapshot cue wrong -> upserts mistake row, logs dictation targetKind.
    expect(
      (await scheduler.recordAttempt(
        item: snapItem,
        wasCorrect: false,
        elapsedMs: 1400,
      ))
          .isOk,
      isTrue,
    );

    // 3. Existing mistake item wrong -> increments mistakeCount, logs dictation targetKind.
    final mistakeItem = batch
        .singleWhere((e) => e.sentenceText == 'Practice makes steady progress.');
    expect(
      (await scheduler.recordAttempt(
        item: mistakeItem,
        wasCorrect: false,
        elapsedMs: 900,
      ))
          .isOk,
      isTrue,
    );
    expect(learningRecords.dictationItems['mis-1']!.mistakeCount, 3);

    // 4. Real clip flashcard wrong -> logs flashcard targetKind without mutating dueAt, adds mistake row.
    final clipItem =
        batch.singleWhere((e) => e.sentenceText == 'Keep going forward.');
    expect(
      (await scheduler.recordAttempt(
        item: clipItem,
        wasCorrect: false,
        elapsedMs: 1600,
      ))
          .isOk,
      isTrue,
    );
    expect(learningRecords.flashcards['card-clip-1']!.dueAt, now);

    // Assert zero fake dictation-anchor-* or system_dictation rows anywhere.
    expect(
      learningRecords.flashcards.values.any(
        (c) =>
            c.id.startsWith('dictation-anchor-') ||
            c.status == 'system_dictation',
      ),
      isFalse,
    );
    expect(learningRecords.reviewLogs, hasLength(4));
    expect(
      learningRecords.reviewLogs
          .where((l) => l.targetKind == ReviewTargetKind.dictation),
      hasLength(3),
    );
    expect(
      learningRecords.reviewLogs
          .where((l) => l.targetKind == ReviewTargetKind.flashcard),
      hasLength(1),
    );
    for (final log in learningRecords.reviewLogs) {
      expect(log.sourceModule, 'dictation');
      expect(log.cardId?.startsWith('dictation-anchor-') ?? false, isFalse);
    }

    // Missed words persist via LearningRecordPort with deduplication.
    final saved1 = await scheduler.saveMissedWordsToFlashcards(
      languageCode: 'en',
      words: const <String>['Resilient', 'resilient', 'brave'],
      contextSentence: 'Stay resilient and brave.',
    );
    expect(saved1.valueOrNull, 2);
    expect(
      learningRecords.flashcards.values
          .where((c) => c.cardType == 'word')
          .map((c) => c.frontText),
      containsAll(<String>['resilient', 'brave']),
    );
  });

  test(
      'forStudyLibrary rejects cross-library language codes and fails closed without lifecycle port on saveConfig',
      () async {
    final learningRecords = _InMemoryLearningRecordPort();
    final scheduler = DictationScheduler.forStudyLibrary(
      libraryId: StudyLibraryId.en,
      learningRecords: learningRecords,
      snapshotPort: _FakeSnapshotPort(const <String, EffectiveSubtitleSnapshot>{}),
    );

    expect((await scheduler.scheduleBatch('ja')).isErr, isTrue);
    expect(
      (await scheduler.saveConfig('en', const DictationDeckConfig())).isErr,
      isTrue,
    );
    expect(
      (await scheduler.saveMissedWordsToFlashcards(
        languageCode: 'ja',
        words: const <String>['学生'],
      ))
          .isErr,
      isTrue,
    );
  });

  test(
      'recordAttempt validates negative elapsedMs before mutating mistake pool and resolves clipId cards cleanly',
      () async {
    final now = DateTime.utc(2026, 6, 1, 12, 0).millisecondsSinceEpoch;
    final learningRecords = _InMemoryLearningRecordPort();
    await learningRecords.saveFlashcard(
      StudyLibraryId.en,
      FlashcardRecord(
        id: 'card-by-clip',
        languageCode: 'en',
        cardType: 'clip',
        frontText: 'Clip Only',
        clipId: 'clip-42',
        dueAt: now,
        updatedAt: now,
      ),
    );
    final scheduler = DictationScheduler.forStudyLibrary(
      libraryId: StudyLibraryId.en,
      learningRecords: learningRecords,
      snapshotPort: _FakeSnapshotPort(const <String, EffectiveSubtitleSnapshot>{}),
    );

    final negRes = await scheduler.recordAttempt(
      item: const DictationQueueItem(
        id: 'ephemeral-neg',
        languageCode: 'en',
        sourceKind: DictationSourceKind.intensiveCue,
        sentenceText: 'Must not write dirty mistake row.',
      ),
      wasCorrect: false,
      elapsedMs: -5,
    );
    expect(negRes.isErr, isTrue);
    expect(negRes.errorOrNull!.code, EchoErrorCode.invalidInput);
    expect(learningRecords.dictationItems, isEmpty);
    expect(learningRecords.reviewLogs, isEmpty);

    final clipOnlyRes = await scheduler.recordAttempt(
      item: const DictationQueueItem(
        id: 'clip-only-item',
        languageCode: 'en',
        sourceKind: DictationSourceKind.intensiveCue,
        clipId: 'clip-42',
        sentenceText: 'Matched via clipId.',
      ),
      wasCorrect: true,
      elapsedMs: 400,
    );
    expect(clipOnlyRes.isOk, isTrue);
    expect(learningRecords.reviewLogs, hasLength(1));
    expect(
      learningRecords.reviewLogs.single.targetKind,
      ReviewTargetKind.flashcard,
    );
    expect(learningRecords.reviewLogs.single.cardId, 'card-by-clip');
  });

  test(
      'dictationSchedulerProvider works seamlessly when reviewSchedulerPortProvider switches implementations',
      () async {
    for (final impl in const <ReviewSchedulerPort>[
      FsrsReviewScheduler(),
      FixedIntervalReviewScheduler(),
    ]) {
      final learningRecords = _InMemoryLearningRecordPort();
      final container = ProviderContainer(
        overrides: <Override>[
          dictationLibraryIdProvider.overrideWithValue(StudyLibraryId.en),
          dictationLearningRecordPortProvider.overrideWithValue(learningRecords),
          dictationSubtitleSnapshotPortProvider.overrideWithValue(
            _FakeSnapshotPort(const <String, EffectiveSubtitleSnapshot>{}),
          ),
          reviewSchedulerPortProvider.overrideWithValue(impl),
        ],
      );
      addTearDown(container.dispose);

      final scheduler = container.read(dictationSchedulerProvider);
      final res = await scheduler.recordAttempt(
        item: const DictationQueueItem(
          id: 'ephemeral-cue-1',
          languageCode: 'en',
          sourceKind: DictationSourceKind.intensiveCue,
          sentenceText: 'Zero anchor rows.',
        ),
        wasCorrect: true,
        elapsedMs: 500,
      );
      expect(res.isOk, isTrue);
      expect(learningRecords.flashcards, isEmpty);
      expect(learningRecords.reviewLogs, hasLength(1));
      expect(
        learningRecords.reviewLogs.single.targetKind,
        ReviewTargetKind.dictation,
      );
    }
  });
}
