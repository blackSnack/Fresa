import 'dart:async';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

final class _FakeProvider implements ServiceProvider, HealthCheckable {
  _FakeProvider(this.descriptor, this.instance);

  @override
  final ServiceProviderDescriptor descriptor;

  @override
  final ServiceProviderInstance instance;

  @override
  Future<Result<bool, EchoError>> checkHealth({CancelToken? cancelToken}) async {
    return const Ok<bool, EchoError>(true);
  }
}

void main() {
  group('ServiceProviderRegistry & Instance', () {
    test('separates typeId from instanceId, sorts by priority, ignores unknown types', () {
      final registry = ServiceProviderRegistry();
      const desc = ServiceProviderDescriptor(
        typeId: ProviderTypeIds.echoHttpSubtitle,
        domain: ServiceDomains.subtitleSearch,
        defaultDisplayName: 'Echo 字幕服务',
        subtitle: '自定义 Echo HTTP 字幕网关',
        builtIn: false,
        supportsMultipleInstances: true,
      );
      registry.register(
        descriptor: desc,
        factory: (inst) => _FakeProvider(desc, inst),
      );

      final instances = <ServiceProviderInstance>[
        const ServiceProviderInstance(
          instanceId: 'inst-b',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: 'B Gateway',
          enabled: true,
          priority: 20,
          config: <String, Object?>{'baseUrl': 'https://b.example.com'},
        ),
        const ServiceProviderInstance(
          instanceId: 'inst-a',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: 'A Gateway',
          enabled: true,
          priority: 10,
          config: <String, Object?>{'baseUrl': 'https://a.example.com'},
        ),
        const ServiceProviderInstance(
          instanceId: 'inst-disabled',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: 'Disabled',
          enabled: false,
          priority: 1,
        ),
        const ServiceProviderInstance(
          instanceId: 'inst-future-plugin',
          domain: ServiceDomains.subtitleSearch,
          typeId: 'plugin.future.stremio_v2',
          displayName: 'Future Plugin',
          enabled: true,
          priority: 0,
        ),
      ];

      final built = registry.buildForDomain<_FakeProvider>(
        ServiceDomains.subtitleSearch,
        instances,
      );
      expect(built.map((p) => p.instance.instanceId), <String>['inst-a', 'inst-b']);
      final ServiceProvider firstProvider = built.first;
      expect(firstProvider is HealthCheckable, isTrue);
      expect(built.first.instance.baseUrl, 'https://a.example.com');
    });

    test('ProviderSyncScope safely defaults unknown values to deviceLocal', () {
      expect(ProviderSyncScope.fromDbValue('synced'), ProviderSyncScope.synced);
      expect(
        ProviderSyncScope.fromDbValue('synced_without_secret'),
        ProviderSyncScope.syncedWithoutSecret,
      );
      expect(
        ProviderSyncScope.fromDbValue('future_unknown_scope'),
        ProviderSyncScope.deviceLocal,
      );
    });
  });

  group('TaskHandle & EchoErrorCode', () {
    test('TaskHandle exposes progress stream, typed result, and cancellation', () async {
      final token = CancelToken();
      final controller = StreamController<TaskProgress>();
      final handle = TaskHandle<String>(
        progress: controller.stream,
        result: Future<Result<String, EchoError>>.value(
          const Ok<String, EchoError>('receipt-1'),
        ),
        cancelToken: token,
      );

      final eventsFuture = handle.progress.toList();
      controller.add(const TaskProgress(completed: 50, total: 100));
      controller.add(const TaskProgress(completed: 100, total: 100, isDone: true));
      await controller.close();

      final events = await eventsFuture;
      expect(events.length, 2);
      expect(events.last.fraction, 1.0);
      expect((await handle.result).valueOrNull, 'receipt-1');
      handle.cancel('done');
      expect(token.isCancelled, isTrue);

      expect(EchoErrorCode.values, containsAll(<EchoErrorCode>[
        EchoErrorCode.unsupportedFormat,
        EchoErrorCode.peerOffline,
        EchoErrorCode.permissionDenied,
      ]));
    });
  });

  group('OutboundUrlPolicy', () {
    test('allows public http/https and blocks non-http schemes', () {
      expect(
        OutboundUrlPolicy.validate(Uri.parse('https://api.opensubtitles.com/api/v1')).isOk,
        isTrue,
      );
      expect(
        OutboundUrlPolicy.validate(Uri.parse('file:///etc/passwd')).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
    });

    test('blocks loopback, RFC 1918, and cloud metadata IPs unless allowed', () {
      final blocked = <String>[
        'http://localhost:8080/health',
        'http://127.0.0.1:8787/v1',
        'http://169.254.169.254/latest/meta-data/',
        'http://192.168.1.10/dav',
        'http://10.0.0.5:8000',
        'http://[::1]:8080',
      ];
      for (final raw in blocked) {
        final res = OutboundUrlPolicy.validate(Uri.parse(raw));
        expect(res.isErr, isTrue, reason: 'Expected $raw to be blocked');
        expect(res.errorOrNull?.code, EchoErrorCode.permissionDenied);
      }

      // Explicitly allowed LAN endpoint succeeds.
      expect(
        OutboundUrlPolicy.validate(
          Uri.parse('http://192.168.1.10:8080/dav'),
          allowPrivateNetwork: true,
        ).isOk,
        isTrue,
      );
    });

    test('resolveAndValidate catches DNS rebinding to private IP', () async {
      final res = await OutboundUrlPolicy.resolveAndValidate(
        Uri.parse('https://evil-rebind.example.com/sub'),
        lookup: (_) async => <InternetAddress>[InternetAddress('127.0.0.1')],
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.permissionDenied);
    });
  });

  group('MediaTitleParser', () {
    test('extracts cleaned title, fallback without region, year, season, episode', () {
      final parsed = MediaTitleParser.parse(
        'Shameless.US.S01E02.2011.1080p.WEB-DL.x265.AAC.mkv',
      );
      expect(parsed.cleanedTitle, 'Shameless US');
      expect(parsed.fallbackQueries, contains('Shameless'));
      expect(parsed.season, 1);
      expect(parsed.episode, 2);
      expect(parsed.year, 2011);
    });

    test('parses 1x05 and Chinese season/episode markers', () {
      final xParsed = MediaTitleParser.parse('Friends 2x14 [720p].mp4');
      expect(xParsed.cleanedTitle, 'Friends');
      expect(xParsed.season, 2);
      expect(xParsed.episode, 14);

      final zhParsed = MediaTitleParser.parse('老友记 第1季 第3集.mkv');
      expect(zhParsed.cleanedTitle, '老友记');
      expect(zhParsed.season, 1);
      expect(zhParsed.episode, 3);
    });

    test('handles YouTube-style English learning titles cleanly', () {
      final parsed = MediaTitleParser.parse(
        'Understand FAST English in 2027 [480p].mp4',
      );
      expect(parsed.cleanedTitle, 'Understand FAST English in');
      expect(parsed.season, isNull);
      expect(parsed.episode, isNull);
    });
  });

  group('InMemorySecretStore & EchoLogger redaction', () {
    test('stores, updates, and deletes secrets', () async {
      final store = InMemorySecretStore();
      final refRes = await store.putSecret(plaintext: 'sk-secret-123');
      expect(refRes.isOk, isTrue);
      final ref = refRes.valueOrNull!;
      expect((await store.getSecret(ref)).valueOrNull, 'sk-secret-123');
      await store.deleteSecret(ref);
      expect((await store.getSecret(ref)).valueOrNull, isNull);
    });

    test('EchoLogger redacts api-key and Bearer headers', () {
      final sanitized = EchoLogger.sanitize(
        'Authorization: Bearer abc.def api-key=mysecret123',
      );
      expect(sanitized, isNot(contains('abc.def')));
      expect(sanitized, isNot(contains('mysecret123')));
    });
  });
}
