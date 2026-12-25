import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_providers/adapter_providers.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/cover_asset_replacer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('MediaTitleParser (via CoverScraperService)', () {
    test('cleans Chinese season suffix and extracts English episode title fallback', () {
      final parsed = MediaTitleParser.parse(
        '无耻之徒-S01',
        fallbackTitle:
            'Shameless.US.S01E01.2011.1080p.Blu-ray.x265.10bit.AC3 £ cXcY@FRDS',
      );
      expect(parsed.rankedQueries.first, equals('无耻之徒'));
      expect(parsed.rankedQueries, contains('Shameless US'));
      expect(parsed.rankedQueries, contains('Shameless'));
    });

    test('strips brackets, codecs, and episode markers cleanly', () {
      final parsed = MediaTitleParser.parse(
        '[Fansub] Breaking.Bad.Season.1.1080p.WEB-DL.x264',
      );
      expect(parsed.rankedQueries.first, equals('Breaking Bad'));
    });
  });

  group('CoverScraperService driven strictly by service_provider_instances (#149)', () {
    test('follows persisted provider priority order instead of hardcoded [tmdb, tvmaze, itunes]', () async {
      final calledHosts = <String>[];
      final client = MockClient((req) async {
        calledHosts.add(req.url.host);
        if (req.url.host == 'itunes.apple.com') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'results': <Map<String, Object?>>[
                <String, Object?>{
                  'collectionName': 'The Bear, Season 1',
                  'releaseDate': '2022-06-23T07:00:00Z',
                  'artworkUrl100':
                      'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('[]', 200);
      });

      final secrets = InMemorySecretStore();
      final tmdbRef = (await secrets.putSecret(plaintext: 'tmdb-key')).valueOrNull!;
      final registry = ServiceProviderRegistry();
      registerBuiltInCoverScraperProviders(
        registry,
        secretStore: secrets,
        httpClient: client,
      );

      final service = CoverScraperService(httpClient: client);
      final res = await service.searchCandidates(
        seriesTitle: 'The Bear',
        registry: registry,
        instances: <ServiceProviderInstance>[
          ServiceProviderInstance(
            instanceId: 'builtin_cover_tmdb',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.tmdbCover,
            displayName: 'TMDB',
            enabled: true,
            priority: 30,
            credentialRef: tmdbRef,
          ),
          const ServiceProviderInstance(
            instanceId: 'builtin_cover_tvmaze',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.tvmazeCover,
            displayName: 'TVmaze',
            enabled: false,
            priority: 20,
          ),
          const ServiceProviderInstance(
            instanceId: 'builtin_cover_itunes',
            domain: ServiceDomains.coverScraper,
            typeId: ProviderTypeIds.itunesCover,
            displayName: 'iTunes',
            enabled: true,
            priority: 10,
          ),
        ],
      );

      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.single.sourceLabel, 'iTunes');
      expect(res.valueOrNull!.single.imageUrl, contains('600x600bb.jpg'));
      expect(calledHosts, equals(<String>['itunes.apple.com']));
    });

    test('downloadImage rejects non-image payloads and returns bytes for JPEG/PNG', () async {
      final jpegBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2]);
      final client = MockClient((req) async {
        if (req.url.path.endsWith('.jpg')) {
          return http.Response.bytes(
            jpegBytes,
            200,
            headers: <String, String>{'content-type': 'image/jpeg'},
          );
        }
        return http.Response(
          '<html>error</html>',
          200,
          headers: <String, String>{'content-type': 'text/html'},
        );
      });

      final service = CoverScraperService(httpClient: client);
      final okRes = await service.downloadImage('https://example.com/poster.jpg');
      expect(okRes.isOk, isTrue);
      expect(okRes.valueOrNull, equals(jpegBytes));

      final badRes = await service.downloadImage('https://example.com/bad');
      expect(badRes.isErr, isTrue);
    });
  });

  group('replaceContainerCoverWithLedger (#149)', () {
    test('releases old unshared cover ref and deletes its file when replacing series cover', () async {
      final tempDir = await Directory.systemTemp.createTemp('echo_cover_ledger_');
      final bundle = SqliteStorageBundle.open(
        rootDir: tempDir,
        eventBus: DomainEventBus(),
      );
      try {
        await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
        final created = (await bundle.containerAndGroup.createContainer(
          StudyLibraryId.en,
          kind: MediaContainerKind.series,
          title: 'Ledger Series',
        ))
            .valueOrNull!;

        final oldBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 1, 1]);
        final newBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 2, 2, 2]);

        final firstSha = (await replaceContainerCoverWithLedger(
          libraryId: StudyLibraryId.en,
          containerId: created.id,
          bytes: oldBytes,
          mimeType: 'image/jpeg',
          extension: 'jpg',
          assetLedger: bundle.assetLedger,
          containers: bundle.containerAndGroup,
        ))
            .valueOrNull!;
        final firstBlob = (await bundle.assetLedger.getAssetBlob(
          StudyLibraryId.en,
          firstSha,
        ))
            .valueOrNull!;
        expect(await bundle.paths.resolveRelativeFile(firstBlob.localRelPath).exists(), isTrue);

        final secondSha = (await replaceContainerCoverWithLedger(
          libraryId: StudyLibraryId.en,
          containerId: created.id,
          bytes: newBytes,
          mimeType: 'image/jpeg',
          extension: 'jpg',
          assetLedger: bundle.assetLedger,
          containers: bundle.containerAndGroup,
        ))
            .valueOrNull!;
        expect(secondSha, isNot(firstSha));

        final oldRefs = (await bundle.assetLedger.listAssetRefs(
          StudyLibraryId.en,
          firstSha,
        ))
            .valueOrNull!;
        expect(oldRefs, isEmpty);
        expect(
          await bundle.paths.resolveRelativeFile(firstBlob.localRelPath).exists(),
          isFalse,
        );

        final newRefs = (await bundle.assetLedger.listAssetRefs(
          StudyLibraryId.en,
          secondSha,
        ))
            .valueOrNull!;
        expect(newRefs, hasLength(1));
        expect(newRefs.single.ownerKind, AssetOwnerKind.container);
        expect(newRefs.single.ownerId, created.id);
      } finally {
        await bundle.closeAll();
        await tempDir.delete(recursive: true);
      }
    });
  });
}
