import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:echo_app/src/platform_bookmarks.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('iOS Security-Scoped Bookmark lifecycle across app call sites', () {
    const bookmarkChannel = MethodChannel('app.echospeak/security_bookmark');
    const extractorChannel = MethodChannel('app.echospeak/media_extractor');

    late Directory tmpDir;
    late File sampleFile;
    late List<String> stoppedPaths;
    late int resolveCalls;

    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('echo_bm_lifecycle_');
      sampleFile = File('${tmpDir.path}${Platform.pathSeparator}sample.mp4');
      sampleFile.writeAsBytesSync(
        List<int>.generate(128 * 1024, (i) => i & 0xFF),
      );
      stoppedPaths = <String>[];
      resolveCalls = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bookmarkChannel, (call) async {
        switch (call.method) {
          case 'resolveBookmark':
            resolveCalls++;
            return <String, Object?>{
              'status': 'resolved',
              'path': sampleFile.path,
            };
          case 'stopAccessing':
            final args = call.arguments as Map<Object?, Object?>;
            stoppedPaths.add(args['path'] as String);
            return null;
          default:
            return null;
        }
      });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bookmarkChannel, null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(extractorChannel, null);
      if (tmpDir.existsSync()) {
        await tmpDir.delete(recursive: true);
      }
    });

    test(
      'existsCheck, PlatformAudioExtractor, PlatformAudioEnvelopeExtractor, and OSDB hash all pair stopAccessing with zero leaks',
      () async {
        final bookmarks = PlatformSecurityBookmarkService(
          channel: bookmarkChannel,
          isIosOverride: true,
        );
        const bookmarkRef = 'local-bookmark://FAKE_IOS_TOKEN';

        // 1. Existence check via sourceExistsCheckProvider.
        final db = EchoDatabase.inMemory();
        addTearDown(db.close);
        final container = ProviderContainer(
          overrides: buildRootProviderOverrides(
            database: db,
            storageRoot: tmpDir,
            securityBookmarkService: bookmarks,
            mediaEngine: FakeMediaEngine(),
          ),
        );
        addTearDown(container.dispose);

        final existsCheck = container.read(sourceExistsCheckProvider)!;
        expect(await existsCheck('local', bookmarkRef), isTrue);
        expect(resolveCalls, 1);
        expect(stoppedPaths, hasLength(1));
        expect(bookmarks.activeAccessCount, 0);

        // 2. OSDB hash resolves bookmark path AND calls stopAccessing.
        final hasher = container.read(playerComputeOsdbHashProvider)!;
        final hashRes = await hasher('m-1', 'local', bookmarkRef);
        expect(hashRes.hash, isNotNull);
        expect(hashRes.fileSize, sampleFile.lengthSync());
        expect(resolveCalls, 2);
        expect(stoppedPaths, hasLength(2));
        expect(bookmarks.activeAccessCount, 0);

        // 3. Clip extraction releases bookmark even when native extractor fails.
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(extractorChannel, (call) async {
          throw PlatformException(
            code: 'SOURCE_OPEN_FAILED',
            message: 'simulated failure',
          );
        });
        final clipExtractor = PlatformAudioExtractor(
          channel: extractorChannel,
          tempDirectory: tmpDir,
          bookmarkService: bookmarks,
          isSupportedPlatformOverride: true,
        );
        final clipRes = await clipExtractor.extractClip(
          sourceUri: bookmarkRef,
          startMs: 0,
          endMs: 1000,
        );
        expect(clipRes.isErr, isTrue);
        expect(resolveCalls, 3);
        expect(stoppedPaths, hasLength(3));
        expect(bookmarks.activeAccessCount, 0);

        // 4. Audio envelope extraction releases bookmark even on native error.
        final envelopeExtractor = PlatformAudioEnvelopeExtractor(
          channel: extractorChannel,
          bookmarkService: bookmarks,
          cacheDirectory: tmpDir,
        );
        final envRes = await envelopeExtractor.extractSpeechEnvelope(
          sourceUri: bookmarkRef,
          frameMs: 100,
        );
        expect(envRes.isErr, isTrue);
        expect(resolveCalls, 4);
        expect(stoppedPaths, hasLength(4));
        expect(bookmarks.activeAccessCount, 0);
      },
    );
  });
}
