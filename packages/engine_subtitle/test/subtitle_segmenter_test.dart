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

  group('SubtitleSegmenter general boundary & acoustic snap invariants (#275)', () {
    test('keeps comma-delimited multi-phrase cue intact without bleeding into next sentence', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 1450, text: 'OK,'),
        ParsedSubtitleCue(index: 1, startMs: 1850, endMs: 2400, text: 'come on,'),
        ParsedSubtitleCue(index: 2, startMs: 2700, endMs: 3600, text: "let's go."),
        ParsedSubtitleCue(
          index: 3,
          startMs: 4200,
          endMs: 6500,
          text: 'We are going to be late for the train.',
        ),
      ];

      final res = SubtitleSegmenter.segmentWithSources(raw, cefrLevel: 'B1');
      expect(res, hasLength(2));
      expect(res[0].text, "OK, come on, let's go.");
      expect(res[0].startMs, 1000);
      expect(res[0].endMs, 3600);
      expect(res[0].sourceCueIndices, <int>[0, 1, 2]);
      expect(res[1].text, 'We are going to be late for the train.');
    });

    test('consolidates short opener across brief pause and hesitation ellipsis even when every raw cue ends in punctuation', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 1550, text: 'OK.'),
        ParsedSubtitleCue(
          index: 1,
          startMs: 2100,
          endMs: 3700,
          text: "Come on, let's... let's go.",
        ),
        ParsedSubtitleCue(
          index: 2,
          startMs: 4900,
          endMs: 6500,
          text: 'Next unrelated sentence.',
        ),
      ];

      final res = SubtitleSegmenter.segmentWithSources(raw, cefrLevel: 'B1');
      expect(res, hasLength(2));
      expect(res[0].text, "OK. Come on, let's... let's go.");
      expect(res[0].startMs, 1000);
      expect(res[0].endMs, 3700);
      expect(res[0].sourceCueIndices, <int>[0, 1]);
      expect(res[1].text, 'Next unrelated sentence.');
    });

    test('merges short opener into leading clause of a 25-word sentence (split before consolidate)', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 10000,
          endMs: 10450,
          text: 'Okay.',
          translation: '好的。',
        ),
        ParsedSubtitleCue(
          index: 1,
          startMs: 10450,
          endMs: 18900,
          text:
              "Well, while you're holding that drink, I would like to ask you because you have worked at many local coffee shops around town.",
          translation: '当你拿着那杯饮料时，我想问问你。',
        ),
      ];

      for (final level in const <String>['A1', 'B1', 'C1']) {
        final res = SubtitleSegmenter.segmentWithSources(raw, cefrLevel: level);
        expect(res.first.text, startsWith('Okay. Well,'), reason: 'level=$level');
        expect(res.any((c) => c.text.trim() == 'Okay.'), isFalse, reason: 'level=$level');
        expect(res.first.translation, contains('好的。'));
        for (var i = 0; i < res.length - 1; i++) {
          expect(res[i].endMs, lessThanOrEqualTo(res[i + 1].startMs));
        }
      }
    });

    test('preserves standalone short utterance across long pause and splits inline multi-speaker dashes cleanly', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 1500, text: 'Wait.'),
        ParsedSubtitleCue(
          index: 1,
          startMs: 2700,
          endMs: 4800,
          text: 'Did you hear that sound outside?',
        ),
        ParsedSubtitleCue(index: 2, startMs: 5200, endMs: 6400, text: '- Okay. - Arms up.'),
        ParsedSubtitleCue(index: 3, startMs: 6500, endMs: 7400, text: '- Already?'),
        ParsedSubtitleCue(index: 4, startMs: 7400, endMs: 8200, text: 'Shut up.'),
        ParsedSubtitleCue(
          index: 5,
          startMs: 8500,
          endMs: 10300,
          text: "- Wait a second-- - Don't interrupt me.",
        ),
      ];

      final res = SubtitleSegmenter.segmentWithSources(raw, cefrLevel: 'B1');
      expect(res.map((c) => c.text).toList(), <String>[
        'Wait.',
        'Did you hear that sound outside?',
        '- Okay.',
        '- Arms up.',
        '- Already?',
        'Shut up.',
        '- Wait a second--',
        "- Don't interrupt me.",
      ]);
    });

    test('does not misclassify mid-clause em-dash or hyphenated words as speaker breaks', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 3600,
          text: 'Wait — this well-known tag-team plan works.',
        ),
      ];

      final res = SubtitleSegmenter.segment(raw, cefrLevel: 'B1');
      expect(res, hasLength(1));
      expect(res.single.text, 'Wait — this well-known tag-team plan works.');
    });

    test('merges same-cue ultra-short tail without letting a long sentence swallow a new short sentence', () {
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 3400,
          text: 'Okay, come on, time for bed. Up the wooden hill. Come on.',
        ),
        ParsedSubtitleCue(
          index: 1,
          startMs: 5000,
          endMs: 10500,
          text: 'Dr. Smith paid 3.5 dollars at example.com in the U.S. today. Next line.',
        ),
      ];

      final res = SubtitleSegmenter.segment(raw, cefrLevel: 'B2');
      expect(res.map((c) => c.text).toList(), <String>[
        'Okay, come on, time for bed.',
        'Up the wooden hill. Come on.',
        'Dr. Smith paid 3.5 dollars at example.com in the U.S. today.',
        'Next line.',
      ]);
    });

    test('handles CJK/Japanese cues without miscounting unspaced sentences as tiny words and handles empty input', () {
      expect(SubtitleSegmenter.segment(const <ParsedSubtitleCue>[]), isEmpty);

      const zhRaw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 0, endMs: 1100, text: '欢迎回到五分钟田野笔记。'),
        ParsedSubtitleCue(index: 1, startMs: 1350, endMs: 2800, text: '今天我们沿着安静的河边散步。'),
      ];
      final zhSeg = SubtitleSegmenter.segment(zhRaw, cefrLevel: 'B1');
      expect(zhSeg, hasLength(2));
      expect(zhSeg[0].text, '欢迎回到五分钟田野笔记。');
      expect(zhSeg[1].text, '今天我们沿着安静的河边散步。');

      const jaHesitation = <ParsedSubtitleCue>[
        ParsedSubtitleCue(index: 0, startMs: 1000, endMs: 2800, text: 'えっと…これから行きましょう。'),
      ];
      final jaSeg = SubtitleSegmenter.segment(jaHesitation, cefrLevel: 'B1');
      expect(jaSeg, hasLength(1));
      expect(jaSeg.single.text, 'えっと…これから行きましょう。');
    });

    test('optional speechSpans snaps synthetic mid-cue split to nearby VAD gap within ±300ms while refusing speech-starving snaps', () {
      // Raw cue [1000..4000] contains two sentences; character projection puts
      // the boundary near ~2350ms, while real VAD silence sits at [2100..2280]
      // (midpoint 2190ms, within ±300ms).
      const raw = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 4000,
          text: 'We keep flour in the pantry. Let us walk to the living room now.',
        ),
      ];
      const vadSpans = <AudioSpeechSpan>[
        AudioSpeechSpan(startMs: 1020, endMs: 2100),
        AudioSpeechSpan(startMs: 2280, endMs: 3920),
      ];

      final snapped = SubtitleSegmenter.segmentWithSources(
        raw,
        cefrLevel: 'B1',
        speechSpans: vadSpans,
      );
      expect(snapped, hasLength(2));
      expect(snapped[0].endMs, 2190);
      expect(snapped[1].startMs, 2190);

      // Guard case: snapping left to [2050..2220] midpoint (2135ms) would
      // starve the left cue's active speech [2220..2368] (148ms -> 0ms), so
      // the speech-preservation guard must reject the snap.
      const hostileSpans = <AudioSpeechSpan>[
        AudioSpeechSpan(startMs: 1000, endMs: 2050),
        AudioSpeechSpan(startMs: 2220, endMs: 3950),
      ];
      // Make left speech sit only in [2220..2368] by placing prior silence gap
      // at [1950..2220] with only 100ms speech before it -> snapping to 2085
      // drops left speech from 248ms to 100ms (< 120ms & < 50%).
      const starvingSpans = <AudioSpeechSpan>[
        AudioSpeechSpan(startMs: 1850, endMs: 1950),
        AudioSpeechSpan(startMs: 2220, endMs: 3950),
      ];
      final unsnapped = SubtitleSegmenter.segmentWithSources(
        raw,
        cefrLevel: 'B1',
      );
      final guarded = SubtitleSegmenter.segmentWithSources(
        raw,
        cefrLevel: 'B1',
        speechSpans: starvingSpans,
      );
      expect(guarded[0].endMs, unsnapped[0].endMs);
      expect(guarded[1].startMs, unsnapped[1].startMs);
      // Confirm hostileSpans (which preserves >1000ms speech on both sides) DOES snap.
      final safeSnap = SubtitleSegmenter.segmentWithSources(
        raw,
        cefrLevel: 'B1',
        speechSpans: hostileSpans,
      );
      expect(safeSnap[0].endMs, 2135);
      expect(safeSnap[1].startMs, 2135);
    });

    test('preserves single-cue Q&A boundary in backward short-tail consolidation', () {
      const enQa = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 3000,
          text: 'Are you ready? Yes.',
        ),
      ];
      final enRes = SubtitleSegmenter.segment(enQa, cefrLevel: 'B1');
      expect(enRes.map((c) => c.text).toList(), <String>[
        'Are you ready?',
        'Yes.',
      ]);

      const zhQa = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 2600,
          text: '你在家吗？ 在。',
        ),
      ];
      final zhRes = SubtitleSegmenter.segment(zhQa, cefrLevel: 'B1');
      expect(zhRes.map((c) => c.text).toList(), <String>[
        '你在家吗？',
        '在。',
      ]);

      // Declarative short tail inside the same cue still consolidates.
      const declTail = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 2800,
          text: 'Up the wooden hill. Come on.',
        ),
      ];
      final declRes = SubtitleSegmenter.segment(declTail, cefrLevel: 'B1');
      expect(declRes.map((c) => c.text).toList(), <String>[
        'Up the wooden hill. Come on.',
      ]);
    });

    test('splits standalone single-cue interrupted inline speaker turns without clean-cue fast-path bypass', () {
      const interruptedSpaced = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 3000,
          text: "- Wait a second-- - Don't interrupt me.",
        ),
      ];
      final spacedRes =
          SubtitleSegmenter.segment(interruptedSpaced, cefrLevel: 'B1');
      expect(spacedRes.map((c) => c.text).toList(), <String>[
        '- Wait a second--',
        "- Don't interrupt me.",
      ]);

      const interruptedAttached = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 2800,
          text: '- Wait a second-- -No.',
        ),
      ];
      final attachedRes =
          SubtitleSegmenter.segment(interruptedAttached, cefrLevel: 'B1');
      expect(attachedRes.map((c) => c.text).toList(), <String>[
        '- Wait a second--',
        '-No.',
      ]);

      const interruptedEmDash = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 2800,
          text: '- Wait a second— - Stop.',
        ),
      ];
      final emDashRes =
          SubtitleSegmenter.segment(interruptedEmDash, cefrLevel: 'B1');
      expect(emDashRes.map((c) => c.text).toList(), <String>[
        '- Wait a second—',
        '- Stop.',
      ]);

      // Mid-sentence interruption without a second speaker dash stays 1 cue.
      const singleSpeakerInterrupt = <ParsedSubtitleCue>[
        ParsedSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 3200,
          text: "It's like a car wreck-- you can't not watch.",
        ),
      ];
      final singleRes =
          SubtitleSegmenter.segment(singleSpeakerInterrupt, cefrLevel: 'B1');
      expect(singleRes.map((c) => c.text).toList(), <String>[
        "It's like a car wreck-- you can't not watch.",
      ]);
    });
  });
}
