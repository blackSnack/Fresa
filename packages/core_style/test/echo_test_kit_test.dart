import 'dart:io';

import 'package:core_style/core_style.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/echo_core_style_test_kit.dart';

void main() {
  group('Shared NoSplash widget-test theme helper (#316)', () {
    testWidgets(
      'InkWell + EchoNavButton + EchoNavigationStack run with zero ink_sparkle.frag errors',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        var inkWellTaps = 0;
        var navButtonTaps = 0;
        ThemeData? capturedTheme;
        EchoStyleTokens? capturedTokens;

        await tester.pumpWidget(
          EchoTestApp(
            deviceClass: EchoTestDeviceClasses.iosPhonePortrait,
            child: EchoNavigationStack(
              pages: <EchoNavPage>[
                EchoNavPage(
                  key: const ValueKey<String>('root'),
                  name: '/root',
                  child: Builder(
                    builder: (BuildContext context) {
                      capturedTheme = Theme.of(context);
                      capturedTokens = EchoStyleTokens.of(context);
                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          EchoNavButton.back(
                            key: const ValueKey<String>('test_nav_btn'),
                            onPressed: () => navButtonTaps++,
                          ),
                          const SizedBox(height: 16),
                          Material(
                            color: capturedTokens!.bgSurface,
                            borderRadius: BorderRadius.circular(
                              capturedTokens!.controlRadius,
                            ),
                            child: InkWell(
                              key: const ValueKey<String>('test_inkwell'),
                              onTap: () => inkWellTaps++,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 12,
                                ),
                                child: Text('TAP_INKWELL'),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(capturedTheme, isNotNull);
        expect(capturedTheme!.splashFactory, NoSplash.splashFactory);
        expect(capturedTheme!.platform, TargetPlatform.iOS);
        expect(capturedTokens, isNotNull);
        expect(capturedTokens!.styleId, EchoStyleRegistry.defaultStyleId);

        await tester.tap(find.byKey(const ValueKey<String>('test_inkwell')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('test_nav_btn')));
        await tester.pumpAndSettle();

        expect(inkWellTaps, 1);
        expect(navButtonTaps, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'wrapEchoTestApp resolves all style presets and light/dark brightness with explicit DeviceClass',
      (tester) async {
        for (final preset in EchoStyleRegistry.presets) {
          for (final brightness in Brightness.values) {
            EchoStyleTokens? resolved;
            TargetPlatform? platform;
            await tester.pumpWidget(
              wrapEchoTestApp(
                deviceClass: EchoTestDeviceClasses.windowsDesktop,
                styleId: preset.id,
                brightness: brightness,
                child: Builder(
                  builder: (BuildContext context) {
                    resolved = EchoStyleTokens.of(context);
                    platform = Theme.of(context).platform;
                    expect(
                      EchoDeviceClassScope.of(context),
                      EchoTestDeviceClasses.windowsDesktop,
                    );
                    expect(
                      Theme.of(context).splashFactory,
                      NoSplash.splashFactory,
                    );
                    return Text('${preset.id}:${brightness.name}');
                  },
                ),
              ),
            );
            await tester.pump();
            expect(resolved?.styleId, preset.id);
            expect(platform, TargetPlatform.windows);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );
  });

  group('Portable screenshot font loader helper (#316)', () {
    test(
      'emits explicit missing-font diagnostics when no fonts exist in minimal environment',
      () async {
        final emptyDir =
            Directory.systemTemp.createTempSync('echo_empty_fonts_test_');
        addTearDown(() => emptyDir.deleteSync(recursive: true));

        final emitted = <String>[];
        final registered = <String, List<String>>{};

        final result = await loadEchoScreenshotFonts(
          fontSearchRoots: <String>[emptyDir.path],
          resolvedExecutablePath: emptyDir.path,
          environment: const <String, String>{},
          includeSystemFontRoots: false,
          includeEnvironmentDiscovery: false,
          onDiagnostic: emitted.add,
          fontFamilyRegister: (String family, List<File> files) async {
            registered[family] =
                files.map((File f) => f.path).toList(growable: false);
          },
        );

        expect(result.hasCjkFont, isFalse);
        expect(result.hasLatinFont, isFalse);
        expect(result.hasMonoFont, isFalse);
        expect(result.hasMaterialIconsFont, isFalse);
        expect(result.isComplete, isFalse);
        expect(registered, isEmpty);
        expect(result.diagnostics.length, 4);
        expect(emitted, equals(result.diagnostics));
        expect(
          result.diagnostics.any((String msg) => msg.contains('Missing CJK')),
          isTrue,
        );
        expect(
          result.diagnostics
              .any((String msg) => msg.contains('Missing MaterialIcons')),
          isTrue,
        );
      },
    );

    test(
      'discovers Flutter MaterialIcons portably by walking ancestors of resolvedExecutable',
      () {
        final fakeSdk =
            Directory.systemTemp.createTempSync('echo_fake_flutter_sdk_');
        addTearDown(() => fakeSdk.deleteSync(recursive: true));

        final sep = Platform.pathSeparator;
        final materialFont = File(
          '${fakeSdk.path}${sep}bin${sep}cache${sep}artifacts${sep}material_fonts${sep}materialicons-regular.otf',
        );
        materialFont.parent.createSync(recursive: true);
        materialFont.writeAsBytesSync(const <int>[0, 1, 2, 3]);

        final fakeDart = File(
          '${fakeSdk.path}${sep}bin${sep}cache${sep}dart-sdk${sep}bin${sep}dart',
        );
        fakeDart.parent.createSync(recursive: true);
        fakeDart.writeAsBytesSync(const <int>[0]);

        final discovered = discoverFlutterMaterialIconsFont(
          resolvedExecutablePath: fakeDart.path,
          environment: const <String, String>{},
          includeEnvironmentDiscovery: false,
        );

        expect(discovered, isNotNull);
        expect(File(discovered!).existsSync(), isTrue);
        expect(
          discovered.toLowerCase(),
          endsWith('materialicons-regular.otf'),
        );
      },
    );

    test(
      'prefers standalone CJK TTF/OTF over TTC collections when both are present',
      () async {
        final fontDir =
            Directory.systemTemp.createTempSync('echo_font_priority_test_');
        addTearDown(() => fontDir.deleteSync(recursive: true));

        final sep = Platform.pathSeparator;
        File('${fontDir.path}${sep}msyh.ttc').writeAsBytesSync(const <int>[1]);
        final dengFile = File('${fontDir.path}${sep}Deng.ttf')
          ..writeAsBytesSync(const <int>[2]);
        final latinFile = File('${fontDir.path}${sep}segoeui.ttf')
          ..writeAsBytesSync(const <int>[3]);
        final monoFile = File('${fontDir.path}${sep}consola.ttf')
          ..writeAsBytesSync(const <int>[4]);
        final iconsFile = File('${fontDir.path}${sep}materialicons-regular.otf')
          ..writeAsBytesSync(const <int>[5]);

        final registered = <String, List<String>>{};
        final diagnostics = <String>[];

        final result = await loadEchoScreenshotFonts(
          fontSearchRoots: <String>[fontDir.path],
          materialIconsFontPath: iconsFile.path,
          resolvedExecutablePath: fontDir.path,
          environment: const <String, String>{},
          includeSystemFontRoots: false,
          includeEnvironmentDiscovery: false,
          onDiagnostic: diagnostics.add,
          fontFamilyRegister: (String family, List<File> files) async {
            registered[family] =
                files.map((File f) => f.path).toList(growable: false);
          },
        );

        expect(result.isComplete, isTrue);
        expect(diagnostics, isEmpty);
        expect(result.cjkFontPath, dengFile.path);
        expect(result.latinFontPath, latinFile.path);
        expect(result.monoFontPath, monoFile.path);
        expect(result.materialIconsFontPath, iconsFile.path);
        expect(registered['Inter'], <String>[latinFile.path, dengFile.path]);
        expect(registered['SF Mono'], <String>[monoFile.path, dengFile.path]);
        expect(registered['Microsoft YaHei UI'], <String>[dengFile.path]);
        expect(registered['MaterialIcons'], <String>[iconsFile.path]);
      },
    );

    testWidgets(
      'standalone widget screenshot loads CJK + MaterialIcons and renders a valid PNG',
      (tester) async {
        late EchoScreenshotFontLoadResult fontResult;
        await tester.runAsync(() async {
          fontResult = await loadEchoScreenshotFonts();
        });

        expect(
          fontResult.hasMaterialIconsFont,
          isTrue,
          reason:
              'Flutter SDK MaterialIcons font should be discovered portably. '
              'Diagnostics: ${fontResult.diagnostics}',
        );
        if (Platform.isWindows) {
          expect(
            fontResult.hasCjkFont,
            isTrue,
            reason:
                'Windows host should resolve a standalone CJK font. '
                'Diagnostics: ${fontResult.diagnostics}',
          );
          expect(fontResult.hasLatinFont, isTrue);
          expect(fontResult.hasMonoFont, isTrue);
          expect(fontResult.diagnostics, isEmpty);
        } else if (!fontResult.hasCjkFont) {
          expect(
            fontResult.diagnostics
                .any((String msg) => msg.contains('Missing CJK')),
            isTrue,
          );
        }

        const size = Size(480, 260);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          EchoTestApp(
            deviceClass: EchoTestDeviceClasses.windowsDesktop,
            viewportSize: size,
            child: RepaintBoundary(
              key: boundaryKey,
              child: Builder(
                builder: (BuildContext context) {
                  final tokens = EchoStyleTokens.of(context);
                  return Container(
                    color: tokens.bgCanvas,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        EchoPageHeader(
                          title: '纸墨钴蓝 · 任务中心',
                          onBack: () {},
                          trailing: Icon(
                            Icons.subtitles_outlined,
                            color: tokens.accentPrimary,
                            size: 20,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Echo Speak 精听与闪卡 · Bilingual Subtitle Sample',
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontFamily: tokens.uiFontFamily,
                            fontFamilyFallback: tokens.uiFontFamilyFallback,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.play_arrow_rounded,
                              color: tokens.accentPrimary,
                              size: 22,
                            ),
                            const SizedBox(width: 8),
                            Icon(
                              Icons.bookmark_border,
                              color: tokens.accentAcoustic,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              '00:12 / 18:04',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontFamily: tokens.monoFontFamily,
                                fontFamilyFallback:
                                    tokens.monoFontFamilyFallback,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final screenshotDir =
            Platform.environment['ECHO_CORE_STYLE_SCREENSHOT_DIR'];
        final outPath = (screenshotDir != null && screenshotDir.isNotEmpty)
            ? '$screenshotDir${Platform.pathSeparator}core_style_test_kit_demo.png'
            : null;
        final pngBytes = await captureBoundaryPng(
          tester,
          boundaryKey,
          pixelRatio: 2.0,
          outputPath: outPath,
        );

        // Verify valid PNG magic header and substantial rendered content.
        expect(pngBytes.length, greaterThan(1024));
        expect(
          pngBytes.sublist(0, 8),
          equals(const <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        );
        expect(tester.takeException(), isNull);
      },
    );
  });
}
