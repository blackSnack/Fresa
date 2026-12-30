import 'package:core_foundation/core_foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../echo_device_class_scope.dart';
import '../echo_style_registry.dart';
import '../echo_style_tokens.dart';
import '../echo_theme_builder.dart';

/// Canonical explicit fake [DeviceClass] presets for widget tests (ADR-0005).
///
/// Tests must inject device identity explicitly rather than relying on
/// `Platform.is*` or inferring device class from viewport width.
abstract final class EchoTestDeviceClasses {
  static const DeviceClass iosPhonePortrait = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.phone,
    orientation: ScreenOrientation.portrait,
  );

  static const DeviceClass iosPhoneLandscape = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.phone,
    orientation: ScreenOrientation.landscape,
  );

  static const DeviceClass iosTabletPortrait = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.tablet,
    orientation: ScreenOrientation.portrait,
  );

  static const DeviceClass iosTabletLandscape = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.tablet,
    orientation: ScreenOrientation.landscape,
  );

  static const DeviceClass windowsDesktop = DeviceClass(
    os: HostOperatingSystem.windows,
    formFactor: DeviceFormFactor.desktop,
    orientation: ScreenOrientation.landscape,
  );

  static const DeviceClass macosDesktop = DeviceClass(
    os: HostOperatingSystem.macos,
    formFactor: DeviceFormFactor.desktop,
    orientation: ScreenOrientation.landscape,
  );
}

/// Maps an explicit fake [HostOperatingSystem] to Flutter's [TargetPlatform]
/// without reading `Platform.is*` or `defaultTargetPlatform`.
TargetPlatform targetPlatformForHostOs(HostOperatingSystem os) {
  return switch (os) {
    HostOperatingSystem.windows => TargetPlatform.windows,
    HostOperatingSystem.macos => TargetPlatform.macOS,
    HostOperatingSystem.ios => TargetPlatform.iOS,
  };
}

/// Builds a widget-test [ThemeData] from [EchoStyleTokens] with
/// [NoSplash.splashFactory] so standalone package tests containing [InkWell]
/// never fail trying to load `ink_sparkle.frag`.
ThemeData buildEchoTestTheme({
  String styleId = EchoStyleRegistry.defaultStyleId,
  Brightness brightness = Brightness.light,
  EchoStyleTokens? tokens,
  TargetPlatform? platform,
  List<String>? fontFamilyFallback,
}) {
  final resolvedTokens = tokens ??
      EchoStyleRegistry.resolve(
        styleId: styleId,
        brightness: brightness,
      );
  final base = buildEchoTheme(resolvedTokens, brightness);
  return base.copyWith(
    splashFactory: NoSplash.splashFactory,
    platform: platform,
    textTheme: fontFamilyFallback == null
        ? base.textTheme
        : base.textTheme.apply(
            fontFamily: resolvedTokens.uiFontFamily,
            fontFamilyFallback: fontFamilyFallback,
          ),
  );
}

/// Shared widget-test harness mounting [EchoDeviceClassScope], [EchoStyleTokens]
/// via [buildEchoTestTheme] (`NoSplash.splashFactory`), and optional
/// [MediaQuery] / [Scaffold] wrappers.
class EchoTestApp extends StatelessWidget {
  const EchoTestApp({
    super.key,
    required this.deviceClass,
    required this.child,
    this.styleId = EchoStyleRegistry.defaultStyleId,
    this.brightness = Brightness.light,
    this.tokens,
    this.theme,
    this.platform,
    this.fontFamilyFallback,
    this.mediaQueryData,
    this.viewportSize,
    this.padding = EdgeInsets.zero,
    this.viewPadding,
    this.textScaler = TextScaler.noScaling,
    this.wrapInScaffold = true,
    this.navigatorObservers = const <NavigatorObserver>[],
    this.debugShowCheckedModeBanner = false,
  });

  final DeviceClass deviceClass;
  final Widget child;
  final String styleId;
  final Brightness brightness;
  final EchoStyleTokens? tokens;
  final ThemeData? theme;
  final TargetPlatform? platform;
  final List<String>? fontFamilyFallback;
  final MediaQueryData? mediaQueryData;
  final Size? viewportSize;
  final EdgeInsets padding;
  final EdgeInsets? viewPadding;
  final TextScaler textScaler;
  final bool wrapInScaffold;
  final List<NavigatorObserver> navigatorObservers;
  final bool debugShowCheckedModeBanner;

  bool get _hasMediaQueryOverrides =>
      mediaQueryData != null ||
      viewportSize != null ||
      padding != EdgeInsets.zero ||
      viewPadding != null ||
      textScaler != TextScaler.noScaling;

  @override
  Widget build(BuildContext context) {
    final resolvedTheme = theme ??
        buildEchoTestTheme(
          styleId: styleId,
          brightness: brightness,
          tokens: tokens,
          platform: platform ?? targetPlatformForHostOs(deviceClass.os),
          fontFamilyFallback: fontFamilyFallback,
        );

    return EchoDeviceClassScope(
      deviceClass: deviceClass,
      child: MaterialApp(
        debugShowCheckedModeBanner: debugShowCheckedModeBanner,
        theme: resolvedTheme,
        themeAnimationDuration: Duration.zero,
        navigatorObservers: navigatorObservers,
        builder: _hasMediaQueryOverrides
            ? (BuildContext context, Widget? navigatorChild) {
                final inherited =
                    MediaQuery.maybeOf(context) ?? const MediaQueryData();
                final effectiveData = mediaQueryData ??
                    inherited.copyWith(
                      size: viewportSize ?? inherited.size,
                      padding: padding,
                      viewPadding: viewPadding ?? padding,
                      textScaler: textScaler,
                    );
                return MediaQuery(
                  data: effectiveData,
                  child: navigatorChild ?? const SizedBox.shrink(),
                );
              }
            : null,
        home: wrapInScaffold ? Scaffold(body: child) : child,
      ),
    );
  }
}

/// Convenience helper returning an [EchoTestApp] for concise widget tests.
Widget wrapEchoTestApp({
  required DeviceClass deviceClass,
  required Widget child,
  String styleId = EchoStyleRegistry.defaultStyleId,
  Brightness brightness = Brightness.light,
  EchoStyleTokens? tokens,
  ThemeData? theme,
  TargetPlatform? platform,
  List<String>? fontFamilyFallback,
  MediaQueryData? mediaQueryData,
  Size? viewportSize,
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets? viewPadding,
  TextScaler textScaler = TextScaler.noScaling,
  bool wrapInScaffold = true,
  List<NavigatorObserver> navigatorObservers = const <NavigatorObserver>[],
}) {
  return EchoTestApp(
    deviceClass: deviceClass,
    styleId: styleId,
    brightness: brightness,
    tokens: tokens,
    theme: theme,
    platform: platform,
    fontFamilyFallback: fontFamilyFallback,
    mediaQueryData: mediaQueryData,
    viewportSize: viewportSize,
    padding: padding,
    viewPadding: viewPadding,
    textScaler: textScaler,
    wrapInScaffold: wrapInScaffold,
    navigatorObservers: navigatorObservers,
    child: child,
  );
}
