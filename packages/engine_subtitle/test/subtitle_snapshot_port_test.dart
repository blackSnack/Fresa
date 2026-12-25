import 'dart:convert';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

void main() {
  group('evaluateSubtitleLanguageMatch (D12–D14)', () {
    test('treats empty/null/und/unknown as unknown, aliases as matched, and others as mismatch', () {
      final en = StudyLibraryId('en');
      expect(
        evaluateSubtitleLanguageMatch(libraryId: en, primaryLanguageCode: null),
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(
        evaluateSubtitleLanguageMatch(libraryId: en, primaryLanguageCode: ''),
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(
        evaluateSubtitleLanguageMatch(libraryId: en, primaryLanguageCode: 'und'),
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(
        evaluateSubtitleLanguageMatch(
          libraryId: en,
          primaryLanguageCode: 'unknown',
        ),
        SubtitleLanguageMatchStatus.unknown,
      );
      expect(
        evaluateSubtitleLanguageMatch(libraryId: en, primaryLanguageCode: 'en'),
        SubtitleLanguageMatchStatus.matched,
      );
      expect(
        evaluateSubtitleLanguageMatch(
          libraryId: en,
          primaryLanguageCode: 'en-US',
        ),
        SubtitleLanguageMatchStatus.matched,
      );
      expect(
        evaluateSubtitleLanguageMatch(
          libraryId: en,
          primaryLanguageCode: 'eng',
        ),
        SubtitleLanguageMatchStatus.matched,
      );
      expect(
        evaluateSubtitleLanguageMatch(libraryId: en, primaryLanguageCode: 'ja'),
        SubtitleLanguageMatchStatus.mismatch,
      );
      expect(
        evaluateSubtitleLanguageMatch(libraryId: en, primaryLanguageCode: 'zh'),
        SubtitleLanguageMatchStatus.mismatch,
      );
      expect(
        evaluateSubtitleLanguageMatch(libraryId: en, primaryLanguageCode: 'fr'),
        SubtitleLanguageMatchStatus.mismatch,
      );

      final zh = StudyLibraryId('zh');
      expect(
        evaluateSubtitleLanguageMatch(
          libraryId: zh,
          primaryLanguageCode: 'zh-Hans',
        ),
        SubtitleLanguageMatchStatus.matched,
      );
      expect(
        evaluateSubtitleLanguageMatch(
          libraryId: zh,
          primaryLanguageCode: 'chi',
        ),
        SubtitleLanguageMatchStatus.matched,
      );
      expect(
        evaluateSubtitleLanguageMatch(libraryId: zh, primaryLanguageCode: 'en'),
        SubtitleLanguageMatchStatus.mismatch,
      );
    });
  });

  group('buildEffectiveSubtitleSnapshot 5-step pipeline', () {
    test('applies patch before timeline map & offsetMs, preserves secondary-only cues and sourceCueIndices', () {
      const primary = RawSubtitleTrackData(
        bindingId: 'pb-1',
        languageCode: 'en',
        originType: 'local_file',
        offsetMs: 250,
        timelineMap: SubtitleTimelineMap(
          scale: 1.0,
          segments: <SubtitleTimelineSegment>[
            SubtitleTimelineSegment(
              startCueIndex: 0,
              endCueIndex: 10,
              offsetMs: 1000,
            ),
          ],
        ),
        rawCues: <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 10,
            startMs: 5000,
            endMs: 6500,
            text: '>> Second part of sentence.',
          ),
          ParsedSubtitleCue(
            index: 2,
            startMs: 2000,
            endMs: 4500,
            text: 'First part of the',
          ),
        ],
        patches: <SubtitleCuePatchRecord>[
          SubtitleCuePatchRecord(
            cueIndex: 2,
            startMs: 1800,
            endMs: 4400,
            editedText: 'Opening part of the',
            editedTrans: '手动补丁译文',
          ),
        ],
      );

      const secondary = RawSubtitleTrackData(
        bindingId: 'sb-1',
        languageCode: 'zh',
        originType: 'local_file',
        offsetMs: 250,
        rawCues: <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 0,
            startMs: 2800,
            endMs: 5400,
            text: '旧副轨译文',
          ),
          ParsedSubtitleCue(
            index: 1,
            startMs: 6000,
            endMs: 7500,
            text: '第二段副轨译文',
          ),
        ],
      );

      final snap = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'm-1',
        cefrLevel: 'B1',
        primary: primary,
        secondary: secondary,
      );

      expect(snap.primaryLanguageMatchStatus, SubtitleLanguageMatchStatus.matched);
      expect(snap.isPrimaryLanguageMismatch, isFalse);
      expect(snap.isSecondaryOnly, isFalse);

      // Step 2 cleaned `>>` and applied pre-offset patch (1800..4400) on raw index 2.
      // Step 3 applied timelineMap (+1000 -> 2800..5400) and offsetMs (+250 -> 3050..5650).
      // Step 5 merged raw index 2 and raw index 10 into one complete sentence.
      expect(snap.cues, hasLength(1));
      final merged = snap.cues.single;
      expect(merged.startMs, 3050);
      expect(merged.endMs, 7750);
      expect(merged.text, 'Opening part of the Second part of sentence.');
      expect(merged.sourceCueIndices, <int>[2, 10]);
      // Patched primary translation on raw index 2 survives overlap with secondary.
      expect(merged.translation, contains('手动补丁译文'));
    });

    test('retains secondary-only cues with patches, offsetMs, and sourceCueIndices', () {
      const secondary = RawSubtitleTrackData(
        bindingId: 'sb-only',
        languageCode: 'zh',
        originType: 'local_file',
        offsetMs: 500,
        rawCues: <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 3,
            startMs: 1000,
            endMs: 3000,
            text: '第一句。',
          ),
          ParsedSubtitleCue(
            index: 7,
            startMs: 4000,
            endMs: 6000,
            text: '第二句。',
          ),
        ],
        patches: <SubtitleCuePatchRecord>[
          SubtitleCuePatchRecord(
            cueIndex: 3,
            startMs: 1200,
            editedText: '修正第一句。',
          ),
        ],
      );

      final snap = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'm-sec',
        cefrLevel: 'B1',
        primary: null,
        secondary: secondary,
      );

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
    });

    test('long split cues preserve back-reference to original raw cue index', () {
      const longSentence =
          "In this real life English lesson you're going to go out into the real world with me, "
          'and immerse yourself in how real English speakers speak in real situations, '
          'so that you can be armed and ready the next time that you have an English conversation '
          'when you visit a coffee shop and order something delicious for yourself and your friends.';
      final snap = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'm-split',
        cefrLevel: 'A1',
        primary: const RawSubtitleTrackData(
          bindingId: 'pb',
          languageCode: 'en',
          originType: 'local_file',
          rawCues: <ParsedSubtitleCue>[
            ParsedSubtitleCue(
              index: 42,
              startMs: 0,
              endMs: 21000,
              text: longSentence,
            ),
          ],
        ),
        secondary: null,
      );

      expect(snap.cues.length, greaterThanOrEqualTo(3));
      for (final cue in snap.cues) {
        expect(cue.sourceCueIndices, <int>[42]);
      }
    });
  });

  group('SubtitleRepository implements SubtitleSnapshotPort & zero-fallback align', () {
    late EchoDatabase db;
    late SubtitleRepository repo;

    setUp(() async {
      db = EchoDatabase.inMemory();
      repo = SubtitleRepository(db: db);
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Demo',
              sourceScheme: 'local',
              sourceUri: '/tmp/demo.mp4',
              updatedAt: 1000,
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    test('patch timestamps stay anchored pre-offset when offsetMs changes later', () async {
      const srt = '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n';
      final bind = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.en.srt',
      );
      final bindingId = bind.valueOrNull!.primaryBindingId!;

      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: 1200,
          endMs: 3200,
          editedText: 'Hello Echo.',
        ))
            .isOk,
        isTrue,
      );

      await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 500,
      );
      final snap1 =
          (await repo.loadEffectiveSnapshot(StudyLibraryId('en'), 'm1'))
              .valueOrNull!;
      expect(snap1.cues.single.text, 'Hello Echo.');
      expect(snap1.cues.single.startMs, 1700);
      expect(snap1.cues.single.endMs, 3700);

      await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: -200,
      );
      final snap2 =
          (await repo.loadEffectiveSnapshot(StudyLibraryId('en'), 'm1'))
              .valueOrNull!;
      expect(snap2.cues.single.startMs, 1000);
      expect(snap2.cues.single.endMs, 3000);
    });

    test('saveCuePatch rejects negative or reversed timestamps and missing bindingId', () async {
      const srt = '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n';
      final bind = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.en.srt',
      );
      final bindingId = bind.valueOrNull!.primaryBindingId!;

      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: 'nonexistent',
          cueIndex: 0,
          editedText: 'Nope',
        ))
            .isErr,
        isTrue,
      );
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: -1,
        ))
            .isErr,
        isTrue,
      );
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: 4000,
          endMs: 2000,
        ))
            .isErr,
        isTrue,
      );
    });

    test('autoAlignTrackWithAudio returns Err and does not modify DB when unreliable', () async {
      const srt = '1\n00:00:02,000 --> 00:00:04,000\nHello world.\n';
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.zh.srt',
      );
      await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        offsetMs: 400,
      );

      final flatSilence = AudioSpeechEnvelope(
        frameMs: 100,
        levels: Uint8List(200),
      );
      final alignRes = await repo.autoAlignTrackWithAudio(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        envelope: flatSilence,
      );
      expect(alignRes.isErr, isTrue);

      final after = (await repo.loadAlignedTrack('m1')).valueOrNull!;
      expect(after.secondaryOffsetMs, 400);
    });

    test('explicit autoAlignSecondaryTrack clears stale timeline_map before applying constant offset', () async {
      const enSrt =
          '1\n00:00:01,000 --> 00:00:03,000\nLine one.\n\n'
          '2\n00:00:05,000 --> 00:00:07,000\nLine two.\n';
      const zhSrt =
          '1\n00:00:02,000 --> 00:00:04,000\n第一句。\n\n'
          '2\n00:00:06,000 --> 00:00:08,000\n第二句。\n';
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'demo.en.srt',
      );
      final secBind = (await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhSrt)),
        fileName: 'demo.zh.srt',
      ))
          .valueOrNull!;
      final secBindingId = secBind.secondaryBindingId!;

      // Inject a stale 2-segment timeline map directly in settings.
      await db.setSetting(
        'subtitle.timeline_map.$secBindingId',
        jsonEncode(const SubtitleTimelineMap(
          scale: 1.0,
          segments: <SubtitleTimelineSegment>[
            SubtitleTimelineSegment(
              startCueIndex: 0,
              endCueIndex: 0,
              offsetMs: 5000,
            ),
            SubtitleTimelineSegment(
              startCueIndex: 1,
              endCueIndex: 1,
              offsetMs: -3000,
            ),
          ],
        ).toJson()),
      );

      final estRes = await repo.autoAlignSecondaryTrack('m1');
      expect(estRes.isOk, isTrue);
      expect(estRes.valueOrNull!.appliedOffsetMs, -1000);
      expect(estRes.valueOrNull!.track.secondarySegmentCount, 1);
      expect(
        await db.getSetting('subtitle.timeline_map.$secBindingId'),
        isNull,
      );
    });

    test('bindLocalSubtitle keeps unknown secondary language as und when unspecified', () async {
      const bilingual = '1\n00:00:01,000 --> 00:00:03,000\nHello world!\n你好世界！\n';
      final res = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'und',
        bytes: Uint8List.fromList(utf8.encode(bilingual)),
        fileName: 'movie.srt',
        splitBilingual: true,
      );
      expect(res.isOk, isTrue);
      final track = res.valueOrNull!;
      expect(track.primaryLanguageCode, 'und');
      expect(track.secondaryLanguageCode, 'und');
    });

    test('SubtitleTrackCandidate.fromJson keeps missing languageCode as und', () {
      final candidate = SubtitleTrackCandidate.fromJson(const <String, dynamic>{
        'id': 'c1',
        'slot': 'primary_target',
        'originType': 'local_file',
        'label': 'Unknown',
        'fileBlobHash': 'abc',
        'addedAtMs': 1,
      });
      expect(candidate.languageCode, 'und');
    });

    test('saveCuePatch rejects nonexistent cueIndex and DualTrackAligner ignores empty secondary cues', () async {
      const srt = '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n';
      final bind = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.en.srt',
      );
      final bindingId = bind.valueOrNull!.primaryBindingId!;

      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 999,
          editedText: 'Ghost',
        ))
            .isErr,
        isTrue,
      );

      final aligned = DualTrackAligner.align(
        primary: const <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 0,
            startMs: 0,
            endMs: 2000,
            text: 'Hello',
            translation: '原有译文',
          ),
        ],
        secondary: const <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 0,
            startMs: 500,
            endMs: 1800,
            text: '   ',
          ),
        ],
        secondaryOffsetMs: -1000,
      );
      expect(aligned.single.translation, '原有译文');
    });

    test('partial second saveCuePatch rejects inverted bounds against existing patch', () async {
      const srt = '1\n00:00:01,000 --> 00:00:03,000\nHello world.\n';
      final bind = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'demo.en.srt',
      );
      final bindingId = bind.valueOrNull!.primaryBindingId!;

      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          startMs: 2500,
          endMs: 3500,
        ))
            .isOk,
        isTrue,
      );
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: bindingId,
          cueIndex: 0,
          endMs: 2000,
        ))
            .isErr,
        isTrue,
      );
    });

    test('autoAlignSecondaryTrack accounts for primary timeline_map before estimating offset', () async {
      const enSrt =
          '1\n00:00:01,000 --> 00:00:03,000\nLine one.\n\n'
          '2\n00:00:05,000 --> 00:00:07,000\nLine two.\n';
      const zhSrt =
          '1\n00:00:02,000 --> 00:00:04,000\n第一句。\n\n'
          '2\n00:00:06,000 --> 00:00:08,000\n第二句。\n';
      final priBind = (await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'demo.en.srt',
      ))
          .valueOrNull!;
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhSrt)),
        fileName: 'demo.zh.srt',
      );

      // Primary timeline_map shifts raw cues by +3000ms (1s->4s, 5s->8s) while offsetMs stays 0.
      await db.setSetting(
        'subtitle.timeline_map.${priBind.primaryBindingId!}',
        jsonEncode(const SubtitleTimelineMap(
          scale: 1.0,
          segments: <SubtitleTimelineSegment>[
            SubtitleTimelineSegment(
              startCueIndex: 0,
              endCueIndex: 1,
              offsetMs: 3000,
            ),
          ],
        ).toJson()),
      );

      final estRes = await repo.autoAlignSecondaryTrack('m1');
      expect(estRes.isOk, isTrue);
      // Mapped primary is 4s..6s & 8s..10s; raw secondary is 2s..4s & 6s..8s -> shift +2000ms.
      expect(estRes.valueOrNull!.appliedOffsetMs, 2000);
    });
  });
}
