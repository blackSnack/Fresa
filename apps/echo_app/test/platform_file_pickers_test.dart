import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/platform_bookmarks.dart';
import 'package:echo_app/src/platform_file_pickers.dart';
import 'package:echo_app/src/remote_media_source_resolver.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('app.echospeak/native_file_dialog');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('invokeWindowsPickFiles sends label, extensions & allowMultiple',
      () async {
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      captured = call;
      return <String>[
        r'H:\video-test\Understand FAST English in 2027 [480p].mp4',
        r'H:\video-test\Understand FAST English in 2027 [480p].en.srt',
      ];
    });

    final paths = await invokeWindowsPickFiles(
      label: 'Video & Subtitles',
      extensions: const <String>['mp4', 'srt'],
      allowMultiple: true,
      channel: channel,
    );

    expect(captured?.method, 'pickFiles');
    expect(captured?.arguments, <String, Object?>{
      'label': 'Video & Subtitles',
      'extensions': <String>['mp4', 'srt'],
      'allowMultiple': true,
    });
    expect(paths, hasLength(2));
  });

  test('invokeWindowsPickDirectory handles selected and cancelled states',
      () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickDirectory');
      return r'H:\video-test';
    });

    final picked = await invokeWindowsPickDirectory(channel: channel);
    expect(picked.handled, isTrue);
    expect(picked.path, r'H:\video-test');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async => null);
    final cancelled = await invokeWindowsPickDirectory(channel: channel);
    expect(cancelled.handled, isTrue);
    expect(cancelled.path, isNull);
  });

  test('MissingPluginException falls back cleanly', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) async {
      throw MissingPluginException('missing');
    });

    final files = await invokeWindowsPickFiles(
      label: 'Subtitles',
      extensions: const <String>['srt'],
      allowMultiple: false,
      channel: channel,
    );
    expect(files, isNull);

    final dir = await invokeWindowsPickDirectory(channel: channel);
    expect(dir.handled, isFalse);
    expect(dir.path, isNull);
  });

  group('iOS native picker channel', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, null);
    });

    test('platformMediaPicker picks zero-copy files and filters extensions',
        () async {
      MethodCall? captured;
      const pickedPaths = <String>[
        '/private/var/mobile/Shows/Lesson1.mp4',
        '/private/var/mobile/Shows/Lesson1.en.srt',
        '/private/var/mobile/Shows/notes.txt',
      ];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (call) async {
        captured = call;
        return pickedPaths;
      });

      final picked = await platformMediaPicker(
        mediaType: 'video',
        allowMultiple: true,
        iosChannel: iosSecurityBookmarkChannel,
        isIOSOverride: true,
      );

      expect(captured?.method, 'pickFiles');
      expect(captured?.arguments, <String, Object?>{
        'utis': <String>['public.data'],
        'allowMultiple': true,
      });
      expect(
        picked?.filePaths,
        <String>[
          pickedPaths[0],
          pickedPaths[1],
        ],
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (_) async {
        return <String>[
          '/private/var/mobile/Music/song.mp3',
          '/private/var/mobile/Shows/Lesson1.mp4',
        ];
      });
      final audio = await platformMediaPicker(
        mediaType: 'audio',
        allowMultiple: false,
        iosChannel: iosSecurityBookmarkChannel,
        isIOSOverride: true,
      );
      expect(audio?.filePaths, <String>['/private/var/mobile/Music/song.mp3']);
    });

    test('platformMediaPicker returns null on iOS cancel or missing plugin',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (_) async {
        return <String>[];
      });
      expect(
        await platformMediaPicker(
          mediaType: 'video',
          allowMultiple: true,
          iosChannel: iosSecurityBookmarkChannel,
          isIOSOverride: true,
        ),
        isNull,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (_) async {
        throw MissingPluginException('missing');
      });
      expect(
        await platformMediaPicker(
          mediaType: 'video',
          allowMultiple: true,
          iosChannel: iosSecurityBookmarkChannel,
          isIOSOverride: true,
        ),
        isNull,
      );
    });

    test('platformSubtitlePicker reads iOS-picked allowed subtitle bytes',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('echo_picker_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final subtitleFile = File(
        '${tempDir.path}${Platform.pathSeparator}lesson.en.srt',
      );
      const subtitleText = '1\n00:00:00,000 --> 00:00:01,000\nHello\n';
      subtitleFile.writeAsStringSync(subtitleText);
      final otherFile =
          File('${tempDir.path}${Platform.pathSeparator}notes.txt');
      otherFile.writeAsStringSync('not a subtitle');

      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (call) async {
        captured = call;
        return <String>[subtitleFile.path];
      });

      final pick = await platformSubtitlePicker(
        iosChannel: iosSecurityBookmarkChannel,
        isIOSOverride: true,
      );
      expect(captured?.method, 'pickFiles');
      expect(captured?.arguments, <String, Object?>{
        'utis': <String>['public.data'],
        'allowMultiple': false,
      });
      expect(pick?.fileName, 'lesson.en.srt');
      expect(pick?.bytes, subtitleFile.readAsBytesSync());

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (_) async {
        return <String>[otherFile.path];
      });
      expect(
        await platformSubtitlePicker(
          iosChannel: iosSecurityBookmarkChannel,
          isIOSOverride: true,
        ),
        isNull,
      );
    });
  });

  group('platformFolderPicker iOS channel', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, null);
    });

    test('uses native iOS pickDirectory channel and returns chosen path',
        () async {
      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (call) async {
        captured = call;
        return '/private/var/mobile/Containers/On My iPhone/Shows';
      });

      final path = await platformFolderPicker(
        iosChannel: iosSecurityBookmarkChannel,
        isIOSOverride: true,
      );

      expect(captured?.method, 'pickDirectory');
      expect(path, '/private/var/mobile/Containers/On My iPhone/Shows');
    });

    test('returns null on iOS cancellation or missing plugin', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              iosSecurityBookmarkChannel, (_) async => null);
      expect(
        await platformFolderPicker(
          iosChannel: iosSecurityBookmarkChannel,
          isIOSOverride: true,
        ),
        isNull,
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (_) async {
        throw MissingPluginException('missing');
      });
      expect(
        await platformFolderPicker(
          iosChannel: iosSecurityBookmarkChannel,
          isIOSOverride: true,
        ),
        isNull,
      );
    });
  });

  group('platformGalleryPicker iOS Photos channel', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, null);
    });

    test('calls pickVideos on iosPhotoPickerChannel and never Files channel',
        () async {
      MethodCall? photoCall;
      bool filesChannelCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (_) async {
        filesChannelCalled = true;
        return <String>['/files/wrong.mp4'];
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (call) async {
        photoCall = call;
        return <String, Object?>{
          'paths': <String>[
            '/var/mobile/ApplicationSupport/PickedPhotos/a1b2c3d4e5f60708/LessonClip.mov',
          ],
          'failedCount': 0,
        };
      });

      final picked = await platformGalleryPicker(
        allowMultiple: true,
        iosChannel: iosPhotoPickerChannel,
        isIOSOverride: true,
      );

      expect(photoCall?.method, 'pickVideos');
      expect(photoCall?.arguments, <String, Object?>{'allowMultiple': true});
      expect(filesChannelCalled, isFalse);
      expect(
        picked?.filePaths,
        <String>[
          '/var/mobile/ApplicationSupport/PickedPhotos/a1b2c3d4e5f60708/LessonClip.mov',
        ],
      );
      expect(picked?.failedCount, 0);
      expect(picked?.failureMessage, isNull);
    });

    test('preserves successful paths and reports partial failure metadata',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (_) async {
        return <String, Object?>{
          'paths': <String>[
            '/var/mobile/ApplicationSupport/PickedPhotos/1111111111111111/Ep1.mov',
            '/var/mobile/ApplicationSupport/PickedPhotos/2222222222222222/Ep2.mov',
          ],
          'failedCount': 1,
          'error': 'iCloud video download failed',
        };
      });

      final picked = await platformGalleryPicker(
        allowMultiple: true,
        iosChannel: iosPhotoPickerChannel,
        isIOSOverride: true,
      );

      expect(picked?.filePaths, hasLength(2));
      expect(picked?.failedCount, 1);
      expect(picked?.failureMessage, 'iCloud video download failed');
    });

    test('returns null on iOS Photos cancellation', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (_) async {
        return <String, Object?>{
          'paths': <String>[],
          'failedCount': 0,
        };
      });
      expect(
        await platformGalleryPicker(
          iosChannel: iosPhotoPickerChannel,
          isIOSOverride: true,
        ),
        isNull,
      );
    });

    test('rethrows PlatformException and MissingPluginException on iOS',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (_) async {
        throw PlatformException(
          code: 'PHOTO_PICK_FAILED',
          message: 'iCloud video download failed',
        );
      });
      await expectLater(
        platformGalleryPicker(
          iosChannel: iosPhotoPickerChannel,
          isIOSOverride: true,
        ),
        throwsA(isA<PlatformException>()),
      );

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (_) async {
        throw MissingPluginException('missing');
      });
      await expectLater(
        platformGalleryPicker(
          iosChannel: iosPhotoPickerChannel,
          isIOSOverride: true,
        ),
        throwsA(isA<MissingPluginException>()),
      );
    });

    test(
        'PlatformSecurityBookmarkService resolves phasset:// via photo channel without copying or touching security_bookmark',
        () async {
      bool securityBookmarkCalled = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosSecurityBookmarkChannel, (_) async {
        securityBookmarkCalled = true;
        return null;
      });
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (call) async {
        expect(call.method, 'resolveAsset');
        expect(call.arguments, <String, Object?>{
          'ref': 'phasset://ASSET-123%2FL0%2F001/LessonClip.mov',
        });
        return <String, Object?>{
          'status': 'resolved',
          'path': '/var/mobile/Media/DCIM/100APPLE/IMG_0001.MOV',
        };
      });

      final service = PlatformSecurityBookmarkService(
        channel: iosSecurityBookmarkChannel,
        photoChannel: iosPhotoPickerChannel,
        isIosOverride: true,
      );
      const ref = 'phasset://ASSET-123%2FL0%2F001/LessonClip.mov';

      final created = await service.createBookmark(ref);
      expect(created.valueOrNull, ref);
      expect(securityBookmarkCalled, isFalse);

      final access = await service.acquireAccess(ref);
      expect(access.isOk, isTrue);
      expect(
        access.valueOrNull?.resolvedPath,
        '/var/mobile/Media/DCIM/100APPLE/IMG_0001.MOV',
      );
      await access.valueOrNull?.release();
      expect(securityBookmarkCalled, isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (_) async {
        return <String, Object?>{'status': 'permissionDenied'};
      });
      final denied = await service.acquireAccess(ref);
      expect(denied.errorOrNull?.code, EchoErrorCode.permissionDenied);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (_) async {
        return <String, Object?>{'status': 'fileMoved'};
      });
      final moved = await service.acquireAccess(ref);
      expect(moved.errorOrNull?.code, EchoErrorCode.fileMoved);
    });

    test(
        'PlatformSecurityBookmarkService exists uses checkOnly, resolvePath handles states, and temporary exports delete on release',
        () async {
      final tempDir = Directory.systemTemp.createTempSync('echo_ph_temp_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final tempExport =
          File('${tempDir.path}${Platform.pathSeparator}echo_ph_edit.mp4')
            ..writeAsBytesSync(<int>[1, 2, 3]);

      expect(
        MediaSourceHandle.isManagedLocalReference(
          'phasset://ID%2FL0%2F001/Clip.mov',
        ),
        isTrue,
      );
      expect(
        MediaSourceHandle.isManagedLocalReference('local-bookmark://TOK'),
        isTrue,
      );
      expect(
        MediaSourceHandle.isManagedLocalReference('/plain/video.mp4'),
        isFalse,
      );

      MethodCall? lastCall;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (call) async {
        lastCall = call;
        if ((call.arguments as Map<Object?, Object?>?)?['checkOnly'] == true) {
          return <String, Object?>{'status': 'resolved', 'path': 'ID/L0/001'};
        }
        return <String, Object?>{
          'status': 'resolved',
          'path': tempExport.path,
          'temporary': true,
        };
      });

      final service = PlatformSecurityBookmarkService(
        channel: iosSecurityBookmarkChannel,
        photoChannel: iosPhotoPickerChannel,
        isIosOverride: true,
      );
      const ref = 'phasset://ID%2FL0%2F001/Clip.mov';

      final existsRes = await service.exists(ref);
      expect(existsRes.valueOrNull, isTrue);
      expect(
        (lastCall?.arguments as Map<Object?, Object?>?)?['checkOnly'],
        isTrue,
      );

      final tempForResolve =
          File('${tempDir.path}${Platform.pathSeparator}echo_ph_unowned.mp4')
            ..writeAsBytesSync(<int>[4, 5, 6]);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (call) async {
        lastCall = call;
        if ((call.arguments as Map<Object?, Object?>?)?['checkOnly'] == true) {
          return <String, Object?>{'status': 'resolved', 'path': 'ID/L0/001'};
        }
        return <String, Object?>{
          'status': 'resolved',
          'path': tempForResolve.path,
          'temporary': true,
        };
      });
      final unownedRes = await service.resolvePath(ref);
      expect(unownedRes.errorOrNull?.code, EchoErrorCode.resourceUnavailable);
      expect(tempForResolve.existsSync(), isFalse);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(iosPhotoPickerChannel, (call) async {
        lastCall = call;
        return <String, Object?>{
          'status': 'resolved',
          'path': tempExport.path,
          'temporary': true,
        };
      });
      final access = await service.acquireAccess(ref);
      expect(access.isOk, isTrue);
      expect(tempExport.existsSync(), isTrue);
      await access.valueOrNull!.release();
      expect(tempExport.existsSync(), isFalse);
    });

    test(
      'resolvePlayableMediaSource resolves phasset:// through bookmarkService and releases temporary export (#261 + #279)',
      () async {
        final tempDir =
            await Directory.systemTemp.createTemp('echo_phasset_resolver_');
        addTearDown(() async {
          if (tempDir.existsSync()) {
            await tempDir.delete(recursive: true);
          }
        });
        final tempExport =
            File('${tempDir.path}${Platform.pathSeparator}echo_ph_probe.mov')
              ..writeAsBytesSync(<int>[7, 8, 9]);
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(iosPhotoPickerChannel, (call) async {
          return <String, Object?>{
            'status': 'resolved',
            'path': tempExport.path,
            'temporary': true,
          };
        });

        final service = PlatformSecurityBookmarkService(
          channel: iosSecurityBookmarkChannel,
          photoChannel: iosPhotoPickerChannel,
          isIosOverride: true,
        );

        final resolvedRes = await resolvePlayableMediaSource(
          scheme: MediaSourceScheme.local,
          sourceUri: 'phasset://ID%2FL0%2F001/Clip.mov',
          title: 'Clip.mov',
          bookmarkService: service,
        );
        expect(resolvedRes.isOk, isTrue);
        final resolved = resolvedRes.valueOrNull!;
        expect(resolved.uri, tempExport.path);
        expect(resolved.bookmarkHandle, isNotNull);
        expect(tempExport.existsSync(), isTrue);

        await resolved.release();
        expect(tempExport.existsSync(), isFalse);
      },
    );
  });
}
