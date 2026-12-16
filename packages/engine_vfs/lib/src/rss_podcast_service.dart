import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;

import 'credential_cipher.dart';
import 'rss_feed_parser.dart';
import 'vfs_models.dart';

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

/// Fetches, subscribes, selectively imports, and incrementally refreshes RSS/Atom podcasts.
final class RssPodcastService {
  RssPodcastService({
    required this.db,
    required this.connections,
    http.Client? httpClient,
    this.eventBus,
    this.maxFeedBytes = 10 * 1024 * 1024,
  }) : _client = httpClient ?? http.Client();

  final EchoDatabase db;
  final RemoteConnectionRepository connections;
  final http.Client _client;
  final DomainEventBus? eventBus;
  final int maxFeedBytes;

  /// Downloads and parses an RSS 2.0 or Atom podcast feed from [feedUrl].
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ParsedPodcastFeed, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }

    final urlRes = validateHttpUrl(feedUrl);
    if (urlRes.isErr) {
      return Err<ParsedPodcastFeed, EchoError>(urlRes.errorOrNull!);
    }
    final uri = urlRes.valueOrNull!;

    try {
      final req = http.Request('GET', uri);
      final streamed = await _client.send(req);
      if (cancelToken?.isCancelled ?? false) {
        await streamed.stream.drain<void>().catchError((_) {});
        return const Err<ParsedPodcastFeed, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
        );
      }

      if (streamed.statusCode == 404) {
        await streamed.stream.drain<void>().catchError((_) {});
        return const Err<ParsedPodcastFeed, EchoError>(
          EchoError(code: EchoErrorCode.notFound, message: '播客订阅地址返回 404'),
        );
      }
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        await streamed.stream.drain<void>().catchError((_) {});
        return Err<ParsedPodcastFeed, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '获取播客订阅源失败 (HTTP ${streamed.statusCode})',
          ),
        );
      }

      final bytes = <int>[];
      await for (final chunk in streamed.stream) {
        if (cancelToken?.isCancelled ?? false) {
          return const Err<ParsedPodcastFeed, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
          );
        }
        bytes.addAll(chunk);
        if (bytes.length > maxFeedBytes) {
          return const Err<ParsedPodcastFeed, EchoError>(
            EchoError(code: EchoErrorCode.invalidInput, message: '订阅源 XML 体积过大'),
          );
        }
      }

      return RssFeedParser.parse(
        utf8.decode(bytes, allowMalformed: true),
        baseUri: uri,
      );
    } catch (e) {
      return Err<ParsedPodcastFeed, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '请求播客订阅源失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  /// Subscribes [feed] as a podcast series (`media_containers(kind='podcast')`).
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

    try {
      final dupContainer = await (db.select(db.mediaContainers)
            ..where((t) => t.title.equals(title)))
          .getSingleOrNull();
      if (dupContainer != null) {
        return const Err<String, EchoError>(
          EchoError(
            code: EchoErrorCode.duplicateSeriesName,
            message: '资料库中已存在同名剧集或播客，请修改名称',
          ),
        );
      }

      final existingConns =
          await connections.listConnections(protocol: VfsProtocol.rss);
      String? connId;
      for (final c in existingConns.valueOrNull ?? const <VfsConnectionConfig>[]) {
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

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final containerId = UuidV7.generate();

      // Order oldest -> newest for natural sequential episode progression.
      final ordered = feed.episodes.reversed.toList(growable: false);

      await db.transaction(() async {
        await db.into(db.mediaContainers).insert(
              MediaContainersCompanion.insert(
                id: containerId,
                kind: 'podcast',
                title: title,
                rssConnId: Value(connId),
                createdAt: now,
                updatedAt: now,
              ),
            );

        var order = 0;
        for (final ep in ordered) {
          final dupItem = await (db.select(db.mediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals('rss') &
                      t.sourceUri.equals(ep.enclosureUrl) &
                      t.isDeleted.equals(false),
                ))
              .getSingleOrNull();
          if (dupItem != null) continue;
          order++;
          await db.into(db.mediaItems).insert(
                MediaItemsCompanion.insert(
                  id: UuidV7.generate(),
                  mediaType: ep.mediaType,
                  title: ep.title,
                  containerId: Value(containerId),
                  episodeOrder: Value(order),
                  sourceScheme: 'rss',
                  sourceUri: ep.enclosureUrl,
                  sourceConnId: Value(connId),
                  durationMs: Value(ep.durationMs),
                  updatedAt: now,
                ),
              );
        }
      });

      eventBus?.emit(
        MediaLibraryChangedEvent(
          containerId: containerId,
          reason: 'subscribe_podcast',
        ),
      );
      return Ok<String, EchoError>(containerId);
    } catch (e) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '订阅播客失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  /// Imports chosen episodes from [feed] as standalone audio items (`source_scheme='rss'`).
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

    try {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      final insertedIds = <String>[];

      await db.transaction(() async {
        for (final ep in feed.episodes) {
          if (!selectedEnclosureUrls.contains(ep.enclosureUrl)) continue;
          final dup = await (db.select(db.mediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals('rss') &
                      t.sourceUri.equals(ep.enclosureUrl) &
                      t.isDeleted.equals(false),
                ))
              .getSingleOrNull();
          if (dup != null) continue;

          final mediaId = UuidV7.generate();
          await db.into(db.mediaItems).insert(
                MediaItemsCompanion.insert(
                  id: mediaId,
                  mediaType: ep.mediaType,
                  title: ep.title,
                  sourceScheme: 'rss',
                  sourceUri: ep.enclosureUrl,
                  durationMs: Value(ep.durationMs),
                  updatedAt: now,
                ),
              );
          insertedIds.add(mediaId);
        }
      });

      if (insertedIds.isNotEmpty) {
        eventBus?.emit(
          MediaLibraryChangedEvent(
            mediaId: insertedIds.first,
            reason: 'import_rss_selected',
          ),
        );
      }
      return Ok<List<String>, EchoError>(insertedIds);
    } catch (e) {
      return Err<List<String>, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '导入播客单集失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  /// Fetches the RSS source for [containerId] and appends newly published episodes only.
  Future<Result<RefreshPodcastResult, EchoError>> refreshPodcastContainer(
    String containerId, {
    CancelToken? cancelToken,
  }) async {
    try {
      final container = await (db.select(db.mediaContainers)
            ..where((t) => t.id.equals(containerId)))
          .getSingleOrNull();
      if (container == null || container.rssConnId == null) {
        return const Err<RefreshPodcastResult, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '该剧集未绑定有效的 RSS 订阅源',
          ),
        );
      }

      final connRes = await connections.getConnection(container.rssConnId!);
      if (connRes.isErr || connRes.valueOrNull == null) {
        return const Err<RefreshPodcastResult, EchoError>(
          EchoError(
            code: EchoErrorCode.notFound,
            message: '找不到关联的 RSS 订阅连接',
          ),
        );
      }

      final feedRes = await fetchFeed(
        connRes.valueOrNull!.endpointUrl,
        cancelToken: cancelToken,
      );
      if (feedRes.isErr) {
        return Err<RefreshPodcastResult, EchoError>(feedRes.errorOrNull!);
      }
      final feed = feedRes.valueOrNull!;

      final existingRows = await (db.select(db.mediaItems)
            ..where(
              (t) =>
                  t.containerId.equals(containerId) & t.isDeleted.equals(false),
            ))
          .get();
      final existingUris = existingRows.map((e) => e.sourceUri).toSet();
      var nextOrder = existingRows.fold<int>(
        0,
        (maxVal, e) => e.episodeOrder > maxVal ? e.episodeOrder : maxVal,
      );

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      var added = 0;
      var skipped = 0;
      final ordered = feed.episodes.reversed.toList(growable: false);

      await db.transaction(() async {
        for (final ep in ordered) {
          if (existingUris.contains(ep.enclosureUrl)) {
            skipped++;
            continue;
          }
          final globalDup = await (db.select(db.mediaItems)
                ..where(
                  (t) =>
                      t.sourceScheme.equals('rss') &
                      t.sourceUri.equals(ep.enclosureUrl) &
                      t.isDeleted.equals(false),
                ))
              .getSingleOrNull();
          if (globalDup != null) {
            skipped++;
            continue;
          }

          nextOrder++;
          await db.into(db.mediaItems).insert(
                MediaItemsCompanion.insert(
                  id: UuidV7.generate(),
                  mediaType: ep.mediaType,
                  title: ep.title,
                  containerId: Value(containerId),
                  episodeOrder: Value(nextOrder),
                  sourceScheme: 'rss',
                  sourceUri: ep.enclosureUrl,
                  sourceConnId: Value(container.rssConnId),
                  durationMs: Value(ep.durationMs),
                  updatedAt: now,
                ),
              );
          existingUris.add(ep.enclosureUrl);
          added++;
        }

        if (added > 0) {
          await (db.update(db.mediaContainers)
                ..where((t) => t.id.equals(containerId)))
              .write(MediaContainersCompanion(updatedAt: Value(now)));
        }
      });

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
          totalEpisodeCount: existingRows.length + added,
        ),
      );
    } catch (e) {
      return Err<RefreshPodcastResult, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '刷新播客更新失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }
}
