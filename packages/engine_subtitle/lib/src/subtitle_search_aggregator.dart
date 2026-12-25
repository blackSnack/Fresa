import 'dart:async';

import 'package:core_foundation/core_foundation.dart';

import 'subtitle_provider_contracts.dart';
import 'subtitle_provider_models.dart';

/// Progressive event emitted during concurrent multi-provider subtitle search.
sealed class ProviderSearchEvent {
  const ProviderSearchEvent();
}

final class ProviderSearchStarted extends ProviderSearchEvent {
  const ProviderSearchStarted({
    required this.instanceId,
    required this.providerName,
  });

  final String instanceId;
  final String providerName;
}

final class ProviderSearchSucceeded extends ProviderSearchEvent {
  const ProviderSearchSucceeded({
    required this.result,
  });

  final SubtitleProviderSearchResult result;
}

final class ProviderSearchFailed extends ProviderSearchEvent {
  const ProviderSearchFailed({
    required this.instanceId,
    required this.providerName,
    required this.error,
  });

  final String instanceId;
  final String providerName;
  final EchoError error;
}

final class ProviderSearchAllDone extends ProviderSearchEvent {
  const ProviderSearchAllDone({
    required this.resolvedImdbId,
  });

  final String? resolvedImdbId;
}

final class _CircuitState {
  int consecutiveFailures = 0;
  int openUntilMs = 0;
}

/// Concurrent subtitle search orchestrator with shared IMDb lookup,
/// per-provider isolation, bounded concurrency, circuit breaking, and retry.
final class SubtitleSearchAggregator {
  SubtitleSearchAggregator({
    ImdbIdLookup? imdbResolver,
    this.maxConcurrency = 4,
    this.perProviderTimeout = const Duration(seconds: 10),
    this.circuitBreakThreshold = 3,
    this.circuitCooldown = const Duration(seconds: 60),
    int Function()? nowMs,
  })  : _imdbResolver = imdbResolver,
        _nowMs = nowMs ?? (() => DateTime.now().toUtc().millisecondsSinceEpoch);

  final ImdbIdLookup? _imdbResolver;
  final int maxConcurrency;
  final Duration perProviderTimeout;
  final int circuitBreakThreshold;
  final Duration circuitCooldown;
  final int Function() _nowMs;
  final Map<String, _CircuitState> _circuits = <String, _CircuitState>{};

  /// Fans out [query] concurrently across [providers], emitting per-provider
  /// results immediately as each resolves so slow/failing sources never block
  /// healthy providers.
  Stream<ProviderSearchEvent> searchStream({
    required List<SubtitleSearchProvider> providers,
    required SubtitleSearchQuery query,
    CancelToken? cancelToken,
  }) {
    final controller = StreamController<ProviderSearchEvent>();

    Future<void> run() async {
      try {
        if (providers.isEmpty || (cancelToken?.isCancelled ?? false)) {
          controller.add(ProviderSearchAllDone(resolvedImdbId: query.imdbId));
          await controller.close();
          return;
        }

        for (final provider in providers) {
          controller.add(
            ProviderSearchStarted(
              instanceId: provider.instance.instanceId,
              providerName: provider.instance.displayName,
            ),
          );
        }

        // Resolve shared IMDb ID once if any enabled provider needs it.
        var enrichedQuery = query;
        final needsImdb = _imdbResolver != null &&
            providers.any((p) => p.requiresImdbId) &&
            (query.imdbId ?? '').isEmpty;
        if (needsImdb && !(cancelToken?.isCancelled ?? false)) {
          final imdbRes = await _imdbResolver.resolve(
            title: query.effectiveQuery,
            fallbackTitles: query.fallbackQueries,
            preferSeries: query.season != null || query.episode != null,
            cancelToken: cancelToken,
          );
          final imdbId = imdbRes.valueOrNull;
          if (imdbId != null && imdbId.isNotEmpty) {
            enrichedQuery = query.copyWith(imdbId: imdbId);
          }
        }

        final limit = maxConcurrency <= 0 ? 4 : maxConcurrency;
        var nextIndex = 0;

        Future<void> worker() async {
          while (true) {
            if (cancelToken?.isCancelled ?? false) return;
            final idx = nextIndex++;
            if (idx >= providers.length) return;
            final provider = providers[idx];
            final event = await _runSingle(
              provider,
              enrichedQuery,
              cancelToken: cancelToken,
            );
            if (!controller.isClosed && !(cancelToken?.isCancelled ?? false)) {
              controller.add(event);
            }
          }
        }

        final workerCount =
            providers.length < limit ? providers.length : limit;
        await Future.wait(List<Future<void>>.generate(workerCount, (_) => worker()));

        if (!controller.isClosed) {
          controller.add(
            ProviderSearchAllDone(resolvedImdbId: enrichedQuery.imdbId),
          );
        }
      } finally {
        if (!controller.isClosed) {
          await controller.close();
        }
      }
    }

    unawaited(run());
    return controller.stream;
  }

