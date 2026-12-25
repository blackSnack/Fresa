import 'package:core_foundation/core_foundation.dart';

/// Pure-Dart port managing isolated `language_profiles`, per-language
/// [VocabRecognitionPrefs], and manual `word` flashcards (ADR-0007).
///
/// Concrete SQLite/Drift implementations live strictly in `adapter_storage`.
abstract interface class LanguageProfileService {
  /// Loads or initializes the isolated profile for [languageCode] using that
  /// language pack's lowest starting level (e.g. CEFR `A1` per D3).
  Future<Result<LanguageProfileRecord, EchoError>> loadProfile(
    String languageCode,
  );

  /// Updates the active CEFR threshold for [languageCode] and emits
  /// [LanguageChangedEvent].
  Future<Result<LanguageProfileRecord, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  );

  /// Loads per-language recognition switches (`autoAddToFlashcards` defaults OFF).
  Future<Result<VocabRecognitionPrefs, EchoError>> loadRecognitionPrefs(
    String languageCode,
  );

  /// Saves per-language recognition switches.
  Future<Result<void, EchoError>> saveRecognitionPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  );

  /// Whether [lemma] already has an active `word` flashcard for [languageCode].
  Future<Result<bool, EchoError>> isWordInFlashcards({
    required String languageCode,
    required String lemma,
  });

  /// Explicitly saves a tapped word as a `word` flashcard; reuses an existing
  /// active `word` card if already collected.
  Future<Result<String, EchoError>> saveWordToFlashcard({
    required String languageCode,
    required DictEntry entry,
    String? contextSentence,
    String? contextTrans,
    String? mediaId,
    int? timestampMs,
  });

  /// Removes an active word flashcard by lemma.
  Future<Result<void, EchoError>> deleteWordFromFlashcard({
    required String languageCode,
    required String lemma,
  });
}
