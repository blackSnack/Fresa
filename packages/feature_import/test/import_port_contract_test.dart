import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pure in-memory [ImportDataPort] proving Import Center & Series Wizard tests
/// require ZERO Drift or database dependencies (#146 AC3).
final class _InMemoryImportPort implements ImportDataPort {
  final Set<String> _seriesTitles = <String>{};
  final Set<String> _podcastTitles = <String>{};
  final List<ExistingSeriesSummary> existingSeries = <ExistingSeriesSummary>[];
  SingleBatchImportResult? nextBatchResult;
  String? lastTargetLanguageCode;

  void seedContainer({required String kind, required String title}) {
    if (kind == 'podcast') {
      _podcastTitles.add(title.trim());
    } else {
      _seriesTitles.add(title.trim());
    }
  }

  @override
  Future<Result<String, EchoError>> importSingleMedia({
    required String filePath,
    required String mediaType,
    String? sidecarSubtitlePath,
    List<String> companionSubtitlePaths = const <String>[],
    int durationMs = 0,
  }) async =>
      const Ok<String, EchoError>('m1');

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
  }) async =>
      const Ok<String, EchoError>('rm1');

  @override
  Future<Result<SingleBatchImportResult, EchoError>> importPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
    String? targetLanguageCode,
  }) async {
    lastTargetLanguageCode = targetLanguageCode;
    return Ok<SingleBatchImportResult, EchoError>(
      nextBatchResult ??
          const SingleBatchImportResult(
            importedMediaIds: <String>['m1'],
            duplicatePaths: <String>[],
          ),
    );
  }

  @override
  Future<bool> isContainerNameTaken(
    String title, {
    String kind = 'series',
  }) async {
    final trimmed = title.trim();
    return kind == 'podcast'
        ? _podcastTitles.contains(trimmed)
        : _seriesTitles.contains(trimmed);
  }

  @override
  Future<List<ExistingSeriesSummary>> listExistingSeries() async =>
      List.unmodifiable(existingSeries);

  @override
  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraft> episodes,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async {
    final trimmed = title.trim();
    if (_seriesTitles.contains(trimmed)) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.duplicateSeriesName,
          message: '已存在同名剧集，请修改名称',
        ),
      );
    }
    _seriesTitles.add(trimmed);
    return const Ok<String, EchoError>('ser_new');
  }

  @override
  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async =>
      const Ok<AppendEpisodesResult, EchoError>(
        AppendEpisodesResult(addedCount: 1, skippedDuplicateCount: 0),
      );
}

void main() {
  Widget wrap({
    required _InMemoryImportPort port,
    required Widget child,
    String langCode = 'es',
    String langName = '西班牙语',
    LocalMediaPicker? mediaPicker,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: <Override>[
        importDataPortProvider.overrideWithValue(port),
        importActiveLanguageCodeProvider.overrideWith((_) => langCode),
        importActiveLanguageNameProvider.overrideWith((_) => langName),
        remoteConnectionsProvider.overrideWith(
          (ref, protocol) async => const [],
        ),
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

  testWidgets(
      'ImportCenterView displays target library header, shared-source notice, zero language badges/NAS, and D10/D12 match preview without Drift',
      (tester) async {
    final port = _InMemoryImportPort()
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
        langName: '西班牙语',
        mediaPicker: ({required mediaType, required allowMultiple}) async =>
            const PickedLocalFiles(
          filePaths: <String>['/v/Madrid.mp4', '/v/Unlabeled.mp4'],
        ),
        child: const ImportCenterView(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('导入到：西班牙语学习语库'), findsOneWidget);
    expect(find.text('来源配置全局共享，导入内容仅加入当前学习语库'), findsOneWidget);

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
    await tester.pumpAndSettle();

    expect(port.lastTargetLanguageCode, 'es');
    expect(
      find.byKey(const ValueKey<String>('import_match_preview_card')),
      findsOneWidget,
    );
    expect(find.text('音轨：Español (默认匹配)'), findsOneWidget);
    expect(find.text('主字幕：Madrid.es.srt（es）'), findsOneWidget);
    expect(
      find.text('外挂字幕：SidecarUnd.srt（语种未匹配，稍后可在字幕管理确认）'),
      findsOneWidget,
    );
    expect(find.text('主字幕：未匹配（稍后可添加）'), findsOneWidget);
  });

  testWidgets(
      'NewSeriesConfirmView allows same name as podcast, blocks duplicate series name, and shows subtitle auto-match status',
      (tester) async {
    final port = _InMemoryImportPort()
      ..seedContainer(kind: 'podcast', title: 'Daily Talk')
      ..seedContainer(kind: 'series', title: 'Existing Drama');

    await tester.pumpWidget(
      wrap(
        port: port,
        langCode: 'ja',
        langName: '日语',
        child: NewSeriesConfirmView(
          initialTitle: 'Daily Talk',
          initialEpisodes: const <SeriesEpisodeDraft>[
            SeriesEpisodeDraft(
              filePath: '/a/ep1.mp4',
              title: 'Ep1',
              mediaType: 'video',
              sidecarSubtitlePath: '/a/ep1.ja.srt',
            ),
            SeriesEpisodeDraft(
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

    // Same name as an existing podcast is ALLOWED for a series (D27).
    expect(
      find.byKey(const ValueKey<String>('series_duplicate_error')),
      findsNothing,
    );
    expect(find.textContaining('主字幕已匹配（ja）'), findsOneWidget);
    expect(find.textContaining('主字幕未匹配（稍后可添加）'), findsOneWidget);

    // Same name as an existing series IS blocked.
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
