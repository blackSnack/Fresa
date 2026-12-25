import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'audio_subtitle_aligner.dart';
import 'subtitle_snapshot_port.dart';

/// Pure-Dart port managing subtitle bindings, normalized cue payloads,
/// non-destructive `subtitle_patches`, offsets, timeline maps, and FTS5.
///
/// Concrete SQLite/Drift implementation lives strictly in `adapter_storage`.
abstract interface class SubtitleRepository implements SubtitleSnapshotPort {
  Future<Result<AlignedSubtitleTrack, EchoError>> bindLocalSubtitle({
    required String mediaId,
    required SubtitleSlot slot,
    required String languageCode,
    required Uint8List bytes,
    String? fileName,
    bool splitBilingual = false,
    String secondaryLanguageCode = 'und',
    SubtitleOriginType originType = SubtitleOriginType.localFile,
  });

  Future<Result<AlignedSubtitleTrack, EchoError>> updateTrackOffset({
    required String mediaId,
    required SubtitleSlot slot,
    required int offsetMs,
  });

  Future<Result<AlignedSubtitleTrack, EchoError>> updateSecondaryOffset({
    required String mediaId,
    required int offsetMs,
  });

  Future<
      Result<
          ({
            AlignedSubtitleTrack track,
            int appliedOffsetMs,
            int segmentCount,
            double scale,
            double confidence,
            bool isReliable,
          }),
          EchoError>> autoAlignTrackWithAudio({
    required String mediaId,
    required SubtitleSlot slot,
    required AudioSpeechEnvelope envelope,
    int maxShiftMs = 120000,
    CancelToken? cancelToken,
  });

  Future<Result<({AlignedSubtitleTrack track, int appliedOffsetMs}), EchoError>>
      autoAlignSecondaryTrack(String mediaId);

  Future<Result<List<SubtitleTrackCandidate>, EchoError>> listSlotCandidates({
    required String mediaId,
    required SubtitleSlot slot,
  });

  Future<Result<AlignedSubtitleTrack, EchoError>> activateSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  });

  Future<Result<AlignedSubtitleTrack, EchoError>> deactivateSlot({
    required String mediaId,
    required SubtitleSlot slot,
  });

  Future<Result<AlignedSubtitleTrack, EchoError>> removeSlotCandidate({
    required String mediaId,
    required SubtitleSlot slot,
    required String candidateId,
  });

  Future<
      Result<
          ({
            String? bindingId,
            String? languageCode,
            String? fileBlobHash,
            List<ParsedSubtitleCue> cues,
          }),
          EchoError>> loadPrimaryBindingInfo(String mediaId);

  Future<Result<List<ParsedSubtitleCue>?, EchoError>>
      loadCachedSmartTranslation({
    required String primaryBlobHash,
    required String targetLanguageCode,
  });

  Future<Result<AlignedSubtitleTrack, EchoError>> bindSmartTranslationTrack({
    required String mediaId,
    required String primaryBlobHash,
    required String targetLanguageCode,
    required List<ParsedSubtitleCue> translatedCues,
  });

  Future<Result<AlignedSubtitleTrack, EchoError>> loadAlignedTrack(
    String mediaId, {
    StudyLibraryId? libraryId,
  });
}
