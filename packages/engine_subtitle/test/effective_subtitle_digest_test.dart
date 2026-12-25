import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:test/test.dart';

EffectiveSubtitleSnapshot _snapshot({
  StudyLibraryId? libraryId,
  String mediaId = 'media-1',
  String cefrLevel = 'B1',
  String? primaryBindingId = 'bind-1',
  String? primaryLanguageCode = 'en',
  String? primaryOriginType = 'local_sidecar',
  int primaryOffsetMs = 0,
  int primarySegmentCount = 1,
  double primaryScale = 1.0,
  String? secondaryBindingId = 'bind-sec',
  String? secondaryLanguageCode = 'zh-CN',
  List<EffectiveSubtitleCue>? cues,
  SubtitleLanguageMatchStatus matchStatus = SubtitleLanguageMatchStatus.matched,
}) {
  final effectiveCues = cues ??
      <EffectiveSubtitleCue>[
        EffectiveSubtitleCue(
          index: 0,
          startMs: 1000,
          endMs: 3000,
          text: 'She hid the book.',
          translation: '她藏起了书。',
          sourceCueIndices: const <int>[0],
        ),
      ];
  return EffectiveSubtitleSnapshot(
    libraryId: libraryId ?? StudyLibraryId.en,
    mediaId: mediaId,
    cefrLevel: cefrLevel,
    cues: effectiveCues,
    alignedCues: effectiveCues.map((c) => c.toParsedCue()).toList(),
    primaryLanguageMatchStatus: matchStatus,
    primaryBindingId: primaryBindingId,
    primaryLanguageCode: primaryLanguageCode,
    primaryOriginType: primaryOriginType,
    primaryOffsetMs: primaryOffsetMs,
    primarySegmentCount: primarySegmentCount,
    primaryScale: primaryScale,
    secondaryBindingId: secondaryBindingId,
    secondaryLanguageCode: secondaryLanguageCode,
  );
}

void main() {
  group('computeEffectiveSubtitleDigest', () {
    final sha256Hex = RegExp(r'^[0-9a-f]{64}$');

    test('returns null when no primary subtitle track is bound', () {
      expect(
        computeEffectiveSubtitleDigest(_snapshot(primaryBindingId: null)),
        isNull,
      );
      expect(
        computeEffectiveSubtitleDigest(_snapshot(primaryBindingId: '   ')),
        isNull,
      );
    });

    test('is deterministic 64-char SHA-256 hex for identical snapshots', () {
      final d1 = computeEffectiveSubtitleDigest(_snapshot());
      final d2 = computeEffectiveSubtitleDigest(_snapshot());
      expect(d1, isNotNull);
      expect(sha256Hex.hasMatch(d1!), isTrue);
      expect(d2, equals(d1));
    });

    test('treats -0.0 and +0.0 scale identically', () {
      expect(
        computeEffectiveSubtitleDigest(_snapshot(primaryScale: -0.0)),
        equals(computeEffectiveSubtitleDigest(_snapshot(primaryScale: 0.0))),
      );
    });

    test('ignores secondary translation and raw cefrLevel metadata when effective primary cues match', () {
      final base = computeEffectiveSubtitleDigest(_snapshot())!;
      expect(
        computeEffectiveSubtitleDigest(
          _snapshot(
            cefrLevel: 'C1',
            secondaryBindingId: 'bind-sec-2',
            secondaryLanguageCode: 'ja',
            cues: <EffectiveSubtitleCue>[
              EffectiveSubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: 'She hid the book.',
                translation: '彼女は本を隠した。',
                sourceCueIndices: const <int>[0],
              ),
            ],
          ),
        ),
        equals(base),
      );
    });

    test('changes whenever any effective primary subtitle field changes', () {
      final base = computeEffectiveSubtitleDigest(_snapshot())!;
      final variants = <String, EffectiveSubtitleSnapshot>{
        'libraryId': _snapshot(libraryId: StudyLibraryId.es),
        'mediaId': _snapshot(mediaId: 'media-2'),
        'primaryBindingId': _snapshot(primaryBindingId: 'bind-2'),
        'primaryLanguageCode': _snapshot(primaryLanguageCode: 'en-GB'),
        'primaryOriginType': _snapshot(primaryOriginType: 'online_search'),
        'primaryOffsetMs': _snapshot(primaryOffsetMs: 250),
        'primarySegmentCount': _snapshot(primarySegmentCount: 2),
        'primaryScale': _snapshot(primaryScale: 1.001),
        'cueText': _snapshot(
          cues: <EffectiveSubtitleCue>[
            EffectiveSubtitleCue(
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: 'She kept the book.',
              translation: '她藏起了书。',
              sourceCueIndices: const <int>[0],
            ),
          ],
        ),
        'cueStartMs': _snapshot(
          cues: <EffectiveSubtitleCue>[
            EffectiveSubtitleCue(
              index: 0,
              startMs: 1200,
              endMs: 3000,
              text: 'She hid the book.',
              translation: '她藏起了书。',
              sourceCueIndices: const <int>[0],
            ),
          ],
        ),
        'cueEndMs': _snapshot(
          cues: <EffectiveSubtitleCue>[
            EffectiveSubtitleCue(
              index: 0,
              startMs: 1000,
              endMs: 3200,
              text: 'She hid the book.',
              translation: '她藏起了书。',
              sourceCueIndices: const <int>[0],
            ),
          ],
        ),
        'sourceCueIndices': _snapshot(
          cues: <EffectiveSubtitleCue>[
            EffectiveSubtitleCue(
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: 'She hid the book.',
              translation: '她藏起了书。',
              sourceCueIndices: const <int>[0, 1],
            ),
          ],
        ),
        'cueCount': _snapshot(
          cues: <EffectiveSubtitleCue>[
            EffectiveSubtitleCue(
              index: 0,
              startMs: 1000,
              endMs: 3000,
              text: 'She hid the book.',
              translation: '她藏起了书。',
              sourceCueIndices: const <int>[0],
            ),
            EffectiveSubtitleCue(
              index: 1,
              startMs: 3100,
              endMs: 4000,
              text: 'Yes.',
              translation: '是的。',
              sourceCueIndices: const <int>[1],
            ),
          ],
        ),
      };

      for (final entry in variants.entries) {
        expect(
          computeEffectiveSubtitleDigest(entry.value),
          isNot(equals(base)),
          reason: 'Expected digest to change for ${entry.key}',
        );
      }
    });
  });
}
