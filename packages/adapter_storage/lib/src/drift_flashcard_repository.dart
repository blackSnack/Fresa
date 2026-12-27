import 'dart:convert';
import 'dart:math' as math;

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart';

import 'echo_database_write_ops.dart';

/// Drift-backed implementation of [FlashcardRepository] confined to
/// `adapter_storage` (ADR-0007).
final class DriftFlashcardRepository implements FlashcardRepository {
  DriftFlashcardRepository({
    required this.db,
    this.casStore,
    this.eventBus,
    ReviewSchedulerPort? scheduler,
  }) : _scheduler = scheduler ?? const FsrsReviewScheduler();

  final EchoDatabase db;
  final CasAssetStorePort? casStore;
  final DomainEventBus? eventBus;
  final ReviewSchedulerPort _scheduler;

  static FlashcardRecord _toRecord(Flashcard row) => FlashcardRecord(
        id: row.id,
        languageCode: row.languageCode,
        cardType: row.cardType,
        frontText: row.frontText,
        backMeaning: row.backMeaning,
        contextSentence: row.contextSentence,
        contextTrans: row.contextTrans,
        mediaId: row.mediaId,
        clipId: row.clipId,
        timestampMs: row.timestampMs,
        audioBlobHash: row.audioBlobHash,
        thumbBlobHash: row.thumbBlobHash,
        cefrLevel: row.cefrLevel,
        status: row.status,
        fsrsStability: row.fsrsStability,
        fsrsDifficulty: row.fsrsDifficulty,
        dueAt: row.dueAt,
        reps: row.reps,
        lapses: row.lapses,
        updatedAt: row.updatedAt,
      );

  static ReviewCardState _stateFromCard(Flashcard card) {
    return ReviewCardState(
      stability: card.fsrsStability,
      difficulty: card.fsrsDifficulty,
      reps: card.reps,
      lapses: card.lapses,
      dueAtMs: card.dueAt,
    );
  }

