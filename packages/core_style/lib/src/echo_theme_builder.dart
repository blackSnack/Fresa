import 'package:material_ui/material_ui.dart';

import 'echo_style_tokens.dart';

/// Builds a Material 3 [ThemeData] configured purely from [EchoStyleTokens].
ThemeData buildEchoTheme(EchoStyleTokens tokens, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: tokens.accentPrimary,
    onPrimary: tokens.onAccentPrimary,
    secondary: tokens.accentAcoustic,
    onSecondary: tokens.onAccentAcoustic,
    error: tokens.danger,
    onError: tokens.onAccentPrimary,
    surface: tokens.bgSurface,
    onSurface: tokens.textPrimary,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.bgCanvas,
    fontFamily: tokens.uiFontFamily,
    dividerColor: tokens.borderSubtle,
    cardTheme: CardThemeData(
      color: tokens.bgSurface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: BorderSide(
          color: tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: tokens.bgSurface,
      indicatorColor: tokens.accentPrimarySoft,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      surfaceTintColor: Colors.transparent,
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: tokens.bgSurface,
      indicatorColor: tokens.accentPrimarySoft,
    ),
    extensions: <ThemeExtension<dynamic>>[
      tokens,
    ],
  );
}
