import 'package:core_foundation/core_foundation.dart';

/// UI-facing source availability status decoupled from `engine_library`.
enum LibrarySourceStatusVm {
  available,
  missing,
  offline,
  sourceUnavailable,
}

/// UI-facing custom group member kind decoupled from `engine_library`.
enum CustomGroupMemberKindVm {
  mediaItem,
  container,
}

/// UI-facing unified Library list entry (standalone media or virtual container).
final class LibraryEntryVm {
  const LibraryEntryVm({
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
  final String mediaType;
  final String title;
  final String sourceScheme;
  final String sourceLabel;
  final int durationMs;
  final int lastPositionMs;
  final int updatedAt;
  final LibrarySourceStatusVm sourceStatus;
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

/// UI-facing custom collection group summary.
final class LibraryCustomGroupVm {
  const LibraryCustomGroupVm({
    required this.id,
    required this.title,
    this.sortOrder = 0,
  });

  final String id;
  final String title;
  final int sortOrder;
}

/// UI-facing subtitle cue displayed in Single Media Detail.
final class LibrarySubtitleCueVm {
  const LibrarySubtitleCueVm({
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
}

/// UI-facing vocabulary summary associated with a media item or series.
final class MediaVocabItemVm {
  const MediaVocabItemVm({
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

/// UI-facing saved clip summary associated with a media item or series.
final class MediaClipSummaryVm {
  const MediaClipSummaryVm({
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

/// UI-facing episode summary displayed inside Series Detail.
final class SeriesEpisodeSummaryVm {
  const SeriesEpisodeSummaryVm({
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
  final LibrarySourceStatusVm sourceStatus;
  final String? primaryLanguageCode;
  final String sourceLabel;
}

/// UI-facing snapshot for Series Detail (`分集 | 单词 | 切片`).
final class SeriesDetailVm {
  const SeriesDetailVm({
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
  final List<SeriesEpisodeSummaryVm> episodes;
  final int resumeEpisodeIndex;
  final List<MediaVocabItemVm> words;
  final List<MediaClipSummaryVm> clips;
}

/// UI-facing snapshot for Single Media Detail.
final class MediaDetailVm {
  const MediaDetailVm({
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
  final LibrarySourceStatusVm sourceStatus;
  final List<LibrarySubtitleCueVm> cues;
  final List<MediaVocabItemVm> words;
  final List<MediaClipSummaryVm> clips;
  final String? primaryLanguageCode;
  final SubtitleLanguageMatchStatus primaryLanguageMatchStatus;
  final String? sourceConnId;
  final String? coverBlobHash;
  final String? hostDeviceId;

  bool get isPrimaryLanguageMismatch =>
      primaryLanguageMatchStatus == SubtitleLanguageMatchStatus.mismatch;

  bool get isHostedOnRemotePeer =>
      hostDeviceId != null && hostDeviceId!.trim().isNotEmpty;

  bool get canPlay => sourceStatus == LibrarySourceStatusVm.available;
  bool get hasProgress => lastPositionMs > 0;
}

/// UI-facing counts of learning records attached to a media item or series.
final class SmartDeleteImpactVm {
  const SmartDeleteImpactVm({
    required this.clipCount,
    required this.flashcardCount,
    required this.dictationCount,
    this.episodeCount = 1,
  });

  final int clipCount;
  final int flashcardCount;
  final int dictationCount;
  final int episodeCount;

  bool get hasLearningRecords =>
      clipCount > 0 || flashcardCount > 0 || dictationCount > 0;
}
