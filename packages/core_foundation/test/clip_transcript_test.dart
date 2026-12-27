import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('ClipTranscriptCodec (#132 Part A)', () {
    test('encodes multi-cue segments sorted by (startMs, endMs) while preserving top-level text and translation', () {
      final raw = ClipTranscriptCodec.encode(
        segments: const <ClipTranscriptSegment>[
          ClipTranscriptSegment(
            startMs: 5000,
            endMs: 8000,
            text: 'Second line.',
            translation: '第二句。',
          ),
          ClipTranscriptSegment(
            startMs: 1000,
            endMs: 4000,
            text: 'First line.',
            translation: '第一句。',
          ),
          ClipTranscriptSegment(
            startMs: 8100,
            endMs: 10000,
            text: 'Third line without translation.',
            translation: '',
          ),
        ],
      );

      final map = jsonDecode(raw) as Map<String, dynamic>;
      expect(
        map['text'],
        'First line.\nSecond line.\nThird line without translation.',
      );
      expect(map['translation'], '第一句。\n第二句。');

      final decoded = ClipTranscriptCodec.decodeSegments(raw);
      expect(decoded, hasLength(3));
      expect(decoded[0].startMs, 1000);
      expect(decoded[0].text, 'First line.');
      expect(decoded[0].translation, '第一句。');
      expect(decoded[1].startMs, 5000);
      expect(decoded[1].text, 'Second line.');
      expect(decoded[1].translation, '第二句。');
      expect(decoded[2].startMs, 8100);
      expect(decoded[2].text, 'Third line without translation.');
      expect(decoded[2].translation, '');
    });

    test('decodes legacy single-pair transcriptJson without segments key', () {
      final legacyJson = jsonEncode(<String, dynamic>{
        'text': 'Doing my job, unsuspected.',
        'translation': '我正在工作，毫无疑问。',
      });
      final decoded = ClipTranscriptCodec.decodeSegments(
        legacyJson,
        fallbackStartMs: 12000,
        fallbackEndMs: 15000,
      );
      expect(decoded, hasLength(1));
      expect(decoded.first.startMs, 12000);
      expect(decoded.first.endMs, 15000);
      expect(decoded.first.text, 'Doing my job, unsuspected.');
      expect(decoded.first.translation, '我正在工作，毫无疑问。');
    });

    test('falls back to contextSentence/contextTrans when transcriptJson is malformed or null', () {
      final fromMalformed = ClipTranscriptCodec.decodeSegments(
        '{not-valid-json',
        fallbackText: 'Fallback sentence.',
        fallbackTranslation: '回退译文。',
        fallbackStartMs: 100,
        fallbackEndMs: 200,
      );
      expect(fromMalformed, hasLength(1));
      expect(fromMalformed.first.text, 'Fallback sentence.');
      expect(fromMalformed.first.translation, '回退译文。');

      final empty = ClipTranscriptCodec.decodeSegments(null);
      expect(empty, isEmpty);
    });

    test('skips malformed sibling element inside segments without dropping valid entries', () {
      final mixed = jsonEncode(<String, dynamic>{
        'text': 'fallback',
        'segments': <Object?>[
          <String, Object?>{'startMs': 1000, 'endMs': 2000, 'text': 12345},
          <String, Object?>{
            'startMs': 2100,
            'endMs': 4000,
            'text': 'Valid sibling.',
            'translation': '有效兄弟句。',
          },
        ],
      });
      final decoded = ClipTranscriptCodec.decodeSegments(mixed);
      expect(decoded, hasLength(1));
      expect(decoded.first.text, 'Valid sibling.');
      expect(decoded.first.translation, '有效兄弟句。');
    });
  });
}
