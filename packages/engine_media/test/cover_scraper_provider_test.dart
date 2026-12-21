import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('CoverScraperProvider (#46)', () {
    test('registers TVmaze, iTunes, and TMDB onto ServiceProviderRegistry and reads TMDB key from SecretStore', () async {
      final secrets = InMemorySecretStore();
      final tmdbRef = (await secrets.putSecret(plaintext: 'tmdb-key-abc')).valueOrNull!;
      final requestedHosts = <String>[];

      final client = MockClient((req) async {
        requestedHosts.add(req.url.host);
        if (req.url.host == 'api.tvmaze.com') {
          return http.Response(
            jsonEncode(<Map<String, Object?>>[
              <String, Object?>{
                'show': <String, Object?>{
                  'name': 'Friends',
                  'premiered': '1994-09-22',
                  'image': <String, String>{
                    'original': 'https://img.example.com/friends.jpg',
                  },
                },
              },
            ]),
            200,
          );
        }
        if (req.url.host == 'api.themoviedb.org') {
          expect(req.url.queryParameters['api_key'], 'tmdb-key-abc');
          return http.Response(
            jsonEncode(<String, Object?>{
              'results': <Map<String, Object?>>[
                <String, Object?>{
                  'name': '老友记',
                  'poster_path': '/friends.jpg',
                  'first_air_date': '1994-09-22',
                },
              ],
            }),
            200,
            headers: const <String, String>{
              'content-type': 'application/json; charset=utf-8',
            },
          );
        }
        return http.Response('[]', 200);
      });

      final registry = ServiceProviderRegistry();
      registerBuiltInCoverScraperProviders(
        registry,
        secretStore: secrets,
        httpClient: client,
      );

      final providers = registry.buildForDomain<CoverScraperProvider>(
        ServiceDomains.coverScraper,
        <ServiceProviderInstance>[
          const ServiceProviderInstance(
            instanceId: 'builtin_cover_tvmaze',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.tvmazeCover,
            displayName: 'TVmaze',
            enabled: true,
            priority: 10,
          ),
          ServiceProviderInstance(
            instanceId: 'builtin_cover_tmdb',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.tmdbCover,
            displayName: 'TMDB',
            enabled: true,
            priority: 5,
            credentialRef: tmdbRef,
          ),
        ],
      );
      expect(providers.length, 2);
      expect(providers.first.instance.typeId, ProviderTypeIds.tmdbCover);

      final parsed = MediaTitleParser.parse('Friends.S01E01.1080p.mkv');
      final tmdbRes = await providers.first.searchCovers(query: parsed);
      expect(tmdbRes.isOk, isTrue);
      expect(tmdbRes.valueOrNull!.first.sourceLabel, 'TMDB');

      final tvmazeRes = await providers.last.searchCovers(query: parsed);
      expect(tvmazeRes.isOk, isTrue);
      expect(tvmazeRes.valueOrNull!.first.sourceLabel, 'TVmaze');
    });
  });
}
