import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// Supported fourth-dimension vocabulary highlight styles across Echo themes.
enum VocabHighlightStyle {
  underline,
  brush,
  bracket,
}

/// Pure 4-dimension style tokens (`ThemeExtension`) decoupling skins from layout.
@immutable
class EchoStyleTokens extends ThemeExtension<EchoStyleTokens> {
  const EchoStyleTokens({
    required this.styleId,
    required this.displayName,
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgElevated,
    required this.textPrimary,
    required this.textSecondary,
    required this.accentPrimary,
    required this.onAccentPrimary,
    required this.accentPrimarySoft,
    required this.accentAcoustic,
    required this.onAccentAcoustic,
    required this.accentAcousticSoft,
    required this.danger,
    required this.success,
    required this.borderSubtle,
    required this.borderWidth,
    required this.cardRadius,
    required this.pillRadius,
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
  final Color textPrimary;
  final Color textSecondary;
  final Color accentPrimary;
  final Color onAccentPrimary;
  final Color accentPrimarySoft;
  final Color accentAcoustic;
  final Color onAccentAcoustic;
  final Color accentAcousticSoft;
  final Color danger;
  final Color success;
  final Color borderSubtle;

  // Dimension 2: Geometry & borders
  final double borderWidth;
  final double cardRadius;
  final double pillRadius;

  // Dimension 3: Typography
  final String uiFontFamily;
  final String subtitleFontFamily;
  final String monoFontFamily;

  // Dimension 4: Vocabulary highlight style
  final VocabHighlightStyle vocabHighlightStyle;

  /// V6 button corner radius (`cardRadius * 0.75`).
  double get buttonRadius => cardRadius * 0.75;

  /// Convenience border side derived from [borderSubtle] and [borderWidth].
  BorderSide get subtleBorderSide => BorderSide(
        color: borderSubtle,
        width: borderWidth,
      );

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
    Color? textPrimary,
    Color? textSecondary,
    Color? accentPrimary,
    Color? onAccentPrimary,
    Color? accentPrimarySoft,
    Color? accentAcoustic,
    Color? onAccentAcoustic,
    Color? accentAcousticSoft,
    Color? danger,
    Color? success,
    Color? borderSubtle,
    double? borderWidth,
    double? cardRadius,
    double? pillRadius,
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
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      onAccentPrimary: onAccentPrimary ?? this.onAccentPrimary,
      accentPrimarySoft: accentPrimarySoft ?? this.accentPrimarySoft,
      accentAcoustic: accentAcoustic ?? this.accentAcoustic,
      onAccentAcoustic: onAccentAcoustic ?? this.onAccentAcoustic,
      accentAcousticSoft: accentAcousticSoft ?? this.accentAcousticSoft,
      danger: danger ?? this.danger,
      success: success ?? this.success,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderWidth: borderWidth ?? this.borderWidth,
      cardRadius: cardRadius ?? this.cardRadius,
      pillRadius: pillRadius ?? this.pillRadius,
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
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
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
      success: Color.lerp(success, other.success, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderWidth: lerpDouble(borderWidth, other.borderWidth, t)!,
      cardRadius: lerpDouble(cardRadius, other.cardRadius, t)!,
      pillRadius: lerpDouble(pillRadius, other.pillRadius, t)!,
      uiFontFamily: t < 0.5 ? uiFontFamily : other.uiFontFamily,
      subtitleFontFamily:
          t < 0.5 ? subtitleFontFamily : other.subtitleFontFamily,
      monoFontFamily: t < 0.5 ? monoFontFamily : other.monoFontFamily,
      vocabHighlightStyle:
          t < 0.5 ? vocabHighlightStyle : other.vocabHighlightStyle,
    );
  }
}
