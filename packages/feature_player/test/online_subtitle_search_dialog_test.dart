import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _FakeSubProvider implements SubtitleSearchProvider {
  _FakeSubProvider({
    required this.instance,
    this.items = const <OnlineSubtitleCandidate>[],
    this.failOnce = false,
    this.downloadPayload,
  });

  @override
  ServiceProviderDescriptor get descriptor => ServiceProviderDescriptor(
        typeId: instance.typeId,
        domain: ServiceDomains.subtitleSearch,
        defaultDisplayName: instance.displayName,
        subtitle: '',
        builtIn: true,
      );

  @override
  final ServiceProviderInstance instance;

  @override
  bool get requiresImdbId => false;

  final List<OnlineSubtitleCandidate> items;
  bool failOnce;
  final OnlineSubtitleDownloadResponse? downloadPayload;

  @override
  Future<Result<SubtitleProviderSearchResult, EchoError>> search(
    SubtitleSearchQuery query, {
    CancelToken? cancelToken,
  }) async {
    if (failOnce) {
      failOnce = false;
      return const Err<SubtitleProviderSearchResult, EchoError>(
        EchoError(code: EchoErrorCode.networkError, message: '模拟源暂时不可用'),
      );
    }
    return Ok<SubtitleProviderSearchResult, EchoError>(
      SubtitleProviderSearchResult(
        instanceId: instance.instanceId,
        typeId: instance.typeId,
        providerName: instance.displayName,
        items: items,
      ),
    );
  }

  @override
  Future<Result<OnlineSubtitleDownloadResponse, EchoError>> download(
    OnlineSubtitleCandidate candidate, {
    CancelToken? cancelToken,
  }) async {
    if (downloadPayload != null) {
      return Ok<OnlineSubtitleDownloadResponse, EchoError>(downloadPayload!);
    }
    const srt = '1\n00:00:00,500 --> 00:00:02,500\nHello multi provider!\n';
    return Ok<OnlineSubtitleDownloadResponse, EchoError>(
      OnlineSubtitleDownloadResponse(
        fileName: '${candidate.title}.srt',
        format: 'srt',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        cached: false,
      ),
    );
  }
}

