import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Supported fourth-dimension vocabulary highlight styles across Echo themes.
enum VocabHighlightStyle {
  underline,
  brush,
  bracket,
}

/// Pure V6 style tokens (`ThemeExtension`) decoupling skins from layout.
@immutable
class EchoStyleTokens extends ThemeExtension<EchoStyleTokens> {
  const EchoStyleTokens({
    required this.styleId,
    required this.displayName,
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgElevated,
    required this.borderSubtle,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accentPrimary,
    required this.onAccentPrimary,
    required this.accentPrimarySoft,
    required this.accentAcoustic,
    required this.onAccentAcoustic,
    required this.accentAcousticSoft,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.overlayScrim,
    required this.mediaOverlayForeground,
    required this.mediaOverlayTrack,
    required this.borderWidth,
    required this.cardRadius,
    required this.controlRadius,
    required this.sheetRadius,
    required this.pillRadius,
    required this.cardShadows,
    required this.uiFontFamily,
    required this.subtitleFontFamily,
    required this.monoFontFamily,
    required this.vocabHighlightStyle,
  });

  final String styleId;
  final String displayName;

  // Dimension 1: Palette
  final Color bgCanvas;
  final Color bgSurface;
  final Color bgElevated;
  final Color borderSubtle;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accentPrimary;
  final Color onAccentPrimary;
  final Color accentPrimarySoft;
  final Color accentAcoustic;
  final Color onAccentAcoustic;
  final Color accentAcousticSoft;
  final Color danger;
  final Color dangerSoft;
  final Color success;
  final Color overlayScrim;
  final Color mediaOverlayForeground;
  final Color mediaOverlayTrack;

  // Dimension 2: Geometry, borders & elevation
  final double borderWidth;
  final double cardRadius;
  final double controlRadius;
  final double sheetRadius;
  final double pillRadius;
  final List<BoxShadow> cardShadows;

  // Dimension 3: Typography
  static const List<String> defaultUiFontFamilyFallback = <String>[
    'Segoe UI',
    'Microsoft YaHei UI',
    'PingFang SC',
    'sans-serif',
  ];
  static const List<String> defaultMonoFontFamilyFallback = <String>[
    'SF Mono',
    'Consolas',
    'Cascadia Mono',
    'monospace',
  ];

  final String uiFontFamily;
  final String subtitleFontFamily;
  final String monoFontFamily;

  /// Fallback stack used by all UI text styles in the V6 theme.
  List<String> get uiFontFamilyFallback => defaultUiFontFamilyFallback;

  /// Subtitle text follows the same crisp UI stack as the V6 shell.
  List<String> get subtitleFontFamilyFallback => defaultUiFontFamilyFallback;

  /// Fallback stack for timestamps, counters, and other mono UI text.
  List<String> get monoFontFamilyFallback => defaultMonoFontFamilyFallback;

  /// Convenience alias for callers constructing a general UI [TextStyle].
  List<String> get fontFamilyFallback => uiFontFamilyFallback;

  // Dimension 4: Vocabulary highlight style
  final VocabHighlightStyle vocabHighlightStyle;

  /// Compatibility alias for existing controls; V6 controls use 12px corners.
  double get buttonRadius => controlRadius;

  /// Convenience border side derived from [borderSubtle] and [borderWidth].
  BorderSide get subtleBorderSide => BorderSide(
        color: borderSubtle,
        width: borderWidth,
      );

  /// V6 floating surfaces reuse the preset's calibrated elevation language.
  List<BoxShadow> get popupShadows => cardShadows;

  /// Convenience accessor from [BuildContext].
  static EchoStyleTokens of(BuildContext context) {
    final tokens = Theme.of(context).extension<EchoStyleTokens>();
    assert(tokens != null, 'EchoStyleTokens missing from ThemeData extensions');
    return tokens!;
  }

