import 'package:material_ui/material_ui.dart';

import 'echo_style_tokens.dart';

/// Registry of Echo Speak style token presets.
/// Stage 1 ships Cobalt Paper (纸墨钴蓝) Light & Dark.
final class EchoStyleRegistry {
  EchoStyleRegistry._();

  static const String defaultStyleId = 'cobalt';

  static const EchoStyleTokens cobaltLight = EchoStyleTokens(
    styleId: 'cobalt',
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
    styleId: 'cobalt',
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

  /// Resolves [EchoStyleTokens] for [styleId] and [brightness].
  static EchoStyleTokens resolve({
    String styleId = defaultStyleId,
    required Brightness brightness,
  }) {
    return switch ((styleId, brightness)) {
      (_, Brightness.light) => cobaltLight,
      (_, Brightness.dark) => cobaltDark,
    };
  }
}
