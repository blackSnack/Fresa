import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_settings_ports.dart';

void main() {
  late FakeSettingsPort settingsPort;

  setUp(() {
    settingsPort = FakeSettingsPort();
  });

  Widget buildSettings({
    required Key scopeKey,
    required LanguageResourcePackAvailability availability,
    ValueChanged<bool>? onBlindGlossChanged,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      key: scopeKey,
      overrides: <Override>[
        ...buildBaseSettingsOverrides(settingsPort: settingsPort),
        settingsBlindGlossPackAvailabilityProvider
            .overrideWithValue(availability),
        if (onBlindGlossChanged != null)
          settingsOnBlindGlossEnabledChangedProvider
              .overrideWithValue(onBlindGlossChanged),
      ],
      child: EchoDeviceClassScope(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: const Scaffold(body: SettingsView()),
        ),
      ),
    );
  }

  testWidgets(
      'disables blind-gloss switch with explicit reason for all unavailable states and never blocks Settings',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final cases = <(StudyLibraryId, ResourceUnavailableReason)>[
      (StudyLibraryId.en, ResourceUnavailableReason.packMissing),
      (StudyLibraryId.en, ResourceUnavailableReason.packUninstalled),
      (StudyLibraryId.en, ResourceUnavailableReason.integrityCheckFailed),
      (StudyLibraryId.es, ResourceUnavailableReason.unsupportedLanguage),
      (StudyLibraryId.ja, ResourceUnavailableReason.unsupportedLanguage),
      (StudyLibraryId.zh, ResourceUnavailableReason.unsupportedLanguage),
      (StudyLibraryId.ko, ResourceUnavailableReason.unsupportedLanguage),
    ];

    for (final (lang, reason) in cases) {
      await tester.pumpWidget(
        buildSettings(
          scopeKey: ValueKey<String>('s_${lang.value}_${reason.dbValue}'),
          availability: LanguageResourcePackAvailability.unavailable(
            studyLanguage: lang,
            reason: reason,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final switchFinder =
          find.byKey(const ValueKey<String>('settings_blind_show_gloss_switch'));
      await tester.ensureVisible(switchFinder);
      final tile = tester.widget<SwitchListTile>(switchFinder);
      expect(tile.onChanged, isNull, reason: '${lang.value}:${reason.dbValue}');
      expect(tile.value, isFalse, reason: '${lang.value}:${reason.dbValue}');

      final reasonFinder =
          find.byKey(const ValueKey<String>('settings_blind_show_gloss_reason'));
      expect(reasonFinder, findsOneWidget);
      expect(tester.widget<Text>(reasonFinder).data, contains('手动查词不受影响'));
    }
  });

  testWidgets('enables switch and forwards changes when pack is available',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final manifest = LanguageResourcePackManifest.create(
      studyLanguage: StudyLibraryId.en,
      packId: 'en-tier1',
      version: '1.0.0',
      glossLanguage: LanguageTag('zh-CN'),
      noticeSha256: 'a' * 64,
      fileSha256s: <String, String>{
        LanguageResourcePackManifest.filterDataFileName: 'b' * 64,
      },
      expandedBytes: 128,
    ).valueOrNull!;

    bool? observed;
    await tester.pumpWidget(
      buildSettings(
        scopeKey: const ValueKey<String>('s_available'),
        availability: LanguageResourcePackAvailability.available(
          manifest: manifest,
        ),
        onBlindGlossChanged: (value) => observed = value,
      ),
    );
    await tester.pumpAndSettle();

    final switchFinder =
        find.byKey(const ValueKey<String>('settings_blind_show_gloss_switch'));
    await tester.ensureVisible(switchFinder);
    final tile = tester.widget<SwitchListTile>(switchFinder);
    expect(tile.onChanged, isNotNull);
    expect(tile.value, isTrue);
    expect(
      find.byKey(const ValueKey<String>('settings_blind_show_gloss_reason')),
      findsNothing,
    );

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(observed, isFalse);
  });
}
