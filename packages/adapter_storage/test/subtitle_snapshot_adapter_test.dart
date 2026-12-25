import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:adapter_storage/src/database_connection_pool.dart';
import 'package:adapter_storage/src/sqlite_media_library_adapter.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late Directory userMediaDir;
  late StorageDatabasePool pool;
  late SqliteMediaLibraryAdapter mediaLibrary;
  late SqliteSubtitleSnapshotAdapter snapshotAdapter;

  setUp(() async {
    tempDir =
        await Directory.systemTemp.createTemp('echo_subtitle_snapshot_test_');
    userMediaDir =
        await Directory.systemTemp.createTemp('echo_subtitle_snapshot_media_');
    pool = StorageDatabasePool(rootDir: tempDir);
    mediaLibrary = SqliteMediaLibraryAdapter(pool: pool);
    snapshotAdapter = SqliteSubtitleSnapshotAdapter(pool: pool);
  });

  tearDown(() async {
    await pool.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
    if (await userMediaDir.exists()) {
      await userMediaDir.delete(recursive: true);
    }
  });

  Future<String> importSampleMedia(
    StudyLibraryId libraryId, {
    required String fileName,
    String title = 'Sample',
  }) async {
    final file = File(p.join(userMediaDir.path, fileName));
    await file.writeAsBytes(const <int>[1, 2, 3]);
    final res = await mediaLibrary.importMediaItem(
      libraryId,
      NewMediaItemRequest(
        mediaType: 'video',
        title: title,
        sourceScheme: MediaSourceScheme.local,
        sourceUri: file.path,
      ),
    );
    expect(res.isOk, isTrue, reason: 'import failed: ${res.errorOrNull}');
    return res.valueOrNull!.id;
  }

  Future<void> bindWithPayload(
    StudyLibraryId libraryId, {
    required String bindingId,
    required String mediaId,
    required SubtitleSlot slot,
    required String languageCode,
    required String sha256,
    required String payloadJson,
    int offsetMs = 0,
    String? timelineMapJson,
    String originType = 'local_file',
    String? bindingFileBlobHash,
  }) async {
    final res = await mediaLibrary.saveSubtitleBinding(
      libraryId,
      SubtitleBindingRecord(
        id: bindingId,
        mediaId: mediaId,
        slot: slot,
        originType: originType,
        languageCode: languageCode,
        fileBlobHash: bindingFileBlobHash ?? sha256,
        offsetMs: offsetMs,
        timelineMapJson: timelineMapJson,
        updatedAt: 1000,
      ),
      payload: SubtitlePayloadRecord(
        sha256: sha256,
        payloadJson: payloadJson,
        byteSize: utf8.encode(payloadJson).length,
        createdAt: 1000,
        updatedAt: 1000,
      ),
    );
    expect(res.isOk, isTrue, reason: 'save binding failed: ${res.errorOrNull}');
  }

  Future<int> countLibrarySettings(StudyLibraryId libraryId) {
    return pool.withLibraryDb(libraryId, (db) async {
      final row = await db
          .customSelect('SELECT COUNT(*) AS cnt FROM library_settings;')
          .getSingle();
      return row.read<int>('cnt');
    });
  }

  group('SqliteSubtitleSnapshotAdapter', () {
    test(
        'loads payloads and timeline maps strictly from subtitle tables with empty library_settings',
        () async {
      final mediaId = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'tables_only.mp4',
      );
      const primarySha =
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
      const secondarySha =
          'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

      final primaryPayload = jsonEncode(<String, Object?>{
        'cues': <Object?>[
          const ParsedSubtitleCue(
            index: 0,
            startMs: 1000,
            endMs: 3000,
            text: 'Good morning.',
          ).toJson(),
        ],
      });
      // Raw JSON list format (no {"cues": ...} wrapper).
      final secondaryPayload = jsonEncode(<Object?>[
        const ParsedSubtitleCue(
          index: 0,
          startMs: 2000,
          endMs: 4000,
          text: '早上好。',
        ).toJson(),
      ]);
      final timelineMapJson = jsonEncode(
        const SubtitleTimelineMap(
          scale: 1.0,
          segments: <SubtitleTimelineSegment>[
            SubtitleTimelineSegment(
              startCueIndex: 0,
              endCueIndex: 0,
              offsetMs: 1000,
            ),
          ],
        ).toJson(),
      );

      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-tables',
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256: primarySha,
        // Verify uppercase / surrounding whitespace normalization on lookup.
        bindingFileBlobHash: '  ${primarySha.toUpperCase()}  ',
        payloadJson: primaryPayload,
        timelineMapJson: timelineMapJson,
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'sb-tables',
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        sha256: secondarySha,
        payloadJson: secondaryPayload,
      );

      expect(await countLibrarySettings(StudyLibraryId.en), 0);

      final snapRes = await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        mediaId,
      );
      expect(snapRes.isOk, isTrue, reason: '${snapRes.errorOrNull}');
      final snap = snapRes.valueOrNull!;
      expect(snap.cues, hasLength(1));
      expect(snap.cues.single.startMs, 2000);
      expect(snap.cues.single.endMs, 4000);
      expect(snap.cues.single.text, 'Good morning.');
      expect(snap.cues.single.translation, '早上好。');
      expect(snap.primaryLanguageCode, 'en');
      expect(snap.secondaryLanguageCode, 'zh');
      expect(
        snap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.matched,
      );
      expect(await countLibrarySettings(StudyLibraryId.en), 0);
    });

    test(
        'applies 5-step ordering: pre-offset raw patch before timelineMapJson and offsetMs',
        () async {
      final mediaId = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'five_step.mp4',
      );
      const primarySha =
          '1111111111111111111111111111111111111111111111111111111111111111';
      const secondarySha =
          '2222222222222222222222222222222222222222222222222222222222222222';

      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-5',
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256: primarySha,
        offsetMs: 250,
        timelineMapJson: jsonEncode(
          const SubtitleTimelineMap(
            scale: 1.0,
            segments: <SubtitleTimelineSegment>[
              SubtitleTimelineSegment(
                startCueIndex: 0,
                endCueIndex: 10,
                offsetMs: 1000,
              ),
            ],
          ).toJson(),
        ),
        payloadJson: jsonEncode(<String, Object?>{
          'cues': <Object?>[
            const ParsedSubtitleCue(
              index: 10,
              startMs: 5000,
              endMs: 6500,
              text: '>> Second part of sentence.',
            ).toJson(),
            const ParsedSubtitleCue(
              index: 2,
              startMs: 2000,
              endMs: 4500,
              text: 'First part of the',
            ).toJson(),
          ],
        }),
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'sb-5',
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        sha256: secondarySha,
        offsetMs: 250,
        payloadJson: jsonEncode(<String, Object?>{
          'cues': <Object?>[
            const ParsedSubtitleCue(
              index: 0,
              startMs: 2800,
              endMs: 5400,
              text: '旧副轨译文',
            ).toJson(),
            const ParsedSubtitleCue(
              index: 1,
              startMs: 6000,
              endMs: 7500,
              text: '第二段副轨译文',
            ).toJson(),
          ],
        }),
      );

      final patchRes = await snapshotAdapter.saveCuePatch(
        StudyLibraryId.en,
        bindingId: 'pb-5',
        cueIndex: 2,
        startMs: 1800,
        endMs: 4400,
        editedText: 'Opening part of the',
        editedTrans: '手动补丁译文',
      );
      expect(patchRes.isOk, isTrue, reason: '${patchRes.errorOrNull}');

      final snap1 = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        mediaId,
      ))
          .valueOrNull!;
      expect(snap1.cues, hasLength(1));
      expect(snap1.cues.single.startMs, 3050);
      expect(snap1.cues.single.endMs, 7750);
      expect(
        snap1.cues.single.text,
        'Opening part of the Second part of sentence.',
      );
      expect(snap1.cues.single.sourceCueIndices, <int>[2, 10]);
      expect(snap1.cues.single.translation, contains('手动补丁译文'));

      // Updating binding.offsetMs shifts the patched pre-offset timestamps properly.
      await pool.withLibraryDb(StudyLibraryId.en, (db) async {
        await db.customStatement(
          'UPDATE subtitle_bindings SET offset_ms = ? WHERE id = ?;',
          <Object?>[-200, 'pb-5'],
        );
      });
      final snap2 = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        mediaId,
      ))
          .valueOrNull!;
      // Raw patch 1800 -> timelineMap +1000 = 2800 -> offsetMs -200 = 2600.
      expect(snap2.cues.single.startMs, 2600);
      // Raw cue 10 end 6500 -> timelineMap +1000 = 7500 -> offsetMs -200 = 7300.
      expect(snap2.cues.single.endMs, 7300);
    });

    test('retains secondary-only track with patches and sourceCueIndices',
        () async {
      final mediaId = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'secondary_only.mp4',
      );
      const secondarySha =
          '3333333333333333333333333333333333333333333333333333333333333333';

      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'sb-only',
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        sha256: secondarySha,
        offsetMs: 500,
        payloadJson: jsonEncode(<String, Object?>{
          'cues': <Object?>[
            const ParsedSubtitleCue(
              index: 3,
              startMs: 1000,
              endMs: 3000,
              text: '第一句。',
            ).toJson(),
            const ParsedSubtitleCue(
              index: 7,
              startMs: 4000,
              endMs: 6000,
              text: '第二句。',
            ).toJson(),
          ],
        }),
      );

      final patchRes = await snapshotAdapter.saveCuePatch(
        StudyLibraryId.en,
        bindingId: 'sb-only',
        cueIndex: 3,
        startMs: 1200,
        editedText: '修正第一句。',
      );
      expect(patchRes.isOk, isTrue, reason: '${patchRes.errorOrNull}');

      final snap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        mediaId,
      ))
          .valueOrNull!;
      expect(snap.isSecondaryOnly, isTrue);
      expect(
        snap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(snap.cues, hasLength(2));
      expect(snap.cues[0].text, '修正第一句。');
      expect(snap.cues[0].startMs, 1700);
      expect(snap.cues[0].endMs, 3500);
      expect(snap.cues[0].sourceCueIndices, <int>[3]);
      expect(snap.cues[1].text, '第二句。');
      expect(snap.cues[1].startMs, 4500);
      expect(snap.cues[1].endMs, 6500);
      expect(snap.cues[1].sourceCueIndices, <int>[7]);

      // FTS tags secondary-only rows with the secondary track's evidenced language
      // instead of dropping it to 'und' (and only uses 'und' when secondary is blank).
      final ftsHits = (await mediaLibrary.searchSubtitleFts(
        StudyLibraryId.en,
        '修正第一句',
      ))
          .valueOrNull!;
      expect(ftsHits, hasLength(1));
      expect(ftsHits.single.languageCode, 'zh');
    });

    test('reports primaryLanguageMatchStatus as matched, unknown, and mismatch',
        () async {
      const sha =
          '4444444444444444444444444444444444444444444444444444444444444444';
      final payload = jsonEncode(<String, Object?>{
        'cues': <Object?>[
          const ParsedSubtitleCue(
            index: 0,
            startMs: 0,
            endMs: 2000,
            text: 'Line.',
          ).toJson(),
        ],
      });

      final matchedMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'matched.mp4',
      );
      final unknownMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'unknown.mp4',
      );
      final emptyLangMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'empty_lang.mp4',
      );
      final mismatchMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'mismatch.mp4',
      );

      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-match',
        mediaId: matchedMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en-US',
        sha256: sha,
        payloadJson: payload,
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-unk',
        mediaId: unknownMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'und',
        sha256: sha,
        payloadJson: payload,
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-empty',
        mediaId: emptyLangMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: '   ',
        sha256: sha,
        payloadJson: payload,
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-mis',
        mediaId: mismatchMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'ja',
        sha256: sha,
        payloadJson: payload,
      );

      final matchedSnap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        matchedMedia,
      ))
          .valueOrNull!;
      expect(
        matchedSnap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.matched,
      );

      final unknownSnap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        unknownMedia,
      ))
          .valueOrNull!;
      expect(
        unknownSnap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(unknownSnap.primaryLanguageCode, 'und');

      final emptyLangSnap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        emptyLangMedia,
      ))
          .valueOrNull!;
      expect(
        emptyLangSnap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(emptyLangSnap.primaryLanguageCode, 'und');

      final mismatchSnap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        mismatchMedia,
      ))
          .valueOrNull!;
      expect(
        mismatchSnap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.mismatch,
      );
      expect(mismatchSnap.isPrimaryLanguageMismatch, isTrue);
    });

    test(
        'saveCuePatch updates subtitle_fts, preserves untouched fields, and rejects invalid inputs',
        () async {
      final mediaId = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'patch_fts.mp4',
      );
      const sha =
          '5555555555555555555555555555555555555555555555555555555555555555';
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-fts',
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256: sha,
        payloadJson: jsonEncode(<String, Object?>{
          'cues': <Object?>[
            const ParsedSubtitleCue(
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: 'Original placeholder phrase.',
            ).toJson(),
          ],
        }),
      );

      // First patch sets editedText and timestamps.
      final first = await snapshotAdapter.saveCuePatch(
        StudyLibraryId.en,
        bindingId: 'pb-fts',
        cueIndex: 0,
        startMs: 1500,
        endMs: 3500,
        editedText: 'Quantum entanglement breakthrough.',
      );
      expect(first.isOk, isTrue, reason: '${first.errorOrNull}');

      // Second patch sets only editedTrans; previous editedText & timestamps stay intact.
      final second = await snapshotAdapter.saveCuePatch(
        StudyLibraryId.en,
        bindingId: 'pb-fts',
        cueIndex: 0,
        editedTrans: '量子纠缠突破',
      );
      expect(second.isOk, isTrue, reason: '${second.errorOrNull}');

      final snap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        mediaId,
      ))
          .valueOrNull!;
      expect(snap.cues.single.text, 'Quantum entanglement breakthrough.');
      expect(snap.cues.single.translation, '量子纠缠突破');
      expect(snap.cues.single.startMs, 1500);
      expect(snap.cues.single.endMs, 3500);

      final hits = (await mediaLibrary.searchSubtitleFts(
        StudyLibraryId.en,
        'entanglement',
      ))
          .valueOrNull!;
      expect(hits, hasLength(1));
      expect(hits.single.mediaId, mediaId);
      expect(hits.single.languageCode, 'en');
      expect(hits.single.cueText, 'Quantum entanglement breakthrough.');
      expect(hits.single.cueTrans, '量子纠缠突破');

      final oldHits = (await mediaLibrary.searchSubtitleFts(
        StudyLibraryId.en,
        'placeholder',
      ))
          .valueOrNull!;
      expect(oldHits, isEmpty);

      // Reject missing bindingId.
      final missingBinding = await snapshotAdapter.saveCuePatch(
        StudyLibraryId.en,
        bindingId: 'missing-binding',
        cueIndex: 0,
        editedText: 'Nope',
      );
      expect(missingBinding.errorOrNull?.code, EchoErrorCode.invalidInput);

      // Reject negative cueIndex, negative startMs/endMs, and reversed bounds.
      expect(
        (await snapshotAdapter.saveCuePatch(
          StudyLibraryId.en,
          bindingId: 'pb-fts',
          cueIndex: -1,
          editedText: 'Nope',
        ))
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        (await snapshotAdapter.saveCuePatch(
          StudyLibraryId.en,
          bindingId: 'pb-fts',
          cueIndex: 0,
          startMs: -1,
        ))
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        (await snapshotAdapter.saveCuePatch(
          StudyLibraryId.en,
          bindingId: 'pb-fts',
          cueIndex: 0,
          endMs: -5,
        ))
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        (await snapshotAdapter.saveCuePatch(
          StudyLibraryId.en,
          bindingId: 'pb-fts',
          cueIndex: 0,
          startMs: 4000,
          endMs: 2000,
        ))
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
      // Reject endMs earlier than existing patched startMs (1500) even though raw startMs is 1000.
      expect(
        (await snapshotAdapter.saveCuePatch(
          StudyLibraryId.en,
          bindingId: 'pb-fts',
          cueIndex: 0,
          endMs: 1200,
        ))
            .errorOrNull
            ?.code,
        EchoErrorCode.invalidInput,
      );
    });

    test(
        'returns explicit Err(storageError) on corrupted payload JSON or malformed timelineMapJson',
        () async {
      final badSyntaxMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'corrupt_syntax.mp4',
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-corrupt-syntax',
        mediaId: badSyntaxMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256:
            '6666666666666666666666666666666666666666666666666666666666666666',
        payloadJson: '{not valid json',
      );
      final badSyntaxRes = await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        badSyntaxMedia,
      );
      expect(badSyntaxRes.errorOrNull?.code, EchoErrorCode.storageError);

      final badShapeMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'corrupt_shape.mp4',
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-corrupt-shape',
        mediaId: badShapeMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256:
            '7777777777777777777777777777777777777777777777777777777777777777',
        payloadJson: '{"wrong": 123}',
      );
      final badShapeRes = await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        badShapeMedia,
      );
      expect(badShapeRes.errorOrNull?.code, EchoErrorCode.storageError);

      final badCueMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'corrupt_cue.mp4',
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-corrupt-cue',
        mediaId: badCueMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256:
            '8888888888888888888888888888888888888888888888888888888888888888',
        payloadJson: '{"cues": [{"index": "oops", "startMs": 0, "endMs": 100}]}',
      );
      final badCueRes = await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        badCueMedia,
      );
      expect(badCueRes.errorOrNull?.code, EchoErrorCode.storageError);

      // saveCuePatch must also reject corrupted payload JSON instead of writing a patch.
      final badPatchRes = await snapshotAdapter.saveCuePatch(
        StudyLibraryId.en,
        bindingId: 'pb-corrupt-syntax',
        cueIndex: 0,
        editedText: 'Should fail',
      );
      expect(badPatchRes.errorOrNull?.code, EchoErrorCode.storageError);
      expect(
        (await mediaLibrary.listSubtitlePatches(
          StudyLibraryId.en,
          'pb-corrupt-syntax',
        ))
            .valueOrNull,
        isEmpty,
      );

      final badMapMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'corrupt_map.mp4',
      );
      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'pb-corrupt-map',
        mediaId: badMapMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256:
            '9999999999999999999999999999999999999999999999999999999999999999',
        payloadJson: jsonEncode(<String, Object?>{
          'cues': <Object?>[
            const ParsedSubtitleCue(
              index: 0,
              startMs: 0,
              endMs: 1000,
              text: 'Valid cue.',
            ).toJson(),
          ],
        }),
        timelineMapJson: '{broken map json',
      );
      final badMapRes = await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        badMapMedia,
      );
      expect(badMapRes.errorOrNull?.code, EchoErrorCode.storageError);
    });

    test('isolates en and ja physical SQLite files strictly', () async {
      final enMedia = await importSampleMedia(
        StudyLibraryId.en,
        fileName: 'iso_en.mp4',
        title: 'EN Media',
      );
      final jaMedia = await importSampleMedia(
        StudyLibraryId.ja,
        fileName: 'iso_ja.mp4',
        title: 'JA Media',
      );

      const enSha =
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa01';
      const jaSha =
          'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa02';

      await bindWithPayload(
        StudyLibraryId.en,
        bindingId: 'shared-bind-id',
        mediaId: enMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        sha256: enSha,
        payloadJson: jsonEncode(<String, Object?>{
          'cues': <Object?>[
            const ParsedSubtitleCue(
              index: 0,
              startMs: 0,
              endMs: 2000,
              text: 'English line.',
            ).toJson(),
          ],
        }),
      );
      await bindWithPayload(
        StudyLibraryId.ja,
        bindingId: 'shared-bind-id',
        mediaId: jaMedia,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'ja',
        sha256: jaSha,
        payloadJson: jsonEncode(<String, Object?>{
          'cues': <Object?>[
            const ParsedSubtitleCue(
              index: 0,
              startMs: 0,
              endMs: 2000,
              text: '日本語の字幕。',
            ).toJson(),
          ],
        }),
      );

      final patchJa = await snapshotAdapter.saveCuePatch(
        StudyLibraryId.ja,
        bindingId: 'shared-bind-id',
        cueIndex: 0,
        editedText: '修正された日本語。',
      );
      expect(patchJa.isOk, isTrue, reason: '${patchJa.errorOrNull}');

      final enSnap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        enMedia,
      ))
          .valueOrNull!;
      final jaSnap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.ja,
        jaMedia,
      ))
          .valueOrNull!;

      expect(enSnap.cues.single.text, 'English line.');
      expect(
        enSnap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.matched,
      );
      expect(jaSnap.cues.single.text, '修正された日本語。');
      expect(
        jaSnap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.matched,
      );

      // Cross-library media lookup finds nothing in the other physical DB.
      final crossSnap = (await snapshotAdapter.loadEffectiveSnapshot(
        StudyLibraryId.en,
        jaMedia,
      ))
          .valueOrNull!;
      expect(crossSnap.cues, isEmpty);
      expect(
        crossSnap.primaryLanguageMatchStatus,
        SubtitleLanguageMatchStatus.unknown,
      );

      expect(await pool.paths.studyDbFile(StudyLibraryId.en).exists(), isTrue);
      expect(await pool.paths.studyDbFile(StudyLibraryId.ja).exists(), isTrue);
    });
  });
}
