import 'package:core_foundation/core_foundation.dart';

import 'subtitle_provider_models.dart';

/// Pure port for resolving an IMDb ID (`tt...`) from media title metadata.
abstract interface class ImdbIdLookup {
  Future<Result<String?, EchoError>> resolve({
    required String title,
    List<String> fallbackTitles = const <String>[],
    bool preferSeries = false,
    CancelToken? cancelToken,
  });
}

/// Static code-only descriptors for built-in and custom subtitle search &
/// translation provider protocols.
abstract final class SubtitleProviderDescriptors {
  static const ServiceProviderDescriptor openSubtitlesPublic =
      ServiceProviderDescriptor(
    typeId: ProviderTypeIds.openSubtitlesPublic,
    domain: ServiceDomains.subtitleSearch,
    defaultDisplayName: 'OpenSubtitles',
    subtitle: '免费影视字幕源',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.synced,
  );

  static const ServiceProviderDescriptor assrt = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.assrtOfficial,
    domain: ServiceDomains.subtitleSearch,
    defaultDisplayName: 'Assrt（射手字幕）',
    subtitle: '中文/双语字幕最全，免费 Token 限速 20 次/分钟',
    builtIn: true,
    requiresSecret: true,
    defaultSyncScope: ProviderSyncScope.synced,
    configFields: <ServiceConfigField>[
      ServiceConfigField(
        key: 'apiKey',
        label: 'Assrt Token',
        type: ServiceConfigFieldType.secret,
        hint: '在 assrt.net 免费注册获取 Token',
        required: true,
      ),
    ],
  );

  static const ServiceProviderDescriptor subdl = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.subdlOfficial,
    domain: ServiceDomains.subtitleSearch,
    defaultDisplayName: 'SubDL',
    subtitle: '多语种影视字幕库，免费 Key 每日 50 次下载',
    builtIn: true,
    requiresSecret: true,
    defaultSyncScope: ProviderSyncScope.synced,
    configFields: <ServiceConfigField>[
      ServiceConfigField(
        key: 'apiKey',
        label: 'SubDL API Key',
        type: ServiceConfigFieldType.secret,
        hint: '在 subdl.com 后台免费申请 API Key',
        required: true,
      ),
    ],
  );

  static const ServiceProviderDescriptor openSubtitlesOfficial =
      ServiceProviderDescriptor(
    typeId: ProviderTypeIds.openSubtitlesOfficial,
    domain: ServiceDomains.subtitleSearch,
    defaultDisplayName: 'OpenSubtitles 官方 API',
    subtitle: '官方接口，免费 Key 每日 5 次下载',
    builtIn: true,
    requiresSecret: true,
    defaultSyncScope: ProviderSyncScope.synced,
    configFields: <ServiceConfigField>[
      ServiceConfigField(
        key: 'apiKey',
        label: 'OpenSubtitles API Key',
        type: ServiceConfigFieldType.secret,
        hint: '在 opensubtitles.com 开发者后台获取',
        required: true,
      ),
    ],
  );

  static const ServiceProviderDescriptor echoHttpSubtitle =
      ServiceProviderDescriptor(
    typeId: ProviderTypeIds.echoHttpSubtitle,
    domain: ServiceDomains.subtitleSearch,
    defaultDisplayName: '自定义字幕服务',
    subtitle: '自部署或第三方兼容字幕服务，留空 Key 则无鉴权',
    builtIn: false,
    supportsMultipleInstances: true,
    defaultSyncScope: ProviderSyncScope.synced,
    configFields: <ServiceConfigField>[
      ServiceConfigField(
        key: 'baseUrl',
        label: '服务地址 (Base URL)',
        type: ServiceConfigFieldType.url,
        hint: 'https://your-gateway.workers.dev',
        required: true,
      ),
      ServiceConfigField(
        key: 'apiKey',
        label: 'API Key（可选，留空无鉴权）',
        type: ServiceConfigFieldType.secret,
        hint: '留空时不发送 Authorization 请求头',
      ),
    ],
  );

  static const ServiceProviderDescriptor echoHttpTranslate =
      ServiceProviderDescriptor(
    typeId: ProviderTypeIds.echoHttpTranslate,
    domain: ServiceDomains.subtitleTranslation,
    defaultDisplayName: 'Echo 翻译网关',
    subtitle: '自部署 echo_backend /v1/translate，不填 Key 则无鉴权',
    builtIn: false,
    supportsMultipleInstances: true,
    defaultSyncScope: ProviderSyncScope.synced,
    configFields: <ServiceConfigField>[
      ServiceConfigField(
        key: 'baseUrl',
        label: '网关地址 (Base URL)',
        type: ServiceConfigFieldType.url,
        hint: 'https://your-gateway.workers.dev',
        required: true,
      ),
      ServiceConfigField(
        key: 'apiKey',
        label: 'API Key（可选，留空无鉴权）',
        type: ServiceConfigFieldType.secret,
      ),
    ],
  );

  static const ServiceProviderDescriptor openAiCompatibleTranslate =
      ServiceProviderDescriptor(
    typeId: ProviderTypeIds.openAiCompatibleTranslate,
    domain: ServiceDomains.subtitleTranslation,
    defaultDisplayName: 'OpenAI 兼容 AI 翻译',
    subtitle: '支持 OpenAI / DeepSeek / Ollama 等兼容 Chat Completions 接口',
    builtIn: false,
    supportsMultipleInstances: true,
    defaultSyncScope: ProviderSyncScope.synced,
    configFields: <ServiceConfigField>[
      ServiceConfigField(
        key: 'baseUrl',
        label: 'API Base URL',
        type: ServiceConfigFieldType.url,
        hint: 'https://api.openai.com/v1',
        required: true,
      ),
      ServiceConfigField(
        key: 'model',
        label: '模型名称 (Model)',
        type: ServiceConfigFieldType.text,
        hint: 'gpt-4o-mini / deepseek-chat',
        required: true,
        defaultValue: 'gpt-4o-mini',
      ),
      ServiceConfigField(
        key: 'apiKey',
        label: 'API Key（本地 Ollama 可留空）',
        type: ServiceConfigFieldType.secret,
      ),
    ],
  );
}

