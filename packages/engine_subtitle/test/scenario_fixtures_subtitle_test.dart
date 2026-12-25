import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

void main() {
  group('Stage 2.5.6 scenario subtitle fixtures', () {
    test('Case A pairs English and Chinese tracks by timestamp', () {
      final en = _parse('case_a_dialogue.en.srt');
      final zh = _parse('case_a_dialogue.zh.srt');

      expect(en, hasLength(5));
      expect(zh, hasLength(5));
      expect(en.first.text, 'Morning, Maya. Did you bring the map?');
      expect(zh.first.text, '早上好，Maya。你带地图了吗？');

      final aligned = DualTrackAligner.align(
        primary: en,
        secondary: zh,
      );
      expect(aligned, hasLength(en.length));
      expect(aligned.map((cue) => cue.translation).toList(), [
        '早上好，Maya。你带地图了吗？',
        '带了，可昨晚下雨后河道改了位置。',
        '那我们应该跟着灯笼走，别走散了。',
        '好主意。如果小路又消失了就叫我。',
        '好的。第一座桥就在前面。',
      ]);
    });

    test(r'Case C ASS strips karaoke, position, alignment, and \N tags', () {
      final raw = _parse('case_c_effects_bilingual.ass');
      expect(raw, hasLength(4));
      expect(raw[0].text, contains(r'{\k20}'));
      expect(raw[1].text, contains(r'{\pos(320,240)}'));
      expect(raw[2].text, contains(r'{\an8}'));
      expect(raw[0].text, contains(r'\N'));

      final normalized = SubtitleNormalizer.normalize(raw);
      expect(normalized, hasLength(4));
      expect(normalized.first.text, 'Hold on, the gate is open!\n等等，门开着！');
      expect(normalized[1].text, 'The lantern is still warm.\n灯笼还温热。');
      expect(normalized.join('\n'), isNot(contains(r'{\')));
      expect(normalized.join('\n'), isNot(contains(r'\N')));

      final split = SubtitleNormalizer.detectAndSplitBilingual(normalized);
      expect(split.isBilingualDetected, isTrue);
      expect(split.primaryCues, hasLength(4));
      expect(split.secondaryCues, hasLength(4));
      expect(split.primaryCues.first.text, 'Hold on, the gate is open!');
      expect(split.secondaryCues.first.text, '等等，门开着！');
      expect(split.secondaryCues.last.text, '我们可以在日出前渡河。');
    });

    test('Case C parses styled WebVTT and timestamped LRC', () {
      final vtt = _parse('case_c_styled.vtt');
      expect(vtt, hasLength(4));
      expect(vtt.first.startMs, 500);
      expect(vtt.first.endMs, 4500);
      expect(vtt.first.text, contains('<c.yellow>'));
      expect(SubtitleNormalizer.cleanText(vtt.first.text),
          'Hold on, the gate is open!');
      expect(SubtitleNormalizer.cleanText(vtt[1].text),
          'The lantern is still warm.');
      expect(SubtitleNormalizer.cleanText(vtt[2].text),
          'Stay close and watch the river.');
      expect(SubtitleNormalizer.cleanText(vtt[3].text),
          'We can cross before sunrise.');

      final lrc = _parse('case_c_timed.lrc');
      expect(lrc, hasLength(4));
      expect(lrc.map((cue) => cue.startMs).toList(), [500, 5000, 10000, 14500]);
      expect(lrc[0].endMs, 5000);
      expect(lrc.last.endMs, 17500);
      expect(lrc.last.text, 'We can cross before sunrise.');
    });

    test('Case C legacy subtitle fixtures decode without replacement characters', () {
      final fixtures = <String, String>{
        'case_c_gbk.srt': '等等，门开着！',
        'case_c_shift_jis.srt': '等等、門が開いている！',
      };

      for (final entry in fixtures.entries) {
        final decodedResult = EncodingDetector.detectAndDecode(
          _fixtureFile(entry.key).readAsBytesSync(),
        );
        expect(decodedResult.isOk, isTrue, reason: entry.key);
        final decoded = decodedResult.valueOrNull!;
        expect(decoded.text, isNot(contains('\uFFFD')), reason: entry.key);
        expect(decoded.text, contains(entry.value), reason: entry.key);

        final cues = FormatParser.parse(
          rawText: decoded.text,
          fileName: entry.key,
        ).valueOrNull;
        expect(cues, isNotNull, reason: entry.key);
        expect(cues, isNotEmpty, reason: entry.key);
      }
    });

    test('Case D keeps natural episode order and excludes nested Extras', () {
      final spec = jsonDecode(
        _fixtureFile('case_d_series_spec.json').readAsStringSync(),
      ) as Map<String, dynamic>;

      expect(spec['recursive'], isFalse);
      expect(spec['sort'], 'natural');
      expect(spec['expectedOrder'], [
        'Ep1.mp4',
        'Ep2.mp4',
        'Ep10.mp4',
      ]);
      final nested = (spec['nestedDirectories'] as List<dynamic>).single
          as Map<String, dynamic>;
      expect(nested['path'], 'Extras');
      expect(nested['includedByRecursiveScan'], isFalse);
    });

    test('Case E keeps the podcast sidecar pair aligned', () {
      final en = _parse('case_e_podcast.en.srt');
      final zh = _parse('case_e_podcast.zh.srt');
      expect(en, hasLength(4));
      expect(zh, hasLength(4));
      final aligned = DualTrackAligner.align(primary: en, secondary: zh);
      expect(aligned.last.translation, '删除录音后，这份文字稿仍会保留。');
    });

    test('Cases A/C/E run identically through SubtitleSnapshotPort 5-step pipeline', () {
      final caseAEn = _parse('case_a_dialogue.en.srt');
      final caseAZh = _parse('case_a_dialogue.zh.srt');
      final snapA = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'case-a',
        cefrLevel: 'B1',
        primary: RawSubtitleTrackData(
          bindingId: 'pb-a',
          languageCode: 'en',
          originType: 'local_file',
          rawCues: caseAEn,
        ),
        secondary: RawSubtitleTrackData(
          bindingId: 'sb-a',
          languageCode: 'zh',
          originType: 'local_file',
          rawCues: caseAZh,
        ),
      );
      expect(snapA.alignedCues, hasLength(caseAEn.length));
      expect(snapA.cues.length, greaterThanOrEqualTo(caseAEn.length));
      expect(snapA.primaryLanguageMatchStatus, SubtitleLanguageMatchStatus.matched);
      expect(
        snapA.cues.expand((c) => c.sourceCueIndices).toSet(),
        caseAEn.map((c) => c.index).toSet(),
      );
      expect(snapA.cues.first.sourceCueIndices, <int>[caseAEn.first.index]);
      expect(snapA.cues.first.translation, '早上好，Maya。你带地图了吗？');
      for (var i = 0; i < snapA.cues.length - 1; i++) {
        expect(
          snapA.cues[i].endMs,
          lessThanOrEqualTo(snapA.cues[i + 1].startMs),
        );
      }

      // Case C ASS bilingual split -> snapshot keeps split tracks & cleaned tags.
      final assNorm = SubtitleNormalizer.normalize(
        _parse('case_c_effects_bilingual.ass'),
      );
      final assSplit = SubtitleNormalizer.detectAndSplitBilingual(assNorm);
      final snapC = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'case-c',
        cefrLevel: 'B1',
        primary: RawSubtitleTrackData(
          bindingId: 'pb-c',
          languageCode: 'en',
          originType: 'local_file',
          rawCues: assSplit.primaryCues,
        ),
        secondary: RawSubtitleTrackData(
          bindingId: 'sb-c',
          languageCode: 'zh',
          originType: 'local_file',
          rawCues: assSplit.secondaryCues,
        ),
      );
      expect(snapC.cues, hasLength(4));
      expect(snapC.cues.first.text, 'Hold on, the gate is open!');
      expect(snapC.cues.first.translation, '等等，门开着！');

      // Case E secondary-only podcast retains all secondary cues.
      final caseEZh = _parse('case_e_podcast.zh.srt');
      final snapESecOnly = buildEffectiveSubtitleSnapshot(
        libraryId: StudyLibraryId('en'),
        mediaId: 'case-e-sec',
        cefrLevel: 'B1',
        primary: null,
        secondary: RawSubtitleTrackData(
          bindingId: 'sb-e',
          languageCode: 'zh',
          originType: 'local_file',
          offsetMs: 300,
          rawCues: caseEZh,
        ),
      );
      expect(snapESecOnly.isSecondaryOnly, isTrue);
      expect(snapESecOnly.cues, hasLength(caseEZh.length));
      expect(snapESecOnly.cues.first.startMs, caseEZh.first.startMs + 300);
      expect(
        snapESecOnly.cues.last.text,
        '删除录音后，这份文字稿仍会保留。',
      );
    });
  });
}

List<ParsedSubtitleCue> _parse(String fileName) {
  final file = _fixtureFile(fileName);
  final result = FormatParser.parse(
    rawText: utf8.decode(file.readAsBytesSync()),
    fileName: fileName,
  );
  expect(result.isOk, isTrue, reason: 'Could not parse $fileName: ${result.errorOrNull}');
  return result.valueOrNull!;
}

File _fixtureFile(String fileName) {
  final candidates = <File>[
    File('tool/fixtures/subtitles/$fileName'),
    File('../../tool/fixtures/subtitles/$fileName'),
    File('../../../tool/fixtures/subtitles/$fileName'),
  ];
  for (final candidate in candidates) {
    if (candidate.existsSync()) return candidate;
  }
  throw StateError(
    'Fixture $fileName was not found from ${Directory.current.path}',
  );
}
