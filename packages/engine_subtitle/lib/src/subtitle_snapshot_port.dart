import 'dart:convert';
import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';

import 'audio_subtitle_aligner.dart';
import 'dual_track_aligner.dart';
import 'subtitle_normalizer.dart';
import 'subtitle_segmenter.dart';

export 'package:core_foundation/core_foundation.dart'
    show SubtitleLanguageMatchStatus;

const Map<String, String> _baseLanguageAliases = <String, String>{
  'en': 'en',
  'eng': 'en',
  'english': 'en',
  'es': 'es',
  'spa': 'es',
  'espanol': 'es',
  'spanish': 'es',
  'ja': 'ja',
  'jpn': 'ja',
  'japanese': 'ja',
  'zh': 'zh',
  'zho': 'zh',
  'chi': 'zh',
  'cmn': 'zh',
  'yue': 'zh',
  'chs': 'zh',
  'cht': 'zh',
  'chinese': 'zh',
  'ko': 'ko',
  'kor': 'ko',
  'korean': 'ko',
};

String? _canonicalizeLanguageCode(String? raw) {
  if (raw == null) return null;
  final normalized = raw.trim().toLowerCase().replaceAll('_', '-');
  if (normalized.isEmpty || normalized == 'und' || normalized == 'unknown') {
    return null;
  }
  final direct = _baseLanguageAliases[normalized];
  if (direct != null) return direct;
  final primary = normalized.split('-').first;
  if (primary.isEmpty || primary == 'und' || primary == 'unknown') {
    return null;
  }
  final aliased = _baseLanguageAliases[primary];
  if (aliased != null) return aliased;
  final parsed = LanguageTag.parse(normalized);
  if (parsed.isOk) {
    final tag = parsed.valueOrNull!;
    return tag.isUndetermined ? null : tag.primarySubtag;
  }
  return primary;
}

/// Evaluates whether [primaryLanguageCode] matches [libraryId] without ever
/// guessing `'en'` or `'zh'` when metadata is absent or `'und'`.
SubtitleLanguageMatchStatus evaluateSubtitleLanguageMatch({
  required StudyLibraryId libraryId,
  required String? primaryLanguageCode,
}) {
  final canonicalPrimary = _canonicalizeLanguageCode(primaryLanguageCode);
  if (canonicalPrimary == null) {
    return SubtitleLanguageMatchStatus.unknown;
  }
  final canonicalLibrary =
      _canonicalizeLanguageCode(libraryId.value) ?? libraryId.value;
  return canonicalPrimary == canonicalLibrary
      ? SubtitleLanguageMatchStatus.matched
      : SubtitleLanguageMatchStatus.mismatch;
}

/// Non-destructive single-cue patch anchored strictly to the raw original
/// subtitle [cueIndex] and raw timestamps *before* `SubtitleTimelineMap` and
/// track `offsetMs`.
final class SubtitleCuePatchRecord {
  const SubtitleCuePatchRecord({
    required this.cueIndex,
    this.startMs,
    this.endMs,
    this.editedText,
    this.editedTrans,
  });

  final int cueIndex;
  final int? startMs;
  final int? endMs;
  final String? editedText;
  final String? editedTrans;
}

/// Raw binding, payload cues, timeline map, and patches read from library
/// storage before Steps ②–⑤ execute.
final class RawSubtitleTrackData {
  const RawSubtitleTrackData({
    required this.bindingId,
    required this.languageCode,
    required this.originType,
    required this.rawCues,
    this.offsetMs = 0,
    this.timelineMap,
    this.patches = const <SubtitleCuePatchRecord>[],
  });

  final String bindingId;
  final String languageCode;
  final String originType;
  final int offsetMs;
  final SubtitleTimelineMap? timelineMap;
  final List<ParsedSubtitleCue> rawCues;
  final List<SubtitleCuePatchRecord> patches;
}

/// Segmented display cue emitted by Step ⑤ of [SubtitleSnapshotPort], carrying
/// sorted unique [sourceCueIndices] back to the original raw cue indices.
final class EffectiveSubtitleCue {
  EffectiveSubtitleCue({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.translation = '',
    List<int> sourceCueIndices = const <int>[],
  }) : sourceCueIndices = List<int>.unmodifiable(sourceCueIndices);

  final int index;
  final int startMs;
  final int endMs;
  final String text;
  final String translation;
  final List<int> sourceCueIndices;

  EffectiveSubtitleCue copyWith({
    int? index,
    int? startMs,
    int? endMs,
    String? text,
    String? translation,
    List<int>? sourceCueIndices,
  }) {
    return EffectiveSubtitleCue(
      index: index ?? this.index,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      text: text ?? this.text,
      translation: translation ?? this.translation,
      sourceCueIndices: sourceCueIndices ?? this.sourceCueIndices,
    );
  }

