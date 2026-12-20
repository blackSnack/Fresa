import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:http/http.dart' as http;

/// Single poster candidate returned by a series cover scraper source.
final class ScrapedCoverCandidate {
  const ScrapedCoverCandidate({
    required this.title,
    required this.imageUrl,
    required this.sourceLabel,
    this.year,
  });

  final String title;
  final String imageUrl;
  final String sourceLabel;
  final String? year;
}

/// Cleans series titles and release-tagged episode filenames into ranked search queries.
final class SeriesTitleParser {
  const SeriesTitleParser._();

  static final RegExp _brackets = RegExp(r'\[[^\]]*\]|\([^)]*\)|【[^】]*】');
  static final RegExp _seasonEpMarker = RegExp(
    r'\b(?:s\d{1,2}\s*e\d{1,3}|s\d{1,2}|e\d{1,3}|ep?\s*\d{1,3}|season\s*\d{1,2}|episode\s*\d{1,3}|第\s*\d+\s*[季集话])\b',
    caseSensitive: false,
  );
  static final RegExp _trailingSeason = RegExp(
    r'[-_\s.]*(?:s\d{1,2}|season\s*\d{1,2}|第\s*\d+\s*季)$',
    caseSensitive: false,
  );
  static final RegExp _releaseNoise = RegExp(
    r'\b(?:2160p|1080p|720p|480p|4k|uhd|hdr|hdr10|dv|bluray|blu-ray|bdrip|brrip|web-dl|webdl|webrip|hdtv|dvdrip|remux|x264|x265|h264|h265|hevc|av1|10bit|8bit|aac|ac3|eac3|ddp\d*(?:\.\d+)?|dts|truehd|atmos|flac|mp3|chs|cht|eng|sub|subs|dual|multi)\b.*$',
    caseSensitive: false,
  );
  static final RegExp _yearToken = RegExp(r'\b(19|20)\d{2}\b');
  static final RegExp _regionSuffix = RegExp(r'\s+(?:US|UK|AU|CA|CN|JP|KR)$', caseSensitive: false);
  static final RegExp _separators = RegExp(r'[._\-]+');
  static final RegExp _nonWordNoise = RegExp(r'[£€¥@#\$%^&*+=|~`]+');
  static final RegExp _multiSpace = RegExp(r'\s+');

  /// Extracts ranked, deduplicated search terms from [seriesTitle] and an
  /// optional [sampleEpisodeTitle] (e.g., `Shameless.US.S01E01.2011.1080p...`).
  static List<String> extractSearchQueries({
    required String seriesTitle,
    String? sampleEpisodeTitle,
  }) {
    final queries = <String>[];
    final seen = <String>{};

    void addCandidate(String raw) {
      final cleaned = raw.replaceAll(_multiSpace, ' ').trim();
      if (cleaned.length < 2) return;
      final key = cleaned.toLowerCase();
      if (seen.add(key)) {
        queries.add(cleaned);
      }
    }

    for (final source in <String?>[seriesTitle, sampleEpisodeTitle]) {
      if (source == null || source.trim().isEmpty) continue;
      final base = _cleanBaseTitle(source);
      if (base.isEmpty) continue;
      addCandidate(base);
      final withoutRegion = base.replaceFirst(_regionSuffix, '').trim();
      if (withoutRegion != base && withoutRegion.length >= 2) {
        addCandidate(withoutRegion);
      }
    }

    return List<String>.unmodifiable(queries);
  }

  static String _cleanBaseTitle(String raw) {
    var out = raw.replaceAll(_brackets, ' ');
    out = out.replaceAll(_separators, ' ');
    out = out.replaceFirst(_trailingSeason, '');
    final epMatch = _seasonEpMarker.firstMatch(out);
    if (epMatch != null && epMatch.start >= 2) {
      out = out.substring(0, epMatch.start);
    }
    final noiseMatch = _releaseNoise.firstMatch(out);
    if (noiseMatch != null && noiseMatch.start >= 2) {
      out = out.substring(0, noiseMatch.start);
    }
    final yearMatch = _yearToken.firstMatch(out);
    if (yearMatch != null && yearMatch.start >= 2) {
      out = out.substring(0, yearMatch.start);
    }
    out = out.replaceAll(_nonWordNoise, ' ');
    out = out.replaceAll(_multiSpace, ' ').trim();
    return out;
  }
}