  @override
  Future<Result<List<FlashcardViewItem>, EchoError>> loadCards({
    required String languageCode,
    FlashcardStatusFilter statusFilter = FlashcardStatusFilter.dueToday,
    FlashcardCategory? category,
    int? nowMs,
  }) async {
    try {
      final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      final nowUtc = DateTime.fromMillisecondsSinceEpoch(now, isUtc: true);
      final endOfUtcDay =
          DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day, 23, 59, 59, 999)
              .millisecondsSinceEpoch;
      final dueHorizonMs = math.max(
        endOfUtcDay,
        now + const Duration(hours: 4).inMilliseconds,
      );

      final rows = await (db.select(db.flashcards)
            ..where((t) {
              var predicate = t.languageCode.equals(languageCode);
              switch (statusFilter) {
                case FlashcardStatusFilter.dueToday:
                  predicate = predicate &
                      t.status.equals('active') &
                      t.dueAt.isSmallerOrEqualValue(dueHorizonMs);
                case FlashcardStatusFilter.all:
                  predicate = predicate & t.status.equals('active');
                case FlashcardStatusFilter.archived:
                  predicate = predicate & t.status.equals('archived');
              }

              if (category != null) {
                switch (category) {
                  case FlashcardCategory.word:
                    predicate = predicate & t.cardType.equals('word');
                  case FlashcardCategory.subtitle:
                    predicate = predicate &
                        (t.cardType.equals('subtitle') |
                            t.cardType.equals('phrase'));
                  case FlashcardCategory.clip:
                    predicate = predicate & t.cardType.equals('clip');
                }
              }
              return predicate;
            })
            ..orderBy([
              (t) => OrderingTerm(expression: t.dueAt),
              (t) => OrderingTerm.desc(t.updatedAt),
            ]))
          .get();

      if (rows.isEmpty) {
        return const Ok<List<FlashcardViewItem>, EchoError>(
          <FlashcardViewItem>[],
        );
      }

      final mediaIds = rows
          .map((c) => c.mediaId)
          .whereType<String>()
          .toSet()
          .toList(growable: false);
      final clipIds = rows
          .map((c) => c.clipId)
          .whereType<String>()
          .toSet()
          .toList(growable: false);

      final mediaMap = <String, MediaItem>{};
      if (mediaIds.isNotEmpty) {
        final mediaRows = await (db.select(db.mediaItems)
              ..where((t) => t.id.isIn(mediaIds)))
            .get();
        for (final m in mediaRows) {
          mediaMap[m.id] = m;
        }
      }

      final clipMap = <String, Clip>{};
      if (clipIds.isNotEmpty) {
        final clipRows =
            await (db.select(db.clips)..where((t) => t.id.isIn(clipIds))).get();
        for (final c in clipRows) {
          clipMap[c.id] = c;
        }
      }

      final items = rows.map((row) {
        final media = row.mediaId != null ? mediaMap[row.mediaId!] : null;
        final clip = row.clipId != null ? clipMap[row.clipId!] : null;
        final detached = row.mediaId == null ||
            (media == null || media.isDeleted) ||
            (clip != null && clip.isSourceDetached);
        final cardRecord = _toRecord(row);
        final clipSegments = row.cardType == 'clip'
            ? ClipTranscriptCodec.decodeSegments(
                clip?.transcriptJson,
                fallbackText: cardRecord.contextSentence,
                fallbackTranslation: cardRecord.contextTrans,
                fallbackStartMs: clip?.startMs ?? 0,
                fallbackEndMs: clip?.endMs ?? 0,
              )
            : const <ClipTranscriptSegment>[];
        return FlashcardViewItem(
          card: cardRecord,
          isSourceDetached: detached,
          scheduleDisplay: _scheduler.describeState(_stateFromCard(row)),
          sourceTitle: (media != null && !media.isDeleted) ? media.title : null,
          clipStartMs: clip?.startMs,
          clipEndMs: clip?.endMs,
          clipSegments: clipSegments,
        );
      }).toList(growable: false);

      return Ok<List<FlashcardViewItem>, EchoError>(items);
    } catch (e) {
      return Err<List<FlashcardViewItem>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '加载闪卡队列失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<FlashcardRecord, EchoError>> reviewCard({
    required String cardId,
    required ReviewRating rating,
    int? elapsedMs,
    int? nowMs,
  }) async {
    try {
      final card = await (db.select(db.flashcards)
            ..where((t) => t.id.equals(cardId)))
          .getSingleOrNull();
      if (card == null) {
        return const Err<FlashcardRecord, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '闪卡不存在',
          ),
        );
      }

      final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      final scheduleRes = _scheduler.schedule(
        ReviewScheduleRequest(
          currentState: _stateFromCard(card),
          rating: rating,
          nowMs: now,
        ),
      );
      if (scheduleRes.isErr) {
        return Err<FlashcardRecord, EchoError>(scheduleRes.errorOrNull!);
      }
      final next = scheduleRes.valueOrNull!.nextState;

      await db.transaction(() async {
        await (db.update(db.flashcards)..where((t) => t.id.equals(cardId)))
            .write(
          FlashcardsCompanion(
            fsrsStability: Value(next.stability),
            fsrsDifficulty: Value(next.difficulty),
            reps: Value(next.reps),
            lapses: Value(next.lapses),
            dueAt: Value(next.dueAtMs),
            updatedAt: Value(now),
          ),
        );

        await db.into(db.reviewLogs).insert(
              ReviewLogsCompanion.insert(
                id: UuidV7.generate(),
                cardId: cardId,
                sourceModule: 'flashcard',
                rating: rating.value,
                elapsedMs: Value(elapsedMs),
                reviewedAt: now,
              ),
            );

        if (rating == ReviewRating.forgot) {
          final sentence = card.contextSentence?.trim().isNotEmpty == true
              ? card.contextSentence!.trim()
              : card.frontText.trim();
          if (sentence.isNotEmpty) {
            await _upsertMistakeDictationItem(
              card: card,
              sentence: sentence,
              nowMs: now,
            );
          }
        }
      });

      final updated = await (db.select(db.flashcards)
            ..where((t) => t.id.equals(cardId)))
          .getSingle();

      eventBus?.emit(
        FlashcardReviewedEvent(
          cardId: cardId,
          languageCode: updated.languageCode,
          rating: rating.value,
        ),
      );
      return Ok<FlashcardRecord, EchoError>(_toRecord(updated));
    } catch (e) {
      return Err<FlashcardRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '记录复习结果失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<FlashcardRecord, EchoError>> postponeCard({
    required String cardId,
    required int dueAtMs,
    int? nowMs,
  }) async {
    try {
      final card = await (db.select(db.flashcards)
            ..where((t) => t.id.equals(cardId)))
          .getSingleOrNull();
      if (card == null) {
        return const Err<FlashcardRecord, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '闪卡不存在',
          ),
        );
      }

      final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      if (dueAtMs <= now) {
        return const Err<FlashcardRecord, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '闪卡延期时间必须在未来',
          ),
        );
      }

      await (db.update(db.flashcards)..where((t) => t.id.equals(cardId))).write(
        FlashcardsCompanion(
          dueAt: Value(dueAtMs),
          updatedAt: Value(now),
        ),
      );

      final updated = await (db.select(db.flashcards)
            ..where((t) => t.id.equals(cardId)))
          .getSingle();
      return Ok<FlashcardRecord, EchoError>(_toRecord(updated));
    } catch (e) {
      return Err<FlashcardRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '延期闪卡失败',
          cause: e,
        ),
      );
    }
  }

  Future<void> _upsertMistakeDictationItem({
    required Flashcard card,
    required String sentence,
    required int nowMs,
  }) async {
    final existing = await (db.select(db.dictationItems)
          ..where(
            (t) =>
                t.languageCode.equals(card.languageCode) &
                t.sourceKind.equals('mistake') &
                t.sentenceText.equals(sentence),
          ))
        .getSingleOrNull();

    if (existing != null) {
      await (db.update(db.dictationItems)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        DictationItemsCompanion(
          mistakeCount: Value(existing.mistakeCount + 1),
          audioBlobHash: Value(existing.audioBlobHash ?? card.audioBlobHash),
          updatedAt: Value(nowMs),
        ),
      );
      return;
    }

    await db.into(db.dictationItems).insert(
          DictationItemsCompanion.insert(
            id: UuidV7.generate(),
            languageCode: card.languageCode,
            sourceKind: 'mistake',
            mediaId: Value(card.mediaId),
            clipId: Value(card.clipId),
            sentenceText: sentence,
            translationText: Value(card.contextTrans ?? card.backMeaning),
            audioBlobHash: Value(card.audioBlobHash),
            mistakeCount: const Value(1),
            updatedAt: nowMs,
          ),
        );
  }

  @override
  Future<Result<void, EchoError>> editCardNote(
    String cardId,
    String backMeaning,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.flashcards)..where((t) => t.id.equals(cardId))).write(
        FlashcardsCompanion(
          backMeaning: Value(backMeaning.trim()),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新闪卡笔记失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> setArchived(
    String cardId, {
    required bool archived,
  }) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.flashcards)..where((t) => t.id.equals(cardId))).write(
        FlashcardsCompanion(
          status: Value(archived ? 'archived' : 'active'),
          updatedAt: Value(now),
        ),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新归档状态失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteCard(String cardId) async {
    try {
      final card = await (db.select(db.flashcards)
            ..where((t) => t.id.equals(cardId)))
          .getSingleOrNull();
      if (card == null) return const Ok<void, EchoError>(null);

      await (db.delete(db.flashcards)..where((t) => t.id.equals(cardId))).go();

      if (card.clipId == null &&
          card.audioBlobHash != null &&
          casStore != null) {
        final clipsUsing = await (db.select(db.clips)
              ..where((t) => t.audioBlobHash.equals(card.audioBlobHash!)))
            .get();
        if (clipsUsing.isEmpty) {
          await casStore!.releaseRef(card.audioBlobHash!);
        }
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '删除闪卡失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<FlashcardSettings, EchoError>> loadSettings() async {
    try {
      final raw = await db.getSetting(FlashcardRepository.settingsKey);
      if (raw == null || raw.isEmpty) {
        return const Ok<FlashcardSettings, EchoError>(FlashcardSettings());
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return Ok<FlashcardSettings, EchoError>(FlashcardSettings.fromJson(map));
    } catch (e) {
      return Err<FlashcardSettings, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取闪卡设置失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveSettings(
    FlashcardSettings settings,
  ) async {
    try {
      await db.setSetting(
        FlashcardRepository.settingsKey,
        jsonEncode(settings.toJson()),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存闪卡设置失败',
          cause: e,
        ),
      );
    }
  }
}