  @override
  EchoStyleTokens copyWith({
    String? styleId,
    String? displayName,
    Color? bgCanvas,
    Color? bgSurface,
    Color? bgElevated,
    Color? borderSubtle,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accentPrimary,
    Color? onAccentPrimary,
    Color? accentPrimarySoft,
    Color? accentAcoustic,
    Color? onAccentAcoustic,
    Color? accentAcousticSoft,
    Color? danger,
    Color? dangerSoft,
    Color? success,
    Color? overlayScrim,
    Color? mediaOverlayForeground,
    Color? mediaOverlayTrack,
    double? borderWidth,
    double? cardRadius,
    double? controlRadius,
    double? sheetRadius,
    double? pillRadius,
    List<BoxShadow>? cardShadows,
    String? uiFontFamily,
    String? subtitleFontFamily,
    String? monoFontFamily,
    VocabHighlightStyle? vocabHighlightStyle,
  }) {
    return EchoStyleTokens(
      styleId: styleId ?? this.styleId,
      displayName: displayName ?? this.displayName,
      bgCanvas: bgCanvas ?? this.bgCanvas,
      bgSurface: bgSurface ?? this.bgSurface,
      bgElevated: bgElevated ?? this.bgElevated,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      onAccentPrimary: onAccentPrimary ?? this.onAccentPrimary,
      accentPrimarySoft: accentPrimarySoft ?? this.accentPrimarySoft,
      accentAcoustic: accentAcoustic ?? this.accentAcoustic,
      onAccentAcoustic: onAccentAcoustic ?? this.onAccentAcoustic,
      accentAcousticSoft: accentAcousticSoft ?? this.accentAcousticSoft,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      success: success ?? this.success,
      overlayScrim: overlayScrim ?? this.overlayScrim,
      mediaOverlayForeground:
          mediaOverlayForeground ?? this.mediaOverlayForeground,
      mediaOverlayTrack: mediaOverlayTrack ?? this.mediaOverlayTrack,
      borderWidth: borderWidth ?? this.borderWidth,
      cardRadius: cardRadius ?? this.cardRadius,
      controlRadius: controlRadius ?? this.controlRadius,
      sheetRadius: sheetRadius ?? this.sheetRadius,
      pillRadius: pillRadius ?? this.pillRadius,
      cardShadows: cardShadows ?? this.cardShadows,
      uiFontFamily: uiFontFamily ?? this.uiFontFamily,
      subtitleFontFamily: subtitleFontFamily ?? this.subtitleFontFamily,
      monoFontFamily: monoFontFamily ?? this.monoFontFamily,
      vocabHighlightStyle: vocabHighlightStyle ?? this.vocabHighlightStyle,
    );
  }

  @override
  EchoStyleTokens lerp(ThemeExtension<EchoStyleTokens>? other, double t) {
    if (other is! EchoStyleTokens) return this;
    return EchoStyleTokens(
      styleId: t < 0.5 ? styleId : other.styleId,
      displayName: t < 0.5 ? displayName : other.displayName,
      bgCanvas: Color.lerp(bgCanvas, other.bgCanvas, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgElevated: Color.lerp(bgElevated, other.bgElevated, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      onAccentPrimary: Color.lerp(onAccentPrimary, other.onAccentPrimary, t)!,
      accentPrimarySoft:
          Color.lerp(accentPrimarySoft, other.accentPrimarySoft, t)!,
      accentAcoustic: Color.lerp(accentAcoustic, other.accentAcoustic, t)!,
      onAccentAcoustic:
          Color.lerp(onAccentAcoustic, other.onAccentAcoustic, t)!,
      accentAcousticSoft:
          Color.lerp(accentAcousticSoft, other.accentAcousticSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      overlayScrim: Color.lerp(overlayScrim, other.overlayScrim, t)!,
      mediaOverlayForeground:
          Color.lerp(mediaOverlayForeground, other.mediaOverlayForeground, t)!,
      mediaOverlayTrack:
          Color.lerp(mediaOverlayTrack, other.mediaOverlayTrack, t)!,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t)!,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t)!,
      controlRadius: lerpDouble(controlRadius, other.controlRadius, t)!,
      sheetRadius: lerpDouble(sheetRadius, other.sheetRadius, t)!,
      pillRadius: lerpDouble(pillRadius, other.pillRadius, t)!,
      cardShadows:
          BoxShadow.lerpList(cardShadows, other.cardShadows, t) ??
              const <BoxShadow>[],
      uiFontFamily: t < 0.5 ? uiFontFamily : other.uiFontFamily,
      subtitleFontFamily:
          t < 0.5 ? subtitleFontFamily : other.subtitleFontFamily,
      monoFontFamily: t < 0.5 ? monoFontFamily : other.monoFontFamily,
      vocabHighlightStyle:
          t < 0.5 ? vocabHighlightStyle : other.vocabHighlightStyle,
    );
  }
}