/// Fetches TV series poster candidates from TVmaze (free), iTunes (free),
/// or TMDB (user-supplied API key / Read Access Token).
final class CoverScraperService {
  CoverScraperService({
    http.Client? httpClient,
    Duration timeout = const Duration(seconds: 8),
  })  : _httpClient = httpClient ?? http.Client(),
        _timeout = timeout;

  final http.Client _httpClient;
  final Duration _timeout;

  static const int maxImageBytes = 8 * 1024 * 1024;

  /// Searches candidate posters according to [settings].
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCandidates({
    required String seriesTitle,
    String? sampleEpisodeTitle,
    required CoverScraperSettings settings,
  }) async {
    if (!settings.enabled) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '剧集封面刮削器已在设置中关闭',
        ),
      );
    }

    final queries = SeriesTitleParser.extractSearchQueries(
      seriesTitle: seriesTitle,
      sampleEpisodeTitle: sampleEpisodeTitle,
    );
    if (queries.isEmpty) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '无法从标题提取有效剧集名称',
        ),
      );
    }

    final providers = switch (settings.provider) {
      CoverScraperSource.tvmaze => const <CoverScraperSource>[
          CoverScraperSource.tvmaze,
        ],
      CoverScraperSource.itunes => const <CoverScraperSource>[
          CoverScraperSource.itunes,
        ],
      CoverScraperSource.tmdb => const <CoverScraperSource>[
          CoverScraperSource.tmdb,
        ],
      CoverScraperSource.auto => <CoverScraperSource>[
          if (settings.tmdbApiKey.trim().isNotEmpty) CoverScraperSource.tmdb,
          CoverScraperSource.tvmaze,
          CoverScraperSource.itunes,
        ],
    };

    if (providers.length == 1 &&
        providers.first == CoverScraperSource.tmdb &&
        settings.tmdbApiKey.trim().isEmpty) {
      return const Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '使用 TMDB 刮削前请先在设置中填写 TMDB API Key',
        ),
      );
    }

    final seenUrls = <String>{};
    final collected = <ScrapedCoverCandidate>[];
    Object? lastError;

    for (final provider in providers) {
      for (final query in queries) {
        try {
          final batch = await switch (provider) {
            CoverScraperSource.tvmaze => _searchTvMaze(query),
            CoverScraperSource.itunes => _searchItunes(query),
            CoverScraperSource.tmdb =>
              _searchTmdb(query, settings.tmdbApiKey.trim()),
            CoverScraperSource.auto =>
              Future<List<ScrapedCoverCandidate>>.value(
                const <ScrapedCoverCandidate>[],
              ),
          };
          for (final item in batch) {
            if (seenUrls.add(item.imageUrl)) {
              collected.add(item);
            }
          }
          if (collected.length >= 8) break;
        } catch (e) {
          lastError = e;
        }
      }
      if (collected.isNotEmpty) break;
    }

    if (collected.isEmpty && lastError != null) {
      return Err<List<ScrapedCoverCandidate>, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '连接封面刮削服务失败，请检查网络或切换刮削源',
          cause: lastError,
        ),
      );
    }

    return Ok<List<ScrapedCoverCandidate>, EchoError>(collected);
  }

  /// Downloads raw JPEG/PNG poster bytes with basic content-type and size guards.
  Future<Result<Uint8List, EchoError>> downloadImage(String imageUrl) async {
    final uri = Uri.tryParse(imageUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '无效的封面图片地址',
        ),
      );
    }
    try {
      final resp = await _httpClient.get(uri).timeout(_timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.networkError,
            message: '下载封面失败 (HTTP ${resp.statusCode})',
          ),
        );
      }
      final bytes = resp.bodyBytes;
      if (bytes.isEmpty || bytes.length > maxImageBytes) {
        return const Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '封面图片体积异常',
          ),
        );
      }
      final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
      final isImageHeader = contentType.startsWith('image/') ||
          _looksLikeImageBytes(bytes);
      if (!isImageHeader) {
        return const Err<Uint8List, EchoError>(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '返回内容不是有效的图片格式',
          ),
        );
      }
      return Ok<Uint8List, EchoError>(bytes);
    } catch (e) {
      return Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.networkError,
          message: '下载封面图片失败',
          cause: e,
        ),
      );
    }
  }

  static bool _looksLikeImageBytes(Uint8List bytes) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return true; // JPEG
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return true; // PNG
    }
    return false;
  }

  Future<List<ScrapedCoverCandidate>> _searchTvMaze(String query) async {
    final uri = Uri.https('api.tvmaze.com', '/search/shows', {'q': query});
    final resp = await _httpClient.get(uri).timeout(_timeout);
    if (resp.statusCode != 200) {
      throw StateError('TVmaze HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! List) return const <ScrapedCoverCandidate>[];
    final out = <ScrapedCoverCandidate>[];
    for (final entry in decoded.take(6)) {
      if (entry is! Map) continue;
      final show = entry['show'];
      if (show is! Map) continue;
      final image = show['image'];
      if (image is! Map) continue;
      final url = (image['original'] ?? image['medium'])?.toString() ?? '';
      if (url.isEmpty) continue;
      final name = (show['name']?.toString() ?? query).trim();
      final premiered = show['premiered']?.toString() ?? '';
      out.add(
        ScrapedCoverCandidate(
          title: name,
          imageUrl: url,
          sourceLabel: 'TVmaze',
          year: premiered.length >= 4 ? premiered.substring(0, 4) : null,
        ),
      );
    }
    return out;
  }

  Future<List<ScrapedCoverCandidate>> _searchItunes(String query) async {
    final uri = Uri.https('itunes.apple.com', '/search', {
      'term': query,
      'entity': 'tvSeason',
      'limit': '6',
    });
    final resp = await _httpClient.get(uri).timeout(_timeout);
    if (resp.statusCode != 200) {
      throw StateError('iTunes HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map) return const <ScrapedCoverCandidate>[];
    final results = decoded['results'];
    if (results is! List) return const <ScrapedCoverCandidate>[];
    final out = <ScrapedCoverCandidate>[];
    for (final entry in results) {
      if (entry is! Map) continue;
      final rawUrl = entry['artworkUrl100']?.toString() ?? '';
      if (rawUrl.isEmpty) continue;
      final hiRes = rawUrl.replaceAll('100x100bb', '600x600bb');
      final name = (entry['collectionName']?.toString() ?? query).trim();
      final released = entry['releaseDate']?.toString() ?? '';
      out.add(
        ScrapedCoverCandidate(
          title: name,
          imageUrl: hiRes,
          sourceLabel: 'iTunes',
          year: released.length >= 4 ? released.substring(0, 4) : null,
        ),
      );
    }
    return out;
  }

  Future<List<ScrapedCoverCandidate>> _searchTmdb(
    String query,
    String apiKey,
  ) async {
    final isBearer = apiKey.split('.').length == 3 && apiKey.length > 60;
    final params = <String, String>{
      'query': query,
      'language': 'zh-CN',
      if (!isBearer) 'api_key': apiKey,
    };
    final uri = Uri.https('api.themoviedb.org', '/3/search/tv', params);
    final resp = await _httpClient
        .get(
          uri,
          headers: isBearer
              ? <String, String>{'Authorization': 'Bearer $apiKey'}
              : null,
        )
        .timeout(_timeout);
    if (resp.statusCode != 200) {
      throw StateError('TMDB HTTP ${resp.statusCode}');
    }
    final decoded = jsonDecode(resp.body);
    if (decoded is! Map) return const <ScrapedCoverCandidate>[];
    final results = decoded['results'];
    if (results is! List) return const <ScrapedCoverCandidate>[];
    final out = <ScrapedCoverCandidate>[];
    for (final entry in results.take(6)) {
      if (entry is! Map) continue;
      final posterPath = entry['poster_path']?.toString() ?? '';
      if (posterPath.isEmpty) continue;
      final name =
          (entry['name'] ?? entry['original_name'] ?? query).toString().trim();
      final firstAir = entry['first_air_date']?.toString() ?? '';
      out.add(
        ScrapedCoverCandidate(
          title: name,
          imageUrl: 'https://image.tmdb.org/t/p/w500$posterPath',
          sourceLabel: 'TMDB',
          year: firstAir.length >= 4 ? firstAir.substring(0, 4) : null,
        ),
      );
    }
    return out;
  }
}
