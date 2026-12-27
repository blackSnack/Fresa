import 'dart:typed_data';

/// UI-facing auto-match summary for a single imported media item.
final class ImportTrackMatchPreviewVm {
  const ImportTrackMatchPreviewVm({
    required this.mediaTitle,
    required this.selectedAudioLabel,
    required this.audioMatchedLanguage,
    this.primarySubtitleLabel,
    this.primarySubtitleLanguageCode,
    this.primarySubtitleMatched = false,
  });

  final String mediaTitle;
  final String selectedAudioLabel;
  final bool audioMatchedLanguage;
  final String? primarySubtitleLabel;
  final String? primarySubtitleLanguageCode;
  final bool primarySubtitleMatched;
}

/// UI-facing summary returned after importing individually selected files.
final class BatchImportSummaryVm {
  const BatchImportSummaryVm({
    required this.importedMediaIds,
    required this.duplicatePaths,
    this.autoBoundSubtitleCount = 0,
    this.matchPreviews = const <ImportTrackMatchPreviewVm>[],
    this.pickerFailedCount = 0,
    this.pickerFailureMessage,
  });

  final List<String> importedMediaIds;
  final List<String> duplicatePaths;
  final int autoBoundSubtitleCount;
  final List<ImportTrackMatchPreviewVm> matchPreviews;
  final int pickerFailedCount;
  final String? pickerFailureMessage;
}

/// UI-facing editable episode draft queued for series creation or append.
final class SeriesEpisodeDraftVm {
  const SeriesEpisodeDraftVm({
    required this.filePath,
    required this.title,
    required this.mediaType,
    this.sidecarSubtitlePath,
    this.sourceScheme = 'local',
    this.sourceConnId,
    this.durationMs = 0,
    this.preloadedSubtitleBytes,
    this.preloadedSubtitleFileName,
  });

  final String filePath;
  final String title;
  final String mediaType;
  final String? sidecarSubtitlePath;
  final String sourceScheme;
  final String? sourceConnId;
  final int durationMs;
  final Uint8List? preloadedSubtitleBytes;
  final String? preloadedSubtitleFileName;
}

/// UI-facing summary of an existing virtual series container.
final class ExistingSeriesSummaryVm {
  const ExistingSeriesSummaryVm({
    required this.id,
    required this.title,
    required this.episodeCount,
    required this.sourceKeys,
  });

  final String id;
  final String title;
  final int episodeCount;
  final Set<String> sourceKeys;
}

/// UI-facing summary returned when appending episodes to a virtual series.
final class AppendEpisodesResultVm {
  const AppendEpisodesResultVm({
    required this.addedCount,
    required this.skippedDuplicateCount,
  });

  final int addedCount;
  final int skippedDuplicateCount;
}

/// UI-facing podcast episode entry decoupled from `engine_vfs`.
final class RemotePodcastEpisodeVm {
  const RemotePodcastEpisodeVm({
    required this.title,
    required this.enclosureUrl,
    required this.mediaType,
    this.durationMs = 0,
    this.publishedAtMs,
    this.guid,
    this.summary,
  });

  final String title;
  final String enclosureUrl;
  final String mediaType;
  final int durationMs;
  final int? publishedAtMs;
  final String? guid;
  final String? summary;
}

/// UI-facing parsed podcast feed decoupled from `engine_vfs`.
final class RemotePodcastFeedVm {
  const RemotePodcastFeedVm({
    required this.feedUrl,
    required this.title,
    required this.episodes,
    this.description,
    this.artworkUrl,
  });

  final String feedUrl;
  final String title;
  final List<RemotePodcastEpisodeVm> episodes;
  final String? description;
  final String? artworkUrl;
}

/// UI-facing direct stream / HLS probe result decoupled from `engine_vfs`.
final class StreamProbeVm {
  const StreamProbeVm({
    required this.canonicalUri,
    required this.title,
    required this.mediaType,
    required this.isHls,
    required this.supportsRange,
    this.contentType,
    this.contentLength,
  });

  final Uri canonicalUri;
  final String title;
  final String mediaType;
  final bool isHls;
  final bool supportsRange;
  final String? contentType;
  final int? contentLength;
}

/// UI-facing result of matching an optional subtitle filename against the
/// currently active study language pack.
final class SubtitleLanguageMatchVm {
  const SubtitleLanguageMatchVm({
    required this.inferredLanguageCode,
    required this.isMatched,
  });

  final String? inferredLanguageCode;
  final bool isMatched;
}

/// UI-facing result of picking local files/folder for virtual series creation.
final class SeriesDraftSelectionVm {
  const SeriesDraftSelectionVm({
    this.suggestedTitle,
    this.browseDirectory,
    this.drafts = const <SeriesEpisodeDraftVm>[],
    this.errorMessage,
  });

  final String? suggestedTitle;
  final String? browseDirectory;
  final List<SeriesEpisodeDraftVm> drafts;
  final String? errorMessage;

  bool get isCancelled => drafts.isEmpty && errorMessage == null;
}
