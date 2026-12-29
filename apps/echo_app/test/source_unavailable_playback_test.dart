import 'dart:io';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late SqliteStorageBundle storageBundle;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_source_unavail_');
    db = EchoDatabase.inMemory();
    storageBundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
  });

  tearDown(() async {
    await storageBundle.closeAll();
    await db.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'Deleted global WebDAV connection blocks playback with 来源不可用 and sends zero unauthenticated requests',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.remoteConnections).insert(
            RemoteConnectionsCompanion.insert(
              id: 'dav_conn_del',
              protocol: 'webdav',
              name: 'Old DAV',
              endpointUrl: 'https://dav.example.com',
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'dav_deleted_1',
              mediaType: 'video',
              title: 'Deleted DAV Movie',
              sourceScheme: 'webdav',
              sourceUri: 'https://dav.example.com/movie.mp4',
              sourceConnId: const Value('dav_conn_del'),
              updatedAt: now,
            ),
          );
      await (db.delete(db.remoteConnections)
            ..where((t) => t.id.equals('dav_conn_del')))
          .go();

      var httpCalls = 0;
      final engine = FakeMediaEngine();
      addTearDown(engine.dispose);
      final client = MockClient((_) async {
        httpCalls++;
        return http.Response('unexpected', 200);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: buildEchoAppTestOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageBundle: storageBundle,
            initialActiveLibraryId: StudyLibraryId.en,
            storageRoot: tempDir,
            assetStringLoader: (path) async => File(path).readAsStringSync(),
            mediaEngine: engine,
            vfsHttpClient: client,
            animateDictationBreathing: false,
            seedBundledDemo: false,
          ),
          child: const EchoApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deleted DAV Movie'), findsOneWidget);
      expect(find.text('来源不可用'), findsWidgets);

      await tester.tap(find.text('Deleted DAV Movie'));
      await tester.pumpAndSettle();
      expect(find.textContaining('来源不可用'), findsWidgets);
      expect(find.text('重新关联'), findsOneWidget);
      expect(find.byType(IntensivePlayerView), findsNothing);
      expect(httpCalls, 0);
      expect(engine.currentState.sourceUri, isNull);
    },
  );

  testWidgets(
    'Deleted global SMB connection never falls back to bare Windows UNC path',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.remoteConnections).insert(
            RemoteConnectionsCompanion.insert(
              id: 'smb_conn_del',
              protocol: 'smb',
              name: 'Old SMB',
              endpointUrl: 'smb://192.168.1.42/share',
              updatedAt: now,
            ),
          );
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'smb_deleted_1',
              mediaType: 'video',
              title: 'Deleted SMB Clip',
              sourceScheme: 'smb',
              sourceUri: 'smb://192.168.1.42/share/clip.mp4',
              sourceConnId: const Value('smb_conn_del'),
              updatedAt: now,
            ),
          );
      await (db.delete(db.remoteConnections)
            ..where((t) => t.id.equals('smb_conn_del')))
          .go();

      final engine = FakeMediaEngine();
      addTearDown(engine.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: buildEchoAppTestOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageBundle: storageBundle,
            initialActiveLibraryId: StudyLibraryId.en,
            storageRoot: tempDir,
            assetStringLoader: (path) async => File(path).readAsStringSync(),
            mediaEngine: engine,
            smbTransport: InMemorySmbTransport(),
            animateDictationBreathing: false,
            seedBundledDemo: false,
          ),
          child: const EchoApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Deleted SMB Clip'), findsOneWidget);
      expect(find.text('来源不可用'), findsWidgets);
      await tester.tap(find.text('Deleted SMB Clip'));
      await tester.pumpAndSettle();
      expect(find.textContaining('来源不可用'), findsWidgets);
      expect(find.byType(IntensivePlayerView), findsNothing);
      expect(engine.currentState.sourceUri, isNull);
    },
  );
}
