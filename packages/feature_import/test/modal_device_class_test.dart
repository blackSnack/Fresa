import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_import_ports.dart';

typedef _Preset = ({
  String name,
  DeviceClass deviceClass,
  Size size,
  bool expectBottomSheet,
});

const List<_Preset> _presets = <_Preset>[
  (
    name: 'iPhone portrait 390x844',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.ios,
      formFactor: DeviceFormFactor.phone,
      orientation: ScreenOrientation.portrait,
    ),
    size: Size(390, 844),
    expectBottomSheet: true,
  ),
  (
    name: 'iPad portrait 768x1024',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.ios,
      formFactor: DeviceFormFactor.tablet,
      orientation: ScreenOrientation.portrait,
    ),
    size: Size(768, 1024),
    expectBottomSheet: false,
  ),
  (
    name: 'iPad landscape 1024x768',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.ios,
      formFactor: DeviceFormFactor.tablet,
      orientation: ScreenOrientation.landscape,
    ),
    size: Size(1024, 768),
    expectBottomSheet: false,
  ),
  (
    name: 'iPad Slide Over 375x1024',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.ios,
      formFactor: DeviceFormFactor.tablet,
      orientation: ScreenOrientation.portrait,
    ),
    size: Size(375, 1024),
    expectBottomSheet: false,
  ),
  (
    name: 'Desktop 1280x800',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
    size: Size(1280, 800),
    expectBottomSheet: false,
  ),
  (
    name: 'Desktop narrow 390x844',
    deviceClass: DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
    size: Size(390, 844),
    expectBottomSheet: false,
  ),
];