Uint8List _zipTwoSubtitles() {
  final a = Archive();
  final srt1 = utf8.encode('1\n00:00:00,500 --> 00:00:02,000\nFirst track.\n');
  final srt2 = utf8.encode('1\n00:00:00,500 --> 00:00:02,000\nSecond EN track.\n');
  a.addFile(ArchiveFile('Friends.S01E01.zh.srt', srt1.length, srt1));
  a.addFile(ArchiveFile('Friends.S01E02.en.srt', srt2.length, srt2));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  group('OnlineSubtitleSearchDialog (#45)', () {
    late EchoDatabase db;
    late ServiceProviderStore store;
    late SubtitleRepository subRepo;

    setUp(() async {
      db = EchoDatabase.inMemory();
      store = ServiceProviderStore(db: db);
      await store.ensureSeededAndMigrated();
      subRepo = SubtitleRepository(db: db);

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Friends.S01E02.1080p.mkv',
              sourceScheme: 'local',
              sourceUri: '/tmp/friends.mkv',
              updatedAt: now,
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    Widget wrapDialog({
      required Size size,
      required ServiceProviderRegistry registry,
      String initialQuery = 'Friends.S01E02.1080p.mkv',
      DeviceClass deviceClass = const DeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
      ),
      VoidCallback? onRequestAi,
      ValueChanged<AlignedSubtitleTrack>? onBound,
    }) {
      return ProviderScope(
        child: EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[EchoStyleRegistry.cobaltLight],
            ),
            home: Scaffold(
              body: SizedBox(
                width: size.width,
                height: size.height,
                child: OnlineSubtitleSearchDialog(
                  mediaId: 'm1',
                  repository: subRepo,
                  initialQuery: initialQuery,
                  providerStore: store,
                  providerRegistry: registry,
                  aggregator: SubtitleSearchAggregator(),
                  onRequestAiSubtitles: onRequestAi,
                  onBound: onBound ?? (_) {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('shows one-time keyless consent prompt when no providers enabled', (tester) async {
      final registry = ServiceProviderRegistry();
      const osv3Desc = SubtitleProviderDescriptors.openSubtitlesPublic;
      registry.register(
        descriptor: osv3Desc,
        factory: (inst) => _FakeSubProvider(
          instance: inst,
          items: <OnlineSubtitleCandidate>[
            OnlineSubtitleCandidate(
              id: 'os1',
              provider: 'opensubtitles_public',
              instanceId: inst.instanceId,
              providerLabel: inst.displayName,
              title: 'Friends.S01E02.en',
              language: 'en',
              format: 'srt',
              downloadCount: 5,
              releaseName: 'Friends.S01E02',
              downloadToken: 'tok-os1',
            ),
          ],
        ),
      );

      await tester.pumpWidget(wrapDialog(size: const Size(900, 700), registry: registry));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('online_sub_consent_view')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('consent_accept_btn')));
      await tester.pumpAndSettle();

      expect(await store.hasKeylessSubtitleConsent(), isTrue);
      expect(find.byKey(const ValueKey<String>('online_sub_wide_layout')), findsOneWidget);
      expect(find.text('Friends.S01E02.en'), findsOneWidget);
    });

    testWidgets('wide layout supports concurrent partial error + single-provider retry; narrow switches to top tabs', (tester) async {
      await store.grantKeylessSubtitleConsent();
      await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'custom_sub_ok',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: '自建源',
          enabled: true,
          priority: 5,
          config: <String, Object?>{'baseUrl': 'https://sub.example.com'},
        ),
      );
      final registry = ServiceProviderRegistry();
      final fakeOsv3 = <String, _FakeSubProvider>{};

      registry.register(
        descriptor: SubtitleProviderDescriptors.echoHttpSubtitle,
        factory: (inst) => _FakeSubProvider(
          instance: inst,
          items: <OnlineSubtitleCandidate>[
            OnlineSubtitleCandidate(
              id: 'c-ok',
              provider: 'echo_http',
              instanceId: inst.instanceId,
              providerLabel: inst.displayName,
              title: 'Custom Hit',
              language: 'en',
              format: 'srt',
              downloadCount: 1,
              releaseName: 'Custom',
              downloadToken: 't1',
            ),
          ],
        ),
      );
      registry.register(
        descriptor: SubtitleProviderDescriptors.openSubtitlesPublic,
        factory: (inst) => fakeOsv3.putIfAbsent(
          inst.instanceId,
          () => _FakeSubProvider(
            instance: inst,
            failOnce: true,
            items: <OnlineSubtitleCandidate>[
              OnlineSubtitleCandidate(
                id: 'os-retry-ok',
                provider: 'opensubtitles_public',
                instanceId: inst.instanceId,
                providerLabel: inst.displayName,
                title: 'OS Retry Hit',
                language: 'en',
                format: 'srt',
                downloadCount: 2,
                releaseName: 'OS',
                downloadToken: 't2',
              ),
            ],
          ),
        ),
      );

      // Wide desktop layout auto-searches immediately on open
      await tester.pumpWidget(wrapDialog(size: const Size(960, 720), registry: registry));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('online_sub_wide_layout')), findsOneWidget);
      expect(find.text('Custom Hit'), findsOneWidget);

      // Switch to failed provider tab and retry
      await tester.tap(find.byKey(const ValueKey<String>('online_sub_tab_builtin_sub_osv3')));
      await tester.pumpAndSettle();
      expect(find.text('模拟源暂时不可用'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('online_sub_retry_builtin_sub_osv3')));
      await tester.pumpAndSettle();
      expect(find.text('OS Retry Hit'), findsOneWidget);

      // Narrow phone layout (rebuild cleanly with narrow viewport)
      await tester.binding.setSurfaceSize(const Size(390, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(
        wrapDialog(
          size: const Size(390, 760),
          registry: registry,
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('online_sub_narrow_layout')), findsOneWidget);
    });

    testWidgets('opens sorted multi-file ZIP picker and binds chosen subtitle', (tester) async {
      await store.grantKeylessSubtitleConsent(
        enableInstanceIds: const <String>['builtin_sub_osv3'],
      );
      AlignedSubtitleTrack? boundTrack;
      final registry = ServiceProviderRegistry();
      registry.register(
        descriptor: SubtitleProviderDescriptors.openSubtitlesPublic,
        factory: (inst) => _FakeSubProvider(
          instance: inst,
          items: <OnlineSubtitleCandidate>[
            OnlineSubtitleCandidate(
              id: 'zip1',
              provider: 'opensubtitles_public',
              instanceId: inst.instanceId,
              providerLabel: inst.displayName,
              title: 'Friends.pack.zip',
              language: 'en',
              format: 'zip',
              downloadCount: 10,
              releaseName: 'Friends.pack',
              downloadToken: 'tok-zip',
            ),
          ],
          downloadPayload: OnlineSubtitleDownloadResponse(
            fileName: 'Friends.pack.zip',
            format: 'zip',
            bytes: _zipTwoSubtitles(),
            cached: false,
          ),
        ),
      );

      await tester.pumpWidget(
        wrapDialog(
          size: const Size(900, 700),
          registry: registry,
          onBound: (t) => boundTrack = t,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('online_sub_bind_zip1')));
      // Allow Isolate.run ZIP decompression to finish under FakeAsync.
      for (var i = 0; i < 30; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump();
        if (find.text('选择压缩包内的字幕').evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();

      expect(find.text('选择压缩包内的字幕'), findsOneWidget);
      expect(find.text('Friends.S01E02.en.srt'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey<String>('zip_entry_0')));
      await tester.pumpAndSettle();

      expect(boundTrack, isNotNull);
      expect(boundTrack!.cues.first.text, contains('Second EN track'));
    });

    testWidgets('shows AI subtitle CTA when all providers return zero matches', (tester) async {
      await store.grantKeylessSubtitleConsent(
        enableInstanceIds: const <String>['builtin_sub_osv3'],
      );
      var aiTriggered = false;
      final registry = ServiceProviderRegistry();
      registry.register(
        descriptor: SubtitleProviderDescriptors.openSubtitlesPublic,
        factory: (inst) => _FakeSubProvider(instance: inst),
      );

      await tester.pumpWidget(
        wrapDialog(
          size: const Size(900, 700),
          registry: registry,
          initialQuery: 'Understand FAST English in 2027',
          onRequestAi: () => aiTriggered = true,
        ),
      );
      await tester.pumpAndSettle();

      final cta = find.byKey(const ValueKey<String>('online_sub_empty_ai_cta'));
      expect(cta, findsOneWidget);
      await tester.tap(cta);
      await tester.pumpAndSettle();
      expect(aiTriggered, isTrue);
    });

    testWidgets('surfaces provider warnings on zero-result search instead of silent empty state (#149)', (tester) async {
      await store.grantKeylessSubtitleConsent(
        enableInstanceIds: const <String>['builtin_sub_osv3'],
      );
      final registry = ServiceProviderRegistry();
      registry.register(
        descriptor: SubtitleProviderDescriptors.openSubtitlesPublic,
        factory: (inst) => InMemorySubtitleSearchProvider(
          instance: inst,
          searchHandler: (_, __) async =>
              Ok<SubtitleProviderSearchResult, EchoError>(
            SubtitleProviderSearchResult(
              instanceId: inst.instanceId,
              typeId: inst.typeId,
              providerName: inst.displayName,
              items: const <OnlineSubtitleCandidate>[],
              warnings: const <String>['未匹配到影视 IMDb ID'],
            ),
          ),
        ),
      );

      await tester.pumpWidget(
        wrapDialog(
          size: const Size(900, 700),
          registry: registry,
          initialQuery: 'Random Podcast Ep 9',
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('online_sub_warnings_banner')),
        findsOneWidget,
      );
      expect(find.text('未匹配到影视 IMDb ID'), findsOneWidget);
    });

    testWidgets('surfaces provider warnings while another concurrent provider is still loading (#149)', (tester) async {
      await store.grantKeylessSubtitleConsent(
        enableInstanceIds: const <String>['builtin_sub_osv3'],
      );
      await store.saveInstance(
        const ServiceProviderInstance(
          instanceId: 'custom_slow_sub',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: 'Slow Sub',
          enabled: true,
          priority: 20,
          config: <String, Object?>{'baseUrl': 'https://slow.example.com'},
        ),
      );
      final slowCompleter = Completer<Result<SubtitleProviderSearchResult, EchoError>>();
      final registry = ServiceProviderRegistry();
      registry.register(
        descriptor: SubtitleProviderDescriptors.openSubtitlesPublic,
        factory: (inst) => InMemorySubtitleSearchProvider(
          instance: inst,
          searchHandler: (_, __) async =>
              Ok<SubtitleProviderSearchResult, EchoError>(
            SubtitleProviderSearchResult(
              instanceId: inst.instanceId,
              typeId: inst.typeId,
              providerName: inst.displayName,
              items: const <OnlineSubtitleCandidate>[],
              warnings: const <String>['未匹配到影视 IMDb ID'],
            ),
          ),
        ),
      );
      registry.register(
        descriptor: SubtitleProviderDescriptors.echoHttpSubtitle,
        factory: (inst) => InMemorySubtitleSearchProvider(
          instance: inst,
          searchHandler: (_, __) => slowCompleter.future,
        ),
      );

      await tester.pumpWidget(
        wrapDialog(
          size: const Size(900, 700),
          registry: registry,
          initialQuery: 'Unmatched Live Stream',
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(
        find.byKey(const ValueKey<String>('online_sub_warnings_banner')),
        findsOneWidget,
      );
      expect(find.text('未匹配到影视 IMDb ID'), findsOneWidget);

      slowCompleter.complete(
        const Ok<SubtitleProviderSearchResult, EchoError>(
          SubtitleProviderSearchResult(
            instanceId: 'custom_slow_sub',
            typeId: ProviderTypeIds.echoHttpSubtitle,
            providerName: 'Slow Sub',
            items: <OnlineSubtitleCandidate>[],
          ),
        ),
      );
      await tester.pumpAndSettle();
    });
  });
}
