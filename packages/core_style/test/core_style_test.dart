import 'dart:math' as math;

import 'package:core_style/core_style.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

double _relativeLuminance(Color c) {
  double linearize(double channel) {
    return channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize(c.r);
  final g = linearize(c.g);
  final b = linearize(c.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrastRatio(Color a, Color b) {
  final l1 = _relativeLuminance(a);
  final l2 = _relativeLuminance(b);
  final bright = math.max(l1, l2);
  final dark = math.min(l1, l2);
  return (bright + 0.05) / (dark + 0.05);
}

void main() {
  group('EchoStyleTokens & multi-skin registry (#19)', () {
    test('satisfies WCAG AA >= 4.5:1 contrast across all 6 Cobalt/Kyoto/Braun variants',
        () {
      expect(EchoStyleRegistry.presets, hasLength(3));
      expect(EchoStyleRegistry.allVariants, hasLength(6));

      for (final tokens in EchoStyleRegistry.allVariants) {
        expect(
          _contrastRatio(tokens.textPrimary, tokens.bgCanvas),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) textPrimary vs bgCanvas',
        );
        expect(
          _contrastRatio(tokens.textPrimary, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) textPrimary vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.textSecondary, tokens.bgElevated),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) textSecondary vs bgElevated',
        );
        expect(
          _contrastRatio(tokens.accentPrimary, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) accentPrimary vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.onAccentPrimary, tokens.accentPrimary),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) onAccentPrimary vs accentPrimary',
        );
        expect(
          _contrastRatio(tokens.accentAcoustic, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) accentAcoustic vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.onAccentAcoustic, tokens.accentAcoustic),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) onAccentAcoustic vs accentAcoustic',
        );
      }
    });

    test('preserves exact Light/Dark geometry & typography tokens per skin preset',
        () {
      const pairs = <(EchoStyleTokens, EchoStyleTokens)>[
        (EchoStyleRegistry.cobaltLight, EchoStyleRegistry.cobaltDark),
        (EchoStyleRegistry.kyotoLight, EchoStyleRegistry.kyotoDark),
        (EchoStyleRegistry.braunLight, EchoStyleRegistry.braunDark),
      ];

      for (final (light, dark) in pairs) {
        expect(light.styleId, dark.styleId);
        expect(light.borderWidth, dark.borderWidth);
        expect(light.cardRadius, dark.cardRadius);
        expect(light.pillRadius, dark.pillRadius);
        expect(light.uiFontFamily, dark.uiFontFamily);
        expect(light.subtitleFontFamily, dark.subtitleFontFamily);
        expect(light.monoFontFamily, dark.monoFontFamily);
        expect(light.vocabHighlightStyle, dark.vocabHighlightStyle);
      }

      // Distinct 4th-dimension vocabulary highlight styles
      expect(
        EchoStyleRegistry.resolve(
          styleId: EchoStyleRegistry.defaultStyleId,
          brightness: Brightness.light,
        ).vocabHighlightStyle,
        VocabHighlightStyle.underline,
      );
      expect(
        EchoStyleRegistry.resolve(
          styleId: EchoStyleRegistry.kyotoStyleId,
          brightness: Brightness.dark,
        ).vocabHighlightStyle,
        VocabHighlightStyle.brush,
      );
      expect(
        EchoStyleRegistry.resolve(
          styleId: EchoStyleRegistry.braunStyleId,
          brightness: Brightness.light,
        ).vocabHighlightStyle,
        VocabHighlightStyle.bracket,
      );

      final mid = EchoStyleRegistry.cobaltLight.lerp(
        EchoStyleRegistry.cobaltDark,
        0.5,
      );
      expect(mid.cardRadius, 12.0);
    });

    testWidgets('switching Cobalt/Kyoto/Braun & Light/Dark keeps widget sizes identical',
        (tester) async {
      final cardKey = GlobalKey();
      Widget buildHarness(String styleId, Brightness brightness) {
        final tokens = EchoStyleRegistry.resolve(
          styleId: styleId,
          brightness: brightness,
        );
        return MaterialApp(
          theme: buildEchoTheme(tokens, brightness),
          home: Scaffold(
            body: Center(
              child: Card(
                key: cardKey,
                child: const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Echo Speak Token Card'),
                ),
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildHarness(EchoStyleRegistry.defaultStyleId, Brightness.light),
      );
      final baseSize = tester.getSize(find.byKey(cardKey));

      for (final preset in EchoStyleRegistry.presets) {
        for (final brightness in Brightness.values) {
          await tester.pumpWidget(buildHarness(preset.id, brightness));
          await tester.pumpAndSettle();
          expect(tester.getSize(find.byKey(cardKey)), baseSize);
        }
      }
    });
  });
}
