import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_playback/engine_playback.dart';

import 'player_models.dart';

/// Collects every subtitle cue from [cues] that intersects the clip range
/// `[startMs, endMs)` using half-open interval semantics (`cue.endMs > startMs`
/// and `cue.startMs < endMs`, plus point cues inside `[startMs, endMs]`),
/// deterministically ordered by `(startMs, endMs, index)` (#132 Part A).
List<ClipTranscriptSegment> collectIntersectingClipSegments({
  required List<PlayerCueItem> cues,
  required int startMs,
  required int endMs,
}) {
  if (cues.isEmpty || endMs <= startMs) {
    return const <ClipTranscriptSegment>[];
  }
  final matches = <PlayerCueItem>[];
  for (final cue in cues) {
    final intersects = cue.endMs > cue.startMs
        ? (cue.endMs > startMs && cue.startMs < endMs)
        : (cue.startMs >= startMs && cue.startMs <= endMs);
    if (!intersects) continue;
    if (cue.text.trim().isEmpty && cue.translation.trim().isEmpty) continue;
    matches.add(cue);
  }
  matches.sort((a, b) {
    final cmpStart = a.startMs.compareTo(b.startMs);
    if (cmpStart != 0) return cmpStart;
    final cmpEnd = a.endMs.compareTo(b.endMs);
    if (cmpEnd != 0) return cmpEnd;
    return a.index.compareTo(b.index);
  });
  return List<ClipTranscriptSegment>.unmodifiable(
    matches.map(
      (cue) => ClipTranscriptSegment(
        startMs: cue.startMs,
        endMs: cue.endMs,
        text: cue.text.trim(),
        translation: cue.translation.trim(),
      ),
    ),
  );
}

/// Builds the default clip title without hard-truncating cue text at 28 chars
/// before database persistence (#132 Part A). Visual ellipsis belongs strictly
/// in UI rendering.
String buildDefaultClipTitle({
  required List<ClipTranscriptSegment> segments,
  String? fallbackText,
}) {
  for (final seg in segments) {
    final text = seg.text.trim();
    if (text.isNotEmpty) return text;
  }
  final fallback = (fallbackText ?? '').trim();
  return fallback.isNotEmpty ? fallback : '精听切片';
}

/// Immutable command capturing the originating study library, resolved media
/// source (including auth headers), active audio track adjustments, and cue
/// text for extracting and atomically committing a clip (#124 §5, #154).
final class CreateClipCommand {
  const CreateClipCommand({
    required this.libraryId,
    required this.mediaId,
    required this.source,
    required this.title,
    required this.startMs,
    required this.endMs,
    required this.transcriptText,
    this.translationText = '',
    this.segments = const <ClipTranscriptSegment>[],
    this.audioTrackId,
    this.delayMs = 0,
    this.gainDb = 0,
    this.preventClipping = true,
    this.expectation,
    this.cancelToken,
    this.onProgress,
  });

  final StudyLibraryId libraryId;
  final String mediaId;
  final MediaSourceHandle source;
  final String title;
  final int startMs;
  final int endMs;
  final String transcriptText;
  final String translationText;
  final List<ClipTranscriptSegment> segments;
  final String? audioTrackId;
  final int delayMs;
  final int gainDb;
  final bool preventClipping;
  final MediaTaskExpectation? expectation;
  final CancelToken? cancelToken;
  final void Function(TaskProgress)? onProgress;
}

/// Callback reporting actual extraction and atomic DB commit durations for
/// performance diagnostics without coupling `feature_player/application` to
/// Flutter UI or concrete loggers (#131).
typedef ClipSaveTimingCallback = void Function({
  required StudyLibraryId libraryId,
  required String mediaId,
  required String sourceScheme,
  required int clipMs,
  required int extractMs,
  required int dbMs,
  required int totalMs,
});

/// Pure-Dart application use case orchestrating clip audio extraction via
/// [AudioExtractionPort] and single-transaction persistence via
/// [LearningRecordPort.saveClipBundleAtomically] (ADR-0007, ADR-0008, #154).
///
/// Guarantees:
/// - Always tags persisted clip/flashcard/dictation rows with the originating
///   [CreateClipCommand.libraryId] (never hardcoding `'en'`).
/// - Forwards the full [MediaSourceHandle] (including WebDAV auth headers),
///   selected audio track, delay, gain, and anti-clipping flag to extraction.
/// - Emits [ClipCreatedEvent] strictly after the atomic transaction commits.
final class ClipUseCase {
  const ClipUseCase({
    required this.audioExtractionPort,
    required this.learningRecords,
    this.eventBus,
    this.nowMs,
    this.onTiming,
  });

