import 'package:engine_subtitle/engine_subtitle.dart'
    show SubtitleLanguageMatchStatus;

export 'package:core_foundation/core_foundation.dart'
    show LibrarySort, MediaFilter;
export 'package:engine_subtitle/engine_subtitle.dart'
    show SubtitleLanguageMatchStatus;

/// Availability status of a media item's underlying source.
enum MediaSourceStatus {
  available,
  missing,
  offline,
  sourceUnavailable,
}

/// Polymorphic target type inside `custom_group_members`.
enum CustomGroupMemberKind {
  mediaItem('media_item'),
  container('container');

  const CustomGroupMemberKind(this.dbValue);
  final String dbValue;
}

/// Unified entry shown in [LibraryHomeView] representing either a standalone
/// media item or a virtual series/podcast container.
final class LibraryEntry {
  const LibraryEntry({
    required this.id,
    required this.isContainer,
    required this.mediaType,
    required this.title,
    required this.sourceScheme,
    required this.sourceLabel,
    required this.durationMs,
    required this.lastPositionMs,
    required this.updatedAt,
    required this.sourceStatus,
    this.episodeCount = 0,
    this.primaryLanguageCode,
    this.coverBlobHash,
    this.sourceUri,
    this.hostDeviceId,
  });

  final String id;
  final bool isContainer;
  final String mediaType; // 'series' | 'podcast' | 'video' | 'audio'
  final String title;
  final String sourceScheme;
  final String sourceLabel;
  final int durationMs;
  final int lastPositionMs;
  final int updatedAt;
  final MediaSourceStatus sourceStatus;
  final int episodeCount;
  final String? primaryLanguageCode;
  final String? coverBlobHash;
  final String? sourceUri;
  final String? hostDeviceId;

  bool get isHostedOnRemotePeer =>
      hostDeviceId != null && hostDeviceId!.trim().isNotEmpty;

  double get progressFraction {
    if (durationMs <= 0) return 0.0;
    final ratio = lastPositionMs / durationMs;
    if (ratio < 0) return 0.0;
    if (ratio > 1) return 1.0;
    return ratio;
  }
}

/// Single subtitle cue displayed in Single Media Detail & player transcript.
final class LibrarySubtitleCue {
  const LibrarySubtitleCue({
    required this.index,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.translation = '',
  });

  final int index;
  final int startMs;
  final int endMs;
  final String text;
  final String translation;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'index': index,
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
        'translation': translation,
      };

  factory LibrarySubtitleCue.fromJson(Map<String, dynamic> json) {
    return LibrarySubtitleCue(
      index: (json['index'] as num).toInt(),
      startMs: (json['startMs'] as num).toInt(),
      endMs: (json['endMs'] as num).toInt(),
      text: json['text'] as String? ?? '',
      translation: json['translation'] as String? ?? '',
    );
  }
}

/// Vocabulary flashcard summary associated with a media item.
final class MediaVocabItem {
  const MediaVocabItem({
    required this.id,
    required this.word,
    required this.meaning,
    this.cefrLevel,
    this.contextSentence,
  });

  final String id;
  final String word;
  final String meaning;
  final String? cefrLevel;
  final String? contextSentence;
}

/// Saved clip summary associated with a media item.
final class MediaClipSummary {
  const MediaClipSummary({
    required this.id,
    required this.title,
    required this.startMs,
    required this.endMs,
    required this.audioBlobHash,
    required this.isSourceDetached,
  });

  final String id;
  final String title;
  final int startMs;
  final int endMs;
  final String audioBlobHash;
  final bool isSourceDetached;
}

/// Episode summary displayed inside [SeriesDetailView].
final class SeriesEpisodeSummary {
  const SeriesEpisodeSummary({
    required this.id,
    required this.title,
    required this.episodeOrder,
    required this.durationMs,
    required this.lastPositionMs,
    required this.sourceStatus,
    this.primaryLanguageCode,
    this.sourceLabel = '',
  });

  final String id;
  final String title;
  final int episodeOrder;
  final int durationMs;
  final int lastPositionMs;
  final MediaSourceStatus sourceStatus;
  final String? primaryLanguageCode;
  final String sourceLabel;
}

/// Complete snapshot for [SeriesDetailView] (`分集 | 单词 | 切片`).
final class SeriesDetailSnapshot {
  const SeriesDetailSnapshot({
    required this.id,
    required this.title,
    required this.episodes,
    required this.resumeEpisodeIndex,
    required this.words,
    required this.clips,
    this.kind = 'series',
    this.rssConnId,
    this.coverBlobHash,
    this.isRssConnectionMissing = false,
  });

  final String id;
  final String title;
  final String kind;
  final String? rssConnId;
  final String? coverBlobHash;
  final bool isRssConnectionMissing;
  final List<SeriesEpisodeSummary> episodes;
  final int resumeEpisodeIndex;
  final List<MediaVocabItem> words;
  final List<MediaClipSummary> clips;
}

/// Complete snapshot for [MediaDetailView].
final class MediaDetailSnapshot {
  const MediaDetailSnapshot({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.sourceScheme,
    required this.sourceUri,
    required this.sourceLabel,
    required this.durationMs,
    required this.lastPositionMs,
    required this.sourceStatus,
    required this.cues,
    required this.words,
    required this.clips,
    this.primaryLanguageCode,
    this.primaryLanguageMatchStatus = SubtitleLanguageMatchStatus.unknown,
    this.sourceConnId,
    this.coverBlobHash,
    this.hostDeviceId,
  });

  final String id;
  final String mediaType;
  final String title;
  final String sourceScheme;
  final String sourceUri;
  final String sourceLabel;
  final int durationMs;
  final int lastPositionMs;
  final MediaSourceStatus sourceStatus;
  final List<LibrarySubtitleCue> cues;
  final List<MediaVocabItem> words;
  final List<MediaClipSummary> clips;
  final String? primaryLanguageCode;
  final SubtitleLanguageMatchStatus primaryLanguageMatchStatus;
  final String? sourceConnId;
  final String? coverBlobHash;
  final String? hostDeviceId;

  bool get isPrimaryLanguageMismatch =>
      primaryLanguageMatchStatus == SubtitleLanguageMatchStatus.mismatch;

  bool get isHostedOnRemotePeer =>
      hostDeviceId != null && hostDeviceId!.trim().isNotEmpty;

  bool get canPlay => sourceStatus == MediaSourceStatus.available;
  bool get hasProgress => lastPositionMs > 0;
}

/// Thin local/in-memory JSON store for normalized CAS subtitle content.
abstract interface class SubtitlePayloadStore {
  Future<void> writePayload(String hash, String json);
  Future<String?> readPayload(String hash);
}

/// In-memory [SubtitlePayloadStore] used for unit/widget tests and Stage 1 defaults.
final class InMemorySubtitlePayloadStore implements SubtitlePayloadStore {
  final Map<String, String> _entries = <String, String>{};

  @override
  Future<void> writePayload(String hash, String json) async {
    _entries[hash] = json;
  }

  @override
  Future<String?> readPayload(String hash) async => _entries[hash];
}
