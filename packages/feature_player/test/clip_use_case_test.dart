import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/src/application/clip_use_case.dart';
import 'package:flutter_test/flutter_test.dart';

final class _SpyAudioExtractionPort implements AudioExtractionPort {
  _SpyAudioExtractionPort({this.onExtract});

  final Future<Result<ExtractedAudioClip, EchoError>> Function(
    AudioExtractionRequest request,
  )? onExtract;

  AudioExtractionRequest? lastRequest;
  int calls = 0;

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    calls++;
    lastRequest = request;
    if (onExtract != null) return onExtract!(request);
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: Uint8List.fromList(List<int>.generate(64, (i) => i)),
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

final class _FakeLearningRecordPort implements LearningRecordPort {
  StudyLibraryId? lastLibraryId;
  AtomicClipCommitRequest? lastRequest;
  MediaTaskExpectation? lastExpectation;
  int commitCalls = 0;
  Result<AtomicClipCommitResult, EchoError>? overrideResult;

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async {
    commitCalls++;
    lastLibraryId = libraryId;
    lastRequest = request;
    lastExpectation = expectation;
    final forced = overrideResult;
    if (forced != null) return forced;
    return Ok<AtomicClipCommitResult, EchoError>(
      AtomicClipCommitResult(
        assetBlob: AssetBlobRecord(
          sha256: 'a' * 64,
          mimeType: request.mimeType,
          byteSize: request.audioBytes.length,
          localRelPath: 'PersistentAssets/${libraryId.value}/aa/${'a' * 64}.m4a',
          syncedRemote: false,
          createdAt: request.clip.createdAt,
        ),
        clip: request.clip,
        flashcard: request.flashcard,
        dictationItem: request.dictationItem,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError(
        'Unexpected call: ${invocation.memberName}',
      );
}

void main() {
  group('ClipUseCase (#154)', () {
    test(
      'forwards originating libraryId, WebDAV auth headers, audio track DSP params, and emits ClipCreatedEvent after atomic commit',
      () async {
        final extractor = _SpyAudioExtractionPort();
        final records = _FakeLearningRecordPort();
        final bus = DomainEventBus();
        addTearDown(bus.dispose);
        final events = <ClipCreatedEvent>[];
        final sub = bus.on<ClipCreatedEvent>().listen(events.add);
        addTearDown(sub.cancel);

        final useCase = ClipUseCase(
          audioExtractionPort: extractor,
          learningRecords: records,
          eventBus: bus,
          nowMs: () => 1700000123456,
        );

        final source = MediaSourceHandle(
          uri: 'https://dav.example.com/anime/ep01.mkv',
          scheme: MediaSourceScheme.webdav,
          httpHeaders: const <String, String>{
            'Authorization': 'Basic ZG9lOnNlY3JldA==',
          },
          sourceConnectionId: 'conn-1',
        );
        final res = await useCase.createClip(
          CreateClipCommand(
            libraryId: StudyLibraryId.ja,
            mediaId: 'media-ja-1',
            source: source,
            title: '  Coffee line  ',
            startMs: 1200,
            endMs: 4200,
            transcriptText: '私はコーヒーを飲みます。',
            translationText: '我喝咖啡。',
            audioTrackId: 'track-2',
            delayMs: 250,
            gainDb: 6,
            preventClipping: true,
          ),
        );

        expect(res.isOk, isTrue);
        expect(extractor.calls, 1);
        expect(extractor.lastRequest!.source.scheme, MediaSourceScheme.webdav);
        expect(
          extractor.lastRequest!.source.httpHeaders['Authorization'],
          'Basic ZG9lOnNlY3JldA==',
        );
        expect(extractor.lastRequest!.audioTrackId, 'track-2');
        expect(extractor.lastRequest!.delayMs, 250);
        expect(extractor.lastRequest!.gainDb, 6);
        expect(extractor.lastRequest!.preventClipping, isTrue);

        expect(records.commitCalls, 1);
        expect(records.lastLibraryId, StudyLibraryId.ja);
        expect(records.lastRequest!.clip.languageCode, 'ja');
        expect(records.lastRequest!.flashcard.languageCode, 'ja');
        expect(records.lastRequest!.dictationItem.languageCode, 'ja');
        expect(records.lastRequest!.clip.title, 'Coffee line');
        expect(records.lastRequest!.flashcard.clipId, records.lastRequest!.clip.id);
        expect(
          records.lastRequest!.dictationItem.clipId,
          records.lastRequest!.clip.id,
        );

        await Future<void>.delayed(Duration.zero);
        expect(events, hasLength(1));
        expect(events.single.languageCode, 'ja');
        expect(events.single.mediaId, 'media-ja-1');
        expect(events.single.clipId, records.lastRequest!.clip.id);
      },
    );

    test(
      'does not emit ClipCreatedEvent when atomic commit fails or cancel fires during extraction',
      () async {
        final cancelToken = CancelToken();
        final extractor = _SpyAudioExtractionPort(
          onExtract: (request) async {
            cancelToken.cancel('cancelled mid-extract');
            return Ok<ExtractedAudioClip, EchoError>(
              ExtractedAudioClip(
                m4aBytes: Uint8List.fromList(const <int>[1, 2, 3, 4]),
                durationMs: 1000,
              ),
            );
          },
        );
        final records = _FakeLearningRecordPort();
        final bus = DomainEventBus();
        addTearDown(bus.dispose);
        final events = <ClipCreatedEvent>[];
        final sub = bus.on<ClipCreatedEvent>().listen(events.add);
        addTearDown(sub.cancel);

        final useCase = ClipUseCase(
          audioExtractionPort: extractor,
          learningRecords: records,
          eventBus: bus,
        );

        final cancelledRes = await useCase.createClip(
          CreateClipCommand(
            libraryId: StudyLibraryId.es,
            mediaId: 'm-es',
            source: MediaSourceHandle(
              uri: '/tmp/a.mp4',
              scheme: MediaSourceScheme.local,
            ),
            title: 'Cancelled clip',
            startMs: 0,
            endMs: 1000,
            transcriptText: 'Hola',
            cancelToken: cancelToken,
          ),
        );
        expect(cancelledRes.errorOrNull?.code, EchoErrorCode.cancelled);
        expect(records.commitCalls, 0);

        // Storage rollback error returns Err without emitting ClipCreatedEvent.
        final okExtractor = _SpyAudioExtractionPort();
        records.overrideResult = const Err<AtomicClipCommitResult, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'db rollback',
          ),
        );
        final failedUseCase = ClipUseCase(
          audioExtractionPort: okExtractor,
          learningRecords: records,
          eventBus: bus,
        );
        final failRes = await failedUseCase.createClip(
          CreateClipCommand(
            libraryId: StudyLibraryId.ko,
            mediaId: 'm-ko',
            source: MediaSourceHandle(
              uri: '/tmp/k.mp4',
              scheme: MediaSourceScheme.local,
            ),
            title: 'Rollback clip',
            startMs: 0,
            endMs: 1500,
            transcriptText: '안녕하세요',
          ),
        );
        expect(failRes.isErr, isTrue);
        expect(failRes.errorOrNull?.message, 'db rollback');
        await Future<void>.delayed(Duration.zero);
        expect(events, isEmpty);
      },
    );

    test('validates empty title, invalid span, and out-of-range track DSP before extracting', () async {
      final extractor = _SpyAudioExtractionPort();
      final records = _FakeLearningRecordPort();
      final useCase = ClipUseCase(
        audioExtractionPort: extractor,
        learningRecords: records,
      );
      final source = MediaSourceHandle(
        uri: '/tmp/v.mp4',
        scheme: MediaSourceScheme.local,
      );

      final emptyTitle = await useCase.createClip(
        CreateClipCommand(
          libraryId: StudyLibraryId.zh,
          mediaId: 'm-1',
          source: source,
          title: '   ',
          startMs: 0,
          endMs: 1000,
          transcriptText: '你好',
        ),
      );
      expect(emptyTitle.errorOrNull?.code, EchoErrorCode.invalidInput);

      final badSpan = await useCase.createClip(
        CreateClipCommand(
          libraryId: StudyLibraryId.zh,
          mediaId: 'm-1',
          source: source,
          title: 'Clip',
          startMs: 2000,
          endMs: 1000,
          transcriptText: '你好',
        ),
      );
      expect(badSpan.errorOrNull?.code, EchoErrorCode.invalidInput);

      final badGain = await useCase.createClip(
        CreateClipCommand(
          libraryId: StudyLibraryId.zh,
          mediaId: 'm-1',
          source: source,
          title: 'Clip',
          startMs: 0,
          endMs: 1000,
          transcriptText: '你好',
          gainDb: 99,
        ),
      );
      expect(badGain.errorOrNull?.code, EchoErrorCode.invalidInput);

      expect(extractor.calls, 0);
      expect(records.commitCalls, 0);
    });
  });
}
