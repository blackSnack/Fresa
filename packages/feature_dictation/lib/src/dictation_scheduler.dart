import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'dictation_models.dart';

/// Queries the 3 isolated dictation sources, enforces [DictationDeckConfig],
/// records `review_logs` (`source_module = 'dictation'`), updates the mistake
/// pool, and collects missed words into Flashcards.
///
/// Under the per-library storage schema ([DictationScheduler.forStudyLibrary]),
/// all reads and writes flow through [LearningRecordPort] with decoupled
/// `target_kind = 'dictation'` review logs and zero fake
/// `dictation-anchor-<lang>` flashcard rows (ADR-0007, #124 §5, #155).
final class DictationScheduler {
  /// Transitional single-database constructor kept for legacy `EchoDatabase`
  /// callers and tests until both Flashcards and Dictation migrate atomically.
  DictationScheduler({
    required EchoDatabase db,
    this.dictionary,
    this.eventBus,
    SubtitleSnapshotPort? snapshotPort,
    this.cefrLevel = 'B1',
  })  : db = db,
        libraryId = null,
        learningRecords = null,
        mediaLibrary = null,
        containerAndGroup = null,
        libraryLifecycle = null,
        _snapshotPort = snapshotPort ?? SubtitleRepository(db: db);

  /// Pure-port constructor targeting a specific per-language Study Library
  /// without ever touching legacy [EchoDatabase] or creating fake anchor cards.
  DictationScheduler.forStudyLibrary({
    required StudyLibraryId this.libraryId,
    required LearningRecordPort this.learningRecords,
    this.mediaLibrary,
    this.containerAndGroup,
    this.libraryLifecycle,
    this.dictionary,
    this.eventBus,
    required SubtitleSnapshotPort snapshotPort,
    this.cefrLevel = 'B1',
  })  : db = null,
        _snapshotPort = snapshotPort;

  static String configKeyForLanguage(String languageCode) =>
      'dictation.config.$languageCode';

  final EchoDatabase? db;
  final StudyLibraryId? libraryId;
  final LearningRecordPort? learningRecords;
  final MediaLibraryPort? mediaLibrary;
  final ContainerAndGroupPort? containerAndGroup;
  final StudyLibraryLifecyclePort? libraryLifecycle;
  final CoreEnDictionary? dictionary;
  final DomainEventBus? eventBus;
  final SubtitleSnapshotPort _snapshotPort;
  final String cefrLevel;

  bool get _usesStudyLibraryPorts =>
      learningRecords != null && libraryId != null;

