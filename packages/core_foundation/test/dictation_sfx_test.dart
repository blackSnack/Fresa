import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('DictationSfxSettings', () {
    test('exposes six complete WAV sets matching README filenames', () {
      expect(kDictationSfxSets, hasLength(6));
      final ids = kDictationSfxSets.map((s) => s.id).toList();
      expect(ids, const <String>['01', '02', '03', '04', '05', '06']);
      for (final set in kDictationSfxSets) {
        expect(set.keyAssetPath, endsWith('.wav'));
        expect(set.errorAssetPath, endsWith('.wav'));
        expect(set.correctAssetPath, endsWith('.wav'));
        expect(set.deleteAssetPath, endsWith('.wav'));
        expect(set.keyDurationMs, greaterThan(0));
        expect(set.errorDurationMs, greaterThan(0));
        expect(set.correctDurationMs, greaterThan(0));
        expect(set.deleteDurationMs, greaterThan(0));
      }
    });

    test('round-trips JSON and clamps/normalizes invalid fields', () {
      const original = DictationSfxSettings(
        enabled: true,
        volume: 65,
        keySfxId: '02',
        errorSfxId: '05',
        correctSfxId: '03',
        deleteSfxId: '04',
      );
      final restored = DictationSfxSettings.fromJson(original.toJson());
      expect(restored, original);
      expect(restored.keyAssetPath, 'assets/sfx/02/Key_02_Wood.wav');
      expect(
          restored.errorAssetPath, 'assets/sfx/05/Error_05_Mellow_Chime.wav');
      expect(restored.correctAssetPath,
          'assets/sfx/03/Correct_03_Digital_Ascend.wav');
      expect(
          restored.deleteAssetPath, 'assets/sfx/04/Delete_04_Paper_Tick.wav');
      expect(restored.summaryLabel, '自定义组合');

      final clamped = DictationSfxSettings.fromJson(const <String, dynamic>{
        'enabled': true,
        'volume': 180,
        'keySfxId': 'invalid',
        'errorSfxId': kDictationSfxNoneId,
        'correctSfxId': 'invalid',
        'deleteSfxId': kDictationSfxNoneId,
      });
      expect(clamped.volume, 100);
      expect(clamped.keySfxId, '01');
      expect(clamped.errorSfxId, kDictationSfxNoneId);
      expect(clamped.errorAssetPath, isNull);
      expect(clamped.correctSfxId, '01');
      expect(clamped.deleteSfxId, kDictationSfxNoneId);
    });

    test('returns null asset paths when disabled', () {
      const muted = DictationSfxSettings(
        enabled: false,
        keySfxId: '03',
        errorSfxId: '03',
        correctSfxId: '03',
        deleteSfxId: '03',
      );
      expect(muted.keyAssetPath, isNull);
      expect(muted.errorAssetPath, isNull);
      expect(muted.correctAssetPath, isNull);
      expect(muted.deleteAssetPath, isNull);
      expect(muted.summaryLabel, '已关闭');
    });
  });
}
