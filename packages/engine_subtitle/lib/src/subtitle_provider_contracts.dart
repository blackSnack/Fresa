import 'package:core_foundation/core_foundation.dart';

import 'subtitle_gateway_client.dart';

/// Structured subtitle search query passed to every [SubtitleSearchProvider].
final class SubtitleSearchQuery {
  const SubtitleSearchQuery({
    required this.rawQuery,
    this.cleanedTitle = '',
    this.fallbackQueries = const <String>[],
    this.season,
    this.episode,
    this.language,
    this.imdbId,
    this.osdbHash,
    this.fileSizeBytes,
    this.limit = 20,
  });

  final String rawQuery;
  final String cleanedTitle;
  final List<String> fallbackQueries;
  final int? season;
  final int? episode;
  final String? language;
  final String? imdbId;
  final String? osdbHash;
  final int? fileSizeBytes;
  final int limit;

  String get effectiveQuery =>
      cleanedTitle.trim().isNotEmpty ? cleanedTitle.trim() : rawQuery.trim();

  SubtitleSearchQuery copyWith({
    String? rawQuery,
    String? cleanedTitle,
    List<String>? fallbackQueries,
    int? season,
    int? episode,
    String? language,
    String? imdbId,
    String? osdbHash,
    int? fileSizeBytes,
    int? limit,
  }) {
    return SubtitleSearchQuery(
      rawQuery: rawQuery ?? this.rawQuery,
      cleanedTitle: cleanedTitle ?? this.cleanedTitle,
      fallbackQueries: fallbackQueries ?? this.fallbackQueries,
      season: season ?? this.season,
      episode: episode ?? this.episode,
      language: language ?? this.language,
      imdbId: imdbId ?? this.imdbId,
      osdbHash: osdbHash ?? this.osdbHash,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      limit: limit ?? this.limit,
    );
  }
}

/// Per-provider search outcome emitted by [SubtitleSearchProvider].
final class SubtitleProviderSearchResult {
  const SubtitleProviderSearchResult({
    required this.instanceId,
    required this.typeId,
    required this.providerName,
    required this.items,
    this.cached = false,
    this.warnings = const <String>[],
  });

  final String instanceId;
  final String typeId;
  final String providerName;
  final List<OnlineSubtitleCandidate> items;
  final bool cached;
  final List<String> warnings;
}

/// Domain sub-interface for subtitle search & download providers.
abstract interface class SubtitleSearchProvider implements ServiceProvider {
  /// Whether this provider benefits from an IMDb ID lookup before searching.
  bool get requiresImdbId;

  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  });

  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  });
}

/// Domain sub-interface for batch subtitle translation providers.
abstract interface class SubtitleTranslationProvider implements ServiceProvider {
  Future<Result<GatewayTranslationResponse, EchoError>> translateBatch({
    required String sourceLang,
    required String targetLang,
    required List<GatewayTranslationCue> items,
    CancelToken? cancelToken,
  });
}
