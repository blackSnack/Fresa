import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('MediaImportProvider seams & built-in registration (#47)', () {
    test('registers built-in import providers and exposes capabilities strictly via interfaces', () async {
      final registry = ServiceProviderRegistry();
      registerBuiltInMediaImportProviders(registry);

      final instances = <ServiceProviderInstance>[
        const ServiceProviderInstance(
          instanceId: 'imp_local',
          domain: ServiceDomains.mediaImport,
          typeId: ProviderTypeIds.localImport,
          displayName: '本地导入',
          enabled: true,
          syncScope: ProviderSyncScope.deviceLocal,
        ),
        const ServiceProviderInstance(
          instanceId: 'imp_webdav',
          domain: ServiceDomains.mediaImport,
          typeId: ProviderTypeIds.webdavImport,
          displayName: 'WebDAV',
          enabled: true,
          syncScope: ProviderSyncScope.deviceLocal,
        ),
        const ServiceProviderInstance(
          instanceId: 'imp_rss',
          domain: ServiceDomains.mediaImport,
          typeId: ProviderTypeIds.rssImport,
          displayName: 'RSS 播客',
          enabled: true,
          syncScope: ProviderSyncScope.deviceLocal,
        ),
        const ServiceProviderInstance(
          instanceId: 'imp_direct',
          domain: ServiceDomains.mediaImport,
          typeId: ProviderTypeIds.directUrlImport,
          displayName: '在线视频链接',
          enabled: true,
          syncScope: ProviderSyncScope.deviceLocal,
        ),
      ];

      final built = registry.buildForDomain<MediaImportProvider>(
        ServiceDomains.mediaImport,
        instances,
      );
      expect(built.length, 4);

      final local = built.firstWhere((p) => p.instance.instanceId == 'imp_local');
      expect(local is BrowsableImportProvider, isFalse);
      expect(local is UrlResolvableImportProvider, isFalse);

      final webdav = built.firstWhere((p) => p.instance.instanceId == 'imp_webdav');
      expect(webdav is BrowsableImportProvider, isTrue);
      expect(webdav is StreamableImportProvider, isTrue);

      final rss = built.firstWhere((p) => p.instance.instanceId == 'imp_rss');
      expect(rss is SubscribableImportProvider, isTrue);

      final direct = built.firstWhere((p) => p.instance.instanceId == 'imp_direct');
      expect(direct is UrlResolvableImportProvider, isTrue);
      expect(direct is StreamableImportProvider, isTrue);

      final resolved = await (direct as UrlResolvableImportProvider).resolveUrl(
        Uri.parse('https://example.com/lesson/sample.mp4'),
      );
      expect(resolved.isOk, isTrue);
      expect(resolved.valueOrNull!.canStream, isTrue);
      expect(resolved.valueOrNull!.title, 'sample.mp4');

      // Blocks private SSRF direct URL unless explicitly allowed.
      final blocked = await direct.resolveUrl(
        Uri.parse('http://127.0.0.1:8080/secret.mp4'),
      );
      expect(blocked.errorOrNull?.code, EchoErrorCode.permissionDenied);
    });

    test('ResolvedMediaManifest and MediaDownloadReceipt round-trip cleanly via JSON', () {
      final exp = DateTime.now().toUtc().add(const Duration(minutes: 15));
      final manifest = ResolvedMediaManifest(
        manifestId: 'mf-1',
        sourceUrl: Uri.parse('https://example.com/watch?v=1'),
        providerInstanceId: 'yt-pc',
        title: 'English Podcast',
        durationMs: 120000,
        videoStreams: const <MediaVideoStreamOption>[
          MediaVideoStreamOption(
            id: 'v1080',
            label: '1080p MP4',
            width: 1920,
            height: 1080,
          ),
        ],
        audioStreams: const <MediaAudioStreamOption>[
          MediaAudioStreamOption(id: 'a128', label: 'EN 128k', language: 'en'),
        ],
        subtitleTracks: const <MediaSubtitleTrackOption>[
          MediaSubtitleTrackOption(id: 's_en', language: 'en', label: 'English'),
        ],
        canStream: false,
        canDownload: true,
        expiresAt: exp,
      );

      final restored = ResolvedMediaManifest.fromJson(manifest.toJson());
      expect(restored.manifestId, 'mf-1');
      expect(restored.videoStreams.single.id, 'v1080');
      expect(restored.audioStreams.single.id, 'a128');
      expect(restored.subtitleTracks.single.id, 's_en');
      expect(restored.isExpired(), isFalse);

      const receipt = MediaDownloadReceipt(
        localMediaPath: 'C:/Echo/podcast.mp4',
        subtitlePaths: <String>['C:/Echo/podcast.en.srt'],
        title: 'English Podcast',
        hostDeviceId: 'pc-win11',
      );
      final restoredReceipt = MediaDownloadReceipt.fromJson(receipt.toJson());
      expect(restoredReceipt.hostDeviceId, 'pc-win11');
      expect(restoredReceipt.subtitlePaths.single, 'C:/Echo/podcast.en.srt');
    });
  });
}
