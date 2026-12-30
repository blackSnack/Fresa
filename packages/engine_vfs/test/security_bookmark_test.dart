import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

void main() {
  group('LocalPathBookmarkService', () {
    test(
      'creates direct path references, releases handles safely, and reports moved files as fileMoved',
      () async {
        final tmpDir =
            Directory.systemTemp.createTempSync('echo_bookmark_test_');
        addTearDown(() {
          if (tmpDir.existsSync()) {
            tmpDir.deleteSync(recursive: true);
          }
        });
        final mediaFile =
            File('${tmpDir.path}${Platform.pathSeparator}lesson.mp4')
              ..writeAsBytesSync(<int>[1, 2, 3]);

        const service = LocalPathBookmarkService();
        final ref = (await service.createBookmark(mediaFile.path)).valueOrNull!;
        expect(ref, mediaFile.path);
        expect((await service.exists(ref)).valueOrNull, isTrue);

        final accessRes = await service.acquireAccess(ref);
        expect(accessRes.isOk, isTrue);
        final handle = accessRes.valueOrNull!;
        expect(handle.resolvedPath, mediaFile.path);
        expect(handle.isReleased, isFalse);
        await handle.release();
        await handle.release(); // Idempotent.
        expect(handle.isReleased, isTrue);

        mediaFile.deleteSync();
        expect((await service.exists(ref)).valueOrNull, isFalse);
        final resolvedErr = await service.acquireAccess(ref);
        expect(resolvedErr.errorOrNull?.code, EchoErrorCode.fileMoved);
      },
    );
  });

  group('DelegatedSecurityBookmarkService lifecycle', () {
    test(
      'encodes native bookmarks, handles stale refresh/fileMoved/denied, and pairs stopAccessing on every call path',
      () async {
        final stoppedPaths = <String>[];
        var mode = 'resolved';
        const resolvedPath = '/var/mobile/Containers/Shared/ep1.mp4';

        final service = DelegatedSecurityBookmarkService(
          createNative: (path) async => 'BASE64_BOOKMARK_TOKEN',
          resolveNative: (token) async {
            expect(token, 'BASE64_BOOKMARK_TOKEN');
            return switch (mode) {
              'stale' => <String, Object?>{
                  'status': 'staleRefreshed',
                  'path': resolvedPath,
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
                  'path': resolvedPath,
                },
            };
          },
          stopNative: (path) async => stoppedPaths.add(path),
        );

        final created =
            (await service.createBookmark(resolvedPath)).valueOrNull!;
        expect(created, 'local-bookmark://BASE64_BOOKMARK_TOKEN');

        // exists() must pair stopAccessing and leave zero active leases.
        expect((await service.exists(created)).valueOrNull, isTrue);
        expect(stoppedPaths, <String>[resolvedPath]);
        expect(service.activeAccessCount, 0);

        // resolvePath() must also release immediately.
        expect((await service.resolvePath(created)).valueOrNull, resolvedPath);
        expect(stoppedPaths, hasLength(2));
        expect(service.activeAccessCount, 0);

        // withAccess releases on normal Ok, Err, and thrown exceptions.
        final okResult = await service.withAccess<int>(
          created,
          (handle) async {
            expect(handle.resolvedPath, resolvedPath);
            expect(service.activeAccessCountFor(resolvedPath), 1);
            return const Ok<int, EchoError>(42);
          },
        );
        expect(okResult.valueOrNull, 42);
        expect(service.activeAccessCount, 0);
        expect(stoppedPaths, hasLength(3));

        final errResult = await service.withAccess<int>(
          created,
          (_) async => const Err<int, EchoError>(
            EchoError(code: EchoErrorCode.unknown, message: 'boom'),
          ),
        );
        expect(errResult.isErr, isTrue);
        expect(service.activeAccessCount, 0);
        expect(stoppedPaths, hasLength(4));

        await expectLater(
          service.withAccess<void>(
            created,
            (_) async => throw StateError('extractor crashed'),
          ),
          throwsStateError,
        );
        expect(service.activeAccessCount, 0);
        expect(stoppedPaths, hasLength(5));

        // Stale refresh carries refreshed bookmark and releases cleanly.
        mode = 'stale';
        final staleAccess = await service.acquireAccess(created);
        expect(staleAccess.isOk, isTrue);
        expect(
          staleAccess.valueOrNull!.status,
          BookmarkResolveStatus.staleRefreshed,
        );
        expect(
          staleAccess.valueOrNull!.refreshedBookmark,
          'local-bookmark://NEW_REFRESHED_TOKEN',
        );
        await staleAccess.valueOrNull!.release();
        await staleAccess.valueOrNull!.release(); // Double release is safe.
        expect(stoppedPaths, hasLength(6));
        expect(service.activeAccessCount, 0);

        // fileMoved and permissionDenied do not leak leases or invoke stop.
        mode = 'moved';
        final movedRes = await service.acquireAccess(created);
        expect(movedRes.errorOrNull?.code, EchoErrorCode.fileMoved);
        expect((await service.exists(created)).valueOrNull, isFalse);
        expect(service.activeAccessCount, 0);
        expect(stoppedPaths, hasLength(6));

        mode = 'denied';
        final deniedRes = await service.acquireAccess(created);
        expect(deniedRes.errorOrNull?.code, EchoErrorCode.authFailed);
        expect(service.activeAccessCount, 0);
        expect(stoppedPaths, hasLength(6));
      },
    );

    test(
      'ref-counts overlapping concurrent leases and stops native access only on final release',
      () async {
        final stoppedPaths = <String>[];
        const path = '/var/mobile/Containers/Shared/movie.mp4';
        final service = DelegatedSecurityBookmarkService(
          resolveNative: (_) async => <String, Object?>{
            'status': 'resolved',
            'path': path,
          },
          stopNative: (p) async => stoppedPaths.add(p),
        );

        final first =
            (await service.acquireAccess('local-bookmark://TOK')).valueOrNull!;
        final second =
            (await service.acquireAccess('local-bookmark://TOK')).valueOrNull!;
        expect(service.activeAccessCountFor(path), 2);

        await first.release();
        expect(service.activeAccessCountFor(path), 1);
        expect(stoppedPaths, isEmpty);

        // Duplicate release on first must not decrement second's lease.
        await first.release();
        expect(service.activeAccessCountFor(path), 1);
        expect(stoppedPaths, isEmpty);

        await second.release();
        expect(service.activeAccessCount, 0);
        expect(stoppedPaths, <String>[path]);
      },
    );

    test(
      'delegates managed local-reference helpers to MediaSourceHandle and releases withAccess leases on error (#261, #308)',
      () async {
        const bookmarkRef =
            '${MediaSourceHandle.localBookmarkSchemePrefix}TOK_308';
        const photoRef =
            '${MediaSourceHandle.photoAssetSchemePrefix}ASSET%2FL0%2F001/Clip.mov';

        expect(SecurityBookmarkService.isManagedReference(bookmarkRef), isTrue);
        expect(SecurityBookmarkService.isPhotoAssetReference(bookmarkRef), isFalse);
        expect(SecurityBookmarkService.isManagedReference(photoRef), isTrue);
        expect(SecurityBookmarkService.isPhotoAssetReference(photoRef), isTrue);
        expect(SecurityBookmarkService.isManagedReference('/plain.mp4'), isFalse);

        final stoppedPaths = <String>[];
        const path = '/var/mobile/Containers/Shared/clip_308.mp4';
        final service = DelegatedSecurityBookmarkService(
          resolveNative: (_) async => <String, Object?>{
            'status': 'resolved',
            'path': path,
          },
          stopNative: (p) async => stoppedPaths.add(p),
        );

        await expectLater(
          service.withAccess<void>(bookmarkRef, (_) async {
            expect(service.activeAccessCountFor(path), 1);
            throw StateError('consumer failure');
          }),
          throwsStateError,
        );
        expect(service.activeAccessCount, 0);
        expect(stoppedPaths, <String>[path]);
      },
    );
  });
}
