import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:engine_language/engine_language.dart';

import 'echo_database_write_ops.dart';

/// Drift-backed implementation of [LanguageProfileService] confined to
/// `adapter_storage` (ADR-0007).
final class DriftLanguageProfileService implements LanguageProfileService {
  DriftLanguageProfileService({
    required this.db,
    this.eventBus,
    this.languagePackRegistry,
  });

  final EchoDatabase db;
  final DomainEventBus? eventBus;
  final LanguagePackRegistry? languagePackRegistry;

  static LanguageProfileRecord _toRecord(LanguageProfile row) =>
      LanguageProfileRecord(
        languageCode: row.languageCode,
        levelLabel: row.cefrLevel,
        packInstalled: row.packInstalled,
        packVersion: row.packVersion,
        updatedAt: row.updatedAt,
      );

  @override
  Future<Result<LanguageProfileRecord, EchoError>> loadProfile(
    String languageCode,
  ) async {
    try {
      final existing = await (db.select(db.languageProfiles)
            ..where((t) => t.languageCode.equals(languageCode)))
          .getSingleOrNull();
      if (existing != null) {
        return Ok<LanguageProfileRecord, EchoError>(_toRecord(existing));
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final isEn = languageCode == 'en';
      final pack = languagePackRegistry?.byCode(languageCode) ??
          BaseLanguagePacks.byCode(languageCode);
      final startCefr = pack?.startingLevel.cefrLevel.label ?? CefrLevel.a1.label;
      await db.into(db.languageProfiles).insert(
            LanguageProfilesCompanion.insert(
              languageCode: languageCode,
              cefrLevel: Value(startCefr),
              packInstalled: Value(isEn),
              packVersion: Value(isEn ? 'core-en-1.0' : null),
              updatedAt: now,
            ),
          );
      final created = await (db.select(db.languageProfiles)
            ..where((t) => t.languageCode.equals(languageCode)))
          .getSingle();
      return Ok<LanguageProfileRecord, EchoError>(_toRecord(created));
    } catch (e) {
      return Err<LanguageProfileRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load language profile for $languageCode',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<LanguageProfileRecord, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) async {
    try {
      await loadProfile(languageCode);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await (db.update(db.languageProfiles)
            ..where((t) => t.languageCode.equals(languageCode)))
          .write(
        LanguageProfilesCompanion(
          cefrLevel: Value(level.label),
          updatedAt: Value(now),
        ),
      );
      eventBus?.emit(
        LanguageChangedEvent(
          languageCode: languageCode,
          cefrLevel: level.label,
        ),
      );
      final updated = await (db.select(db.languageProfiles)
            ..where((t) => t.languageCode.equals(languageCode)))
          .getSingle();
      return Ok<LanguageProfileRecord, EchoError>(_toRecord(updated));
    } catch (e) {
      return Err<LanguageProfileRecord, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to update CEFR level for $languageCode',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<VocabRecognitionPrefs, EchoError>> loadRecognitionPrefs(
    String languageCode,
  ) async {
    try {
      final raw = await db.getSetting('vocab.prefs.$languageCode');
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
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load vocab recognition preferences',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> saveRecognitionPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) async {
    try {
      await db.setSetting(
        'vocab.prefs.$languageCode',
        jsonEncode(prefs.toJson()),
      );
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to save vocab recognition preferences',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<bool, EchoError>> isWordInFlashcards({
    required String languageCode,
    required String lemma,
  }) async {
    try {
      final existing = await (db.select(db.flashcards)
            ..where(
              (t) =>
                  t.languageCode.equals(languageCode) &
                  t.cardType.equals('word') &
                  t.frontText.equals(lemma) &
                  t.status.equals('active'),
            ))
          .getSingleOrNull();
      return Ok<bool, EchoError>(existing != null);
    } catch (e) {
      return Err<bool, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to read word flashcard state',
          cause: e,
        ),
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
      final existing = await (db.select(db.flashcards)
            ..where(
              (t) =>
                  t.languageCode.equals(languageCode) &
                  t.cardType.equals('word') &
                  t.frontText.equals(entry.lemma) &
                  t.status.equals('active'),
            ))
          .getSingleOrNull();
      if (existing != null) {
        return Ok<String, EchoError>(existing.id);
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final id = UuidV7.generate();
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: id,
              languageCode: languageCode,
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
      return Ok<String, EchoError>(id);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to save word flashcard',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<void, EchoError>> deleteWordFromFlashcard({
    required String languageCode,
    required String lemma,
  }) async {
    try {
      await (db.delete(db.flashcards)
            ..where(
              (t) =>
                  t.languageCode.equals(languageCode) &
                  t.cardType.equals('word') &
                  t.frontText.equals(lemma) &
                  t.status.equals('active'),
            ))
          .go();
      return const Ok<void, EchoError>(null);
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '删除单词闪卡失败',
          cause: e,
        ),
      );
    }
  }
}