  /// Retries a single failed [provider], bypassing an open circuit breaker.
  Future<ProviderSearchEvent> retryProvider({
    required SubtitleSearchProvider provider,
    required SubtitleSearchQuery query,
    CancelToken? cancelToken,
  }) async {
    _circuits.remove(provider.instance.instanceId);
    var effective = query;
    if (_imdbResolver != null &&
        provider.requiresImdbId &&
        (query.imdbId ?? '').isEmpty) {
      final imdbRes = await _imdbResolver.resolve(
        title: query.effectiveQuery,
        fallbackTitles: query.fallbackQueries,
        preferSeries: query.season != null || query.episode != null,
        cancelToken: cancelToken,
      );
      final imdb = imdbRes.valueOrNull;
      if (imdb != null) {
        effective = query.copyWith(imdbId: imdb);
      }
    }
    return _runSingle(provider, effective, cancelToken: cancelToken);
  }

  Future<ProviderSearchEvent> _runSingle(
    SubtitleSearchProvider provider,
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    final id = provider.instance.instanceId;
    final name = provider.instance.displayName;
    final now = _nowMs();
    final circuit = _circuits[id];
    if (circuit != null && circuit.openUntilMs > now) {
      return ProviderSearchFailed(
        instanceId: id,
        providerName: name,
        error: const EchoError(
          code: EchoErrorCode.networkError,
          message: '该字幕源连续异常，已临时熔断保护，可点击重试恢复',
        ),
      );
    }

    try {
      final res = await provider
          .search(query, cancelToken: cancelToken)
          .timeout(perProviderTimeout);
      if (res.isOk) {
        _circuits.remove(id);
        return ProviderSearchSucceeded(result: res.valueOrNull!);
      }
      final err = res.errorOrNull!;
      if (_isTransientError(err)) {
        _recordFailure(id);
      }
      return ProviderSearchFailed(
        instanceId: id,
        providerName: name,
        error: err,
      );
    } on TimeoutException {
      _recordFailure(id);
      return ProviderSearchFailed(
        instanceId: id,
        providerName: name,
        error: EchoError(
          code: EchoErrorCode.networkError,
          message: '检索超时（>${perProviderTimeout.inSeconds}s）',
        ),
      );
    } catch (e) {
      _recordFailure(id);
      return ProviderSearchFailed(
        instanceId: id,
        providerName: name,
        error: EchoError(
          code: EchoErrorCode.networkError,
          message: '检索异常',
          cause: e.runtimeType.toString(),
        ),
      );
    }
  }

  static bool _isTransientError(EchoError error) {
    return error.code == EchoErrorCode.networkError;
  }

  void _recordFailure(String instanceId) {
    final state = _circuits.putIfAbsent(instanceId, _CircuitState.new);
    state.consecutiveFailures++;
    if (state.consecutiveFailures >= circuitBreakThreshold) {
      state.openUntilMs = _nowMs() + circuitCooldown.inMilliseconds;
    }
  }

  /// Deduplicates aggregated results across providers for the `全部` tab.
  static List<OnlineSubtitleCandidate> deduplicateAll(
    Iterable<SubtitleProviderSearchResult> results,
  ) {
    final seen = <String>{};
    final out = <OnlineSubtitleCandidate>[];
    for (final batch in results) {
      for (final item in batch.items) {
        final key = '${item.instanceId}|${item.provider}|${item.downloadToken}';
        if (seen.add(key)) {
          out.add(item);
        }
      }
    }
    return List<OnlineSubtitleCandidate>.unmodifiable(out);
  }

  /// Collects unique non-empty provider warnings in emission order.
  static List<String> deduplicateWarnings(
    Iterable<SubtitleProviderSearchResult> results,
  ) {
    final seen = <String>{};
    final out = <String>[];
    for (final batch in results) {
      for (final raw in batch.warnings) {
        final trimmed = raw.trim();
        if (trimmed.isNotEmpty && seen.add(trimmed)) {
          out.add(trimmed);
        }
      }
    }
    return List<String>.unmodifiable(out);
  }
}
