import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_clip_fc_132_test_');
    bundle = SqliteStorageBundle.open(rootDir: tempDir);
  });

  tearDown(() async {
    await bundle.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  Future<String> seedMedia(StudyLibraryId libId, String name) async {
    final file = File('${tempDir.path}${Platform.pathSeparator}$name.mp4')
      ..writeAsBytesSync(const <int>[1, 2, 3, 4]);
    final res = await bundle.mediaLibrary.importMediaItem(
      libId,
      NewMediaItemRequest(
        mediaType: 'video',
        title: name,
        sourceScheme: MediaSourceScheme.local,
        sourceUri: file.path,
      ),
    );
    expect(res.isOk, isTrue);
    return res.valueOrNull!.id;
  }

  group('SqliteFlashcardRepositoryAdapter clip transcript hydration (#132 Part A)', () {
    test('hydrates multi-cue clip segments, preserves legacy single-pair rows untouched, and isolates study libraries', () async {
      final enLib = StudyLibraryId('en');
      final jaLib = StudyLibraryId('ja');
      final enMediaId = await seedMedia(enLib, 'en_ep1');
      final jaMediaId = await seedMedia(jaLib, 'ja_ep1');
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;

      // 1. New multi-cue clip in EN library (including one cue with empty translation)
      final multiJson = ClipTranscriptCodec.encode(
        segments: const <ClipTranscriptSegment>[
          ClipTranscriptSegment(
            startMs: 1000,
            endMs: 3500,
            text: 'First line in multi-cue clip.',
            translation: '多句切片第一句。',
          ),
          ClipTranscriptSegment(
            startMs: 3600,
            endMs: 6200,
            text: 'Second line with empty translation.',
            translation: '',
          ),
          ClipTranscriptSegment(
            startMs: 6300,
            endMs: 9000,
            text: 'Third line in multi-cue clip.',
            translation: '多句切片第三句。',
          ),
        ],
      );
      final newCommit = await bundle.learningRecords.saveClipBundleAtomically(
        enLib,
        AtomicClipCommitRequest(
          audioBytes: Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
          mimeType: 'audio/mp4',
          extension: 'm4a',
          clip: ClipRecord(
            id: 'clip-multi-en',
            mediaId: enMediaId,
            languageCode: 'en',
            title: 'First line in multi-cue clip that exceeds twenty-eight characters easily.',
            startMs: 1000,
            endMs: 9000,
            transcriptJson: multiJson,
            audioBlobHash: '',
            createdAt: now,
            updatedAt: now,
          ),
          flashcard: FlashcardRecord(
            id: 'card-multi-en',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'First line in multi-cue clip that exceeds twenty-eight characters easily.',
            backMeaning: '多句切片第一句。\n多句切片第三句。',
            contextSentence:
                'First line in multi-cue clip.\nSecond line with empty translation.\nThird line in multi-cue clip.',
            contextTrans: '多句切片第一句。\n多句切片第三句。',
            mediaId: enMediaId,
            clipId: 'clip-multi-en',
            timestampMs: 1000,
            audioBlobHash: '',
            dueAt: now,
            updatedAt: now,
          ),
          dictationItem: DictationItemRecord(
            id: 'dict-multi-en',
            languageCode: 'en',
            sourceKind: 'intensive',
            mediaId: enMediaId,
            clipId: 'clip-multi-en',
            sentenceText: 'First line in multi-cue clip.',
            translationText: '多句切片第一句。',
            audioBlobHash: '',
            updatedAt: now,
          ),
        ),
      );
      expect(newCommit.isOk, isTrue, reason: '${newCommit.errorOrNull}');

      // 2. Legacy single-pair clip row (no "segments" array) in EN library
      final legacyRawJson = jsonEncode(<String, dynamic>{
        'text': 'Legacy single cue sentence.',
        'translation': '旧版单句译文。',
      });
      final legacyCommit = await bundle.learningRecords.saveClipBundleAtomically(
        enLib,
        AtomicClipCommitRequest(
          audioBytes: Uint8List.fromList(<int>[6, 7, 8, 9]),
          mimeType: 'audio/mp4',
          extension: 'm4a',
          clip: ClipRecord(
            id: 'clip-legacy-en',
            mediaId: enMediaId,
            languageCode: 'en',
            title: 'Legacy single cue sentence.',
            startMs: 20000,
            endMs: 23000,
            transcriptJson: legacyRawJson,
            audioBlobHash: '',
            createdAt: now + 1,
            updatedAt: now + 1,
          ),
          flashcard: FlashcardRecord(
            id: 'card-legacy-en',
            languageCode: 'en',
            cardType: 'clip',
            frontText: 'Legacy single cue sentence.',
            backMeaning: '旧版单句译文。',
            contextSentence: 'Legacy single cue sentence.',
            contextTrans: '旧版单句译文。',
            mediaId: enMediaId,
            clipId: 'clip-legacy-en',
            timestampMs: 20000,
            audioBlobHash: '',
            dueAt: now + 1,
            updatedAt: now + 1,
          ),
          dictationItem: DictationItemRecord(
            id: 'dict-legacy-en',
            languageCode: 'en',
            sourceKind: 'intensive',
            mediaId: enMediaId,
            clipId: 'clip-legacy-en',
            sentenceText: 'Legacy single cue sentence.',
            translationText: '旧版单句译文。',
            audioBlobHash: '',
            updatedAt: now + 1,
          ),
        ),
      );
      expect(legacyCommit.isOk, isTrue);

      // 3. Separate JA library clip (must stay isolated from EN)
      final jaJson = ClipTranscriptCodec.encode(
        segments: const <ClipTranscriptSegment>[
          ClipTranscriptSegment(
            startMs: 500,
            endMs: 2500,
            text: '日本語のクリップ字幕。',
            translation: '日语切片字幕。',
          ),
        ],
      );
      final jaCommit = await bundle.learningRecords.saveClipBundleAtomically(
        jaLib,
        AtomicClipCommitRequest(
          audioBytes: Uint8List.fromList(<int>[10, 11, 12]),
          mimeType: 'audio/mp4',
          extension: 'm4a',
          clip: ClipRecord(
            id: 'clip-ja',
            mediaId: jaMediaId,
            languageCode: 'ja',
            title: '日本語のクリップ字幕。',
            startMs: 500,
            endMs: 2500,
            transcriptJson: jaJson,
            audioBlobHash: '',
            createdAt: now,
            updatedAt: now,
          ),
          flashcard: FlashcardRecord(
            id: 'card-ja',
            languageCode: 'ja',
            cardType: 'clip',
            frontText: '日本語のクリップ字幕。',
            backMeaning: '日语切片字幕。',
            contextSentence: '日本語のクリップ字幕。',
            contextTrans: '日语切片字幕。',
            mediaId: jaMediaId,
            clipId: 'clip-ja',
            timestampMs: 500,
            audioBlobHash: '',
            dueAt: now,
            updatedAt: now,
          ),
          dictationItem: DictationItemRecord(
            id: 'dict-ja',
            languageCode: 'ja',
            sourceKind: 'intensive',
            mediaId: jaMediaId,
            clipId: 'clip-ja',
            sentenceText: '日本語のクリップ字幕。',
            translationText: '日语切片字幕。',
            audioBlobHash: '',
            updatedAt: now,
          ),
        ),
      );
      expect(jaCommit.isOk, isTrue);

      // Verify EN library hydration
      final enCardsRes = await bundle.flashcardRepositoryFor(enLib).loadCards(
            languageCode: 'en',
            statusFilter: FlashcardStatusFilter.all,
            category: FlashcardCategory.clip,
          );
      expect(enCardsRes.isOk, isTrue);
      final enCards = enCardsRes.valueOrNull!;
      expect(enCards, hasLength(2));

      final multiItem =
          enCards.firstWhere((item) => item.card.id == 'card-multi-en');
      expect(multiItem.clipSegments, hasLength(3));
      expect(multiItem.clipSegments[0].text, 'First line in multi-cue clip.');
      expect(multiItem.clipSegments[0].translation, '多句切片第一句。');
      expect(
        multiItem.clipSegments[1].text,
        'Second line with empty translation.',
      );
      expect(multiItem.clipSegments[1].translation, '');
      expect(multiItem.clipSegments[2].text, 'Third line in multi-cue clip.');
      expect(multiItem.clipSegments[2].translation, '多句切片第三句。');

      final legacyItem =
          enCards.firstWhere((item) => item.card.id == 'card-legacy-en');
      expect(legacyItem.clipSegments, hasLength(1));
      expect(legacyItem.clipSegments.first.text, 'Legacy single cue sentence.');
      expect(legacyItem.clipSegments.first.translation, '旧版单句译文。');

      // Verify legacy DB row was NOT rewritten during read
      final enClips =
          (await bundle.learningRecords.listClips(enLib, mediaId: enMediaId))
              .valueOrNull!;
      final storedLegacy =
          enClips.firstWhere((c) => c.id == 'clip-legacy-en');
      expect(storedLegacy.transcriptJson, legacyRawJson);

      // Verify JA library isolation
      final jaCardsRes = await bundle.flashcardRepositoryFor(jaLib).loadCards(
            languageCode: 'ja',
            statusFilter: FlashcardStatusFilter.all,
            category: FlashcardCategory.clip,
          );
      expect(jaCardsRes.isOk, isTrue);
      final jaCards = jaCardsRes.valueOrNull!;
      expect(jaCards, hasLength(1));
      expect(jaCards.first.card.id, 'card-ja');
      expect(jaCards.first.clipSegments, hasLength(1));
      expect(jaCards.first.clipSegments.first.text, '日本語のクリップ字幕。');
    });
  });
}
