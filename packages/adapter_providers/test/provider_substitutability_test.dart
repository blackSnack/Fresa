import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_providers/adapter_providers.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

/// Shared contract runner for [SubtitleSearchProvider] (Real HTTP vs InMemory).
void _runSubtitleSearchContract({
  required String name,
  required Future<SubtitleSearchProvider> Function() buildProvider,
}) {
  test('[$name] search returns candidates + warnings, respects CancelToken, and probes health honestly', () async {
    final provider = await buildProvider();
    final res = await provider.search(
      const SubtitleSearchQuery(
        rawQuery: 'Friends S01E01',
        cleanedTitle: 'Friends',
        season: 1,
        episode: 1,
        language: 'en',
        imdbId: 'tt0108778',
      ),
    );
    expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
    final payload = res.valueOrNull!;
    expect(payload.instanceId, provider.instance.instanceId);
    expect(payload.items, isNotEmpty);
    expect(payload.warnings, contains('sample-warning'));

    final cancelled = CancelToken()..cancel('abort');
    final cancelRes = await provider.search(
      const SubtitleSearchQuery(rawQuery: 'Friends'),
      cancelToken: cancelled,
    );
    expect(cancelRes.errorOrNull?.code, EchoErrorCode.cancelled);

    expect(provider is HealthCheckable, isTrue);
    final probe = await (provider as HealthCheckable).checkHealth();
    expect(probe.isOk, isTrue);
    expect(probe.valueOrNull, isTrue);
  });
}

/// Shared contract runner for [SubtitleTranslationProvider] (Real HTTP vs InMemory).
void _runSubtitleTranslationContract({
  required String name,
  required Future<SubtitleTranslationProvider> Function() buildOkProvider,
  required Future<SubtitleTranslationProvider> Function() buildMissingCueProvider,
}) {
  test('[$name] translates aligned cues, rejects missing cues with zero backfill, and probes health', () async {
    final okProvider = await buildOkProvider();
    final okRes = await okProvider.translateBatch(
      sourceLang: 'en',
      targetLang: 'zh',
      items: const <GatewayTranslationCue>[
        GatewayTranslationCue(index: 0, text: 'Hello'),
        GatewayTranslationCue(index: 1, text: 'World'),
      ],
    );
    expect(okRes.isOk, isTrue, reason: '${okRes.errorOrNull}');
    expect(
      okRes.valueOrNull!.translations.map((c) => c.text).toList(),
      equals(<String>['你好', '世界']),
    );
    expect(okProvider is HealthCheckable, isTrue);
    expect((await (okProvider as HealthCheckable).checkHealth()).isOk, isTrue);

    final missingProvider = await buildMissingCueProvider();
    final missingRes = await missingProvider.translateBatch(
      sourceLang: 'en',
      targetLang: 'zh',
      items: const <GatewayTranslationCue>[
        GatewayTranslationCue(index: 0, text: 'Hello'),
        GatewayTranslationCue(index: 1, text: 'World'),
      ],
    );
    expect(missingRes.isErr, isTrue);
    expect(missingRes.errorOrNull!.code, EchoErrorCode.invalidInput);
    expect(missingRes.errorOrNull!.message, contains('漏句'));
  });
}

/// Shared contract runner for [CoverScraperProvider] (Real HTTP vs InMemory).
void _runCoverScraperContract({
  required String name,
  required Future<List<CoverScraperProvider>> Function() buildOrderedProviders,
}) {
  test('[$name] respects persisted priority order, hits first non-empty source, and probes health', () async {
    final ordered = await buildOrderedProviders();
    final res = await CoverScraperOrchestrator.searchCandidates(
      seriesTitle: 'Friends S01',
      orderedProviders: ordered,
    );
    expect(res.isOk, isTrue, reason: '${res.errorOrNull}');
    expect(res.valueOrNull, isNotEmpty);
    expect(res.valueOrNull!.first.sourceLabel, 'iTunes');

    for (final provider in ordered) {
      expect(provider is HealthCheckable, isTrue);
      expect((await (provider as HealthCheckable).checkHealth()).isOk, isTrue);
    }
  });
}

