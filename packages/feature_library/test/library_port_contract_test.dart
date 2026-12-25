import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Pure in-memory [LibraryDataPort] proving Library views & #146 rules are
/// tested without any Drift or database dependency.
final class _InMemoryLibraryPort implements LibraryDataPort {
  _InMemoryLibraryPort({
    List<LibraryEntry>? entries,
    List<LibraryCustomGroup>? groups,
  })  : _entries = List<LibraryEntry>.from(entries ?? const <LibraryEntry>[]),
        _groups = List<LibraryCustomGroup>.from(
          groups ?? const <LibraryCustomGroup>[],
        );

  final List<LibraryEntry> _entries;
  final List<LibraryCustomGroup> _groups;

  @override
  Future<Result<List<LibraryEntry>, EchoError>> loadLibraryEntries({
    MediaFilter filter = MediaFilter.all,
    String? customGroupId,
    LibrarySort sort = LibrarySort.recent,
    String searchQuery = '',
  }) async {
    final trimmed = searchQuery.trim().toLowerCase();
    final filtered = _entries.where((e) {
      if (filter == MediaFilter.series && !e.isContainer) return false;
      if (filter == MediaFilter.video && e.mediaType != 'video') return false;
      if (filter == MediaFilter.audio && e.mediaType != 'audio') return false;
      if (trimmed.isNotEmpty && !e.title.toLowerCase().contains(trimmed)) {
        return false;
      }
      return true;
    }).toList(growable: false);
    return Ok<List<LibraryEntry>, EchoError>(filtered);
  }

  @override
  Future<Result<void, EchoError>> renameLibraryEntry({
    required String entryId,
    required bool isContainer,
    required String title,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<List<LibraryCustomGroup>, EchoError>> loadCustomGroups() async =>
      Ok<List<LibraryCustomGroup>, EchoError>(List.unmodifiable(_groups));

  @override
  Future<Result<LibraryCustomGroup, EchoError>> createCustomGroup(
    String title,
  ) async {
    final trimmed = title.trim();
    if (_groups.any((g) => g.title == trimmed)) {
      return const Err<LibraryCustomGroup, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '已存在同名自定义分组'),
      );
    }
    final created = LibraryCustomGroup(id: 'grp_${_groups.length + 1}', title: trimmed);
    _groups.add(created);
    return Ok<LibraryCustomGroup, EchoError>(created);
  }

  @override
  Future<Result<void, EchoError>> deleteCustomGroup(String groupId) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<void, EchoError>> assignToCustomGroup({
    required String groupId,
    required CustomGroupMemberKind memberKind,
    required String memberId,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Future<Result<MediaDetailSnapshot, EchoError>> loadMediaDetail(
    String mediaId,
  ) async =>
      const Err<MediaDetailSnapshot, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'not found'),
      );

  @override
  Future<Result<SeriesDetailSnapshot, EchoError>> loadSeriesDetail(
    String containerId,
  ) async =>
      const Err<SeriesDetailSnapshot, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: 'not found'),
      );
}

void main() {
  Widget wrap({
    required _InMemoryLibraryPort port,
    required Widget child,
    String langCode = 'ja',
    String langName = '日语',
    String levelLabel = 'N5',
    DeviceClass deviceClass = const DeviceClass(
      os: HostOperatingSystem.windows,
      formFactor: DeviceFormFactor.desktop,
      orientation: ScreenOrientation.landscape,
    ),
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      key: ValueKey<String>('lib_scope_$langCode'),
      overrides: <Override>[
        seedBundledDemoProvider.overrideWithValue(false),
        libraryDataPortProvider.overrideWithValue(port),
        libraryActiveLanguageCodeProvider.overrideWith((_) => langCode),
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

  testWidgets(
      'LibraryHomeView displays active language/level badge and empty-library onboarding guidance without Drift',
      (tester) async {
    var importNavCount = 0;
    await tester.pumpWidget(
      wrap(
        port: _InMemoryLibraryPort(),
        langCode: 'ja',
        langName: '日语',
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

    // Search miss switches to filtered-empty message rather than onboarding.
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
      'LibraryHomeView isolates custom groups across libraries and allows identical group names cross-library',
      (tester) async {
    final enPort = _InMemoryLibraryPort(
      groups: const <LibraryCustomGroup>[
        LibraryCustomGroup(id: 'en_g1', title: '精听精选'),
      ],
    );
    final esPort = _InMemoryLibraryPort(
      groups: const <LibraryCustomGroup>[
        LibraryCustomGroup(id: 'es_g1', title: '精听精选'),
      ],
    );

    await tester.pumpWidget(
      wrap(
        port: enPort,
        langCode: 'en',
        langName: '英语',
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
        langName: '西班牙语',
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
                  impact: const SmartDeleteImpact(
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
