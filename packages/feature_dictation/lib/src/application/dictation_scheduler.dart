import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'dictation_models.dart';

/// Queries the 3 isolated dictation sources, enforces [DictationDeckConfig],
/// records `review_logs` (`source_module = 'dictation'`,
/// `target_kind = 'dictation'` or real `'flashcard'`), updates the mistake
/// pool, and collects missed words into Flashcards via [LearningRecordPort].
///
/// Never touches legacy `EchoDatabase` or creates fake
/// `dictation-anchor-<lang>` flashcard rows (ADR-0007, #124 §5, #155).
final class DictationScheduler {
  /// Creates a pure-port scheduler targeting a specific per-language Study
  /// Library.
  DictationScheduler.forStudyLibrary({
    required this.libraryId,
    required this.learningRecords,
    this.mediaLibrary,
    this.containerAndGroup,
    this.libraryLifecycle,
    this.dictionaryPort,
    this.glossLanguage,
    this.eventBus,
    required SubtitleSnapshotPort snapshotPort,
    this.cefrLevel = 'B1',
  }) : _snapshotPort = snapshotPort;

  static const String _defaultMissedBackMeaning = '听写错词收集';

  static String configKeyForLanguage(String languageCode) =>
      'dictation.config.$languageCode';

  final StudyLibraryId libraryId;
  final LearningRecordPort learningRecords;
  final MediaLibraryPort? mediaLibrary;
  final ContainerAndGroupPort? containerAndGroup;
  final StudyLibraryLifecyclePort? libraryLifecycle;
  final DictionaryPort? dictionaryPort;
  final LanguageTag? glossLanguage;
  final DomainEventBus? eventBus;
  final SubtitleSnapshotPort _snapshotPort;
  final String cefrLevel;

