import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _syntheticMkv = <int>[
  0x1a,
  0x45,
  0xdf,
  0xa3,
  0x93,
  0x42,
  0x86,
  0x81,
  0x01,
  0x42,
  0xf7,
  0x81,
  0x01,
  0x42,
  0xf2,
  0x81,
  0x04,
  0x42,
  0xf3,
  0x81,
  0x08,
  0x42,
  0x82,
  0x84,
  0x6d,
  0x6b,
  0x76,
];

final _syntheticSrt = Uint8List.fromList(
  utf8.encode(
    '1\n'
    '00:00:00,000 --> 00:00:01,000\n'
    'Synthetic episode import cue.\n\n',
  ),
);

final class _MinimalDictionaryPort implements DictionaryPort {
  const _MinimalDictionaryPort();

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      Ok<String, EchoError>(surfaceWord);

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async =>
      const Ok<DictionaryEntryDetail?, EchoError>(null);
}

final class _ImportObservation {
  const _ImportObservation({
    required this.callbackId,
    required this.errorToastVisible,
    required this.bundleEntries,
    required this.legacyTitles,
    required this.studyDbExists,
    required this.studyDbBytes,
  });

  final String? callbackId;
  final bool errorToastVisible;
  final List<LibraryEntrySummary> bundleEntries;
  final List<String> legacyTitles;
  final bool studyDbExists;
  final int studyDbBytes;

  @override
  String toString() => '_ImportObservation(callbackId: $callbackId, '
      'errorToastVisible: $errorToastVisible, '
      'bundleEntries: ${bundleEntries.map((e) => "${e.id}:${e.title}").toList()}, '
      'legacyTitles: $legacyTitles, '
      'studyDbExists: $studyDbExists, studyDbBytes: $studyDbBytes)';
}

InMemorySmbTransport _buildTransport() => InMemorySmbTransport(
      directories: <String, List<VfsEntry>>{
        '/': const <VfsEntry>[
          VfsEntry(path: '/Series', name: 'Series', isDirectory: true),
        ],
        '/Series': <VfsEntry>[
          VfsEntry(
            path: '/Series/EpisodeAlpha.mkv',
            name: 'EpisodeAlpha.mkv',
            isDirectory: false,
            sizeBytes: _syntheticMkv.length,
          ),
          VfsEntry(
            path: '/Series/EpisodeAlpha.srt',
            name: 'EpisodeAlpha.srt',
            isDirectory: false,
            sizeBytes: _syntheticSrt.length,
          ),
        ],
      },
      files: <String, Uint8List>{
        '/Series/EpisodeAlpha.mkv': Uint8List.fromList(_syntheticMkv),
        '/Series/EpisodeAlpha.srt': _syntheticSrt,
      },
    );

