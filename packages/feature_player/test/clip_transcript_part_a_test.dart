import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _FakeAudioExtractionPort implements AudioExtractionPort {
  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: Uint8List.fromList(<int>[1, 2, 3, 4]),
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

final class _RecordingLearningRecordPort implements LearningRecordPort {
  AtomicClipCommitRequest? lastRequest;
  StudyLibraryId? lastLibraryId;

  @override
  Future<Result<AtomicClipCommitResult, EchoError>> saveClipBundleAtomically(
    StudyLibraryId libraryId,
    AtomicClipCommitRequest request, {
    MediaTaskExpectation? expectation,
  }) async {
    lastLibraryId = libraryId;
    lastRequest = request;
    return Ok<AtomicClipCommitResult, EchoError>(
      AtomicClipCommitResult(
        assetBlob: AssetBlobRecord(
          sha256: 'b' * 64,
          mimeType: request.mimeType,
          byteSize: request.audioBytes.length,
          localRelPath: 'PersistentAssets/${libraryId.value}/bb/${'b' * 64}.m4a',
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
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

void main() {
  group('collectIntersectingClipSegments & buildDefaultClipTitle (#132 Part A)', () {
    test('collects all intersecting cues in chronological order and respects half-open boundaries', () {
      const cues = <PlayerCueItem>[
        // Touching exact start boundary [0, 2000) vs [2000, 9000) -> excluded
        PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 2000,
          text: 'Before boundary',
          translation: '边界前',
        ),
        // Unsorted input order: cue 2 appears before cue 1
        PlayerCueItem(
          index: 2,
          startMs: 5000,
          endMs: 7500,
          text: 'Second line',
          translation: '',
        ),
        // Partial overlap at start (1500..3000 overlaps 2000..9000) -> included
        PlayerCueItem(
          index: 1,
          startMs: 1500,
          endMs: 3000,
          text: 'First overlapping line',
          translation: '第一句译文',
        ),
        // Partial overlap at end (8999..11000 overlaps by 1ms) -> included
        PlayerCueItem(
          index: 3,
          startMs: 8999,
          endMs: 11000,
          text: 'Third trailing overlap',
          translation: '第三句译文',
        ),
        // Touching exact end boundary [9000, 12000) -> excluded
        PlayerCueItem(
          index: 4,
          startMs: 9000,
          endMs: 12000,
          text: 'After boundary',
          translation: '边界后',
        ),
      ];

      final segments = collectIntersectingClipSegments(
        cues: cues,
        startMs: 2000,
        endMs: 9000,
      );

      expect(segments, hasLength(3));
      expect(segments[0].text, 'First overlapping line');
      expect(segments[0].translation, '第一句译文');
      expect(segments[1].text, 'Second line');
      expect(segments[1].translation, '');
      expect(segments[2].text, 'Third trailing overlap');
      expect(segments[2].translation, '第三句译文');
    });

    test('buildDefaultClipTitle preserves full text (>28 chars) and falls back when empty', () {
      const longLine =
          'A subtitle sentence that is much longer than twenty-eight characters long.';
      expect(
        buildDefaultClipTitle(
          segments: const <ClipTranscriptSegment>[
            ClipTranscriptSegment(startMs: 0, endMs: 2000, text: longLine),
          ],
        ),
        longLine,
      );
      expect(
        buildDefaultClipTitle(segments: const <ClipTranscriptSegment>[]),
        '精听切片',
      );
    });
  });

  group('ClipUseCase multi-cue persistence & library isolation (#132 Part A)', () {
    test('persists ordered multi-cue segments, backward-compatible top-level text/translation, and libraryId', () async {
      final learningPort = _RecordingLearningRecordPort();
      final useCase = ClipUseCase(
        audioExtractionPort: _FakeAudioExtractionPort(),
        learningRecords: learningPort,
      );

      final source = MediaSourceHandle.create(
        uri: '/tmp/ja_ep1.mp4',
        scheme: MediaSourceScheme.local,
      ).valueOrNull!;

      final res = await useCase.createClip(
        CreateClipCommand(
          libraryId: StudyLibraryId('ja'),
          mediaId: 'ja-m1',
          source: source,
          title: 'これは二十八文字を大きく超える長い日本語の字幕テスト文です。',
          startMs: 1000,
          endMs: 9500,
          transcriptText: '',
          segments: const <ClipTranscriptSegment>[
            ClipTranscriptSegment(
              startMs: 5000,
              endMs: 8000,
              text: '二番目のセリフです。',
              translation: '',
            ),
            ClipTranscriptSegment(
              startMs: 1000,
              endMs: 4000,
              text: '一番目のセリフです。',
              translation: '第一句台词。',
            ),
          ],
        ),
      );
      expect(res.isOk, isTrue);
      expect(learningPort.lastLibraryId, StudyLibraryId('ja'));

      final req = learningPort.lastRequest!;
      expect(req.clip.languageCode, 'ja');
      expect(req.flashcard.languageCode, 'ja');
      expect(
        req.flashcard.frontText,
        'これは二十八文字を大きく超える長い日本語の字幕テスト文です。',
      );
      expect(req.flashcard.contextSentence, '一番目のセリフです。\n二番目のセリフです。');
      expect(req.flashcard.contextTrans, '第一句台词。');

      final decoded = ClipTranscriptCodec.decodeSegments(req.clip.transcriptJson);
      expect(decoded, hasLength(2));
      expect(decoded[0].text, '一番目のセリフです。');
      expect(decoded[0].translation, '第一句台词。');
      expect(decoded[1].text, '二番目のセリフです。');
      expect(decoded[1].translation, '');
    });
  });

  testWidgets(
    'MagneticClipperPanel saves all intersecting cues without 28-char title truncation (#132 Part A)',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(960, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
      addTearDown(fakeEngine.dispose);

      final learningPort = _RecordingLearningRecordPort();
      final clipUseCase = ClipUseCase(
        audioExtractionPort: _FakeAudioExtractionPort(),
        learningRecords: learningPort,
      );

      const longFirstText =
          'This first subtitle sentence is definitely longer than twenty-eight characters.';
      final cues = <PlayerCueItem>[
        const PlayerCueItem(
          index: 0,
          startMs: 1000,
          endMs: 4000,
          text: longFirstText,
          translation: '第一句超长字幕的完整译文。',
        ),
        const PlayerCueItem(
          index: 1,
          startMs: 4100,
          endMs: 7000,
          text: 'Second sentence inside the clip.',
          translation: '第二句译文。',
        ),
        const PlayerCueItem(
          index: 2,
          startMs: 7100,
          endMs: 9500,
          text: 'Third sentence without translation.',
          translation: '',
        ),
        const PlayerCueItem(
          index: 3,
          startMs: 15000,
          endMs: 18000,
          text: 'Fourth sentence outside selection.',
          translation: '第四句不在选区内。',
        ),
      ];

      final request = PlayerLaunchRequest(
        mediaId: 'm-132',
        title: 'Demo Episode',
        sourceScheme: 'local',
        sourceUri: '/tmp/demo.mp4',
        primaryLanguageCode: 'en',
        cues: cues,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider
                .overrideWithValue(FakeAudioSessionBridge()),
            clipTimelineStrategyProvider.overrideWithValue(
              const MagneticClipTimelineStrategy(),
            ),
            frameThumbnailPortProvider.overrideWithValue(
              InMemoryFrameThumbnailPort(),
            ),
            languagePackRegistryProvider.overrideWithValue(
              LanguagePackRegistry.defaults(),
            ),
            clipUseCaseProvider.overrideWithValue(clipUseCase),
          ],
          child: EchoDeviceClassScope(
            deviceClass: const DeviceClass(
              os: HostOperatingSystem.windows,
              formFactor: DeviceFormFactor.desktop,
              orientation: ScreenOrientation.landscape,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(
                EchoStyleRegistry.resolve(brightness: Brightness.light),
                Brightness.light,
              ),
              home: Scaffold(
                body: MagneticClipperPanel(
                  request: request,
                  // Range spanning cues 0, 1, 2 (1000..9500) while excluding cue 3 (15000..18000)
                  activeCue: const PlayerCueItem(
                    index: 0,
                    startMs: 1000,
                    endMs: 9500,
                    text: longFirstText,
                    translation: '第一句超长字幕的完整译文。',
                  ),
                  totalDurationMs: 30000,
                  onClose: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open save modal directly on activeCue (which is > 28 chars)
      await tester.tap(find.text('保存切片'));
      await tester.pumpAndSettle();

      // Default name in modal must NOT be hard-truncated to 28 chars + '…'
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.controller?.text, longFirstText);
      expect(textField.controller?.text.endsWith('…'), isFalse);

      // Confirm save
      await tester
          .tap(find.byKey(const ValueKey<String>('trim_confirm_btn')));
      await tester.pumpAndSettle();

      expect(learningPort.lastRequest, isNotNull);
      final savedClip = learningPort.lastRequest!.clip;
      final savedCard = learningPort.lastRequest!.flashcard;
      expect(savedCard.frontText, longFirstText);

      final decoded = jsonDecode(savedClip.transcriptJson) as Map<String, dynamic>;
      expect(
        decoded['text'],
        '$longFirstText\nSecond sentence inside the clip.\nThird sentence without translation.',
      );
      expect(decoded['translation'], '第一句超长字幕的完整译文。\n第二句译文。');
      expect(decoded['segments'], isA<List<dynamic>>());
      final segs = decoded['segments'] as List<dynamic>;
      expect(segs, hasLength(3));
      expect((segs[0] as Map<String, dynamic>)['text'], longFirstText);
      expect(
        (segs[1] as Map<String, dynamic>)['text'],
        'Second sentence inside the clip.',
      );
      expect(
        (segs[2] as Map<String, dynamic>)['text'],
        'Third sentence without translation.',
      );
      expect((segs[2] as Map<String, dynamic>)['translation'], '');
    },
  );
}