  ParsedSubtitleCue toParsedCue() => ParsedSubtitleCue(
        index: index,
        startMs: startMs,
        endMs: endMs,
        text: text,
        translation: translation,
      );
}

/// Single authoritative effective subtitle snapshot shared by all 5 consumers
/// (normal player, fullscreen player, single-cue study, magnetic clipper, and
/// fullscreen dictation).
final class EffectiveSubtitleSnapshot {
  EffectiveSubtitleSnapshot({
    required this.libraryId,
    required this.mediaId,
    required this.cefrLevel,
    required List<EffectiveSubtitleCue> cues,
    required List<ParsedSubtitleCue> alignedCues,
    required this.primaryLanguageMatchStatus,
    this.primaryBindingId,
    this.primaryLanguageCode,
    this.primaryOriginType,
    this.primaryOffsetMs = 0,
    this.primarySegmentCount = 1,
    this.primaryScale = 1.0,
    List<ParsedSubtitleCue> primaryRawCues = const <ParsedSubtitleCue>[],
    this.secondaryBindingId,
    this.secondaryLanguageCode,
    this.secondaryOriginType,
    this.secondaryOffsetMs = 0,
    this.secondarySegmentCount = 1,
    this.secondaryScale = 1.0,
    List<ParsedSubtitleCue> secondaryRawCues = const <ParsedSubtitleCue>[],
  })  : cues = List<EffectiveSubtitleCue>.unmodifiable(cues),
        alignedCues = List<ParsedSubtitleCue>.unmodifiable(alignedCues),
        primaryRawCues = List<ParsedSubtitleCue>.unmodifiable(primaryRawCues),
        secondaryRawCues =
            List<ParsedSubtitleCue>.unmodifiable(secondaryRawCues);

  final StudyLibraryId libraryId;
  final String mediaId;
  final String cefrLevel;

  /// Step ⑤ output (segmented, monotonic, non-overlapping, with back-pointers).
  final List<EffectiveSubtitleCue> cues;

  /// Step ④ output (unsegmented aligned cues retaining secondary-only tracks).
  final List<ParsedSubtitleCue> alignedCues;

  final String? primaryBindingId;
  final String? primaryLanguageCode;
  final String? primaryOriginType;
  final int primaryOffsetMs;
  final int primarySegmentCount;
  final double primaryScale;
  final List<ParsedSubtitleCue> primaryRawCues;

  final String? secondaryBindingId;
  final String? secondaryLanguageCode;
  final String? secondaryOriginType;
  final int secondaryOffsetMs;
  final int secondarySegmentCount;
  final double secondaryScale;
  final List<ParsedSubtitleCue> secondaryRawCues;

  final SubtitleLanguageMatchStatus primaryLanguageMatchStatus;

  bool get isPrimaryLanguageMismatch =>
      primaryLanguageMatchStatus == SubtitleLanguageMatchStatus.mismatch;

  bool get isStudyAnalysisPaused => isPrimaryLanguageMismatch;

  bool get isSecondaryOnly =>
      primaryBindingId == null && secondaryBindingId != null;

  String get primarySlotLabel => _slotLabel(
        prefix: '主字幕',
        emptyLabel: '未绑定主字幕',
        bindingId: primaryBindingId,
        languageCode: primaryLanguageCode,
      );

  String get secondarySlotLabel => _slotLabel(
        prefix: '副字幕',
        emptyLabel: '未绑定副字幕',
        bindingId: secondaryBindingId,
        languageCode: secondaryLanguageCode,
      );

  AlignedSubtitleTrack toAlignedTrack() => AlignedSubtitleTrack(
        mediaId: mediaId,
        cues: alignedCues,
        primaryBindingId: primaryBindingId,
        primaryLanguageCode: primaryLanguageCode,
        primaryOriginType: primaryOriginType,
        primaryOffsetMs: primaryOffsetMs,
        primarySegmentCount: primarySegmentCount,
        primaryScale: primaryScale,
        primaryRawCues: primaryRawCues,
        secondaryBindingId: secondaryBindingId,
        secondaryLanguageCode: secondaryLanguageCode,
        secondaryOriginType: secondaryOriginType,
        secondaryOffsetMs: secondaryOffsetMs,
        secondarySegmentCount: secondarySegmentCount,
        secondaryScale: secondaryScale,
        secondaryRawCues: secondaryRawCues,
      );

