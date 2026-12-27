import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_import_ports.dart';

void main() {
  const desktopDevice = DeviceClass(
    os: HostOperatingSystem.windows,
    formFactor: DeviceFormFactor.desktop,
    orientation: ScreenOrientation.landscape,
  );

  final overlayToastFinder =
      find.byKey(const ValueKey<String>('echo_overlay_toast'));
  final overlayToastCloseFinder =
      find.byKey(const ValueKey<String>('echo_overlay_toast_close'));
  final legacyBannerFinder =
      find.byKey(const ValueKey<String>('import_status_banner'));
  final legacyPreviewCardFinder =
      find.byKey(const ValueKey<String>('import_match_preview_card'));

  Widget buildHarness({
    required ImportDataPort port,
    required FakeRemoteConnectionStore connStore,
    LocalMediaPicker? mediaPicker,
    LocalFolderPicker? folderPicker,
    VfsAdapterFactory? vfsFactory,
    StreamUrlValidator? streamValidator,
    RssFeedClient? rssClient,
    EchoStyleTokens? tokens,
    Brightness brightness = Brightness.light,
    DeviceClass deviceClass = desktopDevice,
    ProviderContainer? container,
  }) {
    final resolvedTokens =
        tokens ?? EchoStyleRegistry.resolve(brightness: brightness);
    final app = EchoDeviceClassScope(
      deviceClass: deviceClass,
      child: MaterialApp(
        key: UniqueKey(),
        theme: buildEchoTheme(resolvedTokens, brightness),
        home: const Scaffold(body: ImportCenterView()),
      ),
    );
    if (container != null) {
      return UncontrolledProviderScope(container: container, child: app);
    }
    return ProviderScope(
      overrides: <Override>[
        importDataPortProvider.overrideWithValue(port),
        remoteConnectionStoreProvider.overrideWithValue(connStore),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        if (mediaPicker != null)
          localMediaPickerProvider.overrideWithValue(mediaPicker),
        if (folderPicker != null)
          localFolderPickerProvider.overrideWithValue(folderPicker),
        if (vfsFactory != null)
          vfsAdapterFactoryProvider.overrideWithValue(vfsFactory),
        if (streamValidator != null)
          streamUrlValidatorProvider.overrideWithValue(streamValidator),
        if (rssClient != null)
          rssFeedClientProvider.overrideWithValue(rssClient),
      ],
      child: app,
    );
  }

  void expectSingleTopToastOnly() {
    expect(overlayToastFinder, findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(legacyBannerFinder, findsNothing);
    expect(legacyPreviewCardFinder, findsNothing);
  }

  testWidgets(
      '#224 single local video with matched subtitle shows one non-displacing top toast, auto-dismisses, and keeps layout fixed',
      (tester) async {
    final port = FakeImportDataPort()
      ..nextBatchResult = const SingleBatchImportResult(
        importedMediaIds: <String>['m1'],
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
        ],
      );
    final connStore = FakeRemoteConnectionStore();

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            const PickedLocalFiles(
          filePaths: <String>['/v/Madrid.mp4', '/v/Madrid.es.srt'],
        ),
      ),
    );
    await tester.pumpAndSettle();

    final videoCardFinder =
        find.byKey(const ValueKey<String>('import_video_card'));
    final beforeTopLeft = tester.getTopLeft(videoCardFinder);

    await tester.tap(videoCardFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expectSingleTopToastOnly();
    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    expect(find.text('已导入「Madrid」'), findsOneWidget);
    expect(find.textContaining('Madrid.es.srt'), findsNothing);
    expect(find.textContaining('主字幕'), findsNothing);
    expect(find.textContaining('自动绑定'), findsNothing);
    expect(tester.getTopLeft(videoCardFinder), beforeTopLeft);

    // Dismissing manually restores clean view with zero layout shift.
    await tester.tap(overlayToastCloseFinder);
    await tester.pump();
    expect(overlayToastFinder, findsNothing);
    expect(tester.getTopLeft(videoCardFinder), beforeTopLeft);

    // Re-import auto-dismisses after 4 seconds for success tone; tapping
    // another card while the toast is visible remains unblocked.
    await tester.tap(videoCardFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expectSingleTopToastOnly();
    expect(tester.getTopLeft(videoCardFinder), beforeTopLeft);

    final audioCardFinder =
        find.byKey(const ValueKey<String>('import_audio_card'));
    await tester.tap(audioCardFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expectSingleTopToastOnly();

    await tester.pump(const Duration(seconds: 4));
    expect(overlayToastFinder, findsNothing);
    expect(tester.getTopLeft(videoCardFinder), beforeTopLeft);
  });

  testWidgets(
      '#224 single local audio without subtitle uses success tone and stays non-displacing',
      (tester) async {
    final port = FakeImportDataPort()
      ..nextBatchResult = const SingleBatchImportResult(
        importedMediaIds: <String>['a1'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 0,
        matchPreviews: <ImportTrackMatchPreview>[
          ImportTrackMatchPreview(
            mediaTitle: 'PodcastEp1',
            selectedAudioLabel: '默认音轨（未检测到语种元数据）',
            audioMatchedLanguage: false,
          ),
        ],
      );
    final connStore = FakeRemoteConnectionStore();

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            const PickedLocalFiles(filePaths: <String>['/a/PodcastEp1.mp3']),
      ),
    );
    await tester.pumpAndSettle();

    final audioCardFinder =
        find.byKey(const ValueKey<String>('import_audio_card'));
    final beforeTopLeft = tester.getTopLeft(audioCardFinder);

    await tester.tap(audioCardFinder);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expectSingleTopToastOnly();
    expect(find.text('已导入「PodcastEp1」'), findsOneWidget);
    expect(find.textContaining('暂未匹配字幕'), findsNothing);
    expect(tester.getTopLeft(audioCardFinder), beforeTopLeft);

    await tester.pump(const Duration(seconds: 4));
    expect(overlayToastFinder, findsNothing);
  });

  testWidgets(
      '#224 single video with unmatched-language subtitle shows warning tone and 5s duration',
      (tester) async {
    final port = FakeImportDataPort()
      ..nextBatchResult = const SingleBatchImportResult(
        importedMediaIds: <String>['m2'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 1,
        matchPreviews: <ImportTrackMatchPreview>[
          ImportTrackMatchPreview(
            mediaTitle: 'SidecarUnd',
            selectedAudioLabel: '默认音轨（未检测到语种元数据）',
            audioMatchedLanguage: false,
            primarySubtitleLabel: 'SidecarUnd.srt',
            primarySubtitleLanguageCode: 'und',
            primarySubtitleMatched: false,
          ),
        ],
      );
    final connStore = FakeRemoteConnectionStore();

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            const PickedLocalFiles(
          filePaths: <String>['/v/SidecarUnd.mp4', '/v/SidecarUnd.srt'],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expectSingleTopToastOnly();
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.textContaining('SidecarUnd'), findsOneWidget);
    expect(find.textContaining('语种未匹配'), findsOneWidget);

    await tester.pump(const Duration(seconds: 4));
    expect(overlayToastFinder, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(overlayToastFinder, findsNothing);
  });

  testWidgets(
      '#224 partial success, all duplicate, unrecognized format, and error each show one accurate toast without faking success',
      (tester) async {
    var callIndex = 0;
    final port = _ScriptedImportDataPort((_) async {
      callIndex++;
      return switch (callIndex) {
        1 => const Ok<SingleBatchImportResult, EchoError>(
            SingleBatchImportResult(
              importedMediaIds: <String>['m1'],
              duplicatePaths: <String>['/v/dup.mp4'],
              autoBoundSubtitleCount: 1,
              matchPreviews: <ImportTrackMatchPreview>[
                ImportTrackMatchPreview(
                  mediaTitle: 'Fresh',
                  selectedAudioLabel: '默认音轨（未检测到语种元数据）',
                  audioMatchedLanguage: false,
                  primarySubtitleLabel: 'Fresh.en.srt',
                  primarySubtitleLanguageCode: 'en',
                  primarySubtitleMatched: true,
                ),
              ],
            ),
          ),
        2 => const Ok<SingleBatchImportResult, EchoError>(
            SingleBatchImportResult(
              importedMediaIds: <String>[],
              duplicatePaths: <String>['/v/dup.mp4'],
            ),
          ),
        3 => const Ok<SingleBatchImportResult, EchoError>(
            SingleBatchImportResult(
              importedMediaIds: <String>[],
              duplicatePaths: <String>[],
            ),
          ),
        _ => const Err<SingleBatchImportResult, EchoError>(
            EchoError(
              code: EchoErrorCode.storageError,
              message: '磁盘空间不足，请清理后重试',
            ),
          ),
      };
    });
    final connStore = FakeRemoteConnectionStore();

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            const PickedLocalFiles(filePaths: <String>['/v/any.mp4']),
      ),
    );
    await tester.pumpAndSettle();

    final videoCard = find.byKey(const ValueKey<String>('import_video_card'));

    // 1. Partial success (1 imported, 1 duplicate)
    await tester.tap(videoCard);
    await tester.pump();
    expectSingleTopToastOnly();
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.textContaining('已导入 1 个媒体'), findsOneWidget);
    expect(find.textContaining('自动绑定'), findsNothing);
    expect(find.textContaining('跳过 1 个重复'), findsOneWidget);

    // 2. All duplicates — replaces prior toast, does not claim success
    await tester.tap(videoCard);
    await tester.pump();
    expectSingleTopToastOnly();
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(find.textContaining('跳过 1 个重复'), findsOneWidget);
    expect(find.textContaining('已导入'), findsNothing);

    // 3. Unrecognized format — error toast
    await tester.tap(videoCard);
    await tester.pump();
    expectSingleTopToastOnly();
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(find.textContaining('未识别到受支持的媒体文件格式'), findsOneWidget);
    expect(find.textContaining('已导入'), findsNothing);

    // 4. Storage error — error toast with actionable reason
    await tester.tap(videoCard);
    await tester.pump();
    expectSingleTopToastOnly();
    expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    expect(find.textContaining('磁盘空间不足，请清理后重试'), findsOneWidget);

    await tester.pump(const Duration(seconds: 5));
    expect(overlayToastFinder, findsNothing);
  });

  testWidgets('#224 cancelling picker shows zero toast, snackbar, or banner',
      (tester) async {
    final port = FakeImportDataPort();
    final connStore = FakeRemoteConnectionStore();

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            null,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
    await tester.pumpAndSettle();

    expect(overlayToastFinder, findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(legacyBannerFinder, findsNothing);
    expect(legacyPreviewCardFinder, findsNothing);
  });

  testWidgets(
      '#224 switching study library dismisses active toast and suppresses stale in-flight import toast',
      (tester) async {
    final completer = Completer<Result<SingleBatchImportResult, EchoError>>();
    var callCount = 0;
    final port = _ScriptedImportDataPort((_) {
      callCount++;
      if (callCount == 1) {
        return Future<Result<SingleBatchImportResult, EchoError>>.value(
          const Ok<SingleBatchImportResult, EchoError>(
            SingleBatchImportResult(
              importedMediaIds: <String>['m1'],
              duplicatePaths: <String>[],
              autoBoundSubtitleCount: 1,
              matchPreviews: <ImportTrackMatchPreview>[
                ImportTrackMatchPreview(
                  mediaTitle: 'EnVideo',
                  selectedAudioLabel: 'English',
                  audioMatchedLanguage: true,
                  primarySubtitleLabel: 'EnVideo.en.srt',
                  primarySubtitleLanguageCode: 'en',
                  primarySubtitleMatched: true,
                ),
              ],
            ),
          ),
        );
      }
      return completer.future;
    });
    final connStore = FakeRemoteConnectionStore();
    final container = ProviderContainer(
      overrides: <Override>[
        importDataPortProvider.overrideWithValue(port),
        remoteConnectionStoreProvider.overrideWithValue(connStore),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        localMediaPickerProvider.overrideWithValue(
          ({required mediaType, required allowMultiple}) async =>
              const PickedLocalFiles(filePaths: <String>['/v/EnVideo.mp4']),
        ),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        container: container,
      ),
    );
    await tester.pumpAndSettle();

    // First import shows toast in EN library.
    await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
    await tester.pump();
    expectSingleTopToastOnly();

    // Switching EN -> ZH clears the lingering toast immediately.
    container.read(importActiveLanguageCodeProvider.notifier).state = 'zh';
    await tester.pump();
    expect(overlayToastFinder, findsNothing);

    // Start in-flight import in ZH, switch to JA before completion.
    await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
    await tester.pump();
    container.read(importActiveLanguageCodeProvider.notifier).state = 'ja';
    await tester.pump();

    completer.complete(
      const Ok<SingleBatchImportResult, EchoError>(
        SingleBatchImportResult(
          importedMediaIds: <String>['m2'],
          duplicatePaths: <String>[],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(overlayToastFinder, findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(legacyBannerFinder, findsNothing);
    expect(legacyPreviewCardFinder, findsNothing);
  });

  testWidgets(
      '#224 remote single import keeps one specific filename toast without overwriting or duplicating via SnackBar/banner',
      (tester) async {
    final connStore = FakeRemoteConnectionStore();
    final port = FakeImportDataPort(connections: connStore);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    connStore.seed(
      VfsConnectionConfig(
        id: 'wd_1',
        protocol: VfsProtocol.webdav,
        name: 'Office WebDAV',
        endpointUrl: 'https://dav.example.com/dav',
        lastBrowseDir: '/',
        updatedAt: now,
      ),
    );

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        vfsFactory: (config, creds) => _SingleFileWebDavAdapter(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('import_webdav_card')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('remote_conn_open_wd_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('remote_entry_Clip.mp4')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expectSingleTopToastOnly();
    expect(
      find.descendant(
        of: overlayToastFinder,
        matching: find.text('已导入「Clip.mp4」'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('已绑定'), findsNothing);
    expect(find.textContaining('已从远程目录导入媒体至资料库'), findsNothing);

    // Navigating back out of RemoteBrowserView clears its own toast.
    await tester.tap(find.byKey(const ValueKey<String>('remote_browser_back_btn')));
    await tester.pump();
    expect(overlayToastFinder, findsNothing);
  });

  testWidgets(
      '#224 entering remote subview clears active import toast immediately',
      (tester) async {
    final port = FakeImportDataPort()
      ..nextBatchResult = const SingleBatchImportResult(
        importedMediaIds: <String>['m1'],
        duplicatePaths: <String>[],
      );
    final connStore = FakeRemoteConnectionStore();

    await tester.pumpWidget(
      buildHarness(
        port: port,
        connStore: connStore,
        vfsFactory: (config, creds) => _SingleFileWebDavAdapter(),
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            const PickedLocalFiles(filePaths: <String>['/v/One.mp4']),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('import_video_card')));
    await tester.pump();
    expectSingleTopToastOnly();

    await tester.tap(find.byKey(const ValueKey<String>('import_smb_card')));
    await tester.pump();
    expect(overlayToastFinder, findsNothing);
  });

  test('#224 buildAppendEpisodesToast classifies success, partial, duplicate-only, and noop accurately',
      () {
    final addedAll = buildAppendEpisodesToast(
      title: 'Friends',
      result: const AppendEpisodesResultVm(
        addedCount: 3,
        skippedDuplicateCount: 0,
      ),
    );
    expect(addedAll.tone, EchoToastTone.success);
    expect(addedAll.message, '已向「Friends」新增 3 集');

    final partial = buildAppendEpisodesToast(
      title: 'Friends',
      result: const AppendEpisodesResultVm(
        addedCount: 2,
        skippedDuplicateCount: 1,
      ),
    );
    expect(partial.tone, EchoToastTone.warning);
    expect(partial.message, '已向「Friends」新增 2 集（跳过 1 个重复）');

    final allDup = buildAppendEpisodesToast(
      title: 'Friends',
      result: const AppendEpisodesResultVm(
        addedCount: 0,
        skippedDuplicateCount: 2,
      ),
    );
    expect(allDup.tone, EchoToastTone.warning);
    expect(allDup.message, '「Friends」未新增分集，跳过 2 个已存在分集');

    final noop = buildAppendEpisodesToast(
      title: 'Friends',
      result: const AppendEpisodesResultVm(
        addedCount: 0,
        skippedDuplicateCount: 0,
      ),
    );
    expect(noop.tone, EchoToastTone.warning);
    expect(noop.message, '「Friends」未新增分集');
  });

  testWidgets(
      '#224 top overlay toast renders cleanly across 3 skins, both brightnesses, and phone/iPad/desktop viewports with zero layout shift',
      (tester) async {
    final cases = <({
      Size size,
      DeviceClass device,
      EchoStyleTokens tokens,
      Brightness brightness,
    })>[
      (
        size: const Size(1280, 720),
        device: desktopDevice,
        tokens: EchoStyleRegistry.cobaltLight,
        brightness: Brightness.light,
      ),
      (
        size: const Size(768, 1024),
        device: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
        tokens: EchoStyleRegistry.kyotoDark,
        brightness: Brightness.dark,
      ),
      (
        size: const Size(390, 844),
        device: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        tokens: EchoStyleRegistry.braunLight,
        brightness: Brightness.light,
      ),
      (
        size: const Size(390, 844),
        device: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
        tokens: EchoStyleRegistry.braunDark,
        brightness: Brightness.dark,
      ),
      (
        size: const Size(1280, 720),
        device: desktopDevice,
        tokens: EchoStyleRegistry.kyotoLight,
        brightness: Brightness.light,
      ),
      (
        size: const Size(1280, 720),
        device: desktopDevice,
        tokens: EchoStyleRegistry.cobaltDark,
        brightness: Brightness.dark,
      ),
    ];

    addTearDown(tester.view.reset);

    for (final c in cases) {
      tester.view.physicalSize = c.size;
      tester.view.devicePixelRatio = 1.0;

      final port = FakeImportDataPort()
        ..nextBatchResult = const SingleBatchImportResult(
          importedMediaIds: <String>['m1'],
          duplicatePaths: <String>[],
          autoBoundSubtitleCount: 1,
          matchPreviews: <ImportTrackMatchPreview>[
            ImportTrackMatchPreview(
              mediaTitle: 'LongEpisodeTitleForOverflowCheck_S01E01',
              selectedAudioLabel: '默认音轨（未检测到语种元数据）',
              audioMatchedLanguage: false,
              primarySubtitleLabel:
                  'LongEpisodeTitleForOverflowCheck_S01E01.und.srt',
              primarySubtitleLanguageCode: 'und',
              primarySubtitleMatched: false,
            ),
          ],
        );
      final connStore = FakeRemoteConnectionStore();

      await tester.pumpWidget(
        buildHarness(
          port: port,
          connStore: connStore,
          tokens: c.tokens,
          brightness: c.brightness,
          deviceClass: c.device,
          mediaPicker: ({required mediaType, required allowMultiple}) async =>
              const PickedLocalFiles(filePaths: <String>['/v/long.mp4']),
        ),
      );
      await tester.pumpAndSettle();

      final audioCard = find.byKey(const ValueKey<String>('import_audio_card'));
      final beforePos = tester.getTopLeft(audioCard);

      await tester.tap(audioCard);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expectSingleTopToastOnly();
      expect(tester.getTopLeft(audioCard), beforePos);
      expect(tester.takeException(), isNull);

      await tester.pump(const Duration(seconds: 5));
      expect(overlayToastFinder, findsNothing);
    }
  });

  _registerBuildBatchImportToastTests();
}

final class _ScriptedImportDataPort implements ImportDataPort {
  _ScriptedImportDataPort(this._handler);

  final FakeImportDataPort _inner = FakeImportDataPort();
  final Future<Result<SingleBatchImportResult, EchoError>> Function(
    PickedLocalFiles picked,
  ) _handler;

  @override
  Future<Result<SingleBatchImportResult, EchoError>> importPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
    String? targetLanguageCode,
  }) =>
      _handler(picked);

  @override
  Future<Result<String, EchoError>> importSingleMedia({
    required String filePath,
    required String mediaType,
    String? sidecarSubtitlePath,
    List<String> companionSubtitlePaths = const <String>[],
    int durationMs = 0,
  }) =>
      _inner.importSingleMedia(
        filePath: filePath,
        mediaType: mediaType,
        sidecarSubtitlePath: sidecarSubtitlePath,
        companionSubtitlePaths: companionSubtitlePaths,
        durationMs: durationMs,
      );

  @override
  Future<Result<String, EchoError>> importRemoteMedia({
    required String sourceScheme,
    required String sourceUri,
    required String title,
    required String mediaType,
    String? sourceConnId,
    int durationMs = 0,
    Uint8List? sidecarSubtitleBytes,
    String? sidecarSubtitleFileName,
  }) =>
      _inner.importRemoteMedia(
        sourceScheme: sourceScheme,
        sourceUri: sourceUri,
        title: title,
        mediaType: mediaType,
        sourceConnId: sourceConnId,
        durationMs: durationMs,
        sidecarSubtitleBytes: sidecarSubtitleBytes,
        sidecarSubtitleFileName: sidecarSubtitleFileName,
      );

  @override
  Future<Result<void, EchoError>> relinkMissingMedia({
    required String mediaId,
    required String newFilePath,
  }) =>
      _inner.relinkMissingMedia(mediaId: mediaId, newFilePath: newFilePath);

  @override
  Future<Result<void, EchoError>> updateResolvedBookmark({
    required String mediaId,
    required String refreshedBookmark,
  }) =>
      _inner.updateResolvedBookmark(
        mediaId: mediaId,
        refreshedBookmark: refreshedBookmark,
      );

  @override
  Future<Result<void, EchoError>> relinkMediaConnection({
    required String mediaId,
    required String connectionId,
  }) =>
      _inner.relinkMediaConnection(
        mediaId: mediaId,
        connectionId: connectionId,
      );

  @override
  Future<Result<void, EchoError>> relinkPodcastConnection({
    required String containerId,
    required String connectionId,
  }) =>
      _inner.relinkPodcastConnection(
        containerId: containerId,
        connectionId: connectionId,
      );

  @override
  Future<Result<bool, EchoError>> isContainerNameTaken(
    String title, {
    String kind = 'series',
  }) =>
      _inner.isContainerNameTaken(title, kind: kind);

  @override
  Future<Result<List<ExistingSeriesSummary>, EchoError>> listExistingSeries() =>
      _inner.listExistingSeries();

  @override
  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraft> episodes,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) =>
      _inner.createVirtualSeries(
        title: title,
        episodes: episodes,
        lastBrowseDir: lastBrowseDir,
        deferMetadataProbe: deferMetadataProbe,
      );

  @override
  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) =>
      _inner.appendEpisodesToSeries(
        containerId: containerId,
        candidates: candidates,
        lastBrowseDir: lastBrowseDir,
        deferMetadataProbe: deferMetadataProbe,
      );
}

final class _SingleFileWebDavAdapter implements VfsAdapter {
  @override
  VfsProtocol get protocol => VfsProtocol.webdav;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async =>
      Ok<List<VfsEntry>, EchoError>(<VfsEntry>[
        VfsEntry(
          path: '/Clip.mp4',
          name: 'Clip.mp4',
          isDirectory: false,
          sizeBytes: 1024,
          downloadUri: Uri.parse('https://dav.example.com/dav/Clip.mp4'),
        ),
      ]);

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async =>
      Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: 0),
      );

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'not found'),
      );
}

