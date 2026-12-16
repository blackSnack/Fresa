import 'package:material_ui/material_ui.dart';

import 'echo_style_tokens.dart';

/// Metadata describing an available Echo Speak visual style preset.
final class EchoStylePreset {
  const EchoStylePreset({
    required this.id,
    required this.displayName,
    required this.tag,
    required this.subtitle,
    required this.highlightLabel,
    required this.swatches,
  });

  final String id;
  final String displayName;
  final String tag;
  final String subtitle;
  final String highlightLabel;
  final List<Color> swatches;
}

/// Registry of Echo Speak V6 style token presets.
///
/// The short IDs are persisted in the database and widget keys. The long V6
/// prototype IDs are accepted as aliases, but are never written back as IDs.
final class EchoStyleRegistry {
  EchoStyleRegistry._();

  static const String defaultStyleId = 'cobalt';
  static const String kyotoStyleId = 'kyoto';
  static const String braunStyleId = 'braun';

  static const String editorialCobaltAlias = 'editorial-cobalt';
  static const String washiZenAlias = 'washi-zen';
  static const String braunLabAlias = 'braun-lab';

  /// Ordered style presets selectable in Settings without any UI layout changes.
  static const List<EchoStylePreset> presets = <EchoStylePreset>[
    EchoStylePreset(
      id: defaultStyleId,
      displayName: '纸墨钴蓝',
      tag: '默认',
      subtitle: '瑞士编辑风 · 理性专注',
      highlightLabel: '下划线',
      swatches: <Color>[
        Color(0xFFF8F7F4),
        Color(0xFF2B4EFF),
        Color(0xFF0EA58A),
      ],
    ),
    EchoStylePreset(
      id: kyotoStyleId,
      displayName: '京都纸墨',
      tag: '护眼',
      subtitle: '和纸衬线 · 抹茶笔刷',
      highlightLabel: '抹茶笔刷',
      swatches: <Color>[
        Color(0xFFF4F1EA),
        Color(0xFF4A6B53),
        Color(0xFFB85D43),
      ],
    ),
    EchoStylePreset(
      id: braunStyleId,
      displayName: '博朗声学',
      tag: '工业',
      subtitle: '精密仪器 · 方括号词标',
      highlightLabel: '方括号',
      swatches: <Color>[
        Color(0xFFE8EAEC),
        Color(0xFF141414),
        Color(0xFFFF3B1D),
      ],
    ),
  ];

  /// Compares persisted short IDs and their V6 prototype aliases safely.
  static bool isPresetSelected(String activeId, String presetId) =>
      _canonicalStyleId(activeId) == _canonicalStyleId(presetId);