  final AudioExtractionPort audioExtractionPort;
  final LearningRecordPort learningRecords;
  final DomainEventBus? eventBus;
  final int Function()? nowMs;
  final ClipSaveTimingCallback? onTiming;

  /// Checks whether a clip with [clipId] already exists in [libraryId] so
  /// crash-recovery commits remain strictly idempotent (#131).
  Future<Result<ClipRecord?, EchoError>> findClipById(
    StudyLibraryId libraryId,
    String clipId,
  ) =>
      learningRecords.getClip(libraryId, clipId);

  /// Validates [command] and extracts audio bytes without writing to SQLite.
  Future<Result<ExtractedAudioClip, EchoError>> extractAudio(
    CreateClipCommand command,
  ) async {
    final trimmedTitle = command.title.trim();
    if (trimmedTitle.isEmpty) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片名称不能为空',
        ),
      );
    }
    final trimmedMediaId = command.mediaId.trim();
    if (trimmedMediaId.isEmpty) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '媒体标识不能为空',
        ),
      );
    }
    if (command.endMs <= command.startMs) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '结束时间必须大于开始时间',
        ),
      );
    }
    if (command.cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '切片保存已取消',
        ),
      );
    }
    final extractRequest = AudioExtractionRequest(
      source: command.source,
      startMs: command.startMs,
      endMs: command.endMs,
      audioTrackId: command.audioTrackId,
      delayMs: command.delayMs,
      gainDb: command.gainDb,
      preventClipping: command.preventClipping,
    );
    final reqValidation = extractRequest.validate();
    if (reqValidation.isErr) {
      return Err<ExtractedAudioClip, EchoError>(reqValidation.errorOrNull!);
    }
    try {
      final extractRes = await audioExtractionPort.extractClip(
        extractRequest,
        cancelToken: command.cancelToken,
        onProgress: command.onProgress,
      );
      if (extractRes.isErr) {
        return Err<ExtractedAudioClip, EchoError>(extractRes.errorOrNull!);
      }
      if (command.cancelToken?.isCancelled ?? false) {
        return const Err<ExtractedAudioClip, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: '切片保存已取消',
          ),
        );
      }
      return extractRes;
    } catch (e) {
      return Err<ExtractedAudioClip, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存精听切片失败',
          cause: e,
        ),
      );
    }
  }

  /// Atomically persists an already-extracted [extracted] audio clip with
  /// optional caller-supplied pre-generated IDs for idempotent recovery (#131).
  Future<Result<AtomicClipCommitResult, EchoError>> commitExtractedClip({
    required StudyLibraryId libraryId,
    required String mediaId,
    required String sourceScheme,
    required String title,
    required int startMs,
    required int endMs,
    required String transcriptText,
    String translationText = '',
    List<ClipTranscriptSegment> segments = const <ClipTranscriptSegment>[],
    required ExtractedAudioClip extracted,
    String? clipId,
    String? cardId,
    String? dictationId,
    MediaTaskExpectation? expectation,
    int extractMs = 0,
    int totalMsOverride = -1,
    int? createdAtMs,
  }) async {
    final trimmedTitle = title.trim();
    final trimmedMediaId = mediaId.trim();
    if (trimmedTitle.isEmpty) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片名称不能为空',
        ),
      );
    }
    if (trimmedMediaId.isEmpty) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '媒体标识不能为空',
        ),
      );
    }
    if (endMs <= startMs) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '结束时间必须大于开始时间',
        ),
      );
    }

    final languageCode = libraryId.value;
    final AtomicClipCommitResult committed;
    final dbSw = Stopwatch()..start();
    var dbMs = 0;
    try {
      final timestamp = createdAtMs ??
          nowMs?.call() ??
          DateTime.now().toUtc().millisecondsSinceEpoch;
      final resolvedClipId =
          (clipId != null && clipId.isNotEmpty) ? clipId : UuidV7.generate();
      final resolvedCardId =
          (cardId != null && cardId.isNotEmpty) ? cardId : UuidV7.generate();
      final resolvedDictationId =
          (dictationId != null && dictationId.isNotEmpty)
              ? dictationId
              : UuidV7.generate();
      final resolved = ClipTranscriptCodec.resolve(
        segments: segments,
        fallbackText: transcriptText,
        fallbackTranslation: translationText,
      );
      final transcript = resolved.text;
      final translation = resolved.translation;
      final encodedTranscriptJson = resolved.json;

      final commitRes = await learningRecords.saveClipBundleAtomically(
        libraryId,
        AtomicClipCommitRequest(
          audioBytes: extracted.m4aBytes,
          mimeType: extracted.mimeType,
          extension: extracted.extension,
          clip: ClipRecord(
            id: resolvedClipId,
            mediaId: trimmedMediaId,
            languageCode: languageCode,
            title: trimmedTitle,
            startMs: startMs,
            endMs: endMs,
            transcriptJson: encodedTranscriptJson,
            audioBlobHash: '',
            createdAt: timestamp,
            updatedAt: timestamp,
          ),
          flashcard: FlashcardRecord(
            id: resolvedCardId,
            languageCode: languageCode,
            cardType: 'clip',
            frontText: trimmedTitle,
            backMeaning: translation.isNotEmpty ? translation : transcript,
            contextSentence: transcript,
            contextTrans: translation,
            mediaId: trimmedMediaId,
            clipId: resolvedClipId,
            timestampMs: startMs,
            audioBlobHash: '',
            dueAt: timestamp,
            updatedAt: timestamp,
          ),
          dictationItem: DictationItemRecord(
            id: resolvedDictationId,
            languageCode: languageCode,
            sourceKind: 'intensive',
            mediaId: trimmedMediaId,
            clipId: resolvedClipId,
            sentenceText: transcript.isNotEmpty ? transcript : trimmedTitle,
            translationText: translation,
            audioBlobHash: '',
            updatedAt: timestamp,
          ),
        ),
        expectation: expectation,
      );
      dbMs = dbSw.elapsedMilliseconds;
      if (commitRes.isErr) {
        return Err<AtomicClipCommitResult, EchoError>(commitRes.errorOrNull!);
      }
      committed = commitRes.valueOrNull!;
    } catch (e) {
      return Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '保存精听切片失败',
          cause: e,
        ),
      );
    }

    onTiming?.call(
      libraryId: libraryId,
      mediaId: trimmedMediaId,
      sourceScheme: sourceScheme,
      clipMs: endMs - startMs,
      extractMs: extractMs,
      dbMs: dbMs,
      totalMs: totalMsOverride >= 0 ? totalMsOverride : (extractMs + dbMs),
    );

    // Emit post-commit outside the storage try/catch so listener issues never
    // misreport an already-committed transaction as a storageError.
    eventBus?.emit(
      ClipCreatedEvent(
        clipId: committed.clip.id,
        mediaId: trimmedMediaId,
        languageCode: languageCode,
      ),
    );
    return Ok<AtomicClipCommitResult, EchoError>(committed);
  }

  Future<Result<AtomicClipCommitResult, EchoError>> createClip(
    CreateClipCommand command,
  ) async {
    final totalSw = Stopwatch()..start();
    final extractSw = Stopwatch()..start();
    final extractRes = await extractAudio(command);
    final extractMs = extractSw.elapsedMilliseconds;
    if (extractRes.isErr) {
      return Err<AtomicClipCommitResult, EchoError>(extractRes.errorOrNull!);
    }
    if (command.cancelToken?.isCancelled ?? false) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '切片保存已取消',
        ),
      );
    }
    return commitExtractedClip(
      libraryId: command.libraryId,
      mediaId: command.mediaId,
      sourceScheme: command.source.scheme.name,
      title: command.title,
      startMs: command.startMs,
      endMs: command.endMs,
      transcriptText: command.transcriptText,
      translationText: command.translationText,
      segments: command.segments,
      extracted: extractRes.valueOrNull!,
      expectation: command.expectation,
      extractMs: extractMs,
      totalMsOverride: totalSw.elapsedMilliseconds,
    );
  }
}
