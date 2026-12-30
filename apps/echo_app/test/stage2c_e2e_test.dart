import 'dart:convert';
import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'support/echo_app_test_bootstrap.dart';
import 'support/test_dictionary_port.dart';

Future<void> _openTrackManagerFromStage(WidgetTester tester) async {
  final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
  expect(stage, findsOneWidget);
  final spot = tester.getRect(stage).topLeft + const Offset(10, 10);
  await tester.tapAt(
    spot,
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await tester.pumpAndSettle();
}

void main() {
  late Directory tempDir;
  late EchoDatabase db;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_stage2c_e2e_');
    db = EchoDatabase.inMemory();
  });

  tearDown(() async {
    await db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  group('Stage 2C E2E (#23, #24)', () {
    testWidgets(
      'online search binds subtitle from empty guide and Smart Translation caches permanently across reopen',
      timeout: const Timeout(Duration(seconds: 30)),
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final videoFile = File('${tempDir.path}/Horizon_S01E01.mp4')
          ..writeAsBytesSync(<int>[1, 2, 3, 4]);
        final now = DateTime.now().toUtc().millisecondsSinceEpoch;
        await db.into(db.mediaItems).insert(
              MediaItemsCompanion.insert(
                id: 'm-e2e-2c',
                mediaType: 'video',
                title: 'Horizon_S01E01',
                sourceScheme: 'local',
                sourceUri: videoFile.path,
                updatedAt: now,
              ),
            );

        var translateCalls = 0;
        final mockClient = MockClient((req) async {
          if (req.url.path == '/v1/subtitles/search') {
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, dynamic>{
                  'items': <Map<String, dynamic>>[
                    <String, dynamic>{
                      'id': 'os-30',
                      'provider': 'opensubtitles',
                      'title': 'Horizon.S01E01.EN.srt',
                      'language': 'en',
                      'format': 'srt',
                      'downloadCount': 12500,
                      'releaseName': 'Horizon.S01E01',
                      'downloadToken': 'tok-horizon-1',
                    },
                  ],
                  'cached': true,
                  'warnings': <String>[],
                }),
              ),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          if (req.url.path == '/v1/subtitles/download') {
            const srt =
                '1\n00:00:00,500 --> 00:00:05,000\nHorizon shimmers beyond the bright dawn.\n';
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, dynamic>{
                  'fileName': 'Horizon.S01E01.EN.srt',
                  'format': 'srt',
                  'encoding': 'base64',
                  'contentBase64': base64Encode(utf8.encode(srt)),
                  'cached': false,
                }),
              ),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          if (req.url.path == '/v1/translate') {
            translateCalls++;
            final body = jsonDecode(req.body) as Map<String, dynamic>;
            final items =
                (body['items'] as List<dynamic>).cast<Map<String, dynamic>>();
            return http.Response.bytes(
              utf8.encode(
                jsonEncode(<String, dynamic>{
                  'translations': items
                      .map(
                        (i) => <String, dynamic>{
                          'index': i['index'],
                          'text': '地平线在晨光中闪烁。',
                        },
                      )
                      .toList(growable: false),
                  'cachedCount': 0,
                  'translatedCount': items.length,
                }),
              ),
              200,
              headers: const <String, String>{
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
          return http.Response('Not Found', 404);
        });

        final providerStore = ServiceProviderStore(db: db);
        await providerStore.ensureSeededAndMigrated();
        await providerStore.saveInstance(
          const ServiceProviderInstance(
            instanceId: 'custom_sub_e2e',
            domain: ServiceDomains.subtitleSearch,
            typeId: ProviderTypeIds.echoHttpSubtitle,
            displayName: 'E2E 字幕源',
            enabled: true,
            priority: 1,
            config: <String, Object?>{'baseUrl': 'https://api.echospeak.app'},
          ),
        );
        await providerStore.saveInstance(
          const ServiceProviderInstance(
            instanceId: 'custom_tx_e2e',
            domain: ServiceDomains.subtitleTranslation,
            typeId: ProviderTypeIds.echoHttpTranslate,
            displayName: 'E2E 翻译源',
            enabled: true,
            priority: 1,
            config: <String, Object?>{'baseUrl': 'https://api.echospeak.app'},
          ),
        );

        final bundle = SqliteStorageBundle.inMemory(rootDir: tempDir);
        addTearDown(bundle.closeAll);

        await tester.pumpWidget(
          ProviderScope(
            overrides: <Override>[
              ...buildEchoAppTestOverrides(
                  dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
                database: db,
                storageBundle: bundle,
                storageRoot: tempDir,
                initialActiveLibraryId: StudyLibraryId.en,
                assetStringLoader: (path) async => File(path).readAsStringSync(),
                mediaEngine: FakeMediaEngine(),
                vfsHttpClient: mockClient,
                outboundDnsLookup: (_) async => <InternetAddress>[
                  InternetAddress('93.184.216.34'),
                ],
                animateDictationBreathing: false,
              ),
              playerAudioEnvelopeExtractorProvider.overrideWithValue(null),
              playerComputeOsdbHashProvider.overrideWithValue(null),
            ],
            child: const EchoApp(),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open unsubtitled video in Library -> Detail -> Player
        await tester.tap(find.text('Horizon_S01E01'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await tester.pumpAndSettle();
        expect(find.byType(IntensivePlayerView), findsOneWidget);

        // 2. Verify the empty subtitle state shows text only (no 3 shortcut
        // buttons, #229), then open the subtitle manager and bind an online
        // subtitle to the primary slot.
        expect(find.text('当前资源尚未绑定字幕'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('empty_sub_online_btn')),
          findsNothing,
        );
        await _openTrackManagerFromStage(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_primary_slot_card')),
        );
        await tester.pumpAndSettle();
        final onlineBtn =
            find.byKey(const ValueKey<String>('sub_online_fallback_btn'));
        await tester.ensureVisible(onlineBtn);
        await tester.tap(onlineBtn);
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey<String>('online_sub_query_input')),
          'Horizon S01E01',
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('online_sub_search_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('online_sub_bind_os-30')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('shimmers'), findsOneWidget);
        expect(await db.searchSubtitleFts('Horizon'), hasLength(1));

        // 3. Generate Smart Translation secondary track
        await _openTrackManagerFromStage(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();
        final translateBtn =
            find.byKey(const ValueKey<String>('sub_smart_translate_btn'));
        await tester.ensureVisible(translateBtn);
        await tester.tap(translateBtn);
        await tester.pumpAndSettle();
        expect(translateCalls, 1);

        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('地平线在晨光中闪烁。'), findsWidgets);

        // 4. Exit back to detail and reopen player -> zero network calls & cache hit
        await tester.tap(find.byKey(const ValueKey<String>('player_back_btn')));
        await tester.pump(const Duration(seconds: 3));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('detail_play_cta')));
        await tester.pumpAndSettle();

        expect(find.text('地平线在晨光中闪烁。'), findsWidgets);
        expect(translateCalls, 1);

        await _openTrackManagerFromStage(tester);
        await tester.tap(
          find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
        );
        await tester.pumpAndSettle();
        await tester.ensureVisible(translateBtn);
        await tester.tap(translateBtn);
        await tester.pumpAndSettle();
        expect(translateCalls, 1);
        expect(find.text('已应用本地翻译缓存'), findsOneWidget);
      },
    );
  });
}