/// Alternates real-event-loop yields with frame pumps so Drift work running on
/// a background isolate can complete while the widget tree stays mounted.
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int ticks = 400,
  Duration step = const Duration(milliseconds: 10),
}) async {
  for (var i = 0; i < ticks; i++) {
    if (condition()) return;
    await tester.runAsync(() => Future<void>.delayed(step));
    await tester.pump();
  }
  if (!condition()) {
    throw StateError('_pumpUntil condition never became true');
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
}

Future<_ImportObservation> _exerciseRemoteBrowserImport(
  WidgetTester tester, {
  required Directory rootDir,
  required SqliteStorageBundle storageBundle,
  required RemoteConnectionStore connectionStore,
  required EchoDatabase? legacyDatabase,
}) async {
  final connectionRes = await tester.runAsync(
    () => connectionStore.saveConnection(
      protocol: VfsProtocol.smb,
      name: 'Synthetic SMB',
      endpointUrl: 'smb://127.0.0.1/EchoTest',
      credentials: const VfsCredentials(
        username: 'synthetic-user',
        password: 'synthetic-password',
      ),
      lastBrowseDir: '/',
    ),
  );
  final saved = connectionRes!;
  expect(
    saved.isOk,
    isTrue,
    reason: saved.errorOrNull?.message,
  );
  final connection = saved.valueOrNull!;
  String? callbackId;

  final container = ProviderContainer(
    overrides: <Override>[
      ...buildRootProviderOverrides(
        database: legacyDatabase,
        storageBundle: storageBundle,
        initialActiveLibraryId: StudyLibraryId.en,
        storageRoot: rootDir,
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: const _MinimalDictionaryPort(),
        },
        mediaMetadataProbe: const UnavailableMediaMetadataProbe(),
        smbTransport: _buildTransport(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        onboardingCompleted: true,
        seedBundledDemo: false,
        animateDictationBreathing: false,
      ),
      // Keep the connection store used by the browser identical to the store
      // that was seeded above in both the legacy and split-storage variants.
      remoteConnectionStoreProvider.overrideWithValue(connectionStore),
    ],
  );
  addTearDown(container.dispose);

  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildEchoTheme(tokens, Brightness.light),
        home: Scaffold(
          body: RemoteBrowserView(
            connection: connection,
            onBack: () {},
            onSingleImported: (id) => callbackId = id,
          ),
        ),
      ),
    ),
  );

  await _pumpUntil(
    tester,
    () => find
        .byKey(const ValueKey<String>('remote_entry_Series'))
        .evaluate()
        .isNotEmpty,
  );
  await _tapVisible(
    tester,
    find.byKey(const ValueKey<String>('remote_entry_Series')),
  );
  await _pumpUntil(
    tester,
    () => find
        .byKey(const ValueKey<String>('remote_entry_EpisodeAlpha.mkv'))
        .evaluate()
        .isNotEmpty,
  );

  await tester.tap(
    find.byKey(const ValueKey<String>('remote_entry_EpisodeAlpha.mkv')),
  );
  await _pumpUntil(
    tester,
    () =>
        callbackId != null ||
        find.textContaining('导入远程媒体失败').evaluate().isNotEmpty,
  );
  // Let the success toast and busy-state reset settle one more frame.
  await tester.pump();

  final bundleRes = await tester.runAsync(
    () => storageBundle.mediaLibrary.listLibraryEntries(StudyLibraryId.en),
  );
  final List<LibraryEntrySummary> bundleEntries =
      bundleRes?.valueOrNull ?? const <LibraryEntrySummary>[];
  final legacyRows = legacyDatabase == null
      ? const <MediaItem>[]
      : (await tester.runAsync(
            () => legacyDatabase.select(legacyDatabase.mediaItems).get(),
          )) ??
          const <MediaItem>[];
  final studyDb = storageBundle.paths.studyDbFile(StudyLibraryId.en);
  final studyDbExists = await tester.runAsync(studyDb.exists) ?? false;
  final studyDbBytes =
      studyDbExists ? (await tester.runAsync(studyDb.length) ?? 0) : 0;

  final observation = _ImportObservation(
    callbackId: callbackId,
    errorToastVisible: find.textContaining('导入远程媒体失败').evaluate().isNotEmpty,
    bundleEntries: bundleEntries,
    legacyTitles: legacyRows.map((row) => row.title).toList(growable: false),
    studyDbExists: studyDbExists,
    studyDbBytes: studyDbBytes,
  );
  // ignore: avoid_print
  print('[ISSUE296-IMPORT-CHAIN] $observation');
  return observation;
}

