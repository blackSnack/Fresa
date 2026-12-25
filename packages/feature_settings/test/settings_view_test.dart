import 'dart:convert';
import 'dart:io';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory tempDir;
  late EchoDatabase db;
  late CasAssetStore casStore;
  late DomainEventBus eventBus;
  late EchoLogger logger;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_settings_test_');
    db = EchoDatabase.inMemory();
    casStore = CasAssetStore(db: db, rootDir: tempDir, persistFiles: true);
    eventBus = DomainEventBus();
    logger = EchoLogger(logDirectory: Directory('${tempDir.path}/logs'));
  });

  tearDown(() async {
    await logger.dispose();
    await eventBus.dispose();
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('StorageMaintenanceService (#16)', () {
    test('deletes TempCache and ref_count==0 orphan blobs while preserving PersistentAssets',
        () async {
      // Seed TempCache file
      final cacheFile = File('${tempDir.path}/TempCache/stale_preview.tmp');
      await cacheFile.parent.create(recursive: true);
      await cacheFile.writeAsBytes(List<int>.filled(256, 7));

      // Seed active blob (refCount == 1)
      final activeRes = await casStore.putBytes(
        bytes: Uint8List.fromList(<int>[10, 20, 30, 40]),
        mimeType: 'audio/mp4',
        extension: 'm4a',
      );
      final activeBlob = activeRes.valueOrNull!;
      final activeFile = File('${tempDir.path}/${activeBlob.localRelPath}');
      expect(await activeFile.exists(), isTrue);

      // Seed orphan blob row with refCount == 0 & file on disk
      const orphanRel = 'PersistentAssets/ff/ff00orphan.m4a';
      final orphanFile = File('${tempDir.path}/$orphanRel');
      await orphanFile.parent.create(recursive: true);
      await orphanFile.writeAsBytes(<int>[99, 88, 77]);
      await db.into(db.assetBlobs).insert(
            AssetBlobsCompanion.insert(
              sha256: 'ff00orphanhash',
              mimeType: 'audio/mp4',
              byteSize: 3,
              localRelPath: orphanRel,
              refCount: const Value(0),
            ),
          );

      final service = StorageMaintenanceService(
        db: db,
        storageRoot: tempDir,
      );
      final statsBefore = (await service.inspectStorage()).valueOrNull!;
      expect(statsBefore.tempCacheBytes, 256);
      expect(statsBefore.orphanBlobCount, 1);
      expect(statsBefore.persistentAssetBytes, 4);

      final report = (await service.cleanCacheAndOrphans()).valueOrNull!;
      expect(report.deletedTempBytes, 256);
      expect(report.deletedOrphanCount, 1);
      expect(report.preservedPersistentBytes, 4);

      expect(await cacheFile.exists(), isFalse);
      expect(await orphanFile.exists(), isFalse);
      expect(await activeFile.exists(), isTrue);

      final statsAfter = (await service.inspectStorage()).valueOrNull!;
      expect(statsAfter.tempCacheBytes, 0);
      expect(statsAfter.orphanBlobCount, 0);
      expect(statsAfter.persistentAssetBytes, 4);
    });
  });

  group('ProfileHomeView & SettingsView (#16)', () {
    Future<void> seedMedia() async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm1',
              mediaType: 'video',
              title: 'Sprite Fright EN',
              sourceScheme: 'asset',
              sourceUri: 'assets/demo/demo_sprite_fright.mp4',
              updatedAt: now,
            ),
          );
      await db.into(db.subtitleBindings).insert(
            SubtitleBindingsCompanion.insert(
              id: 'sb-1',
              mediaId: 'm1',
              slot: 'primary_target',
              originType: 'builtin',
              languageCode: 'en',
              updatedAt: now,
            ),
          );
    }

    Widget wrapSettingsApp({Widget? child}) {
      return ProviderScope(
        overrides: <Override>[
          settingsDatabaseProvider.overrideWithValue(db),
          settingsEventBusProvider.overrideWithValue(eventBus),
          settingsLoggerProvider.overrideWithValue(logger),
          settingsStorageRootProvider.overrideWithValue(tempDir),
        ],
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[EchoStyleRegistry.cobaltLight],
            ),
            home: Scaffold(
              body: child ?? const ProfileTabView(),
            ),
          ),
        ),
      );
    }

    testWidgets(
        'ProfileHomeView renders Relay card (zero schema jargon), copies app id, and exports sanitized log gz',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
      await logger.info('Authorization: Bearer super_secret_token_123');
      String? copiedClipboard;

      await tester.pumpWidget(wrapSettingsApp());
      await tester.pumpAndSettle();

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copiedClipboard = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      expect(find.byKey(const ValueKey<String>('profile_relay_tile')), findsOneWidget);
      expect(find.textContaining('sync_ops'), findsNothing);

      await tester.tap(find.byKey(const ValueKey<String>('profile_relay_tile')));
      await tester.pumpAndSettle();
      expect(find.text('Relay 跨端配对'), findsOneWidget);
      expect(find.textContaining('sync_ops'), findsNothing);
      await tester.tap(find.byKey(const ValueKey<String>('relay_close_btn')));
      await tester.pumpAndSettle();

      // Copy app install ID
      await tester.ensureVisible(find.byKey(const ValueKey<String>('profile_app_id_tile')));
      await tester.tap(find.byKey(const ValueKey<String>('profile_app_id_tile')));
      await tester.pumpAndSettle();
      expect(copiedClipboard, isNotNull);
      expect(copiedClipboard!, isNotEmpty);

      // Export sanitized log archive
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('profile_export_logs_btn')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('profile_export_logs_btn')),
      );
      await tester.pumpAndSettle();

      final exportDir = Directory('${tempDir.path}/exported_logs');
      final archives = exportDir.existsSync()
          ? exportDir.listSync().whereType<File>().toList()
          : <File>[];
      expect(archives, hasLength(1));
      final decompressed = utf8.decode(
        gzip.decode(archives.single.readAsBytesSync()),
      );
      expect(decompressed, isNot(contains('super_secret_token_123')));
      expect(decompressed, contains('[REDACTED]'));
    });

    testWidgets(
        'SettingsView 6-level CEFR accordion emits LanguageChangedEvent, updates brightness/vocab/dictation config & cleans cache',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await seedMedia();

      final tempCacheFile = File('${tempDir.path}/TempCache/old.dat');
      tempCacheFile.parent.createSync(recursive: true);
      tempCacheFile.writeAsBytesSync(<int>[1, 2, 3, 4, 5]);

      final langEvents = <LanguageChangedEvent>[];
      final libEvents = <MediaLibraryChangedEvent>[];
      final langSub = eventBus.on<LanguageChangedEvent>().listen(langEvents.add);
      final libSub = eventBus.on<MediaLibraryChangedEvent>().listen(libEvents.add);
      addTearDown(langSub.cancel);
      addTearDown(libSub.cancel);

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            settingsDatabaseProvider.overrideWithValue(db),
            settingsEventBusProvider.overrideWithValue(eventBus),
            settingsLoggerProvider.overrideWithValue(logger),
            settingsStorageRootProvider.overrideWithValue(tempDir),
          ],
          child: Builder(
            builder: (ctx) {
              container = ProviderScope.containerOf(ctx);
              return EchoDeviceClassScope(
                deviceClass: const DeviceClass(
                  os: HostOperatingSystem.windows,
                  formFactor: DeviceFormFactor.desktop,
                  orientation: ScreenOrientation.landscape,
                ),
                child: MaterialApp(
                  theme: ThemeData.light().copyWith(
                    extensions: <ThemeExtension<dynamic>>[
                      EchoStyleRegistry.cobaltLight,
                    ],
                  ),
                  home: const Scaffold(
                    body: ProfileTabView(initialShowSettings: true),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Auto-add to flashcards defaults OFF
      final autoAddSwitch = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey<String>('settings_vocab_autoadd_switch')),
      );
      expect(autoAddSwitch.value, isFalse);

      // Navigate into the layered language view and choose `B2`.
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_langs_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_lang_level_en')),
      );
      await tester.pumpAndSettle();
      for (final lvl in const ['A1', 'A2', 'B1', 'B2', 'C1', 'C2']) {
        expect(find.byKey(ValueKey<String>('settings_cefr_$lvl')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey<String>('settings_cefr_B2')));
      await tester.pumpAndSettle();

      expect(langEvents.any((e) => e.languageCode == 'en' && e.cefrLevel == 'B2'), isTrue);
      final profile = await (db.select(db.languageProfiles)
            ..where((t) => t.languageCode.equals('en')))
          .getSingle();
      expect(profile.cefrLevel, 'B2');
      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      await tester.pumpAndSettle();

      // Switch appearance to dark.
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_appearance_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('settings_theme_dark')));
      await tester.pumpAndSettle();
      expect(container.read(settingsThemeModeProvider), ThemeMode.dark);
      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      await tester.pumpAndSettle();

      // Dictation deck config: batch 20 & exclude m1.
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_dictation_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_dictation_batch_20')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('settings_dictation_media_m1')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_dictation_media_m1')),
      );
      await tester.pumpAndSettle();

      final cfgRaw = await db.getSetting('dictation.config.en');
      expect(cfgRaw, isNotNull);
      final cfgMap = jsonDecode(cfgRaw!) as Map<String, dynamic>;
      expect(cfgMap['batchSize'], 20);
      expect(cfgMap['excludedMediaIds'], <String>['m1']);
      expect(
        libEvents.any((e) => e.reason == 'dictation_config_updated'),
        isTrue,
      );
      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      await tester.pumpAndSettle();

      // Clean cache via the compact root CTA (now opens confirmation modal).
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('settings_clean_cache_btn')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_clean_cache_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('清理本地缓存'), findsOneWidget);
      expect(tempCacheFile.existsSync(), isTrue);
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_clean_cache_confirm')),
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 20 && tempCacheFile.existsSync(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(tempCacheFile.existsSync(), isFalse);
    });

    testWidgets(
        'SettingsView selects Kyoto Paper & Braun Acoustic style presets and persists app.styleId (#19)',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            settingsDatabaseProvider.overrideWithValue(db),
            settingsEventBusProvider.overrideWithValue(eventBus),
            settingsLoggerProvider.overrideWithValue(logger),
            settingsStorageRootProvider.overrideWithValue(tempDir),
          ],
          child: Builder(
            builder: (ctx) {
              container = ProviderScope.containerOf(ctx);
              return EchoDeviceClassScope(
                deviceClass: const DeviceClass(
                  os: HostOperatingSystem.windows,
                  formFactor: DeviceFormFactor.desktop,
                  orientation: ScreenOrientation.landscape,
                ),
                child: MaterialApp(
                  theme: ThemeData.light().copyWith(
                    extensions: <ThemeExtension<dynamic>>[
                      EchoStyleRegistry.cobaltLight,
                    ],
                  ),
                  home: const Scaffold(
                    body: ProfileTabView(initialShowSettings: true),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_appearance_btn')),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('settings_style_kyoto')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_style_kyoto')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(settingsStyleIdProvider),
        EchoStyleRegistry.kyotoStyleId,
      );
      expect(await db.getSetting(SettingsRepository.styleIdKey), '"kyoto"');

      await tester.tap(
        find.byKey(const ValueKey<String>('settings_style_braun')),
      );
      await tester.pumpAndSettle();
      expect(
        container.read(settingsStyleIdProvider),
        EchoStyleRegistry.braunStyleId,
      );
      expect(await db.getSetting(SettingsRepository.styleIdKey), '"braun"');
    });

    testWidgets(
        'OnboardingFlowView 3-step flow updates CEFR, toggles live vocab preview (auto-add OFF), and supports skip (#20)',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 860));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      var finishCount = 0;
      await tester.pumpWidget(
        wrapSettingsApp(
          child: OnboardingFlowView(onFinished: () => finishCount++),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: pick B2 via the six-color CEFR accordion and advance.
      expect(find.text('选择学习语言与水平'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('onboarding_progress_0')),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('onboarding_cefr_B2')),
      );
      await tester.tap(find.byKey(const ValueKey<String>('onboarding_cefr_B2')));
      await tester.pumpAndSettle();
      final profile = await (db.select(db.languageProfiles)
            ..where((t) => t.languageCode.equals('en')))
          .getSingle();
      expect(profile.cefrLevel, 'B2');

      await tester.tap(find.byKey(const ValueKey<String>('onboarding_next_btn')));
      await tester.pumpAndSettle();

      // Step 2: live subtitle preview reacts to switches (auto-add defaults OFF).
      expect(find.text('生词识别预览'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('onboarding_live_preview')),
        findsOneWidget,
      );
      final autoAdd = tester.widget<SwitchListTile>(
        find.byKey(const ValueKey<String>('onboarding_vocab_autoadd_switch')),
      );
      expect(autoAdd.value, isFalse);

      // The V6 preview keeps the fixed sentence and C1 token in one RichText.
      final preview = find.byKey(
        const ValueKey<String>('onboarding_live_preview'),
      );
      expect(
        find.descendant(
          of: preview,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is RichText &&
                widget.text.toPlainText().contains('to take on board'),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: preview,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is RichText &&
                widget.text.toPlainText().contains('cartographer'),
          ),
        ),
        findsOneWidget,
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey<String>('onboarding_vocab_blind_switch')),
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_vocab_blind_switch')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('onboarding_next_btn')));
      await tester.pumpAndSettle();

      // Step 3: capability cards + finish CTA marks onboarding complete.
      expect(find.text('核心能力速览'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('onboarding_finish_btn')),
      );
      await tester.pumpAndSettle();
      expect(finishCount, 1);
      expect(
        await SettingsRepository(db: db).loadOnboardingCompleted(),
        isTrue,
      );
    });

    testWidgets(
        'SettingsView hides legacy gateway card and shows built-in subtitle providers (#149)',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            settingsDatabaseProvider.overrideWithValue(db),
            settingsEventBusProvider.overrideWithValue(eventBus),
            settingsLoggerProvider.overrideWithValue(logger),
            settingsStorageRootProvider.overrideWithValue(tempDir),
          ],
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[
                EchoStyleRegistry.cobaltLight,
              ],
            ),
            home: const Scaffold(
              body: ProfileTabView(initialShowSettings: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_subtitles_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_models_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('settings_gateway_card')),
        findsNothing,
      );
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_subtitle_providers_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('OpenSubtitles'), findsOneWidget);
    });

    testWidgets(
        'SettingsView moves cover scraper to dedicated 刮削器 subpage with provider list and reorderable 首选刮削源',
        timeout: const Timeout(Duration(seconds: 30)),
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            settingsDatabaseProvider.overrideWithValue(db),
            settingsEventBusProvider.overrideWithValue(eventBus),
            settingsLoggerProvider.overrideWithValue(logger),
            settingsStorageRootProvider.overrideWithValue(tempDir),
          ],
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[
                EchoStyleRegistry.cobaltLight,
              ],
            ),
            home: const Scaffold(
              body: ProfileTabView(initialShowSettings: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scraperNav =
          find.byKey(const ValueKey<String>('settings_nav_scraper_btn'));
      expect(scraperNav, findsOneWidget);
      await tester.ensureVisible(scraperNav);
      await tester.tap(scraperNav);
      await tester.pumpAndSettle();

      expect(find.text('刮削器'), findsOneWidget);
      expect(find.text('首选刮削源'), findsOneWidget);
      expect(find.text('自动推荐'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('settings_cover_scraper_card')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('settings_tmdb_key_btn')),
        findsNothing,
      );
      // TMDB is unconfigured & disabled -> excluded from 首选刮削源 and test disabled.
      expect(
        find.byKey(const ValueKey<String>('settings_cover_preferred_builtin_cover_tmdb')),
        findsNothing,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.byKey(const ValueKey<String>('settings_cover_test_builtin_cover_tmdb')),
            )
            .onPressed,
        isNull,
      );

      // Move iTunes above TVmaze and verify persistence + 首选 badge.
      final moveUpItunes = find.byKey(
        const ValueKey<String>('settings_cover_move_up_builtin_cover_itunes'),
      );
      await tester.ensureVisible(moveUpItunes);
      await tester.tap(moveUpItunes);
      await tester.pumpAndSettle();

      final coverProviders = (await ServiceProviderStore(db: db)
              .listByDomain(ServiceDomains.coverScraper))
          .valueOrNull!;
      expect(coverProviders.first.instanceId, 'builtin_cover_itunes');
      expect(
        find.byKey(
          const ValueKey<String>('settings_cover_preferred_badge_builtin_cover_itunes'),
        ),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey<String>('settings_back_btn')));
      await tester.pumpAndSettle();
      expect(find.text('iTunes ›'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_subtitles_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_nav_models_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('settings_cover_scraper_card')),
        findsNothing,
      );
    });
  });
}
