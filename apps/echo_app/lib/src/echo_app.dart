import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import 'device_identity_source.dart';
import 'echo_shell.dart';
import 'providers.dart';

/// Root Echo Speak application widget wired to Riverpod providers and ARB l10n.
class EchoApp extends ConsumerWidget {
  const EchoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final styleId = ref.watch(styleIdProvider);
    final locale = ref.watch(localeProvider);
    final onboardingDone = ref.watch(onboardingCompletedProvider);
    final hostOs = ref.watch(hostOperatingSystemProvider);
    final hostFormFactor = ref.watch(hostDeviceFormFactorProvider);
    final debugOverride =
        kDebugMode ? ref.watch(settingsDebugDevicePreviewProvider) : null;

    final lightTokens = EchoStyleRegistry.resolve(
      styleId: styleId,
      brightness: Brightness.light,
    );
    final darkTokens = EchoStyleRegistry.resolve(
      styleId: styleId,
      brightness: Brightness.dark,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Echo Speak',
      locale: locale,
      supportedLocales: const <Locale>[
        Locale('zh'),
        Locale('en'),
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: themeMode,
      theme: buildEchoTheme(lightTokens, Brightness.light),
      darkTheme: buildEchoTheme(darkTokens, Brightness.dark),
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        final mediaQuery = MediaQuery.of(context);
        final hostOrientation =
            mediaQuery.orientation == Orientation.landscape
                ? ScreenOrientation.landscape
                : ScreenOrientation.portrait;
        final effectiveDevice = resolveEffectiveDeviceClass(
          os: hostOs,
          formFactor: hostFormFactor,
          orientation: hostOrientation,
          debugOverride: debugOverride,
        );
        final debugViewport = kDebugMode ? debugOverride?.viewportSize : null;
        if (kDebugMode && debugViewport != null) {
          final frameTokens = Theme.of(context).brightness == Brightness.dark
              ? darkTokens
              : lightTokens;
          return ColoredBox(
            color: frameTokens.bgCanvas,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                  key: const ValueKey<String>('echo_debug_viewport_frame'),
                  width: debugViewport.width,
                  height: debugViewport.height,
                  child: ClipRect(
                    child: MediaQuery(
                      data: mediaQuery.copyWith(size: debugViewport),
                      child: EchoDeviceClassScope(
                        deviceClass: effectiveDevice,
                        child: content,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return EchoDeviceClassScope(
          deviceClass: effectiveDevice,
          child: content,
        );
      },
      home: onboardingDone
          ? const EchoShell()
          : Scaffold(
              body: OnboardingFlowView(
                onFinished: () =>
                    ref.read(onboardingCompletedProvider.notifier).state = true,
              ),
            ),
    );
  }
}