  static String _slotLabel({
    required String prefix,
    required String emptyLabel,
    required String? bindingId,
    required String? languageCode,
  }) {
    if (bindingId == null || bindingId.trim().isEmpty) {
      return emptyLabel;
    }
    final canonical = _canonicalizeLanguageCode(languageCode);
    final trimmed = languageCode?.trim() ?? '';
    if (canonical == null || trimmed.isEmpty) {
      return '$prefix · 未知语种';
    }
    return '$prefix · $trimmed';
  }
}

/// Pure-Dart authoritative port for loading the single effective subtitle
/// snapshot and saving raw-index non-destructive cue patches (ADR-0007, #153).
abstract interface class SubtitleSnapshotPort {
  /// Executes the fixed 5-step pipeline for ([libraryId], [mediaId]).
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  });

  /// Persists a non-destructive patch bound strictly to raw cue [cueIndex] and
  /// raw pre-`offsetMs` / pre-`SubtitleTimelineMap` timestamps.
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  });
}

/// Computes a deterministic, collision-free SHA-256 hex digest of the effective
/// primary subtitle track state in [snapshot] for use in the 6-tuple
/// `SubtitleRevision` fingerprint (ADR-0009).
///
/// Intentionally excludes secondary-track translations and raw `cefrLevel`
/// metadata so unrelated secondary edits never invalidate primary blind-gloss
/// snapshots; segmentation changes are captured via the effective cue list.
/// Returns `null` when no primary subtitle track is bound.
String? computeEffectiveSubtitleDigest(EffectiveSubtitleSnapshot snapshot) {
  final bindingId = snapshot.primaryBindingId?.trim();
  if (bindingId == null || bindingId.isEmpty) {
    return null;
  }

  final buffer = StringBuffer();
  void writeField(String value) {
    final byteLen = utf8.encode(value).length;
    buffer
      ..write(byteLen)
      ..write(':')
      ..write(value)
      ..write('|');
  }

  final normalizedScale = snapshot.primaryScale.isFinite
      ? (snapshot.primaryScale == 0.0 ? 0.0 : snapshot.primaryScale)
          .toStringAsFixed(6)
      : snapshot.primaryScale.toString();

  writeField('v1');
  writeField(snapshot.libraryId.value);
  writeField(snapshot.mediaId);
  writeField(bindingId);
  writeField(snapshot.primaryLanguageCode ?? '');
  writeField(snapshot.primaryOriginType ?? '');
  writeField(snapshot.primaryOffsetMs.toString());
  writeField(snapshot.primarySegmentCount.toString());
  writeField(normalizedScale);
  writeField(snapshot.cues.length.toString());

  for (final cue in snapshot.cues) {
    writeField(cue.index.toString());
    writeField(cue.startMs.toString());
    writeField(cue.endMs.toString());
    writeField(cue.text);
    writeField(cue.sourceCueIndices.join(','));
  }

  return sha256.convert(utf8.encode(buffer.toString())).toString();
}

/// Validates a non-destructive cue patch's raw bounds before persisting.
Result<void, EchoError> validateCuePatchInput({
  required int cueIndex,
  int? startMs,
  int? endMs,
  ParsedSubtitleCue? rawCue,
  bool requireRawCue = false,
}) {
  if (cueIndex < 0) {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '字幕句索引不能为负数',
      ),
    );
  }
  if (requireRawCue && rawCue == null) {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '目标字幕句不存在',
      ),
    );
  }
  if (startMs != null && startMs < 0) {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '字幕开始时间不能为负数',
      ),
    );
  }
  if (endMs != null && endMs < 0) {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '字幕结束时间不能为负数',
      ),
    );
  }
  final effectiveStart = startMs ?? rawCue?.startMs;
  final effectiveEnd = endMs ?? rawCue?.endMs;
  if (effectiveStart != null &&
      effectiveEnd != null &&
      effectiveEnd < effectiveStart) {
    return const Err<void, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '字幕结束时间不能早于开始时间',
      ),
    );
  }
  return const Ok<void, EchoError>(null);
}