void main() {
  late FakeRemoteConnectionStore connStore;
  late FakeImportDataPort importPort;
  late FakePodcastLibraryStore podcastStore;
  late DomainEventBus bus;

  setUp(() {
    bus = DomainEventBus();
    connStore = FakeRemoteConnectionStore();
    importPort = FakeImportDataPort(eventBus: bus, connections: connStore);
    podcastStore = FakePodcastLibraryStore(importPort);
  });

  tearDown(() async {
    await bus.dispose();
  });

  Widget buildHarness({
    required Widget child,
    required DeviceClass deviceClass,
    EdgeInsets viewInsets = EdgeInsets.zero,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        importEventBusProvider.overrideWithValue(bus),
        importDataPortProvider.overrideWithValue(importPort),
        remoteConnectionStoreProvider.overrideWithValue(connStore),
        podcastLibraryStoreProvider.overrideWithValue(podcastStore),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        vfsAdapterFactoryProvider.overrideWithValue(
          (config, creds) => _StubVfsAdapter(config.protocol),
        ),
        streamUrlValidatorProvider.overrideWithValue(
          const _StubStreamUrlValidator(),
        ),
        rssFeedClientProvider.overrideWithValue(const _StubRssFeedClient()),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          builder: (context, content) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(viewInsets: viewInsets),
              child: content ?? const SizedBox.shrink(),
            );
          },
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  void expectModalMatchesDevice(
    WidgetTester tester,
    Finder anchorFinder,
    _Preset preset,
  ) {
    expect(anchorFinder, findsOneWidget);
    final route = ModalRoute.of(tester.element(anchorFinder));
    expect(route, isNotNull);

    if (preset.expectBottomSheet) {
      expect(
        find.byType(Dialog),
        findsNothing,
        reason: '${preset.name} must render a bottom sheet, not a Dialog',
      );
      expect(
        route,
        isA<ModalBottomSheetRoute<dynamic>>(),
        reason: '${preset.name} must use ModalBottomSheetRoute',
      );
      final sheetContainer = find
          .ancestor(
            of: anchorFinder,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Container &&
                  w.decoration is BoxDecoration &&
                  (w.decoration! as BoxDecoration).borderRadius
                      is BorderRadius &&
                  ((w.decoration! as BoxDecoration).borderRadius!
                              as BorderRadius)
                          .topLeft
                          .y >
                      0 &&
                  ((w.decoration! as BoxDecoration).borderRadius!
                              as BorderRadius)
                          .bottomLeft
                          .y ==
                      0,
            ),
          )
          .first;
      final sheetRect = tester.getRect(sheetContainer);
      expect(
        sheetRect.bottom,
        closeTo(preset.size.height, 0.5),
        reason: '${preset.name} sheet must be flush with viewport bottom',
      );
      expect(sheetRect.left, closeTo(0.0, 0.5));
      expect(sheetRect.right, closeTo(preset.size.width, 0.5));
      expect(sheetRect.top, greaterThan(0.0));
    } else {
      expect(
        find.byType(Dialog),
        findsOneWidget,
        reason: '${preset.name} must render a centered Dialog',
      );
      expect(
        route,
        isNot(isA<ModalBottomSheetRoute<dynamic>>()),
        reason: '${preset.name} must not use ModalBottomSheetRoute',
      );
      final dialogRect = tester.getRect(find.byType(Dialog));
      expect(
        (dialogRect.center.dy - preset.size.height / 2).abs(),
        lessThan(48.0),
        reason: '${preset.name} Dialog should be vertically centered',
      );
    }
  }

  group('feature_import modal DeviceClass contract (#143 / #158)', () {
    for (final preset in _presets) {
      testWidgets('在线视频链接 modal follows DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: const ImportCenterView(),
          ),
        );
        await tester.pumpAndSettle();

        final urlCard = find.byKey(const ValueKey<String>('import_url_card'));
        await tester.ensureVisible(urlCard);
        await tester.tap(urlCard);
        await tester.pumpAndSettle();

        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('stream_url_input')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('在线视频链接 bottom sheet stays clear with soft keyboard inset',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHarness(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
          viewInsets: const EdgeInsets.only(bottom: 300),
          child: const ImportCenterView(),
        ),
      );
      await tester.pumpAndSettle();

      final urlCard = find.byKey(const ValueKey<String>('import_url_card'));
      await tester.ensureVisible(urlCard);
      await tester.tap(urlCard);
      await tester.pumpAndSettle();

      expect(find.byType(Dialog), findsNothing);
      expect(
        tester.getBottomRight(
          find.byKey(const ValueKey<String>('stream_confirm_import_btn')),
        ).dy,
        lessThanOrEqualTo(544.0),
      );
      expect(tester.takeException(), isNull);
    });

    for (final preset in <_Preset>[_presets.first, _presets[3], _presets[4]]) {
      testWidgets(
          'RemoteConnectionsView form & delete modals follow DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        connStore.seed(
          const VfsConnectionConfig(
            id: 'wd_1',
            protocol: VfsProtocol.webdav,
            name: 'Home WebDAV',
            endpointUrl: 'https://dav.example.com/media',
            updatedAt: 1000,
          ),
        );

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: RemoteConnectionsView(
              protocol: VfsProtocol.webdav,
              onBack: () {},
              onSelectConnection: (_) {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('webdav_form_name')),
          preset,
        );
        Navigator.of(
          tester.element(find.byKey(const ValueKey<String>('webdav_form_name'))),
        ).pop(false);
        await tester.pumpAndSettle();

        final deleteBtn =
            find.byKey(const ValueKey<String>('remote_conn_delete_wd_1'));
        await tester.ensureVisible(deleteBtn);
        await tester.tap(deleteBtn);
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.text('删除连接'),
          preset,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'RssPodcastImportView remove-source modal follows DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        connStore.seed(
          const VfsConnectionConfig(
            id: 'rss_1',
            protocol: VfsProtocol.rss,
            name: 'Daily Feed',
            endpointUrl: 'https://example.com/feed.xml',
            updatedAt: 1000,
          ),
        );

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: RssPodcastImportView(onBack: () {}),
          ),
        );
        await tester.pumpAndSettle();

        final removeBtn =
            find.byKey(const ValueKey<String>('rss_saved_remove_rss_1'));
        await tester.ensureVisible(removeBtn);
        await tester.tap(removeBtn);
        await tester.pumpAndSettle();
        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('rss_confirm_remove_source_btn')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets(
          'AddEpisodesSheet via showEchoModal follows DeviceClass (${preset.name})',
          (tester) async {
        await tester.binding.setSurfaceSize(preset.size);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: preset.deviceClass,
            child: Builder(
              builder: (context) => ElevatedButton(
                key: const ValueKey<String>('open_add_episodes_btn'),
                onPressed: () => showEchoModal<void>(
                  context: context,
                  maxWidth: 680,
                  builder: (_) => const AddEpisodesSheet(containerId: 's_1'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester
            .tap(find.byKey(const ValueKey<String>('open_add_episodes_btn')));
        await tester.pumpAndSettle();

        expectModalMatchesDevice(
          tester,
          find.byKey(const ValueKey<String>('add_episodes_local_btn')),
          preset,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });
}

final class _StubVfsAdapter implements VfsAdapter {
  const _StubVfsAdapter(this.protocol);

  @override
  final VfsProtocol protocol;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async =>
      Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: 0),
      );

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'not found'),
      );
}

final class _StubStreamUrlValidator implements StreamUrlValidator {
  const _StubStreamUrlValidator();

  @override
  Future<Result<StreamProbeResult, EchoError>> validate(
    String rawUrl, {
    CancelToken? cancelToken,
  }) async =>
      Ok<StreamProbeResult, EchoError>(
        StreamProbeResult(
          canonicalUri: Uri.parse(rawUrl),
          title: 'stub',
          mediaType: 'video',
          isHls: true,
          supportsRange: false,
        ),
      );
}

final class _StubRssFeedClient implements RssFeedClient {
  const _StubRssFeedClient();

  @override
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) async =>
      Ok<ParsedPodcastFeed, EchoError>(
        ParsedPodcastFeed(
          feedUrl: feedUrl,
          title: 'Stub Feed',
          episodes: const <ParsedPodcastEpisode>[],
        ),
      );
}
