import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:http/http.dart' as http;

final class _ImdbCacheEntry {
  const _ImdbCacheEntry({
    required this.imdbId,
    required this.expiresAtMs,
  });

  final String? imdbId;
  final int expiresAtMs;
}

/// Keyless IMDb ID resolver with bounded in-memory TTL cache.
///
/// Queries TVmaze first (official public TV API returning `externals.imdb`) and
/// falls back to the public IMDb suggestion JSON endpoint for films/movies.
final class ImdbIdResolver {
  ImdbIdResolver({
    http.Client? httpClient,
    Duration ttl = const Duration(days: 7),
    Duration timeout = const Duration(seconds: 6),
    int maxEntries = 256,
    int Function()? nowMs,
  })  : _client = httpClient ?? http.Client(),
        _ttlMs = ttl.inMilliseconds,
        _timeout = timeout,
        _maxEntries = maxEntries,
        _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  final http.Client _client;
  final int _ttlMs;
  final Duration _timeout;
  final int _maxEntries;
  final int Function() _nowMs;
  final Map<String, _ImdbCacheEntry> _cache = <String, _ImdbCacheEntry>{};

  static final RegExp _imdbPattern = RegExp(r'^tt\d{6,10}$');

  /// Resolves an IMDb ID (`tt...`) for [title] (and optional [fallbackTitles]).
  /// Returns `null` cleanly when no film/TV match exists (e.g. YouTube/podcast).
  Future<String?> resolve({
    required String title,
    List<String> fallbackTitles = const <String>[],
    bool preferSeries = false,
    CancelToken? cancelToken,
  }) async {
    final queries = <String>[
      title.trim(),
      ...fallbackTitles.map((e) => e.trim()),
    ].where((q) => q.length >= 2).toList(growable: false);
    if (queries.isEmpty) return null;

    final cacheKey = '${preferSeries ? 'tv' : 'any'}:${queries.first.toLowerCase()}';
    final now = _nowMs();
    final cached = _cache[cacheKey];
    if (cached != null && cached.expiresAtMs > now) {
      return cached.imdbId;
    }

    String? resolved;
    for (final query in queries) {
      if (cancelToken?.isCancelled ?? false) return null;
      if (_imdbPattern.hasMatch(query)) {
        resolved = query;
        break;
      }
      resolved = await _queryTvMaze(query, cancelToken: cancelToken);
      if (resolved != null) break;
      resolved = await _queryImdbSuggest(query, cancelToken: cancelToken);
      if (resolved != null) break;
    }

    if (_cache.length >= _maxEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[cacheKey] = _ImdbCacheEntry(
      imdbId: resolved,
      expiresAtMs: now + _ttlMs,
    );
    return resolved;
  }

  Future<String?> _queryTvMaze(
    String query, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
    final uri = Uri.https('api.tvmaze.com', '/search/shows', <String, String>{
      'q': query,
    });
    if (OutboundUrlPolicy.validate(uri).isErr) return null;
    try {
      final resp = await _client.get(uri).timeout(_timeout);
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      if (decoded is! List) return null;
      for (final row in decoded) {
        if (row is! Map<String, dynamic>) continue;
        final show = row['show'];
        if (show is! Map<String, dynamic>) continue;
        final externals = show['externals'];
        if (externals is! Map<String, dynamic>) continue;
        final imdb = (externals['imdb'] as String? ?? '').trim();
        if (_imdbPattern.hasMatch(imdb)) return imdb;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<String?> _queryImdbSuggest(
    String query, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
    final clean = query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
    if (clean.isEmpty) return null;
    final firstChar = clean[0];
    final encoded = Uri.encodeComponent(clean.replaceAll(RegExp(r'\s+'), '_'));
    final uri = Uri.parse(
      'https://v3.sg.media-imdb.com/suggestion/$firstChar/$encoded.json',
    );
    if (OutboundUrlPolicy.validate(uri).isErr) return null;
    try {
      final resp = await _client.get(
        uri,
        headers: const <String, String>{'Accept': 'application/json'},
      ).timeout(_timeout);
      if (resp.statusCode != 200) return null;
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return null;
      final items = decoded['d'];
      if (items is! List) return null;
      for (final row in items) {
        if (row is! Map<String, dynamic>) continue;
        final id = (row['id'] as String? ?? '').trim();
        if (_imdbPattern.hasMatch(id)) return id;
      }
    } catch (_) {
      return null;
    }
    return null;
  }
}
