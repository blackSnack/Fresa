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
    // WCAG AA adjusted from V6 #6B7280 (4.31:1 on bgElevated #F0F2F5) -> 4.57:1.
    textSecondary: Color(0xFF676E7C),
    accentPrimary: Color(0xFF2563EB),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x1F2563EB),
    // WCAG AA adjusted from V6 #0D9488 (3.74:1 on bgSurface #FFFFFF) -> 4.57:1.
    accentAcoustic: Color(0xFF0C847A),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x240C847A),
    danger: Color(0xFFDC2626),
    // WCAG AA adjusted from V6 #059669 (3.77:1 on bgSurface #FFFFFF) -> 5.48:1.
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
    // Dark ink preserves WCAG AA >= 4.5:1 (5.14:1) on V6 #3B82F6 (white is 3.68:1).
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
    bgCanvas: Color(0xFFF4F1EA),
    bgSurface: Color(0xFFFAF8F3),
    bgElevated: Color(0xFFEFECE3),
    textPrimary: Color(0xFF1F2421),
    // WCAG AA adjusted from V6 #6B7068 (4.29:1 on bgElevated #EFECE3) -> 4.55:1.
    textSecondary: Color(0xFF676C64),
    accentPrimary: Color(0xFF4A6B53),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x244A6B53),
    // WCAG AA adjusted from V6 #B85D43 (4.22:1 on bgSurface #FAF8F3) -> 4.55:1.
    accentAcoustic: Color(0xFFB05940),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x24B05940),
    // WCAG AA adjusted from V6 #DC2626 so danger text hits >= 4.5:1 across warm surfaces.
    danger: Color(0xFFB91C1C),
    // WCAG AA adjusted from V6 #059669 -> 5.17:1 on bgSurface #FAF8F3.
    success: Color(0xFF047857),
    borderSubtle: Color(0xFFE2DDD2),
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
    bgCanvas: Color(0xFF161815),
    bgSurface: Color(0xFF1F221E),
    bgElevated: Color(0xFF282C26),
    textPrimary: Color(0xFFEAE6DC),
    textSecondary: Color(0xFF9BA096),
    accentPrimary: Color(0xFF7CA386),
    // Dark ink preserves WCAG AA >= 4.5:1 (6.39:1) on V6 #7CA386.
    onAccentPrimary: Color(0xFF0D1910),
    accentPrimarySoft: Color(0x2E7CA386),
    accentAcoustic: Color(0xFFD97A5E),
    // Dark ink preserves WCAG AA >= 4.5:1 (6.27:1) on V6 #D97A5E.
    onAccentAcoustic: Color(0xFF1A0C08),
    accentAcousticSoft: Color(0x2ED97A5E),
    danger: Color(0xFFFCA5A5),
    success: Color(0xFF6EE7B7),
    borderSubtle: Color(0xFF323730),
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
    bgCanvas: Color(0xFFE8EAEC),
    bgSurface: Color(0xFFF6F7F8),
    bgElevated: Color(0xFFDFE2E6),
    textPrimary: Color(0xFF141414),
    textSecondary: Color(0xFF5C626A),
    accentPrimary: Color(0xFF141414),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x1A141414),
    // WCAG AA adjusted from V6 #FF3B1D (3.32:1 on bgSurface #F6F7F8) -> 4.57:1.
    accentAcoustic: Color(0xFFD53118),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x24D53118),
    // WCAG AA adjusted from V6 #DC2626 so danger text hits >= 4.5:1 on bgCanvas/bgSurface.
    danger: Color(0xFFB91C1C),
    // WCAG AA adjusted from V6 #059669 -> 5.11:1 on bgSurface #F6F7F8.
    success: Color(0xFF047857),
    borderSubtle: Color(0xFFC8CDD3),
    borderWidth: 1.0,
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
    bgCanvas: Color(0xFF121315),
    bgSurface: Color(0xFF1B1D20),
    bgElevated: Color(0xFF24272B),
    textPrimary: Color(0xFFF2F3F5),
    textSecondary: Color(0xFF8D939C),
    accentPrimary: Color(0xFFE5E7EB),
    onAccentPrimary: Color(0xFF111111),
    accentPrimarySoft: Color(0x24E5E7EB),
    accentAcoustic: Color(0xFFFF4D30),
    // Dark ink matches Braun Dark onAccentPrimary and yields 5.72:1 on V6 #FF4D30 (white is 3.30:1).
    onAccentAcoustic: Color(0xFF111111),
    accentAcousticSoft: Color(0x2EFF4D30),
    danger: Color(0xFFF87171),
    success: Color(0xFF34D399),
    borderSubtle: Color(0xFF2E3238),
    borderWidth: 1.0,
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
