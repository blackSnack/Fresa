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
  group('EchoStyleTokens & Cobalt defaults', () {
    test('satisfies WCAG AA >= 4.5:1 contrast across Light and Dark surfaces', () {
      for (final tokens in [
        EchoStyleRegistry.cobaltLight,
        EchoStyleRegistry.cobaltDark,
      ]) {
        expect(
          _contrastRatio(tokens.textPrimary, tokens.bgCanvas),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} textPrimary vs bgCanvas',
        );
        expect(
          _contrastRatio(tokens.textPrimary, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} textPrimary vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.textSecondary, tokens.bgElevated),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} textSecondary vs bgElevated',
        );
        expect(
          _contrastRatio(tokens.accentPrimary, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} accentPrimary vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.onAccentPrimary, tokens.accentPrimary),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} onAccentPrimary vs accentPrimary',
        );
        expect(
          _contrastRatio(tokens.accentAcoustic, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} accentAcoustic vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.onAccentAcoustic, tokens.accentAcoustic),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} onAccentAcoustic vs accentAcoustic',
        );
      }
    });

    test('preserves exact geometry & typography tokens when switching Light/Dark', () {
      const light = EchoStyleRegistry.cobaltLight;
      const dark = EchoStyleRegistry.cobaltDark;

      expect(light.borderWidth, dark.borderWidth);
      expect(light.cardRadius, dark.cardRadius);
      expect(light.pillRadius, dark.pillRadius);
      expect(light.uiFontFamily, dark.uiFontFamily);
      expect(light.subtitleFontFamily, dark.subtitleFontFamily);
      expect(light.monoFontFamily, dark.monoFontFamily);
      expect(light.vocabHighlightStyle, dark.vocabHighlightStyle);

      final mid = light.lerp(dark, 0.5);
      expect(mid.cardRadius, 12.0);
    });

    testWidgets('switching Light/Dark ThemeData keeps widget sizes identical', (tester) async {
      final cardKey = GlobalKey();
      Widget buildHarness(Brightness brightness) {
        final tokens = EchoStyleRegistry.resolve(brightness: brightness);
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

      await tester.pumpWidget(buildHarness(Brightness.light));
      final lightSize = tester.getSize(find.byKey(cardKey));

      await tester.pumpWidget(buildHarness(Brightness.dark));
      await tester.pumpAndSettle();
      final darkSize = tester.getSize(find.byKey(cardKey));

      expect(darkSize, lightSize);
    });
  });
}
