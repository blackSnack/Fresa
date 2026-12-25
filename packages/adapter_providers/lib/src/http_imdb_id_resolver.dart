import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:http/http.dart' as http;

import 'validated_provider_http.dart';

final class _ImdbCacheEntry {
  const _ImdbCacheEntry({
    required this.imdbId,
    required this.expiresAtMs,
  });

  final String? imdbId;
  final int expiresAtMs;
}

final class _SourceGuard {
  int nextAllowedAtMs = 0;
  int consecutiveFailures = 0;
  int openUntilMs = 0;
}

/// Keyless HTTP implementation of [ImdbIdLookup] with bounded in-memory TTL
/// cache, per-source rate limiting, and transient-error circuit breaker.
///
/// Queries TVmaze first (official public TV API returning `externals.imdb`) and
/// falls back to the public IMDb suggestion JSON endpoint for films/movies.
final class HttpImdbIdResolver implements ImdbIdLookup {
  HttpImdbIdResolver({
    http.Client? httpClient,
    Duration ttl = const Duration(days: 7),
    Duration timeout = const Duration(seconds: 6),
    Duration minRequestInterval = const Duration(milliseconds: 250),
    int circuitBreakThreshold = 3,
    Duration circuitCooldown = const Duration(seconds: 30),
    int maxEntries = 256,
    int Function()? nowMs,
    ProviderDnsLookup? dnsLookup,
  })  : _client = httpClient ?? http.Client(),
        _ttlMs = ttl.inMilliseconds,
        _timeout = timeout,
        _minIntervalMs = minRequestInterval.inMilliseconds,
        _circuitBreakThreshold = circuitBreakThreshold,
        _circuitCooldownMs = circuitCooldown.inMilliseconds,
        _maxEntries = maxEntries,
        _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch),
        _dnsLookup = dnsLookup;

  final http.Client _client;
  final int _ttlMs;
  final Duration _timeout;
  final int _minIntervalMs;
  final int _circuitBreakThreshold;
  final int _circuitCooldownMs;
  final int _maxEntries;
  final int Function() _nowMs;
  final ProviderDnsLookup? _dnsLookup;
  final Map<String, _ImdbCacheEntry> _cache = <String, _ImdbCacheEntry>{};
  final Map<String, _SourceGuard> _guards = <String, _SourceGuard>{};

  bool _allowSource(String source) {
    final now = _nowMs();
    final guard = _guards.putIfAbsent(source, _SourceGuard.new);
    if (guard.openUntilMs > now) return false;
    if (guard.nextAllowedAtMs > now) return false;
    guard.nextAllowedAtMs = now + _minIntervalMs;
    return true;
  }

  void _recordSourceOk(String source) {
    final guard = _guards[source];
    if (guard != null) {
      guard.consecutiveFailures = 0;
      guard.openUntilMs = 0;
    }
  }

  void _recordSourceTransientFailure(String source) {
    final guard = _guards.putIfAbsent(source, _SourceGuard.new);
    guard.consecutiveFailures++;
    if (guard.consecutiveFailures >= _circuitBreakThreshold) {
      guard.openUntilMs = _nowMs() + _circuitCooldownMs;
    }
  }

  static final RegExp _imdbPattern = RegExp(r'^tt\d{6,10}$');

  @override
  Future<Result<String?, EchoError>> resolve({
    required String title,
    List<String> fallbackTitles = const <String>[],
    bool preferSeries = false,
    CancelToken? cancelToken,
  }) async {
    final queries = <String>[
      title.trim(),
      ...fallbackTitles.map((e) => e.trim()),
    ].where((q) => q.length >= 2).toList(growable: false);
    if (queries.isEmpty) return const Ok<String?, EchoError>(null);

    final cacheKey =
        '${preferSeries ? 'tv' : 'any'}:${queries.first.toLowerCase()}';
    final now = _nowMs();
    final cached = _cache[cacheKey];
    if (cached != null && cached.expiresAtMs > now) {
      return Ok<String?, EchoError>(cached.imdbId);
    }

    String? resolved;
    for (final query in queries) {
      if (cancelToken?.isCancelled ?? false) {
        return const Ok<String?, EchoError>(null);
      }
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
    return Ok<String?, EchoError>(resolved);
  }

  Future<String?> _queryTvMaze(
    String query, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
    if (!_allowSource('tvmaze')) return null;
    final uri = Uri.https('api.tvmaze.com', '/search/shows', <String, String>{
      'q': query,
    });
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      timeout: _timeout,
      cancelToken: cancelToken,
      dnsLookup: _dnsLookup,
    );
    if (respRes.isErr) {
      if (respRes.errorOrNull!.code == EchoErrorCode.networkError) {
        _recordSourceTransientFailure('tvmaze');
      }
      return null;
    }
    try {
      final resp = respRes.valueOrNull!;
      if (resp.statusCode == 429 || resp.statusCode >= 500) {
        _recordSourceTransientFailure('tvmaze');
        return null;
      }
      if (resp.statusCode != 200) return null;
      _recordSourceOk('tvmaze');
      final decoded = jsonDecode(utf8.decode(resp.body));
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
      _recordSourceTransientFailure('tvmaze');
      return null;
    }
    return null;
  }

  Future<String?> _queryImdbSuggest(
    String query, {
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) return null;
    if (!_allowSource('imdb_suggest')) return null;
    final clean =
        query.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').trim();
    if (clean.isEmpty) return null;
    final firstChar = clean[0];
    final encoded = Uri.encodeComponent(clean.replaceAll(RegExp(r'\s+'), '_'));
    final uri = Uri.parse(
      'https://v3.sg.media-imdb.com/suggestion/$firstChar/$encoded.json',
    );
    final respRes = await ValidatedProviderHttp.send(
      client: _client,
      method: 'GET',
      uri: uri,
      headers: const <String, String>{'Accept': 'application/json'},
      timeout: _timeout,
      cancelToken: cancelToken,
      dnsLookup: _dnsLookup,
    );
    if (respRes.isErr) {
      if (respRes.errorOrNull!.code == EchoErrorCode.networkError) {
        _recordSourceTransientFailure('imdb_suggest');
      }
      return null;
    }
    try {
      final resp = respRes.valueOrNull!;
      if (resp.statusCode == 429 || resp.statusCode >= 500) {
        _recordSourceTransientFailure('imdb_suggest');
        return null;
      }
      if (resp.statusCode != 200) return null;
      _recordSourceOk('imdb_suggest');
      final decoded = jsonDecode(utf8.decode(resp.body));
      if (decoded is! Map<String, dynamic>) return null;
      final items = decoded['d'];
      if (items is! List) return null;
      for (final row in items) {
        if (row is! Map<String, dynamic>) continue;
        final id = (row['id'] as String? ?? '').trim();
        if (_imdbPattern.hasMatch(id)) return id;
      }
    } catch (_) {
      _recordSourceTransientFailure('imdb_suggest');
      return null;
    }
    return null;
  }
}
