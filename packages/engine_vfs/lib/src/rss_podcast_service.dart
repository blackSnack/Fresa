import 'package:core_foundation/core_foundation.dart';

import 'rss_models.dart';
import 'vfs_models.dart';

/// Pure-Dart RSS/Atom podcast orchestration service over [RssFeedClient],
/// [RemoteConnectionStore], and [PodcastLibraryStore].
final class RssPodcastService {
  const RssPodcastService({
    required this.feedClient,
    required this.connections,
    required this.libraryStore,
    this.eventBus,
  });

  final RssFeedClient feedClient;
  final RemoteConnectionStore connections;
  final PodcastLibraryStore libraryStore;
  final DomainEventBus? eventBus;

  /// Downloads and parses an RSS 2.0 or Atom podcast feed from [feedUrl].
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) =>
      feedClient.fetchFeed(feedUrl, cancelToken: cancelToken);

  /// Subscribes [feed] as a podcast container (`kind = 'podcast'`) linked to
  /// a global `remote_connections` row (`protocol = 'rss'`).
  Future<Result<String, EchoError>> subscribePodcast(
    ParsedPodcastFeed feed, {
    String? customTitle,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '订阅已取消'),
      );
    }
    final title = (customTitle ?? feed.title).trim();
    if (title.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '播客剧集名称不能为空'),
      );
    }
    if (feed.episodes.isEmpty) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '该订阅源暂无可导入的音视频单集'),
      );
    }

    final dupRes = await libraryStore.hasContainerNamed(title);
    if (dupRes.isErr) {
      return Err<String, EchoError>(dupRes.errorOrNull!);
    }
    if (dupRes.valueOrNull == true) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.duplicateSeriesName,
          message: '资料库中已存在同名剧集或播客，请修改名称',
        ),
      );
    }

    final existingConns =
        await connections.listConnections(protocol: VfsProtocol.rss);
    if (existingConns.isErr) {
      return Err<String, EchoError>(existingConns.errorOrNull!);
    }
    String? connId;
    for (final c
        in existingConns.valueOrNull ?? const <VfsConnectionConfig>[]) {
      if (c.endpointUrl == feed.feedUrl) {
        connId = c.id;
        break;
      }
    }
    if (connId == null) {
      final saveConn = await connections.saveConnection(
        protocol: VfsProtocol.rss,
        name: title,
        endpointUrl: feed.feedUrl,
      );
      if (saveConn.isErr) {
        return Err<String, EchoError>(saveConn.errorOrNull!);
      }
      connId = saveConn.valueOrNull!.id;
    }

    // Order oldest -> newest for natural sequential episode progression.
    final ordered = feed.episodes.reversed.toList(growable: false);
    final createRes = await libraryStore.createPodcastSubscription(
      title: title,
      rssConnId: connId,
      episodesOldestFirst: ordered,
    );
    if (createRes.isErr) {
      return Err<String, EchoError>(createRes.errorOrNull!);
    }

    final containerId = createRes.valueOrNull!;
    eventBus?.emit(
      MediaLibraryChangedEvent(
        containerId: containerId,
        reason: 'subscribe_podcast',
      ),
    );
    return Ok<String, EchoError>(containerId);
  }

  /// Imports chosen episodes from [feed] as standalone items without creating
  /// a podcast subscription container.
  Future<Result<List<String>, EchoError>> importSelectedEpisodes(
    ParsedPodcastFeed feed, {
    required Set<String> selectedEnclosureUrls,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<List<String>, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '导入已取消'),
      );
    }
    if (selectedEnclosureUrls.isEmpty) {
      return const Err<List<String>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '请至少选择一个单集'),
      );
    }

    final chosen = feed.episodes
        .where((ep) => selectedEnclosureUrls.contains(ep.enclosureUrl))
        .toList(growable: false);
    final importRes = await libraryStore.importStandaloneEpisodes(chosen);
    if (importRes.isErr) {
      return Err<List<String>, EchoError>(importRes.errorOrNull!);
    }

    final insertedIds = importRes.valueOrNull!;
    if (insertedIds.isNotEmpty) {
      eventBus?.emit(
        MediaLibraryChangedEvent(
          mediaId: insertedIds.first,
          reason: 'import_rss_selected',
        ),
      );
    }
    return Ok<List<String>, EchoError>(insertedIds);
  }

  /// Fetches the RSS source bound to [containerId] and appends new episodes.
  ///
  /// Fails closed with a `来源不可用` error without issuing any network request
  /// if the global connection has been deleted.
  Future<Result<RefreshPodcastResult, EchoError>> refreshPodcastContainer(
    String containerId, {
    CancelToken? cancelToken,
  }) async {
    final containerRes = await libraryStore.loadPodcastContainer(containerId);
    if (containerRes.isErr) {
      return Err<RefreshPodcastResult, EchoError>(containerRes.errorOrNull!);
    }
    final container = containerRes.valueOrNull;
    if (container == null ||
        container.rssConnId == null ||
        container.rssConnId!.isEmpty) {
      return const Err<RefreshPodcastResult, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '该剧集未绑定有效的 RSS 订阅源',
        ),
      );
    }

    final connId = container.rssConnId!;
    final connRes = await connections.getConnection(connId);
    if (connRes.isErr) {
      return Err<RefreshPodcastResult, EchoError>(connRes.errorOrNull!);
    }
    final conn = connRes.valueOrNull;
    if (conn == null) {
      return const Err<RefreshPodcastResult, EchoError>(
        EchoError(
          code: EchoErrorCode.notFound,
          message: '来源不可用：关联的 RSS 订阅连接已删除，请重新关联',
        ),
      );
    }

    final feedRes = await fetchFeed(conn.endpointUrl, cancelToken: cancelToken);
    if (feedRes.isErr) {
      return Err<RefreshPodcastResult, EchoError>(feedRes.errorOrNull!);
    }
    final feed = feedRes.valueOrNull!;

    final ordered = feed.episodes.reversed.toList(growable: false);
    final newEpisodes = <ParsedPodcastEpisode>[];
    var skipped = 0;
    for (final ep in ordered) {
      if (container.existingEpisodeUris.contains(ep.enclosureUrl)) {
        skipped++;
        continue;
      }
      newEpisodes.add(ep);
    }

    var added = 0;
    if (newEpisodes.isNotEmpty) {
      final appendRes = await libraryStore.appendPodcastEpisodes(
        containerId: containerId,
        rssConnId: connId,
        episodesOldestFirst: newEpisodes,
      );
      if (appendRes.isErr) {
        return Err<RefreshPodcastResult, EchoError>(appendRes.errorOrNull!);
      }
      added = appendRes.valueOrNull!;
      skipped += newEpisodes.length - added;
    }

    if (added > 0) {
      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'refresh_podcast',
        ),
      );
    }

    return Ok<RefreshPodcastResult, EchoError>(
      RefreshPodcastResult(
        addedCount: added,
        skippedDuplicateCount: skipped,
        totalEpisodeCount: container.existingEpisodeUris.length + added,
      ),
    );
  }
}
