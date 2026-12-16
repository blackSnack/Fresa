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
    this.primarySlotLabel = '未绑定主字幕',
    this.secondarySlotLabel = '未绑定副字幕',
    this.secondaryOffsetMs = 0,
    this.httpHeaders,
  });

  final String mediaId;
  final String title;
  final String sourceScheme;
  final String sourceUri;
  final List<PlayerCueItem> cues;
  final int initialPositionMs;
  final String? primaryLanguageCode;
  final String primarySlotLabel;
  final String secondarySlotLabel;
  final int secondaryOffsetMs;
  final Map<String, String>? httpHeaders;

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
          initialPositionMs == other.initialPositionMs;

  @override
  int get hashCode => Object.hash(mediaId, sourceUri, initialPositionMs);
}
