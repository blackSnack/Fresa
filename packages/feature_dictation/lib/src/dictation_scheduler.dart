import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_subtitle/engine_subtitle.dart';

import 'dictation_models.dart';

/// Queries the 3 isolated dictation sources, enforces [DictationDeckConfig],
/// records `review_logs` (`source_module = 'dictation'`), updates the mistake
/// pool, and collects missed words into Flashcards.
final class DictationScheduler {
  DictationScheduler({
    required this.db,
    this.dictionary,
    this.eventBus,
    SubtitleSnapshotPort? snapshotPort,
    this.cefrLevel = 'B1',
  }) : _snapshotPort = snapshotPort ?? SubtitleRepository(db: db);

  static String configKeyForLanguage(String languageCode) =>
      'dictation.config.$languageCode';

  final EchoDatabase db;
  final CoreEnDictionary? dictionary;
  final DomainEventBus? eventBus;
  final SubtitleSnapshotPort _snapshotPort;
  final String cefrLevel;

  /// Loads persisted [DictationDeckConfig] for [languageCode].
  Future<Result<DictationDeckConfig, EchoError>> loadConfig(
    String languageCode,
  ) async {
    try {
      final raw = await db.getSetting(configKeyForLanguage(languageCode));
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
      await db.setSetting(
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
    try {
      final cfgRes = await loadConfig(languageCode);
      final config = cfgRes.valueOrNull ?? const DictationDeckConfig();
      final excluded = config.excludedMediaIds.toSet();

      final candidates = <DictationQueueItem>[];

      bool isIncludedMedia(String? mediaId) {
        if (mediaId == null) return true; // Detached ~80KB clips stay playable!
        return !excluded.contains(mediaId);
      }

      // Source 1: Clips & Favorite subtitle/clip cards
      if (config.enableClipsAndFavorites) {
        final cards = await (db.select(db.flashcards)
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
        final intensiveRows = await (db.select(db.dictationItems)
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
        final mistakeRows = await (db.select(db.dictationItems)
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

      // Deduplicate by normalized sentence while preserving richest metadata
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
      final limited = config.batchSize > 0
          ? unique.take(config.batchSize).toList(growable: false)
          : unique;

      return Ok<List<DictationQueueItem>, EchoError>(limited);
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

  Future<EchoError?> _appendSnapshotCues({
    required String languageCode,
    required String cefrLevel,
    required Set<String> excludedMediaIds,
    required List<DictationQueueItem> sink,
  }) async {
    final libraryIdRes = StudyLibraryId.parse(languageCode);
    if (libraryIdRes.isErr) {
      return libraryIdRes.errorOrNull!;
    }
    final libraryId = libraryIdRes.valueOrNull!;

    final activeMedia = await (db.select(db.mediaItems)
          ..where((t) => t.isDeleted.equals(false)))
        .get();
    final activeIds = <String>[
      for (final m in activeMedia)
        if (!excludedMediaIds.contains(m.id)) m.id,
    ];
    if (activeIds.isEmpty) return null;

    final bindings = await (db.select(db.subtitleBindings)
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
            languageCode: languageCode,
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
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final resolvedCardId = await _resolveLogCardId(item, now);

      await db.transaction(() async {
        await db.into(db.reviewLogs).insert(
              ReviewLogsCompanion.insert(
                id: UuidV7.generate(),
                cardId: resolvedCardId,
                sourceModule: 'dictation',
                rating: wasCorrect ? 3 : 1,
                elapsedMs: Value(elapsedMs),
                reviewedAt: now,
              ),
            );

        if (!wasCorrect) {
          final existingMistake = await (db.select(db.dictationItems)
                ..where(
                  (t) =>
                      t.languageCode.equals(item.languageCode) &
                      t.sourceKind.equals('mistake') &
                      t.sentenceText.equals(item.sentenceText),
                ))
              .getSingleOrNull();
          if (existingMistake != null) {
            await (db.update(db.dictationItems)
                  ..where((t) => t.id.equals(existingMistake.id)))
                .write(
              DictationItemsCompanion(
                mistakeCount: Value(existingMistake.mistakeCount + 1),
                lastPracticedAt: Value(now),
                updatedAt: Value(now),
              ),
            );
          } else {
            await db.into(db.dictationItems).insert(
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

  Future<String> _resolveLogCardId(DictationQueueItem item, int nowMs) async {
    if (item.cardId != null) {
      final card = await (db.select(db.flashcards)
            ..where((t) => t.id.equals(item.cardId!)))
          .getSingleOrNull();
      if (card != null) return card.id;
    }

    if (item.clipId != null) {
      final byClip = await (db.select(db.flashcards)
            ..where((t) => t.clipId.equals(item.clipId!)))
          .get();
      if (byClip.isNotEmpty) return byClip.first.id;
    }

    final anchorId = 'dictation-anchor-${item.languageCode}';
    final existingAnchor = await (db.select(db.flashcards)
          ..where((t) => t.id.equals(anchorId)))
        .getSingleOrNull();
    if (existingAnchor != null) return existingAnchor.id;

    await db.into(db.flashcards).insert(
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
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      var insertedCount = 0;

      for (final raw in words) {
        final clean = raw.trim().toLowerCase();
        if (clean.isEmpty) continue;

        final entry = dictionary?.findExact(clean);
        final lemma = entry?.lemma ?? clean;

        final existing = await (db.select(db.flashcards)
              ..where(
                (t) =>
                    t.languageCode.equals(languageCode) &
                    t.cardType.equals('word') &
                    t.frontText.equals(lemma) &
                    t.status.equals('active'),
              ))
            .getSingleOrNull();
        if (existing != null) continue;

        await db.into(db.flashcards).insert(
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
}
