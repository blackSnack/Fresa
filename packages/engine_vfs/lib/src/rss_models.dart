import 'package:core_foundation/core_foundation.dart';

import 'vfs_models.dart';

/// Parsed podcast episode normalized across RSS 2.0 and Atom feeds.
final class ParsedPodcastEpisode {
  const ParsedPodcastEpisode({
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

/// Parsed podcast channel/feed metadata and episode list.
final class ParsedPodcastFeed {
  const ParsedPodcastFeed({
    required this.feedUrl,
    required this.title,
    required this.episodes,
    this.description,
    this.artworkUrl,
  });

  final String feedUrl;
  final String title;
  final List<ParsedPodcastEpisode> episodes;
  final String? description;
  final String? artworkUrl;
}

/// Summary returned when refreshing a subscribed podcast container.
final class RefreshPodcastResult {
  const RefreshPodcastResult({
    required this.addedCount,
    required this.skippedDuplicateCount,
    required this.totalEpisodeCount,
  });

  final int addedCount;
  final int skippedDuplicateCount;
  final int totalEpisodeCount;
}

/// Pure port fetching and parsing an RSS 2.0 or Atom podcast feed.
abstract interface class RssFeedClient {
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  });
}

/// Pure port exposing saved global remote connection metadata & credentials.
abstract interface class RemoteConnectionStore {
  Future<Result<List<VfsConnectionConfig>, EchoError>> listConnections({
    VfsProtocol? protocol,
  });

  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(String id);

  Future<Result<VfsConnectionConfig, EchoError>> saveConnection({
    String? id,
    required VfsProtocol protocol,
    required String name,
    required String endpointUrl,
    VfsCredentials? credentials,
    bool clearCredentials = false,
    String? lastBrowseDir,
  });

  Future<Result<VfsCredentials?, EchoError>> loadCredentials(String id);

  Future<Result<void, EchoError>> updateLastBrowseDir(
    String id,
    String dirPath,
  );

  Future<Result<void, EchoError>> deleteConnection(String id);
}

/// Podcast container metadata required by [RssPodcastService].
final class PodcastContainerSnapshot {
  const PodcastContainerSnapshot({
    required this.id,
    required this.title,
    required this.existingEpisodeUris,
    required this.maxEpisodeOrder,
    this.rssConnId,
  });

  final String id;
  final String title;
  final String? rssConnId;
  final Set<String> existingEpisodeUris;
  final int maxEpisodeOrder;
}

/// Pure persistence port isolating [RssPodcastService] from database drivers.
abstract interface class PodcastLibraryStore {
  Future<Result<bool, EchoError>> hasContainerNamed(String title);

  Future<Result<String, EchoError>> createPodcastSubscription({
    required String title,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  });

  Future<Result<List<String>, EchoError>> importStandaloneEpisodes(
    List<ParsedPodcastEpisode> episodes,
  );

  Future<Result<PodcastContainerSnapshot?, EchoError>> loadPodcastContainer(
    String containerId,
  );

  Future<Result<int, EchoError>> appendPodcastEpisodes({
    required String containerId,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  });
}