Future<void> _exerciseFullImportNavigation(WidgetTester tester) async {
  final rootDir = Directory.systemTemp.createTempSync(
    'echo_issue296_library_refresh_',
  );
  final eventBus = DomainEventBus();
  final storageBundle = SqliteStorageBundle.inMemory(
    rootDir: rootDir,
    eventBus: eventBus,
  );
  final engine = FakeMediaEngine();
  final connectionRes = await tester.runAsync(
    () => storageBundle.remoteConnections.saveConnection(
      protocol: VfsProtocol.smb,
      name: 'Synthetic SMB',
      endpointUrl: 'smb://127.0.0.1/EchoTest',
      credentials: const VfsCredentials(
        username: 'synthetic-user',
        password: 'synthetic-password',
      ),
      lastBrowseDir: '/',
    ),
  );
  final saved = connectionRes!;
  expect(saved.isOk, isTrue, reason: saved.errorOrNull?.message);
  final connection = saved.valueOrNull!;
  final container = ProviderContainer(
    overrides: <Override>[
      ...buildRootProviderOverrides(
        storageBundle: storageBundle,
        eventBus: eventBus,
        initialActiveLibraryId: StudyLibraryId.en,
        storageRoot: rootDir,
        dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
          StudyLibraryId.en: const _MinimalDictionaryPort(),
        },
        mediaMetadataProbe: const UnavailableMediaMetadataProbe(),
        smbTransport: _buildTransport(),
        mediaEngine: engine,
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.phone,
        onboardingCompleted: true,
        seedBundledDemo: false,
        animateDictationBreathing: false,
      ),
    ],
  );
  final events = <MediaLibraryChangedEvent>[];
  final eventSub = eventBus.on<MediaLibraryChangedEvent>().listen(events.add);
  addTearDown(eventSub.cancel);
  addTearDown(
    () => tester.runAsync(() async {
      container.dispose();
      await engine.dispose();
      await storageBundle.closeAll();
      await eventBus.dispose();
      if (rootDir.existsSync()) await rootDir.delete(recursive: true);
    }),
  );
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const EchoApp(),
    ),
  );
  // ignore: avoid_print
  print(
    '[ISSUE296-LIBRARY-HOME-BOOT] exception=${tester.takeException()} '
    'bottomNav=${find.byKey(const ValueKey<String>("echo_bottom_nav")).evaluate().length} '
    'home=${find.byKey(const ValueKey<String>("library_route_home")).evaluate().length} '
    'libraryView=${find.byType(LibraryHomeView).evaluate().length}',
  );
  await _pumpUntil(
    tester,
    () => find.byType(LibraryHomeView).evaluate().isNotEmpty,
  );
  expect(container.read(activeStudyLibraryIdProvider), StudyLibraryId.en);
  final refreshTickBefore = container.read(libraryRefreshTickProvider);

  final importTab = find.descendant(
    of: find.byKey(const ValueKey<String>('echo_bottom_nav')),
    matching: find.text('导入'),
  );
  await _tapVisible(tester, importTab);
  await _pumpUntil(
    tester,
    () => find
        .byKey(const ValueKey<String>('import_smb_card'))
        .evaluate()
        .isNotEmpty,
  );
  await _tapVisible(
    tester,
    find.byKey(const ValueKey<String>('import_smb_card')),
  );
  await _pumpUntil(
    tester,
    () => find
        .byKey(ValueKey<String>('remote_conn_open_${connection.id}'))
        .evaluate()
        .isNotEmpty,
  );
  await _tapVisible(
    tester,
    find.byKey(ValueKey<String>('remote_conn_open_${connection.id}')),
  );
  await _pumpUntil(
    tester,
    () => find
        .byKey(const ValueKey<String>('remote_entry_Series'))
        .evaluate()
        .isNotEmpty,
  );
  await _tapVisible(
    tester,
    find.byKey(const ValueKey<String>('remote_entry_Series')),
  );
  await _pumpUntil(
    tester,
    () => find
        .byKey(const ValueKey<String>('remote_entry_EpisodeAlpha.mkv'))
        .evaluate()
        .isNotEmpty,
  );
  await _tapVisible(
    tester,
    find.byKey(const ValueKey<String>('remote_entry_EpisodeAlpha.mkv')),
  );

  List<LibraryEntrySummary> bundleEntries = const <LibraryEntrySummary>[];
  for (var i = 0; i < 100 && bundleEntries.isEmpty; i++) {
    await tester.runAsync(() async {
      bundleEntries = (await storageBundle.mediaLibrary
                  .listLibraryEntries(StudyLibraryId.en))
              .valueOrNull ??
          const <LibraryEntrySummary>[];
    });
    if (bundleEntries.isNotEmpty) break;
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(bundleEntries, hasLength(1));
  expect(bundleEntries.single.title, 'EpisodeAlpha');
  expect(container.read(activeStudyLibraryIdProvider), StudyLibraryId.en);
  await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  await tester.pump();
  final refreshTickAfter = container.read(libraryRefreshTickProvider);
  // ignore: avoid_print
  print(
    '[ISSUE296-LIBRARY-HOME] callback=persisted:${bundleEntries.single.id} '
    'active=${container.read(activeStudyLibraryIdProvider).value} '
    'events=${events.map((e) => e.reason).toList()} '
    'refresh=$refreshTickBefore->$refreshTickAfter',
  );
  expect(events.map((e) => e.reason), contains('import_remote'));
  expect(refreshTickAfter, greaterThan(refreshTickBefore));

  await _tapVisible(
    tester,
    find.descendant(
      of: find.byKey(const ValueKey<String>('echo_bottom_nav')),
      matching: find.text('资料库'),
    ),
  );
  final libraryCard = find.descendant(
    of: find.byType(LibraryHomeView),
    matching: find.textContaining('EpisodeAlpha'),
  );
  await _pumpUntil(
    tester,
    () => libraryCard.evaluate().isNotEmpty,
  );
}

