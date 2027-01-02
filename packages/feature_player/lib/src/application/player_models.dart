import 'package:core_foundation/core_foundation.dart'
    show PlayerEpisodeSummary, SubtitleLanguageMatchStatus;

export 'package:core_foundation/core_foundation.dart'
    show PlayerEpisodeSummary, SubtitleLanguageMatchStatus;

/// Minimal subtitle cue representation rendered inside [IntensivePlayerView].
final class PlayerCueItem {
  const PlayerCueItem({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.translation = '',
    this.grammar,
  });

  final int index;
  final int startMs;
  final int endMs;
  final String text;
  final String translation;

  /// Optional AI/editor commentary shown by the sentence study grammar tab.
  final String? grammar;
}

/// Frozen 3-state subtitle presentation mode (DEC-04).
enum PlayerSubtitleDisplayMode {
  bilingual('双语'),
  targetOnly('仅学习语'),
  blind('盲听');

  const PlayerSubtitleDisplayMode(this.label);
  final String label;

  PlayerSubtitleDisplayMode next() => switch (this) {
        PlayerSubtitleDisplayMode.bilingual =>
          PlayerSubtitleDisplayMode.targetOnly,
        PlayerSubtitleDisplayMode.targetOnly => PlayerSubtitleDisplayMode.blind,
        PlayerSubtitleDisplayMode.blind => PlayerSubtitleDisplayMode.bilingual,
      };
}

/// Returns the cue that is valid at [positionMs].
///
/// Subtitle files can contain overlapping cues. In that case the cue that
/// started most recently is the one the player should present. The fallback
/// selection keeps the player deterministic while it is between cues: it uses
/// the next cue, or the cue with the latest start after the final cue.
int resolvePlayerCueIndexAtPosition(
  List<PlayerCueItem> cues,
  int positionMs,
) {
  if (cues.isEmpty) return 0;

  var containingIndex = -1;
  var containingStart = -1;
  for (var index = 0; index < cues.length; index++) {
    final cue = cues[index];
    if (positionMs >= cue.startMs && positionMs <= cue.endMs) {
      if (containingIndex < 0 ||
          cue.startMs > containingStart ||
          (cue.startMs == containingStart && index > containingIndex)) {
        containingIndex = index;
        containingStart = cue.startMs;
      }
    }
  }
  if (containingIndex >= 0) return containingIndex;

  var nextIndex = -1;
  var nextStart = 0;
  for (var index = 0; index < cues.length; index++) {
    final start = cues[index].startMs;
    if (start >= positionMs &&
        (nextIndex < 0 ||
            start < nextStart ||
            (start == nextStart && index < nextIndex))) {
      nextIndex = index;
      nextStart = start;
    }
  }
  if (nextIndex >= 0) return nextIndex;

  var latestIndex = 0;
  for (var index = 1; index < cues.length; index++) {
    final cue = cues[index];
    final latest = cues[latestIndex];
    if (cue.startMs > latest.startMs ||
        (cue.startMs == latest.startMs && index > latestIndex)) {
      latestIndex = index;
    }
  }
  return latestIndex;
}

/// Input launch payload when opening a media item in [IntensivePlayerView].
final class PlayerLaunchRequest {
  const PlayerLaunchRequest({
    required this.mediaId,
    required this.title,
    required this.sourceScheme,
    required this.sourceUri,
    required this.cues,
    this.initialPositionMs = 0,
    this.primaryLanguageCode,
    this.primaryTrackBindingId,
    this.effectiveSubtitleDigest,
    this.primarySlotLabel = '未绑定主字幕',
    this.secondarySlotLabel = '未绑定副字幕',
    this.secondaryOffsetMs = 0,
    this.primaryLanguageMatchStatus = SubtitleLanguageMatchStatus.unknown,
    this.httpHeaders,
    this.containerId,
    this.skipIntroMs = 0,
    this.skipOutroMs = 0,
    this.nextEpisodeId,
    this.autoAdvanceFromPreviousOutro = false,
    this.autoPlayOnOpen = false,
    this.seriesTitle,
    this.seriesEpisodes = const <PlayerEpisodeSummary>[],
  });

