import 'package:material_ui/material_ui.dart';

import 'echo_style_tokens.dart';

/// Metadata describing an available Echo Speak visual style preset.
final class EchoStylePreset {
  const EchoStylePreset({
    required this.id,
    required this.displayName,
    required this.subtitle,
    required this.highlightLabel,
  });

  final String id;
  final String displayName;
  final String subtitle;
  final String highlightLabel;
}

/// Registry of Echo Speak 4-dimension style token presets.
///
/// Stage 2 expands from Cobalt Paper (`cobalt`) to include Kyoto Washi Zen
/// (`kyoto`) and Braun Acoustic (`braun`), driven purely via [EchoStyleTokens].
final class EchoStyleRegistry {
  EchoStyleRegistry._();

  static const String defaultStyleId = 'cobalt';
  static const String kyotoStyleId = 'kyoto';
  static const String braunStyleId = 'braun';

  /// Ordered style presets selectable in Settings without any UI layout changes.
  static const List<EchoStylePreset> presets = <EchoStylePreset>[
    EchoStylePreset(
      id: defaultStyleId,
      displayName: '纸墨钴蓝',
      subtitle: '清爽纸面 · 下划线生词',
      highlightLabel: '下划线',
    ),
    EchoStylePreset(
      id: kyotoStyleId,
      displayName: '京都纸墨',
      subtitle: '宣纸衬线 · 抹茶笔刷',
      highlightLabel: '抹茶笔刷',
    ),
    EchoStylePreset(
      id: braunStyleId,
      displayName: '博朗声学',
      subtitle: '工业微棱 · 方括号标注',
      highlightLabel: '方括号',
    ),
  ];

  /// Pure equality helper preventing `styleId ==` conditionals in feature widgets.
  static bool isPresetSelected(String activeId, String presetId) =>
      activeId == presetId;

