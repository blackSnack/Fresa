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
        expect(
          _contrastRatio(tokens.textSecondary, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) textSecondary vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.danger, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) danger vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.success, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} (${tokens.displayName}) success vs bgSurface',
        );
      }
    });

    test('calibrates Cobalt/Kyoto/Braun palettes, radii & border widths to V6 HTML (#32)',
        () {
      // Cobalt Paper
      expect(EchoStyleRegistry.cobaltLight.bgCanvas, const Color(0xFFF6F7F9));
      expect(EchoStyleRegistry.cobaltLight.bgSurface, const Color(0xFFFFFFFF));
      expect(EchoStyleRegistry.cobaltLight.bgElevated, const Color(0xFFF0F2F5));
      expect(EchoStyleRegistry.cobaltLight.accentPrimary, const Color(0xFF2563EB));
      expect(EchoStyleRegistry.cobaltLight.cardRadius, 12.0);
      expect(EchoStyleRegistry.cobaltLight.borderWidth, 1.0);
      expect(EchoStyleRegistry.cobaltLight.buttonRadius, 9.0);
      expect(EchoStyleRegistry.cobaltDark.bgCanvas, const Color(0xFF0D0F12));
      expect(EchoStyleRegistry.cobaltDark.bgSurface, const Color(0xFF16191F));
      expect(EchoStyleRegistry.cobaltDark.bgElevated, const Color(0xFF1E222B));
      expect(EchoStyleRegistry.cobaltDark.accentPrimary, const Color(0xFF3B82F6));
      expect(EchoStyleRegistry.cobaltDark.accentAcoustic, const Color(0xFF2DD4BF));

      // Kyoto Washi Zen
      expect(EchoStyleRegistry.kyotoLight.bgCanvas, const Color(0xFFF4F1EA));
      expect(EchoStyleRegistry.kyotoLight.bgSurface, const Color(0xFFFAF8F3));
      expect(EchoStyleRegistry.kyotoLight.bgElevated, const Color(0xFFEFECE3));
      expect(EchoStyleRegistry.kyotoLight.accentPrimary, const Color(0xFF4A6B53));
      expect(EchoStyleRegistry.kyotoLight.borderSubtle, const Color(0xFFE2DDD2));
      expect(EchoStyleRegistry.kyotoLight.cardRadius, 14.0);
      expect(EchoStyleRegistry.kyotoLight.borderWidth, 1.0);
      expect(EchoStyleRegistry.kyotoLight.subtitleFontFamily, 'Georgia');
      expect(EchoStyleRegistry.kyotoDark.bgCanvas, const Color(0xFF161815));
      expect(EchoStyleRegistry.kyotoDark.bgSurface, const Color(0xFF1F221E));
      expect(EchoStyleRegistry.kyotoDark.bgElevated, const Color(0xFF282C26));
      expect(EchoStyleRegistry.kyotoDark.accentPrimary, const Color(0xFF7CA386));
      expect(EchoStyleRegistry.kyotoDark.accentAcoustic, const Color(0xFFD97A5E));

      // Braun Acoustic
      expect(EchoStyleRegistry.braunLight.bgCanvas, const Color(0xFFE8EAEC));
      expect(EchoStyleRegistry.braunLight.bgSurface, const Color(0xFFF6F7F8));
      expect(EchoStyleRegistry.braunLight.bgElevated, const Color(0xFFDFE2E6));
      expect(EchoStyleRegistry.braunLight.accentPrimary, const Color(0xFF141414));
      expect(EchoStyleRegistry.braunLight.borderSubtle, const Color(0xFFC8CDD3));
      expect(EchoStyleRegistry.braunLight.cardRadius, 6.0);
      expect(EchoStyleRegistry.braunLight.pillRadius, 6.0);
      expect(EchoStyleRegistry.braunLight.borderWidth, 1.0);
      expect(EchoStyleRegistry.braunLight.buttonRadius, 4.5);
      expect(EchoStyleRegistry.braunDark.bgCanvas, const Color(0xFF121315));
      expect(EchoStyleRegistry.braunDark.bgSurface, const Color(0xFF1B1D20));
      expect(EchoStyleRegistry.braunDark.bgElevated, const Color(0xFF24272B));
      expect(EchoStyleRegistry.braunDark.accentPrimary, const Color(0xFFE5E7EB));
      expect(EchoStyleRegistry.braunDark.onAccentPrimary, const Color(0xFF111111));
      expect(EchoStyleRegistry.braunDark.accentAcoustic, const Color(0xFFFF4D30));
      expect(EchoStyleRegistry.braunDark.cardRadius, 6.0);
      expect(EchoStyleRegistry.braunDark.pillRadius, 6.0);
      expect(EchoStyleRegistry.braunDark.borderWidth, 1.0);
    });

    test('buildEchoTheme configures compact V6 chrome themes from tokens (#32)', () {
      for (final tokens in EchoStyleRegistry.allVariants) {
        final brightness = tokens == EchoStyleRegistry.cobaltLight ||
                tokens == EchoStyleRegistry.kyotoLight ||
                tokens == EchoStyleRegistry.braunLight
            ? Brightness.light
            : Brightness.dark;
        final theme = buildEchoTheme(tokens, brightness);

        expect(theme.scaffoldBackgroundColor, tokens.bgCanvas);
        expect(theme.cardTheme.elevation, 0);
        expect(theme.cardTheme.color, tokens.bgSurface);

        final filledShape = theme.filledButtonTheme.style?.shape?.resolve({})
            as RoundedRectangleBorder?;
        expect(
          filledShape?.borderRadius,
          BorderRadius.circular(tokens.buttonRadius),
        );
        expect(theme.filledButtonTheme.style?.elevation?.resolve({}), 0);

        final outlinedShape = theme.outlinedButtonTheme.style?.shape?.resolve({})
            as RoundedRectangleBorder?;
        expect(
          outlinedShape?.borderRadius,
          BorderRadius.circular(tokens.buttonRadius),
        );
        expect(
          theme.outlinedButtonTheme.style?.side?.resolve({}),
          BorderSide(color: tokens.borderSubtle, width: tokens.borderWidth),
        );

        final textShape = theme.textButtonTheme.style?.shape?.resolve({})
            as RoundedRectangleBorder?;
        expect(
          textShape?.borderRadius,
          BorderRadius.circular(tokens.buttonRadius),
        );

        expect(theme.chipTheme.elevation, 0);
        expect(theme.chipTheme.showCheckmark, isFalse);
        expect(
          (theme.chipTheme.shape as RoundedRectangleBorder?)?.borderRadius,
          BorderRadius.circular(tokens.pillRadius),
        );
        final chipLabelColor = theme.chipTheme.labelStyle?.color;
        expect(chipLabelColor, isA<WidgetStateColor>());
        expect(
          (chipLabelColor as WidgetStateColor).resolve(<WidgetState>{}),
          tokens.textPrimary,
        );
        expect(
          chipLabelColor.resolve(<WidgetState>{WidgetState.selected}),
          tokens.onAccentPrimary,
        );
        expect(theme.chipTheme.secondaryLabelStyle?.color, tokens.onAccentPrimary);

        expect(theme.inputDecorationTheme.filled, isTrue);
        expect(theme.inputDecorationTheme.fillColor, tokens.bgCanvas);
        expect(
          (theme.inputDecorationTheme.border as OutlineInputBorder?)?.borderRadius,
          BorderRadius.circular(8),
        );

        expect(theme.dialogTheme.backgroundColor, tokens.bgSurface);
        expect(theme.dialogTheme.elevation, 0);
        expect(theme.dividerTheme.color, tokens.borderSubtle);
        expect(theme.dividerTheme.thickness, tokens.borderWidth);
        expect(theme.snackBarTheme.elevation, 0);
        expect(theme.popupMenuTheme.color, tokens.bgSurface);
        expect(theme.popupMenuTheme.elevation, 0);
        expect(theme.switchTheme.thumbColor, isNotNull);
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
      final filledKey = GlobalKey();
      final outlinedKey = GlobalKey();
      final chipKey = GlobalKey();
      final fieldKey = GlobalKey();
      Widget buildHarness(String styleId, Brightness brightness) {
        final tokens = EchoStyleRegistry.resolve(
          styleId: styleId,
          brightness: brightness,
        );
        return MaterialApp(
          theme: buildEchoTheme(tokens, brightness),
          home: Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Card(
                    key: cardKey,
                    child: const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Echo Speak Token Card'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    key: filledKey,
                    onPressed: () {},
                    child: const Text('Primary'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    key: outlinedKey,
                    onPressed: () {},
                    child: const Text('Secondary'),
                  ),
                  const SizedBox(height: 8),
                  ChoiceChip(
                    key: chipKey,
                    label: const Text('Filter'),
                    selected: true,
                    onSelected: (_) {},
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: 220,
                    child: TextField(
                      key: fieldKey,
                      decoration: const InputDecoration(hintText: 'Search'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildHarness(EchoStyleRegistry.defaultStyleId, Brightness.light),
      );
      final baseCard = tester.getSize(find.byKey(cardKey));
      final baseFilled = tester.getSize(find.byKey(filledKey));
      final baseOutlined = tester.getSize(find.byKey(outlinedKey));
      final baseChip = tester.getSize(find.byKey(chipKey));
      final baseField = tester.getSize(find.byKey(fieldKey));

      for (final preset in EchoStyleRegistry.presets) {
        for (final brightness in Brightness.values) {
          await tester.pumpWidget(buildHarness(preset.id, brightness));
          await tester.pumpAndSettle();
          expect(tester.getSize(find.byKey(cardKey)), baseCard);
          expect(tester.getSize(find.byKey(filledKey)), baseFilled);
          expect(tester.getSize(find.byKey(outlinedKey)), baseOutlined);
          expect(tester.getSize(find.byKey(chipKey)), baseChip);
          expect(tester.getSize(find.byKey(fieldKey)), baseField);
        }
      }
    });
  });
}