  Result<StudyLibraryId, EchoError> _requireMatchingLibrary(
    String languageCode,
  ) {
    final parsed = StudyLibraryId.parse(languageCode);
    if (parsed.isErr) return parsed;
    final requested = parsed.valueOrNull!;
    if (requested != libraryId) {
      return Err<StudyLibraryId, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message:
              '听写操作语言 "${requested.value}" 与绑定学习语库 "${libraryId.value}" 不一致',
        ),
      );
    }
    return Ok<StudyLibraryId, EchoError>(libraryId);
  }

  /// Loads persisted [DictationDeckConfig] for [languageCode].
  Future<Result<DictationDeckConfig, EchoError>> loadConfig(
    String languageCode,
  ) async {
    try {
      final libRes = _requireMatchingLibrary(languageCode);
      if (libRes.isErr) {
        return Err<DictationDeckConfig, EchoError>(libRes.errorOrNull!);
      }
      final lifecycle = libraryLifecycle;
      if (lifecycle == null) {
        return const Ok<DictationDeckConfig, EchoError>(DictationDeckConfig());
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

  /// Persists [config] under `dictation.config.<lang>` via
  /// [StudyLibraryLifecyclePort].
  Future<Result<void, EchoError>> saveConfig(
    String languageCode,
    DictationDeckConfig config,
  ) async {
    try {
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
    final libRes = _requireMatchingLibrary(languageCode);
    if (libRes.isErr) {
      return Err<List<DictationQueueItem>, EchoError>(libRes.errorOrNull!);
    }
    final libId = libRes.valueOrNull!;

    try {
      final cfgRes = await loadConfig(libId.value);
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
        final cardsRes =
            await learningRecords.listFlashcards(libId, status: 'active');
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
          // Auto-generated `clip` cards store clip title in `frontText` and
          // real transcript in `contextSentence`; never masquerade a clip title
          // as a dictation sentence when `contextSentence` is empty (#356).
          final context = card.contextSentence?.trim() ?? '';
          final sentence = card.cardType == 'clip'
              ? context
              : (context.isNotEmpty ? context : card.frontText.trim());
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

      // Source 2: Intensive listening sentences + bound library primary cues
      if (config.enableIntensiveCues) {
        final intensiveRes = await learningRecords.listDictationItems(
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

      // Source 3: Mistake pool
      if (config.enableMistakePool) {
        final mistakeRes = await learningRecords.listDictationItems(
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

      final eligible = await _filterOutTitleOnlyClipFallbacks(libId, candidates);
      return Ok<List<DictationQueueItem>, EchoError>(
        _finalizeBatch(eligible, config.batchSize),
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

  /// Strictly returns `true` ONLY when [transcriptJson] is valid JSON
  /// representing an object with explicitly empty `text` and no non-empty
  /// `segments` (never treating malformed/corrupt/missing JSON as empty).
  static bool _isStrictlyEmptyClipTranscriptJson(String? transcriptJson) {
    if (transcriptJson == null || transcriptJson.trim().isEmpty) return false;
    try {
      final decoded = jsonDecode(transcriptJson);
      if (decoded is! Map) return false;
      final rawText = decoded['text'];
      if (rawText != null) {
        if (rawText is! String || rawText.trim().isNotEmpty) return false;
      } else {
        return false;
      }
      final rawSegments = decoded['segments'];
      if (rawSegments != null) {
        if (rawSegments is! List) return false;
        if (rawSegments.isNotEmpty) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Excludes auto-scheduled `intensiveCue` items matching a clip whose
  /// `transcriptJson` strictly parses as empty `text` with no `segments` AND
  /// whose `sentenceText == clip.title` (legacy no-subtitle title fallback).
  ///
  /// Uses a single batched [LearningRecordPort.listClips] query ONLY when at
  /// least one `intensiveCue` candidate carries a `clipId` (no N+1, no cap).
  /// Fails open on lookup error/exception and never alters stored rows or
  /// touches `clipOrFavorite`, `mistakePool`, corrupt JSON, or `#132` partial
  /// clips.
  Future<List<DictationQueueItem>> _filterOutTitleOnlyClipFallbacks(
    StudyLibraryId libId,
    List<DictationQueueItem> candidates,
  ) async {
    final hasIntensiveClipCandidate = candidates.any(
      (item) =>
          item.sourceKind == DictationSourceKind.intensiveCue &&
          item.clipId != null &&
          item.clipId!.isNotEmpty,
    );
    if (!hasIntensiveClipCandidate) return candidates;

    Map<String, ClipRecord> clipsById;
    try {
      final res = await learningRecords.listClips(libId);
      if (res.isErr) return candidates;
      clipsById = <String, ClipRecord>{
        for (final clip in res.valueOrNull!) clip.id: clip,
      };
    } catch (_) {
      // Legacy or test fakes without listClips must never drop items.
      return candidates;
    }

    final out = <DictationQueueItem>[];
    for (final item in candidates) {
      if (item.sourceKind != DictationSourceKind.intensiveCue) {
        out.add(item);
        continue;
      }
      final clipId = item.clipId;
      final clip = (clipId == null || clipId.isEmpty) ? null : clipsById[clipId];
      if (clip == null) {
        out.add(item);
        continue;
      }
      if (_isStrictlyEmptyClipTranscriptJson(clip.transcriptJson) &&
          clip.title.trim().isNotEmpty &&
          item.sentenceText.trim() == clip.title.trim()) {
        // Note: empty transcriptJson + matching title is a conservative legacy
        // fallback match; stored clip/flashcard/dictation rows remain intact.
        continue;
      }
      out.add(item);
    }
    return out;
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
    return batchSize > 0
        ? unique.take(batchSize).toList(growable: false)
        : unique;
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

  /// Logs a dictation sentence outcome into `review_logs`
  /// (`source_module = 'dictation'`) and upserts the mistake pool when
  /// [wasCorrect] is `false`.
  ///
  /// Persists the dictation item update (or mistake row) and `review_logs` row
  /// atomically via [LearningRecordPort.saveDictationAttemptAtomically]. When
  /// [attemptId] is supplied, it is used as the stable `reviewLog.id` so
  /// retries of the same attempt are strictly idempotent.
  Future<Result<void, EchoError>> recordAttempt({
    required DictationQueueItem item,
    required bool wasCorrect,
    int? elapsedMs,
    String? attemptId,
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
    if (attemptId != null && attemptId.trim().isEmpty) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'attemptId must not be empty',
        ),
      );
    }
    final resolvedAttemptId =
        attemptId != null ? attemptId.trim() : UuidV7.generate();
    final libId = libRes.valueOrNull!;
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final rating = wasCorrect ? ReviewRating.easy : ReviewRating.forgot;

    try {
      String? realCardId;
      if (item.cardId != null && item.cardId!.trim().isNotEmpty) {
        final cardRes = await learningRecords.getFlashcard(libId, item.cardId!);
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
        final byClipRes = await learningRecords.listFlashcards(libId);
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

      DictationItemRecord? pendingDictationItem;
      if (!wasCorrect) {
        final existingRes = await learningRecords.listDictationItems(
          libId,
          sourceKind: 'mistake',
        );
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
        pendingDictationItem = existingMistake != null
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
      }

      final Result<ReviewLogRecord, EchoError> logRes;
      if (realCardId != null) {
        logRes = ReviewLogRecord.create(
          id: resolvedAttemptId,
          targetKind: ReviewTargetKind.flashcard,
          cardId: realCardId,
          sourceModule: 'dictation',
          rating: rating.value,
          elapsedMs: elapsedMs,
          reviewedAt: now,
        );
      } else {
        if (pendingDictationItem == null) {
          final preparedRes = await _prepareDictationItemForAttempt(
            libraryId: libId,
            item: item,
            nowMs: now,
          );
          if (preparedRes.isErr) {
            return Err<void, EchoError>(preparedRes.errorOrNull!);
          }
          pendingDictationItem = preparedRes.valueOrNull!;
        }
        logRes = ReviewLogRecord.create(
          id: resolvedAttemptId,
          targetKind: ReviewTargetKind.dictation,
          dictationItemId: pendingDictationItem.id,
          sourceModule: 'dictation',
          rating: rating.value,
          elapsedMs: elapsedMs,
          reviewedAt: now,
        );
      }
      if (logRes.isErr) {
        return Err<void, EchoError>(logRes.errorOrNull!);
      }
      return await learningRecords.saveDictationAttemptAtomically(
        libId,
        dictationItem: pendingDictationItem,
        reviewLog: logRes.valueOrNull!,
      );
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

  Future<Result<DictationItemRecord, EchoError>> _prepareDictationItemForAttempt({
    required StudyLibraryId libraryId,
    required DictationQueueItem item,
    required int nowMs,
  }) async {
    final existingByIdRes =
        await learningRecords.getDictationItem(libraryId, item.id);
    if (existingByIdRes.isErr) {
      return Err<DictationItemRecord, EchoError>(existingByIdRes.errorOrNull!);
    }
    final existingById = existingByIdRes.valueOrNull;
    if (existingById != null) {
      return Ok<DictationItemRecord, EchoError>(
        _copyDictationItemForAttempt(existingById, item, nowMs),
      );
    }

    final intensiveRes = await learningRecords.listDictationItems(
      libraryId,
      sourceKind: 'intensive',
    );
    if (intensiveRes.isErr) {
      return Err<DictationItemRecord, EchoError>(intensiveRes.errorOrNull!);
    }
    for (final row in intensiveRes.valueOrNull!) {
      if (row.languageCode == libraryId.value &&
          row.mediaId == item.mediaId &&
          row.sentenceText == item.sentenceText) {
        return Ok<DictationItemRecord, EchoError>(
          _copyDictationItemForAttempt(row, item, nowMs),
        );
      }
    }

    return Ok<DictationItemRecord, EchoError>(
      DictationItemRecord(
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
      ),
    );
  }

  /// Adds missed words from dictation summary into `flashcards` (`word`)
  /// via [LearningRecordPort].
  Future<Result<int, EchoError>> saveMissedWordsToFlashcards({
    required String languageCode,
    required List<String> words,
    String? contextSentence,
  }) async {
    final libRes = _requireMatchingLibrary(languageCode);
    if (libRes.isErr) {
      return Err<int, EchoError>(libRes.errorOrNull!);
    }
    final libId = libRes.valueOrNull!;

    final port = dictionaryPort;
    if (port == null) {
      return Err<int, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${libId.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }

    try {
      final effectiveGlossLanguage = glossLanguage ?? LanguageTag.undetermined;
      final resolvedEntries =
          <({String lemma, String backMeaning, String? cefrLevel})>[];

      for (final raw in words) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) continue;

        final lookupRes = await port.lookupWord(
          studyLanguage: libId,
          surfaceWord: trimmed,
          glossLanguage: effectiveGlossLanguage,
        );
        if (lookupRes.isErr) {
          return Err<int, EchoError>(lookupRes.errorOrNull!);
        }

        final detail = lookupRes.valueOrNull;
        if (detail != null) {
          final pos = detail.pos.trim();
          final meaning =
              detail.meanings.isNotEmpty ? detail.meanings.first.trim() : '';
          final backMeaning = meaning.isNotEmpty
              ? (pos.isEmpty ? meaning : '$pos $meaning')
              : (pos.isNotEmpty ? pos : _defaultMissedBackMeaning);
          resolvedEntries.add((
            lemma: detail.lemma,
            backMeaning: backMeaning,
            cefrLevel: detail.cefrLevel?.label,
          ));
        } else {
          final normRes = port.normalizeLemma(
            studyLanguage: libId,
            surfaceWord: trimmed,
          );
          if (normRes.isErr) {
            return Err<int, EchoError>(normRes.errorOrNull!);
          }
          final normalized = normRes.valueOrNull!.trim();
          if (normalized.isEmpty) continue;
          resolvedEntries.add((
            lemma: normalized,
            backMeaning: _defaultMissedBackMeaning,
            cefrLevel: null,
          ));
        }
      }

      if (resolvedEntries.isEmpty) {
        return const Ok<int, EchoError>(0);
      }

      final existingRes = await learningRecords.listFlashcards(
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

      for (final item in resolvedEntries) {
        if (!existingTerms.add(item.lemma)) continue;

        final saveRes = await learningRecords.saveFlashcard(
          libId,
          FlashcardRecord(
            id: UuidV7.generate(),
            languageCode: libId.value,
            cardType: 'word',
            frontText: item.lemma,
            backMeaning: item.backMeaning,
            contextSentence: contextSentence,
            cefrLevel: item.cefrLevel,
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