  static const EchoStyleTokens cobaltLight = EchoStyleTokens(
    styleId: defaultStyleId,
    displayName: '纸墨钴蓝',
    bgCanvas: Color(0xFFF6F7F9),
    bgSurface: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFF0F2F5),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF4B5563),
    accentPrimary: Color(0xFF2563EB),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x1F2563EB),
    accentAcoustic: Color(0xFF0F766E),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x240F766E),
    danger: Color(0xFFDC2626),
    success: Color(0xFF047857),
    borderSubtle: Color(0xFFE5E7EB),
    borderWidth: 1.0,
    cardRadius: 12.0,
    pillRadius: 999.0,
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Segoe UI',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.underline,
  );

  static const EchoStyleTokens cobaltDark = EchoStyleTokens(
    styleId: defaultStyleId,
    displayName: '纸墨钴蓝',
    bgCanvas: Color(0xFF0D0F12),
    bgSurface: Color(0xFF16191F),
    bgElevated: Color(0xFF1E222B),
    textPrimary: Color(0xFFF3F4F6),
    textSecondary: Color(0xFF9CA3AF),
    accentPrimary: Color(0xFF3B82F6),
    onAccentPrimary: Color(0xFF09111E),
    accentPrimarySoft: Color(0x2E3B82F6),
    accentAcoustic: Color(0xFF2DD4BF),
    onAccentAcoustic: Color(0xFF071B18),
    accentAcousticSoft: Color(0x292DD4BF),
    danger: Color(0xFFF87171),
    success: Color(0xFF34D399),
    borderSubtle: Color(0xFF262B36),
    borderWidth: 1.0,
    cardRadius: 12.0,
    pillRadius: 999.0,
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Segoe UI',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.underline,
  );

  static const EchoStyleTokens kyotoLight = EchoStyleTokens(
    styleId: kyotoStyleId,
    displayName: '京都纸墨',
    bgCanvas: Color(0xFFF6F2EA),
    bgSurface: Color(0xFFFFFCF6),
    bgElevated: Color(0xFFECE5D8),
    textPrimary: Color(0xFF1F2421),
    textSecondary: Color(0xFF4B554D),
    accentPrimary: Color(0xFF2D6A4F),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x222D6A4F),
    accentAcoustic: Color(0xFF9C4221),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x229C4221),
    danger: Color(0xFFB91C1C),
    success: Color(0xFF166534),
    borderSubtle: Color(0xFFDCD3C2),
    borderWidth: 1.0,
    cardRadius: 14.0,
    pillRadius: 999.0,
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Georgia',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.brush,
  );

  static const EchoStyleTokens kyotoDark = EchoStyleTokens(
    styleId: kyotoStyleId,
    displayName: '京都纸墨',
    bgCanvas: Color(0xFF111411),
    bgSurface: Color(0xFF191D19),
    bgElevated: Color(0xFF222822),
    textPrimary: Color(0xFFF3EFE6),
    textSecondary: Color(0xFFAEB5AB),
    accentPrimary: Color(0xFF52B788),
    onAccentPrimary: Color(0xFF0A1D13),
    accentPrimarySoft: Color(0x2E52B788),
    accentAcoustic: Color(0xFFF4A261),
    onAccentAcoustic: Color(0xFF1F1205),
    accentAcousticSoft: Color(0x2BF4A261),
    danger: Color(0xFFFCA5A5),
    success: Color(0xFF6EE7B7),
    borderSubtle: Color(0xFF2E352E),
    borderWidth: 1.0,
    cardRadius: 14.0,
    pillRadius: 999.0,
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Georgia',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.brush,
  );

  static const EchoStyleTokens braunLight = EchoStyleTokens(
    styleId: braunStyleId,
    displayName: '博朗声学',
    bgCanvas: Color(0xFFECEBE6),
    bgSurface: Color(0xFFF7F6F2),
    bgElevated: Color(0xFFE1DFD8),
    textPrimary: Color(0xFF141414),
    textSecondary: Color(0xFF454542),
    accentPrimary: Color(0xFFB83B08),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x1FB83B08),
    accentAcoustic: Color(0xFF0E7490),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x220E7490),
    danger: Color(0xFFDC2626),
    success: Color(0xFF047857),
    borderSubtle: Color(0xFFCFCBC2),
    borderWidth: 1.5,
    cardRadius: 6.0,
    pillRadius: 6.0,
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Segoe UI',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.bracket,
  );

  static const EchoStyleTokens braunDark = EchoStyleTokens(
    styleId: braunStyleId,
    displayName: '博朗声学',
    bgCanvas: Color(0xFF121212),
    bgSurface: Color(0xFF1B1C1E),
    bgElevated: Color(0xFF25272A),
    textPrimary: Color(0xFFF5F5F4),
    textSecondary: Color(0xFFA8A8A6),
    accentPrimary: Color(0xFFFB923C),
    onAccentPrimary: Color(0xFF1A0D02),
    accentPrimarySoft: Color(0x2EFB923C),
    accentAcoustic: Color(0xFF38BDF8),
    onAccentAcoustic: Color(0xFF061621),
    accentAcousticSoft: Color(0x2938BDF8),
    danger: Color(0xFFF87171),
    success: Color(0xFF34D399),
    borderSubtle: Color(0xFF32353A),
    borderWidth: 1.5,
    cardRadius: 6.0,
    pillRadius: 6.0,
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Segoe UI',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.bracket,
  );

  /// All 6 built-in preset variants ordered by skin and brightness.
  static const List<EchoStyleTokens> allVariants = <EchoStyleTokens>[
    cobaltLight,
    cobaltDark,
    kyotoLight,
    kyotoDark,
    braunLight,
    braunDark,
  ];

  /// Resolves [EchoStyleTokens] for [styleId] and [brightness].
  static EchoStyleTokens resolve({
    String styleId = defaultStyleId,
    required Brightness brightness,
  }) {
    return switch ((styleId, brightness)) {
      (kyotoStyleId, Brightness.light) => kyotoLight,
      (kyotoStyleId, Brightness.dark) => kyotoDark,
      (braunStyleId, Brightness.light) => braunLight,
      (braunStyleId, Brightness.dark) => braunDark,
      (_, Brightness.light) => cobaltLight,
      (_, Brightness.dark) => cobaltDark,
    };
  }
}