  final String mediaId;
  final String title;
  final String sourceScheme;
  final String sourceUri;
  final List<PlayerCueItem> cues;
  final int initialPositionMs;
  final String? primaryLanguageCode;
  final String? primaryTrackBindingId;
  final String? effectiveSubtitleDigest;
  final String primarySlotLabel;
  final String secondarySlotLabel;
  final int secondaryOffsetMs;
  final SubtitleLanguageMatchStatus primaryLanguageMatchStatus;
  final Map<String, String>? httpHeaders;
  final String? containerId;
  final int skipIntroMs;
  final int skipOutroMs;
  final String? nextEpisodeId;
  final bool autoAdvanceFromPreviousOutro;
  final bool autoPlayOnOpen;
  final String? seriesTitle;
  final List<PlayerEpisodeSummary> seriesEpisodes;

  bool get isPrimaryLanguageMismatch =>
      primaryLanguageMatchStatus == SubtitleLanguageMatchStatus.mismatch;
  bool get isSeriesEpisode => containerId != null && containerId!.isNotEmpty;
  bool get hasNextEpisode => nextEpisodeId != null && nextEpisodeId!.isNotEmpty;
  bool get canSelectEpisodes => isSeriesEpisode && seriesEpisodes.length >= 2;

  /// 1-based position of [mediaId] inside [seriesEpisodes], or 1 as fallback.
  int get currentEpisodeIndex1Based {
    final idx = seriesEpisodes.indexWhere((ep) => ep.id == mediaId);
    return idx >= 0 ? idx + 1 : 1;
  }

  static bool _episodesEqual(
    List<PlayerEpisodeSummary> a,
    List<PlayerEpisodeSummary> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  String get playableUri {
    if (sourceScheme == 'asset') {
      final clean =
          sourceUri.startsWith('/') ? sourceUri.substring(1) : sourceUri;
      return 'asset:///$clean';
    }
    return sourceUri;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlayerLaunchRequest &&
          runtimeType == other.runtimeType &&
          mediaId == other.mediaId &&
          sourceUri == other.sourceUri &&
          initialPositionMs == other.initialPositionMs &&
          primaryLanguageCode == other.primaryLanguageCode &&
          primaryTrackBindingId == other.primaryTrackBindingId &&
          effectiveSubtitleDigest == other.effectiveSubtitleDigest &&
          primarySlotLabel == other.primarySlotLabel &&
          secondarySlotLabel == other.secondarySlotLabel &&
          secondaryOffsetMs == other.secondaryOffsetMs &&
          primaryLanguageMatchStatus == other.primaryLanguageMatchStatus &&
          containerId == other.containerId &&
          skipIntroMs == other.skipIntroMs &&
          skipOutroMs == other.skipOutroMs &&
          nextEpisodeId == other.nextEpisodeId &&
          autoAdvanceFromPreviousOutro == other.autoAdvanceFromPreviousOutro &&
          autoPlayOnOpen == other.autoPlayOnOpen &&
          seriesTitle == other.seriesTitle &&
          _episodesEqual(seriesEpisodes, other.seriesEpisodes);

  @override
  int get hashCode => Object.hash(
        mediaId,
        sourceUri,
        initialPositionMs,
        primaryLanguageCode,
        primaryTrackBindingId,
        effectiveSubtitleDigest,
        primarySlotLabel,
        secondarySlotLabel,
        secondaryOffsetMs,
        primaryLanguageMatchStatus,
        containerId,
        skipIntroMs,
        skipOutroMs,
        nextEpisodeId,
        autoAdvanceFromPreviousOutro,
        autoPlayOnOpen,
        seriesTitle,
        Object.hashAll(seriesEpisodes),
      );
}
