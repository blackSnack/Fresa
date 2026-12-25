import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_ports.dart';

void main() {
  Widget wrap({
    required FakeLibraryDataPort port,
    required Widget child,
    LanguagePackRegistry? registry,
    String langCode = 'ja',
    String? langName,
    String levelLabel = 'N5',
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      key: ValueKey<String>('lib_scope_${langCode}_${langName ?? 'auto'}'),
      overrides: <Override>[
        seedBundledDemoProvider.overrideWithValue(false),
        libraryDataPortProvider.overrideWithValue(port),
        languagePackRegistryProvider.overrideWithValue(
          registry ?? LanguagePackRegistry.defaults(),
        ),
        libraryActiveLanguageCodeProvider.overrideWith((_) => langCode),
        if (langName != null)
          libraryActiveLanguageNameProvider.overrideWith((_) => langName),
        libraryActiveLevelLabelProvider.overrideWith((_) => levelLabel),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  test('unbound port placeholders throw UnboundPortError (ADR-0007 Rule #11)',
      () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    for (final provider in <ProviderBase<Object?>>[
      libraryEventBusProvider,
      subtitlePayloadStoreProvider,
      libraryCasAssetStoreProvider,
      smartDeleteServiceProvider,
      smartDeletePortProviderInLibrary,
      librarySubtitleSnapshotPortProvider,
      libraryRepositoryProvider,
      libraryDataPortProvider,
      assetStringLoaderProvider,
      demoSeederProvider,
    ]) {
      expect(
        () => container.read(provider),
        throwsA(isA<UnboundPortError>()),
      );
    }
  });

  testWidgets(
      'LibraryHomeView displays active language/level badge and empty-library onboarding guidance without Drift',
      (tester) async {
    var importNavCount = 0;
    await tester.pumpWidget(
      wrap(
        port: FakeLibraryDataPort(),
        langCode: 'ja',
        levelLabel: 'N5',
        child: LibraryHomeView(
          onOpenMedia: (_) {},
          onNavigateImport: () => importNavCount++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('library_active_library_badge')),
      findsOneWidget,
    );
    expect(find.text('日语 · N5'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('library_empty_onboarding')),
      findsOneWidget,
    );
    expect(find.textContaining('视频、音频、剧集'), findsOneWidget);
    expect(find.textContaining('SMB'), findsOneWidget);

    await tester.tap(find.text('前往导入中心'));
    await tester.pump();
    expect(importNavCount, 1);

    await tester.enterText(
      find.byKey(const ValueKey<String>('library_search_input')),
      'missing',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('library_empty_onboarding')),
      findsNothing,
    );
    expect(find.text('当前筛选条件下暂无资源'), findsOneWidget);
  });

  testWidgets(
      'LibraryHomeView resolves synthetic 6th language pack (fr) via languagePackRegistryProvider',
      (tester) async {
    final frRegistry =
        LanguagePackRegistry.defaults().withPack(buildSyntheticFrenchPack());

    await tester.pumpWidget(
      wrap(
        port: FakeLibraryDataPort(),
        registry: frRegistry,
        langCode: 'fr',
        levelLabel: 'A1',
        child: LibraryHomeView(onOpenMedia: (_) {}),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('法语 · A1'), findsOneWidget);
    expect(find.text('当前法语学习语库暂无资源'), findsOneWidget);
  });

  testWidgets(
      'LibraryHomeView isolates custom groups across libraries and allows identical group names cross-library',
      (tester) async {
    final enPort = FakeLibraryDataPort(
      groups: const <LibraryCustomGroup>[
        LibraryCustomGroup(id: 'en_g1', title: '精听精选'),
      ],
    );
    final esPort = FakeLibraryDataPort(
      groups: const <LibraryCustomGroup>[
        LibraryCustomGroup(id: 'es_g1', title: '精听精选'),
      ],
    );

    await tester.pumpWidget(
      wrap(
        port: enPort,
        langCode: 'en',
        levelLabel: 'A1',
        child: LibraryHomeView(onOpenMedia: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('英语 · A1'), findsOneWidget);
    expect(find.text('精听精选'), findsOneWidget);

    await tester.pumpWidget(
      wrap(
        port: esPort,
        langCode: 'es',
        levelLabel: 'A1',
        child: LibraryHomeView(onOpenMedia: (_) {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('西班牙语 · A1'), findsOneWidget);
    expect(find.text('精听精选'), findsOneWidget);
  });

  testWidgets(
      'SmartDeleteDialog copy states removal affects only active library and never deletes original file',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildEchoTheme(
          EchoStyleRegistry.resolve(brightness: Brightness.light),
          Brightness.light,
        ),
        home: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showSmartDeleteDialog(
                  context,
                  title: 'Test Film',
                  impact: const SmartDeleteImpactVm(
                    clipCount: 1,
                    flashcardCount: 2,
                    dictationCount: 0,
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('仅从当前学习语库移除，不会删除设备上的原文件'), findsOneWidget);
    expect(find.text('仅移除原资源，保留学习记录'), findsOneWidget);
  });
}
