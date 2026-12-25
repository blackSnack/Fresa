import 'dart:convert';
import 'dart:math' as math;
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
        'keeps primaryOffsetMs and secondaryOffsetMs independent relative to video timeline and handles secondary-only tracks',
        () {
      const primary = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 4000, text: 'Line 1'),
        ParsedSubtitleCue(index: 1, startMs: 5000, endMs: 8000, text: 'Line 2'),
      ];
      // Secondary aligns directly with the video timeline at +500ms while primary is +500ms.
      const secondary = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 4000, text: '第一句'),
        ParsedSubtitleCue(index: 1, startMs: 5000, endMs: 8000, text: '第二句'),
      ];

      final aligned = DualTrackAligner.align(
        primary: primary,
        secondary: secondary,
        primaryOffsetMs: 500,
        secondaryOffsetMs: 500,
      );
      expect(aligned[0].startMs, 1500);
      expect(aligned[0].translation, '第一句');
      expect(aligned[1].startMs, 5500);
      expect(aligned[1].translation, '第二句');

      // Secondary imported before primary still renders with its own video offset.
      final secondaryOnly = DualTrackAligner.align(
        primary: const <ParsedSubtitleCue>[],
        secondary: secondary,
        secondaryOffsetMs: 1200,
      );
      expect(secondaryOnly, hasLength(2));
      expect(secondaryOnly.first.startMs, 2200);
      expect(secondaryOnly.first.text, '第一句');
    });

    test('AudioSubtitleAligner recovers positive and negative offsets from PCM16 speech envelope', () {
      const sampleRate = 8000;
      const totalSec = 30;
      final samples = Int16List(sampleRate * totalSec);
      final speechWindows = <(int, int)>[
        (4000, 6200),
        (9500, 11800),
        (15000, 17400),
        (21000, 23200),
        (25200, 27600),
      ];
      for (final (sMs, eMs) in speechWindows) {
        final sIdx = (sMs * sampleRate) ~/ 1000;
        final eIdx = (eMs * sampleRate) ~/ 1000;
        for (var i = sIdx; i < eIdx; i++) {
          // 220Hz square-like speech carrier (moderate zero-crossing rate).
          samples[i] = ((i ~/ 18).isEven ? 14000 : -14000);
        }
      }

      final envelope = AudioSubtitleAligner.envelopeFromPcm16(
        samples,
        sampleRateHz: sampleRate,
        frameMs: 100,
      );

      // Cues arrive 2800ms EARLY -> aligner should recommend +2800ms.
      final earlyCues = <ParsedSubtitleCue>[
        for (var i = 0; i < speechWindows.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: speechWindows[i].$1 - 2800,
            endMs: speechWindows[i].$2 - 2800,
            text: 'Line $i',
          ),
      ];
      final posRes = AudioSubtitleAligner.estimateOffsetMs(
        envelope: envelope,
        cues: earlyCues,
      );
      expect(posRes.isReliable, isTrue);
      expect((posRes.offsetMs - 2800).abs(), lessThanOrEqualTo(100));

      // Cues arrive 1900ms LATE -> aligner should recommend -1900ms.
      final lateCues = <ParsedSubtitleCue>[
        for (var i = 0; i < speechWindows.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: speechWindows[i].$1 + 1900,
            endMs: speechWindows[i].$2 + 1900,
            text: 'Line $i',
          ),
      ];
      final negRes = AudioSubtitleAligner.estimateOffsetMs(
        envelope: envelope,
        cues: lateCues,
      );
      expect(negRes.isReliable, isTrue);
      expect((negRes.offsetMs - (-1900)).abs(), lessThanOrEqualTo(100));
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
          StudyLibraryId('en'),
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
        'aligns primary and secondary tracks independently against audio envelope (including secondary-only)',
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

      // Build speech envelope where speech happens at 5s, 11s, 17s, 23s, 29s.
      final levels = Uint8List(360); // 36s at 100ms frames
      for (var i = 0; i < 5; i++) {
        final sStart = 5000 + i * 6000;
        final sEnd = sStart + 2200;
        for (var f = sStart ~/ 100; f < sEnd ~/ 100; f++) {
          levels[f] = 220;
        }
        // Primary arrives 1500ms early; secondary arrives 3200ms late.
        enBuf.writeln(
          '${i + 1}\n${fmt(sStart - 1500)} --> ${fmt(sEnd - 1500)}\nEnglish line $i\n',
        );
        zhLateBuf.writeln(
          '${i + 1}\n${fmt(sStart + 3200)} --> ${fmt(sEnd + 3200)}\n中文字幕 $i\n',
        );
      }
      final envelope = AudioSpeechEnvelope(frameMs: 100, levels: levels);

      // Import SECONDARY first (no primary bound yet).
      final zhOnly = await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhLateBuf.toString())),
        fileName: 'zh_late.srt',
      );
      expect(zhOnly.isOk, isTrue);
      expect(zhOnly.valueOrNull!.cues, hasLength(5));

      final zhAligned = await repo.autoAlignTrackWithAudio(
        mediaId: 'm1',
        slot: SubtitleSlot.secondaryNative,
        envelope: envelope,
      );
      expect(zhAligned.isOk, isTrue);
      expect(zhAligned.valueOrNull!.isReliable, isTrue);
      expect((zhAligned.valueOrNull!.appliedOffsetMs + 3200).abs(), lessThanOrEqualTo(100));

      // Now bind PRIMARY and align independently against the same audio envelope.
      await repo.bindLocalSubtitle(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enBuf.toString())),
        fileName: 'en_early.srt',
      );
      final enAligned = await repo.autoAlignTrackWithAudio(
        mediaId: 'm1',
        slot: SubtitleSlot.primaryTarget,
        envelope: envelope,
      );
      expect(enAligned.isOk, isTrue);
      expect(enAligned.valueOrNull!.isReliable, isTrue);
      expect((enAligned.valueOrNull!.appliedOffsetMs - 1500).abs(), lessThanOrEqualTo(100));
      expect(enAligned.valueOrNull!.track.cues.first.translation, '中文字幕 0');
    });
  });

  group('AudioSubtitleAligner real-media DSP resilience', () {
    test('recovers offset despite 0 dBFS impulse spike and 60 Hz rumble over quiet -26 dBFS speech', () {
      const sampleRate = 8000;
      const durationSec = 45;
      const totalSamples = sampleRate * durationSec;
      final samples = Int16List(totalSamples);
      final cues = <ParsedSubtitleCue>[];

      // Quiet speech (~ -26 dBFS => ~0.05 amplitude = ~1640 int16) at known windows.
      final speechWindowsMs = <List<int>>[
        [4000, 6200],
        [9500, 12000],
        [15200, 17800],
        [22000, 24500],
        [28300, 31000],
        [35000, 37600],
      ];

      for (var i = 0; i < totalSamples; i++) {
        final t = i / sampleRate;
        // Constant 60 Hz rumble (-22 dBFS ~ 0.08).
        var v = 0.08 * math.sin(2 * math.pi * 60.0 * t);
        final tMs = t * 1000.0;
        for (final w in speechWindowsMs) {
          if (tMs >= w[0] && tMs < w[1]) {
            // Mix 320 Hz and 540 Hz speech-like formants at ~ -26 dBFS.
            v += 0.035 * math.sin(2 * math.pi * 320.0 * t) +
                0.025 * math.sin(2 * math.pi * 540.0 * t);
            break;
          }
        }
        samples[i] = (v * 32767.0).round().clamp(-32768, 32767);
      }

      // Inject loud 0 dBFS impulse spike (gunshot/explosion) at 19.0s.
      for (var i = 19 * sampleRate; i < 19 * sampleRate + 600; i++) {
        final t = i / sampleRate;
        samples[i] = (32000 * math.sin(2 * math.pi * 900.0 * t)).round();
      }

      // Cues arrive 1400ms early => aligner must recommend +1400ms.
      for (var i = 0; i < speechWindowsMs.length; i++) {
        cues.add(
          ParsedSubtitleCue(
            index: i,
            startMs: speechWindowsMs[i][0] - 1400,
            endMs: speechWindowsMs[i][1] - 1400,
            text: 'Quiet line $i',
          ),
        );
      }

      final env = AudioSubtitleAligner.envelopeFromPcm16(
        samples,
        sampleRateHz: sampleRate,
        frameMs: 100,
      );
      final res = AudioSubtitleAligner.estimateOffsetMs(
        envelope: env,
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'confidence=${res.confidence}');
      expect((res.offsetMs - 1400).abs(), lessThanOrEqualTo(100));
    });

    test('recovers offset across loud-music intro and quiet-dialogue scene drift', () {
      const n = 1800; // 180s at 100ms
      final levels = Uint8List(n);
      final cues = <ParsedSubtitleCue>[];

      // 0..60s: loud constant music floor (205), speech lifts slightly (228).
      for (var f = 0; f < 600; f++) {
        levels[f] = 205;
      }
      // 60..180s: quiet room tone (50), dialogue (140).
      for (var f = 600; f < n; f++) {
        levels[f] = 50;
      }

      for (var tSec = 8; tSec < 170; tSec += 9) {
        final startF = tSec * 10;
        final endF = startF + 26;
        final speechLevel = tSec < 60 ? 228 : 140;
        for (var f = startF; f < endF && f < n; f++) {
          levels[f] = speechLevel;
        }
        // Cues arrive 2300ms late => aligner must recommend -2300ms.
        cues.add(
          ParsedSubtitleCue(
            index: cues.length,
            startMs: tSec * 1000 + 2300,
            endMs: (tSec * 1000) + 2600 + 2300,
            text: 'Scene line ${cues.length}',
          ),
        );
      }

      final res = AudioSubtitleAligner.estimateOffsetMs(
        envelope: AudioSpeechEnvelope(frameMs: 100, levels: levels),
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'confidence=${res.confidence}');
      expect((res.offsetMs + 2300).abs(), lessThanOrEqualTo(100));
    });

    test('recovers +42s shift using default ±60s search range', () {
      const n = 1800; // 180s at 100ms
      final levels = Uint8List.fromList(List<int>.filled(n, 40));
      final cues = <ParsedSubtitleCue>[];

      for (var tSec = 50; tSec < 170; tSec += 8) {
        final durF = 18 + (tSec % 3) * 7; // vary durations slightly
        final startF = tSec * 10;
        for (var f = startF; f < startF + durF && f < n; f++) {
          levels[f] = 175;
        }
        // Cues are 42s early => aligner must recommend +42000ms.
        cues.add(
          ParsedSubtitleCue(
            index: cues.length,
            startMs: (tSec - 42) * 1000,
            endMs: (tSec - 42) * 1000 + durF * 100,
            text: 'Recap line ${cues.length}',
          ),
        );
      }

      final res = AudioSubtitleAligner.estimateOffsetMs(
        envelope: AudioSpeechEnvelope(frameMs: 100, levels: levels),
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'confidence=${res.confidence}');
      expect((res.offsetMs - 42000).abs(), lessThanOrEqualTo(100));
    });

    test('handles ~75% high duty cycle banter without P30 collapse', () {
      const n = 600; // 60s at 100ms
      final levels = Uint8List.fromList(List<int>.filled(n, 45));
      final cues = <ParsedSubtitleCue>[];
      var cursor = 20; // start at 2s
      var idx = 0;
      while (cursor + 40 < n - 30) {
        final dur = 25 + (idx % 3) * 10; // 2.5s, 3.5s, 4.5s
        final gap = 9 + (idx % 2) * 3; // 0.9s, 1.2s (~76% duty cycle)
        for (var f = cursor; f < cursor + dur; f++) {
          levels[f] = 165;
        }
        cues.add(
          ParsedSubtitleCue(
            index: idx,
            startMs: (cursor - 12) * 100, // 1.2s early => +1200ms
            endMs: (cursor + dur - 12) * 100,
            text: 'Banter $idx',
          ),
        );
        cursor += dur + gap;
        idx++;
      }

      final res = AudioSubtitleAligner.estimateOffsetMs(
        envelope: AudioSpeechEnvelope(frameMs: 100, levels: levels),
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'confidence=${res.confidence}');
      expect((res.offsetMs - 1200).abs(), lessThanOrEqualTo(100));
    });

    test('rejects flat silence and constant tone envelopes', () {
      final cues = <ParsedSubtitleCue>[
        const ParsedSubtitleCue(index: 0, startMs: 2000, endMs: 5000, text: 'A'),
        const ParsedSubtitleCue(index: 1, startMs: 8000, endMs: 11000, text: 'B'),
      ];
      final silenceRes = AudioSubtitleAligner.estimateOffsetMs(
        envelope: AudioSpeechEnvelope(frameMs: 100, levels: Uint8List(300)),
        cues: cues,
      );
      expect(silenceRes.isReliable, isFalse);

      final flatToneRes = AudioSubtitleAligner.estimateOffsetMs(
        envelope: AudioSpeechEnvelope(
          frameMs: 100,
          levels: Uint8List.fromList(List<int>.filled(300, 120)),
        ),
        cues: cues,
      );
      expect(flatToneRes.isReliable, isFalse);
    });
  });

  group('Universal full-timeline alignment (FFT + framerate + ALASS DP)', () {
    List<(int, int)> buildNonPeriodicSpeech(int totalMs, {int seed = 11}) {
      final rng = math.Random(seed);
      final spans = <(int, int)>[];
      var cursor = 8000;
      while (cursor + 5000 < totalMs - 10000) {
        final dur = 900 + rng.nextInt(3200);
        spans.add((cursor, cursor + dur));
        final gap = 600 + rng.nextInt(4500);
        cursor += dur + gap;
      }
      return spans;
    }

    test('recovers constant shift from neural VAD speechSpans', () {
      final truth = buildNonPeriodicSpeech(120000, seed: 3);
      final spans = truth
          .map((s) => AudioSpeechSpan(startMs: s.$1, endMs: s.$2))
          .toList(growable: false);
      final env = AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: 120000,
        frameMs: 100,
        isNeuralVad: true,
      );
      final cues = <ParsedSubtitleCue>[
        for (var i = 0; i < truth.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: truth[i].$1 - 2150,
            endMs: truth[i].$2 - 2150,
            text: 'VAD line $i',
          ),
      ];

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'z=${res.confidence}');
      expect(res.segmentCount, 1);
      expect((res.scale - 1.0).abs(), lessThan(0.0005));
      expect((res.globalOffsetMs - 2150).abs(), lessThanOrEqualTo(100));
    });

    test('auto-detects 23.976 fps -> 25 fps framerate drift over 10 minutes', () {
      final truth = buildNonPeriodicSpeech(600000, seed: 7);
      final spans = truth
          .map((s) => AudioSpeechSpan(startMs: s.$1, endMs: s.$2))
          .toList(growable: false);
      final env = AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: 600000,
        frameMs: 100,
        isNeuralVad: true,
      );

      // Subtitle timestamps run slow by 23.976024/25.0 (need scale ~ 25/23.976024).
      const invRatio = 23.976023976 / 25.0;
      final cues = <ParsedSubtitleCue>[
        for (var i = 0; i < truth.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: ((truth[i].$1 - 1500) * invRatio).round(),
            endMs: ((truth[i].$2 - 1500) * invRatio).round(),
            text: 'FPS line $i',
          ),
      ];

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'z=${res.confidence}');
      expect((res.scale - (25.0 / 23.976023976)).abs(), lessThan(0.005));

      final applied = res.timelineMap.apply(cues);
      final errors = <int>[
        for (var i = 0; i < applied.length; i++)
          (applied[i].startMs - truth[i].$1).abs(),
      ]..sort();
      final medianErr = errors[errors.length ~/ 2];
      expect(medianErr, lessThanOrEqualTo(250));
    });

    test('splits mid-episode HDTV-vs-Blu-ray 5.0s jump cleanly via ALASS DP', () {
      final truth = buildNonPeriodicSpeech(900000, seed: 19);
      final spans = truth
          .map((s) => AudioSpeechSpan(startMs: s.$1, endMs: s.$2))
          .toList(growable: false);
      final env = AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: 900000,
        frameMs: 100,
        isNeuralVad: true,
      );

      // First 300s: cues are +3600ms late (need -3600ms).
      // After 300s: cues are -1400ms early (need +1400ms) -> 5.0s cut jump.
      final cues = <ParsedSubtitleCue>[
        for (var i = 0; i < truth.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: truth[i].$1 + (truth[i].$1 < 300000 ? 3600 : -1400),
            endMs: truth[i].$2 + (truth[i].$1 < 300000 ? 3600 : -1400),
            text: 'Split line $i',
          ),
      ];

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'z=${res.confidence}');
      expect(res.segmentCount, greaterThanOrEqualTo(2));
      expect(res.segmentCount, lessThanOrEqualTo(4));

      final applied = res.timelineMap.apply(cues);
      final earlyErrs = <int>[
        for (var i = 0; i < applied.length; i++)
          if (truth[i].$1 < 250000) (applied[i].startMs - truth[i].$1).abs(),
      ]..sort();
      final lateErrs = <int>[
        for (var i = 0; i < applied.length; i++)
          if (truth[i].$1 > 350000 && truth[i].$1 < 880000)
            (applied[i].startMs - truth[i].$1).abs(),
      ]..sort();
      expect(earlyErrs[earlyErrs.length ~/ 2], lessThanOrEqualTo(200));
      expect(lateErrs[lateErrs.length ~/ 2], lessThanOrEqualTo(200));
    });

    test('does not introduce spurious splits on constant shift with 20% noisy VAD bursts', () {
      final truth = buildNonPeriodicSpeech(600000, seed: 29);
      final rng = math.Random(99);
      final spans = <AudioSpeechSpan>[
        for (final s in truth) AudioSpeechSpan(startMs: s.$1, endMs: s.$2),
      ];
      for (var i = 0; i < truth.length ~/ 5; i++) {
        final t0 = rng.nextInt(585000);
        spans.add(AudioSpeechSpan(startMs: t0, endMs: t0 + 800 + rng.nextInt(900)));
      }
      final env = AudioSpeechEnvelope.fromSpeechSpans(
        spans,
        durationMs: 600000,
        frameMs: 100,
        isNeuralVad: true,
      );
      final cues = <ParsedSubtitleCue>[
        for (var i = 0; i < truth.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: truth[i].$1 + 1800,
            endMs: truth[i].$2 + 1800,
            text: 'Noisy const $i',
          ),
      ];

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cues,
      );
      expect(res.isReliable, isTrue, reason: 'z=${res.confidence}');
      expect(res.segmentCount, 1);
      expect((res.globalOffsetMs + 1800).abs(), lessThanOrEqualTo(150));
    });

    test('rejects completely unrelated / wrong-episode subtitle cues', () {
      final truth = buildNonPeriodicSpeech(300000, seed: 41);
      final unrelated = buildNonPeriodicSpeech(300000, seed: 999);
      final env = AudioSpeechEnvelope.fromSpeechSpans(
        truth.map((s) => AudioSpeechSpan(startMs: s.$1, endMs: s.$2)).toList(),
        durationMs: 300000,
        frameMs: 100,
        isNeuralVad: true,
      );
      final cues = <ParsedSubtitleCue>[
        for (var i = 0; i < unrelated.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: unrelated[i].$1,
            endMs: unrelated[i].$2,
            text: 'Wrong ep $i',
          ),
      ];

      final res = AudioSubtitleAligner.alignTimeline(
        envelope: env,
        cues: cues,
      );
      expect(res.isReliable, isFalse, reason: 'z=${res.confidence}');
    });

    test('persists non-destructive SubtitleTimelineMap in repository, layers manual trim, preserves text patches & clears on rebind', () async {
      final db = EchoDatabase.inMemory();
      addTearDown(db.close);
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-dp',
              mediaType: 'video',
              title: 'DP Movie',
              sourceScheme: 'local',
              sourceUri: '/tmp/dp.mkv',
              updatedAt: now,
            ),
          );

      final truth = buildNonPeriodicSpeech(900000, seed: 19);
      final env = AudioSpeechEnvelope.fromSpeechSpans(
        truth.map((s) => AudioSpeechSpan(startMs: s.$1, endMs: s.$2)).toList(),
        durationMs: 900000,
        frameMs: 100,
        isNeuralVad: true,
      );

      String fmt(int ms) {
        final h = ms ~/ 3600000;
        final m = (ms % 3600000) ~/ 60000;
        final s = (ms % 60000) ~/ 1000;
        final mi = ms % 1000;
        return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')},${mi.toString().padLeft(3, '0')}';
      }

      final srtBuf = StringBuffer();
      for (var i = 0; i < truth.length; i++) {
        final shift = truth[i].$1 < 300000 ? 3600 : -1400;
        srtBuf.writeln(
          '${i + 1}\n${fmt(truth[i].$1 + shift)} --> ${fmt(truth[i].$2 + shift)}\nLine $i\n',
        );
      }

      final repo = SubtitleRepository(db: db);
      await repo.bindLocalSubtitle(
        mediaId: 'm-dp',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srtBuf.toString())),
        fileName: 'split.srt',
      );

      final aligned = await repo.autoAlignTrackWithAudio(
        mediaId: 'm-dp',
        slot: SubtitleSlot.primaryTarget,
        envelope: env,
      );
      expect(aligned.isOk, isTrue);
      expect(aligned.valueOrNull!.isReliable, isTrue);
      expect(aligned.valueOrNull!.segmentCount, greaterThanOrEqualTo(2));
      expect(aligned.valueOrNull!.track.primarySegmentCount, greaterThanOrEqualTo(2));

      final loaded = (await repo.loadAlignedTrack('m-dp')).valueOrNull!;
      final firstAlignedStart = loaded.cues.first.startMs;
      final lastAlignedStart = loaded.cues.last.startMs;
      expect((firstAlignedStart - truth.first.$1).abs(), lessThanOrEqualTo(250));
      expect((lastAlignedStart - truth.last.$1).abs(), lessThanOrEqualTo(250));

      // Layer manual +200ms fine trim on top of piecewise alignment.
      final trimmed = (await repo.updateTrackOffset(
        mediaId: 'm-dp',
        slot: SubtitleSlot.primaryTarget,
        offsetMs: 200,
      ))
          .valueOrNull!;
      expect(trimmed.cues.first.startMs, firstAlignedStart + 200);
      expect(trimmed.cues.last.startMs, lastAlignedStart + 200);

      // Save text patch and confirm piecewise timestamp stays intact.
      expect(
        (await repo.saveCuePatch(
          StudyLibraryId('en'),
          bindingId: trimmed.primaryBindingId!,
          cueIndex: trimmed.cues.first.index,
          editedText: 'Patched line',
        ))
            .isOk,
        isTrue,
      );
      final afterPatch = (await repo.loadAlignedTrack('m-dp')).valueOrNull!;
      expect(afterPatch.cues.first.text, 'Patched line');
      expect(afterPatch.cues.first.startMs, firstAlignedStart + 200);

      // Rebinding replaces fileBlobHash and clears stale timeline map.
      const freshSrt = '1\n00:00:05,000 --> 00:00:07,000\nFresh\n';
      final rebound = (await repo.bindLocalSubtitle(
        mediaId: 'm-dp',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(freshSrt)),
        fileName: 'fresh.srt',
      ))
          .valueOrNull!;
      expect(rebound.primarySegmentCount, 1);
      expect(rebound.cues.first.startMs, 5000);
    });
  });
}
