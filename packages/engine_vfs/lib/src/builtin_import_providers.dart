import 'package:core_foundation/core_foundation.dart';

import 'media_import_provider.dart';
import 'rss_models.dart';
import 'vfs_models.dart';

/// Static code-only descriptors for built-in media import providers.
///
/// All built-in local/LAN/feed importers default to
/// [ProviderSyncScope.deviceLocal].
abstract final class BuiltInImportDescriptors {
  static const ServiceProviderDescriptor local = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.localImport,
    domain: ServiceDomains.mediaImport,
    defaultDisplayName: '本地导入',
    subtitle: '引用本地视频、音频或剧集目录（绝不复制大文件）',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.deviceLocal,
  );

  static const ServiceProviderDescriptor smb = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.smbImport,
    domain: ServiceDomains.mediaImport,
    defaultDisplayName: 'SMB',
    subtitle: '局域网 SMB 共享目录浏览与流式播放',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.deviceLocal,
  );

  static const ServiceProviderDescriptor webdav = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.webdavImport,
    domain: ServiceDomains.mediaImport,
    defaultDisplayName: 'WebDAV',
    subtitle: 'HTTP/HTTPS WebDAV 存储浏览与流式播放',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.deviceLocal,
  );

  static const ServiceProviderDescriptor rss = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.rssImport,
    domain: ServiceDomains.mediaImport,
    defaultDisplayName: 'RSS 播客',
    subtitle: '订阅 RSS 播客频道或单集导入',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.deviceLocal,
  );

  static const ServiceProviderDescriptor directUrl = ServiceProviderDescriptor(
    typeId: ProviderTypeIds.directUrlImport,
    domain: ServiceDomains.mediaImport,
    defaultDisplayName: '在线视频链接',
    subtitle: '校验并流式导入 .m3u8 / .mp4 直链',
    builtIn: true,
    defaultSyncScope: ProviderSyncScope.deviceLocal,
  );
}

/// Thin registration wrapper for local path/bookmark imports.
final class LocalMediaImportProvider implements MediaImportProvider {
  const LocalMediaImportProvider({required this.instance});

  @override
  ServiceProviderDescriptor get descriptor => BuiltInImportDescriptors.local;

  @override
  final ServiceProviderInstance instance;
}

/// Thin registration wrapper over [VfsAdapter] for SMB/WebDAV browsing & streaming.
final class VfsMediaImportProvider
    implements
        BrowsableImportProvider,
        StreamableImportProvider,
        HealthCheckable {
  const VfsMediaImportProvider({
    required this.descriptor,
    required this.instance,
    this.adapter,
  });

  @override
  final ServiceProviderDescriptor descriptor;

  @override
  final ServiceProviderInstance instance;

  final VfsAdapter? adapter;

  @override
  Future<Result<bool, EchoError>> checkHealth({CancelToken? cancelToken}) async {
    final a = adapter;
    if (a == null) {
      return const Err<bool, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '尚未绑定远程连接适配器'),
      );
    }
    final res = await a.testConnection(cancelToken: cancelToken);
    return res.map((_) => true);
  }

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async {
    final a = adapter;
    if (a == null) {
      return const Err<List<VfsEntry>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '尚未绑定远程连接适配器'),
      );
    }
    return a.listDirectory(dirPath, cancelToken: cancelToken);
  }

  @override
  Future<Result<MediaStreamDescriptor, EchoError>> prepareStream(
    ImportIntent intent, {
    CancelToken? cancelToken,
  }) async {
    final uri = intent.sourceUrl;
    final a = adapter;
    if (uri == null || a == null) {
      return const Err<MediaStreamDescriptor, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '缺少可播放的远程流地址'),
      );
    }
    return Ok<MediaStreamDescriptor, EchoError>(
      MediaStreamDescriptor(
        uri: uri,
        headers: a.buildPlaybackHeaders(),
      ),
    );
  }
}

/// Thin registration wrapper over [RssFeedClient] for RSS subscriptions.
final class RssMediaImportProvider implements SubscribableImportProvider {
  const RssMediaImportProvider({
    required this.instance,
    this.feedClient,
  });

  @override
  ServiceProviderDescriptor get descriptor => BuiltInImportDescriptors.rss;

  @override
  final ServiceProviderInstance instance;

  final RssFeedClient? feedClient;

