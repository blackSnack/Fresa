import 'dart:convert';
import 'dart:typed_data';

import 'package:echo_app/src/cover_scraper_service.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('SeriesTitleParser', () {
    test('cleans Chinese season suffix and extracts English episode title fallback', () {
      final queries = SeriesTitleParser.extractSearchQueries(
        seriesTitle: '无耻之徒-S01',
        sampleEpisodeTitle:
            'Shameless.US.S01E01.2011.1080p.Blu-ray.x265.10bit.AC3 £ cXcY@FRDS',
      );

      expect(queries.first, equals('无耻之徒'));
      expect(queries, contains('Shameless US'));
      expect(queries, contains('Shameless'));
    });

    test('strips brackets, codecs, and episode markers cleanly', () {
      final queries = SeriesTitleParser.extractSearchQueries(
        seriesTitle: '[Fansub] Breaking.Bad.Season.1.1080p.WEB-DL.x264',
      );

      expect(queries.first, equals('Breaking Bad'));
    });
  });

  group('CoverScraperService', () {
    test('auto mode queries TVmaze with fallback episode name when Chinese title returns empty', () async {
      final requestedUrls = <Uri>[];
      final client = MockClient((req) async {
        requestedUrls.add(req.url);
        if (req.url.host == 'api.tvmaze.com') {
          final q = req.url.queryParameters['q'] ?? '';
          if (q.toLowerCase().contains('shameless')) {
            return http.Response(
              jsonEncode([
                {
                  'show': {
                    'name': 'Shameless',
                    'premiered': '2011-01-09',
                    'image': {
                      'medium': 'https://static.tvmaze.com/medium/shameless.jpg',
                      'original': 'https://static.tvmaze.com/original/shameless.jpg',
                    },
                  },
                },
              ]),
              200,
              headers: {'content-type': 'application/json'},
            );
          }
          return http.Response('[]', 200);
        }
        return http.Response('{"results":[]}', 200);
      });

      final service = CoverScraperService(httpClient: client);
      final res = await service.searchCandidates(
        seriesTitle: '无耻之徒-S01',
        sampleEpisodeTitle:
            'Shameless.US.S01E01.2011.1080p.Blu-ray.x265.10bit.AC3',
        settings: const CoverScraperSettings(),
      );

      expect(res.isOk, isTrue);
      final candidates = res.valueOrNull!;
      expect(candidates, isNotEmpty);
      expect(candidates.first.title, equals('Shameless'));
      expect(candidates.first.year, equals('2011'));
      expect(candidates.first.sourceLabel, equals('TVmaze'));
      expect(
        candidates.first.imageUrl,
        equals('https://static.tvmaze.com/original/shameless.jpg'),
      );
      expect(requestedUrls.any((u) => u.host == 'api.tvmaze.com'), isTrue);
    });

    test('iTunes fallback upgrades artwork resolution to 600x600', () async {
      final client = MockClient((req) async {
        if (req.url.host == 'itunes.apple.com') {
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'collectionName': 'The Bear, Season 1',
                  'releaseDate': '2022-06-23T07:00:00Z',
                  'artworkUrl100':
                      'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200);
      });

      final service = CoverScraperService(httpClient: client);
      final res = await service.searchCandidates(
        seriesTitle: 'The Bear',
        settings: const CoverScraperSettings(
          provider: CoverScraperSource.itunes,
        ),
      );

      expect(res.isOk, isTrue);
      final candidates = res.valueOrNull!;
      expect(candidates, hasLength(1));
      expect(candidates.first.sourceLabel, equals('iTunes'));
      expect(candidates.first.imageUrl, contains('600x600bb.jpg'));
    });

    test('TMDB uses bearer or api_key parameter when configured', () async {
      Uri? capturedUri;
      final client = MockClient((req) async {
        if (req.url.host == 'api.themoviedb.org') {
          capturedUri = req.url;
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'name': '无耻之徒',
                  'first_air_date': '2011-01-09',
                  'poster_path': '/shameless.jpg',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
          );
        }
        return http.Response('[]', 200);
      });

      final service = CoverScraperService(httpClient: client);
      final res = await service.searchCandidates(
        seriesTitle: '无耻之徒-S01',
        settings: const CoverScraperSettings(
          provider: CoverScraperSource.tmdb,
          tmdbApiKey: 'test-key-123',
        ),
      );

      expect(res.isOk, isTrue);
      expect(capturedUri?.queryParameters['api_key'], equals('test-key-123'));
      expect(
        res.valueOrNull!.first.imageUrl,
        equals('https://image.tmdb.org/t/p/w500/shameless.jpg'),
      );
    });

    test('downloadImage rejects non-image payloads and returns bytes for JPEG/PNG', () async {
      final jpegBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2]);
      final client = MockClient((req) async {
        if (req.url.path.endsWith('.jpg')) {
          return http.Response.bytes(
            jpegBytes,
            200,
            headers: {'content-type': 'image/jpeg'},
          );
        }
        return http.Response('<html>error</html>', 200,
            headers: {'content-type': 'text/html'});
      });

      final service = CoverScraperService(httpClient: client);
      final okRes =
          await service.downloadImage('https://example.com/poster.jpg');
      expect(okRes.isOk, isTrue);
      expect(okRes.valueOrNull, equals(jpegBytes));

      final badRes = await service.downloadImage('https://example.com/bad');
      expect(badRes.isErr, isTrue);
    });
  });
}
