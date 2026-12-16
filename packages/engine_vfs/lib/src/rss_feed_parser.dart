import 'dart:io' show HttpDate;

import 'package:core_foundation/core_foundation.dart';
import 'package:xml/xml.dart';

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

/// Parses RSS 2.0 (`<item><enclosure>`) and Atom 1.0 (`<entry><link rel="enclosure">`).
final class RssFeedParser {
  static Result<ParsedPodcastFeed, EchoError> parse(
    String xmlBody, {
    required Uri baseUri,
  }) {
    final trimmed = xmlBody.trim();
    if (trimmed.isEmpty) {
      return const Err<ParsedPodcastFeed, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'RSS 订阅源内容为空'),
      );
    }

    try {
      final doc = XmlDocument.parse(trimmed);
      final root = doc.rootElement;
      final rootName = root.localName.toLowerCase();

      if (rootName == 'rss' || _firstChild(root, 'channel') != null) {
        final channel =
            rootName == 'channel' ? root : _firstChild(root, 'channel');
        if (channel == null) {
          return const Err<ParsedPodcastFeed, EchoError>(
            EchoError(code: EchoErrorCode.invalidInput, message: '缺少 RSS channel 节点'),
          );
        }
        return Ok<ParsedPodcastFeed, EchoError>(
          _parseRssChannel(channel, baseUri),
        );
      }

      if (rootName == 'feed') {
        return Ok<ParsedPodcastFeed, EchoError>(_parseAtomFeed(root, baseUri));
      }

      return const Err<ParsedPodcastFeed, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '不支持的订阅源格式（仅支持 RSS 2.0 或 Atom）',
        ),
      );
    } catch (e) {
      return Err<ParsedPodcastFeed, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '解析 RSS XML 失败',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  static ParsedPodcastFeed _parseRssChannel(XmlElement channel, Uri baseUri) {
    final channelTitle =
        _firstChild(channel, 'title')?.innerText.trim() ?? '未命名播客';
    final channelDesc =
        _firstChild(channel, 'description')?.innerText.trim();

    String? artwork;
    final itunesImg = _firstChild(channel, 'image', namespaceMatch: 'itunes') ??
        _firstChildWithAttr(channel, 'image', 'href');
    final href = itunesImg?.getAttribute('href')?.trim();
    if (href != null && href.isNotEmpty) {
      artwork = _resolveUrl(baseUri, href);
    } else {
      final stdImgUrl = _firstChild(
        _firstChild(channel, 'image') ?? channel,
        'url',
      )?.innerText.trim();
      if (stdImgUrl != null && stdImgUrl.isNotEmpty) {
        artwork = _resolveUrl(baseUri, stdImgUrl);
      }
    }

    final episodes = <ParsedPodcastEpisode>[];
    final seenUrls = <String>{};

    for (final item in channel.children.whereType<XmlElement>()) {
      if (item.localName.toLowerCase() != 'item') continue;
      final enclosure = _firstChild(item, 'enclosure');
      final rawUrl = enclosure?.getAttribute('url')?.trim() ?? '';
      final resolvedUrl = _resolveUrl(baseUri, rawUrl);
      if (resolvedUrl == null || !seenUrls.add(resolvedUrl)) continue;

      final encType = enclosure?.getAttribute('type')?.toLowerCase() ?? '';
      final mediaType = _classifyEpisodeMediaType(resolvedUrl, encType);
      final epTitle = _firstChild(item, 'title')?.innerText.trim() ?? '未命名单集';
      final durationRaw = _firstChild(item, 'duration')?.innerText.trim();
      final pubDateRaw = _firstChild(item, 'pubdate')?.innerText.trim();
      final guid = _firstChild(item, 'guid')?.innerText.trim();
      final summary =
          _firstChild(item, 'summary')?.innerText.trim() ??
              _firstChild(item, 'description')?.innerText.trim();

      episodes.add(
        ParsedPodcastEpisode(
          title: epTitle.isEmpty ? '未命名单集' : epTitle,
          enclosureUrl: resolvedUrl,
          mediaType: mediaType,
          durationMs: parseDurationMs(durationRaw),
          publishedAtMs: _parseDateMs(pubDateRaw),
          guid: (guid != null && guid.isNotEmpty) ? guid : null,
          summary: (summary != null && summary.isNotEmpty) ? summary : null,
        ),
      );
    }

    return ParsedPodcastFeed(
      feedUrl: baseUri.toString(),
      title: channelTitle.isEmpty ? '未命名播客' : channelTitle,
      description:
          (channelDesc != null && channelDesc.isNotEmpty) ? channelDesc : null,
      artworkUrl: artwork,
      episodes: episodes,
    );
  }

  static ParsedPodcastFeed _parseAtomFeed(XmlElement feed, Uri baseUri) {
    final title = _firstChild(feed, 'title')?.innerText.trim() ?? '未命名播客';
    final subtitle = _firstChild(feed, 'subtitle')?.innerText.trim();

    final episodes = <ParsedPodcastEpisode>[];
    final seenUrls = <String>{};

    for (final entry in feed.children.whereType<XmlElement>()) {
      if (entry.localName.toLowerCase() != 'entry') continue;

      XmlElement? encLink;
      for (final link in entry.children.whereType<XmlElement>()) {
        if (link.localName.toLowerCase() != 'link') continue;
        if ((link.getAttribute('rel') ?? '').toLowerCase() == 'enclosure') {
          encLink = link;
          break;
        }
      }
      if (encLink == null) continue;
      final resolvedUrl = _resolveUrl(baseUri, encLink.getAttribute('href') ?? '');
      if (resolvedUrl == null || !seenUrls.add(resolvedUrl)) continue;

      final encType = encLink.getAttribute('type')?.toLowerCase() ?? '';
      final mediaType = _classifyEpisodeMediaType(resolvedUrl, encType);
      final epTitle = _firstChild(entry, 'title')?.innerText.trim() ?? '未命名单集';
      final id = _firstChild(entry, 'id')?.innerText.trim();
      final updatedRaw =
          _firstChild(entry, 'published')?.innerText.trim() ??
              _firstChild(entry, 'updated')?.innerText.trim();
      final summary = _firstChild(entry, 'summary')?.innerText.trim();

      episodes.add(
        ParsedPodcastEpisode(
          title: epTitle.isEmpty ? '未命名单集' : epTitle,
          enclosureUrl: resolvedUrl,
          mediaType: mediaType,
          durationMs: parseDurationMs(_firstChild(entry, 'duration')?.innerText.trim()),
          publishedAtMs: _parseDateMs(updatedRaw),
          guid: (id != null && id.isNotEmpty) ? id : null,
          summary: (summary != null && summary.isNotEmpty) ? summary : null,
        ),
      );
    }

    return ParsedPodcastFeed(
      feedUrl: baseUri.toString(),
      title: title.isEmpty ? '未命名播客' : title,
      description: (subtitle != null && subtitle.isNotEmpty) ? subtitle : null,
      episodes: episodes,
    );
  }

  /// Parses `HH:MM:SS`, `MM:SS`, or plain seconds into milliseconds.
  static int parseDurationMs(String? raw) {
    if (raw == null) return 0;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;
    if (!trimmed.contains(':')) {
      final secs = double.tryParse(trimmed);
      if (secs == null || secs < 0) return 0;
      return (secs * 1000).round();
    }
    final parts = trimmed.split(':').map((p) => double.tryParse(p.trim())).toList();
    if (parts.any((p) => p == null || p < 0)) return 0;
    if (parts.length == 2) {
      return ((parts[0]! * 60 + parts[1]!) * 1000).round();
    }
    if (parts.length == 3) {
      return ((parts[0]! * 3600 + parts[1]! * 60 + parts[2]!) * 1000).round();
    }
    return 0;
  }

  static int? _parseDateMs(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final iso = DateTime.tryParse(raw.trim());
    if (iso != null) return iso.toUtc().millisecondsSinceEpoch;
    try {
      return HttpDate.parse(raw.trim()).toUtc().millisecondsSinceEpoch;
    } catch (_) {
      return null;
    }
  }

  static String? _resolveUrl(Uri baseUri, String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    try {
      final resolved = baseUri.resolve(trimmed);
      if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
      return resolved.toString();
    } catch (_) {
      return null;
    }
  }

  static String _classifyEpisodeMediaType(String url, String contentType) {
    if (contentType.startsWith('video/')) return 'video';
    final lower = url.toLowerCase();
    if (lower.endsWith('.mp4') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.webm')) {
      return 'video';
    }
    return 'audio';
  }

  static XmlElement? _firstChild(
    XmlElement parent,
    String localName, {
    String? namespaceMatch,
  }) {
    final target = localName.toLowerCase();
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.localName.toLowerCase() != target) continue;
      if (namespaceMatch != null &&
          !(child.name.prefix?.toLowerCase().contains(namespaceMatch) ?? false) &&
          !(child.namespaceUri?.toLowerCase().contains(namespaceMatch) ?? false)) {
        continue;
      }
      return child;
    }
    return null;
  }

  static XmlElement? _firstChildWithAttr(
    XmlElement parent,
    String localName,
    String attrName,
  ) {
    final target = localName.toLowerCase();
    for (final child in parent.children.whereType<XmlElement>()) {
      if (child.localName.toLowerCase() == target &&
          child.getAttribute(attrName) != null) {
        return child;
      }
    }
    return null;
  }
}
