import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeSnapshotPort implements SubtitleSnapshotPort {
  _FakeSnapshotPort(this.snapshots);

  final Map<String, EffectiveSubtitleSnapshot> snapshots;
  final List<(StudyLibraryId, String, String)> calls =
      <(StudyLibraryId, String, String)>[];

  @override
  Future<Result<EffectiveSubtitleSnapshot, EchoError>> loadEffectiveSnapshot(
    StudyLibraryId libraryId,
    String mediaId, {
    String cefrLevel = 'B1',
  }) async {
    calls.add((libraryId, mediaId, cefrLevel));
    final snap = snapshots[mediaId];
    if (snap == null) {
      return const Err<EffectiveSubtitleSnapshot, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'missing snapshot'),
      );
    }
    return Ok<EffectiveSubtitleSnapshot, EchoError>(snap);
  }

  @override
  Future<Result<void, EchoError>> saveCuePatch(
    StudyLibraryId libraryId, {
    required String bindingId,
    required int cueIndex,
    int? startMs,
    int? endMs,
    String? editedText,
    String? editedTrans,
  }) async =>
      const Ok<void, EchoError>(null);
}

void main() {
  late EchoDatabase db;
  late SubtitleRepository subRepo;

  setUp(() async {
    db = EchoDatabase.inMemory();
    subRepo = SubtitleRepository(db: db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> insertMedia(String id, {int updatedAt = 1000}) async {
    await db.into(db.mediaItems).insert(
          MediaItemsCompanion.insert(
            id: id,
            mediaType: 'video',
            title: 'Media $id',
            sourceScheme: 'local',
            sourceUri: '/tmp/$id.mp4',
            updatedAt: updatedAt,
          ),
        );
  }

  group('DictationScheduler SubtitleSnapshotPort contract (#153)', () {
    test(
        'reads exact cues from SubtitleSnapshotPort with patches & offsetMs and ignores raw subtitle.blob cache',
        () async {
      await insertMedia('m1', updatedAt: 2000);
      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: 'sb_stale',
              mediaId: 'm1',
              slot: SubtitleSlot.primaryTarget.dbValue,
              originType: SubtitleOriginType.localFile.dbValue,
              languageCode: 'en',
              fileBlobHash: const Value('stale_dict_hash'),
              updatedAt: 2000,
            ),
          );
      await db.setSetting(
        'subtitle.blob.stale_dict_hash',
        jsonEncode(const <String, dynamic>{
          'cues': <Map<String, dynamic>>[
            <String, dynamic>{
              'index': 0,
              'startMs': 0,
              'endMs': 2000,
              'text': 'STALE RAW BLOB SENTENCE.',
            },
          ],
        }),
      );

      final snapshot = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'm1',
        cefrLevel: 'A2',
        primary: const RawSubtitleTrackData(
          bindingId: 'pb_1',
          languageCode: 'en',
          originType: 'local_file',
          offsetMs: 400,
          timelineMap: SubtitleTimelineMap(
            scale: 1.0,
            segments: <SubtitleTimelineSegment>[
              SubtitleTimelineSegment(
                startCueIndex: 0,
                endCueIndex: 5,
                offsetMs: 1000,
              ),
            ],
          ),
          rawCues: <ParsedSubtitleCue>[
            ParsedSubtitleCue(
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: '>> Original raw line.',
            ),
          ],
          patches: <SubtitleCuePatchRecord>[
            SubtitleCuePatchRecord(
              cueIndex: 0,
              startMs: 1200,
              endMs: 3200,
              editedText: 'Snapshot authoritative line.',
              editedTrans: '权威快照译文',
            ),
          ],
        ),
        secondary: null,
      );

      final fakePort = _FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'm1': snapshot,
      });
      final scheduler = DictationScheduler(
        db: db,
        snapshotPort: fakePort,
      );
      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          batchSize: 10,
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
        ),
      );

      final batchRes = await scheduler.scheduleBatch('en', cefrLevel: 'A2');
      expect(batchRes.isOk, isTrue);
      expect(fakePort.calls, hasLength(1));
      expect(fakePort.calls.single.$1.value, 'en');
      expect(fakePort.calls.single.$2, 'm1');
      expect(fakePort.calls.single.$3, 'A2');

      final items = batchRes.valueOrNull!;
      expect(items, hasLength(1));
      expect(items.single.sentenceText, snapshot.cues.single.text);
      expect(items.single.sentenceText, 'Snapshot authoritative line.');
      expect(items.single.translationText, snapshot.cues.single.translation);
    });

    test(
        'pauses dictation on mismatched primary (ja in en) and resumes immediately once corrected to en',
        () async {
      await insertMedia('m_mismatch', updatedAt: 3000);
      const jaSrt = '1\n00:00:01,000 --> 00:00:03,000\nおはようございます。\n';
      await subRepo.bindLocalSubtitle(
        mediaId: 'm_mismatch',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'ja',
        bytes: Uint8List.fromList(utf8.encode(jaSrt)),
        fileName: 'clip.ja.srt',
      );

      final scheduler = DictationScheduler(db: db, snapshotPort: subRepo);
      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
        ),
      );

      final paused = await scheduler.scheduleBatch('en');
      expect(paused.isOk, isTrue);
      expect(paused.valueOrNull, isEmpty);

      // Correct language to English -> generation resumes immediately.
      const enSrt = '1\n00:00:01,000 --> 00:00:03,000\nGood morning everyone.\n';
      await subRepo.bindLocalSubtitle(
        mediaId: 'm_mismatch',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'clip.en.srt',
      );
      final resumed = await scheduler.scheduleBatch('en');
      expect(resumed.isOk, isTrue);
      expect(
        resumed.valueOrNull!.map((e) => e.sentenceText),
        <String>['Good morning everyone.'],
      );
    });

    test(
        'skips unconfirmed primary (und) and secondary-only (zh) tracks without leaking translations',
        () async {
      await insertMedia('m_und', updatedAt: 1000);
      await insertMedia('m_sec_only', updatedAt: 2000);
      await insertMedia('m_matched', updatedAt: 3000);

      const undSrt = '1\n00:00:01,000 --> 00:00:03,000\nUnknown track line.\n';
      await subRepo.bindLocalSubtitle(
        mediaId: 'm_und',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'und',
        bytes: Uint8List.fromList(utf8.encode(undSrt)),
        fileName: 'unknown.srt',
      );

      const zhOnlySrt = '1\n00:00:01,000 --> 00:00:03,000\n仅供母语对照的中文字幕。\n';
      await subRepo.bindLocalSubtitle(
        mediaId: 'm_sec_only',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhOnlySrt)),
        fileName: 'native.zh.srt',
      );

      const enSrt = '1\n00:00:01,000 --> 00:00:03,000\nTarget English cue.\n';
      await subRepo.bindLocalSubtitle(
        mediaId: 'm_matched',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'target.en.srt',
      );

      final scheduler = DictationScheduler(db: db, snapshotPort: subRepo);
      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
        ),
      );

      final batch = (await scheduler.scheduleBatch('en')).valueOrNull!;
      expect(
        batch.map((e) => e.sentenceText),
        <String>['Target English cue.'],
      );
    });

    test('dictationSubtitleSnapshotPortProvider override feeds dictationSchedulerProvider',
        () async {
      await insertMedia('m_prov', updatedAt: 1000);
      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: 'sb_prov',
              mediaId: 'm_prov',
              slot: SubtitleSlot.primaryTarget.dbValue,
              originType: SubtitleOriginType.localFile.dbValue,
              languageCode: 'en',
              updatedAt: 1000,
            ),
          );
      final fakePort = _FakeSnapshotPort(<String, EffectiveSubtitleSnapshot>{
        'm_prov': buildEffectiveSubtitleSnapshot(
          libraryId: StudyLibraryId('en'),
          mediaId: 'm_prov',
          cefrLevel: 'B1',
          primary: const RawSubtitleTrackData(
            bindingId: 'sb_prov',
            languageCode: 'en',
            originType: 'local_file',
            rawCues: <ParsedSubtitleCue>[
              ParsedSubtitleCue(
                index: 0,
                startMs: 0,
                endMs: 2000,
                text: 'Injected provider sentence.',
              ),
            ],
          ),
          secondary: null,
        ),
      });

      final container = ProviderContainer(
        overrides: <Override>[
          dictationDatabaseProvider.overrideWithValue(db),
          dictationSubtitleSnapshotPortProvider.overrideWithValue(fakePort),
        ],
      );
      addTearDown(container.dispose);

      final batch = await container
          .read(dictationSchedulerProvider)
          .scheduleBatch('en');
      expect(batch.isOk, isTrue);
      expect(
        batch.valueOrNull!.map((e) => e.sentenceText),
        <String>['Injected provider sentence.'],
      );
    });

    test(
        'returns Err instead of throwing for invalid languageCode and respects real pre-offset patches & exclusions',
        () async {
      await insertMedia('m_patch', updatedAt: 4000);
      await insertMedia('m_excluded', updatedAt: 5000);
      const srt1 = '1\n00:00:01,000 --> 00:00:03,000\nOriginal cue line.\n';
      const srt2 = '1\n00:00:01,000 --> 00:00:03,000\nExcluded cue line.\n';
      final bind1 = (await subRepo.bindLocalSubtitle(
        mediaId: 'm_patch',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt1)),
        fileName: 'patch.en.srt',
      ))
          .valueOrNull!;
      await subRepo.bindLocalSubtitle(
        mediaId: 'm_excluded',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt2)),
        fileName: 'excluded.en.srt',
      );
      expect(
        (await subRepo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bind1.primaryBindingId!,
          cueIndex: 0,
          startMs: 1200,
          endMs: 3200,
          editedText: 'Patched real cue line.',
        ))
            .isOk,
        isTrue,
      );
      await subRepo.updateTrackOffset(
        mediaId: 'm_patch',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 600,
      );

      final scheduler = DictationScheduler(db: db, snapshotPort: subRepo);
      final invalidRes = await scheduler.scheduleBatch('und');
      expect(invalidRes.isErr, isTrue);
      expect(invalidRes.errorOrNull?.code, EchoErrorCode.invalidInput);

      await scheduler.saveConfig(
        'en',
        const DictationDeckConfig(
          enableClipsAndFavorites: false,
          enableIntensiveCues: true,
          enableMistakePool: false,
          excludedMediaIds: <String>['m_excluded'],
        ),
      );
      final snap = (await subRepo.loadEffectiveSnapshot(
        StudyLibraryId('en'),
        'm_patch',
      ))
          .valueOrNull!;
      final batch = (await scheduler.scheduleBatch('en')).valueOrNull!;
      expect(
        batch.map((e) => e.sentenceText),
        <String>[snap.cues.single.text],
      );
      expect(batch.single.sentenceText, 'Patched real cue line.');
    });
  });
}