  @override
  Future<Result<List<ResolvedMediaManifest>, EchoError>> fetchUpdates(
    Uri feedUrl, {
    DateTime? since,
    CancelToken? cancelToken,
  }) async {
    final policy = OutboundUrlPolicy.validate(
      feedUrl,
      allowPrivateNetwork: instance.allowPrivateNetwork,
    );
    if (policy.isErr) {
      return Err<List<ResolvedMediaManifest>, EchoError>(policy.errorOrNull!);
    }
    final client = feedClient;
    if (client == null) {
      return const Err<List<ResolvedMediaManifest>, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '尚未绑定 RSS 订阅适配器'),
      );
    }
    final feedRes = await client.fetchFeed(
      policy.valueOrNull!.toString(),
      cancelToken: cancelToken,
    );
    if (feedRes.isErr) {
      return Err<List<ResolvedMediaManifest>, EchoError>(feedRes.errorOrNull!);
    }
    final sinceMs = since?.toUtc().millisecondsSinceEpoch;
    final manifests = <ResolvedMediaManifest>[];
    for (final ep in feedRes.valueOrNull!.episodes) {
      if (sinceMs != null &&
          ep.publishedAtMs != null &&
          ep.publishedAtMs! <= sinceMs) {
        continue;
      }
      final encUri = Uri.tryParse(ep.enclosureUrl);
      if (encUri == null) continue;
      manifests.add(
        ResolvedMediaManifest(
          manifestId: 'rss_${ep.guid ?? ep.enclosureUrl}',
          sourceUrl: encUri,
          providerInstanceId: instance.instanceId,
          title: ep.title,
          durationMs: ep.durationMs > 0 ? ep.durationMs : null,
          canStream: true,
          canDownload: true,
        ),
      );
    }
    return Ok<List<ResolvedMediaManifest>, EchoError>(manifests);
  }
}

/// Thin registration wrapper over direct stream URLs enforcing [OutboundUrlPolicy].
final class DirectUrlMediaImportProvider
    implements UrlResolvableImportProvider, StreamableImportProvider {
  const DirectUrlMediaImportProvider({required this.instance});

  @override
  ServiceProviderDescriptor get descriptor =>
      BuiltInImportDescriptors.directUrl;

  @override
  final ServiceProviderInstance instance;

  @override
  Future<Result<ResolvedMediaManifest, EchoError>> resolveUrl(
    Uri url, {
    CancelToken? cancelToken,
  }) async {
    final policy = OutboundUrlPolicy.validate(
      url,
      allowPrivateNetwork: instance.allowPrivateNetwork,
    );
    if (policy.isErr) {
      return Err<ResolvedMediaManifest, EchoError>(policy.errorOrNull!);
    }
    final uri = policy.valueOrNull!;
    final title =
        uri.pathSegments.isNotEmpty ? uri.pathSegments.last : uri.host;
    return Ok<ResolvedMediaManifest, EchoError>(
      ResolvedMediaManifest(
        manifestId: 'direct_${UuidV7.generate()}',
        sourceUrl: uri,
        providerInstanceId: instance.instanceId,
        title: title,
        canStream: true,
        canDownload: true,
      ),
    );
  }

  @override
  Future<Result<MediaStreamDescriptor, EchoError>> prepareStream(
    ImportIntent intent, {
    CancelToken? cancelToken,
  }) async {
    final uri = intent.sourceUrl;
    if (uri == null) {
      return const Err<MediaStreamDescriptor, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '缺少直链 URL'),
      );
    }
    final policy = OutboundUrlPolicy.validate(
      uri,
      allowPrivateNetwork: instance.allowPrivateNetwork,
    );
    if (policy.isErr) {
      return Err<MediaStreamDescriptor, EchoError>(policy.errorOrNull!);
    }
    return Ok<MediaStreamDescriptor, EchoError>(
      MediaStreamDescriptor(uri: policy.valueOrNull!),
    );
  }
}

/// Registers existing built-in media import provider factories onto [registry].
void registerBuiltInMediaImportProviders(
  ServiceProviderRegistry registry, {
  VfsAdapter Function(ServiceProviderInstance instance)? vfsAdapterBuilder,
  RssFeedClient Function(ServiceProviderInstance instance)? rssClientBuilder,
}) {
  registry.register(
    descriptor: BuiltInImportDescriptors.local,
    factory: (inst) => LocalMediaImportProvider(instance: inst),
  );
  registry.register(
    descriptor: BuiltInImportDescriptors.smb,
    factory: (inst) => VfsMediaImportProvider(
      descriptor: BuiltInImportDescriptors.smb,
      instance: inst,
      adapter: vfsAdapterBuilder?.call(inst),
    ),
  );
  registry.register(
    descriptor: BuiltInImportDescriptors.webdav,
    factory: (inst) => VfsMediaImportProvider(
      descriptor: BuiltInImportDescriptors.webdav,
      instance: inst,
      adapter: vfsAdapterBuilder?.call(inst),
    ),
  );
  registry.register(
    descriptor: BuiltInImportDescriptors.rss,
    factory: (inst) => RssMediaImportProvider(
      instance: inst,
      feedClient: rssClientBuilder?.call(inst),
    ),
  );
  registry.register(
    descriptor: BuiltInImportDescriptors.directUrl,
    factory: (inst) => DirectUrlMediaImportProvider(instance: inst),
  );
}
