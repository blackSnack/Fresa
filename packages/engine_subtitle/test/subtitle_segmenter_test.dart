import 'dart:io';

import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

void main() {
  group('SubtitleSegmenter (#11)', () {
    test('deoverlap clamps overlapping cue ends without mutating input', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 12200,
          endMs: 17000,
          text: "life English lesson, you're going to go",
        ),
        ParsedSubtitleCue(
          index: 1,
          startMs: 14400,
          endMs: 19700,
          text: 'out into the real world with me and',
        ),
        ParsedSubtitleCue(
          index: 2,
          startMs: 17000,
          endMs: 22900,
          text: 'immerse yourself in how real English',
        ),
      ];

      final cleaned = SubtitleSegmenter.deoverlap(raw);
      expect(cleaned, hasLength(3));
      expect(cleaned[0].endMs, lessThanOrEqualTo(cleaned[1].startMs));
      expect(cleaned[1].endMs, lessThanOrEqualTo(cleaned[2].startMs));
      expect(cleaned[0].endMs, 14400);
      expect(cleaned[1].endMs, 17000);
      expect(cleaned[2].endMs, 22900);
      // Original list must stay untouched.
      expect(raw[0].endMs, 17000);
      expect(raw[1].endMs, 19700);
    });

    test(
      'merges across line wraps and splits mid-cue sentence boundaries while sparing abbreviations, decimals, and URLs',
      () {
        const raw = <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 0,
            startMs: 0,
            endMs: 5800,
            text: 'world? Yes? Well, Dr. Smith paid 3.5 dollars at',
          ),
          ParsedSubtitleCue(
            index: 1,
            startMs: 3200,
            endMs: 7000,
            text: 'speakenglishwithvanessa.com in the U.S. today. Next sentence here.',
          ),
        ];

        final result = SubtitleSegmenter.segment(raw, cefrLevel: 'B2');
        expect(result.length, greaterThanOrEqualTo(2));
        for (var i = 0; i < result.length - 1; i++) {
          expect(result[i].endMs, lessThanOrEqualTo(result[i + 1].startMs));
        }
        expect(result.first.text, contains('world?'));
        expect(result.last.text, 'Next sentence here.');
        // Dr., 3.5, URL, and U.S. should stay inside the second sentence.
        final combinedMiddle = result
            .map((c) => c.text)
            .firstWhere((t) => t.contains('Dr. Smith'));
        expect(combinedMiddle, contains('3.5 dollars'));
        expect(combinedMiddle, contains('speakenglishwithvanessa.com'));
        expect(combinedMiddle, contains('U.S. today.'));
      },
    );

    test(
      'CEFR config splits long run-on sentence into strictly more chunks for A1 than C1',
      () {
        const longText =
            "In this real life English lesson you're going to go out into the real world with me, "
            'and immerse yourself in how real English speakers speak in real situations, '
            'so that you can be armed and ready the next time that you have an English conversation '
            'when you visit a coffee shop and order something delicious for yourself and your friends.';
        const raw = <ParsedSubtitleCue>[
          ParsedSubtitleCue(
            index: 0,
            startMs: 0,
            endMs: 21000,
            text: longText,
          ),
        ];

        final a1Chunks = SubtitleSegmenter.segment(raw, cefrLevel: 'A1');
        final c1Chunks = SubtitleSegmenter.segment(raw, cefrLevel: 'C1');

        expect(a1Chunks.length, greaterThan(c1Chunks.length));
        expect(a1Chunks.length, greaterThanOrEqualTo(3));
        for (var i = 0; i < a1Chunks.length; i++) {
          expect(a1Chunks[i].index, i);
          if (i < a1Chunks.length - 1) {
            expect(a1Chunks[i].endMs, lessThanOrEqualTo(a1Chunks[i + 1].startMs));
          }
        }
      },
    );

    test('passes clean non-overlapping short punctuated cues through intact 1-to-1', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 0,
          endMs: 2500,
          text: 'Hello everyone, welcome back.',
          translation: '大家好，欢迎回来。',
        ),
        ParsedSubtitleCue(
          index: 1,
          startMs: 2800,
          endMs: 5600,
          text: 'Today we practice clear English speaking.',
          translation: '今天我们练习清晰的英语口语。',
        ),
      ];

      final result = SubtitleSegmenter.segment(raw, cefrLevel: 'B1');
      expect(result, hasLength(2));
      expect(result[0].text, raw[0].text);
      expect(result[0].translation, raw[0].translation);
      expect(result[0].startMs, 0);
      expect(result[0].endMs, 2500);
      expect(result[1].text, raw[1].text);
      expect(result[1].translation, raw[1].translation);
      expect(result[1].startMs, 2800);
      expect(result[1].endMs, 5600);
    });

    test('real H:\\video-test Vanessa SRT produces zero overlaps and intact opening sentence', () {
      final file = File(r'H:\video-test\Understand FAST English in 2027 [480p].en.srt');
      if (!file.existsSync()) {
        return;
      }
      final bytes = file.readAsBytesSync();
      final decoded = EncodingDetector.detectAndDecode(bytes).valueOrNull!;
      final parsed = FormatParser.parse(
        rawText: decoded.text,
        fileName: file.path,
        rawBytes: bytes,
      ).valueOrNull!;
      final normalized = SubtitleNormalizer.normalize(parsed);
      expect(normalized.length, greaterThan(1000));

      final segmented = SubtitleSegmenter.segment(normalized, cefrLevel: 'B1');
      expect(segmented, isNotEmpty);

      for (var i = 0; i < segmented.length - 1; i++) {
        expect(
          segmented[i].endMs,
          lessThanOrEqualTo(segmented[i + 1].startMs),
          reason: 'Overlap at cue $i: ${segmented[i].endMs} > ${segmented[i + 1].startMs}',
        );
      }

      expect(
        segmented.first.text,
        contains(
          'Are you ready to speak real English that real English speakers use in the real world?',
        ),
      );

      final hasSeveredAnd = segmented.any(
        (c) => c.text.trim().endsWith('out into the real world with me and'),
      );
      expect(hasSeveredAnd, isFalse);
    });
  });
}
