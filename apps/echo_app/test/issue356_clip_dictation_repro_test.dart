import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/test_dictionary_port.dart';

Uint8List _sampleM4a([int seed = 11]) {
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
    data[i] = (i * 13 + seed) & 0xFF;
  }
  return data;
}

/// Deterministic in-memory AudioExtractionPort so this contract test runs
/// portably across Windows/macOS/Linux CI without external ffmpeg or dist files.
/// (Does NOT claim native audio decode/playback verification.)
final class _DeterministicAudioExtractionPort implements AudioExtractionPort {
  int _seed = 1;

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: _sampleM4a(_seed++),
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

/// Spy delegating to the real SqliteLearningRecordAdapter while counting
/// `listClips` and `getClip` calls to prove single batched lookup (zero N+1).
final class _SpyLearningRecordPort implements LearningRecordPort {
  _SpyLearningRecordPort(this._inner);

  final LearningRecordPort _inner;
  int listClipsCalls = 0;
  int getClipCalls = 0;

  void resetCounts() {
    listClipsCalls = 0;
    getClipCalls = 0;
  }

  @override
  Future<Result<List<ClipRecord>, EchoError>> listClips(
    StudyLibraryId libraryId, {
    String? mediaId,
  }) {
    listClipsCalls++;
    return _inner.listClips(libraryId, mediaId: mediaId);
  }

  @override
  Future<Result<ClipRecord?, EchoError>> getClip(
    StudyLibraryId libraryId,
    String clipId,
  ) {
    getClipCalls++;
    return _inner.getClip(libraryId, clipId);
  }

  @override
  Future<Result<List<FlashcardRecord>, EchoError>> listFlashcards(
    StudyLibraryId libraryId, {
    String? cardType,
    String? status,
    String? mediaId,
  }) =>
      _inner.listFlashcards(
        libraryId,
        cardType: cardType,
        status: status,
        mediaId: mediaId,
      );

