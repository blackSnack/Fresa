import 'dart:convert';
import 'dart:math' as math;

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

import 'fsrs_scheduler.dart';
import 'review_scheduler_port.dart';

/// Top-level flashcard queue filter options.
enum FlashcardStatusFilter {
  dueToday,
  all,
  archived,
}

/// Three frozen Stage 1 flashcard categories.
enum FlashcardCategory {
  word,
  subtitle,
  clip,
}

/// Preferred Flashcards layout mode.
enum FlashcardViewMode {
  card,
  list,
}

/// Persisted Flashcards module preferences stored in `app_settings`.
final class FlashcardSettings {
  const FlashcardSettings({
    this.defaultViewMode = FlashcardViewMode.card,
    this.autoPlayAudio = true,
    this.showContextSentence = true,
    this.showTranslationOnFront = false,
    this.hapticFeedback = true,
    this.englishAccentTag = 'en-GB',
    this.audioSpeed = 1.0,
  });

  final FlashcardViewMode defaultViewMode;
  final bool autoPlayAudio;
  final bool showContextSentence;
  final bool showTranslationOnFront;
  final bool hapticFeedback;
  final String englishAccentTag;
  final double audioSpeed;

  FlashcardSettings copyWith({
    FlashcardViewMode? defaultViewMode,
    bool? autoPlayAudio,
    bool? showContextSentence,
    bool? showTranslationOnFront,
    bool? hapticFeedback,
    String? englishAccentTag,
    double? audioSpeed,
  }) {
    return FlashcardSettings(
      defaultViewMode: defaultViewMode ?? this.defaultViewMode,
      autoPlayAudio: autoPlayAudio ?? this.autoPlayAudio,
      showContextSentence: showContextSentence ?? this.showContextSentence,
      showTranslationOnFront:
          showTranslationOnFront ?? this.showTranslationOnFront,
      hapticFeedback: hapticFeedback ?? this.hapticFeedback,
      englishAccentTag: englishAccentTag ?? this.englishAccentTag,
      audioSpeed: audioSpeed ?? this.audioSpeed,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'defaultViewMode': defaultViewMode.name,
        'autoPlayAudio': autoPlayAudio,
        'showContextSentence': showContextSentence,
        'showTranslationOnFront': showTranslationOnFront,
        'hapticFeedback': hapticFeedback,
        'englishAccentTag': englishAccentTag,
        'audioSpeed': audioSpeed,
      };

  factory FlashcardSettings.fromJson(Map<String, dynamic> json) {
    final modeName = json['defaultViewMode'] as String?;
    return FlashcardSettings(
      defaultViewMode: modeName == FlashcardViewMode.list.name
          ? FlashcardViewMode.list
          : FlashcardViewMode.card,
      autoPlayAudio: json['autoPlayAudio'] as bool? ?? true,
      showContextSentence: json['showContextSentence'] as bool? ?? true,
      showTranslationOnFront: json['showTranslationOnFront'] as bool? ?? false,
      hapticFeedback: json['hapticFeedback'] as bool? ?? true,
      englishAccentTag: json['englishAccentTag'] as String? ?? 'en-GB',
      audioSpeed: (json['audioSpeed'] as num?)?.toDouble() ?? 1.0,
    );
  }
}

/// Hydrated flashcard item paired with source detachment status and an
/// algorithm-agnostic [scheduleDisplay] projection.
final class FlashcardViewItem {
  const FlashcardViewItem({
    required this.card,
    required this.isSourceDetached,
    required this.scheduleDisplay,
    this.sourceTitle,
    this.clipStartMs,
    this.clipEndMs,
  });

  final Flashcard card;
  final bool isSourceDetached;
  final ReviewScheduleDisplayState scheduleDisplay;
  final String? sourceTitle;
  final int? clipStartMs;
  final int? clipEndMs;
}

/// Pure-Dart repository managing spaced-repetition flashcard scheduling,
/// language isolation, mistake-pool feedback into Dictation, and CAS audio
/// resolution.
final class FlashcardRepository {
  FlashcardRepository({
    required this.db,
    this.casStore,
    this.eventBus,
    ReviewSchedulerPort? scheduler,
  }) : _scheduler = scheduler ?? const FsrsReviewScheduler();

  static const String settingsKey = 'flashcards.settings';

  final EchoDatabase db;
  final CasAssetStore? casStore;
  final DomainEventBus? eventBus;
  final ReviewSchedulerPort _scheduler;

  static ReviewCardState _stateFromCard(Flashcard card) {
    return ReviewCardState(
      stability: card.fsrsStability,
      difficulty: card.fsrsDifficulty,
      reps: card.reps,
      lapses: card.lapses,
      dueAtMs: card.dueAt,
    );
  }

  /// Loads flashcards strictly isolated to [languageCode].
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
        return FlashcardViewItem(
          card: row,
          isSourceDetached: detached,
          scheduleDisplay: _scheduler.describeState(_stateFromCard(row)),
          sourceTitle: (media != null && !media.isDeleted) ? media.title : null,
          clipStartMs: clip?.startMs,
          clipEndMs: clip?.endMs,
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

  /// Records a review rating (`简单` / `忘记`), updates scheduler state,
  /// appends `review_logs`, feeds Dictation mistake pool on `忘记`, and emits
  /// event.
  Future<Result<Flashcard, EchoError>> reviewCard({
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
        return const Err<Flashcard, EchoError>(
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
        return Err<Flashcard, EchoError>(scheduleRes.errorOrNull!);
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
      return Ok<Flashcard, EchoError>(updated);
    } catch (e) {
      return Err<Flashcard, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '记录复习结果失败',
          cause: e,
        ),
      );
    }
  }

  /// Postpones [cardId] until [dueAtMs] without scoring or deleting it.
  ///
  /// Postponement is a scheduling operation, not a review rating: the existing
  /// FSRS state and review log remain unchanged while the persisted due date
  /// moves into the future. Callers should pass the queue's intended future
  /// timestamp (for example, the 3650-day regression fixture).
  Future<Result<Flashcard, EchoError>> postponeCard({
    required String cardId,
    required int dueAtMs,
    int? nowMs,
  }) async {
    try {
      final card = await (db.select(db.flashcards)
            ..where((t) => t.id.equals(cardId)))
          .getSingleOrNull();
      if (card == null) {
        return const Err<Flashcard, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '闪卡不存在',
          ),
        );
      }

      final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      if (dueAtMs <= now) {
        return const Err<Flashcard, EchoError>(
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
      return Ok<Flashcard, EchoError>(updated);
    } catch (e) {
      return Err<Flashcard, EchoError>(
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

  /// Updates the note / meaning on [cardId].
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

  /// Archives or restores [cardId].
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

  /// Deletes [cardId] (cascades `review_logs`) without affecting parent clips
  /// unless no clip/dictation owns its CAS audio hash.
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

  /// Loads persisted [FlashcardSettings].
  Future<Result<FlashcardSettings, EchoError>> loadSettings() async {
    try {
      final raw = await db.getSetting(settingsKey);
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

  /// Persists [settings] in `app_settings`.
  Future<Result<void, EchoError>> saveSettings(
      FlashcardSettings settings) async {
    try {
      await db.setSetting(settingsKey, jsonEncode(settings.toJson()));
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
