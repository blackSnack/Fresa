import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart';

import 'database_connection_pool.dart';
import 'sqlite_asset_ledger_helpers.dart';
import 'sqlite_error_mapper.dart';
import 'storage_mappers.dart';

/// Split-DB [LanguageProfileService] writing authoritative profiles,
/// `vocab.prefs.<lang>`, and manual word flashcards into `study_<lang>.sqlite`
/// while syncing read-only display mirrors to `global.sqlite`
/// (ADR-0006, ADR-0007, ADR-0008).
final class SqliteLanguageProfileServiceAdapter
    implements LanguageProfileService {
  const SqliteLanguageProfileServiceAdapter({
    required this.pool,
    required this.globalStorage,
    required this.lifecycle,
    this.eventBus,
    this.languagePackRegistry,
  });

  final StorageDatabasePool pool;
  final GlobalStoragePort globalStorage;
  final StudyLibraryLifecyclePort lifecycle;
  final DomainEventBus? eventBus;
  final LanguagePackRegistry? languagePackRegistry;

  StudyLibraryId _parseLib(String languageCode) {
    final res = StudyLibraryId.parse(languageCode);
    return res.fold(
      onOk: (id) => id,
      onErr: (err) => throw err,
    );
  }

  @override
  Future<Result<LanguageProfileRecord, EchoError>> loadProfile(
    String languageCode,
  ) async {
    try {
      final libId = _parseLib(languageCode);
      final existingRes = await lifecycle.getLanguageProfile(libId);
      if (existingRes.isErr) {
        return Err<LanguageProfileRecord, EchoError>(existingRes.errorOrNull!);
      }
      final existing = existingRes.valueOrNull;
      if (existing != null) {
        return Ok<LanguageProfileRecord, EchoError>(existing);
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final isEn = libId == StudyLibraryId.en;
      final pack = languagePackRegistry?.byCode(libId.value) ??
          BaseLanguagePacks.byCode(libId.value);
      final startCefr =
          pack?.startingLevel.cefrLevel.label ?? CefrLevel.a1.label;
      final created = LanguageProfileRecord(
        languageCode: libId.value,
        levelLabel: startCefr,
        packInstalled: isEn,
        packVersion: isEn ? 'core-en-1.0' : null,
        updatedAt: now,
      );
      final saveRes = await lifecycle.saveLanguageProfile(libId, created);
      if (saveRes.isErr) {
        return Err<LanguageProfileRecord, EchoError>(saveRes.errorOrNull!);
      }
      final mirrorRes = await globalStorage.upsertLevelMirror(
        LanguageLevelMirrorRecord(
          languageCode: libId.value,
          levelLabel: created.levelLabel,
          updatedAt: now,
        ),
      );
      if (mirrorRes.isErr) {
        return Err<LanguageProfileRecord, EchoError>(mirrorRes.errorOrNull!);
      }
      return Ok<LanguageProfileRecord, EchoError>(created);
    } catch (e) {
      return Err<LanguageProfileRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '读取语言等级档案失败'),
      );
    }
  }

  @override
  Future<Result<LanguageProfileRecord, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    try {
      final libId = _parseLib(languageCode);
      final currentRes = await loadProfile(libId.value);
      if (currentRes.isErr) {
        return Err<LanguageProfileRecord, EchoError>(currentRes.errorOrNull!);
      }
      final current = currentRes.valueOrNull!;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = LanguageProfileRecord(
        languageCode: libId.value,
        levelLabel: level.label,
        packInstalled: current.packInstalled,
        packVersion: current.packVersion,
        updatedAt: now,
      );
      final saveRes = await lifecycle.saveLanguageProfile(libId, updated);
      if (saveRes.isErr) {
        return Err<LanguageProfileRecord, EchoError>(saveRes.errorOrNull!);
      }
      final mirrorRes = await globalStorage.upsertLevelMirror(
        LanguageLevelMirrorRecord(
          languageCode: libId.value,
          levelLabel: updated.levelLabel,
          updatedAt: now,
        ),
      );
      if (mirrorRes.isErr) {
        return Err<LanguageProfileRecord, EchoError>(mirrorRes.errorOrNull!);
      }
      eventBus?.emit(
        LanguageChangedEvent(
          languageCode: libId.value,
          cefrLevel: level.label,
        ),
      );
      return Ok<LanguageProfileRecord, EchoError>(updated);
    } catch (e) {
      return Err<LanguageProfileRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '更新语言等级失败'),
      );
    }
  }

  @override
  Future<Result<VocabRecognitionPrefs, EchoError>> loadRecognitionPrefs(
    String languageCode,
  ) async {
    try {
      final libId = _parseLib(languageCode);
      final rawRes = await lifecycle.getLibrarySetting(
        libId,
        'vocab.prefs.${libId.value}',
      );
      if (rawRes.isErr) {
        return Err<VocabRecognitionPrefs, EchoError>(rawRes.errorOrNull!);
      }
      final raw = rawRes.valueOrNull;
      if (raw == null || raw.isEmpty) {
        return const Ok<VocabRecognitionPrefs, EchoError>(
          VocabRecognitionPrefs.defaults(),
        );
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return Ok<VocabRecognitionPrefs, EchoError>(
        VocabRecognitionPrefs.fromJson(map),
      );
    } catch (e) {
      return Err<VocabRecognitionPrefs, EchoError>(
        mapStorageError(e, fallbackMessage: '读取词汇识别偏好失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveRecognitionPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) async {
    try {
      final libId = _parseLib(languageCode);
      return await lifecycle.setLibrarySetting(
        libId,
        'vocab.prefs.${libId.value}',
        jsonEncode(prefs.toJson()),
      );
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '保存词汇识别偏好失败'),
      );
    }
  }

  @override
  Future<Result<bool, EchoError>> isWordInFlashcards({
    required String languageCode,
    required String lemma,
  }) async {
    try {
      final libId = _parseLib(languageCode);
      final existing = await pool.withLibraryDb(
        libId,
        (StudyLibraryDatabase db) => (db.select(db.studyFlashcards)
              ..where(
                (t) =>
                    t.languageCode.equals(libId.value) &
                    t.cardType.equals('word') &
                    t.frontText.equals(lemma) &
                    t.status.equals('active'),
              ))
            .getSingleOrNull(),
      );
      return Ok<bool, EchoError>(existing != null);
    } catch (e) {
      return Err<bool, EchoError>(
        mapStorageError(e, fallbackMessage: '查询单词闪卡状态失败'),
      );
    }
  }

  @override
  Future<Result<String, EchoError>> saveWordToFlashcard({
    required String languageCode,
    required DictEntry entry,
    String? contextSentence,
    String? contextTrans,
    String? mediaId,
    int? timestampMs,
  }) async {
    try {
      final libId = _parseLib(languageCode);
      final id = await pool.withLibraryDb(
        libId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existing = await (db.select(db.studyFlashcards)
                ..where(
                  (t) =>
                      t.languageCode.equals(libId.value) &
                      t.cardType.equals('word') &
                      t.frontText.equals(entry.lemma) &
                      t.status.equals('active'),
                ))
              .getSingleOrNull();
          if (existing != null) return existing.id;

          final now = DateTime.now().toUtc().millisecondsSinceEpoch;
          final newId = UuidV7.generate();
          await db.into(db.studyFlashcards).insert(
                StudyFlashcardsCompanion.insert(
                  id: newId,
                  languageCode: libId.value,
                  cardType: 'word',
                  frontText: entry.lemma,
                  backMeaning: Value('${entry.pos} ${entry.meaningZh}'),
                  contextSentence: Value(contextSentence),
                  contextTrans: Value(contextTrans),
                  mediaId: Value(mediaId),
                  timestampMs: Value(timestampMs),
                  cefrLevel: Value(entry.cefr.label),
                  dueAt: now,
                  updatedAt: now,
                ),
              );
          return newId;
        }),
      );
      return Ok<String, EchoError>(id);
    } catch (e) {
      return Err<String, EchoError>(
        mapStorageError(e, fallbackMessage: '保存单词闪卡失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteWordFromFlashcard({
    required String languageCode,
    required String lemma,
  }) async {
    try {
      final libId = _parseLib(languageCode);
      await pool.withLibraryDb(
        libId,
        (StudyLibraryDatabase db) => (db.delete(db.studyFlashcards)
              ..where(
                (t) =>
                    t.languageCode.equals(libId.value) &
                    t.cardType.equals('word') &
                    t.frontText.equals(lemma) &
                    t.status.equals('active'),
              ))
            .go(),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除单词闪卡失败'),
      );
    }
  }
}

/// Split-DB [FlashcardRepository] writing cards, decoupled `review_logs`
/// (`target_kind = 'flashcard'`), mistake-pool items, and `asset_blob_refs`
/// strictly into `study_<lang>.sqlite` while keeping `flashcards.settings` in
/// `global.sqlite` (ADR-0007, ADR-0008).
final class SqliteFlashcardRepositoryAdapter implements FlashcardRepository {
  SqliteFlashcardRepositoryAdapter({
    required this.pool,
    required this.libraryId,
    required this.globalStorage,
    this.eventBus,
    ReviewSchedulerPort? scheduler,
    this.persistFiles = true,
  }) : _scheduler = scheduler ?? const FsrsReviewScheduler();

  final StorageDatabasePool pool;
  final StudyLibraryId libraryId;
  final GlobalStoragePort globalStorage;
  final DomainEventBus? eventBus;
  final ReviewSchedulerPort _scheduler;
  final bool persistFiles;

  static ReviewCardState _stateFromRow(StudyFlashcardRow card) {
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
      final parsedRes = StudyLibraryId.parse(languageCode);
      if (parsedRes.isErr) {
        return Err<List<FlashcardViewItem>, EchoError>(parsedRes.errorOrNull!);
      }
      final requestedLib = parsedRes.valueOrNull!;
      if (requestedLib != libraryId) {
        return Err<List<FlashcardViewItem>, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message:
                '闪卡查询语言 "${requestedLib.value}" 与绑定学习语库 "${libraryId.value}" 不一致',
          ),
        );
      }
      final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      final nowUtc = DateTime.fromMillisecondsSinceEpoch(now, isUtc: true);
      final endOfUtcDay =
          DateTime.utc(nowUtc.year, nowUtc.month, nowUtc.day, 23, 59, 59, 999)
              .millisecondsSinceEpoch;
      final dueHorizonMs = math.max(
        endOfUtcDay,
        now + const Duration(hours: 4).inMilliseconds,
      );

      final items = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final rows = await (db.select(db.studyFlashcards)
                ..where((t) {
                  var predicate = t.languageCode.equals(libraryId.value);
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
          if (rows.isEmpty) return const <FlashcardViewItem>[];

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

          final mediaMap = <String, StudyMediaItemRow>{};
          if (mediaIds.isNotEmpty) {
            final mediaRows = await (db.select(db.studyMediaItems)
                  ..where((t) => t.id.isIn(mediaIds)))
                .get();
            for (final m in mediaRows) {
              mediaMap[m.id] = m;
            }
          }
          final clipMap = <String, StudyClipRow>{};
          if (clipIds.isNotEmpty) {
            final clipRows = await (db.select(db.studyClips)
                  ..where((t) => t.id.isIn(clipIds)))
                .get();
            for (final c in clipRows) {
              clipMap[c.id] = c;
            }
          }

          return rows.map((row) {
            final media = row.mediaId != null ? mediaMap[row.mediaId!] : null;
            final clip = row.clipId != null ? clipMap[row.clipId!] : null;
            final detached = row.mediaId == null ||
                media == null ||
                (clip != null && clip.isSourceDetached);
            final cardRecord = StorageMappers.flashcardFromRow(row);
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
              scheduleDisplay: _scheduler.describeState(_stateFromRow(row)),
              sourceTitle: media?.title,
              clipStartMs: clip?.startMs,
              clipEndMs: clip?.endMs,
              clipSegments: clipSegments,
            );
          }).toList(growable: false);
        },
      );
      return Ok<List<FlashcardViewItem>, EchoError>(items);
    } catch (e) {
      return Err<List<FlashcardViewItem>, EchoError>(
        mapStorageError(e, fallbackMessage: '加载闪卡队列失败'),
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
      final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      final updated = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final card = await (db.select(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .getSingleOrNull();
          if (card == null) {
            throw const EchoError(
              code: EchoErrorCode.invalidInput,
              message: '闪卡不存在',
            );
          }

          final scheduleRes = _scheduler.schedule(
            ReviewScheduleRequest(
              currentState: _stateFromRow(card),
              rating: rating,
              nowMs: now,
            ),
          );
          if (scheduleRes.isErr) {
            throw scheduleRes.errorOrNull!;
          }
          final next = scheduleRes.valueOrNull!.nextState;

          await (db.update(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .write(
            StudyFlashcardsCompanion(
              fsrsStability: Value(next.stability),
              fsrsDifficulty: Value(next.difficulty),
              reps: Value(next.reps),
              lapses: Value(next.lapses),
              dueAt: Value(next.dueAtMs),
              updatedAt: Value(now),
            ),
          );

          await db.into(db.studyReviewLogs).insert(
                StudyReviewLogsCompanion.insert(
                  id: UuidV7.generate(),
                  targetKind: ReviewTargetKind.flashcard.dbValue,
                  cardId: Value(cardId),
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
              await _upsertMistakeDictationItemTx(
                db,
                card: card,
                sentence: sentence,
                nowMs: now,
              );
            }
          }

          return (db.select(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .getSingle();
        }),
      );

      eventBus?.emit(
        FlashcardReviewedEvent(
          cardId: cardId,
          languageCode: updated.languageCode,
          rating: rating.value,
        ),
      );
      return Ok<FlashcardRecord, EchoError>(
        StorageMappers.flashcardFromRow(updated),
      );
    } catch (e) {
      return Err<FlashcardRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '记录复习结果失败'),
      );
    }
  }

  Future<void> _upsertMistakeDictationItemTx(
    StudyLibraryDatabase db, {
    required StudyFlashcardRow card,
    required String sentence,
    required int nowMs,
  }) async {
    final existing = await (db.select(db.studyDictationItems)
          ..where(
            (t) =>
                t.languageCode.equals(card.languageCode) &
                t.sourceKind.equals('mistake') &
                t.sentenceText.equals(sentence),
          ))
        .getSingleOrNull();

    final normalizedAudio = AssetLedgerTx.normalizeSha(card.audioBlobHash);
    if (existing != null) {
      final effectiveAudio =
          AssetLedgerTx.normalizeSha(existing.audioBlobHash) ?? normalizedAudio;
      await (db.update(db.studyDictationItems)
            ..where((t) => t.id.equals(existing.id)))
          .write(
        StudyDictationItemsCompanion(
          mistakeCount: Value(existing.mistakeCount + 1),
          audioBlobHash: Value(effectiveAudio),
          updatedAt: Value(nowMs),
        ),
      );
      if (effectiveAudio != null) {
        await AssetLedgerTx.attachRef(
          db,
          blobSha256: effectiveAudio,
          ownerKind: AssetOwnerKind.dictation,
          ownerId: existing.id,
        );
      }
      return;
    }

    final newId = UuidV7.generate();
    await db.into(db.studyDictationItems).insert(
          StudyDictationItemsCompanion.insert(
            id: newId,
            languageCode: card.languageCode,
            sourceKind: 'mistake',
            mediaId: Value(card.mediaId),
            clipId: Value(card.clipId),
            sentenceText: sentence,
            translationText: Value(card.contextTrans ?? card.backMeaning),
            audioBlobHash: Value(normalizedAudio),
            mistakeCount: const Value(1),
            updatedAt: nowMs,
          ),
        );
    if (normalizedAudio != null) {
      await AssetLedgerTx.attachRef(
        db,
        blobSha256: normalizedAudio,
        ownerKind: AssetOwnerKind.dictation,
        ownerId: newId,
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
      final now = nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      if (dueAtMs <= now) {
        return const Err<FlashcardRecord, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '闪卡延期时间必须在未来',
          ),
        );
      }
      final updated = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final card = await (db.select(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .getSingleOrNull();
          if (card == null) {
            throw const EchoError(
              code: EchoErrorCode.invalidInput,
              message: '闪卡不存在',
            );
          }
          await (db.update(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .write(
            StudyFlashcardsCompanion(
              dueAt: Value(dueAtMs),
              updatedAt: Value(now),
            ),
          );
          return (db.select(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .getSingle();
        }),
      );
      return Ok<FlashcardRecord, EchoError>(
        StorageMappers.flashcardFromRow(updated),
      );
    } catch (e) {
      return Err<FlashcardRecord, EchoError>(
        mapStorageError(e, fallbackMessage: '延期闪卡失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> editCardNote(
    String cardId,
    String backMeaning,
  ) async {
    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final updatedRows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyFlashcards)
              ..where((t) => t.id.equals(cardId)))
            .write(
          StudyFlashcardsCompanion(
            backMeaning: Value(backMeaning.trim()),
            updatedAt: Value(now),
          ),
        ),
      );
      if (updatedRows == 0) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '未找到目标闪卡'),
        );
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新闪卡笔记失败'),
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
      final updatedRows = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => (db.update(db.studyFlashcards)
              ..where((t) => t.id.equals(cardId)))
            .write(
          StudyFlashcardsCompanion(
            status: Value(archived ? 'archived' : 'active'),
            updatedAt: Value(now),
          ),
        ),
      );
      if (updatedRows == 0) {
        return const Err<void, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '未找到目标闪卡'),
        );
      }
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '更新归档状态失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteCard(String cardId) async {
    try {
      final relPaths = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) => db.transaction(() async {
          final existing = await (db.select(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .getSingleOrNull();
          if (existing == null) return const <String>[];

          final released = await AssetLedgerTx.releaseOwnerRefs(
            db,
            ownerKind: AssetOwnerKind.flashcard,
            ownerId: cardId,
          );
          await (db.delete(db.studyFlashcards)
                ..where((t) => t.id.equals(cardId)))
              .go();
          final reclaimed = await AssetLedgerTx.reclaimZeroRefBlobs(
            db,
            released.touchedHashes,
          );
          return reclaimed.relPathsToDelete;
        }),
      );
      await AssetLedgerTx.deleteUnreferencedFilesAsync(
        pool,
        libraryId,
        relPaths,
        persistFiles: persistFiles,
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        mapStorageError(e, fallbackMessage: '删除闪卡失败'),
      );
    }
  }

  @override
  Future<Result<FlashcardSettings, EchoError>> loadSettings() async {
    try {
      final rawRes = await globalStorage.getSetting(
        FlashcardRepository.settingsKey,
      );
      if (rawRes.isErr) {
        return Err<FlashcardSettings, EchoError>(rawRes.errorOrNull!);
      }
      final raw = rawRes.valueOrNull;
      if (raw == null || raw.isEmpty) {
        return const Ok<FlashcardSettings, EchoError>(FlashcardSettings());
      }
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return Ok<FlashcardSettings, EchoError>(FlashcardSettings.fromJson(map));
    } catch (e) {
      return Err<FlashcardSettings, EchoError>(
        mapStorageError(e, fallbackMessage: '读取闪卡设置失败'),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveSettings(FlashcardSettings settings) =>
      globalStorage.setSetting(
        FlashcardRepository.settingsKey,
        jsonEncode(settings.toJson()),
      );
}

/// Split-DB [SettingsPort] storing global preferences in `global.sqlite` and
/// per-language profiles, `vocab.prefs.<lang>`, `dictation.config.<lang>`, and
/// dictation media lists in `study_<lang>.sqlite` (ADR-0006, ADR-0007, ADR-0008).
final class SqliteSettingsPortAdapter implements SettingsPort {
  const SqliteSettingsPortAdapter({
    required this.pool,
    required this.globalStorage,
    required this.lifecycle,
    required this.profileService,
    this.eventBus,
  });

  static const String installIdKey = 'app.installId';
  static const String themeModeKey = 'app.themeMode';
  static const String styleIdKey = 'app.styleId';
  static const String localeKey = 'app.locale';
  static const String nativeLanguageKey = 'app.nativeLanguage';
  static const String onboardingCompletedKey = 'app.onboardingCompleted';
  static const String studyAutoPauseKey = 'study.autoPauseOnWordTap';
  static const String studyBackgroundKey = 'study.backgroundPlayback';
  static const String studySubtitleAutoAlignKey = 'study.subtitleAutoAlign';
  static const String studyExitBehaviorKey = 'study.exitBehavior';
  static const String studyShadowAutoCompareKey = 'study.shadowAutoCompare';
  static const String studyClipMaxDurationSecKey = 'study.clipMaxDurationSec';
  static const List<int> clipMaxDurationOptions = <int>[10, 20, 30];
  static const String audioPreferredInputKey = 'audio.preferredInputDeviceId';
  static const String audioPreferredOutputKey = 'audio.preferredOutputDeviceId';
  static const String audioEchoAutoPauseKey = 'audio.echoAutoPause';
  static const String audioSkipSilenceKey = 'audio.skipSilence';
  static const String audioRepeatCountKey = 'audio.repeatCount';
  static const String audioAntiHfpEnabledKey = 'audio.antiHfpEnabled';
  static const String audioEchoPauseDurationMsKey =
      'audio.echoPauseDurationMs';
  static const String audioMinSilenceGapMsKey = 'audio.minSilenceGapMs';
  static const String coverScraperEnabledKey = 'cover.scraperEnabled';
  static const String coverAutoScrapeKey = 'cover.autoScrapeOnImport';

  final StorageDatabasePool pool;
  final GlobalStoragePort globalStorage;
  final StudyLibraryLifecyclePort lifecycle;
  final LanguageProfileService profileService;
  final DomainEventBus? eventBus;

  Future<String?> _readGlobal(String key) async {
    final res = await globalStorage.getSetting(key);
    return res.fold(onOk: (v) => v, onErr: (err) => throw err);
  }

  Future<void> _writeGlobal(String key, Object? value) async {
    final res = await globalStorage.setSetting(key, jsonEncode(value));
    if (res.isErr) throw res.errorOrNull!;
  }

  Future<void> _writeGlobalBatch(Map<String, Object?> entries) async {
    final db = await pool.acquireGlobalDb();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.transaction(() async {
      for (final entry in entries.entries) {
        await db.into(db.globalAppSettings).insertOnConflictUpdate(
              GlobalAppSettingsCompanion.insert(
                key: entry.key,
                valueJson: jsonEncode(entry.value),
                updatedAt: now,
              ),
            );
      }
    });
  }

  Future<Result<T, EchoError>> _guard<T>(
    String message,
    Future<T> Function() op,
  ) async {
    try {
      return Ok<T, EchoError>(await op());
    } catch (e) {
      return Err<T, EchoError>(mapStorageError(e, fallbackMessage: message));
    }
  }

  @override
  Future<Result<String, EchoError>> loadOrCreateInstallId() => _guard(
        '读取设备标识失败',
        () async {
          final existing = await _readGlobal(installIdKey);
          if (existing != null && existing.isNotEmpty) {
            final decoded = jsonDecode(existing);
            if (decoded is String && decoded.isNotEmpty) {
              return decoded;
            }
            throw const FormatException(
              'Expected non-empty JSON string for app.installId.',
            );
          }
          final generated = 'echo-${UuidV7.generate().substring(0, 12)}';
          await _writeGlobal(installIdKey, generated);
          return generated;
        },
      );

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> loadLanguageProfile(
    String languageCode,
  ) async {
    final res = await profileService.loadProfile(languageCode);
    return res.map(
      (profile) => SettingsLanguageProfile(
        languageCode: profile.languageCode,
        levelLabel: profile.levelLabel,
        packInstalled: profile.packInstalled,
        packVersion: profile.packVersion,
        updatedAt: profile.updatedAt,
      ),
    );
  }

  @override
  Future<Result<SettingsLanguageProfile, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    final res = await profileService.updateCefrLevel(languageCode, level);
    return res.map(
      (profile) => SettingsLanguageProfile(
        languageCode: profile.languageCode,
        levelLabel: profile.levelLabel,
        packInstalled: profile.packInstalled,
        packVersion: profile.packVersion,
        updatedAt: profile.updatedAt,
      ),
    );
  }

  @override
  Future<Result<VocabRecognitionPrefs, EchoError>> loadVocabPrefs(
    String languageCode,
  ) =>
      profileService.loadRecognitionPrefs(languageCode);

  @override
  Future<Result<void, EchoError>> saveVocabPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) =>
      profileService.saveRecognitionPrefs(languageCode, prefs);

  @override
  Future<Result<StudyPlaybackSettings, EchoError>> loadStudyPlaybackSettings() =>
      _guard(
        '读取学习播放设置失败',
        () async {
          final autoPauseRaw = await _readGlobal(studyAutoPauseKey);
          final bgRaw = await _readGlobal(studyBackgroundKey);
          return StudyPlaybackSettings(
            autoPauseOnWordTap:
                autoPauseRaw != null ? jsonDecode(autoPauseRaw) as bool : true,
            backgroundPlayback:
                bgRaw != null ? jsonDecode(bgRaw) as bool : true,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveStudyPlaybackSettings(
    StudyPlaybackSettings settings,
  ) =>
      _guard(
        '保存学习播放设置失败',
        () => _writeGlobalBatch(<String, Object?>{
          studyAutoPauseKey: settings.autoPauseOnWordTap,
          studyBackgroundKey: settings.backgroundPlayback,
        }),
      );

  @override
  Future<Result<SettingsExitBehavior, EchoError>> loadExitBehavior() => _guard(
        '读取退出行为设置失败',
        () async {
          final value = _decodeString(await _readGlobal(studyExitBehaviorKey));
          return value == SettingsExitBehavior.miniFloatingPlayer.name
              ? SettingsExitBehavior.miniFloatingPlayer
              : SettingsExitBehavior.pauseAndClose;
        },
      );

  @override
  Future<Result<void, EchoError>> saveExitBehavior(
    SettingsExitBehavior behavior,
  ) =>
      _guard(
        '保存退出行为设置失败',
        () => _writeGlobal(studyExitBehaviorKey, behavior.name),
      );

  @override
  Future<Result<bool, EchoError>> loadShadowAutoCompare() => _guard(
        '读取跟读对比设置失败',
        () async =>
            _decodeBool(await _readGlobal(studyShadowAutoCompareKey)) ?? true,
      );

  @override
  Future<Result<void, EchoError>> saveShadowAutoCompare(bool enabled) => _guard(
        '保存跟读对比设置失败',
        () => _writeGlobal(studyShadowAutoCompareKey, enabled),
      );

  @override
  Future<Result<int, EchoError>> loadClipMaxDurationSec() => _guard(
        '读取切片时长上限失败',
        () async {
          final value = _decodeInt(
            await _readGlobal(studyClipMaxDurationSecKey),
          );
          return clipMaxDurationOptions.contains(value) ? value! : 20;
        },
      );

  @override
  Future<Result<void, EchoError>> saveClipMaxDurationSec(int seconds) => _guard(
        '保存切片时长上限失败',
        () => _writeGlobal(
          studyClipMaxDurationSecKey,
          clipMaxDurationOptions.contains(seconds) ? seconds : 20,
        ),
      );

  @override
  Future<Result<ShadowingConfig, EchoError>> loadShadowingConfig() => _guard(
        '读取跟读参数失败',
        () async {
          final audioPrefsRes = await loadAudioDevicePrefs();
          final audioPrefs =
              audioPrefsRes.valueOrNull ?? const AudioDevicePrefs();
          final repeatCount = _decodeInt(await _readGlobal(audioRepeatCountKey));
          final echoPauseDurationMs = _decodeInt(
            await _readGlobal(audioEchoPauseDurationMsKey),
          );
          final minSilenceGapMs = _decodeInt(
            await _readGlobal(audioMinSilenceGapMsKey),
          );
          return ShadowingConfig(
            repeatCount: const <int>[1, 2, 3, 5].contains(repeatCount)
                ? repeatCount!
                : 1,
            echoAutoPause:
                _decodeBool(await _readGlobal(audioEchoAutoPauseKey)) ?? false,
            echoPauseDurationMs:
                echoPauseDurationMs != null && echoPauseDurationMs > 0
                    ? echoPauseDurationMs
                    : 2500,
            skipSilence:
                _decodeBool(await _readGlobal(audioSkipSilenceKey)) ?? false,
            minSilenceGapMs: minSilenceGapMs != null && minSilenceGapMs > 0
                ? minSilenceGapMs
                : 1500,
            antiHfpEnabled:
                _decodeBool(await _readGlobal(audioAntiHfpEnabledKey)) ?? true,
            preferredInputDeviceId: audioPrefs.preferredInputDeviceId,
            preferredOutputDeviceId: audioPrefs.preferredOutputDeviceId,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveShadowingConfig(ShadowingConfig config) =>
      _guard(
        '保存跟读参数失败',
        () => _writeGlobalBatch(<String, Object?>{
          audioEchoAutoPauseKey: config.echoAutoPause,
          audioSkipSilenceKey: config.skipSilence,
          audioRepeatCountKey: const <int>[1, 2, 3, 5].contains(config.repeatCount)
              ? config.repeatCount
              : 1,
          audioAntiHfpEnabledKey: config.antiHfpEnabled,
          audioEchoPauseDurationMsKey: config.echoPauseDurationMs,
          audioMinSilenceGapMsKey: config.minSilenceGapMs,
          audioPreferredInputKey: config.preferredInputDeviceId,
          audioPreferredOutputKey: config.preferredOutputDeviceId,
        }),
      );

  @override
  Future<Result<AudioDevicePrefs, EchoError>> loadAudioDevicePrefs() => _guard(
        '读取音频设备偏好失败',
        () async {
          final inRaw = await _readGlobal(audioPreferredInputKey);
          final outRaw = await _readGlobal(audioPreferredOutputKey);
          return AudioDevicePrefs(
            preferredInputDeviceId: inRaw != null && inRaw.isNotEmpty
                ? jsonDecode(inRaw) as String?
                : null,
            preferredOutputDeviceId: outRaw != null && outRaw.isNotEmpty
                ? jsonDecode(outRaw) as String?
                : null,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveAudioDevicePrefs(
    AudioDevicePrefs prefs,
  ) =>
      _guard(
        '保存音频设备偏好失败',
        () async {
          await _writeGlobal(
            audioPreferredInputKey,
            prefs.preferredInputDeviceId,
          );
          await _writeGlobal(
            audioPreferredOutputKey,
            prefs.preferredOutputDeviceId,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveThemeModeName(String modeName) => _guard(
        '保存主题模式失败',
        () => _writeGlobal(themeModeKey, modeName),
      );

  @override
  Future<Result<String?, EchoError>> loadStyleId() => _guard(
        '读取界面风格失败',
        () async {
          final raw = await _readGlobal(styleIdKey);
          if (raw == null || raw.isEmpty) return null;
          return jsonDecode(raw) as String?;
        },
      );

  @override
  Future<Result<void, EchoError>> saveStyleId(String styleId) => _guard(
        '保存界面风格失败',
        () => _writeGlobal(styleIdKey, styleId),
      );

  @override
  Future<Result<String, EchoError>> loadNativeLanguageCode() => _guard(
        '读取母语设置失败',
        () async {
          final raw = _decodeString(await _readGlobal(nativeLanguageKey));
          if (raw != null && raw.isNotEmpty) return raw;
          final legacyLocale = _decodeString(await _readGlobal(localeKey));
          if (legacyLocale == 'en') return 'en';
          return 'zh-Hans';
        },
      );

  @override
  Future<Result<void, EchoError>> saveNativeLanguageCode(String code) => _guard(
        '保存母语设置失败',
        () => _writeGlobal(nativeLanguageKey, code),
      );

  @override
  Future<Result<bool, EchoError>> loadSubtitleAutoAlign() => _guard(
        '读取字幕自动对齐设置失败',
        () async =>
            _decodeBool(await _readGlobal(studySubtitleAutoAlignKey)) ?? true,
      );

  @override
  Future<Result<void, EchoError>> saveSubtitleAutoAlign(bool enabled) => _guard(
        '保存字幕自动对齐设置失败',
        () => _writeGlobal(studySubtitleAutoAlignKey, enabled),
      );

  @override
  Future<Result<DictationSfxSettings, EchoError>> loadDictationSfx() => _guard(
        '读取听写音效设置失败',
        () async {
          final raw = await _readGlobal(DictationSfxSettings.storageKey);
          if (raw == null || raw.isEmpty) return const DictationSfxSettings();
          try {
            final map = jsonDecode(raw) as Map<String, dynamic>;
            return DictationSfxSettings.fromJson(map);
          } catch (_) {
            return const DictationSfxSettings();
          }
        },
      );

  @override
  Future<Result<void, EchoError>> saveDictationSfx(
    DictationSfxSettings settings,
  ) =>
      _guard(
        '保存听写音效设置失败',
        () => _writeGlobal(DictationSfxSettings.storageKey, settings.toJson()),
      );

  @override
  Future<Result<bool, EchoError>> loadOnboardingCompleted() => _guard(
        '读取引导完成状态失败',
        () async {
          final raw = await _readGlobal(onboardingCompletedKey);
          if (raw == null || raw.isEmpty) return false;
          return jsonDecode(raw) as bool? ?? false;
        },
      );

  @override
  Future<Result<void, EchoError>> markOnboardingCompleted() => _guard(
        '保存引导完成状态失败',
        () => _writeGlobal(onboardingCompletedKey, true),
      );

  @override
  Future<Result<CoverScraperSettings, EchoError>> loadCoverScraperSettings() =>
      _guard(
        '读取封面刮削设置失败',
        () async {
          final enabled = _decodeBool(await _readGlobal(coverScraperEnabledKey));
          final autoScrape = _decodeBool(await _readGlobal(coverAutoScrapeKey));
          return CoverScraperSettings(
            enabled: enabled ?? true,
            autoScrapeOnImport: autoScrape ?? true,
          );
        },
      );

  @override
  Future<Result<void, EchoError>> saveCoverScraperSettings(
    CoverScraperSettings settings,
  ) =>
      _guard(
        '保存封面刮削设置失败',
        () => _writeGlobalBatch(<String, Object?>{
          coverScraperEnabledKey: settings.enabled,
          coverAutoScrapeKey: settings.autoScrapeOnImport,
        }),
      );

  @override
  Future<Result<DictationDeckSettings, EchoError>> loadDictationConfig(
    String languageCode,
  ) =>
      _guard(
        '读取听写牌组设置失败',
        () async {
          final libRes = StudyLibraryId.parse(languageCode);
          if (libRes.isErr) throw libRes.errorOrNull!;
          final libId = libRes.valueOrNull!;
          final rawRes = await lifecycle.getLibrarySetting(
            libId,
            'dictation.config.${libId.value}',
          );
          if (rawRes.isErr) throw rawRes.errorOrNull!;
          final raw = rawRes.valueOrNull;
          if (raw == null || raw.isEmpty) {
            return const DictationDeckSettings();
          }
          final map = jsonDecode(raw) as Map<String, dynamic>;
          return DictationDeckSettings.fromJson(map);
        },
      );

  @override
  Future<Result<void, EchoError>> saveDictationConfig(
    String languageCode,
    DictationDeckSettings config,
  ) =>
      _guard(
        '保存听写牌组设置失败',
        () async {
          final libRes = StudyLibraryId.parse(languageCode);
          if (libRes.isErr) throw libRes.errorOrNull!;
          final libId = libRes.valueOrNull!;
          final saveRes = await lifecycle.setLibrarySetting(
            libId,
            'dictation.config.${libId.value}',
            jsonEncode(config.toJson()),
          );
          if (saveRes.isErr) throw saveRes.errorOrNull!;
          eventBus?.emit(
            MediaLibraryChangedEvent(reason: 'dictation_config_updated'),
          );
        },
      );

  @override
  Future<Result<List<DictationMediaOption>, EchoError>> loadMediaOptions(
    String languageCode,
  ) =>
      _guard(
        '读取听写媒体列表失败',
        () async {
          final libRes = StudyLibraryId.parse(languageCode);
          if (libRes.isErr) throw libRes.errorOrNull!;
          final libId = libRes.valueOrNull!;
          return pool.withLibraryDb(
            libId,
            (StudyLibraryDatabase db) async {
              final activeMedia = await (db.select(db.studyMediaItems)
                    ..orderBy([(t) => OrderingTerm(expression: t.title)]))
                  .get();
              if (activeMedia.isEmpty) return const <DictationMediaOption>[];
              final bindings = await (db.select(db.studySubtitleBindings)
                    ..where(
                      (t) => t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
                    ))
                  .get();
              final langByMedia = <String, String>{
                for (final b in bindings) b.mediaId: b.languageCode,
              };
              return activeMedia
                  .where(
                    (m) =>
                        langByMedia[m.id] == null ||
                        langByMedia[m.id] == libId.value,
                  )
                  .map((m) => DictationMediaOption(id: m.id, title: m.title))
                  .toList(growable: false);
            },
          );
        },
      );

  static String? _decodeString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is String ? decoded : decoded?.toString();
    } catch (_) {
      return raw;
    }
  }

  static bool? _decodeBool(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is bool ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static int? _decodeInt(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is num ? decoded.toInt() : int.tryParse(decoded.toString());
    } catch (_) {
      return int.tryParse(raw);
    }
  }
}

/// Split-DB [SettingsStorageMaintenancePort] inspecting `TempCache/` and the
/// active library's `asset_blob_refs` ledger without ever deleting referenced
/// CAS assets (ADR-0007, ADR-0008).
final class SqliteStorageMaintenanceAdapter
    implements SettingsStorageMaintenancePort {
  const SqliteStorageMaintenanceAdapter({
    required this.pool,
    required this.libraryId,
    required this.assetLedger,
    this.storageRoot,
  });

  final StorageDatabasePool pool;
  final StudyLibraryId libraryId;
  final AssetLedgerPort assetLedger;
  final Directory? storageRoot;

  @override
  Future<Result<StorageStats, EchoError>> inspectStorage() async {
    try {
      final tempBytes = await _directorySizeBytes(_tempCacheDir());
      final stats = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final allBlobs = await db.select(db.studyAssetBlobs).get();
          final allRefs = await db.select(db.studyAssetBlobRefs).get();
          final activeHashes = allRefs.map((r) => r.blobSha256).toSet();
          var persistentBytes = 0;
          var orphanCount = 0;
          for (final b in allBlobs) {
            if (activeHashes.contains(b.sha256)) {
              persistentBytes += b.byteSize;
            } else {
              orphanCount++;
            }
          }
          return StorageStats(
            tempCacheBytes: tempBytes,
            persistentAssetBytes: persistentBytes,
            orphanBlobCount: orphanCount,
          );
        },
      );
      return Ok<StorageStats, EchoError>(stats);
    } catch (e) {
      return Err<StorageStats, EchoError>(
        mapStorageError(e, fallbackMessage: '读取存储空间统计失败'),
      );
    }
  }

  @override
  Future<Result<StorageCleanupReport, EchoError>> cleanCacheAndOrphans() async {
    try {
      var deletedTempBytes = 0;
      final cacheDir = _tempCacheDir();
      if (cacheDir != null && await cacheDir.exists()) {
        await for (final entity in cacheDir.list(recursive: true)) {
          if (entity is File) {
            deletedTempBytes += await entity.length();
            await entity.delete();
          }
        }
      }
      final sweepRes = await assetLedger.sweepOrphanAssetFiles(
        libraryId,
        minAge: Duration.zero,
      );
      if (sweepRes.isErr) {
        return Err<StorageCleanupReport, EchoError>(sweepRes.errorOrNull!);
      }
      final sweep = sweepRes.valueOrNull!;
      final preservedBytes = await pool.withLibraryDb(
        libraryId,
        (StudyLibraryDatabase db) async {
          final allBlobs = await db.select(db.studyAssetBlobs).get();
          final allRefs = await db.select(db.studyAssetBlobRefs).get();
          final activeHashes = allRefs.map((r) => r.blobSha256).toSet();
          var total = 0;
          for (final b in allBlobs) {
            if (activeHashes.contains(b.sha256)) {
              total += b.byteSize;
            }
          }
          return total;
        },
      );
      return Ok<StorageCleanupReport, EchoError>(
        StorageCleanupReport(
          deletedTempBytes: deletedTempBytes,
          deletedOrphanCount:
              sweep.deletedZeroRefBlobCount + sweep.deletedOrphanFileCount,
          preservedPersistentBytes: preservedBytes,
        ),
      );
    } catch (e) {
      return Err<StorageCleanupReport, EchoError>(
        mapStorageError(e, fallbackMessage: '清理缓存失败'),
      );
    }
  }

  Directory? _tempCacheDir() {
    if (storageRoot == null) return null;
    return Directory('${storageRoot!.path}/TempCache');
  }

  Future<int> _directorySizeBytes(Directory? dir) async {
    if (dir == null || !await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true)) {
      if (entity is File) {
        total += await entity.length();
      }
    }
    return total;
  }
}