  @override
  Future<Result<List<DictationItemRecord>, EchoError>> listDictationItems(
    StudyLibraryId libraryId, {
    String? sourceKind,
    String? mediaId,
  }) =>
      _inner.listDictationItems(
        libraryId,
        sourceKind: sourceKind,
        mediaId: mediaId,
      );

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('Unexpected call: ${invocation.memberName}');
}

void main() {
  test(
    '#356 skips no-subtitle title-only clip fallback via single listClips query without deleting records, while keeping full, partial-edge (#132), phrase/subtitle cards, mistakePool, corrupt JSON, and user-edited items',
    () async {
      final tempDir = await Directory.systemTemp.createTemp('echo_356_contract_');
      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(() async {
        await root.dispose();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final spyRecords = _SpyLearningRecordPort(root.bundle.learningRecords);
      final scheduler = DictationScheduler.forStudyLibrary(
        libraryId: StudyLibraryId.en,
        learningRecords: spyRecords,
        snapshotPort: root.bundle.subtitleSnapshot,
      );

      // 0. When NO intensiveCue has a clipId, listClips MUST NOT be called.
      final emptyBatchRes = await scheduler.scheduleBatch('en');
      expect(emptyBatchRes.isOk, isTrue);
      expect(spyRecords.listClipsCalls, 0);
      expect(spyRecords.getClipCalls, 0);

      const cues = <PlayerCueItem>[
        PlayerCueItem(index: 1, startMs: 1000, endMs: 3000, text: 'alpha one'),
        PlayerCueItem(index: 2, startMs: 4000, endMs: 6000, text: 'bravo two'),
        PlayerCueItem(
          index: 3,
          startMs: 7000,
          endMs: 9000,
          text: 'charlie three',
        ),
      ];

      final useCase = ClipUseCase(
        audioExtractionPort: _DeterministicAudioExtractionPort(),
        learningRecords: root.bundle.learningRecords,
      );
      final mediaRes = await root.bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'marker_fixture',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '/virtual/marker_fixture.mkv',
        ),
      );
      expect(mediaRes.isOk, isTrue);
      final mediaId = mediaRes.valueOrNull!.id;
      final source = MediaSourceHandle(
        scheme: MediaSourceScheme.local,
        uri: '/virtual/marker_fixture.mkv',
      );

      Future<AtomicClipCommitResult> runSlice({
        required String title,
        required int startMs,
        required int endMs,
      }) async {
        final segs = collectIntersectingClipSegments(
          cues: cues,
          startMs: startMs,
          endMs: endMs,
        );
        final res = await useCase.createClip(
          CreateClipCommand(
            libraryId: StudyLibraryId.en,
            mediaId: mediaId,
            source: source,
            title: title,
            startMs: startMs,
            endMs: endMs,
            transcriptText: '',
            segments: segs,
          ),
        );
        expect(res.isOk, isTrue);
        return res.valueOrNull!;
      }

      // 1. Full aligned cue [1000, 3000) -> MUST be scheduled.
      final full = await runSlice(title: 'full_cue', startMs: 1000, endMs: 3000);
      // 2. Partial-edge cut [2200, 4800) (#132 keeps full cue text) -> MUST stay scheduled.
      final partial = await runSlice(title: 'partial_cut', startMs: 2200, endMs: 4800);
      // 3. No-subtitle gap [3200, 3800) -> new clip stores empty sentenceText,
      //    while preserving clip title, flashcard frontText, and CAS blob.
      final gap = await runSlice(title: 'My Custom Clip', startMs: 3200, endMs: 3800);
      // 4. No-subtitle clip where user explicitly wrote a different sentence -> MUST stay scheduled.
      final edited = await runSlice(title: 'Edited Gap Title', startMs: 6200, endMs: 6800);
      final saveEditedRes = await root.bundle.learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: edited.dictationItem.id,
          languageCode: 'en',
          sourceKind: 'intensive',
          mediaId: mediaId,
          clipId: edited.clip.id,
          sentenceText: 'User typed sentence',
          audioBlobHash: edited.dictationItem.audioBlobHash,
          updatedAt: edited.dictationItem.updatedAt + 10,
        ),
      );
      expect(saveEditedRes.isOk, isTrue);

      // 5. Corrupt transcriptJson on a legacy title-fallback intensive row MUST fail open.
      final corrupt = await runSlice(title: 'Corrupt Json Title', startMs: 9200, endMs: 9800);
      final saveCorruptClipRes = await root.bundle.learningRecords.saveClip(
        StudyLibraryId.en,
        ClipRecord(
          id: corrupt.clip.id,
          mediaId: mediaId,
          languageCode: 'en',
          title: 'Corrupt Json Title',
          startMs: 9200,
          endMs: 9800,
          transcriptJson: '{not-valid-json',
          audioBlobHash: corrupt.clip.audioBlobHash,
          createdAt: corrupt.clip.createdAt,
          updatedAt: corrupt.clip.updatedAt + 1,
        ),
      );
      expect(saveCorruptClipRes.isOk, isTrue);
      final saveCorruptDictRes = await root.bundle.learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: corrupt.dictationItem.id,
          languageCode: 'en',
          sourceKind: 'intensive',
          mediaId: mediaId,
          clipId: corrupt.clip.id,
          sentenceText: 'Corrupt Json Title',
          audioBlobHash: corrupt.dictationItem.audioBlobHash,
          updatedAt: corrupt.dictationItem.updatedAt + 1,
        ),
      );
      expect(saveCorruptDictRes.isOk, isTrue);

      // 5b. Non-clip cardType ('phrase') with empty contextSentence MUST keep
      //     its frontText fallback (never misclassified as a clip title).
      final phraseCardRes = await root.bundle.learningRecords.saveFlashcard(
        StudyLibraryId.en,
        FlashcardRecord(
          id: 'phrase-card-1',
          languageCode: 'en',
          cardType: 'phrase',
          frontText: 'Custom Phrase Prompt',
          backMeaning: '自定义短语',
          contextSentence: '',
          dueAt: gap.flashcard.dueAt,
          updatedAt: gap.flashcard.updatedAt + 5,
        ),
      );
      expect(phraseCardRes.isOk, isTrue);

      expect(gap.dictationItem.sentenceText, '');
      expect(gap.flashcard.frontText, 'My Custom Clip');
      expect(full.dictationItem.sentenceText, 'alpha one');
      expect(partial.dictationItem.sentenceText, 'alpha one\nbravo two');

      // Default 3-source batch with NO mistake row:
      // neither Source 1 (clip card) nor Source 2 (intensiveCue) may leak 'My Custom Clip'.
      spyRecords.resetCounts();
      final defaultBatchRes = await scheduler.scheduleBatch('en');
      expect(defaultBatchRes.isOk, isTrue);
      expect(spyRecords.listClipsCalls, 1, reason: 'Must query listClips once');
      expect(spyRecords.getClipCalls, 0, reason: 'Must never N+1 via getClip');
      final defaultTexts =
          defaultBatchRes.valueOrNull!.map((e) => e.sentenceText).toList();
      expect(defaultTexts, contains('alpha one'));
      expect(defaultTexts, contains('alpha one\nbravo two'));
      expect(defaultTexts, contains('User typed sentence'));
      expect(defaultTexts, contains('Corrupt Json Title'));
      expect(defaultTexts, contains('Custom Phrase Prompt'));
      expect(
        defaultTexts,
        isNot(contains('My Custom Clip')),
        reason: 'Neither Source 1 (clip card) nor Source 2 (intensiveCue) may emit no-subtitle title',
      );

      // 6. Explicit mistakePool row with the exact same text MUST be preserved.
      final mistakeRes = await root.bundle.learningRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'mistake-matching-title',
          languageCode: 'en',
          sourceKind: 'mistake',
          mediaId: mediaId,
          clipId: gap.clip.id,
          sentenceText: 'My Custom Clip',
          audioBlobHash: gap.dictationItem.audioBlobHash,
          mistakeCount: 2,
          updatedAt: gap.dictationItem.updatedAt + 20,
        ),
      );
      expect(mistakeRes.isOk, isTrue);
      spyRecords.resetCounts();
      final withMistakeRes = await scheduler.scheduleBatch('en');
      expect(withMistakeRes.isOk, isTrue);
      expect(spyRecords.listClipsCalls, 1);
      expect(spyRecords.getClipCalls, 0);
      final myCustomEntries = withMistakeRes.valueOrNull!
          .where((e) => e.sentenceText == 'My Custom Clip')
          .toList();
      expect(myCustomEntries, hasLength(1));
      expect(myCustomEntries.single.sourceKind, DictationSourceKind.mistakePool);

      // 7. Seed 55 legacy no-subtitle title-fallback intensive rows (exceeds
      //    old 50-item cap), assert every write succeeds, and confirm ALL 55
      //    are skipped via EXACTLY ONE batched listClips call (zero getClip).
      final ts = gap.dictationItem.updatedAt + 100;
      for (var i = 1; i <= 55; i++) {
        final cid = 'legacy-clip-$i';
        final saveClipRes = await root.bundle.learningRecords.saveClip(
          StudyLibraryId.en,
          ClipRecord(
            id: cid,
            mediaId: mediaId,
            languageCode: 'en',
            title: 'Legacy Title $i',
            startMs: 1000,
            endMs: 1500,
            transcriptJson: '{"text":"","translation":""}',
            audioBlobHash: gap.clip.audioBlobHash,
            createdAt: ts,
            updatedAt: ts,
          ),
        );
        expect(saveClipRes.isOk, isTrue, reason: 'saveClip failed for $cid');
        final saveDictRes = await root.bundle.learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'legacy-dict-$i',
            languageCode: 'en',
            sourceKind: 'intensive',
            mediaId: mediaId,
            clipId: cid,
            sentenceText: 'Legacy Title $i',
            audioBlobHash: gap.dictationItem.audioBlobHash,
            updatedAt: ts + i,
          ),
        );
        expect(saveDictRes.isOk, isTrue, reason: 'saveDictationItem failed for $i');
      }
      spyRecords.resetCounts();
      final batch55Res = await scheduler.scheduleBatch('en');
      expect(batch55Res.isOk, isTrue);
      expect(
        spyRecords.listClipsCalls,
        1,
        reason: '55 legacy clip rows must trigger exactly 1 listClips query',
      );
      expect(
        spyRecords.getClipCalls,
        0,
        reason: '55 legacy clip rows must trigger 0 getClip queries',
      );
      final texts55 = batch55Res.valueOrNull!.map((e) => e.sentenceText).toSet();
      for (var i = 1; i <= 55; i++) {
        expect(texts55, isNot(contains('Legacy Title $i')));
      }
      expect(texts55, contains('alpha one'));

      // Verify zero data loss: original clip, CAS blob, flashcard, and dictation row all survive.
      expect(
        (await root.bundle.learningRecords.getClip(StudyLibraryId.en, gap.clip.id))
            .valueOrNull,
        isNotNull,
      );
      expect(
        await root.bundle.paths
            .resolveRelativeFile(gap.assetBlob.localRelPath)
            .exists(),
        isTrue,
      );
      expect(
        (await root.bundle.learningRecords.listDictationItems(StudyLibraryId.en))
            .valueOrNull!
            .any((d) => d.id == gap.dictationItem.id),
        isTrue,
      );
      expect(
        (await root.bundle.learningRecords.listFlashcards(StudyLibraryId.en))
            .valueOrNull!
            .any((c) => c.id == gap.flashcard.id),
        isTrue,
      );
    },
  );
}
