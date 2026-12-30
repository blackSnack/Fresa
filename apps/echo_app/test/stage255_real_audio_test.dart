import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:echo_app/src/cas_audio_player.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:echo_app/src/platform_pronunciation_speaker.dart';
import 'package:echo_app/src/platform_shadow_recorder.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_flashcards/feature_flashcards.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

final class _FakeCasPlaybackBackend implements CasAudioPlaybackBackend {
  final StreamController<bool> _completedController =
      StreamController<bool>.broadcast();
  final List<({String path, double rate, double pitch})> plays =
      <({String path, double rate, double pitch})>[];

  double _pitch = 1.0;
  double _rate = 1.0;
  int stopCount = 0;
  bool disposed = false;

  void emitCompleted() {
    if (!_completedController.isClosed) {
      _completedController.add(true);
    }
  }

  @override
  Stream<bool> get completedStream => _completedController.stream;

  @override
  Future<void> setPitch(double pitch) async {
    _pitch = pitch;
  }

  @override
  Future<void> setRate(double rate) async {
    _rate = rate;
  }

  @override
  Future<void> setVolume(double volume) async {}

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<void> openAndPlay(String filePath) async {
    plays.add((path: filePath, rate: _rate, pitch: _pitch));
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await _completedController.close();
  }
}

Uint8List _sampleValidMp4Bytes() {
  return Uint8List.fromList(<int>[
    0x00, 0x00, 0x00, 0x18, // size 24
    0x66, 0x74, 0x79, 0x70, // 'ftyp'
    0x4D, 0x34, 0x41, 0x20, // 'M4A '
    0x00, 0x00, 0x00, 0x00,
    0x4D, 0x34, 0x41, 0x20,
    0x6D, 0x70, 0x34, 0x32,
    0xAA, 0xBB, 0xCC, 0xDD,
  ]);
}

