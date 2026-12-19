import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('HttpSubtitleGatewayClient (#24)', () {
    test('calls /v1/subtitles/search, /v1/subtitles/download, /v1/translate and maps 429 & CancelToken', () async {
      var rateLimited = false;
      final client = MockClient((req) async {
        if (rateLimited) {
          return http.Response('Too Many Requests', 429, headers: <String, String>{
            'retry-after': '12',
          });
        }
        if (req.url.path == '/v1/subtitles/search') {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'items': <Map<String, dynamic>>[
                <String, dynamic>{
                  'id': 'os-10',
                  'provider': 'opensubtitles',
                  'title': 'Inception.srt',
                  'language': 'en',
                  'format': 'srt',
                  'downloadCount': 999,
                  'releaseName': 'Inception.BluRay',
                  'downloadToken': 'tok-10',
                },
              ],
              'cached': true,
              'warnings': <String>[],
            }),
            200,
          );
        }
        if (req.url.path == '/v1/subtitles/download') {
          const srt = '1\n00:00:01,000 --> 00:00:03,000\nDream within a dream.\n';
          return http.Response(
            jsonEncode(<String, dynamic>{
              'fileName': 'Inception.srt',
              'format': 'srt',
              'encoding': 'base64',
              'contentBase64': base64Encode(utf8.encode(srt)),
              'cached': false,
            }),
            200,
          );
        }
        if (req.url.path == '/v1/translate') {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final items = (body['items'] as List<dynamic>).cast<Map<String, dynamic>>();
          return http.Response(
            jsonEncode(<String, dynamic>{
              'translations': items
                  .map(
                    (i) => <String, dynamic>{
                      'index': i['index'],
                      'text': '[ZH] ${i['text']}',
                    },
                  )
                  .toList(growable: false),
              'cachedCount': 0,
              'translatedCount': items.length,
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final gateway = HttpSubtitleGatewayClient(
        baseUrl: 'https://api.echospeak.app',
        httpClient: client,
      );

      final searchRes = await gateway.searchSubtitles(query: 'Inception');
      expect(searchRes.isOk, isTrue);
      expect(searchRes.valueOrNull!.cached, isTrue);
      expect(searchRes.valueOrNull!.items.single.downloadToken, 'tok-10');

      final dlRes = await gateway.downloadSubtitle(
        provider: 'opensubtitles',
        downloadToken: 'tok-10',
      );
      expect(dlRes.isOk, isTrue);
      expect(utf8.decode(dlRes.valueOrNull!.bytes), contains('Dream within a dream.'));

      final transRes = await gateway.translateBatch(
        sourceLang: 'en',
        targetLang: 'zh',
        items: const <GatewayTranslationCue>[
          GatewayTranslationCue(index: 0, text: 'Hello'),
        ],
      );
      expect(transRes.isOk, isTrue);
      expect(transRes.valueOrNull!.translations.single.text, '[ZH] Hello');

      rateLimited = true;
      final limitRes = await gateway.searchSubtitles(query: 'Inception');
      expect(limitRes.errorOrNull?.code, EchoErrorCode.networkError);

      final cancelled = CancelToken()..cancel('user aborted');
      final cancelRes = await gateway.searchSubtitles(
        query: 'Inception',
        cancelToken: cancelled,
      );
      expect(cancelRes.errorOrNull?.code, EchoErrorCode.cancelled);

      final unconfigured = HttpSubtitleGatewayClient(baseUrl: '', httpClient: client);
      final unconfiguredRes = await unconfigured.searchSubtitles(query: 'Inception');
      expect(unconfiguredRes.isErr, isTrue);
      expect(unconfiguredRes.errorOrNull?.code, EchoErrorCode.invalidInput);
      expect(unconfiguredRes.errorOrNull?.message, contains('尚未配置'));

      final healthyClient = MockClient((req) async {
        if (req.url.path == '/health') {
          return http.Response('{"ok":true}', 200);
        }
        return http.Response('Not Found', 404);
      });
      final healthyGw = HttpSubtitleGatewayClient(
        baseUrl: 'https://gw.example.com/',
        httpClient: healthyClient,
      );
      expect((await healthyGw.checkHealth()).isOk, isTrue);
    });
  });

  group('SmartTranslationService & permanent local cache (#24)', () {
    late EchoDatabase db;

    setUp(() {
      db = EchoDatabase.inMemory();
    });

    tearDown(() async {
      await db.close();
    });

    test('chunks batches, emits progress, binds ai_translate secondary track + FTS5, and hits 0-network cache on repeat', () async {
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-trans-1',
              mediaType: 'video',
              title: 'Sample Episode',
              sourceScheme: 'local',
              sourceUri: '/tmp/sample.mp4',
              updatedAt: now,
            ),
          );

      const srt = '''
1
00:00:01,000 --> 00:00:02,000
Line one here.

2
00:00:03,000 --> 00:00:04,000
Line two here.

3
00:00:05,000 --> 00:00:06,000
Line three here.

4
00:00:07,000 --> 00:00:08,000
Line four here.

5
00:00:09,000 --> 00:00:10,000
Line five here.
''';
      final repo = SubtitleRepository(db: db);
      await repo.bindLocalSubtitle(
        mediaId: 'm-trans-1',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(srt)),
        fileName: 'online_ep.srt',
        originType: SubtitleOriginType.onlineDl,
      );

      final primaryBinding = (await (db.select(db.subtitleBindings)
                ..where(
                  (t) =>
                      t.mediaId.equals('m-trans-1') &
                      t.slot.equals(SubtitleSlot.primaryTarget.dbValue),
                ))
              .getSingle());
      expect(primaryBinding.originType, SubtitleOriginType.onlineDl.dbValue);

      var gatewayCalls = 0;
      final client = MockClient((req) async {
        if (req.url.path == '/v1/translate') {
          gatewayCalls++;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          final items = (body['items'] as List<dynamic>).cast<Map<String, dynamic>>();
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, dynamic>{
                'translations': items
                    .map(
                      (i) => <String, dynamic>{
                        'index': i['index'],
                        'text': '译文_${i['text']}',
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

      final gateway = HttpSubtitleGatewayClient(
        baseUrl: 'https://api.echospeak.app',
        httpClient: client,
      );
      final service = SmartTranslationService(
        repository: repo,
        gateway: gateway,
        batchSize: 2,
      );

      final progressEvents = <TaskProgress>[];
      final res1 = await service.translateMediaSecondaryTrack(
        mediaId: 'm-trans-1',
        targetLanguageCode: 'zh',
        onProgress: progressEvents.add,
      );

      expect(res1.isOk, isTrue, reason: '${res1.errorOrNull}');
      final outcome1 = res1.valueOrNull!;
      expect(outcome1.fromLocalCache, isFalse);
      expect(outcome1.networkBatchCount, 3); // 5 cues / batchSize 2 => 3 requests
      expect(gatewayCalls, 3);
      expect(progressEvents.last.isDone, isTrue);
      expect(outcome1.track.secondaryOriginType, SubtitleOriginType.aiTranslate.dbValue);
      expect(outcome1.track.cues.first.translation, '译文_Line one here.');
      expect(await db.searchSubtitleFts('译文_Line'), hasLength(5));

      // Second call hits permanent local cache with ZERO gateway calls!
      final res2 = await service.translateMediaSecondaryTrack(
        mediaId: 'm-trans-1',
        targetLanguageCode: 'zh',
      );
      expect(res2.isOk, isTrue);
      final outcome2 = res2.valueOrNull!;
      expect(outcome2.fromLocalCache, isTrue);
      expect(outcome2.networkBatchCount, 0);
      expect(gatewayCalls, 3);
    });
  });
}
