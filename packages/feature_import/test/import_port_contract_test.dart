import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_import_ports.dart';

void main() {
  Widget wrap({
    required FakeImportDataPort port,
    required Widget child,
    LanguagePackRegistry? registry,
    String langCode = 'es',
    String? langName,
    LocalMediaPicker? mediaPicker,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        importDataPortProvider.overrideWithValue(port),
        remoteConnectionStoreProvider.overrideWithValue(
          FakeRemoteConnectionStore(),
        ),
        languagePackRegistryProvider.overrideWithValue(
          registry ?? LanguagePackRegistry.defaults(),
        ),
        importActiveLanguageCodeProvider.overrideWith((_) => langCode),
        if (langName != null)
          importActiveLanguageNameProvider.overrideWith((_) => langName),
        if (mediaPicker != null)
          localMediaPickerProvider.overrideWithValue(mediaPicker),
      ],
      child: EchoDeviceClassScope(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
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
      importEventBusProvider,
      securityBookmarkServiceProvider,
      importCasAssetStoreProvider,
      importMediaMetadataProbeProvider,
      importRepositoryProvider,
      importDataPortProvider,
      remoteConnectionStoreProvider,
      remoteConnectionRepositoryProvider,
      podcastLibraryStoreProvider,
      vfsAdapterFactoryProvider,
      streamUrlValidatorProvider,
      rssFeedClientProvider,
    ]) {
      expect(
        () => container.read(provider),
        throwsA(isA<UnboundPortError>()),
      );
    }
  });

  testWidgets(
      'ImportCenterView displays target library header without redundant shared-source notice, zero language badges/NAS, and single top toast without Drift or persistent report card',
      (tester) async {
    final port = FakeImportDataPort()
      ..nextBatchResult = const SingleBatchImportResult(
        importedMediaIds: <String>['m1', 'm2'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 1,
        matchPreviews: <ImportTrackMatchPreview>[
          ImportTrackMatchPreview(
            mediaTitle: 'Madrid',
            selectedAudioLabel: 'Español (默认匹配)',
            audioMatchedLanguage: true,
            primarySubtitleLabel: 'Madrid.es.srt',
            primarySubtitleLanguageCode: 'es',
            primarySubtitleMatched: true,
          ),
          ImportTrackMatchPreview(
            mediaTitle: 'SidecarUnd',
            selectedAudioLabel: '默认音轨（未检测到语种元数据）',
            audioMatchedLanguage: false,
            primarySubtitleLabel: 'SidecarUnd.srt',
            primarySubtitleLanguageCode: 'und',
            primarySubtitleMatched: false,
          ),
          ImportTrackMatchPreview(
            mediaTitle: 'Unlabeled',
            selectedAudioLabel: '默认音轨（未检测到语种元数据）',
            audioMatchedLanguage: false,
          ),
        ],
      );

    await tester.pumpWidget(
      wrap(
        port: port,
        langCode: 'es',
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            const PickedLocalFiles(
          filePaths: <String>['/v/Madrid.mp4', '/v/Unlabeled.mp4'],
        ),
        child: const ImportCenterView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('导入到：西班牙语学习语库'), findsOneWidget);
    expect(find.text('来源配置全局共享，导入内容仅加入当前学习语库'), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('import_target_library_hint')),
      findsNothing,
    );

    for (final label in const <String>[
      '导入视频',
      '导入音频',
      '导入剧集',
      'SMB',
      'WebDAV',
      'RSS 播客',
      '在线视频链接',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      final value = text.data ?? text.textSpan?.toPlainText() ?? '';
      expect(value.toUpperCase(), isNot(contains('NAS')));
    }

    await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(port.lastTargetLanguageCode, 'es');
    expect(
      find.byKey(const ValueKey<String>('import_match_preview_card')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey<String>('import_status_banner')),
      findsNothing,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(
      find.byKey(const ValueKey<String>('echo_overlay_toast')),
      findsOneWidget,
    );
    expect(find.text('已导入 2 个媒体，1 条字幕语种未匹配'), findsOneWidget);
    expect(find.textContaining('自动绑定'), findsNothing);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(
      find.byKey(const ValueKey<String>('echo_overlay_toast')),
      findsNothing,
    );
  });

  testWidgets(
      'ImportCenterView and NewSeriesConfirmView support synthetic 6th language pack (fr) via languagePackRegistryProvider',
      (tester) async {
    final frRegistry =
        LanguagePackRegistry.defaults().withPack(buildSyntheticFrenchPack());
    final port = FakeImportDataPort();

    await tester.pumpWidget(
      wrap(
        port: port,
        registry: frRegistry,
        langCode: 'fr',
        child: const ImportCenterView(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('导入到：法语学习语库'), findsOneWidget);

    await tester.pumpWidget(
      wrap(
        port: port,
        registry: frRegistry,
        langCode: 'fr',
        child: NewSeriesConfirmView(
          initialTitle: 'Paris Stories',
          initialEpisodes: const <SeriesEpisodeDraftVm>[
            SeriesEpisodeDraftVm(
              filePath: '/fr/ep1.mp4',
              title: 'Ep1',
              mediaType: 'video',
              sidecarSubtitlePath: '/fr/ep1.fr.srt',
            ),
            SeriesEpisodeDraftVm(
              filePath: '/fr/ep2.mp4',
              title: 'Ep2',
              mediaType: 'video',
              sidecarSubtitlePath: '/fr/ep2.en.srt',
            ),
          ],
          onCancel: () {},
          onCreated: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('主字幕已匹配（fr）'), findsOneWidget);
    expect(find.textContaining('外挂字幕语种未匹配，稍后可确认或添加'), findsOneWidget);
  });

  testWidgets(
      'NewSeriesConfirmView allows same name as podcast, blocks duplicate series name, and shows subtitle auto-match status',
      (tester) async {
    final port = FakeImportDataPort()
      ..seedContainer(id: 'pod_1', kind: 'podcast', title: 'Daily Talk')
      ..seedContainer(id: 'ser_1', kind: 'series', title: 'Existing Drama');

    await tester.pumpWidget(
      wrap(
        port: port,
        langCode: 'ja',
        child: NewSeriesConfirmView(
          initialTitle: 'Daily Talk',
          initialEpisodes: const <SeriesEpisodeDraftVm>[
            SeriesEpisodeDraftVm(
              filePath: '/a/ep1.mp4',
              title: 'Ep1',
              mediaType: 'video',
              sidecarSubtitlePath: '/a/ep1.ja.srt',
            ),
            SeriesEpisodeDraftVm(
              filePath: '/a/ep2.mp4',
              title: 'Ep2',
              mediaType: 'video',
            ),
          ],
          onCancel: () {},
          onCreated: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('series_duplicate_error')),
      findsNothing,
    );
    expect(find.textContaining('主字幕已匹配（ja）'), findsOneWidget);
    expect(find.textContaining('主字幕未匹配（稍后可添加）'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey<String>('series_title_input')),
      'Existing Drama',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey<String>('series_duplicate_error')),
      findsOneWidget,
    );
    expect(find.text('已存在同名剧集，请修改名称'), findsOneWidget);
  });
}
