import 'dart:convert';
import 'dart:typed_data';

import 'package:charset/charset.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:cp949_codec/cp949_codec.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:enough_convert/enough_convert.dart' show Big5Codec;
import 'package:test/test.dart';

void main() {
  group('Stage 1: EncodingDetector', () {
    test(
        'detects and decodes UTF-8 BOM, UTF-8, GBK, Big5, Shift-JIS, and EUC-KR without mojibake',
        () {
      const zhSimp = '1\n00:00:01,000 --> 00:00:03,000\n你好，暗物质制图师！欢迎登船。\n';
      const zhTrad = '1\n00:00:01,000 --> 00:00:03,000\n歡迎來到繁體字幕與電腦語言學習。\n';
      const jaText =
          '1\n00:00:01,000 --> 00:00:03,000\nこんにちは、これは日本語の字幕テストです。\n';
      const koText = '1\n00:00:01,000 --> 00:00:03,000\n안녕하세요 한국어 자막 테스트입니다.\n';

      // UTF-8 with BOM
      final utf8BomBytes = Uint8List.fromList(<int>[
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode(zhSimp),
      ]);
      final dUtf8Bom = EncodingDetector.detectAndDecode(utf8BomBytes);
      expect(dUtf8Bom.isOk, isTrue);
      expect(dUtf8Bom.valueOrNull!.text, contains('暗物质制图师'));

      // GBK
      final gbkBytes = Uint8List.fromList(gbk.encode(zhSimp));
      final dGbk = EncodingDetector.detectAndDecode(gbkBytes);
      expect(dGbk.isOk, isTrue);
      expect(dGbk.valueOrNull!.text, contains('暗物质制图师'));

      // Big5
      final big5Bytes = Uint8List.fromList(const Big5Codec().encode(zhTrad));
      final dBig5 = EncodingDetector.detectAndDecode(big5Bytes);
      expect(dBig5.isOk, isTrue);
      expect(dBig5.valueOrNull!.text, contains('繁體字幕'));

      // Shift-JIS
      final sjisBytes = Uint8List.fromList(shiftJis.encode(jaText));
      final dSjis = EncodingDetector.detectAndDecode(sjisBytes);
      expect(dSjis.isOk, isTrue);
      expect(dSjis.valueOrNull!.text, contains('これは日本語'));

      // EUC-KR / CP949
      final eucKrBytes = Uint8List.fromList(cp949.encode(koText));
      final dEucKr = EncodingDetector.detectAndDecode(eucKrBytes);
      expect(dEucKr.isOk, isTrue);
      expect(dEucKr.valueOrNull!.text, contains('안녕하세요'));
    });
  });

  group('Stage 2: FormatParser (6 text formats + image track rejection)', () {
    test('rejects .sup / .sub Blu-ray image tracks with unsupportedImageTrack',
        () {
      final supRes = FormatParser.parse(
        rawText: '',
        fileName: 'movie.sup',
        rawBytes: Uint8List.fromList(<int>[0x50, 0x47, 0x00, 0x01]), // PG magic
      );
      expect(supRes.isErr, isTrue);
      expect(supRes.errorOrNull?.code, EchoErrorCode.unsupportedImageTrack);

      final subRes = FormatParser.parse(
        rawText: '',
        fileName: 'movie.sub',
        rawBytes: Uint8List.fromList(<int>[0x00, 0x00, 0x01, 0xBA]),
      );
      expect(subRes.isErr, isTrue);
      expect(subRes.errorOrNull?.code, EchoErrorCode.unsupportedImageTrack);
    });

    test('parses SRT, VTT, ASS, SSA, LRC, and SMI accurately', () {
      const srt = '''
1
00:00:01,500 --> 00:00:04,200
Hello world!
''';
      final srtCues =
          FormatParser.parse(rawText: srt, fileName: 'a.srt').valueOrNull!;
      expect(srtCues, hasLength(1));
      expect(srtCues.single.startMs, 1500);
      expect(srtCues.single.endMs, 4200);
      expect(srtCues.single.text, 'Hello world!');

      const vtt = '''
WEBVTT

00:02.000 --> 00:05.250
<c.highlight>Dark</c> matter cartographer.
''';
      final vttCues =
          FormatParser.parse(rawText: vtt, fileName: 'b.vtt').valueOrNull!;
      expect(vttCues, hasLength(1));
      expect(vttCues.single.startMs, 2000);
      expect(vttCues.single.endMs, 5250);
      expect(vttCues.single.text, contains('cartographer'));

      const ass = '''
[Script Info]
Title: Test

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:10.00,0:00:14.50,Default,,0,0,0,,{\\an8\\pos(320,40)}Hello, Mr. Snail!\\NLook at this.
''';
      final assCues =
          FormatParser.parse(rawText: ass, fileName: 'c.ass').valueOrNull!;
      expect(assCues, hasLength(1));
      expect(assCues.single.startMs, 10000);
      expect(assCues.single.endMs, 14500);
      expect(assCues.single.text, contains('Hello, Mr. Snail!'));

      const lrc = '''
[00:12.30]First lyric line
[00:18.80]Second lyric line
''';
      final lrcCues =
          FormatParser.parse(rawText: lrc, fileName: 'd.lrc').valueOrNull!;
      expect(lrcCues, hasLength(2));
      expect(lrcCues[0].startMs, 12300);
      expect(lrcCues[0].endMs, 18800);
      expect(lrcCues[1].text, 'Second lyric line');

      const smi = '''
<SAMI>
<BODY>
<SYNC Start=1200><P Class=ENCC>Welcome aboard.</P>
<SYNC Start=4600><P Class=ENCC>&nbsp;</P>
</BODY>
</SAMI>
''';
      final smiCues =
          FormatParser.parse(rawText: smi, fileName: 'e.smi').valueOrNull!;
      expect(smiCues, hasLength(1));
      expect(smiCues.single.startMs, 1200);
      expect(smiCues.single.endMs, 4600);
      expect(smiCues.single.text, 'Welcome aboard.');
    });
  });

  group('Stage 3 & 4: Normalizer, Bilingual Split & DualTrackAligner', () {
    test(
        'cleans ASS tags, builds stable contentFingerprint, and splits bilingual cues',
        () {
      final rawCues = <ParsedSubtitleCue>[
        const ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 4000,
          text: r'{\pos(100,200)\c&HFFFFFF&}Hello creature!\N你好小生物！',
        ),
        const ParsedSubtitleCue(
          index: 1,
          startMs: 5000,
          endMs: 9000,
          text: 'Dark matter cartographer.\n暗物质制图师。',
        ),
      ];

      final normalized = SubtitleNormalizer.normalize(rawCues);
      expect(normalized[0].text, 'Hello creature!\n你好小生物！');
      expect(normalized[0].text, isNot(contains(r'\pos')));

      final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
      expect(split.isBilingualDetected, isTrue);
      expect(split.primaryCues.map((c) => c.text).toList(), [
        'Hello creature!',
        'Dark matter cartographer.',
      ]);
      expect(split.secondaryCues.map((c) => c.text).toList(), [
        '你好小生物！',
        '暗物质制图师。',
      ]);

      final fp1 =
          SubtitleNormalizer.computeContentFingerprint(split.primaryCues);
      final fp2 =
          SubtitleNormalizer.computeContentFingerprint(split.primaryCues);
      expect(fp1, hasLength(64));
      expect(fp1, fp2);
    });

    test(
        'removes leading speaker continuation markers from every subtitle line',
        () {
      expect(
        SubtitleNormalizer.cleanText('>> Maya: Hold on!\n>> 继续。'),
        'Maya: Hold on!\n继续。',
      );
      final normalized = SubtitleNormalizer.normalize(const <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 0,
          endMs: 1000,
          text: '>> Hello\n>> 你好',
        ),
      ]);
      expect(normalized.single.text, 'Hello\n你好');
    });

    test(
        'aligns secondary track onto primary cues by overlap and ±100ms offset',
        () {
      const primary = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 4000, text: 'Line 1'),
        ParsedSubtitleCue(index: 1, startMs: 5000, endMs: 8000, text: 'Line 2'),
      ];
      // Secondary cue 2 is delayed +500ms unless offsetMs = -500 compensates
      const secondary = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1200, endMs: 4100, text: '第一句'),
        ParsedSubtitleCue(index: 1, startMs: 5500, endMs: 8500, text: '第二句'),
      ];

      final aligned = DualTrackAligner.align(
        primary: primary,
        secondary: secondary,
        secondaryOffsetMs: -500,
      );
      expect(aligned[0].translation, '第一句');
      expect(aligned[1].translation, '第二句');
    });

    test(
        'primaryOffsetMs shifts both primary and secondary together while secondaryOffsetMs stays relative',
        () {
      const primary = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 4000, text: 'Line 1'),
        ParsedSubtitleCue(index: 1, startMs: 5000, endMs: 8000, text: 'Line 2'),
      ];
      // Secondary is delayed +500ms relative to primary.
      const secondary = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1500, endMs: 4500, text: '第一句'),
        ParsedSubtitleCue(index: 1, startMs: 5500, endMs: 8500, text: '第二句'),
      ];

      // Adjusting primary +3000ms moves both tracks together so alignment stays locked.
      final shiftedTogether = DualTrackAligner.align(
        primary: primary,
        secondary: secondary,
        primaryOffsetMs: 3000,
      );
      expect(shiftedTogether[0].startMs, 4000);
      expect(shiftedTogether[0].endMs, 7000);
      expect(shiftedTogether[0].translation, '第一句');
      expect(shiftedTogether[1].startMs, 8000);
      expect(shiftedTogether[1].translation, '第二句');

      // Relative secondary calibration survives subsequent primary delay changes.
      final shiftedWithRelative = DualTrackAligner.align(
        primary: primary,
        secondary: secondary,
        primaryOffsetMs: 3000,
        secondaryOffsetMs: -500,
      );
      expect(shiftedWithRelative[0].startMs, 4000);
      expect(shiftedWithRelative[0].translation, '第一句');
      expect(shiftedWithRelative[1].startMs, 8000);
      expect(shiftedWithRelative[1].translation, '第二句');
    });

    test('estimateRelativeOffsetMs recovers positive and negative constant shifts', () {
      final primary = List<ParsedSubtitleCue>.generate(
        8,
        (i) => ParsedSubtitleCue(
          index: i,
          startMs: 1000 + i * 5000,
          endMs: 3000 + i * 5000,
          text: 'Line $i',
        ),
      );
      // Secondary is 2400ms early -> needs +2400ms shift.
      final earlySecondary = List<ParsedSubtitleCue>.generate(
        8,
        (i) => ParsedSubtitleCue(
          index: i,
          startMs: 1000 + i * 5000 - 2400,
          endMs: 3000 + i * 5000 - 2400,
          text: '早到 $i',
        ),
      );
      final posEst = DualTrackAligner.estimateRelativeOffsetMs(
        primary: primary,
        secondary: earlySecondary,
      );
      expect(posEst.offsetMs, 2400);
      expect(posEst.baselineCoverage, lessThan(0.45));
      expect(posEst.bestCoverage, greaterThanOrEqualTo(0.70));

      // Secondary is 1500ms late -> needs -1500ms shift.
      final lateSecondary = List<ParsedSubtitleCue>.generate(
        8,
        (i) => ParsedSubtitleCue(
          index: i,
          startMs: 1000 + i * 5000 + 1500,
          endMs: 3000 + i * 5000 + 1500,
          text: '晚到 $i',
        ),
      );
      final negEst = DualTrackAligner.estimateRelativeOffsetMs(
        primary: primary,
        secondary: lateSecondary,
      );
      expect(negEst.offsetMs, -1500);
      expect(negEst.baselineCoverage, lessThan(0.45));
      expect(negEst.bestCoverage, greaterThanOrEqualTo(0.70));
    });
  });

  group('Stage 5: SubtitleRepository non-destructive patches & FTS5', () {
    late EchoDatabase db;
    late SubtitleRepository repo;

    setUp(() async {
      db = EchoDatabase.inMemory();
      repo = SubtitleRepository(db: db);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Demo Film',
              sourceScheme: 'local',
              sourceUri: '/tmp/film.mp4',
              updatedAt: now,
            ),
          );
    });

    tearDown(() async {
      await db.close();
    });

    test(
        'binds bilingual subtitle, persists offset & patches without mutating source, and updates FTS5',
        () async {
      const bilingualSrt = '''
1
00:00:01,000 --> 00:00:04,000
Hello world!
你好世界！

2
00:00:05,000 --> 00:00:08,000
Dark matter cartographer.
暗物质制图师。
''';
      final bytes = Uint8List.fromList(utf8.encode(bilingualSrt));
      final bindRes = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: bytes,
        fileName: 'bilingual.srt',
        splitBilingual: true,
        secondaryLanguageCode: 'zh',
      );
      expect(bindRes.isOk, isTrue);

      // FTS5 searchable right away
      final fts1 = await db.searchSubtitleFts('cartographer');
      expect(fts1, hasLength(1));

      // Adjust secondary delay +300ms
      expect(
        (await repo.updateSecondaryOffset(mediaId: 'm1', offsetMs: 300)).isOk,
        isTrue,
      );

      // Save non-destructive cue patch on cue 1
      final trackBefore = (await repo.loadAlignedTrack('m1')).valueOrNull!;
      expect(trackBefore.secondaryOffsetMs, 300);
      expect(
        (await repo.saveCuePatch(
          bindingId: trackBefore.primaryBindingId!,
          cueIndex: 1,
          editedText: 'Dark matter navigator.',
          editedTrans: '暗物质领航员。',
        ))
            .isOk,
        isTrue,
      );

      final trackAfter = (await repo.loadAlignedTrack('m1')).valueOrNull!;
      expect(trackAfter.cues[1].text, 'Dark matter navigator.');
      expect(trackAfter.cues[1].translation, '暗物质领航员。');

      // FTS5 reflects the patched text cleanly
      final ftsPatched = await db.searchSubtitleFts('navigator');
      expect(ftsPatched, hasLength(1));
      final ftsOld = await db.searchSubtitleFts('cartographer');
      expect(ftsOld, isEmpty);
    });

    test(
        'supports independent primary & secondary delays and mutually exclusive slot candidates',
        () async {
      const enA = '''
1
00:00:01,000 --> 00:00:04,000
Track A hello
''';
      const enB = '''
1
00:00:02,000 --> 00:00:05,000
Track B world
''';
      const zhA = '''
1
00:00:01,000 --> 00:00:04,000
中文一
''';

      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enA)),
        fileName: 'Shameless.S01E01.BluRay.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enB)),
        fileName: 'Shameless.S01E01.WEB-DL.srt',
        originType: SubtitleOriginType.onlineDl,
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhA)),
        fileName: 'zh.srt',
      );

      // Independent primary & secondary delays.
      final pOff = await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 500,
      );
      expect(pOff.isOk, isTrue);
      expect(pOff.valueOrNull!.primaryOffsetMs, 500);
      expect(pOff.valueOrNull!.secondaryOffsetMs, 0);
      expect(pOff.valueOrNull!.cues.first.startMs, 2500);

      final sOff = await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        offsetMs: -200,
      );
      expect(sOff.isOk, isTrue);
      expect(sOff.valueOrNull!.primaryOffsetMs, 500);
      expect(sOff.valueOrNull!.secondaryOffsetMs, -200);

      // Mutually exclusive slot candidates list & toggle.
      final candidates = (await repo.listSlotCandidates(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
      ))
          .valueOrNull!;
      expect(candidates, hasLength(2));
      expect(candidates.where((c) => c.isActive), hasLength(1));
      expect(candidates.first.isActive, isTrue);
      expect(candidates.first.label, 'Shameless.S01E01.WEB-DL');

      // Switch back to Track A.
      final switched = await repo.activateSlotCandidate(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        candidateId: candidates.last.id,
      );
      expect(switched.isOk, isTrue);
      expect(switched.valueOrNull!.cues.first.text, 'Track A hello');

      // Deactivate primary slot preserves candidates in list.
      final deactivated = await repo.deactivateSlot(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
      );
      expect(deactivated.isOk, isTrue);
      expect(deactivated.valueOrNull!.primaryBindingId, isNull);
      final afterOff = (await repo.listSlotCandidates(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
      ))
          .valueOrNull!;
      expect(afterOff, hasLength(2));
      expect(afterOff.where((c) => c.isActive), isEmpty);
    });

    test(
        'auto-aligns shifted secondary subtitle on bind and supports manual autoAlignSecondaryTrack',
        () async {
      final enBuf = StringBuffer();
      final zhLateBuf = StringBuffer();
      String fmt(int ms) {
        final s = ms ~/ 1000;
        final milli = ms % 1000;
        final min = s ~/ 60;
        final sec = s % 60;
        return '00:${min.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')},${milli.toString().padLeft(3, '0')}';
      }

      for (var i = 0; i < 6; i++) {
        final pStart = 5000 + i * 6000;
        final pEnd = pStart + 2200;
        enBuf.writeln('${i + 1}\n${fmt(pStart)} --> ${fmt(pEnd)}\nEnglish line $i\n');
        // Delayed by +3200ms relative to primary.
        zhLateBuf.writeln(
          '${i + 1}\n${fmt(pStart + 3200)} --> ${fmt(pEnd + 3200)}\n中文字幕 $i\n',
        );
      }

      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enBuf.toString())),
        fileName: 'en.srt',
      );
      final boundZh = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhLateBuf.toString())),
        fileName: 'zh_late.srt',
      );
      expect(boundZh.isOk, isTrue);
      expect(boundZh.valueOrNull!.secondaryOffsetMs, -3200);
      expect(boundZh.valueOrNull!.cues.first.translation, '中文字幕 0');

      // Reset offset to 0, then trigger manual autoAlignSecondaryTrack.
      await repo.updateTrackOffset(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        offsetMs: 0,
      );
      final manual = await repo.autoAlignSecondaryTrack('m1');
      expect(manual.isOk, isTrue);
      expect(manual.valueOrNull!.appliedOffsetMs, -3200);
      expect(manual.valueOrNull!.track.secondaryOffsetMs, -3200);
      expect(manual.valueOrNull!.track.cues.last.translation, '中文字幕 5');
    });
  });
}