void _registerBuildBatchImportToastTests() {
  test('#224 buildBatchImportToast keeps normal success concise and preserves partial/error semantics', () {
    // Normal single matched subtitle: silent auto-match, filename only.
    final singleMatched = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>['m1'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 1,
        matchPreviews: <ImportTrackMatchPreviewVm>[
          ImportTrackMatchPreviewVm(
            mediaTitle: 'Demo.mp4',
            selectedAudioLabel: 'English',
            audioMatchedLanguage: true,
            primarySubtitleLabel: 'Demo.en.srt',
            primarySubtitleLanguageCode: 'en',
            primarySubtitleMatched: true,
          ),
        ],
      ),
    );
    expect(singleMatched.message, '已导入「Demo.mp4」');
    expect(singleMatched.tone, EchoToastTone.success);

    // Single import without preview but with auto-bound count: silent match.
    final singleNoPreview = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>['m1'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 1,
      ),
    );
    expect(singleNoPreview.message, '已导入 1 个媒体');
    expect(singleNoPreview.tone, EchoToastTone.success);

    // Single import with unmatched subtitle: warning preserved.
    final singleUnmatched = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>['m2'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 1,
        matchPreviews: <ImportTrackMatchPreviewVm>[
          ImportTrackMatchPreviewVm(
            mediaTitle: 'Clip.mp4',
            selectedAudioLabel: 'default',
            audioMatchedLanguage: false,
            primarySubtitleLabel: 'Clip.srt',
            primarySubtitleLanguageCode: 'und',
            primarySubtitleMatched: false,
          ),
        ],
      ),
    );
    expect(
      singleUnmatched.message,
      '已导入「Clip.mp4」· 外挂字幕语种未匹配，可在字幕管理确认',
    );
    expect(singleUnmatched.tone, EchoToastTone.warning);

    // Multi import all normal matched: silent auto-match.
    final multiMatched = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>['m1', 'm2'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 2,
      ),
    );
    expect(multiMatched.message, '已导入 2 个媒体');
    expect(multiMatched.tone, EchoToastTone.success);

    // Multi import with duplicates and unmatched: both reported accurately.
    final multiPartial = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>['m1', 'm2'],
        duplicatePaths: <String>['/dup.mp4'],
        autoBoundSubtitleCount: 2,
        matchPreviews: <ImportTrackMatchPreviewVm>[
          ImportTrackMatchPreviewVm(
            mediaTitle: 'Ep1',
            selectedAudioLabel: 'en',
            audioMatchedLanguage: true,
            primarySubtitleLabel: 'Ep1.en.srt',
            primarySubtitleLanguageCode: 'en',
            primarySubtitleMatched: true,
          ),
          ImportTrackMatchPreviewVm(
            mediaTitle: 'Ep2',
            selectedAudioLabel: 'default',
            audioMatchedLanguage: false,
            primarySubtitleLabel: 'Ep2.srt',
            primarySubtitleLanguageCode: 'und',
            primarySubtitleMatched: false,
          ),
        ],
      ),
    );
    expect(multiPartial.message, '已导入 2 个媒体（跳过 1 个重复），1 条字幕语种未匹配');
    expect(multiPartial.tone, EchoToastTone.warning);

    // All duplicates and unrecognized format keep warning/error semantics.
    final allDup = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>[],
        duplicatePaths: <String>['/a.mp4', '/b.mp4'],
      ),
    );
    expect(allDup.message, '已跳过 2 个重复文件，未导入新内容');
    expect(allDup.tone, EchoToastTone.warning);

    final empty = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>[],
        duplicatePaths: <String>[],
      ),
    );
    expect(empty.message, '导入失败：未识别到受支持的媒体文件格式');
    expect(empty.tone, EchoToastTone.error);

    // #280 pickerFailedCount partial & total failure semantics preserved.
    final singleWithPickerFail = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>['m1'],
        duplicatePaths: <String>[],
        autoBoundSubtitleCount: 1,
        matchPreviews: <ImportTrackMatchPreviewVm>[
          ImportTrackMatchPreviewVm(
            mediaTitle: 'Photo1.mov',
            selectedAudioLabel: 'en',
            audioMatchedLanguage: true,
            primarySubtitleLabel: 'Photo1.en.srt',
            primarySubtitleLanguageCode: 'en',
            primarySubtitleMatched: true,
          ),
        ],
        pickerFailedCount: 1,
        pickerFailureMessage: 'iCloud video download failed',
      ),
    );
    expect(singleWithPickerFail.message, '已导入 1 个媒体，1 个读取失败');
    expect(singleWithPickerFail.tone, EchoToastTone.warning);

    final dupWithPickerFail = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>[],
        duplicatePaths: <String>['/a.mov'],
        pickerFailedCount: 2,
      ),
    );
    expect(dupWithPickerFail.message, '已跳过 1 个重复文件，未导入新内容，2 个读取失败');
    expect(dupWithPickerFail.tone, EchoToastTone.warning);

    final allPickerFailCustom = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>[],
        duplicatePaths: <String>[],
        pickerFailedCount: 2,
        pickerFailureMessage: 'iCloud unavailable',
      ),
    );
    expect(allPickerFailCustom.message, 'iCloud unavailable');
    expect(allPickerFailCustom.tone, EchoToastTone.error);

    final allPickerFailDefault = buildBatchImportToast(
      const BatchImportSummaryVm(
        importedMediaIds: <String>[],
        duplicatePaths: <String>[],
        pickerFailedCount: 2,
      ),
    );
    expect(allPickerFailDefault.message, '导入失败：2 个所选文件读取失败');
    expect(allPickerFailDefault.tone, EchoToastTone.error);
  });
}