void main() {
  testWidgets(
    'hybrid issue296 fixture writes legacy DB while split bundle stays empty',
    (tester) async {
      final rootDir = Directory.systemTemp.createTempSync(
        'echo_issue296_hybrid_import_',
      );
      final database = EchoDatabase.inMemory();
      final storageBundle = SqliteStorageBundle.open(rootDir: rootDir);
      addTearDown(
        () => tester.runAsync(() async {
          await storageBundle.closeAll();
          await database.close();
          if (rootDir.existsSync()) await rootDir.delete(recursive: true);
        }),
      );

      final legacyStore = RemoteConnectionRepository(db: database);
      final observation = await _exerciseRemoteBrowserImport(
        tester,
        rootDir: rootDir,
        storageBundle: storageBundle,
        connectionStore: legacyStore,
        legacyDatabase: database,
      );

      expect(observation.callbackId, isNotNull);
      expect(observation.errorToastVisible, isFalse);
      expect(observation.legacyTitles, <String>['EpisodeAlpha']);
      expect(observation.bundleEntries, isEmpty);
    },
  );

  testWidgets(
    'split bundle import writes the active library on disk through RemoteBrowserView',
    (tester) async {
      final rootDir = Directory.systemTemp.createTempSync(
        'echo_issue296_split_import_',
      );
      final storageBundle = SqliteStorageBundle.open(rootDir: rootDir);
      addTearDown(
        () => tester.runAsync(() async {
          await storageBundle.closeAll();
          if (rootDir.existsSync()) await rootDir.delete(recursive: true);
        }),
      );

      final observation = await _exerciseRemoteBrowserImport(
        tester,
        rootDir: rootDir,
        storageBundle: storageBundle,
        connectionStore: storageBundle.remoteConnections,
        legacyDatabase: null,
      );

      expect(observation.callbackId, isNotNull);
      expect(observation.errorToastVisible, isFalse);
      expect(observation.bundleEntries, hasLength(1));
      expect(observation.bundleEntries.single.title, 'EpisodeAlpha');
      expect(
        observation.bundleEntries.single.id,
        observation.callbackId,
      );
      expect(observation.legacyTitles, isEmpty);
      expect(observation.studyDbExists, isTrue);
      expect(observation.studyDbBytes, greaterThan(0));
    },
  );

  testWidgets(
    'split import refreshes the mounted Library home through the event bus',
    (tester) async {
      await _exerciseFullImportNavigation(tester);
    },
  );
}
