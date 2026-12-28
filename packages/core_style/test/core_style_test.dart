import 'dart:math' as math;

import 'package:core_foundation/core_foundation.dart';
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

void _expectShadow(
  BoxShadow shadow, {
  required Color color,
  required double blurRadius,
  required Offset offset,
}) {
  expect(shadow.color, color);
  expect(shadow.blurRadius, blurRadius);
  expect(shadow.offset, offset);
}

void main() {
  group('EchoStyleTokens & V6 registry', () {
    test('preserves readable text/success and usable V6 UI contrast', () {
      expect(EchoStyleRegistry.presets, hasLength(3));
      expect(EchoStyleRegistry.allVariants, hasLength(6));

      for (final tokens in EchoStyleRegistry.allVariants) {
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
          _contrastRatio(tokens.textSecondary, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} textSecondary vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.textSecondary, tokens.bgElevated),
          greaterThanOrEqualTo(4.0),
          reason: '${tokens.styleId} textSecondary vs bgElevated',
        );
        expect(
          _contrastRatio(tokens.success, tokens.bgSurface),
          greaterThanOrEqualTo(4.5),
          reason: '${tokens.styleId} success vs bgSurface',
        );

        // Exact V6 colors are retained; these are the large-control/UI pairs.
        expect(
          _contrastRatio(tokens.accentPrimary, tokens.bgSurface),
          greaterThanOrEqualTo(3.0),
          reason: '${tokens.styleId} accentPrimary vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.accentAcoustic, tokens.bgSurface),
          greaterThanOrEqualTo(3.0),
          reason: '${tokens.styleId} accentAcoustic vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.danger, tokens.bgSurface),
          greaterThanOrEqualTo(3.0),
          reason: '${tokens.styleId} danger vs bgSurface',
        );
        expect(
          _contrastRatio(tokens.onAccentPrimary, tokens.accentPrimary),
          greaterThanOrEqualTo(3.0),
          reason: '${tokens.styleId} onAccentPrimary vs accentPrimary',
        );
        // V6 deliberately uses white media/control foregrounds for the
        // acoustic accents; retain the exact pair while checking it remains
        // a visible control foreground.
        expect(
          _contrastRatio(tokens.onAccentAcoustic, tokens.accentAcoustic),
          greaterThanOrEqualTo(1.5),
          reason: '${tokens.styleId} onAccentAcoustic vs accentAcoustic',
        );
      }
    });

    test('matches all exact V6 palette, geometry and shadow tables', () {
      const cobaltLight = EchoStyleRegistry.cobaltLight;
      expect(cobaltLight.bgCanvas, const Color(0xFFF8F7F4));
      expect(cobaltLight.bgSurface, const Color(0xFFFFFFFF));
      expect(cobaltLight.bgElevated, const Color(0xFFF1EFEA));
      expect(cobaltLight.borderSubtle, const Color(0xFFE5E2DA));
      expect(cobaltLight.textPrimary, const Color(0xFF111827));
      expect(cobaltLight.textSecondary, const Color(0xFF6B7280));
      expect(cobaltLight.textTertiary, const Color(0xFF9CA3AF));
      expect(cobaltLight.accentPrimary, const Color(0xFF2B4EFF));
      expect(cobaltLight.accentPrimarySoft, const Color(0x172B4EFF));
      expect(cobaltLight.accentAcoustic, const Color(0xFF0EA58A));
      expect(cobaltLight.accentAcousticSoft, const Color(0x1F0EA58A));
      expect(cobaltLight.danger, const Color(0xFFE11D48));
      expect(cobaltLight.dangerSoft, const Color(0x1AE11D48));
      expect(cobaltLight.success, const Color(0xFF047857));
      expect(cobaltLight.cardRadius, 16.0);
      expect(cobaltLight.controlRadius, 12.0);
      expect(cobaltLight.sheetRadius, 24.0);
      expect(cobaltLight.pillRadius, 999.0);
      expect(cobaltLight.subtitleFontFamily, 'Inter');
      expect(cobaltLight.cardShadows, hasLength(1));
      _expectShadow(
        cobaltLight.cardShadows.single,
        color: const Color(0x08111827),
        blurRadius: 2,
        offset: const Offset(0, 1),
      );

      const cobaltDark = EchoStyleRegistry.cobaltDark;
      expect(cobaltDark.bgCanvas, const Color(0xFF0B0E14));
      expect(cobaltDark.bgSurface, const Color(0xFF141923));
      expect(cobaltDark.bgElevated, const Color(0xFF1C2331));
      expect(cobaltDark.borderSubtle, const Color(0xFF232B3B));
      expect(cobaltDark.textPrimary, const Color(0xFFF3F4F6));
      expect(cobaltDark.textSecondary, const Color(0xFF94A3B8));
      expect(cobaltDark.textTertiary, const Color(0xFF64748B));
      expect(cobaltDark.accentPrimary, const Color(0xFF5B7CFF));
      expect(cobaltDark.accentPrimarySoft, const Color(0x295B7CFF));
      expect(cobaltDark.accentAcoustic, const Color(0xFF2DD4BF));
      expect(cobaltDark.accentAcousticSoft, const Color(0x242DD4BF));
      expect(cobaltDark.danger, const Color(0xFFF43F5E));
      expect(cobaltDark.dangerSoft, const Color(0x29F43F5E));
      expect(cobaltDark.cardRadius, 16.0);
      expect(cobaltDark.pillRadius, 999.0);
      expect(cobaltDark.cardShadows, hasLength(1));
      _expectShadow(
        cobaltDark.cardShadows.single,
        color: const Color(0x4D000000),
        blurRadius: 3,
        offset: const Offset(0, 1),
      );

      const kyotoLight = EchoStyleRegistry.kyotoLight;
      expect(kyotoLight.bgCanvas, const Color(0xFFF4F1EA));
      expect(kyotoLight.bgSurface, const Color(0xFFFAF8F3));
      expect(kyotoLight.bgElevated, const Color(0xFFECE7DC));
      expect(kyotoLight.borderSubtle, const Color(0xFFDFD9CC));
      expect(kyotoLight.textPrimary, const Color(0xFF1F2421));
      expect(kyotoLight.textSecondary, const Color(0xFF636964));
      expect(kyotoLight.textTertiary, const Color(0xFF959B96));
      expect(kyotoLight.accentPrimary, const Color(0xFF4A6B53));
      expect(kyotoLight.accentAcoustic, const Color(0xFF4A6B53));
      expect(kyotoLight.accentAcousticSoft, const Color(0x294A6B53));
      expect(kyotoLight.danger, const Color(0xFFB85D43));
      expect(kyotoLight.dangerSoft, const Color(0x1FB85D43));
      expect(kyotoLight.cardRadius, 14.0);
      expect(kyotoLight.pillRadius, 999.0);
      expect(kyotoLight.subtitleFontFamily, 'Inter');
      expect(kyotoLight.cardShadows, hasLength(1));
      _expectShadow(
        kyotoLight.cardShadows.single,
        color: const Color(0x0A1F2421),
        blurRadius: 6,
        offset: const Offset(0, 2),
      );

      const kyotoDark = EchoStyleRegistry.kyotoDark;
      expect(kyotoDark.bgCanvas, const Color(0xFF121513));
      expect(kyotoDark.bgSurface, const Color(0xFF1A1E1B));
      expect(kyotoDark.bgElevated, const Color(0xFF222824));
      expect(kyotoDark.borderSubtle, const Color(0xFF2B322D));
      expect(kyotoDark.textPrimary, const Color(0xFFEDEAE2));
      expect(kyotoDark.textSecondary, const Color(0xFF9BA39D));
      expect(kyotoDark.textTertiary, const Color(0xFF6B736D));
      expect(kyotoDark.accentPrimary, const Color(0xFF6E9A7A));
      expect(kyotoDark.accentAcoustic, const Color(0xFF7FB08C));
      expect(kyotoDark.danger, const Color(0xFFD97B62));
      expect(kyotoDark.dangerSoft, const Color(0x2ED97B62));
      expect(kyotoDark.cardRadius, 14.0);
      expect(kyotoDark.pillRadius, 999.0);
      expect(kyotoDark.cardShadows, hasLength(1));
      _expectShadow(
        kyotoDark.cardShadows.single,
        color: const Color(0x59000000),
        blurRadius: 6,
        offset: const Offset(0, 2),
      );

      const braunLight = EchoStyleRegistry.braunLight;
      expect(braunLight.bgCanvas, const Color(0xFFE8EAEC));
      expect(braunLight.bgSurface, const Color(0xFFF6F7F8));
      expect(braunLight.bgElevated, const Color(0xFFDFE2E6));
      expect(braunLight.borderSubtle, const Color(0xFFC9CED4));
      expect(braunLight.textPrimary, const Color(0xFF141414));
      expect(braunLight.textSecondary, const Color(0xFF5A6068));
      expect(braunLight.textTertiary, const Color(0xFF8A9199));
      expect(braunLight.accentPrimary, const Color(0xFF141414));
      expect(braunLight.accentAcoustic, const Color(0xFFFF3B1D));
      expect(braunLight.danger, const Color(0xFFFF3B1D));
      expect(braunLight.dangerSoft, const Color(0x1FFF3B1D));
      expect(braunLight.cardRadius, 6.0);
      expect(braunLight.pillRadius, 999.0);
      expect(braunLight.cardShadows, isEmpty);

      const braunDark = EchoStyleRegistry.braunDark;
      expect(braunDark.bgCanvas, const Color(0xFF111315));
      expect(braunDark.bgSurface, const Color(0xFF191C1F));
      expect(braunDark.bgElevated, const Color(0xFF22262A));
      expect(braunDark.borderSubtle, const Color(0xFF2D3238));
      expect(braunDark.textPrimary, const Color(0xFFF1F3F5));
      expect(braunDark.textSecondary, const Color(0xFF9AA1A9));
      expect(braunDark.textTertiary, const Color(0xFF687078));
      expect(braunDark.accentPrimary, const Color(0xFFF1F3F5));
      expect(braunDark.onAccentPrimary, const Color(0xFF111315));
      expect(braunDark.accentAcoustic, const Color(0xFFFF4F33));
      expect(braunDark.danger, const Color(0xFFFF4F33));
      expect(braunDark.dangerSoft, const Color(0x29FF4F33));
      expect(braunDark.cardRadius, 6.0);
      expect(braunDark.pillRadius, 999.0);
      expect(braunDark.cardShadows, isEmpty);

      for (final tokens in EchoStyleRegistry.allVariants) {
        expect(tokens.overlayScrim, const Color(0x73000000));
        expect(tokens.mediaOverlayForeground, const Color(0xFFFFFFFF));
        expect(tokens.mediaOverlayTrack, const Color(0x40FFFFFF));
        expect(tokens.borderWidth, 1.0);
        expect(tokens.controlRadius, 12.0);
        expect(tokens.sheetRadius, 24.0);
      }
    });

    test('exposes V6 metadata and resolves short IDs plus aliases', () {
      expect(EchoStyleRegistry.presets[0].tag, '默认');
      expect(EchoStyleRegistry.presets[0].subtitle, '瑞士编辑风 · 理性专注');
      expect(EchoStyleRegistry.presets[0].swatches, hasLength(3));
      expect(EchoStyleRegistry.presets[1].tag, '护眼');
      expect(EchoStyleRegistry.presets[1].subtitle, '和纸衬线 · 抹茶笔刷');
      expect(EchoStyleRegistry.presets[2].tag, '工业');
      expect(EchoStyleRegistry.presets[2].subtitle, '精密仪器 · 方括号词标');

      expect(
        EchoStyleRegistry.resolve(
          styleId: 'editorial-cobalt',
          brightness: Brightness.dark,
        ),
        EchoStyleRegistry.cobaltDark,
      );
      expect(
        EchoStyleRegistry.resolve(
          styleId: 'washi-zen',
          brightness: Brightness.light,
        ),
        EchoStyleRegistry.kyotoLight,
      );
      expect(
        EchoStyleRegistry.resolve(
          styleId: 'braun-lab',
          brightness: Brightness.dark,
        ),
        EchoStyleRegistry.braunDark,
      );
      expect(EchoStyleRegistry.isPresetSelected('editorial-cobalt', 'cobalt'), isTrue);
      expect(EchoStyleRegistry.isPresetSelected('kyoto', 'washi-zen'), isTrue);
      expect(EchoStyleRegistry.isPresetSelected('braun-lab', 'braun'), isTrue);
    });

    test('lerps all token dimensions including card shadows', () {
      final mid = EchoStyleRegistry.cobaltLight.lerp(
        EchoStyleRegistry.cobaltDark,
        0.5,
      );
      expect(mid.cardRadius, 16.0);
      expect(mid.controlRadius, 12.0);
      expect(mid.cardShadows, hasLength(1));
      expect(mid.cardShadows.single.blurRadius, 2.5);
      expect(mid.cardShadows.single.offset, const Offset(0, 1));
      expect(mid.textTertiary, isNot(EchoStyleRegistry.cobaltLight.textTertiary));
    });

    test('buildEchoTheme uses V6 control geometry and keeps Card elevation zero', () {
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
          BorderRadius.circular(tokens.controlRadius),
        );
        expect(theme.filledButtonTheme.style?.elevation?.resolve({}), 0);

        expect(
          (theme.inputDecorationTheme.border as OutlineInputBorder?)?.borderRadius,
          BorderRadius.circular(tokens.controlRadius),
        );
        expect(theme.dialogTheme.elevation, 0);
        expect(theme.dividerTheme.color, tokens.borderSubtle);
        expect(theme.popupMenuTheme.elevation, 0);
      }
    });

    test('preserves light/dark geometry and vocabulary variant parity', () {
      const pairs = <(EchoStyleTokens, EchoStyleTokens)>[
        (EchoStyleRegistry.cobaltLight, EchoStyleRegistry.cobaltDark),
        (EchoStyleRegistry.kyotoLight, EchoStyleRegistry.kyotoDark),
        (EchoStyleRegistry.braunLight, EchoStyleRegistry.braunDark),
      ];

      for (final (light, dark) in pairs) {
        expect(light.styleId, dark.styleId);
        expect(light.borderWidth, dark.borderWidth);
        expect(light.cardRadius, dark.cardRadius);
        expect(light.controlRadius, dark.controlRadius);
        expect(light.sheetRadius, dark.sheetRadius);
        expect(light.pillRadius, dark.pillRadius);
        expect(light.uiFontFamily, dark.uiFontFamily);
        expect(light.subtitleFontFamily, dark.subtitleFontFamily);
        expect(light.monoFontFamily, dark.monoFontFamily);
        expect(light.vocabHighlightStyle, dark.vocabHighlightStyle);
      }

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
    });

    test('exposes V6 import, CEFR and cover palettes', () {
      final lightVideo = EchoV6Palettes.importTile(
        EchoImportTileKind.video,
        Brightness.light,
      );
      expect(lightVideo.icon, EchoV6IconKind.film);
      expect(lightVideo.emblem, const Color(0xFF2B4EFF));
      expect(
        lightVideo.bg.colors,
        const <Color>[Color(0xFFEEF4FF), Color(0xFFF8FAFF)],
      );

      final darkSeries = EchoV6Palettes.importTile(
        EchoImportTileKind.series,
        Brightness.dark,
      );
      expect(darkSeries.icon, EchoV6IconKind.folderStack);
      expect(darkSeries.emblem, const Color(0xFF6D28D9));
      expect(
        darkSeries.bg.colors,
        const <Color>[Color(0x267C3AED), Color(0xEB141923)],
      );

      final b1 = EchoV6Palettes.cefrLevel('b1');
      expect(b1.solid, const Color(0xFF549E3F));
      expect(b1.softBg, const Color(0x24549E3F));

      expect(
        EchoV6Palettes.coverGradient(0).colors,
        const <Color>[Color(0xFF1E293B), Color(0xFF312E81), Color(0xFF0F172A)],
      );
      expect(
        EchoV6Palettes.coverGradient(4).colors,
        EchoV6Palettes.coverGradient(0).colors,
      );
      expect(
        EchoV6Palettes.flashcardSourceGradient.colors,
        const <Color>[Color(0xFF1E293B), Color(0xFF2B4EFF)],
      );
    });

    testWidgets('renders every V6 icon kind with themed fallback color',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildEchoTheme(
            EchoStyleRegistry.cobaltLight,
            Brightness.light,
          ),
          home: Wrap(
            children: <Widget>[
              for (final kind in EchoV6IconKind.values)
                EchoV6Icon(kind, key: ValueKey<EchoV6IconKind>(kind)),
            ],
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(EchoV6Icon), findsNWidgets(EchoV6IconKind.values.length));
      for (final kind in EchoV6IconKind.values) {
        expect(find.byKey(ValueKey<EchoV6IconKind>(kind)), findsOneWidget);
      }
    });

    testWidgets('keeps Light/Dark control sizes invariant for every preset',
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

      for (final preset in EchoStyleRegistry.presets) {
        await tester.pumpWidget(buildHarness(preset.id, Brightness.light));
        await tester.pumpAndSettle();
        final lightSizes = <GlobalKey, Size>{
          cardKey: tester.getSize(find.byKey(cardKey)),
          filledKey: tester.getSize(find.byKey(filledKey)),
          outlinedKey: tester.getSize(find.byKey(outlinedKey)),
          chipKey: tester.getSize(find.byKey(chipKey)),
          fieldKey: tester.getSize(find.byKey(fieldKey)),
        };

        await tester.pumpWidget(buildHarness(preset.id, Brightness.dark));
        await tester.pumpAndSettle();
        for (final entry in lightSizes.entries) {
          expect(tester.getSize(find.byKey(entry.key)), entry.value);
        }
      }
    });

    testWidgets(
        'renders EchoSegmentedControl and EchoSelectField with V6 dialog selection',
        (tester) async {
      var segValue = 'zh';
      String? selectValue = 'opt_1';

      await tester.pumpWidget(
        EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: buildEchoTheme(
              EchoStyleRegistry.cobaltLight,
              Brightness.light,
            ),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: <Widget>[
                      EchoSegmentedControl<String>(
                        label: '语言',
                        value: segValue,
                        options: const <EchoSegmentOption<String>>[
                          EchoSegmentOption(
                            key: ValueKey<String>('seg_en'),
                            value: 'en',
                            label: '英语',
                          ),
                          EchoSegmentOption(
                            key: ValueKey<String>('seg_zh'),
                            value: 'zh',
                            label: '中文',
                          ),
                        ],
                        onChanged: (v) => setState(() => segValue = v),
                      ),
                      const SizedBox(height: 16),
                      EchoSelectField<String?>(
                        fieldKey: const ValueKey<String>('v6_select_trigger'),
                        label: '设备',
                        value: selectValue,
                        options: const <EchoSelectOption<String?>>[
                          EchoSelectOption(value: null, label: '跟随系统'),
                          EchoSelectOption(value: 'opt_1', label: '内置扬声器'),
                          EchoSelectOption(value: 'opt_2', label: 'AirPods'),
                        ],
                        onChanged: (v) => setState(() => selectValue = v),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('seg_en')));
      await tester.pumpAndSettle();
      expect(segValue, 'en');

      await tester.tap(find.byKey(const ValueKey<String>('v6_select_trigger')));
      await tester.pumpAndSettle();
      expect(find.text('AirPods'), findsOneWidget);
      await tester.tap(find.text('AirPods'));
      await tester.pumpAndSettle();
      expect(selectValue, 'opt_2');

      // Allows choosing a nullable option (`null`) cleanly.
      await tester.tap(find.byKey(const ValueKey<String>('v6_select_trigger')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('跟随系统'));
      await tester.pumpAndSettle();
      expect(selectValue, isNull);

      final theme = buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light);
      expect(theme.bottomSheetTheme.clipBehavior, Clip.antiAlias);
      final sheetShape = theme.bottomSheetTheme.shape as RoundedRectangleBorder;
      final sheetRadius = sheetShape.borderRadius as BorderRadius;
      expect(sheetRadius.topLeft.x, EchoStyleRegistry.cobaltLight.sheetRadius);
      expect(sheetRadius.topRight.x, EchoStyleRegistry.cobaltLight.sheetRadius);
    });

    testWidgets(
        'showEchoToast mounts in root overlay above modal bottom sheet and dismisses cleanly',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (outerCtx) => Center(
                child: ElevatedButton(
                  key: const ValueKey<String>('open_sheet_btn'),
                  onPressed: () {
                    showModalBottomSheet<void>(
                      context: outerCtx,
                      builder: (sheetCtx) => SizedBox(
                        height: 200,
                        child: Center(
                          child: ElevatedButton(
                            key: const ValueKey<String>('trigger_toast_btn'),
                            onPressed: () => showEchoToast(
                              sheetCtx,
                              '测试浮层提示',
                              isError: true,
                            ),
                            child: const Text('触发提示'),
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('打开弹窗'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('open_sheet_btn')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('trigger_toast_btn')));
      await tester.pump();

      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsOneWidget);
      expect(find.text('测试浮层提示'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('echo_overlay_toast_close')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsNothing);

      // Re-trigger and ensure auto-dismiss timer leaves zero pending timers on dispose.
      await tester.tap(find.byKey(const ValueKey<String>('trigger_toast_btn')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsNothing);
    });

    testWidgets(
        'showEchoToast supports warning tone precedence and identity-guarded dismiss handle',
        (tester) async {
      VoidCallback? firstDismiss;
      VoidCallback? secondDismiss;

      await tester.pumpWidget(
        MaterialApp(
          theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Column(
                children: <Widget>[
                  ElevatedButton(
                    key: const ValueKey<String>('show_warning_btn'),
                    onPressed: () {
                      firstDismiss = showEchoToast(
                        ctx,
                        '部分成功提示',
                        isError: false,
                        tone: EchoToastTone.warning,
                      );
                    },
                    child: const Text('警告'),
                  ),
                  ElevatedButton(
                    key: const ValueKey<String>('show_success_btn'),
                    onPressed: () {
                      secondDismiss = showEchoToast(
                        ctx,
                        '新的成功提示',
                        tone: EchoToastTone.success,
                      );
                    },
                    child: const Text('成功'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('show_warning_btn')));
      await tester.pump();
      expect(find.text('部分成功提示'), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
      expect(find.byIcon(Icons.check_circle_outline_rounded), findsNothing);

      // Warning stays visible at 4s and auto-dismisses at 5s.
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('部分成功提示'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsNothing);

      // Stale dismiss handle must never remove a newer toast.
      await tester.tap(find.byKey(const ValueKey<String>('show_warning_btn')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('show_success_btn')));
      await tester.pump();
      expect(find.text('新的成功提示'), findsOneWidget);

      firstDismiss?.call();
      await tester.pump();
      expect(find.text('新的成功提示'), findsOneWidget);

      secondDismiss?.call();
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsNothing);
    });

    testWidgets(
        'showEchoModal uses DeviceClass rather than window width for sheet vs dialog',
        (tester) async {
      Widget buildModalHarness(DeviceClass deviceClass) {
        return EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  key: const ValueKey<String>('open_echo_modal'),
                  onPressed: () => showEchoModal<void>(
                    context: context,
                    builder: (_) => const SizedBox(
                      height: 120,
                      child: Center(child: Text('统一弹窗内容')),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );
      }

      // Phone identity even on wide 1280x800 viewport -> bottom sheet.
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildModalHarness(
          const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open_echo_modal')));
      await tester.pumpAndSettle();
      expect(find.text('统一弹窗内容'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      final phoneBottom = tester.getBottomRight(find.text('统一弹窗内容')).dy;
      expect(phoneBottom, greaterThan(600));
      Navigator.of(tester.element(find.text('统一弹窗内容'))).pop();
      await tester.pumpAndSettle();

      // Desktop identity even on narrow 390x844 viewport -> centered dialog.
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpWidget(
        buildModalHarness(
          const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('open_echo_modal')));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('统一弹窗内容'), findsOneWidget);
      Navigator.of(tester.element(find.text('统一弹窗内容'))).pop();
      await tester.pumpAndSettle();

      // Tablet identity on Slide Over width (375x1024) -> centered dialog.
      tester.view.physicalSize = const Size(375, 1024);
      await tester.pumpWidget(
        buildModalHarness(
          const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.tablet,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('open_echo_modal')));
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      expect(find.text('统一弹窗内容'), findsOneWidget);
      Navigator.of(tester.element(find.text('统一弹窗内容'))).pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'showEchoModal forwards custom backgroundColor for both phone sheet and desktop dialog',
        (tester) async {
      const customBg = Color(0xFF123456);
      Widget buildHarness(DeviceClass deviceClass) {
        return EchoDeviceClassScope(
          deviceClass: deviceClass,
          child: MaterialApp(
            theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  key: const ValueKey<String>('open_bg_modal'),
                  onPressed: () => showEchoModal<void>(
                    context: context,
                    backgroundColor: customBg,
                    builder: (_) => const SizedBox(
                      height: 80,
                      child: Center(child: Text('背景测试')),
                    ),
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );
      }

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildHarness(
          const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open_bg_modal')));
      await tester.pumpAndSettle();
      final sheetContainer = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) => c.decoration is BoxDecoration)
          .firstWhere(
            (c) => (c.decoration! as BoxDecoration).color == customBg,
          );
      expect((sheetContainer.decoration! as BoxDecoration).color, customBg);
      Navigator.of(tester.element(find.text('背景测试'))).pop();
      await tester.pumpAndSettle();

      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpWidget(
        buildHarness(
          const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('open_bg_modal')));
      await tester.pumpAndSettle();
      final dialog = tester.widget<Dialog>(find.byType(Dialog));
      expect(dialog.backgroundColor, customBg);
    });

    testWidgets(
        '#134 showEchoModal phone sheet renders drag handle, respects maxWidth, and stays compact above keyboard',
        (tester) async {
      Widget buildPhoneHarness({
        required Size size,
        required ScreenOrientation orientation,
        EdgeInsets viewInsets = EdgeInsets.zero,
        EdgeInsets padding = EdgeInsets.zero,
        double maxWidth = 420,
        bool barrierDismissible = true,
        bool showDragHandle = true,
        required Widget child,
      }) {
        return MediaQuery(
          data: MediaQueryData(
            size: size,
            viewInsets: viewInsets,
            padding: padding,
            viewPadding: padding,
          ),
          child: EchoDeviceClassScope(
            deviceClass: DeviceClass(
              os: HostOperatingSystem.ios,
              formFactor: DeviceFormFactor.phone,
              orientation: orientation,
            ),
            child: MaterialApp(
              theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light),
              home: Scaffold(
                body: Builder(
                  builder: (context) => ElevatedButton(
                    key: const ValueKey<String>('open_134_modal'),
                    onPressed: () => showEchoModal<void>(
                      context: context,
                      maxWidth: maxWidth,
                      barrierDismissible: barrierDismissible,
                      showDragHandle: showDragHandle,
                      builder: (_) => child,
                    ),
                    child: const Text('打开'),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      // 1) Portrait iPhone (390x844) with keyboard (300) + safeBottom (34):
      // compact height, drag handle visible, no extra safeBottom gap above keyboard.
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildPhoneHarness(
          size: const Size(390, 844),
          orientation: ScreenOrientation.portrait,
          viewInsets: const EdgeInsets.only(bottom: 300),
          padding: const EdgeInsets.only(top: 59, bottom: 34),
          child: const SizedBox(
            key: ValueKey<String>('sheet_body_134'),
            height: 140,
            child: Center(child: Text('保存切片表单')),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open_134_modal')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('echo_modal_drag_handle')), findsOneWidget);
      final sheetRect = tester.getRect(find.byKey(const ValueKey<String>('echo_modal_sheet_surface')));
      final bodyRect = tester.getRect(find.byKey(const ValueKey<String>('sheet_body_134')));
      expect(sheetRect.width, closeTo(390.0, 0.5));
      // Bottom sits snugly on top of keyboard (844 - 300 = 544) without extra 34px safeBottom gap.
      expect(sheetRect.bottom, closeTo(544.0, 1.0));
      expect(bodyRect.bottom, closeTo(544.0, 1.0));
      // Compact height: body (140) + drag handle (~16) + 1px border <= 170.
      expect(sheetRect.height, lessThanOrEqualTo(170.0));
      Navigator.of(tester.element(find.text('保存切片表单'))).pop();
      await tester.pumpAndSettle();

      // 2) Tall content with keyboard open must stay below top safe area (status bar).
      await tester.pumpWidget(
        buildPhoneHarness(
          size: const Size(390, 844),
          orientation: ScreenOrientation.portrait,
          viewInsets: const EdgeInsets.only(bottom: 300),
          padding: const EdgeInsets.only(top: 59, bottom: 34),
          child: const SizedBox(
            height: 700,
            child: Center(child: Text('超高内容')),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open_134_modal')));
      await tester.pumpAndSettle();
      final tallSheetRect =
          tester.getRect(find.byKey(const ValueKey<String>('echo_modal_sheet_surface')));
      expect(
        tallSheetRect.top,
        greaterThanOrEqualTo(59.0 - 0.5),
        reason: 'tallSheetRect=$tallSheetRect',
      );
      expect(tallSheetRect.bottom, closeTo(544.0, 1.0));
      Navigator.of(tester.element(find.text('超高内容'))).pop();
      await tester.pumpAndSettle();

      // 2b) Closed keyboard (viewInsets=0, safeBottom=34) preserves safeBottom padding.
      await tester.pumpWidget(
        buildPhoneHarness(
          size: const Size(390, 844),
          orientation: ScreenOrientation.portrait,
          padding: const EdgeInsets.only(top: 59, bottom: 34),
          child: const SizedBox(
            key: ValueKey<String>('sheet_body_no_kb'),
            height: 140,
            child: Center(child: Text('无键盘表单')),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey<String>('open_134_modal')));
      await tester.pumpAndSettle();
      final noKbSheetRect =
          tester.getRect(find.byKey(const ValueKey<String>('echo_modal_sheet_surface')));
      final noKbBodyRect =
          tester.getRect(find.byKey(const ValueKey<String>('sheet_body_no_kb')));
      expect(noKbSheetRect.bottom, closeTo(844.0, 1.0));
      expect(noKbBodyRect.bottom, closeTo(844.0 - 34.0, 1.0));
      Navigator.of(tester.element(find.text('无键盘表单'))).pop();
      await tester.pumpAndSettle();

      // 3) Landscape iPhone (844x390) respects maxWidth (420) and centers horizontally.
      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpWidget(
        buildPhoneHarness(
          size: const Size(844, 390),
          orientation: ScreenOrientation.landscape,
          padding: const EdgeInsets.only(bottom: 21),
          maxWidth: 420,
          child: const SizedBox(
            height: 120,
            child: Center(child: Text('横屏表单')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('open_134_modal')));
      await tester.pumpAndSettle();
      final landscapeRect =
          tester.getRect(find.byKey(const ValueKey<String>('echo_modal_sheet_surface')));
      expect(landscapeRect.width, closeTo(420.0, 0.5));
      expect(landscapeRect.center.dx, closeTo(422.0, 1.0));
      Navigator.of(tester.element(find.text('横屏表单'))).pop();
      await tester.pumpAndSettle();

      // 4) Non-dismissible phone sheet hides drag handle.
      await tester.pumpWidget(
        buildPhoneHarness(
          size: const Size(844, 390),
          orientation: ScreenOrientation.landscape,
          barrierDismissible: false,
          child: const SizedBox(
            height: 100,
            child: Center(child: Text('不可关闭表单')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('open_134_modal')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('echo_modal_drag_handle')), findsNothing);
      Navigator.of(tester.element(find.text('不可关闭表单'))).pop();
      await tester.pumpAndSettle();

      // 5) Explicit showDragHandle: false hides drag handle even when dismissible.
      await tester.pumpWidget(
        buildPhoneHarness(
          size: const Size(844, 390),
          orientation: ScreenOrientation.landscape,
          showDragHandle: false,
          child: const SizedBox(
            height: 100,
            child: Center(child: Text('无拖柄表单')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('open_134_modal')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey<String>('echo_modal_drag_handle')), findsNothing);
      Navigator.of(tester.element(find.text('无拖柄表单'))).pop();
      await tester.pumpAndSettle();
    });

    testWidgets(
        'EchoCefrLadderCard displays language aliases and selects levels across presets',
        (tester) async {
      var selected = 'B1';
      await tester.pumpWidget(
        MaterialApp(
          theme: buildEchoTheme(EchoStyleRegistry.kyotoLight, Brightness.light),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) => EchoCefrLadderCard(
                languageCode: 'ja',
                languageLabel: '日语',
                selectedLevel: selected,
                levelKeyBuilder: (code) => ValueKey<String>('ladder_$code'),
                onLevelSelected: (code) => setState(() => selected = code),
              ),
            ),
          ),
        ),
      );

      expect(find.text('日语 · 等级阶梯'), findsOneWidget);
      expect(find.text('B1 · N3'), findsOneWidget);
      expect(find.text('N5'), findsOneWidget);
      expect(find.text('N1+'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('ladder_C1')));
      await tester.pumpAndSettle();
      expect(selected, 'C1');
      expect(find.text('C1 · N1'), findsOneWidget);
      expect(find.textContaining('高于 C1'), findsOneWidget);
    });

    testWidgets(
        'showEchoToast exposes liveRegion semantics, accessible 32x32 close button, and replaces previous toast',
        (tester) async {
      final semanticsHandle = tester.ensureSemantics();

      await tester.pumpWidget(
        MaterialApp(
          theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: <Widget>[
                  ElevatedButton(
                    key: const ValueKey<String>('btn_first'),
                    onPressed: () => showEchoToast(
                      context,
                      '第一条提示',
                      tone: EchoToastTone.success,
                    ),
                    child: const Text('first'),
                  ),
                  ElevatedButton(
                    key: const ValueKey<String>('btn_second'),
                    onPressed: () => showEchoToast(
                      context,
                      '第二条警告',
                      tone: EchoToastTone.warning,
                    ),
                    child: const Text('second'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('btn_first')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      final closeBtn = find.byKey(const ValueKey<String>('echo_overlay_toast_close'));
      expect(tester.getSize(closeBtn), const Size(32, 32));
      expect(
        tester.getSemantics(closeBtn).label,
        contains('关闭提示'),
      );

      // Firing a second event replaces the first immediately (single toast).
      await tester.tap(find.byKey(const ValueKey<String>('btn_second')));
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsOneWidget);
      expect(find.text('第一条提示'), findsNothing);
      expect(find.text('第二条警告'), findsOneWidget);

      await tester.tap(closeBtn);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsNothing);

      // Firing twice in the same synchronous frame (before the first entry
      // mounts) must still leave exactly one toast visible.
      late BuildContext capturedCtx;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildEchoTheme(EchoStyleRegistry.cobaltLight, Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                capturedCtx = context;
                return const SizedBox.shrink();
              },
            ),
          ),
        ),
      );
      showEchoToast(capturedCtx, '同帧旧提示', tone: EchoToastTone.warning);
      showEchoToast(capturedCtx, '同帧新提示', tone: EchoToastTone.warning);
      await tester.pump();
      expect(find.byKey(const ValueKey<String>('echo_overlay_toast')), findsOneWidget);
      expect(find.text('同帧旧提示'), findsNothing);
      expect(find.text('同帧新提示'), findsOneWidget);

      // Dismissing after the owning Overlay unmounts must remain a safe no-op.
      final dismissStale = showEchoToast(
        capturedCtx,
        '待卸载提示',
        tone: EchoToastTone.success,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      expect(() => dismissStale?.call(), returnsNormally);
      semanticsHandle.dispose();
    });

    testWidgets(
        'EchoV6IconKind.autoAlign renders across all style presets and brightnesses',
        (tester) async {
      for (final tokens in EchoStyleRegistry.allVariants) {
        final brightness = tokens.styleId.endsWith('dark')
            ? Brightness.dark
            : Brightness.light;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildEchoTheme(tokens, brightness),
            home: Scaffold(
              body: Center(
                child: EchoV6Icon(
                  EchoV6IconKind.autoAlign,
                  size: 16,
                  color: tokens.textPrimary,
                ),
              ),
            ),
          ),
        );
        expect(find.byType(EchoV6Icon), findsOneWidget);
      }
    });

    testWidgets(
      '#296 showEchoModal phone sheet keeps child State, TextField focus, and typed input alive across keyboard inset 0 -> 24 -> 336 -> 0 with bottom safe area',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var initCount = 0;
        var disposeCount = 0;
        final insetNotifier = ValueNotifier<double>(0.0);
        addTearDown(insetNotifier.dispose);

        await tester.pumpWidget(
          ValueListenableBuilder<double>(
            valueListenable: insetNotifier,
            builder: (_, kbHeight, __) => MediaQuery(
              data: MediaQueryData(
                size: const Size(393, 852),
                padding: EdgeInsets.only(
                  top: 59,
                  bottom: kbHeight >= 34 ? 0 : (34 - kbHeight),
                ),
                viewPadding: const EdgeInsets.only(top: 59, bottom: 34),
                viewInsets: EdgeInsets.only(bottom: kbHeight),
              ),
              child: EchoDeviceClassScope(
                deviceClass: const DeviceClass(
                  os: HostOperatingSystem.ios,
                  formFactor: DeviceFormFactor.phone,
                  orientation: ScreenOrientation.portrait,
                ),
                child: MaterialApp(
                  theme: buildEchoTheme(
                    EchoStyleRegistry.cobaltLight,
                    Brightness.light,
                  ),
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => ElevatedButton(
                        key: const ValueKey<String>('open_296_modal'),
                        onPressed: () => showEchoModal<void>(
                          context: context,
                          maxWidth: 460,
                          builder: (_) => _Issue296StatefulInputProbe(
                            onInit: () => initCount++,
                            onDispose: () => disposeCount++,
                          ),
                        ),
                        child: const Text('打开'),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.byKey(const ValueKey<String>('open_296_modal')));
        await tester.pumpAndSettle();

        expect(initCount, 1);
        expect(disposeCount, 0);

        // Tap field -> focus acquired.
        final fieldFinder = find.byKey(const ValueKey<String>('probe_296_field'));
        await tester.tap(fieldFinder);
        await tester.pump();
        final focusNode = tester.widget<TextField>(fieldFinder).focusNode!;
        expect(focusNode.hasPrimaryFocus, isTrue);

        // Simulate real iOS software keyboard rising: 0 -> 24 -> 180 -> 336.
        for (final h in <double>[24.0, 180.0, 336.0]) {
          insetNotifier.value = h;
          await tester.pump();
          expect(
            initCount,
            1,
            reason: 'Modal child State must NOT be recreated at kbHeight=$h',
          );
          expect(
            disposeCount,
            0,
            reason: 'Modal child State must NOT be disposed at kbHeight=$h',
          );
          expect(
            focusNode.hasPrimaryFocus,
            isTrue,
            reason: 'TextField focus must NOT drop at kbHeight=$h',
          );
        }

        // Type while keyboard is open, then dismiss keyboard (336 -> 0).
        tester.testTextInput.enterText('My NAS SMB');
        await tester.pump();
        expect(find.text('My NAS SMB'), findsOneWidget);

        insetNotifier.value = 0.0;
        await tester.pump();
        expect(initCount, 1);
        expect(disposeCount, 0);
        expect(find.text('My NAS SMB'), findsOneWidget);
      },
    );
  });
}

class _Issue296StatefulInputProbe extends StatefulWidget {
  const _Issue296StatefulInputProbe({
    required this.onInit,
    required this.onDispose,
  });

  final VoidCallback onInit;
  final VoidCallback onDispose;

  @override
  State<_Issue296StatefulInputProbe> createState() =>
      _Issue296StatefulInputProbeState();
}

class _Issue296StatefulInputProbeState
    extends State<_Issue296StatefulInputProbe> {
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: TextField(
        key: const ValueKey<String>('probe_296_field'),
        controller: _ctrl,
        focusNode: _focusNode,
      ),
    );
  }
}
