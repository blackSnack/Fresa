import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

/// File selection payload returned by desktop/mobile pickers or drag-and-drop.
final class PickedLocalFiles {
  const PickedLocalFiles({required this.filePaths});

  final List<String> filePaths;
}

/// Auto-match summary for a single imported media item displayed in import
/// confirmation (D10 audio track selection, D12 primary subtitle matching).
final class ImportTrackMatchPreview {
  const ImportTrackMatchPreview({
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

  /// Null when no primary subtitle matched; UI leaves empty and prompts that
  /// subtitles can be added later.
  final String? primarySubtitleLabel;
  final String? primarySubtitleLanguageCode;
  final bool primarySubtitleMatched;
}

/// Summary returned after importing a batch of individually selected media files.
final class SingleBatchImportResult {
  const SingleBatchImportResult({
    required this.importedMediaIds,
    required this.duplicatePaths,
    this.autoBoundSubtitleCount = 0,
    this.matchPreviews = const <ImportTrackMatchPreview>[],
  });

  final List<String> importedMediaIds;
  final List<String> duplicatePaths;
  final int autoBoundSubtitleCount;
  final List<ImportTrackMatchPreview> matchPreviews;
}

/// Discovered local media file alongside an optional paired sidecar subtitle.
final class ScannedMediaFile {
  const ScannedMediaFile({
    required this.filePath,
    required this.fileName,
    required this.title,
    required this.mediaType,
    this.sidecarSubtitlePath,
  });

  final String filePath;
  final String fileName;
  final String title;
  final String mediaType; // 'video' | 'audio'
  final String? sidecarSubtitlePath;
}

/// Editable episode item queued for virtual series creation or append.
final class SeriesEpisodeDraft {
  const SeriesEpisodeDraft({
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

  factory SeriesEpisodeDraft.fromScanned(ScannedMediaFile scanned) {
    return SeriesEpisodeDraft(
      filePath: scanned.filePath,
      title: scanned.title,
      mediaType: scanned.mediaType,
      sidecarSubtitlePath: scanned.sidecarSubtitlePath,
    );
  }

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

/// Summary of an existing virtual series container for duplicate/append UI.
final class ExistingSeriesSummary {
  const ExistingSeriesSummary({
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

/// Result returned when appending episodes to an existing virtual series.
final class AppendEpisodesResult {
  const AppendEpisodesResult({
    required this.addedCount,
    required this.skippedDuplicateCount,
  });

  final int addedCount;
  final int skippedDuplicateCount;
}

/// Pure-Dart import port isolating Import Center & series wizard views and
/// widget tests from Drift and concrete database implementations.
abstract interface class ImportDataPort {
  Future<Result<String, EchoError>> importSingleMedia({
    required String filePath,
    required String mediaType,
    String? sidecarSubtitlePath,
    List<String> companionSubtitlePaths = const <String>[],
    int durationMs = 0,
  });

  Future<Result<String, EchoError>> importRemoteMedia({
    required String sourceScheme,
    required String sourceUri,
    required String title,
    required String mediaType,
    String? sourceConnId,
    int durationMs = 0,
    Uint8List? sidecarSubtitleBytes,
    String? sidecarSubtitleFileName,
  });

  Future<Result<SingleBatchImportResult, EchoError>> importPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
    String? targetLanguageCode,
  });

  Future<bool> isContainerNameTaken(String title, {String kind = 'series'});

  Future<List<ExistingSeriesSummary>> listExistingSeries();

  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraft> episodes,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  });

  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  });
}