/// Structured subtitle search query passed to every [SubtitleSearchProvider].
final class SubtitleSearchQuery {
  const SubtitleSearchQuery({
    required this.rawQuery,
    this.cleanedTitle = '',
    this.fallbackQueries = const <String>[],
    this.season,
    this.episode,
    this.language,
    this.imdbId,
    this.osdbHash,
    this.fileSizeBytes,
    this.limit = 20,
  });

  final String rawQuery;
  final String cleanedTitle;
  final List<String> fallbackQueries;
  final int? season;
  final int? episode;
  final String? language;
  final String? imdbId;
  final String? osdbHash;
  final int? fileSizeBytes;
  final int limit;

  String get effectiveQuery =>
      cleanedTitle.trim().isNotEmpty ? cleanedTitle.trim() : rawQuery.trim();

  SubtitleSearchQuery copyWith({
    String? rawQuery,
    String? cleanedTitle,
    List<String>? fallbackQueries,
    int? season,
    int? episode,
    String? language,
    String? imdbId,
    String? osdbHash,
    int? fileSizeBytes,
    int? limit,
  }) {
    return SubtitleSearchQuery(
      rawQuery: rawQuery ?? this.rawQuery,
      cleanedTitle: cleanedTitle ?? this.cleanedTitle,
      fallbackQueries: fallbackQueries ?? this.fallbackQueries,
      season: season ?? this.season,
      episode: episode ?? this.episode,
      language: language ?? this.language,
      imdbId: imdbId ?? this.imdbId,
      osdbHash: osdbHash ?? this.osdbHash,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      limit: limit ?? this.limit,
    );
  }
}

/// Per-provider search outcome emitted by [SubtitleSearchProvider].
final class SubtitleProviderSearchResult {
  const SubtitleProviderSearchResult({
    required this.instanceId,
    required this.typeId,
    required this.providerName,
    required this.items,
    this.cached = false,
    this.warnings = const <String>[],
  });

  final String instanceId;
  final String typeId;
  final String providerName;
  final List<OnlineSubtitleCandidate> items;
  final bool cached;
  final List<String> warnings;
}

/// Domain sub-interface for subtitle search & download providers.
abstract interface class SubtitleSearchProvider implements ServiceProvider {
  /// Whether this provider benefits from an IMDb ID lookup before searching.
  bool get requiresImdbId;

  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  });

  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  });
}

/// Domain sub-interface for batch subtitle translation providers.
abstract interface class SubtitleTranslationProvider implements ServiceProvider {
  Future<Result<GatewayTranslationResponse, EchoError>> translateBatch({
    required String sourceLang,
    required String targetLang,
    required List<GatewayTranslationCue> items,
    CancelToken? cancelToken,
  });
}
