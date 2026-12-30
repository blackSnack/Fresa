import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/study_library_switcher.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/test_dictionary_port.dart';

final class _FakeSmbAdapter implements VfsAdapter {
  _FakeSmbAdapter(this._bytes);

  final Uint8List _bytes;

  @override
  VfsProtocol get protocol => VfsProtocol.smb;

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
  }) async {
    if (offset >= _bytes.length) {
      return Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(
          offset: offset,
          bytes: Uint8List(0),
          totalSize: _bytes.length,
        ),
      );
    }
    final end =
        (offset + length) > _bytes.length ? _bytes.length : offset + length;
    return Ok<VfsByteSlice, EchoError>(
      VfsByteSlice(
        offset: offset,
        bytes: Uint8List.sublistView(_bytes, offset, end),
        totalSize: _bytes.length,
      ),
    );
  }

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Ok<Uint8List, EchoError>(Uint8List.fromList(_bytes));
}

Future<bool> _awaitHealthInTest(
  WidgetTester tester,
  LocalVfsStreamProxy proxy,
) async {
  bool? healthy;
  unawaited(proxy.isHealthy().then((v) => healthy = v));
  for (var i = 0; i < 40 && healthy == null; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump();
  }
  return healthy ?? false;
}

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late SqliteStorageBundle storageBundle;
  HttpOverrides? previousHttpOverrides;

  setUp(() {
    previousHttpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    tempDir = Directory.systemTemp.createTempSync('echo_proxy_recovery_');
    db = EchoDatabase.inMemory();
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
  });

  tearDown(() async {
    HttpOverrides.global = previousHttpOverrides;
    await storageBundle.closeAll();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  Future<void> seedSmbMedia() async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.into(db.remoteConnections).insert(
          RemoteConnectionsCompanion.insert(
            id: 'smb_conn_128',
            protocol: 'smb',
            name: 'Lab SMB',
            endpointUrl: 'smb://192.168.1.42/share',
            updatedAt: now,
          ),
        );
    await db.into(db.mediaItems).insert(
          MediaItemsCompanion.insert(
            id: 'smb_media_128',
            mediaType: 'video',
            title: 'Recovery Clip',
            sourceScheme: 'smb',
            sourceUri: 'smb://192.168.1.42/share/recovery.mp4',
            sourceConnId: const Value('smb_conn_128'),
            updatedAt: now,
          ),
        );
  }

  testWidgets(
    '#128 EchoShell recovers active SMB player on unexpected server drop and unregisters on back',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload =
          Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
      final boundServers = <HttpServer>[];
      final proxyErrors = <Object>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
        onRequestError: (e, _) => proxyErrors.add(e),
      );
      try {
        await seedSmbMedia();
        final engine = FakeMediaEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                  dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                storageRoot: tempDir,
                assetStringLoader: (path) async =>
                    File(path).readAsStringSync(),
                mediaEngine: engine,
                animateDictationBreathing: false,
                seedBundledDemo: false,
                hostOs: HostOperatingSystem.ios,
                hostFormFactor: DeviceFormFactor.tablet,
              ),
              smbEnableWindowsUncProvider.overrideWithValue(false),
              localVfsStreamProxyProvider.overrideWithValue(proxy),
              vfsAdapterFactoryProvider.overrideWithValue(
                (_, __) => _FakeSmbAdapter(payload),
              ),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Recovery Clip'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();

        expect(find.byType(IntensivePlayerView), findsOneWidget);
        expect(boundServers, hasLength(1));
        expect(proxy.registeredCount, 1);

        final oldUri = Uri.parse(engine.currentState.sourceUri!);
        expect(oldUri.host, '127.0.0.1');

        await engine.seek(const Duration(seconds: 5));
        await engine.play();
        await tester.pump();
        expect(engine.currentState.isPlaying, isTrue);

        // Trigger solely via unexpected socket drop (onServerInvalidated).
        await tester.runAsync(() async {
          await boundServers.last.close(force: true);
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(boundServers.length, greaterThanOrEqualTo(2));
        expect(proxy.isRunning, isTrue);
        expect(await _awaitHealthInTest(tester, proxy), isTrue);

        final playerWidget = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        final newUri = Uri.parse(playerWidget.request.sourceUri);
        expect(newUri.host, '127.0.0.1');
        expect(newUri.pathSegments.first, isNot(oldUri.pathSegments.first));
        expect(playerWidget.request.initialPositionMs, 5000);
        expect(engine.currentState.sourceUri, newUri.toString());
        expect(engine.currentState.isPlaying, isTrue);
        expect(proxy.registeredCount, 1);

        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await tester.pumpAndSettle();
        expect(proxy.registeredCount, 0);
        expect(proxyErrors, isEmpty);
      } finally {
        await tester.runAsync(proxy.dispose);
      }
    },
  );

  testWidgets(
    '#128 EchoShell rebinds proxy and reloads mediaEngine for mini-player on resume',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload =
          Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
      );
      try {
        await seedSmbMedia();
        final engine = FakeMediaEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                  dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                storageRoot: tempDir,
                assetStringLoader: (path) async =>
                    File(path).readAsStringSync(),
                mediaEngine: engine,
                animateDictationBreathing: false,
                seedBundledDemo: false,
                hostOs: HostOperatingSystem.ios,
                hostFormFactor: DeviceFormFactor.tablet,
              ),
              smbEnableWindowsUncProvider.overrideWithValue(false),
              localVfsStreamProxyProvider.overrideWithValue(proxy),
              vfsAdapterFactoryProvider.overrideWithValue(
                (_, __) => _FakeSmbAdapter(payload),
              ),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(IntensivePlayerView).evaluate().isEmpty
              ? find.text('Recovery Clip')
              : find.byType(IntensivePlayerView)),
        );
        container.read(playerExitBehaviorProvider.notifier).state =
            PlayerExitBehavior.miniFloatingPlayer;

        await tester.tap(find.text('Recovery Clip'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();

        await engine.seek(const Duration(seconds: 3));
        await engine.play();
        await tester.pump();

        final oldUri = Uri.parse(engine.currentState.sourceUri!);
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await tester.pumpAndSettle();

        expect(find.byType(IntensivePlayerView), findsNothing);
        expect(container.read(echoMiniPlayerRequestProvider), isNotNull);
        expect(proxy.registeredCount, 1);

        // Simulate external rebind first so resume triggers stale-URI reconciliation
        // with rebind() returning false.
        await tester.runAsync(() async {
          await boundServers.last.close(force: true);
        });
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(await _awaitHealthInTest(tester, proxy), isTrue);
        final miniReq = container.read(echoMiniPlayerRequestProvider)!;
        final newUri = Uri.parse(miniReq.sourceUri);
        expect(newUri.pathSegments.first, isNot(oldUri.pathSegments.first));
        expect(engine.currentState.sourceUri, newUri.toString());
        expect(engine.currentState.isPlaying, isTrue);
        expect(miniReq.initialPositionMs, 3000);
        expect(proxy.registeredCount, 1);
      } finally {
        await tester.runAsync(proxy.dispose);
      }
    },
  );

  testWidgets(
    '#128 EchoShell reconciles active SMB player when external rebind(force: true) changes proxy port',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload =
          Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
      );
      try {
        await seedSmbMedia();
        final engine = FakeMediaEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                storageRoot: tempDir,
                assetStringLoader: (path) async =>
                    File(path).readAsStringSync(),
                mediaEngine: engine,
                animateDictationBreathing: false,
                seedBundledDemo: false,
                hostOs: HostOperatingSystem.ios,
                hostFormFactor: DeviceFormFactor.tablet,
              ),
              smbEnableWindowsUncProvider.overrideWithValue(false),
              localVfsStreamProxyProvider.overrideWithValue(proxy),
              vfsAdapterFactoryProvider.overrideWithValue(
                (_, __) => _FakeSmbAdapter(payload),
              ),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Recovery Clip'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();

        final oldUri = Uri.parse(engine.currentState.sourceUri!);
        await engine.seek(const Duration(seconds: 7));
        await engine.play();
        await tester.pump();

        // Simulate external rebind (e.g. background metadata backfill) which
        // emits onServerRebound without firing onServerInvalidated.
        await tester.runAsync(() => proxy.rebind(force: true));
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        final playerWidget = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        final newUri = Uri.parse(playerWidget.request.sourceUri);
        expect(newUri.port, boundServers.last.port);
        expect(newUri.pathSegments.first, isNot(oldUri.pathSegments.first));
        expect(playerWidget.request.initialPositionMs, 7000);
        expect(engine.currentState.sourceUri, newUri.toString());
        expect(engine.currentState.isPlaying, isTrue);
      } finally {
        await tester.runAsync(proxy.dispose);
      }
    },
  );

  testWidgets(
    '#128 EchoShell auto-recovers once on loopback Connection refused and exposes manual retry without infinite loop',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload =
          Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
      );
      try {
        await seedSmbMedia();
        final engine = _ErrorInjectableMediaEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                storageRoot: tempDir,
                assetStringLoader: (path) async =>
                    File(path).readAsStringSync(),
                mediaEngine: engine,
                animateDictationBreathing: false,
                seedBundledDemo: false,
                hostOs: HostOperatingSystem.ios,
                hostFormFactor: DeviceFormFactor.tablet,
              ),
              smbEnableWindowsUncProvider.overrideWithValue(false),
              localVfsStreamProxyProvider.overrideWithValue(proxy),
              vfsAdapterFactoryProvider.overrideWithValue(
                (_, __) => _FakeSmbAdapter(payload),
              ),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Recovery Clip'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();

        expect(boundServers, hasLength(1));
        final uri1 = engine.currentState.sourceUri!;

        // 1. First loopback Connection refused triggers automatic force-rebind.
        engine.injectError(
          'tcp: Connection to tcp://127.0.0.1:${Uri.parse(uri1).port} failed: Connection refused',
        );
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(boundServers, hasLength(2));
        final uri2 = engine.currentState.sourceUri!;
        expect(uri2, isNot(uri1));

        // 2. Second failure on the rebound URI must NOT infinite-loop; it
        //    keeps the error banner visible with a Retry button.
        engine.injectError('Failed to open $uri2');
        for (var i = 0; i < 6; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(boundServers, hasLength(2));
        expect(
          find.byKey(const ValueKey<String>('player_media_error_banner')),
          findsOneWidget,
        );
        final retryBtn = find.byKey(
          const ValueKey<String>('player_media_error_retry_btn'),
        );
        expect(retryBtn, findsOneWidget);

        // 3. Tapping Retry forces a fresh proxy rebind and reloads the player.
        await tester.tap(retryBtn);
        // Advance past kDoubleTapTimeout (300ms) on the non-desktop video stage
        // GestureDetector so the single-tap InkWell wins the gesture arena.
        await tester.pump(const Duration(milliseconds: 350));
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(boundServers, hasLength(3));
        expect(engine.currentState.sourceUri, isNot(uri2));
        expect(engine.currentState.errorMessage, isNull);
      } finally {
        await tester.runAsync(proxy.dispose);
      }
    },
  );

  testWidgets(
    '#128 EchoShell rapid episode switch prevents stale SMB open from clobbering newer player or unregistering live proxy URI',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload =
          Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
      final ep1ProbeStarted = Completer<void>();
      final ep1ProbeRelease = Completer<void>();
      final proxy = LocalVfsStreamProxy();
      try {
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await db.into(db.remoteConnections).insert(
              RemoteConnectionsCompanion.insert(
                id: 'smb_conn_rapid',
                protocol: 'smb',
                name: 'Lab SMB',
                endpointUrl: 'smb://192.168.1.42/share',
                updatedAt: now,
              ),
            );
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'smb_ep_1',
                mediaType: 'video',
                title: 'Episode One',
                sourceScheme: 'smb',
                sourceUri: 'smb://192.168.1.42/share/ep1.mkv',
                sourceConnId: const Value('smb_conn_rapid'),
                updatedAt: now,
              ),
            );
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'smb_ep_2',
                mediaType: 'video',
                title: 'Episode Two',
                sourceScheme: 'smb',
                sourceUri: 'smb://192.168.1.42/share/ep2.mkv',
                sourceConnId: const Value('smb_conn_rapid'),
                updatedAt: now + 1,
              ),
            );

        final engine = FakeMediaEngine();
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                storageRoot: tempDir,
                assetStringLoader: (path) async =>
                    File(path).readAsStringSync(),
                mediaEngine: engine,
                animateDictationBreathing: false,
                seedBundledDemo: false,
                hostOs: HostOperatingSystem.ios,
                hostFormFactor: DeviceFormFactor.tablet,
              ),
              smbEnableWindowsUncProvider.overrideWithValue(false),
              localVfsStreamProxyProvider.overrideWithValue(proxy),
              vfsAdapterFactoryProvider.overrideWithValue(
                (_, __) => _GatedSmbAdapter(
                  payload,
                  gatedRemotePath: '/ep1.mkv',
                  onGateEntered: () {
                    if (!ep1ProbeStarted.isCompleted) {
                      ep1ProbeStarted.complete();
                    }
                  },
                  gate: ep1ProbeRelease.future,
                ),
              ),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.text('Episode One')),
        );

        // Kick off slow open of Episode One via pendingSourceJumpProvider.
        container.read(pendingSourceJumpProvider.notifier).state = (
          mediaId: 'smb_ep_1',
          timestampMs: 0,
        );
        for (var i = 0; i < 30 && !ep1ProbeStarted.isCompleted; i++) {
          await tester.pump();
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        expect(ep1ProbeStarted.isCompleted, isTrue);

        // Before Episode One finishes probing, rapidly jump to Episode Two.
        container.read(pendingSourceJumpProvider.notifier).state = (
          mediaId: 'smb_ep_2',
          timestampMs: 0,
        );
        await tester.pump();
        await tester.pump();
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
          if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();

        expect(find.byType(IntensivePlayerView), findsOneWidget);
        var playerWidget = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        expect(playerWidget.request.mediaId, 'smb_ep_2');
        final ep2Uri = Uri.parse(playerWidget.request.sourceUri);

        // Now release slow Episode One probe: must NOT clobber Episode Two or
        // unregister Episode Two's live proxy URI.
        ep1ProbeRelease.complete();
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        playerWidget = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        expect(playerWidget.request.mediaId, 'smb_ep_2');
        expect(proxy.registeredCount, 1);
        expect(proxy.isRegisteredUri(ep2Uri), isTrue);
      } finally {
        if (!ep1ProbeRelease.isCompleted) ep1ProbeRelease.complete();
        await tester.runAsync(proxy.dispose);
      }
    },
  );

  testWidgets(
    '#128 EchoShell manual Retry genuinely re-invokes engine.open() for non-proxy stream media',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'stream_media_retry',
              mediaType: 'video',
              title: 'Stream Retry Clip',
              sourceScheme: 'stream',
              sourceUri: 'https://example.com/live/clip.mp4',
              updatedAt: now,
            ),
          );

      final engine = _ErrorInjectableMediaEngine();
      addTearDown(engine.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ...buildRootProviderOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
              database: db,
              storageBundle: storageBundle,
              initialActiveLibraryId: StudyLibraryId.en,
              storageRoot: tempDir,
              assetStringLoader: (path) async => File(path).readAsStringSync(),
              mediaEngine: engine,
              animateDictationBreathing: false,
              seedBundledDemo: false,
              hostOs: HostOperatingSystem.ios,
              hostFormFactor: DeviceFormFactor.tablet,
            ),
          ],
          child: const EchoApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Stream Retry Clip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
        if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(engine.openCount, 1);

      engine.injectError('Failed to open https://example.com/live/clip.mp4');
      await tester.pumpAndSettle();

      final retryBtn = find.byKey(
        const ValueKey<String>('player_media_error_retry_btn'),
      );
      expect(retryBtn, findsOneWidget);
      await tester.tap(retryBtn);
      await tester.pump(const Duration(milliseconds: 350));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(engine.openCount, 2);
      expect(engine.currentState.errorMessage, isNull);
    },
  );

  testWidgets(
    '#128 EchoShell multi-round iOS background/lock/resume automatically recovers playing & paused intent, position, live subtitles, and emits sanitized diagnostic timeline without manual Retry',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload =
          Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
      final boundServers = <HttpServer>[];
      var idleEvictions = 0;
      final diagLogger = EchoLogger(
        logDirectory: Directory('${tempDir.path}${Platform.pathSeparator}diag'),
      );
      addTearDown(diagLogger.dispose);
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
        onDiagnostic: (event) => unawaited(diagLogger.info('[SMB_DIAG] $event')),
      );
      try {
        await seedSmbMedia();
        final engine = _ErrorInjectableMediaEngine(
          duration: const Duration(minutes: 55),
        );
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                storageRoot: tempDir,
                assetStringLoader: (path) async =>
                    File(path).readAsStringSync(),
                mediaEngine: engine,
                logger: diagLogger,
                animateDictationBreathing: false,
                seedBundledDemo: false,
                hostOs: HostOperatingSystem.ios,
                hostFormFactor: DeviceFormFactor.tablet,
              ),
              smbEnableWindowsUncProvider.overrideWithValue(false),
              localVfsStreamProxyProvider.overrideWithValue(proxy),
              smbEvictIdleSessionsProvider.overrideWithValue(() async {
                idleEvictions++;
              }),
              vfsAdapterFactoryProvider.overrideWithValue(
                (_, __) => _FakeSmbAdapter(payload),
              ),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Recovery Clip'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();

        // Simulate user binding/aligning subtitles live inside the player.
        final initialPlayer = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        final initialToken =
            Uri.parse(initialPlayer.request.sourceUri).pathSegments.first;
        final container = ProviderScope.containerOf(
          tester.element(find.byType(IntensivePlayerView)),
        );
        final controller = container.read(
          intensivePlayerControllerProvider(initialPlayer.request).notifier,
        );
        const liveCues = <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 11000,
            endMs: 14000,
            text: 'Aligned live cue after online bind',
          ),
        ];
        controller.updateCues(
          PlayerLaunchRequest(
            mediaId: initialPlayer.request.mediaId,
            title: initialPlayer.request.title,
            sourceScheme: initialPlayer.request.sourceScheme,
            sourceUri: initialPlayer.request.sourceUri,
            cues: liveCues,
            primaryLanguageCode: 'en',
            primarySlotLabel: '主字幕 · en',
          ),
        );
        await tester.pump();

        // Round 1 (Fault ① + ③): Playing at 12s -> background + screen lock ->
        // iOS kills listener AND libmpv wakes early with Connection refused +
        // pos=0/playing=false -> resume must auto-recover without manual Retry.
        await engine.seek(const Duration(seconds: 12));
        await engine.play();
        await tester.pump();

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        final deadPort = boundServers.last.port;
        await tester.runAsync(() async {
          await boundServers.last.close(force: true);
        });
        engine.injectErrorAndResetPosition(
          'tcp: Connection to tcp://127.0.0.1:$deadPort failed: Connection refused',
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        for (var i = 0; i < 16; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(idleEvictions, 1);
        var playerAfter = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        final round1Uri = playerAfter.request.sourceUri;
        expect(round1Uri, isNot(initialPlayer.request.sourceUri));
        expect(playerAfter.request.initialPositionMs, 12000);
        expect(
          playerAfter.request.cues.single.text,
          'Aligned live cue after online bind',
        );
        expect(playerAfter.request.primarySlotLabel, '主字幕 · en');
        expect(engine.currentState.errorMessage, isNull);
        expect(engine.currentState.isPlaying, isTrue);

        // Round 2 (Fault ②): Intentionally PAUSED at 18s -> background + lock
        // with listener left alive (zombie socket passing isHealthy) -> resume
        // STILL force-rebinds, preserves 18s & subtitles, and STAYS PAUSED.
        await engine.seek(const Duration(seconds: 18));
        await engine.pause();
        await tester.pump();
        expect(engine.currentState.isPlaying, isFalse);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        for (var i = 0; i < 16; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(idleEvictions, 2);
        playerAfter = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        final round2Uri = playerAfter.request.sourceUri;
        expect(round2Uri, isNot(round1Uri));
        expect(playerAfter.request.initialPositionMs, 18000);
        expect(
          playerAfter.request.cues.single.text,
          'Aligned live cue after online bind',
        );
        expect(engine.currentState.errorMessage, isNull);
        expect(engine.currentState.isPlaying, isFalse);

        // Round 3: Play again at 22s -> background + lock + dead listener -> resume.
        await engine.seek(const Duration(seconds: 22));
        await engine.play();
        await tester.pump();

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.runAsync(() async {
          await boundServers.last.close(force: true);
        });
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        for (var i = 0; i < 16; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(idleEvictions, 3);
        playerAfter = tester.widget<IntensivePlayerView>(
          find.byType(IntensivePlayerView),
        );
        expect(playerAfter.request.sourceUri, isNot(round2Uri));
        expect(playerAfter.request.initialPositionMs, 22000);
        expect(
          playerAfter.request.cues.single.text,
          'Aligned live cue after online bind',
        );
        expect(engine.currentState.errorMessage, isNull);
        expect(engine.currentState.isPlaying, isTrue);
        expect(proxy.registeredCount, 1);

        // Verify diagnostic timeline distinguishes all lifecycle & recovery
        // phases, is locally exportable, and leaks ZERO raw tokens/paths.
        final logs = await tester.runAsync(diagLogger.readRecentLogs);
        expect(logs, isNotNull);
        expect(logs!, contains('[SMB_DIAG] shell_init'));
        expect(logs, contains('[SMB_DIAG] lifecycle'));
        expect(logs, contains('state=paused'));
        expect(logs, contains('state=resumed'));
        expect(logs, contains('[SMB_DIAG] proxy_rebound'));
        expect(logs, contains('[SMB_DIAG] recovery_start'));
        expect(logs, contains('[SMB_DIAG] recovery_done'));
        expect(logs, isNot(contains(initialToken)));
        expect(logs, isNot(contains('recovery.mp4')));
        expect(logs, isNot(contains('192.168.1.42')));

        final exportRes = await tester.runAsync(
          () => diagLogger.exportSanitizedArchive(
            Directory('${tempDir.path}${Platform.pathSeparator}export_out'),
          ),
        );
        expect(exportRes!.isOk, isTrue);
        expect(File(exportRes.valueOrNull!).existsSync(), isTrue);
      } finally {
        await tester.runAsync(proxy.dispose);
      }
    },
  );

  testWidgets(
    '#128 EchoShell automatically recovers when returning to Library tab or from inactive->resumed after a deferred/background loopback Connection refused (without manual Retry)',
    timeout: const Timeout(Duration(seconds: 30)),
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final payload =
          Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));
      final boundServers = <HttpServer>[];
      final proxy = LocalVfsStreamProxy(
        bindServer: (address, port) async {
          final server = await HttpServer.bind(address, port);
          boundServers.add(server);
          return server;
        },
      );
      try {
        await seedSmbMedia();
        final engine = _ErrorInjectableMediaEngine(
          duration: const Duration(minutes: 55),
        );
        addTearDown(engine.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildRootProviderOverrides(
                dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: storageBundle,
                initialActiveLibraryId: StudyLibraryId.en,
                storageRoot: tempDir,
                assetStringLoader: (path) async =>
                    File(path).readAsStringSync(),
                mediaEngine: engine,
                animateDictationBreathing: false,
                seedBundledDemo: false,
                hostOs: HostOperatingSystem.ios,
                hostFormFactor: DeviceFormFactor.phone,
              ),
              smbEnableWindowsUncProvider.overrideWithValue(false),
              localVfsStreamProxyProvider.overrideWithValue(proxy),
              vfsAdapterFactoryProvider.overrideWithValue(
                (_, __) => _FakeSmbAdapter(payload),
              ),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open SMB episode on Library tab and seek to 12s (paused).
        await tester.tap(find.text('Recovery Clip'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        for (var i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          if (find.byType(IntensivePlayerView).evaluate().isNotEmpty) break;
        }
        await tester.pumpAndSettle();

        await engine.seek(const Duration(seconds: 12));
        await tester.pump();
        final uri1 = engine.currentState.sourceUri!;
        final port1 = Uri.parse(uri1).port;
        expect(boundServers, hasLength(1));

        // 2. User switches to Import tab (keeping player mounted in IndexedStack),
        //    then system picker triggers inactive -> resumed while libmpv hits
        //    Connection refused on port1 (server socket still healthy or stale).
        final importTab = find.descendant(
          of: find.byKey(const ValueKey<String>('echo_bottom_nav')),
          matching: find.text('导入'),
        );
        await tester.tap(importTab);
        await tester.pumpAndSettle();

        // Background + deferred Connection refused while in Import tab.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        engine.injectError(
          'tcp: Connection to tcp://127.0.0.1:$port1 failed: Connection refused',
        );
        await tester.pump();
        expect(engine.currentState.errorMessage, contains('Connection refused'));

        // Resume foreground: must force-rebind and automatically clear error
        // without requiring manual Retry.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        for (var i = 0; i < 15; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(boundServers.length, greaterThanOrEqualTo(2));
        final uri2 = engine.currentState.sourceUri!;
        expect(uri2, isNot(uri1));
        expect(engine.currentState.errorMessage, isNull);
        expect(engine.currentState.position, const Duration(seconds: 12));
        expect(engine.currentState.isPlaying, isFalse);

        // 3. Now simulate a second failure on uri2 that exhausts the automatic
        //    error budget while on the Import tab (e.g. during picker), then
        //    user taps back to Library tab -> returning to Library tab must
        //    reconcile and recover automatically so user does not land on a
        //    stuck Connection refused banner, preserving position & paused state.
        engine.injectError(
          'tcp: Connection to tcp://127.0.0.1:${Uri.parse(uri2).port} failed: Connection refused',
        );
        for (var i = 0; i < 10; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        final uri3 = engine.currentState.sourceUri!;
        // Exhaust budget once more on uri3 while still on Import tab.
        engine.injectError(
          'tcp: Connection to tcp://127.0.0.1:${Uri.parse(uri3).port} failed: Connection refused',
        );
        await tester.pump();
        expect(engine.currentState.errorMessage, contains('Connection refused'));

        final libraryTab = find.descendant(
          of: find.byKey(const ValueKey<String>('echo_bottom_nav')),
          matching: find.text('资料库'),
        );
        await tester.tap(libraryTab);
        for (var i = 0; i < 15; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();

        expect(engine.currentState.sourceUri, isNot(uri3));
        expect(engine.currentState.errorMessage, isNull);
        expect(engine.currentState.position, const Duration(seconds: 12));
        expect(engine.currentState.isPlaying, isFalse);
        expect(
          find.byKey(const ValueKey<String>('player_media_error_banner')),
          findsNothing,
        );
      } finally {
        await tester.runAsync(proxy.dispose);
      }
    },
  );
}

final class _GatedSmbAdapter extends _FakeSmbAdapter {
  _GatedSmbAdapter(
    super.bytes, {
    required this.gatedRemotePath,
    required this.onGateEntered,
    required this.gate,
  });

  final String gatedRemotePath;
  final VoidCallback onGateEntered;
  final Future<void> gate;

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async {
    if (remotePath == gatedRemotePath) {
      onGateEntered();
      await gate;
    }
    return super.readRange(
      remotePath,
      offset: offset,
      length: length,
      cancelToken: cancelToken,
    );
  }
}

final class _ErrorInjectableMediaEngine implements IMediaEngine {
  _ErrorInjectableMediaEngine({Duration duration = Duration.zero})
      : _inner = FakeMediaEngine(duration: duration) {
    _sub = _inner.stateStream.listen((s) {
      _state = s;
      if (!_stateCtrl.isClosed) _stateCtrl.add(_state);
    });
  }

  final FakeMediaEngine _inner;
  final StreamController<MediaPlaybackState> _stateCtrl =
      StreamController<MediaPlaybackState>.broadcast();
  late final StreamSubscription<MediaPlaybackState> _sub;
  MediaPlaybackState _state = const MediaPlaybackState();
  int openCount = 0;

  void injectError(String message) {
    _state = _state.copyWith(
      duration: Duration.zero,
      isPlaying: false,
      errorMessage: message,
    );
    if (!_stateCtrl.isClosed) _stateCtrl.add(_state);
  }

  void injectErrorAndResetPosition(String message) {
    _state = _state.copyWith(
      duration: Duration.zero,
      position: Duration.zero,
      isPlaying: false,
      errorMessage: message,
    );
    if (!_stateCtrl.isClosed) _stateCtrl.add(_state);
  }

  @override
  MediaPlaybackState get currentState => _state;

  @override
  Stream<MediaPlaybackState> get stateStream => _stateCtrl.stream;

  @override
  Stream<Duration> get positionStream => _inner.positionStream;

  @override
  Future<Result<void, EchoError>> open(
    String uri, {
    Duration initialPosition = Duration.zero,
    Map<String, String>? httpHeaders,
  }) async {
    openCount++;
    final res = await _inner.open(
      uri,
      initialPosition: initialPosition,
      httpHeaders: httpHeaders,
    );
    _state = _inner.currentState.copyWith(
      duration: Duration.zero,
      clearErrorMessage: true,
    );
    if (!_stateCtrl.isClosed) _stateCtrl.add(_state);
    return res;
  }

  @override
  Future<Result<void, EchoError>> play() => _inner.play();

  @override
  Future<Result<void, EchoError>> pause() => _inner.pause();

  @override
  Future<Result<void, EchoError>> seek(Duration position) =>
      _inner.seek(position);

  @override
  Future<Result<void, EchoError>> setRate(double rate) => _inner.setRate(rate);

  @override
  Future<Result<void, EchoError>> selectAudioTrack(String trackId) =>
      _inner.selectAudioTrack(trackId);

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) =>
      _inner.setAbLoop(start, end);

  @override
  Future<Result<void, EchoError>> clearAbLoop() => _inner.clearAbLoop();

  @override
  Future<Result<CapturedFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) =>
      _inner.captureCurrentFrame(maxWidth: maxWidth);

  @override
  Future<void> dispose() async {
    await _sub.cancel();
    await _stateCtrl.close();
    await _inner.dispose();
  }
}
