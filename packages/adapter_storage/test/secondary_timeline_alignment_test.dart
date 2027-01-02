import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:adapter_storage/src/database_connection_pool.dart';
import 'package:adapter_storage/src/secondary_timeline_alignment.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

String _fmtSrt(int ms) {
  final c = ms < 0 ? 0 : ms;
  final h = c ~/ 3600000;
  final m = (c % 3600000) ~/ 60000;
  final s = (c % 60000) ~/ 1000;
  final rem = c % 1000;
  return '${h.toString().padLeft(2, '0')}:'
      '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')},'
      '${rem.toString().padLeft(3, '0')}';
}

Uint8List _toSrtBytes(List<ParsedSubtitleCue> cues) {
  final buf = StringBuffer();
  for (var i = 0; i < cues.length; i++) {
    final c = cues[i];
    buf
      ..writeln('${i + 1}')
      ..writeln('${_fmtSrt(c.startMs)} --> ${_fmtSrt(c.endMs)}')
      ..writeln(c.text)
      ..writeln();
  }
  return Uint8List.fromList(utf8.encode(buf.toString()));
}

void main() {
  const scale = 25.0 / 23.976;
  const primaryMap = SubtitleTimelineMap(
    scale: scale,
    segments: <SubtitleTimelineSegment>[
      SubtitleTimelineSegment(
        startCueIndex: 0,
        endCueIndex: 4,
        offsetMs: 500,
      ),
      SubtitleTimelineSegment(
        startCueIndex: 5,
        endCueIndex: 9,
        offsetMs: 3500,
      ),
    ],
  );

  List<ParsedSubtitleCue> buildRawPrimary() => List<ParsedSubtitleCue>.generate(
        10,
        (i) => ParsedSubtitleCue(
          index: i,
          startMs: 10000 + i * 30000,
          endMs: 12500 + i * 30000,
          text: 'Line ${i + 1}.',
        ),
      );

  group('resolveSecondaryTrackAlignment (#263 r5115304268)', () {
    test('inherits primaryMap when secondary shares raw pre-scale timebase', () {
      final rawP = buildRawPrimary();
      final mappedP = primaryMap.apply(rawP);
      // Secondary shares raw primary's pre-scale timebase, shifted +1000ms.
      final rawS = rawP
          .map(
            (c) => c.copyWith(
              startMs: c.startMs + 1000,
              endMs: c.endMs + 1000,
              text: '第${c.index + 1}句。',
            ),
          )
          .toList(growable: false);

      final res = resolveSecondaryTrackAlignment(
        rawPrimaryCues: rawP,
        mappedPrimaryCues: mappedP,
        primaryOffsetMs: 250,
        primaryMap: primaryMap,
        secondaryCues: rawS,
      );

      expect(res.timelineMap, isNotNull);
      expect(res.timelineMap!.scale, closeTo(scale, 0.0001));
      expect(res.timelineMap!.segments.length, 2);
      expect(res.offsetMs, 250);
      final alignedS = res.timelineMap!.apply(rawS);
      for (final i in <int>[0, 4, 5, 9]) {
        expect((alignedS[i].startMs - mappedP[i].startMs).abs(), lessThanOrEqualTo(2));
      }
    });

    test('does NOT double-scale an independently synced secondary track', () {
      final rawP = buildRawPrimary();
      final mappedP = primaryMap.apply(rawP);
      // Secondary ALREADY matches the video's mapped timebase (plus a constant +400ms shift).
      final alreadySyncedS = mappedP
          .map(
            (c) => c.copyWith(
              startMs: c.startMs + 400,
              endMs: c.endMs + 400,
              text: '第${c.index + 1}句。',
            ),
          )
          .toList(growable: false);

      final res = resolveSecondaryTrackAlignment(
        rawPrimaryCues: rawP,
        mappedPrimaryCues: mappedP,
        primaryOffsetMs: 250,
        primaryMap: primaryMap,
        secondaryCues: alreadySyncedS,
      );

      expect(res.timelineMap, isNull);
      expect(res.offsetMs, 250 - 400);
      for (final i in <int>[0, 4, 5, 9]) {
        final shiftedStart = alreadySyncedS[i].startMs + res.offsetMs;
        final targetStart = mappedP[i].startMs + 250;
        expect((shiftedStart - targetStart).abs(), lessThanOrEqualTo(2));
      }
    });

    test('handles different cue counts and irregular ordering safely', () {
      final rawP = buildRawPrimary();
      final mappedP = primaryMap.apply(rawP);
      // Subset of already-synced cues in reversed/irregular index order.
      final subsetS = <ParsedSubtitleCue>[
        mappedP[9].copyWith(index: 0, text: '末句'),
        mappedP[5].copyWith(index: 1, text: '中后句'),
        mappedP[2].copyWith(index: 2, text: '前中句'),
        mappedP[0].copyWith(index: 3, text: '首句'),
      ];

      final res = resolveSecondaryTrackAlignment(
        rawPrimaryCues: rawP,
        mappedPrimaryCues: mappedP,
        primaryOffsetMs: 0,
        primaryMap: primaryMap,
        secondaryCues: subsetS,
      );

      expect(res.timelineMap, isNull);
      expect(res.offsetMs.abs(), lessThanOrEqualTo(50));
    });

    test('does NOT force-inherit primaryMap on unrelated/wrong-episode secondary', () {
      final rawP = buildRawPrimary();
      final mappedP = primaryMap.apply(rawP);
      // Completely unrelated timestamps & rhythm.
      final unrelatedS = <ParsedSubtitleCue>[
        const ParsedSubtitleCue(index: 0, startMs: 120000, endMs: 121500, text: 'A'),
        const ParsedSubtitleCue(index: 1, startMs: 193000, endMs: 194500, text: 'B'),
        const ParsedSubtitleCue(index: 2, startMs: 267000, endMs: 268500, text: 'C'),
      ];

      final res = resolveSecondaryTrackAlignment(
        rawPrimaryCues: rawP,
        mappedPrimaryCues: mappedP,
        primaryOffsetMs: 100,
        primaryMap: primaryMap,
        secondaryCues: unrelatedS,
      );

      expect(res.timelineMap, isNull);
    });

    test('maps non-monotonic secondary cue indices (10s, 160s, 20s) to exact cut segment (#263 r5115558022)', () {
      final rawP = buildRawPrimary();
      final mappedP = primaryMap.apply(rawP);
      // Same pre-scale raw timebase (+1000ms) with cue indices out of timestamp order:
      // idx 0 @ 11s (seg0: +500), idx 1 @ 161s (seg1: +3500), idx 2 @ 21s (seg0: +500),
      // plus the remaining cues so multi-cue support is strong.
      final rawS = <ParsedSubtitleCue>[
        const ParsedSubtitleCue(index: 0, startMs: 11000, endMs: 13500, text: 'S10s'),
        const ParsedSubtitleCue(index: 1, startMs: 161000, endMs: 163500, text: 'S160s'),
        const ParsedSubtitleCue(index: 2, startMs: 21000, endMs: 23500, text: 'S20s'),
        const ParsedSubtitleCue(index: 3, startMs: 41000, endMs: 43500, text: 'S40s'),
        const ParsedSubtitleCue(index: 4, startMs: 71000, endMs: 73500, text: 'S70s'),
        const ParsedSubtitleCue(index: 5, startMs: 101000, endMs: 103500, text: 'S100s'),
        const ParsedSubtitleCue(index: 6, startMs: 191000, endMs: 193500, text: 'S190s'),
        const ParsedSubtitleCue(index: 7, startMs: 221000, endMs: 223500, text: 'S220s'),
        const ParsedSubtitleCue(index: 8, startMs: 251000, endMs: 253500, text: 'S250s'),
        const ParsedSubtitleCue(index: 9, startMs: 281000, endMs: 283500, text: 'S280s'),
      ];

      final res = resolveSecondaryTrackAlignment(
        rawPrimaryCues: rawP,
        mappedPrimaryCues: mappedP,
        primaryOffsetMs: 0,
        primaryMap: primaryMap,
        secondaryCues: rawS,
      );

      expect(res.timelineMap, isNotNull);
      expect(res.timelineMap!.scale, closeTo(scale, 0.0001));
      final alignedS = res.timelineMap!.apply(rawS);
      final expectedShift = (-1000 * scale).round();
      // idx 0 (11s) and idx 2 (21s) MUST both get seg0 offset (+500 + expectedShift),
      // while idx 1 (161s) MUST get seg1 offset (+3500 + expectedShift).
      expect(
        alignedS[0].startMs,
        closeTo((11000 * scale).round() + 500 + expectedShift, 2),
      );
      expect(
        alignedS[1].startMs,
        closeTo((161000 * scale).round() + 3500 + expectedShift, 2),
      );
      expect(
        alignedS[2].startMs,
        closeTo((21000 * scale).round() + 500 + expectedShift, 2),
      );
      // Verify 3 distinct segments in index order: [0..0], [1..1], [2..4], [5..9] ->
      // idx 0=seg0, idx 1=seg1, idx 2..5=seg0, idx 6..9=seg1 (4 segments).
      expect(res.timelineMap!.segments.length, greaterThanOrEqualTo(3));
    });
  });

  group('SqliteSubtitleRepositoryAdapter.autoAlignSecondaryTrack (#263)', () {
    late Directory tempDir;
    late SqliteStorageBundle bundle;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('echo_sec_align_');
      bundle = SqliteStorageBundle.open(rootDir: tempDir);
    });

    tearDown(() async {
      await bundle.closeAll();
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<String> createMedia(String name) async {
      final f = File('${tempDir.path}${Platform.pathSeparator}$name.mp4')
        ..writeAsBytesSync(const <int>[1, 2, 3, 4]);
      final res = await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId('en'),
        NewMediaItemRequest(
          mediaType: 'video',
          title: name,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: f.path,
        ),
      );
      return res.valueOrNull!.id;
    }

    Future<void> seedPrimaryMap(String mediaId, int offsetMs) async {
      final pool = StorageDatabasePool(rootDir: tempDir);
      try {
        await pool.withLibraryDb(
          StudyLibraryId('en'),
          (StudyLibraryDatabase db) async {
            await (db.update(db.studySubtitleBindings)
                  ..where(
                    (t) =>
                        t.mediaId.equals(mediaId) &
                        t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
                  ))
                .write(
              StudySubtitleBindingsCompanion(
                offsetMs: Value(offsetMs),
                timelineMapJson: Value(jsonEncode(primaryMap.toJson())),
              ),
            );
          },
        );
      } finally {
        await pool.closeAll();
      }
    }

    test('persists inherited map for raw-timebase secondary and preserves translations', () async {
      final mediaId = await createMedia('sec_raw');
      final repo = bundle.subtitleRepositoryFor(StudyLibraryId('en'));
      final rawP = buildRawPrimary();
      final rawS = rawP
          .map(
            (c) => c.copyWith(
              startMs: c.startMs + 1000,
              endMs: c.endMs + 1000,
              text: '第${c.index + 1}句。',
            ),
          )
          .toList(growable: false);

      await repo.bindLocalSubtitle(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: _toSrtBytes(rawP),
        fileName: 'p.en.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: _toSrtBytes(rawS),
        fileName: 's.zh.srt',
      );
      await seedPrimaryMap(mediaId, 300);

      final res = await repo.autoAlignSecondaryTrack(mediaId);
      expect(res.isOk, isTrue);
      final track = res.valueOrNull!.track;
      expect(track.secondaryScale, closeTo(scale, 0.0001));
      expect(track.secondarySegmentCount, 2);
      expect(track.secondaryOffsetMs, 300);
      for (final i in <int>[0, 4, 5, 9]) {
        expect(track.cues[i].translation, '第${i + 1}句。');
      }
    });

    test('keeps timelineMapJson null when independent secondary already matches video timebase', () async {
      final mediaId = await createMedia('sec_synced');
      final repo = bundle.subtitleRepositoryFor(StudyLibraryId('en'));
      final rawP = buildRawPrimary();
      final mappedP = primaryMap.apply(rawP);
      final alreadySyncedS = mappedP
          .map(
            (c) => c.copyWith(
              startMs: c.startMs + 400,
              endMs: c.endMs + 400,
              text: '已对齐${c.index + 1}',
            ),
          )
          .toList(growable: false);

      await repo.bindLocalSubtitle(
        mediaId: mediaId,
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: _toSrtBytes(rawP),
        fileName: 'p.en.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: mediaId,
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: _toSrtBytes(alreadySyncedS),
        fileName: 's.zh.srt',
      );
      await seedPrimaryMap(mediaId, 300);

      final res = await repo.autoAlignSecondaryTrack(mediaId);
      expect(res.isOk, isTrue);
      final track = res.valueOrNull!.track;
      expect(track.secondaryScale, closeTo(1.0, 0.0001));
      expect(track.secondarySegmentCount, 1);
      expect(track.secondaryOffsetMs, -100);
      for (final i in <int>[0, 4, 5, 9]) {
        expect(track.cues[i].translation, '已对齐${i + 1}');
      }
    });
  });
}
