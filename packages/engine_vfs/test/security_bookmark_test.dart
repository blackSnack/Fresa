import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('LocalPathBookmarkService (#25)', () {
    test('creates direct path references and detects moved/deleted files as EchoErrorCode.fileMoved', () async {
      final tmpDir = Directory.systemTemp.createTempSync('echo_bookmark_test_');
      addTearDown(() {
        if (tmpDir.existsSync()) {
          tmpDir.deleteSync(recursive: true);
        }
      });
      final mediaFile = File('${tmpDir.path}${Platform.pathSeparator}lesson.mp4')
        ..writeAsBytesSync(<int>[1, 2, 3]);

      const service = LocalPathBookmarkService();
      final ref = await service.createBookmark(mediaFile.path);
      expect(ref, mediaFile.path);
      expect(await service.exists(ref), isTrue);

      final resolvedOk = await service.resolveBookmark(ref);
      expect(resolvedOk.isOk, isTrue);
      expect(resolvedOk.valueOrNull!.status, BookmarkResolveStatus.resolved);
      expect(resolvedOk.valueOrNull!.resolvedPath, mediaFile.path);

      mediaFile.deleteSync();
      expect(await service.exists(ref), isFalse);
      final resolvedErr = await service.resolveBookmark(ref);
      expect(resolvedErr.errorOrNull?.code, EchoErrorCode.fileMoved);
    });
  });

  group('DelegatedSecurityBookmarkService (#25)', () {
    test('encodes native bookmarks with local-bookmark:// prefix and handles stale refresh, fileMoved, and stopAccessing', () async {
      final stoppedPaths = <String>[];
      var mode = 'resolved';

      final service = DelegatedSecurityBookmarkService(
        createNative: (path) async => 'BASE64_BOOKMARK_TOKEN',
        resolveNative: (token) async {
          expect(token, 'BASE64_BOOKMARK_TOKEN');
          return switch (mode) {
            'stale' => <String, Object?>{
                'status': 'staleRefreshed',
                'path': '/var/mobile/Containers/Shared/ep1.mp4',
                'refreshedBookmark': 'NEW_REFRESHED_TOKEN',
              },
            'moved' => <String, Object?>{
                'status': 'fileMoved',
              },
            'denied' => <String, Object?>{
                'status': 'permissionDenied',
              },
            _ => <String, Object?>{
                'status': 'resolved',
                'path': '/var/mobile/Containers/Shared/ep1.mp4',
              },
          };
        },
        stopNative: (path) async => stoppedPaths.add(path),
      );

      final created = await service.createBookmark('/var/mobile/Containers/Shared/ep1.mp4');
      expect(created, 'local-bookmark://BASE64_BOOKMARK_TOKEN');

      final okRes = await service.resolveBookmark(created);
      expect(okRes.isOk, isTrue);
      expect(okRes.valueOrNull!.status, BookmarkResolveStatus.resolved);
      expect(okRes.valueOrNull!.resolvedPath, '/var/mobile/Containers/Shared/ep1.mp4');
      expect(okRes.valueOrNull!.refreshedBookmark, isNull);
      expect(await service.exists(created), isTrue);

      mode = 'stale';
      final staleRes = await service.resolveBookmark(created);
      expect(staleRes.isOk, isTrue);
      expect(staleRes.valueOrNull!.status, BookmarkResolveStatus.staleRefreshed);
      expect(
        staleRes.valueOrNull!.refreshedBookmark,
        'local-bookmark://NEW_REFRESHED_TOKEN',
      );

      mode = 'moved';
      final movedRes = await service.resolveBookmark(created);
      expect(movedRes.errorOrNull?.code, EchoErrorCode.fileMoved);
      expect(await service.exists(created), isFalse);

      mode = 'denied';
      final deniedRes = await service.resolveBookmark(created);
      expect(deniedRes.errorOrNull?.code, EchoErrorCode.authFailed);

      await service.stopAccessing('/var/mobile/Containers/Shared/ep1.mp4');
      expect(stoppedPaths, <String>['/var/mobile/Containers/Shared/ep1.mp4']);
    });
  });
}
