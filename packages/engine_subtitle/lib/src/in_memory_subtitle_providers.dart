import 'package:core_foundation/core_foundation.dart';

import 'subtitle_provider_contracts.dart';
import 'subtitle_provider_models.dart';

/// Second pure in-memory [SubtitleSearchProvider] implementation for
/// dual-implementation substitutability contract suites (ADR-0007, #149).
final class InMemorySubtitleSearchProvider
    implements SubtitleSearchProvider, HealthCheckable {
  InMemorySubtitleSearchProvider({
    required this.instance,
    this.descriptor = const ServiceProviderDescriptor(
      typeId: 'fake.subtitle.memory',
      domain: ServiceDomains.subtitleSearch,
      defaultDisplayName: '内存字幕源',
      subtitle: '用于契约与单元测试',
      builtIn: false,
    ),
    this.requiresImdbId = false,
    this.healthHandler,
    this.searchHandler,
    this.downloadHandler,
  });

  @override
  final ServiceProviderInstance instance;

  @override
  final ServiceProviderDescriptor descriptor;

  @override
  final bool requiresImdbId;

  final Future<Result<bool, EchoError>> Function(CancelToken? cancelToken)?
      healthHandler;
  final Future<Result<SubtitleProviderSearchResult, EchoError>> Function(
    SubtitleSearchQuery query,
    CancelToken? cancelToken,
  )? searchHandler;
  final Future<Result<OnlineSubtitleDownloadResponse, EchoError>> Function(
    OnlineSubtitleCandidate candidate,
    CancelToken? cancelToken,
  )? downloadHandler;

  final List<SubtitleSearchQuery> recordedQueries = <SubtitleSearchQuery>[];
  final List<OnlineSubtitleCandidate> recordedDownloads =
      <OnlineSubtitleCandidate>[];
  int healthCallCount = 0;

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    healthCallCount++;
    if (cancelToken?.isCancelled ?? false) {
      return const Err<bool, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }
    if (healthHandler != null) {
      return healthHandler!(cancelToken);
    }
    return const Ok<bool, EchoError>(true);
  }

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    recordedQueries.add(query);
    if (cancelToken?.isCancelled ?? false) {
      return const Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }
    if (searchHandler != null) {
      return searchHandler!(query, cancelToken);
    }
    return Ok<SubtitleProviderSearchResult, EchoError>(
      SubtitleProviderSearchResult(
        instanceId: instance.instanceId,
        typeId: instance.typeId,
        providerName: instance.displayName,
        items: const <OnlineSubtitleCandidate>[],
      ),
    );
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async {
    recordedDownloads.add(candidate);
    if (cancelToken?.isCancelled ?? false) {
      return const Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }
    if (downloadHandler != null) {
      return downloadHandler!(candidate, cancelToken);
    }
    return const Err<OnlineSubtitleDownloadResponse, EchoError>(
      EchoError(code: EchoErrorCode.notFound, message: '未找到字幕文件'),
    );
  }
}

/// Second pure in-memory [SubtitleTranslationProvider] implementation for
/// dual-implementation substitutability contract suites (ADR-0007, #149).
final class InMemorySubtitleTranslationProvider
    implements SubtitleTranslationProvider, HealthCheckable {
  InMemorySubtitleTranslationProvider({
    required this.instance,
    this.descriptor = const ServiceProviderDescriptor(
      typeId: 'fake.translation.memory',
      domain: ServiceDomains.subtitleTranslation,
      defaultDisplayName: '内存翻译源',
      subtitle: '用于契约与单元测试',
      builtIn: false,
    ),
    this.healthHandler,
    this.translateHandler,
  });

  @override
  final ServiceProviderInstance instance;

  @override
  final ServiceProviderDescriptor descriptor;

  final Future<Result<bool, EchoError>> Function(CancelToken? cancelToken)?
      healthHandler;
  final Future<Result<GatewayTranslationResponse, EchoError>> Function(
    String sourceLang,
    String targetLang,
    List<GatewayTranslationCue> items,
    CancelToken? cancelToken,
  )? translateHandler;

  final List<List<GatewayTranslationCue>> recordedBatches =
      <List<GatewayTranslationCue>>[];
  int healthCallCount = 0;

  @override
  Future<Result<bool, EchoError>> checkHealth({
    CancelToken? cancelToken,
  }) async {
    healthCallCount++;
    if (cancelToken?.isCancelled ?? false) {
      return const Err<bool, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }
    if (healthHandler != null) {
      return healthHandler!(cancelToken);
    }
    return const Ok<bool, EchoError>(true);
  }

  @override
  Future<Result<GatewayTranslationResponse, EchoError>> translateBatch({
    required String sourceLang,
    required String targetLang,
    required List<GatewayTranslationCue> items,
    CancelToken? cancelToken,
  }) async {
    recordedBatches.add(List<GatewayTranslationCue>.unmodifiable(items));
    if (cancelToken?.isCancelled ?? false) {
      return const Err<GatewayTranslationResponse, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '请求已取消'),
      );
    }
    if (translateHandler != null) {
      return translateHandler!(sourceLang, targetLang, items, cancelToken);
    }
    final translated = items
        .map(
          (c) => GatewayTranslationCue(
            index: c.index,
            text: '[$targetLang] ${c.text}',
          ),
        )
        .toList(growable: false);
    return Ok<GatewayTranslationResponse, EchoError>(
      GatewayTranslationResponse(
        translations: translated,
        cachedCount: 0,
        translatedCount: translated.length,
      ),
    );
  }
}

/// Pure non-[HealthCheckable] provider stub used to prove connectivity probing
/// returns explicit "不支持连通检测" rather than fake `Ok(true)`.
final class UnsupportedProbeSubtitleProvider implements SubtitleSearchProvider {
  const UnsupportedProbeSubtitleProvider({
    required this.instance,
    this.descriptor = const ServiceProviderDescriptor(
      typeId: 'fake.subtitle.no_probe',
      domain: ServiceDomains.subtitleSearch,
      defaultDisplayName: '无探测字幕源',
      subtitle: '不实现 HealthCheckable',
      builtIn: false,
    ),
  });

  @override
  final ServiceProviderInstance instance;

  @override
  final ServiceProviderDescriptor descriptor;

  @override
  bool get requiresImdbId => false;

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async =>
      Ok<SubtitleProviderSearchResult, EchoError>(
        SubtitleProviderSearchResult(
          instanceId: instance.instanceId,
          typeId: instance.typeId,
          providerName: instance.displayName,
          items: const <OnlineSubtitleCandidate>[],
        ),
      );

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async =>
      const Err<OnlineSubtitleDownloadResponse, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '未找到字幕文件'),
      );
}
