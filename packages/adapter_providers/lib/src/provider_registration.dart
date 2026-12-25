import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:http/http.dart' as http;

import 'cover_scraper_adapters.dart';
import 'subtitle_search_adapters.dart';
import 'subtitle_translation_adapters.dart';
import 'validated_provider_http.dart';

/// Registers all built-in and custom subtitle search & translation provider
/// factories onto [registry].
void registerBuiltInSubtitleProviders(
  ServiceProviderRegistry registry, {
  required SecretStore secretStore,
  http.Client? httpClient,
  ProviderDnsLookup? dnsLookup,
}) {
  registry.register(
    descriptor: SubtitleProviderDescriptors.openSubtitlesPublic,
    factory: (inst) => OpenSubtitlesPublicProvider(
      instance: inst,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: SubtitleProviderDescriptors.assrt,
    factory: (inst) => AssrtSubtitleProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: SubtitleProviderDescriptors.subdl,
    factory: (inst) => SubDlSubtitleProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: SubtitleProviderDescriptors.openSubtitlesOfficial,
    factory: (inst) => OpenSubtitlesOfficialProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: SubtitleProviderDescriptors.echoHttpSubtitle,
    factory: (inst) => EchoHttpSubtitleProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
      dnsLookup: dnsLookup,
    ),
  );
  registry.register(
    descriptor: SubtitleProviderDescriptors.echoHttpTranslate,
    factory: (inst) => EchoHttpTranslationProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
      dnsLookup: dnsLookup,
    ),
  );
  registry.register(
    descriptor: SubtitleProviderDescriptors.openAiCompatibleTranslate,
    factory: (inst) => OpenAiCompatibleTranslationProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
      dnsLookup: dnsLookup,
    ),
  );
}

/// Registers built-in cover scraper provider factories onto [registry].
void registerBuiltInCoverScraperProviders(
  ServiceProviderRegistry registry, {
  required SecretStore secretStore,
  http.Client? httpClient,
}) {
  registry.register(
    descriptor: CoverScraperDescriptors.tvmaze,
    factory: (inst) => TvMazeCoverProvider(
      instance: inst,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: CoverScraperDescriptors.itunes,
    factory: (inst) => ItunesCoverProvider(
      instance: inst,
      httpClient: httpClient,
    ),
  );
  registry.register(
    descriptor: CoverScraperDescriptors.tmdb,
    factory: (inst) => TmdbCoverProvider(
      instance: inst,
      secretStore: secretStore,
      httpClient: httpClient,
    ),
  );
}

/// Registers all subtitle search, subtitle translation, and cover scraper
/// adapters onto [registry].
void registerAllBuiltInContentProviders(
  ServiceProviderRegistry registry, {
  required SecretStore secretStore,
  http.Client? httpClient,
  ProviderDnsLookup? dnsLookup,
}) {
  registerBuiltInSubtitleProviders(
    registry,
    secretStore: secretStore,
    httpClient: httpClient,
    dnsLookup: dnsLookup,
  );
  registerBuiltInCoverScraperProviders(
    registry,
    secretStore: secretStore,
    httpClient: httpClient,
  );
}

/// Executes a manual connectivity probe for an enabled, configured [instance].
///
/// Never returns fake `Ok(true)` when a provider does not implement
/// [HealthCheckable]; returns an explicit `不支持连通检测` error instead.
Future<Result<bool, EchoError>> probeProviderHealth(
  ServiceProviderRegistry registry,
  ServiceProviderInstance instance, {
  CancelToken? cancelToken,
}) async {
  if (!instance.enabled) {
    return const Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '请先启用该供应商后再检测连通',
      ),
    );
  }
  final descriptor = registry.descriptorFor(instance.typeId);
  if (!isServiceProviderConfigured(instance, descriptor: descriptor)) {
    return const Err<bool, EchoError>(
      EchoError(
        code: EchoErrorCode.invalidInput,
        message: '请先完成配置后再检测连通',
      ),
    );
  }
  final built = registry.build(instance);
  if (built is HealthCheckable) {
    return (built as HealthCheckable).checkHealth(cancelToken: cancelToken);
  }
  return const Err<bool, EchoError>(
    EchoError(
      code: EchoErrorCode.resourceUnavailable,
      message: '不支持连通检测',
    ),
  );
}