void main() {
  group('Dual-implementation contract #1: SubtitleSearchProvider', () {
    _runSubtitleSearchContract(
      name: 'adapter_providers EchoHttpSubtitleProvider',
      buildProvider: () async {
        final client = MockClient((req) async {
          if (req.url.path == '/health') {
            return http.Response('{"ok":true}', 200);
          }
          return http.Response(
            jsonEncode(<String, Object?>{
              'items': <Map<String, Object?>>[
                <String, Object?>{
                  'id': 'c1',
                  'provider': 'echo_http',
                  'title': 'Friends.S01E01.srt',
                  'language': 'en',
                  'format': 'srt',
                  'downloadCount': 12,
                  'releaseName': 'Friends.S01E01',
                  'downloadToken': 'tok-1',
                },
              ],
              'cached': false,
              'warnings': <String>['sample-warning'],
            }),
            200,
          );
        });
        return EchoHttpSubtitleProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'echo_sub_1',
            domain: ServiceDomains.subtitleSearch,
            typeId: ProviderTypeIds.echoHttpSubtitle,
            displayName: 'Echo Sub',
            enabled: true,
            config: <String, Object?>{'baseUrl': 'https://sub.example.com'},
          ),
          secretStore: InMemorySecretStore(),
          httpClient: client,
        );
      },
    );

    _runSubtitleSearchContract(
      name: 'engine_subtitle InMemorySubtitleSearchProvider',
      buildProvider: () async => InMemorySubtitleSearchProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_sub_1',
          domain: ServiceDomains.subtitleSearch,
          typeId: 'fake.subtitle.memory',
          displayName: 'Memory Sub',
          enabled: true,
        ),
        searchHandler: (_, __) async =>
            const Ok<SubtitleProviderSearchResult, EchoError>(
          SubtitleProviderSearchResult(
            instanceId: 'mem_sub_1',
            typeId: 'fake.subtitle.memory',
            providerName: 'Memory Sub',
            items: <OnlineSubtitleCandidate>[
              OnlineSubtitleCandidate(
                id: 'm1',
                provider: 'memory',
                instanceId: 'mem_sub_1',
                providerLabel: 'Memory Sub',
                title: 'Friends.S01E01.srt',
                language: 'en',
                format: 'srt',
                downloadCount: 0,
                releaseName: 'Friends.S01E01',
                downloadToken: 'tok-mem',
              ),
            ],
            warnings: <String>['sample-warning'],
          ),
        ),
      ),
    );
  });

  group('Dual-implementation contract #2: SubtitleTranslationProvider', () {
    _runSubtitleTranslationContract(
      name: 'adapter_providers OpenAiCompatibleTranslationProvider',
      buildOkProvider: () async {
        final client = MockClient((req) async {
          if (req.url.path.endsWith('/models')) {
            return http.Response('{"data":[]}', 200);
          }
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'choices': <Map<String, Object?>>[
                  <String, Object?>{
                    'message': <String, Object?>{
                      'content': jsonEncode(<String, Object?>{
                        'translations': <Map<String, Object?>>[
                          <String, Object?>{'index': 0, 'text': '你好'},
                          <String, Object?>{'index': 1, 'text': '世界'},
                        ],
                      }),
                    },
                  },
                ],
              }),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        });
        return OpenAiCompatibleTranslationProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'ai_tx_ok',
            domain: ServiceDomains.subtitleTranslation,
            typeId: ProviderTypeIds.openAiCompatibleTranslate,
            displayName: 'OpenAI OK',
            enabled: true,
            config: <String, Object?>{
              'baseUrl': 'https://api.example.com/v1',
              'model': 'gpt-4o-mini',
            },
          ),
          secretStore: InMemorySecretStore(),
          httpClient: client,
        );
      },
      buildMissingCueProvider: () async {
        final client = MockClient((req) async {
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(<String, Object?>{
                'choices': <Map<String, Object?>>[
                  <String, Object?>{
                    'message': <String, Object?>{
                      'content': jsonEncode(<String, Object?>{
                        'translations': <Map<String, Object?>>[
                          <String, Object?>{'index': 0, 'text': '你好'},
                        ],
                      }),
                    },
                  },
                ],
              }),
            ),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        });
        return OpenAiCompatibleTranslationProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'ai_tx_missing',
            domain: ServiceDomains.subtitleTranslation,
            typeId: ProviderTypeIds.openAiCompatibleTranslate,
            displayName: 'OpenAI Missing',
            enabled: true,
            config: <String, Object?>{
              'baseUrl': 'https://api.example.com/v1',
              'model': 'gpt-4o-mini',
            },
          ),
          secretStore: InMemorySecretStore(),
          httpClient: client,
        );
      },
    );

    _runSubtitleTranslationContract(
      name: 'engine_subtitle InMemorySubtitleTranslationProvider',
      buildOkProvider: () async => InMemorySubtitleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_tx_ok',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: 'Mem OK',
          enabled: true,
        ),
        translateHandler: (_, __, ___, ____) async =>
            const Ok<GatewayTranslationResponse, EchoError>(
          GatewayTranslationResponse(
            translations: <GatewayTranslationCue>[
              GatewayTranslationCue(index: 0, text: '你好'),
              GatewayTranslationCue(index: 1, text: '世界'),
            ],
            cachedCount: 0,
            translatedCount: 2,
          ),
        ),
      ),
      buildMissingCueProvider: () async => InMemorySubtitleTranslationProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'mem_tx_miss',
          domain: ServiceDomains.subtitleTranslation,
          typeId: 'fake.translation.memory',
          displayName: 'Mem Missing',
          enabled: true,
        ),
        translateHandler: (_, __, ___, ____) async =>
            const Err<GatewayTranslationResponse, EchoError>(
          EchoError(code: EchoErrorCode.invalidInput, message: 'Mem 漏句'),
        ),
      ),
    );
  });

  group('Dual-implementation contract #3: CoverScraperProvider', () {
    _runCoverScraperContract(
      name: 'adapter_providers Itunes + TvMaze',
      buildOrderedProviders: () async {
        final client = MockClient((req) async {
          if (req.url.host == 'itunes.apple.com') {
            return http.Response(
              jsonEncode(<String, Object?>{
                'results': <Map<String, Object?>>[
                  <String, Object?>{
                    'collectionName': 'Friends, Season 1',
                    'releaseDate': '1994-09-22T07:00:00Z',
                    'artworkUrl100':
                        'https://is1-ssl.mzstatic.com/image/100x100bb.jpg',
                  },
                ],
              }),
              200,
            );
          }
          if (req.url.host == 'api.tvmaze.com') {
            return http.Response(
              jsonEncode(<String, Object?>{'id': 1}),
              200,
            );
          }
          return http.Response('[]', 200);
        });
        return <CoverScraperProvider>[
          ItunesCoverProvider(
            instance: const ServiceProviderInstance(
              instanceId: 'builtin_cover_itunes',
              domain: ServiceDomains.coverScraper,
              typeId: ProviderTypeIds.itunesCover,
              displayName: 'iTunes',
              enabled: true,
              priority: 10,
            ),
            httpClient: client,
          ),
          TvMazeCoverProvider(
            instance: const ServiceProviderInstance(
              instanceId: 'builtin_cover_tvmaze',
              domain: ServiceDomains.coverScraper,
              typeId: ProviderTypeIds.tvmazeCover,
              displayName: 'TVmaze',
              enabled: true,
              priority: 20,
            ),
            httpClient: client,
          ),
        ];
      },
    );

    _runCoverScraperContract(
      name: 'engine_media InMemoryCoverScraperProvider',
      buildOrderedProviders: () async => <CoverScraperProvider>[
        InMemoryCoverScraperProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'mem_cov_1',
            domain: ServiceDomains.coverScraper,
            typeId: 'fake.cover.memory',
            displayName: 'iTunes',
            enabled: true,
            priority: 10,
          ),
          searchHandler: (_, __) async =>
              const Ok<List<ScrapedCoverCandidate>, EchoError>(
            <ScrapedCoverCandidate>[
              ScrapedCoverCandidate(
                title: 'Friends',
                imageUrl: 'https://img.example.com/friends.jpg',
                sourceLabel: 'iTunes',
              ),
            ],
          ),
        ),
        InMemoryCoverScraperProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'mem_cov_2',
            domain: ServiceDomains.coverScraper,
            typeId: 'fake.cover.memory',
            displayName: 'TVmaze',
            enabled: true,
            priority: 20,
          ),
        ),
      ],
    );
  });

  group('Real HTTP adapter probes, SSRF, auth & no fake health success', () {
    test('probeProviderHealth refuses disabled, unconfigured, and non-HealthCheckable providers', () async {
      final registry = ServiceProviderRegistry();
      registry.register(
        descriptor: const ServiceProviderDescriptor(
          typeId: 'fake.subtitle.no_probe',
          domain: ServiceDomains.subtitleSearch,
          defaultDisplayName: 'No Probe',
          subtitle: '',
          builtIn: false,
        ),
        factory: (inst) => UnsupportedProbeSubtitleProvider(instance: inst),
      );
      final secrets = InMemorySecretStore();
      registerAllBuiltInContentProviders(
        registry,
        secretStore: secrets,
        httpClient: MockClient((_) async => http.Response('ok', 200)),
      );

      final disabledRes = await probeProviderHealth(
        registry,
        const ServiceProviderInstance(
          instanceId: 'd1',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.openSubtitlesPublic,
          displayName: 'OS',
          enabled: false,
        ),
      );
      expect(disabledRes.isErr, isTrue);

      final unconfiguredRes = await probeProviderHealth(
        registry,
        const ServiceProviderInstance(
          instanceId: 'u1',
          domain: ServiceDomains.coverScraper,
          typeId: ProviderTypeIds.tmdbCover,
          displayName: 'TMDB',
          enabled: true,
        ),
      );
      expect(unconfiguredRes.isErr, isTrue);

      final unsupportedRes = await probeProviderHealth(
        registry,
        const ServiceProviderInstance(
          instanceId: 'n1',
          domain: ServiceDomains.subtitleSearch,
          typeId: 'fake.subtitle.no_probe',
          displayName: 'No Probe',
          enabled: true,
        ),
      );
      expect(unsupportedRes.isErr, isTrue);
      expect(unsupportedRes.errorOrNull!.code, EchoErrorCode.resourceUnavailable);
      expect(unsupportedRes.errorOrNull!.message, '不支持连通检测');
    });

    test('built-in subtitle & cover providers execute lightweight real health probes and fail on HTTP 401/503', () async {
      final secrets = InMemorySecretStore();
      final keyRef = (await secrets.putSecret(plaintext: 'valid-key')).valueOrNull!;
      final seenPaths = <String>[];
      var status = 200;

      final client = MockClient((req) async {
        seenPaths.add('${req.url.host}${req.url.path}');
        if (status != 200) {
          return http.Response('err', status);
        }
        if (req.url.host == 'opensubtitles-v3.strem.io') {
          return http.Response('{"id":"org.stremio.osv3"}', 200);
        }
        if (req.url.host == 'api.assrt.net') {
          return http.Response('{"status":0}', 200);
        }
        if (req.url.host == 'api.subdl.com') {
          return http.Response('{"status":true,"subtitles":[]}', 200);
        }
        if (req.url.host == 'api.opensubtitles.com') {
          return http.Response('{"data":{"output_formats":["srt"]}}', 200);
        }
        if (req.url.host == 'api.themoviedb.org') {
          return http.Response('{"images":{}}', 200);
        }
        if (req.url.host == 'api.tvmaze.com') {
          return http.Response('{"id":1}', 200);
        }
        if (req.url.host == 'itunes.apple.com') {
          return http.Response('{"results":[]}', 200);
        }
        return http.Response('{"data":[]}', 200);
      });

      final providers = <HealthCheckable>[
        OpenSubtitlesPublicProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'osv3',
            domain: ServiceDomains.subtitleSearch,
            typeId: ProviderTypeIds.openSubtitlesPublic,
            displayName: 'OS',
            enabled: true,
          ),
          httpClient: client,
        ),
        AssrtSubtitleProvider(
          instance: ServiceProviderInstance(
            instanceId: 'assrt',
            domain: ServiceDomains.subtitleSearch,
            typeId: ProviderTypeIds.assrtOfficial,
            displayName: 'Assrt',
            enabled: true,
            credentialRef: keyRef,
          ),
          secretStore: secrets,
          httpClient: client,
        ),
        SubDlSubtitleProvider(
          instance: ServiceProviderInstance(
            instanceId: 'subdl',
            domain: ServiceDomains.subtitleSearch,
            typeId: ProviderTypeIds.subdlOfficial,
            displayName: 'SubDL',
            enabled: true,
            credentialRef: keyRef,
          ),
          secretStore: secrets,
          httpClient: client,
        ),
        OpenSubtitlesOfficialProvider(
          instance: ServiceProviderInstance(
            instanceId: 'os_off',
            domain: ServiceDomains.subtitleSearch,
            typeId: ProviderTypeIds.openSubtitlesOfficial,
            displayName: 'OS Official',
            enabled: true,
            credentialRef: keyRef,
          ),
          secretStore: secrets,
          httpClient: client,
        ),
        OpenAiCompatibleTranslationProvider(
          instance: ServiceProviderInstance(
            instanceId: 'openai',
            domain: ServiceDomains.subtitleTranslation,
            typeId: ProviderTypeIds.openAiCompatibleTranslate,
            displayName: 'OpenAI',
            enabled: true,
            config: const <String, Object?>{
              'baseUrl': 'https://llm.example.com/v1',
              'model': 'gpt-4o-mini',
            },
            credentialRef: keyRef,
          ),
          secretStore: secrets,
          httpClient: client,
        ),
        TmdbCoverProvider(
          instance: ServiceProviderInstance(
            instanceId: 'tmdb',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.tmdbCover,
            displayName: 'TMDB',
            enabled: true,
            credentialRef: keyRef,
          ),
          secretStore: secrets,
          httpClient: client,
        ),
        TvMazeCoverProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'tvmaze',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.tvmazeCover,
            displayName: 'TVmaze',
            enabled: true,
          ),
          httpClient: client,
        ),
        ItunesCoverProvider(
          instance: const ServiceProviderInstance(
            instanceId: 'itunes',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.itunesCover,
            displayName: 'iTunes',
            enabled: true,
          ),
          httpClient: client,
        ),
      ];

      for (final p in providers) {
        expect((await p.checkHealth()).isOk, isTrue);
      }
      expect(seenPaths, contains('opensubtitles-v3.strem.io/manifest.json'));
      expect(seenPaths, contains('api.assrt.net/v1/user/quota'));
      expect(seenPaths, contains('api.subdl.com/api/v1/subtitles'));
      expect(seenPaths, contains('api.opensubtitles.com/api/v1/infos/formats'));
      expect(seenPaths, contains('llm.example.com/v1/models'));
      expect(seenPaths, contains('api.themoviedb.org/3/configuration'));
      expect(seenPaths, contains('api.tvmaze.com/shows/1'));
      expect(seenPaths, contains('itunes.apple.com/search'));

      status = 401;
      for (final p in providers) {
        expect((await p.checkHealth()).isErr, isTrue);
      }
    });

    test('OpenSubtitlesPublicProvider emits IMDb warning instead of silent empty list', () async {
      final osv3 = OpenSubtitlesPublicProvider(
        instance: const ServiceProviderInstance(
          instanceId: 'osv3',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.openSubtitlesPublic,
          displayName: 'OpenSubtitles',
          enabled: true,
        ),
        httpClient: MockClient((_) async => http.Response('{}', 200)),
      );
      final res = await osv3.search(
        const SubtitleSearchQuery(rawQuery: 'Local Podcast Ep 3'),
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.items, isEmpty);
      expect(res.valueOrNull!.warnings, isNotEmpty);
      expect(res.valueOrNull!.warnings.first, contains('IMDb'));
    });

    test('EchoHttpSubtitleProvider omits auth header without key, sends Bearer with key, and enforces SSRF', () async {
      final seenAuth = <String?>[];
      final client = MockClient((req) async {
        seenAuth.add(req.headers['Authorization']);
        return http.Response('{"ok":true,"items":[]}', 200);
      });
      final secrets = InMemorySecretStore();
      const baseInst = ServiceProviderInstance(
        instanceId: 'echo_1',
        domain: ServiceDomains.subtitleSearch,
        typeId: ProviderTypeIds.echoHttpSubtitle,
        displayName: 'Echo',
        enabled: true,
        config: <String, Object?>{'baseUrl': 'https://sub.example.com'},
      );
      final keyless = EchoHttpSubtitleProvider(
        instance: baseInst,
        secretStore: secrets,
        httpClient: client,
      );
      expect((await keyless.checkHealth()).isOk, isTrue);
      expect(seenAuth.last, isNull);

      final ref = (await secrets.putSecret(plaintext: 'tok-xyz')).valueOrNull!;
      final keyed = EchoHttpSubtitleProvider(
        instance: baseInst.copyWith(credentialRef: ref),
        secretStore: secrets,
        httpClient: client,
      );
      expect((await keyed.checkHealth()).isOk, isTrue);
      expect(seenAuth.last, 'Bearer tok-xyz');

      final blocked = EchoHttpSubtitleProvider(
        instance: baseInst.copyWith(
          config: const <String, Object?>{'baseUrl': 'http://127.0.0.1:8787'},
        ),
        secretStore: secrets,
        httpClient: client,
      );
      expect(
        (await blocked.checkHealth()).errorOrNull?.code,
        EchoErrorCode.permissionDenied,
      );
    });

    test('AssrtSubtitleProvider prioritizes direct filelist SRT link over archive URL', () async {
      final requestedUrls = <String>[];
      final client = MockClient((req) async {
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
                        'f': 'Friends.S01E01.srt',
                        'url': 'https://file.assrt.net/direct.srt',
                      },
                    ],
                  },
                ],
              },
            }),
            200,
          );
        }
        return http.Response.bytes(
          Uint8List.fromList('1\n00:00:01,000 --> 00:00:02,000\nHi\n'.codeUnits),
          200,
        );
      });
      final secrets = InMemorySecretStore();
      final ref = (await secrets.putSecret(plaintext: 'assrt-tok')).valueOrNull!;
      final provider = AssrtSubtitleProvider(
        instance: ServiceProviderInstance(
          instanceId: 'official_sub_assrt',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.assrtOfficial,
          displayName: 'Assrt',
          enabled: true,
          credentialRef: ref,
        ),
        secretStore: secrets,
        httpClient: client,
      );
      final dl = await provider.download(
        const OnlineSubtitleCandidate(
          id: 'assrt_1',
          provider: 'assrt',
          title: 'Friends',
          language: 'zh',
          format: 'srt',
          downloadCount: 0,
          releaseName: 'Friends',
          downloadToken: '1',
        ),
      );
      expect(dl.isOk, isTrue);
      expect(dl.valueOrNull!.fileName, 'Friends.S01E01.srt');
      expect(requestedUrls.last, 'https://file.assrt.net/direct.srt');
    });

    test('OpenSubtitlesOfficialProvider.download returns Err(invalidInput) on malformed JSON without throwing', () async {
      final secrets = InMemorySecretStore();
      final ref = (await secrets.putSecret(plaintext: 'os-key')).valueOrNull!;
      final provider = OpenSubtitlesOfficialProvider(
        instance: ServiceProviderInstance(
          instanceId: 'official_sub_opensubtitles',
          domain: ServiceDomains.subtitleSearch,
          typeId: ProviderTypeIds.openSubtitlesOfficial,
          displayName: 'OpenSubtitles Official',
          enabled: true,
          credentialRef: ref,
        ),
        secretStore: secrets,
        httpClient: MockClient((_) async => http.Response('not-json{{{', 200)),
      );
      final dl = await provider.download(
        const OnlineSubtitleCandidate(
          id: 'os_1',
          provider: 'opensubtitles',
          title: 'Demo.srt',
          language: 'en',
          format: 'srt',
          downloadCount: 0,
          releaseName: 'Demo',
          downloadToken: '123',
        ),
      );
      expect(dl.isErr, isTrue);
      expect(dl.errorOrNull!.code, EchoErrorCode.invalidInput);
    });

    test('HttpImdbIdResolver blocks redirects to private/loopback targets', () async {
      var hitLoopback = false;
      final client = MockClient((req) async {
        if (req.url.host == '127.0.0.1') {
          hitLoopback = true;
          return http.Response('secret', 200);
        }
        return http.Response(
          '',
          302,
          headers: const <String, String>{
            'location': 'http://127.0.0.1:9999/internal',
          },
        );
      });
      final resolver = HttpImdbIdResolver(
        httpClient: client,
        dnsLookup: (_) async => <InternetAddress>[
          InternetAddress('93.184.216.34'),
        ],
      );
      final imdb = await resolver.resolve(title: 'Redirected Show');
      expect(imdb.isOk, isTrue);
      expect(imdb.valueOrNull, isNull);
      expect(hitLoopback, isFalse);
    });

    test('OpenAiCompatibleTranslationProvider.translateBatch enforces injected dnsLookup', () async {
      var lookupCalls = 0;
      final secrets = InMemorySecretStore();
      final ref = (await secrets.putSecret(plaintext: 'sk-test')).valueOrNull!;
      final provider = OpenAiCompatibleTranslationProvider(
        instance: ServiceProviderInstance(
          instanceId: 'custom_ai_dns',
          domain: ServiceDomains.subtitleTranslation,
          typeId: ProviderTypeIds.openAiCompatibleTranslate,
          displayName: 'AI DNS Test',
          enabled: true,
          credentialRef: ref,
          config: const <String, Object?>{
            'baseUrl': 'https://llm.example.com/v1',
            'model': 'gpt-4o-mini',
          },
        ),
        secretStore: secrets,
        httpClient: MockClient((_) async => throw StateError('must not send')),
        dnsLookup: (_) async {
          lookupCalls++;
          return <InternetAddress>[InternetAddress('10.0.0.5')];
        },
      );
      final res = await provider.translateBatch(
        sourceLang: 'en',
        targetLang: 'zh',
        items: const <GatewayTranslationCue>[
          GatewayTranslationCue(index: 0, text: 'Hello'),
        ],
      );
      expect(lookupCalls, 1);
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.permissionDenied);
    });

    test('ValidatedProviderHttp strips sensitive headers on cross-origin redirect and cancels idle stream', () async {
      Map<String, String>? redirectedHeaders;
      final client = MockClient((req) async {
        if (req.url.host == 'origin.example.com') {
          return http.Response(
            '',
            302,
            headers: const <String, String>{
              'location': 'https://cdn.other.example.com/file.srt',
            },
          );
        }
        redirectedHeaders = Map<String, String>.of(req.headers);
        return http.Response('ok', 200);
      });
      final res = await ValidatedProviderHttp.send(
        client: client,
        method: 'POST',
        uri: Uri.parse('https://origin.example.com/download'),
        headers: const <String, String>{
          'Authorization': 'Bearer top-secret',
          'Api-Key': 'secret-key',
          'Cookie': 'sid=abc',
          'Accept': 'text/plain',
        },
        body: '{"id":1}',
        dnsLookup: (_) async => <InternetAddress>[
          InternetAddress('93.184.216.34'),
        ],
      );
      expect(res.isOk, isTrue);
      expect(redirectedHeaders, isNotNull);
      expect(redirectedHeaders!.containsKey('Authorization'), isFalse);
      expect(redirectedHeaders!.containsKey('Api-Key'), isFalse);
      expect(redirectedHeaders!.containsKey('Cookie'), isFalse);
      expect(redirectedHeaders!['Accept'], 'text/plain');

      final idleController = StreamController<List<int>>();
      addTearDown(idleController.close);
      final streamingClient = MockClient.streaming(
        (_, __) async => http.StreamedResponse(idleController.stream, 200),
      );
      final token = CancelToken();
      final pending = ValidatedProviderHttp.send(
        client: streamingClient,
        method: 'GET',
        uri: Uri.parse('https://origin.example.com/slow'),
        timeout: const Duration(seconds: 30),
        cancelToken: token,
        dnsLookup: (_) async => <InternetAddress>[
          InternetAddress('93.184.216.34'),
        ],
      );
      Future<void>.delayed(
        const Duration(milliseconds: 20),
        () => token.cancel('user cancelled'),
      );
      final cancelRes = await pending.timeout(const Duration(seconds: 2));
      expect(cancelRes.errorOrNull?.code, EchoErrorCode.cancelled);

      final neverCompletes = Completer<http.StreamedResponse>();
      final sendHangClient = MockClient.streaming(
        (_, __) => neverCompletes.future,
      );
      final sendToken = CancelToken();
      final sendPending = ValidatedProviderHttp.send(
        client: sendHangClient,
        method: 'GET',
        uri: Uri.parse('https://origin.example.com/hang'),
        timeout: const Duration(seconds: 30),
        cancelToken: sendToken,
        dnsLookup: (_) async => <InternetAddress>[
          InternetAddress('93.184.216.34'),
        ],
      );
      Future<void>.delayed(
        const Duration(milliseconds: 20),
        () => sendToken.cancel('abort send'),
      );
      final sendCancelRes =
          await sendPending.timeout(const Duration(seconds: 2));
      expect(sendCancelRes.errorOrNull?.code, EchoErrorCode.cancelled);
    });

    test('ValidatedProviderHttp discards response streams on 3xx redirects and oversized content-length', () async {
      var redirectStreamCancelled = false;
      var oversizedStreamCancelled = false;
      final sc = StreamController<List<int>>(
        onCancel: () => redirectStreamCancelled = true,
      );
      final big = StreamController<List<int>>(
        onCancel: () => oversizedStreamCancelled = true,
      );
      addTearDown(sc.close);
      addTearDown(big.close);
      final client = MockClient.streaming((req, _) async {
        if (req.url.path == '/redir') {
          return http.StreamedResponse(
            sc.stream,
            302,
            headers: const <String, String>{
              'location': 'https://origin.example.com/big',
            },
          );
        }
        return http.StreamedResponse(
          big.stream,
          200,
          headers: const <String, String>{'content-length': '99999999'},
        );
      });
      final res = await ValidatedProviderHttp.send(
        client: client,
        method: 'GET',
        uri: Uri.parse('https://origin.example.com/redir'),
        dnsLookup: (_) async => <InternetAddress>[
          InternetAddress('93.184.216.34'),
        ],
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.invalidInput);
      expect(redirectStreamCancelled, isTrue);
      expect(oversizedStreamCancelled, isTrue);
    });
  });
}
