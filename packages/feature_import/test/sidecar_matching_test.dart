import 'package:feature_import/feature_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LocalMediaScanner language-tagged sidecar matching', () {
    test('matches exact stem with priority 2 and language suffix with priority 1', () {
      expect(
        LocalMediaScanner.subtitleMatchPriority(
          'Understand FAST English in 2027 [480p].mp4',
          'Understand FAST English in 2027 [480p].srt',
        ),
        2,
      );
      expect(
        LocalMediaScanner.subtitleMatchPriority(
          'Understand FAST English in 2027 [480p].mp4',
          'Understand FAST English in 2027 [480p].en.srt',
        ),
        1,
      );
      expect(
        LocalMediaScanner.subtitleMatchPriority(
          'Movie.mp4',
          'Movie.zh-CN.ass',
        ),
        1,
      );
      expect(
        LocalMediaScanner.subtitleMatchPriority(
          'Ep1.mp4',
          'Ep10.srt',
        ),
        0,
      );
      expect(
        LocalMediaScanner.subtitleMatchPriority(
          'Ep1.mp4',
          'Ep1.bonus.srt',
        ),
        0,
      );
    });
  });
}