  Result<StudyLibraryId, EchoError> _requireMatchingLibrary(
    String languageCode,
  ) {
    final parsed = StudyLibraryId.parse(languageCode);
    if (parsed.isErr) return parsed;
    final requested = parsed.valueOrNull!;
    final bound = libraryId!;
    if (requested != bound) {
      return Err<StudyLibraryId, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              '听写操作语言 "${requested.value}" 与绑定学习语库 "${bound.value}" 不一致',
        ),
      );
    }
    return Ok<StudyLibraryId, EchoError>(bound);
  }

  /// Loads persisted [DictationDeckConfig] for [languageCode].
  Future<Result<DictationDeckConfig, EchoError>> loadConfig(
    String languageCode,
  ) async {
    try {
      if (_usesStudyLibraryPorts) {
        final libRes = _requireMatchingLibrary(languageCode);
        if (libRes.isErr) {
          return Err<DictationDeckConfig, EchoError>(libRes.errorOrNull!);
        }
        final lifecycle = libraryLifecycle;
        if (lifecycle == null) {
          return const Ok<DictationDeckConfig, EchoError>(
            DictationDeckConfig(),
          );
        }
        final rawRes = await lifecycle.getLibrarySetting(
          libRes.valueOrNull!,
          configKeyForLanguage(languageCode),
        );
        if (rawRes.isErr) {
          return Err<DictationDeckConfig, EchoError>(rawRes.errorOrNull!);
        }
        final raw = rawRes.valueOrNull;
        if (raw == null || raw.isEmpty) {
          return const Ok<DictationDeckConfig, EchoError>(
            DictationDeckConfig(),
          );
        }
        final map = jsonDecode(raw) as Map<String, dynamic>;
        return Ok<DictationDeckConfig, EchoError>(
          DictationDeckConfig.fromJson(map),
        );
      }

      final raw = await db!.getSetting(configKeyForLanguage(languageCode));
      if (raw == null || raw.isEmpty) {
        return const Ok<DictationDeckConfig, EchoError>(DictationDeckConfig());
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return Ok<DictationDeckConfig, EchoError>(
        DictationDeckConfig.fromJson(map),
      );
    } catch (e) {
      return Err<DictationDeckConfig, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取听写牌组配置失败',
          cause: e,
        ),
      );
    }
  }

  /// Persists [config] under `app_settings` (`dictation.config.<lang>`).
  Future<Result<void, EchoError>> saveConfig(
    String languageCode,
    DictationDeckConfig config,
  ) async {
    try {
      if (_usesStudyLibraryPorts) {
        final libRes = _requireMatchingLibrary(languageCode);
        if (libRes.isErr) {
          return Err<void, EchoError>(libRes.errorOrNull!);
        }
        final lifecycle = libraryLifecycle;
        if (lifecycle == null) {
          return const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.resourceUnavailable,
              message: '未绑定学习语库设置端口，无法保存听写牌组配置',
            ),
          );
        }
        return await lifecycle.setLibrarySetting(
          libRes.valueOrNull!,
          configKeyForLanguage(languageCode),
          jsonEncode(config.toJson()),
        );
      }

      await db!.setSetting(
        configKeyForLanguage(languageCode),
        jsonEncode(config.toJson()),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存听写牌组配置失败',
          cause: e,
        ),
      );
    }
  }

  /// Builds a language-isolated batch combining the enabled source pools.
  /// Detached clips (`mediaId == null`) remain playable even when other media
  /// are excluded.
  Future<Result<List<DictationQueueItem>, EchoError>> scheduleBatch(
    String languageCode, {
    String? cefrLevel,
  }) async {
    if (_usesStudyLibraryPorts) {
      return _scheduleBatchForStudyLibrary(
        languageCode,
        cefrLevel: cefrLevel,
      );
    }

    try {
      final legacyDb = db!;
      final cfgRes = await loadConfig(languageCode);
      if (cfgRes.isErr) {
        return Err<List<DictationQueueItem>, EchoError>(cfgRes.errorOrNull!);
      }
      final config = cfgRes.valueOrNull!;
      final excluded = config.excludedMediaIds.toSet();
      final candidates = <DictationQueueItem>[];

      bool isIncludedMedia(String? mediaId) {
        if (mediaId == null) return true; // Detached ~80KB clips stay playable!
        return !excluded.contains(mediaId);
      }

      // Source 1: Clips & Favorite subtitle/clip cards
      if (config.enableClipsAndFavorites) {
        final cards = await (legacyDb.select(legacyDb.flashcards)
              ..where(
                (t) =>
                    t.languageCode.equals(languageCode) &
                    t.status.equals('active') &
                    (t.cardType.equals('clip') |
                        t.cardType.equals('subtitle') |
                        t.cardType.equals('phrase')),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();

        for (final card in cards) {
          if (!isIncludedMedia(card.mediaId)) continue;
          final sentence = card.contextSentence?.trim().isNotEmpty == true
              ? card.contextSentence!.trim()
              : card.frontText.trim();
          if (sentence.isEmpty) continue;
          candidates.add(
            DictationQueueItem(
              id: card.id,
              languageCode: languageCode,
              sourceKind: DictationSourceKind.clipOrFavorite,
              sentenceText: sentence,
              translationText: card.contextTrans ?? card.backMeaning,
              mediaId: card.mediaId,
              clipId: card.clipId,
              cardId: card.id,
              audioBlobHash: card.audioBlobHash,
              updatedAtMs: card.updatedAt,
            ),
          );
        }
      }

      // Source 2: Intensive listening sentences + bound library primary cues
      if (config.enableIntensiveCues) {
        final intensiveRows = await (legacyDb.select(legacyDb.dictationItems)
              ..where(
                (t) =>
                    t.languageCode.equals(languageCode) &
                    t.sourceKind.equals('intensive'),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)]))
            .get();

        for (final row in intensiveRows) {
          if (!isIncludedMedia(row.mediaId)) continue;
          if (row.sentenceText.trim().isEmpty) continue;
          candidates.add(
            DictationQueueItem(
              id: row.id,
              languageCode: languageCode,
              sourceKind: DictationSourceKind.intensiveCue,
              sentenceText: row.sentenceText.trim(),
              translationText: row.translationText,
              mediaId: row.mediaId,
              clipId: row.clipId,
              audioBlobHash: row.audioBlobHash,
              mistakeCount: row.mistakeCount,
              updatedAtMs: row.updatedAt,
            ),
          );
        }

        final appendErr = await _appendSnapshotCues(
          languageCode: languageCode,
          cefrLevel: cefrLevel ?? this.cefrLevel,
          excludedMediaIds: excluded,
          sink: candidates,
        );
        if (appendErr != null) {
          return Err<List<DictationQueueItem>, EchoError>(appendErr);
        }
      }

      // Source 3: Mistake pool
      if (config.enableMistakePool) {
        final mistakeRows = await (legacyDb.select(legacyDb.dictationItems)
              ..where(
                (t) =>
                    t.languageCode.equals(languageCode) &
                    t.sourceKind.equals('mistake'),
              )
              ..orderBy([
                (t) => OrderingTerm.desc(t.mistakeCount),
                (t) => OrderingTerm.desc(t.updatedAt),
              ]))
            .get();

        for (final row in mistakeRows) {
          if (!isIncludedMedia(row.mediaId)) continue;
          if (row.sentenceText.trim().isEmpty) continue;
          candidates.add(
            DictationQueueItem(
              id: row.id,
              languageCode: languageCode,
              sourceKind: DictationSourceKind.mistakePool,
              sentenceText: row.sentenceText.trim(),
              translationText: row.translationText,
              mediaId: row.mediaId,
              clipId: row.clipId,
              audioBlobHash: row.audioBlobHash,
              mistakeCount: row.mistakeCount,
              updatedAtMs: row.updatedAt,
            ),
          );
        }
      }

      return Ok<List<DictationQueueItem>, EchoError>(
        _finalizeBatch(candidates, config.batchSize),
      );
    } catch (e) {
      return Err<List<DictationQueueItem>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '构建听写训练批次失败',
          cause: e,
        ),
      );
    }
  }

  Future<Result<List<DictationQueueItem>, EchoError>>
      _scheduleBatchForStudyLibrary(
    String languageCode, {
    String? cefrLevel,
  }) async {
    final libRes = _requireMatchingLibrary(languageCode);
    if (libRes.isErr) {
      return Err<List<DictationQueueItem>, EchoError>(libRes.errorOrNull!);
    }
    final libId = libRes.valueOrNull!;
    final records = learningRecords!;

    try {
      final cfgRes = await loadConfig(libId.value);
      if (cfgRes.isErr) {
        return Err<List<DictationQueueItem>, EchoError>(cfgRes.errorOrNull!);
      }
      final config = cfgRes.valueOrNull!;
      final excluded = config.excludedMediaIds.toSet();
      final candidates = <DictationQueueItem>[];

      bool isIncludedMedia(String? mediaId) {
        if (mediaId == null) return true;
        return !excluded.contains(mediaId);
      }

      if (config.enableClipsAndFavorites) {
        final cardsRes = await records.listFlashcards(libId, status: 'active');
        if (cardsRes.isErr) {
          return Err<List<DictationQueueItem>, EchoError>(
            cardsRes.errorOrNull!,
          );
        }
        for (final card in cardsRes.valueOrNull!) {
          if (card.languageCode != libId.value) continue;
          if (card.cardType != 'clip' &&
              card.cardType != 'subtitle' &&
              card.cardType != 'phrase') {
            continue;
          }
          if (!isIncludedMedia(card.mediaId)) continue;
          final sentence = card.contextSentence?.trim().isNotEmpty == true
              ? card.contextSentence!.trim()
              : card.frontText.trim();
          if (sentence.isEmpty) continue;
          candidates.add(
            DictationQueueItem(
              id: card.id,
              languageCode: libId.value,
              sourceKind: DictationSourceKind.clipOrFavorite,
              sentenceText: sentence,
              translationText: card.contextTrans ?? card.backMeaning,
              mediaId: card.mediaId,
              clipId: card.clipId,
              cardId: card.id,
              audioBlobHash: card.audioBlobHash,
              updatedAtMs: card.updatedAt,
            ),
          );
        }
      }

      if (config.enableIntensiveCues) {
        final intensiveRes = await records.listDictationItems(
          libId,
          sourceKind: 'intensive',
        );
        if (intensiveRes.isErr) {
          return Err<List<DictationQueueItem>, EchoError>(
            intensiveRes.errorOrNull!,
          );
        }
        for (final row in intensiveRes.valueOrNull!) {
          if (row.languageCode != libId.value) continue;
          if (!isIncludedMedia(row.mediaId)) continue;
          if (row.sentenceText.trim().isEmpty) continue;
          candidates.add(
            DictationQueueItem(
              id: row.id,
              languageCode: libId.value,
              sourceKind: DictationSourceKind.intensiveCue,
              sentenceText: row.sentenceText.trim(),
              translationText: row.translationText,
              mediaId: row.mediaId,
              clipId: row.clipId,
              audioBlobHash: row.audioBlobHash,
              mistakeCount: row.mistakeCount,
              updatedAtMs: row.updatedAt,
            ),
          );
        }

        final appendErr = await _appendSnapshotCuesForStudyLibrary(
          libraryId: libId,
          cefrLevel: cefrLevel ?? this.cefrLevel,
          excludedMediaIds: excluded,
          sink: candidates,
        );
        if (appendErr != null) {
          return Err<List<DictationQueueItem>, EchoError>(appendErr);
        }
      }

      if (config.enableMistakePool) {
        final mistakeRes = await records.listDictationItems(
          libId,
          sourceKind: 'mistake',
        );
        if (mistakeRes.isErr) {
          return Err<List<DictationQueueItem>, EchoError>(
            mistakeRes.errorOrNull!,
          );
        }
        for (final row in mistakeRes.valueOrNull!) {
          if (row.languageCode != libId.value) continue;
          if (!isIncludedMedia(row.mediaId)) continue;
          if (row.sentenceText.trim().isEmpty) continue;
          candidates.add(
            DictationQueueItem(
              id: row.id,
              languageCode: libId.value,
              sourceKind: DictationSourceKind.mistakePool,
              sentenceText: row.sentenceText.trim(),
              translationText: row.translationText,
              mediaId: row.mediaId,
              clipId: row.clipId,
              audioBlobHash: row.audioBlobHash,
              mistakeCount: row.mistakeCount,
              updatedAtMs: row.updatedAt,
            ),
          );
        }
      }

      return Ok<List<DictationQueueItem>, EchoError>(
        _finalizeBatch(candidates, config.batchSize),
      );
    } catch (e) {
      return Err<List<DictationQueueItem>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '构建听写训练批次失败',
          cause: e,
        ),
      );
    }
  }

  List<DictationQueueItem> _finalizeBatch(
    List<DictationQueueItem> candidates,
    int batchSize,
  ) {
    final bySentence = <String, DictationQueueItem>{};
    for (final item in candidates) {
      final key = item.sentenceText.trim().toLowerCase();
      final existing = bySentence[key];
      if (existing == null) {
        bySentence[key] = item;
      } else {
        final replace = (existing.audioBlobHash == null &&
                item.audioBlobHash != null) ||
            (existing.cardId == null && item.cardId != null) ||
            item.mistakeCount > existing.mistakeCount;
        if (replace) {
          bySentence[key] = item;
        }
      }
    }

    final unique = bySentence.values.toList()
      ..sort((a, b) => b.updatedAtMs.compareTo(a.updatedAtMs));
    return batchSize > 0 ? unique.take(batchSize).toList(growable: false) : unique;
  }

  Future<EchoError?> _appendSnapshotCues({
    required String languageCode,
    required String cefrLevel,
    required Set<String> excludedMediaIds,
    required List<DictationQueueItem> sink,
  }) async {
    final legacyDb = db!;
    final libraryIdRes = StudyLibraryId.parse(languageCode);
    if (libraryIdRes.isErr) {
      return libraryIdRes.errorOrNull!;
    }
    final parsedLibraryId = libraryIdRes.valueOrNull!;

    final activeMedia = await (legacyDb.select(legacyDb.mediaItems)
          ..where((t) => t.isDeleted.equals(false)))
        .get();
    final activeIds = <String>[
      for (final m in activeMedia)
        if (!excludedMediaIds.contains(m.id)) m.id,
    ];
    if (activeIds.isEmpty) return null;

    final bindings = await (legacyDb.select(legacyDb.subtitleBindings)
          ..where((t) => t.mediaId.isIn(activeIds)))
        .get();
    final updatedAtByMedia = <String, int>{};
    for (final b in bindings) {
      final prev = updatedAtByMedia[b.mediaId];
      if (prev == null || b.updatedAt > prev) {
        updatedAtByMedia[b.mediaId] = b.updatedAt;
      }
    }
    if (updatedAtByMedia.isEmpty) return null;

    return _loadSnapshotsIntoSink(
      libraryId: parsedLibraryId,
      cefrLevel: cefrLevel,
      updatedAtByMedia: updatedAtByMedia,
      sink: sink,
    );
  }

  Future<EchoError?> _appendSnapshotCuesForStudyLibrary({
    required StudyLibraryId libraryId,
    required String cefrLevel,
    required Set<String> excludedMediaIds,
    required List<DictationQueueItem> sink,
  }) async {
    final mediaLib = mediaLibrary;
    if (mediaLib == null) return null;

    final entriesRes = await mediaLib.listLibraryEntries(libraryId);
    if (entriesRes.isErr) return entriesRes.errorOrNull!;

    final activeIds = <String>{};
    for (final entry in entriesRes.valueOrNull!) {
      if (entry.isContainer) {
        final containers = containerAndGroup;
        if (containers == null) continue;
        final detailRes = await containers.loadSeriesDetail(libraryId, entry.id);
        if (detailRes.isErr) return detailRes.errorOrNull!;
        for (final ep in detailRes.valueOrNull!.episodes) {
          if (!excludedMediaIds.contains(ep.item.id)) {
            activeIds.add(ep.item.id);
          }
        }
      } else if (!excludedMediaIds.contains(entry.id)) {
        activeIds.add(entry.id);
      }
    }
    if (activeIds.isEmpty) return null;

    final updatedAtByMedia = <String, int>{};
    for (final mediaId in activeIds) {
      final bindingsRes = await mediaLib.listSubtitleBindings(libraryId, mediaId);
      if (bindingsRes.isErr) return bindingsRes.errorOrNull!;
      final bindings = bindingsRes.valueOrNull!;
      if (bindings.isEmpty) continue;
      var maxUpdatedAt = bindings.first.updatedAt;
      for (final b in bindings.skip(1)) {
        if (b.updatedAt > maxUpdatedAt) {
          maxUpdatedAt = b.updatedAt;
        }
      }
      updatedAtByMedia[mediaId] = maxUpdatedAt;
    }
    if (updatedAtByMedia.isEmpty) return null;

    return _loadSnapshotsIntoSink(
      libraryId: libraryId,
      cefrLevel: cefrLevel,
      updatedAtByMedia: updatedAtByMedia,
      sink: sink,
    );
  }

  Future<EchoError?> _loadSnapshotsIntoSink({
    required StudyLibraryId libraryId,
    required String cefrLevel,
    required Map<String, int> updatedAtByMedia,
    required List<DictationQueueItem> sink,
  }) async {
    for (final entry in updatedAtByMedia.entries) {
      final mediaId = entry.key;
      final mediaUpdatedAt = entry.value;
      final snapRes = await _snapshotPort.loadEffectiveSnapshot(
        libraryId,
        mediaId,
        cefrLevel: cefrLevel,
      );
      if (snapRes.isErr) return snapRes.errorOrNull!;
      final snap = snapRes.valueOrNull!;
      if (snap.primaryBindingId == null ||
          snap.primaryLanguageMatchStatus !=
              SubtitleLanguageMatchStatus.matched) {
        continue;
      }
      for (final cue in snap.cues.take(25)) {
        final text = cue.text.trim();
        if (text.isEmpty) continue;
        sink.add(
          DictationQueueItem(
            id: 'lib-$mediaId-${cue.index}',
            languageCode: libraryId.value,
            sourceKind: DictationSourceKind.intensiveCue,
            sentenceText: text,
            translationText: cue.translation.isEmpty ? null : cue.translation,
            mediaId: mediaId,
            updatedAtMs: mediaUpdatedAt,
          ),
        );
      }
    }
    return null;
  }

  /// Logs a dictation sentence outcome into `review_logs` (`source_module = 'dictation'`)
  /// and upserts the mistake pool when [wasCorrect] is `false`.
  Future<Result<void, EchoError>> recordAttempt({
    required DictationQueueItem item,
    required bool wasCorrect,
    int? elapsedMs,
  }) async {
    if (_usesStudyLibraryPorts) {
      return _recordAttemptForStudyLibrary(
        item: item,
        wasCorrect: wasCorrect,
        elapsedMs: elapsedMs,
      );
    }

    try {
      final legacyDb = db!;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final rating = wasCorrect ? ReviewRating.easy : ReviewRating.forgot;
      final resolvedCardId = await _resolveLogCardId(item, now);

      await legacyDb.transaction(() async {
        await legacyDb.into(legacyDb.reviewLogs).insert(
              ReviewLogsCompanion.insert(
                id: UuidV7.generate(),
                cardId: resolvedCardId,
                sourceModule: 'dictation',
                rating: rating.value,
                elapsedMs: Value(elapsedMs),
                reviewedAt: now,
              ),
            );

        if (!wasCorrect) {
          final existingMistake = await (legacyDb.select(legacyDb.dictationItems)
                ..where(
                  (t) =>
                      t.languageCode.equals(item.languageCode) &
                      t.sourceKind.equals('mistake') &
                      t.sentenceText.equals(item.sentenceText),
                ))
              .getSingleOrNull();
          if (existingMistake != null) {
            await (legacyDb.update(legacyDb.dictationItems)
                  ..where((t) => t.id.equals(existingMistake.id)))
                .write(
              DictationItemsCompanion(
                mistakeCount: Value(existingMistake.mistakeCount + 1),
                lastPracticedAt: Value(now),
                updatedAt: Value(now),
              ),
            );
          } else {
            await legacyDb.into(legacyDb.dictationItems).insert(
                  DictationItemsCompanion.insert(
                    id: UuidV7.generate(),
                    languageCode: item.languageCode,
                    sourceKind: 'mistake',
                    mediaId: Value(item.mediaId),
                    clipId: Value(item.clipId),
                    sentenceText: item.sentenceText,
                    translationText: Value(item.translationText),
                    audioBlobHash: Value(item.audioBlobHash),
                    mistakeCount: const Value(1),
                    lastPracticedAt: Value(now),
                    updatedAt: now,
                  ),
                );
          }
        }
      });

      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '记录听写练习失败',
          cause: e,
        ),
      );
    }
  }

  static DictationItemRecord _copyDictationItemForAttempt(
    DictationItemRecord row,
    DictationQueueItem item,
    int nowMs, {
    int? mistakeCount,
  }) {
    return DictationItemRecord(
      id: row.id,
      languageCode: row.languageCode,
      sourceKind: row.sourceKind,
      mediaId: row.mediaId,
      clipId: row.clipId,
      cueIndex: row.cueIndex,
      sentenceText: row.sentenceText,
      translationText: row.translationText ?? item.translationText,
      audioBlobHash: row.audioBlobHash ?? item.audioBlobHash,
      mistakeCount: mistakeCount ?? row.mistakeCount,
      lastPracticedAt: nowMs,
      updatedAt: nowMs,
    );
  }

  Future<Result<void, EchoError>> _recordAttemptForStudyLibrary({
    required DictationQueueItem item,
    required bool wasCorrect,
    int? elapsedMs,
  }) async {
    final libRes = _requireMatchingLibrary(item.languageCode);
    if (libRes.isErr) {
      return Err<void, EchoError>(libRes.errorOrNull!);
    }
    if (elapsedMs != null && elapsedMs < 0) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'elapsedMs must be non-negative',
        ),
      );
    }
    final libId = libRes.valueOrNull!;
    final records = learningRecords!;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final rating = wasCorrect ? ReviewRating.easy : ReviewRating.forgot;

    try {
      String? realCardId;
      if (item.cardId != null && item.cardId!.trim().isNotEmpty) {
        final cardRes = await records.getFlashcard(libId, item.cardId!);
        if (cardRes.isErr) {
          return Err<void, EchoError>(cardRes.errorOrNull!);
        }
        if (cardRes.valueOrNull != null) {
          realCardId = cardRes.valueOrNull!.id;
        }
      }
      if (realCardId == null &&
          item.clipId != null &&
          item.clipId!.trim().isNotEmpty) {
        final byClipRes = await records.listFlashcards(libId);
        if (byClipRes.isErr) {
          return Err<void, EchoError>(byClipRes.errorOrNull!);
        }
        for (final card in byClipRes.valueOrNull!) {
          if (card.clipId == item.clipId) {
            realCardId = card.id;
            break;
          }
        }
      }

      String? mistakeItemId;
      if (!wasCorrect) {
        final existingRes =
            await records.listDictationItems(libId, sourceKind: 'mistake');
        if (existingRes.isErr) {
          return Err<void, EchoError>(existingRes.errorOrNull!);
        }
        DictationItemRecord? existingMistake;
        for (final row in existingRes.valueOrNull!) {
          if (row.languageCode == libId.value &&
              row.sentenceText == item.sentenceText) {
            existingMistake = row;
            break;
          }
        }
        final nextMistake = existingMistake != null
            ? _copyDictationItemForAttempt(
                existingMistake,
                item,
                now,
                mistakeCount: existingMistake.mistakeCount + 1,
              )
            : DictationItemRecord(
                id: UuidV7.generate(),
                languageCode: libId.value,
                sourceKind: 'mistake',
                mediaId: item.mediaId,
                clipId: item.clipId,
                sentenceText: item.sentenceText,
                translationText: item.translationText,
                audioBlobHash: item.audioBlobHash,
                mistakeCount: 1,
                lastPracticedAt: now,
                updatedAt: now,
              );
        final saveMistakeRes =
            await records.saveDictationItem(libId, nextMistake);
        if (saveMistakeRes.isErr) {
          return Err<void, EchoError>(saveMistakeRes.errorOrNull!);
        }
        mistakeItemId = nextMistake.id;
      }

      final Result<ReviewLogRecord, EchoError> logRes;
      if (realCardId != null) {
        logRes = ReviewLogRecord.create(
          id: UuidV7.generate(),
          targetKind: ReviewTargetKind.flashcard,
          cardId: realCardId,
          sourceModule: 'dictation',
          rating: rating.value,
          elapsedMs: elapsedMs,
          reviewedAt: now,
        );
      } else {
        final String targetDictationId;
        if (mistakeItemId != null) {
          targetDictationId = mistakeItemId;
        } else {
          final ensuredRes = await _ensureDictationItemId(
            records: records,
            libraryId: libId,
            item: item,
            nowMs: now,
          );
          if (ensuredRes.isErr) {
            return Err<void, EchoError>(ensuredRes.errorOrNull!);
          }
          targetDictationId = ensuredRes.valueOrNull!;
        }
        logRes = ReviewLogRecord.create(
          id: UuidV7.generate(),
          targetKind: ReviewTargetKind.dictation,
          dictationItemId: targetDictationId,
          sourceModule: 'dictation',
          rating: rating.value,
          elapsedMs: elapsedMs,
          reviewedAt: now,
        );
      }
      if (logRes.isErr) {
        return Err<void, EchoError>(logRes.errorOrNull!);
      }
      return await records.appendReviewLog(libId, logRes.valueOrNull!);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '记录听写练习失败',
          cause: e,
        ),
      );
    }
  }

  Future<Result<String, EchoError>> _ensureDictationItemId({
    required LearningRecordPort records,
    required StudyLibraryId libraryId,
    required DictationQueueItem item,
    required int nowMs,
  }) async {
    final existingByIdRes = await records.getDictationItem(libraryId, item.id);
    if (existingByIdRes.isErr) {
      return Err<String, EchoError>(existingByIdRes.errorOrNull!);
    }
    final existingById = existingByIdRes.valueOrNull;
    if (existingById != null) {
      final updated = _copyDictationItemForAttempt(existingById, item, nowMs);
      final saveRes = await records.saveDictationItem(libraryId, updated);
      if (saveRes.isErr) return Err<String, EchoError>(saveRes.errorOrNull!);
      return Ok<String, EchoError>(updated.id);
    }

    final intensiveRes = await records.listDictationItems(
      libraryId,
      sourceKind: 'intensive',
    );
    if (intensiveRes.isErr) {
      return Err<String, EchoError>(intensiveRes.errorOrNull!);
    }
    for (final row in intensiveRes.valueOrNull!) {
      if (row.languageCode == libraryId.value &&
          row.mediaId == item.mediaId &&
          row.sentenceText == item.sentenceText) {
        final updated = _copyDictationItemForAttempt(row, item, nowMs);
        final saveRes = await records.saveDictationItem(libraryId, updated);
        if (saveRes.isErr) return Err<String, EchoError>(saveRes.errorOrNull!);
        return Ok<String, EchoError>(updated.id);
      }
    }

    final created = DictationItemRecord(
      id: UuidV7.generate(),
      languageCode: libraryId.value,
      sourceKind: 'intensive',
      mediaId: item.mediaId,
      clipId: item.clipId,
      sentenceText: item.sentenceText,
      translationText: item.translationText,
      audioBlobHash: item.audioBlobHash,
      mistakeCount: 0,
      lastPracticedAt: nowMs,
      updatedAt: nowMs,
    );
    final saveRes = await records.saveDictationItem(libraryId, created);
    if (saveRes.isErr) return Err<String, EchoError>(saveRes.errorOrNull!);
    return Ok<String, EchoError>(created.id);
  }

  /// Transitional legacy `EchoDatabase` anchor resolver retained strictly for
  /// single-DB mode where `review_logs.card_id` is NOT NULL FK to `flashcards`.
  Future<String> _resolveLogCardId(DictationQueueItem item, int nowMs) async {
    final legacyDb = db!;
    if (item.cardId != null) {
      final card = await (legacyDb.select(legacyDb.flashcards)
            ..where((t) => t.id.equals(item.cardId!)))
          .getSingleOrNull();
      if (card != null) return card.id;
    }

    if (item.clipId != null) {
      final byClip = await (legacyDb.select(legacyDb.flashcards)
            ..where((t) => t.clipId.equals(item.clipId!)))
          .get();
      if (byClip.isNotEmpty) return byClip.first.id;
    }

    final anchorId = 'dictation-anchor-${item.languageCode}';
    final existingAnchor = await (legacyDb.select(legacyDb.flashcards)
          ..where((t) => t.id.equals(anchorId)))
        .getSingleOrNull();
    if (existingAnchor != null) return existingAnchor.id;

    await legacyDb.into(legacyDb.flashcards).insert(
          FlashcardsCompanion.insert(
            id: anchorId,
            languageCode: item.languageCode,
            cardType: 'subtitle',
            frontText: '[Dictation Anchor]',
            status: const Value('system_dictation'),
            dueAt: nowMs,
            updatedAt: nowMs,
          ),
        );
    return anchorId;
  }

  /// Adds missed words from dictation summary into `flashcards` (`word`).
  Future<Result<int, EchoError>> saveMissedWordsToFlashcards({
    required String languageCode,
    required List<String> words,
    String? contextSentence,
  }) async {
    if (_usesStudyLibraryPorts) {
      return _saveMissedWordsForStudyLibrary(
        languageCode: languageCode,
        words: words,
        contextSentence: contextSentence,
      );
    }

    try {
      final legacyDb = db!;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      var insertedCount = 0;

      for (final raw in words) {
        final clean = raw.trim().toLowerCase();
        if (clean.isEmpty) continue;

        final entry = dictionary?.findExact(clean);
        final lemma = entry?.lemma ?? clean;

        final existing = await (legacyDb.select(legacyDb.flashcards)
              ..where(
                (t) =>
                    t.languageCode.equals(languageCode) &
                    t.cardType.equals('word') &
                    t.frontText.equals(lemma) &
                    t.status.equals('active'),
              ))
            .getSingleOrNull();
        if (existing != null) continue;

        await legacyDb.into(legacyDb.flashcards).insert(
              FlashcardsCompanion.insert(
                id: UuidV7.generate(),
                languageCode: languageCode,
                cardType: 'word',
                frontText: lemma,
                backMeaning: Value(
                  entry != null
                      ? '${entry.pos} ${entry.meaningZh}'
                      : '听写错词收集',
                ),
                contextSentence: Value(contextSentence),
                cefrLevel: Value(entry?.cefr.label),
                dueAt: now,
                updatedAt: now,
              ),
            );
        insertedCount++;
      }

      return Ok<int, EchoError>(insertedCount);
    } catch (e) {
      return Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存错词到闪卡失败',
          cause: e,
        ),
      );
    }
  }

  Future<Result<int, EchoError>> _saveMissedWordsForStudyLibrary({
    required String languageCode,
    required List<String> words,
    String? contextSentence,
  }) async {
    final libRes = _requireMatchingLibrary(languageCode);
    if (libRes.isErr) {
      return Err<int, EchoError>(libRes.errorOrNull!);
    }
    final libId = libRes.valueOrNull!;
    final records = learningRecords!;

    try {
      final existingRes = await records.listFlashcards(
        libId,
        status: 'active',
        cardType: 'word',
      );
      if (existingRes.isErr) {
        return Err<int, EchoError>(existingRes.errorOrNull!);
      }
      final existingTerms = <String>{
        for (final card in existingRes.valueOrNull!)
          if (card.languageCode == libId.value) card.frontText,
      };
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      var insertedCount = 0;

      for (final raw in words) {
        final clean = raw.trim().toLowerCase();
        if (clean.isEmpty) continue;

        final entry = dictionary?.findExact(clean);
        final lemma = entry?.lemma ?? clean;
        if (!existingTerms.add(lemma)) continue;

        final saveRes = await records.saveFlashcard(
          libId,
          FlashcardRecord(
            id: UuidV7.generate(),
            languageCode: libId.value,
            cardType: 'word',
            frontText: lemma,
            backMeaning: entry != null
                ? '${entry.pos} ${entry.meaningZh}'
                : '听写错词收集',
            contextSentence: contextSentence,
            cefrLevel: entry?.cefr.label,
            dueAt: now,
            updatedAt: now,
          ),
        );
        if (saveRes.isErr) {
          return Err<int, EchoError>(saveRes.errorOrNull!);
        }
        insertedCount++;
      }

      return Ok<int, EchoError>(insertedCount);
    } catch (e) {
      return Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存错词到闪卡失败',
          cause: e,
        ),
      );
    }
  }
}
