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
}