  static const EchoStyleTokens cobaltLight = EchoStyleTokens(
    styleId: defaultStyleId,
    displayName: '纸墨钴蓝',
    bgCanvas: Color(0xFFF8F7F4),
    bgSurface: Color(0xFFFFFFFF),
    bgElevated: Color(0xFFF1EFEA),
    borderSubtle: Color(0xFFE5E2DA),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF6B7280),
    textTertiary: Color(0xFF9CA3AF),
    accentPrimary: Color(0xFF2B4EFF),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x172B4EFF),
    accentAcoustic: Color(0xFF0EA58A),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x1F0EA58A),
    danger: Color(0xFFE11D48),
    dangerSoft: Color(0x1AE11D48),
    success: Color(0xFF047857),
    overlayScrim: Color(0x73000000),
    mediaOverlayForeground: Color(0xFFFFFFFF),
    mediaOverlayTrack: Color(0x40FFFFFF),
    borderWidth: 1.0,
    cardRadius: 16.0,
    controlRadius: 12.0,
    sheetRadius: 24.0,
    pillRadius: 999.0,
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x08111827),
        blurRadius: 2,
        offset: Offset(0, 1),
      ),
    ],
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Segoe UI',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.underline,
  );

  static const EchoStyleTokens cobaltDark = EchoStyleTokens(
    styleId: defaultStyleId,
    displayName: '纸墨钴蓝',
    bgCanvas: Color(0xFF0B0E14),
    bgSurface: Color(0xFF141923),
    bgElevated: Color(0xFF1C2331),
    borderSubtle: Color(0xFF232B3B),
    textPrimary: Color(0xFFF3F4F6),
    textSecondary: Color(0xFF94A3B8),
    textTertiary: Color(0xFF64748B),
    accentPrimary: Color(0xFF5B7CFF),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x295B7CFF),
    accentAcoustic: Color(0xFF2DD4BF),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x242DD4BF),
    danger: Color(0xFFF43F5E),
    dangerSoft: Color(0x29F43F5E),
    success: Color(0xFF34D399),
    overlayScrim: Color(0x73000000),
    mediaOverlayForeground: Color(0xFFFFFFFF),
    mediaOverlayTrack: Color(0x40FFFFFF),
    borderWidth: 1.0,
    cardRadius: 16.0,
    controlRadius: 12.0,
    sheetRadius: 24.0,
    pillRadius: 999.0,
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x4D000000),
        blurRadius: 3,
        offset: Offset(0, 1),
      ),
    ],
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
    bgElevated: Color(0xFFECE7DC),
    borderSubtle: Color(0xFFDFD9CC),
    textPrimary: Color(0xFF1F2421),
    textSecondary: Color(0xFF636964),
    textTertiary: Color(0xFF959B96),
    accentPrimary: Color(0xFF4A6B53),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x1C4A6B53),
    accentAcoustic: Color(0xFF4A6B53),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x294A6B53),
    danger: Color(0xFFB85D43),
    dangerSoft: Color(0x1FB85D43),
    success: Color(0xFF047857),
    overlayScrim: Color(0x73000000),
    mediaOverlayForeground: Color(0xFFFFFFFF),
    mediaOverlayTrack: Color(0x40FFFFFF),
    borderWidth: 1.0,
    cardRadius: 14.0,
    controlRadius: 12.0,
    sheetRadius: 24.0,
    pillRadius: 999.0,
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x0A1F2421),
        blurRadius: 6,
        offset: Offset(0, 2),
      ),
    ],
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Georgia',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.brush,
  );

  static const EchoStyleTokens kyotoDark = EchoStyleTokens(
    styleId: kyotoStyleId,
    displayName: '京都纸墨',
    bgCanvas: Color(0xFF121513),
    bgSurface: Color(0xFF1A1E1B),
    bgElevated: Color(0xFF222824),
    borderSubtle: Color(0xFF2B322D),
    textPrimary: Color(0xFFEDEAE2),
    textSecondary: Color(0xFF9BA39D),
    textTertiary: Color(0xFF6B736D),
    accentPrimary: Color(0xFF6E9A7A),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x2E6E9A7A),
    accentAcoustic: Color(0xFF7FB08C),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x2E7FB08C),
    danger: Color(0xFFD97B62),
    dangerSoft: Color(0x2ED97B62),
    success: Color(0xFF34D399),
    overlayScrim: Color(0x73000000),
    mediaOverlayForeground: Color(0xFFFFFFFF),
    mediaOverlayTrack: Color(0x40FFFFFF),
    borderWidth: 1.0,
    cardRadius: 14.0,
    controlRadius: 12.0,
    sheetRadius: 24.0,
    pillRadius: 999.0,
    cardShadows: <BoxShadow>[
      BoxShadow(
        color: Color(0x59000000),
        blurRadius: 6,
        offset: Offset(0, 2),
      ),
    ],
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
    borderSubtle: Color(0xFFC9CED4),
    textPrimary: Color(0xFF141414),
    textSecondary: Color(0xFF5A6068),
    textTertiary: Color(0xFF8A9199),
    accentPrimary: Color(0xFF141414),
    onAccentPrimary: Color(0xFFFFFFFF),
    accentPrimarySoft: Color(0x14141414),
    accentAcoustic: Color(0xFFFF3B1D),
    onAccentAcoustic: Color(0xFFFFFFFF),
    accentAcousticSoft: Color(0x1FFF3B1D),
    danger: Color(0xFFFF3B1D),
    dangerSoft: Color(0x1FFF3B1D),
    success: Color(0xFF047857),
    overlayScrim: Color(0x73000000),
    mediaOverlayForeground: Color(0xFFFFFFFF),
    mediaOverlayTrack: Color(0x40FFFFFF),
    borderWidth: 1.0,
    cardRadius: 6.0,
    controlRadius: 12.0,
    sheetRadius: 24.0,
    pillRadius: 999.0,
    cardShadows: <BoxShadow>[],
    uiFontFamily: 'Segoe UI',
    subtitleFontFamily: 'Segoe UI',
    monoFontFamily: 'Consolas',
    vocabHighlightStyle: VocabHighlightStyle.bracket,
  );

  static const EchoStyleTokens braunDark = EchoStyleTokens(
    styleId: braunStyleId,
    displayName: '博朗声学',
    bgCanvas: Color(0xFF111315),
    bgSurface: Color(0xFF191C1F),
    bgElevated: Color(0xFF22262A),
    borderSubtle: Color(0xFF2D3238),
    textPrimary: Color(0xFFF1F3F5),
    textSecondary: Color(0xFF9AA1A9),
    textTertiary: Color(0xFF687078),
    accentPrimary: Color(0xFFF1F3F5),
    onAccentPrimary: Color(0xFF111315),
    accentPrimarySoft: Color(0x1FF1F3F5),
    accentAcoustic: Color(0xFFFF4F33),
    onAccentAcoustic: Color(0xFF111315),
    accentAcousticSoft: Color(0x29FF4F33),
    danger: Color(0xFFFF4F33),
    dangerSoft: Color(0x29FF4F33),
    success: Color(0xFF34D399),
    overlayScrim: Color(0x73000000),
    mediaOverlayForeground: Color(0xFFFFFFFF),
    mediaOverlayTrack: Color(0x40FFFFFF),
    borderWidth: 1.0,
    cardRadius: 6.0,
    controlRadius: 12.0,
    sheetRadius: 24.0,
    pillRadius: 999.0,
    cardShadows: <BoxShadow>[],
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
    return switch ((_canonicalStyleId(styleId), brightness)) {
      (kyotoStyleId, Brightness.light) => kyotoLight,
      (kyotoStyleId, Brightness.dark) => kyotoDark,
      (braunStyleId, Brightness.light) => braunLight,
      (braunStyleId, Brightness.dark) => braunDark,
      (_, Brightness.light) => cobaltLight,
      (_, Brightness.dark) => cobaltDark,
    };
  }

  static String _canonicalStyleId(String styleId) {
    return switch (styleId) {
      editorialCobaltAlias => defaultStyleId,
      washiZenAlias => kyotoStyleId,
      braunLabAlias => braunStyleId,
      _ => styleId,
    };
  }
}
