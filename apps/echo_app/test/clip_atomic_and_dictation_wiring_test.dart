import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:echo_app/src/study_library_switcher.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_dictionary_port.dart';

final class _FixedAudioExtractionPort implements AudioExtractionPort {
  _FixedAudioExtractionPort(this.bytes);

  final Uint8List bytes;
  AudioExtractionRequest? lastRequest;

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    lastRequest = request;
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: bytes,
        durationMs: request.endMs - request.startMs,
      ),
    );
  }

  @override
  Future<Result<ExtractedPcmAudio, EchoError>> extractPcm16(
    PcmExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async =>
      throw UnimplementedError();
}

Uint8List _sampleM4a([int seed = 5]) {
  final data = Uint8List(128);
  const header = <int>[
    0x00, 0x00, 0x00, 0x18,
    0x66, 0x74, 0x79, 0x70,
    0x4D, 0x34, 0x41, 0x20,
    0x00, 0x00, 0x00, 0x00,
    0x4D, 0x34, 0x41, 0x20,
    0x6D, 0x70, 0x34, 0x32,
  ];
  data.setRange(0, header.length, header);
  for (var i = header.length; i < data.length; i++) {
    data[i] = (i * 7 + seed) & 0xFF;
  }
  return data;
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_app_154_wiring_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'composition root wires clipUseCaseProvider to real SqliteStorageBundle and syncs dictationLanguagePackProvider across library switch',
    () async {
      final root = await bootstrapEchoCompositionRoot(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      // Default active library is en.
      expect(root.container.read(activeStudyLibraryIdProvider), StudyLibraryId.en);
      expect(root.container.read(dictationActiveLanguageProvider), 'en');
      expect(root.container.read(dictationLanguagePackProvider).code, 'en');

      // Switch study library en -> ja -> dictation pack follows automatically.
      final switchRes = await root.container
          .read(studyLibrarySwitcherProvider.notifier)
          .switchTo(StudyLibraryId.ja);
      expect(switchRes.isOk, isTrue);
      expect(root.container.read(dictationActiveLanguageProvider), 'ja');
      expect(root.container.read(dictationLanguagePackProvider).code, 'ja');
      expect(
        root.container.read(dictationLanguagePackProvider).tokenizeSentence('私は学生です。').map((t) => t.word),
        <String>['私', 'は', '学生', 'です'],
      );

      // Verify composition-root clipUseCaseProvider resolves the real bundle
      // and extraction port (not a disconnected instance).
      final rootClipUseCase = root.container.read(clipUseCaseProvider);
      expect(rootClipUseCase, isNotNull);
      expect(
        identical(rootClipUseCase!.learningRecords, root.bundle.learningRecords),
        isTrue,
      );
      expect(
        identical(
          rootClipUseCase.audioExtractionPort,
          root.container.read(audioExtractionPortProvider),
        ),
        isTrue,
      );

      // Exercise buildRootProviderOverrides's clipUseCaseProvider directly with
      // a deterministic AudioExtractionPort against the real SqliteStorageBundle.
      final extractor = _FixedAudioExtractionPort(_sampleM4a(19));
      final overrideContainer = ProviderContainer(
        overrides: buildRootProviderOverrides(
            dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          storageBundle: root.bundle,
          initialActiveLibraryId: StudyLibraryId.ja,
          audioExtractionPort: extractor,
          eventBus: root.container.read(domainEventBusProvider),
          hostOs: HostOperatingSystem.windows,
          hostFormFactor: DeviceFormFactor.desktop,
        ),
      );
      addTearDown(overrideContainer.dispose);
      final useCase = overrideContainer.read(clipUseCaseProvider)!;
      expect(identical(useCase.audioExtractionPort, extractor), isTrue);

      final media = (await root.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.ja,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'JA Episode',
          sourceScheme: MediaSourceScheme.webdav,
          sourceUri: 'https://dav.example.com/ja_ep1.mkv',
        ),
      ))
          .valueOrNull!;

      final commitRes = await useCase.createClip(
        CreateClipCommand(
          libraryId: StudyLibraryId.ja,
          mediaId: media.id,
          source: MediaSourceHandle(
            uri: 'https://dav.example.com/ja_ep1.mkv',
            scheme: MediaSourceScheme.webdav,
            httpHeaders: const <String, String>{
              'Authorization': 'Bearer root-token',
            },
          ),
          title: 'JA Clip',
          startMs: 500,
          endMs: 2500,
          transcriptText: '私は学生です。',
          translationText: '我是学生。',
          audioTrackId: '1',
          delayMs: -150,
          gainDb: 4,
        ),
      );
      expect(commitRes.isOk, isTrue);
      final committed = commitRes.valueOrNull!;
      expect(
        extractor.lastRequest?.source.httpHeaders['Authorization'],
        'Bearer root-token',
      );
      expect(committed.clip.languageCode, 'ja');
      expect(committed.flashcard.languageCode, 'ja');
      expect(committed.dictationItem.languageCode, 'ja');
      expect(
        await root.bundle.paths
            .resolveRelativeFile(committed.assetBlob.localRelPath)
            .exists(),
        isTrue,
      );
      expect(
        (await root.bundle.assetLedger.listAssetRefs(
          StudyLibraryId.ja,
          committed.assetBlob.sha256,
        ))
            .valueOrNull,
        hasLength(3),
      );
    },
  );
}
