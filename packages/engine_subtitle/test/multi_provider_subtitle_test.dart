import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

Uint8List _buildZip(Map<String, Uint8List> files) {
  final archive = Archive();
  for (final entry in files.entries) {
    archive.addFile(ArchiveFile(entry.key, entry.value.length, entry.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('OsdbFileHasher', () {
    test('produces identical 16-char hex hash across bytes, File, and ByteRangeReader', () async {
      final data = Uint8List(200 * 1024);
      for (var i = 0; i < data.length; i++) {
        data[i] = (i * 31 + 7) & 0xff;
      }

      final bytesRes = OsdbFileHasher.hashBytes(data);
      expect(bytesRes.isOk, isTrue);
      final expectedHash = bytesRes.valueOrNull!;
      expect(expectedHash.length, 16);
      expect(RegExp(r'^[0-9a-f]{16}$').hasMatch(expectedHash), isTrue);

      final tmpDir = await Directory.systemTemp.createTemp('osdb_hash_test_');
      try {
        final f = File('${tmpDir.path}${Platform.pathSeparator}sample.mp4');
        await f.writeAsBytes(data, flush: true);
        final fileRes = await OsdbFileHasher.hashFile(f);
        expect(fileRes.valueOrNull, expectedHash);
      } finally {
        await tmpDir.delete(recursive: true);
      }

      final rangeRes = await OsdbFileHasher.hashFromRangeReader(
        fileSize: data.length,
        readRange: (offset, length) async => Ok<Uint8List, EchoError>(
          Uint8List.sublistView(data, offset, offset + length),
        ),
      );
      expect(rangeRes.valueOrNull, expectedHash);
    });

    test('rejects files smaller than 64KB', () {
      final res = OsdbFileHasher.hashBytes(Uint8List(1024));
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
    });
  });

  group('SubtitleArchiveExtractor (Isolate ZIP & magic guards)', () {
    test('passes plain SRT through unchanged', () async {
      final raw = Uint8List.fromList(
        utf8.encode('1\n00:00:01,000 --> 00:00:03,000\nHello world.\n'),
      );
      final res = await SubtitleArchiveExtractor.extract(
        bytes: raw,
        fileName: 'friends.en.srt',
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.length, 1);
      expect(res.valueOrNull!.first.fileName, 'friends.en.srt');
      expect(res.valueOrNull!.first.isRecommended, isTrue);
    });

    test('extracts multi-file ZIP, ignores __MACOSX & traversal, ranks by S/E and language', () async {
      final srt = Uint8List.fromList(
        utf8.encode('1\n00:00:01,000 --> 00:00:02,000\nHi\n'),
      );
      final zipBytes = _buildZip(<String, Uint8List>{
        '__MACOSX/._Friends.S01E02.en.srt': srt,
        '../escape.srt': srt,
        'readme.txt': Uint8List.fromList(utf8.encode('notes')),
        'Friends.S01E01.zh.srt': srt,
        'Friends.S01E02.en.srt': srt,
      });

      final res = await SubtitleArchiveExtractor.extract(
        bytes: zipBytes,
        fileName: 'pack.zip',
        preferredLanguage: 'en',
        season: 1,
        episode: 2,
      );
      expect(res.isOk, isTrue);
      final entries = res.valueOrNull!;
      expect(entries.length, 2);
      expect(entries.first.fileName, 'Friends.S01E02.en.srt');
      expect(entries.first.isRecommended, isTrue);
      expect(entries.any((e) => e.fileName.contains('escape')), isFalse);
    });

    test('returns EchoErrorCode.unsupportedFormat for RAR and 7z magic headers', () async {
      final rarBytes = Uint8List.fromList(<int>[0x52, 0x61, 0x72, 0x21, 0x1A, 0x07]);
      final rarRes = await SubtitleArchiveExtractor.extract(
        bytes: rarBytes,
        fileName: 'sub.rar',
      );
      expect(rarRes.errorOrNull?.code, EchoErrorCode.unsupportedFormat);

      final sevenZBytes =
          Uint8List.fromList(<int>[0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0x00]);
      final sevenZRes = await SubtitleArchiveExtractor.extract(
        bytes: sevenZBytes,
        fileName: 'sub.7z',
      );
      expect(sevenZRes.errorOrNull?.code, EchoErrorCode.unsupportedFormat);
    });
  });

  group('EchoHttpSubtitleProvider (optional Bearer auth & SSRF guard)', () {
    test('omits Authorization header when secret is empty and sends Bearer when configured', () async {
      final seenAuth = <String?>[];
      final mockClient = MockClient((req) async {
        seenAuth.add(req.headers['Authorization']);
        if (req.url.path == '/health') {
          return http.Response(jsonEncode(<String, Object?>{'ok': true}), 200);
        }
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[
              <String, Object?>{
                'id': 'c1',
                'provider': 'assrt',
                'title': 'Friends.S01E01.srt',
                'language': 'en',
                'format': 'srt',
                'downloadCount': 12,
                'releaseName': 'Friends.S01E01',
                'downloadToken': 'tok-1',
              },
            ],
            'cached': false,
          }),
          200,
        );
      });

      final secrets = InMemorySecretStore();
      const noKeyInst = ServiceProviderInstance(
        instanceId: 'echo-no-key',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.echoHttpSubtitle,
        displayName: 'Open Echo',
        enabled: true,
        config: <String, Object?>{'baseUrl': 'https://gateway.example.com'},
      );
      final noKeyProvider = EchoHttpSubtitleProvider(
        instance: noKeyInst,
        secretStore: secrets,
        httpClient: mockClient,
      );
      expect((await noKeyProvider.checkHealth()).isOk, isTrue);
      expect(seenAuth.last, isNull);

      final ref = (await secrets.putSecret(plaintext: 'my-secret-key')).valueOrNull!;
      final keyedProvider = EchoHttpSubtitleProvider(
        instance: noKeyInst.copyWith(
          instanceId: 'echo-with-key',
          credentialRef: ref,
        ),
        secretStore: secrets,
        httpClient: mockClient,
      );
      final searchRes = await keyedProvider.search(
        const SubtitleSearchQuery(rawQuery: 'Friends'),
      );
      expect(searchRes.isOk, isTrue);
      expect(searchRes.valueOrNull!.items.length, 1);
      expect(seenAuth.last, 'Bearer my-secret-key');
    });

    test('blocks private localhost URL unless allowPrivateNetwork is true', () async {
      final mockClient = MockClient(
        (_) async => http.Response(jsonEncode(<String, Object?>{'ok': true}), 200),
      );
      final secrets = InMemorySecretStore();
      final blockedProvider = EchoHttpSubtitleProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'local-blocked',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: 'Local',
          enabled: true,
          config: <String, Object?>{'baseUrl': 'http://127.0.0.1:8787'},
        ),
        secretStore: secrets,
        httpClient: mockClient,
      );
      expect(
        (await blockedProvider.checkHealth()).errorOrNull?.code,
        EchoErrorCode.permissionDenied,
      );

      final allowedProvider = EchoHttpSubtitleProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'local-ok',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.echoHttpSubtitle,
          displayName: 'Local Allowed',
          enabled: true,
          config: <String, Object?>{
            'baseUrl': 'http://127.0.0.1:8787',
            'allowPrivateNetwork': true,
          },
        ),
        secretStore: secrets,
        httpClient: mockClient,
      );
      expect((await allowedProvider.checkHealth()).isOk, isTrue);
    });
  });

  group('AssrtSubtitleProvider', () {
    test('prioritizes filelist direct .srt link over archive URL', () async {
      final requestedUrls = <String>[];
      final mockClient = MockClient((req) async {
        requestedUrls.add(req.url.toString());
        if (req.url.path.contains('/sub/detail')) {
          return http.Response(
            jsonEncode(<String, Object?>{
              'sub': <String, Object?>{
                'subs': <Map<String, Object?>>[
                  <String, Object?>{
                    'url': 'https://file.assrt.net/archive.rar',
                    'filename': 'archive.rar',
                    'filelist': <Map<String, Object?>>[
                      <String, Object?>{
                        'f': 'Friends.S01E01.chs&eng.srt',
                        'url': 'https://file.assrt.net/direct_single.srt',
                      },
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response('1\n00:00:01,000 --> 00:00:02,000\nHello\n', 200);
      });

      final secrets = InMemorySecretStore();
      final ref = (await secrets.putSecret(plaintext: 'assrt-tok')).valueOrNull!;
      final provider = AssrtSubtitleProvider(
        instance: ServiceProviderInstance(
          instanceId: 'official_sub_assrt',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.assrtOfficial,
          displayName: 'Assrt 伪射手',
          enabled: true,
          credentialRef: ref,
        ),
        secretStore: secrets,
        httpClient: mockClient,
      );

      final dl = await provider.download(
        const OnlineSubtitleCandidate(
          id: 'assrt_99',
          provider: 'assrt',
          title: 'Friends',
          language: 'zh',
          format: 'srt',
          downloadCount: 0,
          releaseName: 'Friends',
          downloadToken: '99',
        ),
      );
      expect(dl.isOk, isTrue);
      expect(dl.valueOrNull!.fileName, 'Friends.S01E01.chs&eng.srt');
      expect(requestedUrls.last, 'https://file.assrt.net/direct_single.srt');
    });
  });

  group('ImdbIdResolver, Wyzie, OSv3 & SubtitleSearchAggregator', () {
    test('resolves IMDb ID once with cache, fans out concurrently, isolates partial errors, and retries single provider', () async {
      var tvmazeCalls = 0;
      var osCalls = 0;
      final mockClient = MockClient((req) async {
        final host = req.url.host;
        if (host == 'api.tvmaze.com') {
          tvmazeCalls++;
          return http.Response(
            jsonEncode(<Map<String, Object?>>[
              <String, Object?>{
                'show': <String, Object?>{
                  'externals': <String, Object?>{'imdb': 'tt0108778'},
                },
              },
            ]),
            200,
          );
        }
        if (host == 'sub.wyzie.io') {
          return http.Response(
            jsonEncode(<Map<String, Object?>>[
              <String, Object?>{
                'id': 'w1',
                'url': 'https://sub.wyzie.io/dl/w1.srt',
                'format': 'srt',
                'language': 'en',
                'display': 'English',
                'media': 'Friends',
              },
            ]),
            200,
          );
        }
        if (host == 'opensubtitles-v3.strem.io') {
          osCalls++;
          if (osCalls == 1) {
            return http.Response('Service Unavailable', 503);
          }
          expect(req.url.path, contains('tt0108778:1:2'));
          expect(req.url.path, contains('videoHash=0123456789abcdef'));
          return http.Response(
            jsonEncode(<String, Object?>{
              'subtitles': <Map<String, Object?>>[
                <String, Object?>{
                  'id': 'os1',
                  'lang': 'eng',
                  'm': 'h',
                  'subtitleFileName': 'Friends.S01E02.1080p.BluRay.srt',
                  'releaseFormat': 'BluRay',
                  'url': 'https://subs5.strem.io/os1.srt',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('Not Found', 404);
      });

      final resolver = ImdbIdResolver(httpClient: mockClient);
      final aggregator = SubtitleSearchAggregator(imdbResolver: resolver);

      final wyzie = WyzieSubtitleProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'builtin_sub_wyzie',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.wyzieSubs,
          displayName: 'Wyzie Subs',
          enabled: true,
        ),
        httpClient: mockClient,
      );
      final osv3 = OpenSubtitlesPublicProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'builtin_sub_osv3',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.openSubtitlesPublic,
          displayName: 'OpenSubtitles 公共索引',
          enabled: true,
        ),
        httpClient: mockClient,
      );

      const query = SubtitleSearchQuery(
        rawQuery: 'Friends S01E02',
        cleanedTitle: 'Friends',
        season: 1,
        episode: 2,
        language: 'en',
        osdbHash: '0123456789abcdef',
      );

      final events = await aggregator
          .searchStream(providers: <SubtitleSearchProvider>[wyzie, osv3], query: query)
          .toList();

      expect(tvmazeCalls, 1);
      final succeeded = events.whereType<ProviderSearchSucceeded>().toList();
      final failed = events.whereType<ProviderSearchFailed>().toList();
      expect(succeeded.length, 1);
      expect(succeeded.first.result.instanceId, 'builtin_sub_wyzie');
      expect(succeeded.first.result.items.length, 1);
      expect(failed.length, 1);
      expect(failed.first.instanceId, 'builtin_sub_osv3');

      // Retry single failed provider uses cached IMDb ID (tvmazeCalls stays 1!)
      final retryEvent = await aggregator.retryProvider(
        provider: osv3,
        query: query,
      );
      expect(tvmazeCalls, 1);
      expect(retryEvent, isA<ProviderSearchSucceeded>());
      final retriedItems =
          (retryEvent as ProviderSearchSucceeded).result.items;
      expect(retriedItems.length, 1);
      expect(retriedItems.first.title, 'Friends.S01E02.1080p.BluRay');
      expect(retriedItems.first.title, isNot(contains('#os1')));
      expect(retriedItems.first.matchHint, '精准匹配');
    });
  });

  group('OpenAiCompatibleTranslationProvider', () {
    test('translates cues preserving exact indices and supports keyless local endpoint', () async {
      String? authHeader;
      final mockClient = MockClient((req) async {
        authHeader = req.headers['Authorization'];
        return http.Response(
          jsonEncode(<String, Object?>{
            'choices': <Map<String, Object?>>[
              <String, Object?>{
                'message': <String, Object?>{
                  'content': jsonEncode(<String, Object?>{
                    'translations': <Map<String, Object?>>[
                      <String, Object?>{'index': 0, 'text': '你好，世界。'},
                      <String, Object?>{'index': 1, 'text': '今天天气很好。'},
                    ],
                  }),
                },
              },
            ],
          }),
          200,
          headers: const <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final provider = OpenAiCompatibleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'ai-ollama',
          domain: ServiceDomains.subtitleTranslation,
          typeId: ProviderTypeIds.openAiCompatibleTranslate,
          displayName: 'Local Ollama',
          enabled: true,
          config: <String, Object?>{
            'baseUrl': 'http://127.0.0.1:11434/v1',
            'model': 'qwen2.5',
            'allowPrivateNetwork': true,
          },
        ),
        secretStore: InMemorySecretStore(),
        httpClient: mockClient,
      );

      final res = await provider.translateBatch(
        sourceLang: 'en',
        targetLang: 'zh',
        items: const <GatewayTranslationCue>[
          GatewayTranslationCue(index: 0, text: 'Hello, world.'),
          GatewayTranslationCue(index: 1, text: 'Nice weather today.'),
        ],
      );
      expect(res.isOk, isTrue);
      expect(authHeader, isNull);
      expect(res.valueOrNull!.translations[0].text, '你好，世界。');
      expect(res.valueOrNull!.translations[1].text, '今天天气很好。');
    });
  });
}
