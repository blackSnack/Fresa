import 'package:core_style/core_style.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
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