void main() {
  late Directory tempDir;
  late EchoDatabase db;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_stage255_test_');
    db = EchoDatabase.inMemory();
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Stage 2.5.5 Production Provider Wiring & Platform Bridges (#33)', () {
    test('buildRootProviderOverrides uses real platform audio/TTS/extractor/recorder implementations in production', () {
      final container = ProviderContainer(
        overrides: buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          database: db,
          storageRoot: tempDir,
        ),
      );
      addTearDown(container.dispose);

      expect(
        container.read(pronunciationSpeakerProvider),
        isA<PlatformPronunciationSpeaker>(),
      );
      expect(
        container.read(flashcardsPronunciationProvider),
        isA<PlatformPronunciationSpeaker>(),
      );
      expect(
        container.read(dictationPronunciationProvider),
        isA<PlatformPronunciationSpeaker>(),
      );
      expect(
        container.read(audioExtractorProvider),
        isA<PlatformAudioExtractor>(),
      );
      expect(
        container.read(shadowAudioRecorderProvider),
        isA<PlatformShadowAudioRecorder>(),
      );
    });

    testWidgets('PlatformPronunciationSpeaker dispatches UK/US TTS calls and stop via MethodChannel',
        (tester) async {
      const channel = MethodChannel('app.echospeak/tts');
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      final speaker = PlatformPronunciationSpeaker(
        channel: channel,
        isSupportedPlatformOverride: true,
      );
      final ukRes = await speaker.speak(
        'cartographer',
        accent: PronunciationAccent.uk,
      );
      final usRes = await speaker.speak(
        'cartographer',
        accent: PronunciationAccent.us,
      );
      await speaker.stop();

      expect(ukRes.isOk, isTrue);
      expect(usRes.isOk, isTrue);
      expect(calls, hasLength(3));
      expect(calls[0].method, 'speak');
      expect((calls[0].arguments as Map)['localeTag'], 'en-GB');
      expect((calls[1].arguments as Map)['localeTag'], 'en-US');
      expect(calls[2].method, 'stop');
    });

    testWidgets(
        'PlatformAudioExtractor extracts local & asset media, verifies ftyp container header, and cleans temp files',
        (tester) async {
      const channel = MethodChannel('app.echospeak/media_extractor');
      final recordedSources = <String>[];

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          if (call.method == 'extractClipToM4a') {
            final args = call.arguments as Map;
            final srcPath = args['sourcePath'] as String;
            final outPath = args['outputPath'] as String;
            recordedSources.add(srcPath);
            expect(File(srcPath).existsSync(), isTrue);
            File(outPath).writeAsBytesSync(_sampleValidMp4Bytes(), flush: true);
            return <String, Object?>{
              'outputPath': outPath,
              'durationMs': 4000,
            };
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      final localVideo = File('${tempDir.path}/sample.mp4')
        ..writeAsBytesSync(<int>[1, 2, 3, 4]);
      final extractor = PlatformAudioExtractor(
        channel: channel,
        tempDirectory: tempDir,
        assetBytesLoader: (_) async => Uint8List.fromList(<int>[9, 8, 7, 6]),
        isSupportedPlatformOverride: true,
      );

      // Local file extraction
      final localRes = await extractor.extractClip(
        sourceUri: localVideo.path,
        startMs: 1000,
        endMs: 5000,
      );
      expect(localRes.isOk, isTrue);
      expect(
        AudioContainerValidator.isValidMp4FtypHeader(localRes.valueOrNull!.m4aBytes),
        isTrue,
      );

      // Bundled asset extraction (`assets/demo/...`) writes temp input & cleans up both temps
      final assetRes = await extractor.extractClip(
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        startMs: 500,
        endMs: 4500,
      );
      expect(assetRes.isOk, isTrue);
      expect(assetRes.valueOrNull!.durationMs, 4000);
      expect(
        AudioContainerValidator.readMajorBrand(assetRes.valueOrNull!.m4aBytes),
        'M4A ',
      );
      expect(recordedSources, hasLength(2));
      expect(File(recordedSources[1]).existsSync(), isFalse);

      // Missing local file fails cleanly with EchoError
      final missingRes = await extractor.extractClip(
        sourceUri: '${tempDir.path}/missing.mp4',
        startMs: 0,
        endMs: 2000,
      );
      expect(missingRes.isErr, isTrue);
      expect(missingRes.errorOrNull!.code, EchoErrorCode.fileMoved);
    });

    testWidgets(
        'PlatformShadowAudioRecorder streams live PCM16 samples and builds RecordedTake on stop',
        (tester) async {
      const channel = MethodChannel('app.echospeak/shadow_recorder');
      var pollCount = 0;

      // Two 16-bit LE samples: 12000 (0x2EE0) and -12000 (0xD120)
      final pcmChunk = Uint8List.fromList(<int>[
        0xE0, 0x2E, 0x20, 0xD1, 0xE0, 0x2E, 0x20, 0xD1,
      ]);

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          switch (call.method) {
            case 'startPcmCapture':
              return <String, Object?>{'sampleRateHz': 16000};
            case 'pollPcmCapture':
              pollCount++;
              return pollCount == 1 ? pcmChunk : Uint8List(0);
            case 'stopPcmCapture':
              return pcmChunk;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );

      final recorder = PlatformShadowAudioRecorder(
        channel: channel,
        pollInterval: const Duration(milliseconds: 10),
        isSupportedPlatformOverride: true,
      );
      addTearDown(recorder.dispose);

      final streamedChunks = <Int16List>[];
      final sub = recorder.pcmChunkStream.listen(streamedChunks.add);
      addTearDown(sub.cancel);

      final startRes = await recorder.startRecording(inputDeviceId: 'mic-1');
      expect(startRes.isOk, isTrue);
      expect(recorder.isRecording, isTrue);

      await tester.pump(const Duration(milliseconds: 35));
      expect(streamedChunks, isNotEmpty);
      expect(streamedChunks.first, <int>[12000, -12000, 12000, -12000]);

      final stopRes = await recorder.stopRecording(cueIndex: 2);
      expect(stopRes.isOk, isTrue);
      expect(recorder.isRecording, isFalse);
      final take = stopRes.valueOrNull!;
      expect(take.cueIndex, 2);
      expect(take.pcm16Samples.length, greaterThanOrEqualTo(8));
      expect(take.waveformBars, hasLength(32));
      expect(take.waveformBars.any((v) => v > 0.2), isTrue);
    });

    test('CasAudioBytesPlayer writes temp M4A file, applies speed, and cleans up on completion', () async {
      final backend = _FakeCasPlaybackBackend();
      final player = CasAudioBytesPlayer(
        storageRoot: tempDir,
        backendFactory: () => backend,
      );

      final payload = _sampleValidMp4Bytes();
      await player.playBytes(payload, 0.8);

      expect(backend.plays, hasLength(1));
      final playRecord = backend.plays.single;
      expect(playRecord.rate, 0.8);
      expect(playRecord.pitch, 1.0);
      final tempFile = File(playRecord.path);
      expect(tempFile.existsSync(), isTrue);
      expect(tempFile.readAsBytesSync(), payload);

      backend.emitCompleted();
      await Future<void>.delayed(Duration.zero);
      expect(tempFile.existsSync(), isFalse);

      await player.dispose();
      expect(backend.disposed, isTrue);
    });
  });

  group('EchoShell onPlayAudioBytes integration for detached CAS clips (#33)', () {
    testWidgets(
        'EchoShell injects non-null onPlayAudioBytes into DictationTabView and FlashcardsView and triggers playback for detached CAS clips',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final casBytes = _sampleValidMp4Bytes();
      final casStore = CasAssetStore(db: db, rootDir: tempDir);
      final blob = (await casStore.putBytes(
        bytes: casBytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
      ))
          .valueOrNull!;
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;

      await db.into(db.clips).insert(
            ClipsCompanion.insert(
              id: 'clip-detached-255',
              mediaId: const Value(null),
              languageCode: 'en',
              title: 'Detached Offline Clip',
              startMs: 1000,
              endMs: 5000,
              transcriptJson: '{"text":"Offline audio stays clear."}',
              audioBlobHash: blob.sha256,
              isSourceDetached: const Value(true),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await db.into(db.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'fc-detached-255',
              languageCode: 'en',
              cardType: 'clip',
              frontText: 'Detached Offline Clip',
              backMeaning: const Value('离线音频依然清晰'),
              contextSentence: const Value('Offline audio stays clear.'),
              mediaId: const Value(null),
              clipId: const Value('clip-detached-255'),
              audioBlobHash: Value(blob.sha256),
              dueAt: now,
              updatedAt: now + 100000,
            ),
          );
      await db.into(db.dictationItems).insert(
            DictationItemsCompanion.insert(
              id: 'dict-detached-255',
              languageCode: 'en',
              sourceKind: 'intensive',
              mediaId: const Value(null),
              clipId: const Value('clip-detached-255'),
              sentenceText: 'Offline audio stays clear.',
              audioBlobHash: Value(blob.sha256),
              updatedAt: now + 100000,
            ),
          );
      final bundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
      addTearDown(bundle.closeAll);
      final putBlobRes = await bundle.assetLedger.putAssetBytes(
        StudyLibraryId.en,
        bytes: casBytes,
        mimeType: 'audio/mp4',
        extension: 'm4a',
        ownerKind: AssetOwnerKind.dictation,
        ownerId: 'dict-detached-255',
      );
      expect(putBlobRes.isOk, isTrue, reason: '${putBlobRes.errorOrNull}');
      final saveDictRes = await bundle.learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'dict-detached-255',
          languageCode: 'en',
          sourceKind: 'intensive',
          clipId: 'clip-detached-255',
          sentenceText: 'Offline audio stays clear.',
          audioBlobHash: putBlobRes.valueOrNull!.sha256,
          updatedAt: now + 100000,
        ),
      );
      expect(saveDictRes.isOk, isTrue, reason: '${saveDictRes.errorOrNull}');

      final playbackLog = <({Uint8List bytes, double speed})>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: buildEchoAppTestOverrides(
              dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
            database: db,
            storageBundle: bundle,
            initialActiveLibraryId: StudyLibraryId.en,
            storageRoot: tempDir,
            assetStringLoader: (path) async => File(path).readAsStringSync(),
            mediaEngine: FakeMediaEngine(),
            animateDictationBreathing: false,
            onPlayCasAudioBytes: (bytes, speed) async {
              playbackLog.add((bytes: bytes, speed: speed));
            },
          ),
          child: const EchoApp(),
        ),
      );
      await tester.pumpAndSettle();

      final dictationWidget = tester.widget<DictationTabView>(
        find.byType(DictationTabView, skipOffstage: false),
      );
      final flashcardsWidget = tester.widget<FlashcardsView>(
        find.byType(FlashcardsView, skipOffstage: false),
      );
      expect(dictationWidget.onPlayAudioBytes, isNotNull);
      expect(flashcardsWidget.onPlayAudioBytes, isNotNull);

      Future<void> pumpUntilPlaybackCount(int target) async {
        for (var i = 0; i < 40 && playbackLog.length < target; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      }

      // 1. Flashcards offline CAS playback
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          matching: find.text('闪卡'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('fc_cat_clip')),
       );
       await tester.pumpAndSettle();

       await tester.tap(
         find.byKey(const ValueKey<String>('flashcard_play_audio_btn')),
      );
      await pumpUntilPlaybackCount(1);
      expect(playbackLog, hasLength(1));
      expect(playbackLog.first.bytes, casBytes);
      expect(playbackLog.first.speed, 1.0);

      // 2. Dictation offline CAS playback (entry auto-play + 0.75x replay)
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey<String>('echo_desktop_sidebar')),
          matching: find.text('听写'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await pumpUntilPlaybackCount(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(
        find.byKey(const ValueKey<String>('dictation_replay_pill')),
        findsOneWidget,
      );
      expect(playbackLog, hasLength(2));
      expect(playbackLog[1].bytes, casBytes);
      expect(playbackLog[1].speed, 1.0);

      await tester.tap(
         find.byKey(const ValueKey<String>('dictation_zen_more_btn')),
       );
       await tester.pump();
       await tester.tap(find.byKey(const ValueKey<String>('dictation_tb_slow')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('dictation_replay_pill')));
      await pumpUntilPlaybackCount(3);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(playbackLog, hasLength(3));
      expect(playbackLog[2].bytes, casBytes);
      expect(playbackLog[2].speed, 0.75);
    });
  });
}
