import 'package:material_ui/material_ui.dart';

import 'echo_style_tokens.dart';

/// Builds a Material 3 [ThemeData] configured purely from [EchoStyleTokens].
ThemeData buildEchoTheme(EchoStyleTokens tokens, Brightness brightness) {
  final scheme = ColorScheme(
    brightness: brightness,
    primary: tokens.accentPrimary,
    onPrimary: tokens.onAccentPrimary,
    primaryContainer: tokens.accentPrimarySoft,
    onPrimaryContainer: tokens.accentPrimary,
    secondary: tokens.accentAcoustic,
    onSecondary: tokens.onAccentAcoustic,
    secondaryContainer: tokens.bgElevated,
    onSecondaryContainer: tokens.textPrimary,
    error: tokens.danger,
    onError: tokens.onAccentPrimary,
    surface: tokens.bgSurface,
    onSurface: tokens.textPrimary,
    onSurfaceVariant: tokens.textSecondary,
    outline: tokens.borderSubtle,
    outlineVariant: tokens.borderSubtle,
    surfaceContainerLowest: tokens.bgCanvas,
    surfaceContainerLow: tokens.bgSurface,
    surfaceContainer: tokens.bgSurface,
    surfaceContainerHigh: tokens.bgElevated,
    surfaceContainerHighest: tokens.bgElevated,
    shadow: Colors.transparent,
    surfaceTint: Colors.transparent,
  );

  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(tokens.controlRadius),
  );
  final buttonTextStyle = TextStyle(
    fontFamily: tokens.uiFontFamily,
    fontFamilyFallback: tokens.uiFontFamilyFallback,
    fontSize: 13,
    fontWeight: FontWeight.w600,
  );
  final inputRadius = BorderRadius.circular(tokens.controlRadius);
  final textTheme = TextTheme(
    titleLarge: TextStyle(
      color: tokens.textPrimary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 22,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
    ),
    titleMedium: TextStyle(
      color: tokens.textPrimary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 16,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
    ),
    titleSmall: TextStyle(
      color: tokens.textPrimary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 14,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
    ),
    bodyLarge: TextStyle(
      color: tokens.textPrimary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 16,
      fontWeight: FontWeight.w400,
    ),
    bodyMedium: TextStyle(
      color: tokens.textPrimary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 14,
      fontWeight: FontWeight.w400,
    ),
    bodySmall: TextStyle(
      color: tokens.textSecondary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 12,
      fontWeight: FontWeight.w400,
    ),
    labelLarge: TextStyle(
      color: tokens.textPrimary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
    ),
    labelMedium: TextStyle(
      color: tokens.textSecondary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 12,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.1,
    ),
    labelSmall: TextStyle(
      color: tokens.textSecondary,
      fontFamily: tokens.uiFontFamily,
      fontFamilyFallback: tokens.uiFontFamilyFallback,
      fontSize: 11,
      fontWeight: FontWeight.w500,
      letterSpacing: 0.1,
    ),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: tokens.bgCanvas,
    canvasColor: tokens.bgSurface,
    fontFamily: tokens.uiFontFamily,
    fontFamilyFallback: tokens.uiFontFamilyFallback,
    textTheme: textTheme,
    dividerColor: tokens.borderSubtle,
    cardTheme: CardThemeData(
      color: tokens.bgSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        elevation: const WidgetStatePropertyAll<double>(0),
        shadowColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 36)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll<OutlinedBorder>(buttonShape),
        textStyle: WidgetStatePropertyAll<TextStyle>(buttonTextStyle),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(tokens.bgSurface),
        foregroundColor: WidgetStateProperty.resolveWith<Color>(
          (states) => states.contains(WidgetState.disabled)
              ? tokens.textTertiary
              : tokens.textPrimary,
        ),
        overlayColor: WidgetStatePropertyAll<Color>(tokens.bgElevated),
        elevation: const WidgetStatePropertyAll<double>(0),
        shadowColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
        side: WidgetStatePropertyAll<BorderSide>(tokens.subtleBorderSide),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        ),
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 36)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll<OutlinedBorder>(buttonShape),
        textStyle: WidgetStatePropertyAll<TextStyle>(buttonTextStyle),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith<Color>(
          (states) => states.contains(WidgetState.disabled)
              ? tokens.textSecondary
              : tokens.accentPrimary,
        ),
        overlayColor: WidgetStatePropertyAll<Color>(tokens.accentPrimarySoft),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 34)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: WidgetStatePropertyAll<OutlinedBorder>(buttonShape),
        textStyle: WidgetStatePropertyAll<TextStyle>(buttonTextStyle),
      ),
    ),
    chipTheme: ChipThemeData(
      color: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.selected)
            ? tokens.accentPrimary
            : tokens.bgSurface,
      ),
      backgroundColor: tokens.bgSurface,
      selectedColor: tokens.accentPrimary,
      disabledColor: tokens.bgElevated,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      pressElevation: 0,
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.selected)
              ? tokens.accentPrimary
              : tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      labelStyle: TextStyle(
        color: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return tokens.textTertiary;
          }
          if (states.contains(WidgetState.selected)) {
            return tokens.onAccentPrimary;
          }
          return tokens.textPrimary;
        }),
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      secondaryLabelStyle: TextStyle(
        color: tokens.onAccentPrimary,
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
      iconTheme: IconThemeData(
        color: tokens.textSecondary,
        size: 16,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: tokens.bgCanvas,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      hintStyle: TextStyle(
        color: tokens.textSecondary,
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 13,
      ),
      labelStyle: TextStyle(
        color: tokens.textSecondary,
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 13,
      ),
      border: OutlineInputBorder(
        borderRadius: inputRadius,
        borderSide: tokens.subtleBorderSide,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: inputRadius,
        borderSide: tokens.subtleBorderSide,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: inputRadius,
        borderSide: BorderSide(
          color: tokens.accentPrimary,
          width: tokens.borderWidth + 0.5,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: inputRadius,
        borderSide: BorderSide(
          color: tokens.danger,
          width: tokens.borderWidth,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: inputRadius,
        borderSide: BorderSide(
          color: tokens.danger,
          width: tokens.borderWidth + 0.5,
        ),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: tokens.bgSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      titleTextStyle: TextStyle(
        color: tokens.textPrimary,
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
      contentTextStyle: TextStyle(
        color: tokens.textPrimary,
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 13.5,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: tokens.bgCanvas,
      surfaceTintColor: Colors.transparent,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(tokens.sheetRadius),
        ),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: tokens.borderSubtle,
      thickness: tokens.borderWidth,
      space: 1,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.fixed,
      elevation: 0,
      backgroundColor:
          brightness == Brightness.light ? tokens.textPrimary : tokens.bgElevated,
      contentTextStyle: TextStyle(
        color:
            brightness == Brightness.light ? tokens.bgSurface : tokens.textPrimary,
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 13,
        fontWeight: FontWeight.w500,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: tokens.bgSurface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.buttonRadius),
        side: tokens.subtleBorderSide,
      ),
      textStyle: TextStyle(
        color: tokens.textPrimary,
        fontFamily: tokens.uiFontFamily,
        fontFamilyFallback: tokens.uiFontFamilyFallback,
        fontSize: 13,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.selected)
            ? tokens.onAccentPrimary
            : tokens.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.selected)
            ? tokens.accentPrimary
            : tokens.bgElevated,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith<Color>(
        (states) => states.contains(WidgetState.selected)
            ? tokens.accentPrimary
            : tokens.borderSubtle,
      ),
      trackOutlineWidth: WidgetStatePropertyAll<double>(tokens.borderWidth),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: tokens.bgSurface,
      indicatorColor: tokens.accentPrimarySoft,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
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
