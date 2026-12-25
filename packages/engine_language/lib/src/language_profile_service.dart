import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';

import 'language_models.dart';
import 'language_pack.dart';

/// Persists isolated `language_profiles`, per-language [VocabRecognitionPrefs],
/// and manual `word` flashcards in [EchoDatabase].
final class LanguageProfileService {
  LanguageProfileService({
    required this.db,
    this.eventBus,
  });

  final EchoDatabase db;
  final DomainEventBus? eventBus;

  /// Loads or initializes the isolated profile for [languageCode] using that
  /// language pack's lowest starting level (e.g. CEFR `A1` per D3).
  Future<Result<LanguageProfile, EchoError>> loadProfile(
    String languageCode,
  ) async {
    try {
      final existing = await (db.select(db.languageProfiles)
            ..where((t) => t.languageCode.equals(languageCode)))
          .getSingleOrNull();
      if (existing != null) {
        return Ok<LanguageProfile, EchoError>(existing);
      }

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final isEn = languageCode == 'en';
      final startCefr = BaseLanguagePacks.byCode(languageCode)
              ?.startingLevel
              .cefrLevel
              .label ??
          CefrLevel.a1.label;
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
      return Ok<LanguageProfile, EchoError>(created);
    } catch (e) {
      return Err<LanguageProfile, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to load language profile for $languageCode',
          cause: e,
        ),
      );
    }
  }

  /// Updates the active CEFR threshold for [languageCode] and emits [LanguageChangedEvent].
  Future<Result<LanguageProfile, EchoError>> updateCefrLevel(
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
      return Ok<LanguageProfile, EchoError>(updated);
    } catch (e) {
      return Err<LanguageProfile, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed to update CEFR level for $languageCode',
          cause: e,
        ),
      );
    }
  }

  /// Loads per-language recognition switches (`autoAddToFlashcards` defaults OFF).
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

  /// Saves per-language recognition switches cleanly in `app_settings`.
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

  /// Whether [lemma] already has an active `word` flashcard for [languageCode].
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

  /// Explicitly saves a tapped word as a `word` flashcard in [EchoDatabase].
  /// Returns card ID; reuses existing active `word` card if already collected.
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

  /// Removes an active word flashcard by lemma so mobile/desktop word tools
  /// can offer a symmetric add/remove action.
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
