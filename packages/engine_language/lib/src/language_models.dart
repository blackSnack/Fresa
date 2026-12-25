import 'package:core_foundation/core_foundation.dart';

export 'package:core_foundation/core_foundation.dart'
    show
        AnalyzedToken,
        CefrLevel,
        DictEntry,
        PronunciationAccent,
        VocabRecognitionPrefs;

/// Platform-agnostic TTS interface invoked for offline `UK`/`US` pronunciation.
abstract interface class PronunciationSpeaker {
  Future<Result<void, EchoError>> speak(
    String text, {
    required PronunciationAccent accent,
  });

  Future<void> stop();
}

/// Deterministic test/stub speaker recording spoken words and requested accents.
final class FakePronunciationSpeaker implements PronunciationSpeaker {
  final List<({String text, PronunciationAccent accent})> spoken =
      <({String text, PronunciationAccent accent})>[];
  bool stopped = false;

  @override
  Future<Result<void, EchoError>> speak(
    String text, {
    required PronunciationAccent accent,
  }) async {
    stopped = false;
    spoken.add((text: text, accent: accent));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }
}
