import 'package:core_foundation/core_foundation.dart';

/// Pure-Dart port orchestrating M4A clip extraction, CAS deduplication, and
/// atomic persistence across `clips`, `flashcards` (`clip`), and
/// `dictation_items`, emitting [ClipCreatedEvent] (ADR-0007).
///
/// Concrete SQLite/Drift implementation lives strictly in `adapter_storage`.
abstract interface class ClipRepository {
  Future<Result<ClipRecord, EchoError>> createClip({
    required String mediaId,
    required String sourceUri,
    required String languageCode,
    required String title,
    required int startMs,
    required int endMs,
    required String transcriptText,
    String translationText = '',
    List<ClipTranscriptSegment> segments = const <ClipTranscriptSegment>[],
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    bool preventClipping = true,
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  });
}