({
  List<ParsedSubtitleCue> cues,
  Set<int> patchedTranslationIndices,
}) _cleanAndPatchRawCues(RawSubtitleTrackData? track) {
  if (track == null || track.rawCues.isEmpty) {
    return (
      cues: const <ParsedSubtitleCue>[],
      patchedTranslationIndices: const <int>{},
    );
  }

  final patchByIndex = <int, SubtitleCuePatchRecord>{
    for (final patch in track.patches) patch.cueIndex: patch,
  };
  final patchedTrans = <int>{};
  final out = <ParsedSubtitleCue>[];

  for (final raw in track.rawCues) {
    // Step ① defensive clean preserving raw index and timestamps.
    final cleanedText = SubtitleNormalizer.cleanText(raw.text);
    final cleanedTrans = raw.translation.isEmpty
        ? ''
        : SubtitleNormalizer.cleanText(raw.translation);
    var cue = raw.copyWith(
      text: cleanedText,
      translation: cleanedTrans,
    );

    // Step ② apply non-destructive patch by raw cueIndex BEFORE timeline map / offsetMs.
    final patch = patchByIndex[raw.index];
    if (patch != null) {
      final nextStart =
          patch.startMs != null ? math.max<int>(0, patch.startMs!) : cue.startMs;
      final rawNextEnd =
          patch.endMs != null ? math.max<int>(0, patch.endMs!) : cue.endMs;
      final nextEnd = math.max<int>(nextStart, rawNextEnd);
      cue = cue.copyWith(
        startMs: nextStart,
        endMs: nextEnd,
        text: patch.editedText ?? cue.text,
        translation: patch.editedTrans ?? cue.translation,
      );
      if (patch.editedTrans != null) {
        patchedTrans.add(raw.index);
      }
    }
    out.add(cue);
  }

  return (
    cues: out,
    patchedTranslationIndices: patchedTrans,
  );
}

/// Runs the canonical 5-step subtitle snapshot pipeline:
/// ① raw cues from library storage ->
/// ② non-destructive patches bound to raw cue indices & pre-offset timestamps ->
/// ③ `SubtitleTimelineMap` & track `offsetMs` ->
/// ④ `DualTrackAligner` retaining secondary-only cues ->
/// ⑤ `SubtitleSegmenter` carrying `sourceCueIndices` back to raw cue indices.
EffectiveSubtitleSnapshot buildEffectiveSubtitleSnapshot({
  required StudyLibraryId libraryId,
  required String mediaId,
  required String cefrLevel,
  required RawSubtitleTrackData? primary,
  required RawSubtitleTrackData? secondary,
}) {
  // Steps ①–②.
  final patchedPrimary = _cleanAndPatchRawCues(primary);
  final patchedSecondary = _cleanAndPatchRawCues(secondary);

  // Step ③: apply non-destructive timeline maps (offsets applied in alignWithSources).
  final mappedPrimary = primary?.timelineMap != null
      ? primary!.timelineMap!.apply(patchedPrimary.cues)
      : patchedPrimary.cues;
  final mappedSecondary = secondary?.timelineMap != null
      ? secondary!.timelineMap!.apply(patchedSecondary.cues)
      : patchedSecondary.cues;

  // Step ④: dual-track alignment retaining secondary-only cues and raw indices.
  final alignedWithSources = DualTrackAligner.alignWithSources(
    primary: mappedPrimary,
    secondary: mappedSecondary,
    primaryOffsetMs: primary?.offsetMs ?? 0,
    secondaryOffsetMs: secondary?.offsetMs ?? 0,
    preservePrimaryTranslationRawIndices:
        patchedPrimary.patchedTranslationIndices,
  );

  // Step ⑤: CEFR-aware segmentation preserving back-references to raw indices.
  final segmented = SubtitleSegmenter.segmentWithSources(
    alignedWithSources.cues,
    cefrLevel: cefrLevel,
    sourceCueIndicesByCue: alignedWithSources.sourceCueIndices,
  );

  final matchStatus = evaluateSubtitleLanguageMatch(
    libraryId: libraryId,
    primaryLanguageCode: primary?.languageCode,
  );

  return EffectiveSubtitleSnapshot(
    libraryId: libraryId,
    mediaId: mediaId,
    cefrLevel: cefrLevel,
    cues: segmented,
    alignedCues: alignedWithSources.cues,
    primaryLanguageMatchStatus: matchStatus,
    primaryBindingId: primary?.bindingId,
    primaryLanguageCode: primary?.languageCode,
    primaryOriginType: primary?.originType,
    primaryOffsetMs: primary?.offsetMs ?? 0,
    primarySegmentCount: primary?.timelineMap?.segments.length ?? 1,
    primaryScale: primary?.timelineMap?.scale ?? 1.0,
    primaryRawCues: primary?.rawCues ?? const <ParsedSubtitleCue>[],
    secondaryBindingId: secondary?.bindingId,
    secondaryLanguageCode: secondary?.languageCode,
    secondaryOriginType: secondary?.originType,
    secondaryOffsetMs: secondary?.offsetMs ?? 0,
    secondarySegmentCount: secondary?.timelineMap?.segments.length ?? 1,
    secondaryScale: secondary?.timelineMap?.scale ?? 1.0,
    secondaryRawCues: secondary?.rawCues ?? const <ParsedSubtitleCue>[],
  );
}
