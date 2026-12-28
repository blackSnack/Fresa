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
  });

  final AudioExtractionPort audioExtractionPort;
  final LearningRecordPort learningRecords;
  final DomainEventBus? eventBus;
  final int Function()? nowMs;

  Future<Result<AtomicClipCommitResult, EchoError>> createClip(
    CreateClipCommand command,
  ) async {
    final trimmedTitle = command.title.trim();
    if (trimmedTitle.isEmpty) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '切片名称不能为空',
        ),
      );
    }
    final trimmedMediaId = command.mediaId.trim();
    if (trimmedMediaId.isEmpty) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '媒体标识不能为空',
        ),
      );
    }
    if (command.endMs <= command.startMs) {
      return const Err<AtomicClipCommitResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '结束时间必须大于开始时间',
        ),
      );
    }
    if (command.cancelToken?.isCancelled ?? false) {
      return const Err<AtomicClipCommitResult, EchoError>(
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
      return Err<AtomicClipCommitResult, EchoError>(
        reqValidation.errorOrNull!,
      );
    }

    final AtomicClipCommitResult committed;
    final String languageCode = command.libraryId.value;
    try {
      print(
        '[DEBUG-131] usecase extract start scheme=${command.source.scheme.name} '
        'range=${command.startMs}..${command.endMs}',
      );
      final extractRes = await audioExtractionPort.extractClip(
        extractRequest,
        cancelToken: command.cancelToken,
        onProgress: command.onProgress,
      );
      print(
        "[DEBUG-131] usecase extract result ok=${extractRes.isOk} "
        "code=${extractRes.isErr ? extractRes.errorOrNull!.code.name : 'ok'}",
      );
      if (extractRes.isErr) {
        return Err<AtomicClipCommitResult, EchoError>(
          extractRes.errorOrNull!,
        );
      }
      if (command.cancelToken?.isCancelled ?? false) {
        return const Err<AtomicClipCommitResult, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: '切片保存已取消',
          ),
        );
      }

      final extracted = extractRes.valueOrNull!;
      final timestamp =
          nowMs?.call() ?? DateTime.now().toUtc().millisecondsSinceEpoch;
      final clipId = UuidV7.generate();
      final cardId = UuidV7.generate();
      final dictationId = UuidV7.generate();
      final resolved = ClipTranscriptCodec.resolve(
        segments: command.segments,
        fallbackText: command.transcriptText,
        fallbackTranslation: command.translationText,
      );
      final transcript = resolved.text;
      final translation = resolved.translation;
      final encodedTranscriptJson = resolved.json;

      final commitRes = await learningRecords.saveClipBundleAtomically(
        command.libraryId,
        AtomicClipCommitRequest(
          audioBytes: extracted.m4aBytes,
          mimeType: extracted.mimeType,
          extension: extracted.extension,
          clip: ClipRecord(
            id: clipId,
            mediaId: trimmedMediaId,
            languageCode: languageCode,
            title: trimmedTitle,
            startMs: command.startMs,
            endMs: command.endMs,
            transcriptJson: encodedTranscriptJson,
            audioBlobHash: '',
            createdAt: timestamp,
            updatedAt: timestamp,
          ),
          flashcard: FlashcardRecord(
            id: cardId,
            languageCode: languageCode,
            cardType: 'clip',
            frontText: trimmedTitle,
            backMeaning: translation.isNotEmpty ? translation : transcript,
            contextSentence: transcript,
            contextTrans: translation,
            mediaId: trimmedMediaId,
            clipId: clipId,
            timestampMs: command.startMs,
            audioBlobHash: '',
            dueAt: timestamp,
            updatedAt: timestamp,
          ),
          dictationItem: DictationItemRecord(
            id: dictationId,
            languageCode: languageCode,
            sourceKind: 'intensive',
            mediaId: trimmedMediaId,
            clipId: clipId,
            sentenceText: transcript.isNotEmpty ? transcript : trimmedTitle,
            translationText: translation,
            audioBlobHash: '',
            updatedAt: timestamp,
          ),
        ),
        expectation: command.expectation,
      );
      print(
        "[DEBUG-131] usecase commit result ok=${commitRes.isOk} "
        "code=${commitRes.isErr ? commitRes.errorOrNull!.code.name : 'ok'}",
      );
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
}
