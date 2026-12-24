import 'package:core_foundation/core_foundation.dart';
import 'package:meta/meta.dart';

/// Input payload for importing a new media item into a Study Library.
///
/// Intentionally omits `id` so the storage adapter always allocates a fresh,
/// non-reusable UUIDv4 per import (ADR-0008, D24).
@immutable
final class NewMediaItemRequest {
  const NewMediaItemRequest({
    required this.mediaType,
    required this.title,
    required this.sourceScheme,
    required this.sourceUri,
    this.containerId,
    this.episodeOrder = 0,
    this.sourceConnId,
    this.bookmarkRef,
    this.hostDeviceId,
    this.contentFingerprint,
    this.durationMs = 0,
    this.lastPositionMs = 0,
    this.coverBlobHash,
    this.selectedAudioTrackId,
    this.skipIntroMs = 0,
    this.skipOutroMs = 0,
  });

  final String mediaType;
  final String title;
  final MediaSourceScheme sourceScheme;
  final String sourceUri;
  final String? containerId;
  final int episodeOrder;
  final String? sourceConnId;
  final String? bookmarkRef;
  final String? hostDeviceId;
  final String? contentFingerprint;
  final int durationMs;
  final int lastPositionMs;
  final String? coverBlobHash;
  final String? selectedAudioTrackId;
  final int skipIntroMs;
  final int skipOutroMs;
}

/// Unified Media Library list projection returned by [MediaLibraryPort].
@immutable
final class LibraryEntrySummary {
  const LibraryEntrySummary({
    required this.id,
    required this.isContainer,
    required this.mediaType,
    required this.title,
    required this.sourceScheme,
    required this.durationMs,
    required this.lastPositionMs,
    this.createdAt = 0,
    required this.updatedAt,
    required this.sourceAvailability,
    this.episodeCount = 0,
    this.primaryLanguageCode,
    this.coverBlobHash,
    this.sourceUri,
    this.sourceConnId,
    this.hostDeviceId,
  });

  final String id;
  final bool isContainer;
  final String mediaType;
  final String title;
  final MediaSourceScheme sourceScheme;
  final int durationMs;
  final int lastPositionMs;
  final int createdAt;
  final int updatedAt;
  final MediaSourceAvailability sourceAvailability;
  final int episodeCount;
  final String? primaryLanguageCode;
  final String? coverBlobHash;
  final String? sourceUri;
  final String? sourceConnId;
  final String? hostDeviceId;
}

/// Episode projection inside [LibrarySeriesDetail].
@immutable
final class LibrarySeriesEpisode {
  const LibrarySeriesEpisode({
    required this.item,
    required this.sourceAvailability,
    this.primaryLanguageCode,
  });

  final MediaItemRecord item;
  final MediaSourceAvailability sourceAvailability;
  final String? primaryLanguageCode;
}

/// Detail projection for a single media item.
@immutable
final class LibraryMediaDetail {
  const LibraryMediaDetail({
    required this.item,
    required this.sourceAvailability,
    required this.bindings,
    required this.patchesByBindingId,
    required this.audioTrackSettings,
    required this.words,
    required this.clips,
    this.effectiveCoverBlobHash,
  });

  final MediaItemRecord item;
  final MediaSourceAvailability sourceAvailability;
  final List<SubtitleBindingRecord> bindings;
  final Map<String, List<SubtitlePatchRecord>> patchesByBindingId;
  final List<MediaAudioTrackSettingRecord> audioTrackSettings;
  final List<FlashcardRecord> words;
  final List<ClipRecord> clips;
  final String? effectiveCoverBlobHash;
}

/// Detail projection for a virtual series or podcast container.
@immutable
final class LibrarySeriesDetail {
  const LibrarySeriesDetail({
    required this.container,
    required this.episodes,
    required this.resumeEpisodeIndex,
    required this.words,
    required this.clips,
  });

  final MediaContainerRecord container;
  final List<LibrarySeriesEpisode> episodes;
  final int resumeEpisodeIndex;
  final List<FlashcardRecord> words;
  final List<ClipRecord> clips;
}

/// Batch update summary for applying track settings across a series (D38).
@immutable
final class SeriesAudioApplyReport {
  const SeriesAudioApplyReport({
    required this.updatedEpisodeCount,
    required this.skippedEpisodeCount,
  });

  final int updatedEpisodeCount;
  final int skippedEpisodeCount;
}

/// Batch update summary for applying skip intro/outro across a series (D39).
@immutable
final class SeriesSkipApplyReport {
  const SeriesSkipApplyReport({
    required this.updatedEpisodeCount,
  });

  final int updatedEpisodeCount;
}
