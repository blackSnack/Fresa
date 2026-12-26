import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_providers/adapter_providers.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final class _FakeProbe implements MediaMetadataProbe {
  _FakeProbe(this._handler);

  final Future<Result<MediaMetadata, EchoError>> Function(
    String sourceUri,
    String mediaType,
  ) _handler;
  final List<String> probedUris = <String>[];

  @override
  Future<Result<MediaMetadata, EchoError>> probe(
    String sourceUri, {
    required String mediaType,
    CancelToken? cancelToken,
  }) {
    probedUris.add(sourceUri);
    return _handler(sourceUri, mediaType);
  }
}

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;
  late EchoLogger logger;
  var scraperHttpCalls = 0;
  late CoverScraperService scraper;
  late ServiceProviderRegistry registry;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_cover_backfill_');
    bundle = SqliteStorageBundle.open(
      rootDir: tempDir,
      eventBus: DomainEventBus(),
    );
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.zh);
    logger = EchoLogger(
      logDirectory: Directory('${tempDir.path}${Platform.pathSeparator}logs'),
    );
    scraperHttpCalls = 0;
    final mockClient = MockClient((req) async {
      scraperHttpCalls++;
      return http.Response('[]', 200);
    });
    scraper = CoverScraperService(httpClient: mockClient);
    registry = ServiceProviderRegistry();
  });

  tearDown(() async {
    await bundle.closeAll();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('preserves existing valid standalone video cover without probing or scraping', () async {
    final existingJpeg =
        Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x10, 0x20]);
    final item = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Existing Cover Video',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: r'C:\Videos\existing.mp4',
        durationMs: 12000,
      ),
    ))
        .valueOrNull!;
    final stored = (await bundle.assetLedger.putAssetBytes(
      StudyLibraryId.en,
      bytes: existingJpeg,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      ownerKind: AssetOwnerKind.media,
      ownerId: item.id,
    ))
        .valueOrNull!;
    await bundle.mediaLibrary.updateMediaCover(
      StudyLibraryId.en,
      item.id,
      stored.sha256,
    );

    final probe = _FakeProbe(
      (_, __) async => const Ok<MediaMetadata, EchoError>(
        MediaMetadata(durationMs: 99999),
      ),
    );
    final changed = await backfillSplitDbLibraryEntryMetadata(
      libraryId: StudyLibraryId.en,
      mediaLibrary: bundle.mediaLibrary,
      containerAndGroup: bundle.containerAndGroup,
      assetLedger: bundle.assetLedger,
      serviceProviderStore: bundle.serviceProviderStore,
      probe: probe,
      entry: LibraryEntry(
        id: item.id,
        isContainer: false,
        mediaType: 'video',
        title: item.title,
        sourceScheme: 'local',
        sourceLabel: '本地',
        durationMs: 12000,
        lastPositionMs: 0,
        updatedAt: item.updatedAt,
        sourceStatus: MediaSourceStatus.available,
        coverBlobHash: stored.sha256,
        sourceUri: item.sourceUri,
      ),
      bookmarkService: const LocalPathBookmarkService(),
      scraper: scraper,
      scraperSettings: const CoverScraperSettings(
        enabled: true,
        autoScrapeOnImport: true,
      ),
      contentRegistry: registry,
      logger: logger,
    );

    expect(changed, isFalse);
    expect(probe.probedUris, isEmpty);
    expect(scraperHttpCalls, 0);
    final after = (await bundle.mediaLibrary.getMediaItem(
      StudyLibraryId.en,
      item.id,
    ))
        .valueOrNull!;
    expect(after.coverBlobHash, stored.sha256);
    expect(
      (await bundle.assetLedger.readAssetBytes(
        StudyLibraryId.en,
        stored.sha256,
      ))
          .valueOrNull,
      equals(existingJpeg),
    );
  });

  test('series backfill reuses valid existing episode cover without re-probing and keeps multi-owner refs isolated to active library', () async {
    final epCover =
        Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x33, 0x44]);
    final series = (await bundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.series,
      title: 'Existing Ep Cover Series',
    ))
        .valueOrNull!;
    final ep1 = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'Ep1',
        containerId: series.id,
        episodeOrder: 1,
        sourceScheme: MediaSourceScheme.local,
        sourceUri: r'C:\Videos\ep1.mp4',
        durationMs: 10000,
      ),
    ))
        .valueOrNull!;
    final stored = (await bundle.assetLedger.putAssetBytes(
      StudyLibraryId.en,
      bytes: epCover,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      ownerKind: AssetOwnerKind.media,
      ownerId: ep1.id,
    ))
        .valueOrNull!;
    await bundle.mediaLibrary.updateMediaCover(
      StudyLibraryId.en,
      ep1.id,
      stored.sha256,
    );

    final probe = _FakeProbe(
      (_, __) async => const Ok<MediaMetadata, EchoError>(
        MediaMetadata(durationMs: 10000),
      ),
    );
    final changed = await backfillSplitDbLibraryEntryMetadata(
      libraryId: StudyLibraryId.en,
      mediaLibrary: bundle.mediaLibrary,
      containerAndGroup: bundle.containerAndGroup,
      assetLedger: bundle.assetLedger,
      serviceProviderStore: bundle.serviceProviderStore,
      probe: probe,
      entry: LibraryEntry(
        id: series.id,
        isContainer: true,
        mediaType: 'series',
        title: series.title,
        sourceScheme: 'local',
        sourceLabel: '本地',
        durationMs: 10000,
        lastPositionMs: 0,
        updatedAt: series.updatedAt,
        sourceStatus: MediaSourceStatus.available,
        episodeCount: 1,
        sourceUri: ep1.sourceUri,
      ),
      bookmarkService: const LocalPathBookmarkService(),
      scraper: scraper,
      scraperSettings: const CoverScraperSettings(
        enabled: false,
        autoScrapeOnImport: false,
      ),
      contentRegistry: registry,
      logger: logger,
    );

    expect(changed, isTrue);
    expect(probe.probedUris, isEmpty);
    final updatedContainer = (await bundle.containerAndGroup.getContainer(
      StudyLibraryId.en,
      series.id,
    ))
        .valueOrNull!;
    expect(updatedContainer.coverBlobHash, stored.sha256);

    final refs = (await bundle.assetLedger.listAssetRefs(
      StudyLibraryId.en,
      stored.sha256,
    ))
        .valueOrNull!;
    expect(
      refs.map((r) => r.ownerKind).toSet(),
      containsAll(<AssetOwnerKind>[
        AssetOwnerKind.media,
        AssetOwnerKind.container,
      ]),
    );

    // Cross-library isolation: zh library has zero bytes for this hash.
    expect(
      (await bundle.assetLedger.readAssetBytes(
        StudyLibraryId.zh,
        stored.sha256,
      ))
          .valueOrNull,
      isNull,
    );
  });

  test('series backfill preserves existing episode cover when filling missing episode duration', () async {
    final epCover =
        Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x55, 0x66]);
    final newFrame =
        Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x99, 0x88]);
    final series = (await bundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.series,
      title: 'Duration Only Series',
    ))
        .valueOrNull!;
    final ep1 = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      NewMediaItemRequest(
        mediaType: 'video',
        title: 'Ep1',
        containerId: series.id,
        episodeOrder: 1,
        sourceScheme: MediaSourceScheme.local,
        sourceUri: r'C:\Videos\ep1_dur.mp4',
        durationMs: 0,
      ),
    ))
        .valueOrNull!;
    final stored = (await bundle.assetLedger.putAssetBytes(
      StudyLibraryId.en,
      bytes: epCover,
      mimeType: 'image/jpeg',
      extension: 'jpg',
      ownerKind: AssetOwnerKind.media,
      ownerId: ep1.id,
    ))
        .valueOrNull!;
    await bundle.mediaLibrary.updateMediaCover(
      StudyLibraryId.en,
      ep1.id,
      stored.sha256,
    );

    final probe = _FakeProbe(
      (_, __) async => Ok<MediaMetadata, EchoError>(
        MediaMetadata(durationMs: 24000, firstFrameJpeg: newFrame),
      ),
    );
    final changed = await backfillSplitDbLibraryEntryMetadata(
      libraryId: StudyLibraryId.en,
      mediaLibrary: bundle.mediaLibrary,
      containerAndGroup: bundle.containerAndGroup,
      assetLedger: bundle.assetLedger,
      serviceProviderStore: bundle.serviceProviderStore,
      probe: probe,
      entry: LibraryEntry(
        id: series.id,
        isContainer: true,
        mediaType: 'series',
        title: series.title,
        sourceScheme: 'local',
        sourceLabel: '本地',
        durationMs: 0,
        lastPositionMs: 0,
        updatedAt: series.updatedAt,
        sourceStatus: MediaSourceStatus.available,
        episodeCount: 1,
        sourceUri: ep1.sourceUri,
      ),
      bookmarkService: const LocalPathBookmarkService(),
      scraper: scraper,
      scraperSettings: const CoverScraperSettings(
        enabled: false,
        autoScrapeOnImport: false,
      ),
      contentRegistry: registry,
      logger: logger,
    );

    expect(changed, isTrue);
    final updatedEp = (await bundle.mediaLibrary.getMediaItem(
      StudyLibraryId.en,
      ep1.id,
    ))
        .valueOrNull!;
    expect(updatedEp.durationMs, 24000);
    expect(updatedEp.coverBlobHash, stored.sha256);
    final updatedContainer = (await bundle.containerAndGroup.getContainer(
      StudyLibraryId.en,
      series.id,
    ))
        .valueOrNull!;
    expect(updatedContainer.coverBlobHash, stored.sha256);
  });

  test('series backfill caps failed cover probes and logs diagnosable reasons without creating fake covers', () async {
    final series = (await bundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.series,
      title: 'Broken Series',
    ))
        .valueOrNull!;
    for (var i = 1; i <= 5; i++) {
      await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep$i',
          containerId: series.id,
          episodeOrder: i,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: 'C:\\Videos\\broken_$i.mp4',
          durationMs: 10000,
        ),
      );
    }

    final probe = _FakeProbe(
      (_, __) async => const Ok<MediaMetadata, EchoError>(
        MediaMetadata(
          durationMs: 10000,
          thumbnailFailureReason: 'empty_frame_after_retries',
        ),
      ),
    );
    final changed = await backfillSplitDbLibraryEntryMetadata(
      libraryId: StudyLibraryId.en,
      mediaLibrary: bundle.mediaLibrary,
      containerAndGroup: bundle.containerAndGroup,
      assetLedger: bundle.assetLedger,
      serviceProviderStore: bundle.serviceProviderStore,
      probe: probe,
      entry: LibraryEntry(
        id: series.id,
        isContainer: true,
        mediaType: 'series',
        title: series.title,
        sourceScheme: 'local',
        sourceLabel: '本地',
        durationMs: 50000,
        lastPositionMs: 0,
        updatedAt: series.updatedAt,
        sourceStatus: MediaSourceStatus.available,
        episodeCount: 5,
        sourceUri: r'C:\Videos\broken_1.mp4',
      ),
      bookmarkService: const LocalPathBookmarkService(),
      scraper: scraper,
      scraperSettings: const CoverScraperSettings(
        enabled: false,
        autoScrapeOnImport: false,
      ),
      contentRegistry: registry,
      logger: logger,
    );

    expect(changed, isFalse);
    expect(probe.probedUris.length, lessThanOrEqualTo(2));
    final logs = await logger.readRecentLogs();
    expect(logs, contains('empty_frame_after_retries'));
    final afterContainer = (await bundle.containerAndGroup.getContainer(
      StudyLibraryId.en,
      series.id,
    ))
        .valueOrNull!;
    expect(afterContainer.coverBlobHash, isNull);
  });

  test('standalone video probe error logs diagnostic reason and leaves coverBlobHash null', () async {
    final item = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Corrupt Single',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: r'C:\Videos\corrupt.mp4',
        durationMs: 0,
      ),
    ))
        .valueOrNull!;
    final probe = _FakeProbe(
      (_, __) async => const Err<MediaMetadata, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Media duration is unavailable: invalid moov atom',
        ),
      ),
    );
    final changed = await backfillSplitDbLibraryEntryMetadata(
      libraryId: StudyLibraryId.en,
      mediaLibrary: bundle.mediaLibrary,
      containerAndGroup: bundle.containerAndGroup,
      assetLedger: bundle.assetLedger,
      serviceProviderStore: bundle.serviceProviderStore,
      probe: probe,
      entry: LibraryEntry(
        id: item.id,
        isContainer: false,
        mediaType: 'video',
        title: item.title,
        sourceScheme: 'local',
        sourceLabel: '本地',
        durationMs: 0,
        lastPositionMs: 0,
        updatedAt: item.updatedAt,
        sourceStatus: MediaSourceStatus.available,
        sourceUri: item.sourceUri,
      ),
      bookmarkService: const LocalPathBookmarkService(),
      scraper: scraper,
      scraperSettings: const CoverScraperSettings(
        enabled: false,
        autoScrapeOnImport: false,
      ),
      contentRegistry: registry,
      logger: logger,
    );

    expect(changed, isFalse);
    final logs = await logger.readRecentLogs();
    expect(logs, contains('invalid moov atom'));
    final after = (await bundle.mediaLibrary.getMediaItem(
      StudyLibraryId.en,
      item.id,
    ))
        .valueOrNull!;
    expect(after.coverBlobHash, isNull);
  });

  test('local video without cover generates real thumbnail, persists across cold restart, and stays isolated from zh library', () async {
    final extractedJpeg =
        Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x42, 0x43, 0x44]);
    final item = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Understand FAST English in 2027 [480p]',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: r'C:\Videos\Understand FAST English in 2027 [480p].mp4',
        durationMs: 0,
      ),
    ))
        .valueOrNull!;

    final probe = _FakeProbe(
      (_, __) async => Ok<MediaMetadata, EchoError>(
        MediaMetadata(durationMs: 53 * 60 * 1000, firstFrameJpeg: extractedJpeg),
      ),
    );
    final changed = await backfillSplitDbLibraryEntryMetadata(
      libraryId: StudyLibraryId.en,
      mediaLibrary: bundle.mediaLibrary,
      containerAndGroup: bundle.containerAndGroup,
      assetLedger: bundle.assetLedger,
      serviceProviderStore: bundle.serviceProviderStore,
      probe: probe,
      entry: LibraryEntry(
        id: item.id,
        isContainer: false,
        mediaType: 'video',
        title: item.title,
        sourceScheme: 'local',
        sourceLabel: '本地',
        durationMs: 0,
        lastPositionMs: 0,
        updatedAt: item.updatedAt,
        sourceStatus: MediaSourceStatus.available,
        sourceUri: item.sourceUri,
      ),
      bookmarkService: const LocalPathBookmarkService(),
      scraper: scraper,
      scraperSettings: const CoverScraperSettings(
        enabled: false,
        autoScrapeOnImport: false,
      ),
      contentRegistry: registry,
      logger: logger,
    );

    expect(changed, isTrue);
    final beforeRestart = (await bundle.mediaLibrary.getMediaItem(
      StudyLibraryId.en,
      item.id,
    ))
        .valueOrNull!;
    final coverSha = beforeRestart.coverBlobHash!;
    expect(coverSha, isNotEmpty);

    // Cold restart: close bundle and reopen from the same tempDir.
    await bundle.closeAll();
    bundle = SqliteStorageBundle.open(
      rootDir: tempDir,
      eventBus: DomainEventBus(),
    );
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.zh);

    final afterRestart = (await bundle.mediaLibrary.getMediaItem(
      StudyLibraryId.en,
      item.id,
    ))
        .valueOrNull!;
    expect(afterRestart.coverBlobHash, coverSha);
    expect(afterRestart.durationMs, 53 * 60 * 1000);
    expect(
      (await bundle.assetLedger.readAssetBytes(StudyLibraryId.en, coverSha))
          .valueOrNull,
      equals(extractedJpeg),
    );
    expect(
      (await bundle.assetLedger.readAssetBytes(StudyLibraryId.zh, coverSha))
          .valueOrNull,
      isNull,
    );
  });

  test('skips non-local standalone media entries without invoking local frame probe', () async {
    final item = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Remote WebDAV Video',
        sourceScheme: MediaSourceScheme.webdav,
        sourceUri: 'https://dav.example.com/lesson.mp4',
        durationMs: 0,
      ),
    ))
        .valueOrNull!;

    final probe = _FakeProbe(
      (_, __) async => const Ok<MediaMetadata, EchoError>(
        MediaMetadata(durationMs: 10000),
      ),
    );
    final changed = await backfillSplitDbLibraryEntryMetadata(
      libraryId: StudyLibraryId.en,
      mediaLibrary: bundle.mediaLibrary,
      containerAndGroup: bundle.containerAndGroup,
      assetLedger: bundle.assetLedger,
      serviceProviderStore: bundle.serviceProviderStore,
      probe: probe,
      entry: LibraryEntry(
        id: item.id,
        isContainer: false,
        mediaType: 'video',
        title: item.title,
        sourceScheme: 'webdav',
        sourceLabel: 'WebDAV',
        durationMs: 0,
        lastPositionMs: 0,
        updatedAt: item.updatedAt,
        sourceStatus: MediaSourceStatus.available,
        sourceUri: item.sourceUri,
      ),
      bookmarkService: const LocalPathBookmarkService(),
      scraper: scraper,
      scraperSettings: const CoverScraperSettings(
        enabled: false,
        autoScrapeOnImport: false,
      ),
      contentRegistry: registry,
      logger: logger,
    );

    expect(changed, isFalse);
    expect(probe.probedUris, isEmpty);
  });

  test(
    'series backfill emits incremental partial updates per episode, stops on CancelToken, and reports total probe failure',
    () async {
      final jpegBytes = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0xFF, 0xD9]);
      final series = (await bundle.containerAndGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'S01 Partial Test',
      ))
          .valueOrNull!;
      for (var i = 1; i <= 3; i++) {
        await bundle.mediaLibrary.importMediaItem(
          StudyLibraryId.en,
          NewMediaItemRequest(
            mediaType: 'video',
            title: 'S01E0$i',
            containerId: series.id,
            episodeOrder: i,
            sourceScheme: MediaSourceScheme.local,
            sourceUri: '${tempDir.path}${Platform.pathSeparator}S01E0$i.mp4',
            durationMs: 0,
          ),
        );
      }

      final cancelToken = CancelToken();
      var partialUpdates = 0;
      EchoError? reportedError;
      final probe = _FakeProbe((uri, _) async {
        if (uri.endsWith('S01E02.mp4')) {
          cancelToken.cancel('switched library');
        }
        return Ok<MediaMetadata, EchoError>(
          MediaMetadata(
            durationMs: 60000,
            firstFrameJpeg: uri.endsWith('S01E01.mp4') ? jpegBytes : null,
          ),
        );
      });

      final changed = await backfillSplitDbLibraryEntryMetadata(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
        assetLedger: bundle.assetLedger,
        serviceProviderStore: bundle.serviceProviderStore,
        probe: probe,
        entry: LibraryEntry(
          id: series.id,
          isContainer: true,
          mediaType: 'series',
          title: series.title,
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: 0,
          lastPositionMs: 0,
          episodeCount: 3,
          updatedAt: series.updatedAt,
          sourceStatus: MediaSourceStatus.available,
          sourceUri: '${tempDir.path}${Platform.pathSeparator}S01E01.mp4',
        ),
        bookmarkService: const LocalPathBookmarkService(),
        scraper: scraper,
        scraperSettings: const CoverScraperSettings(
          enabled: false,
          autoScrapeOnImport: false,
        ),
        contentRegistry: registry,
        logger: logger,
        cancelToken: cancelToken,
        onPartialUpdate: () => partialUpdates++,
        onProbeError: (err) => reportedError = err,
      );

      expect(changed, isTrue);
      expect(partialUpdates, greaterThanOrEqualTo(1));
      expect(reportedError, isNull);
      // Stopped before probing episode 3 after CancelToken cancelled on episode 2.
      expect(probe.probedUris.length, 2);

      // Total probe failure reports explicit EchoError via onProbeError.
      final badPath = '${tempDir.path}${Platform.pathSeparator}corrupt.mp4';
      final badItem = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Corrupt Clip',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: badPath,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;
      EchoError? failureErr;
      final failChanged = await backfillSplitDbLibraryEntryMetadata(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
        assetLedger: bundle.assetLedger,
        serviceProviderStore: bundle.serviceProviderStore,
        probe: _FakeProbe(
          (_, __) async => const Err<MediaMetadata, EchoError>(
            EchoError(code: EchoErrorCode.storageError, message: 'probe failed'),
          ),
        ),
        entry: LibraryEntry(
          id: badItem.id,
          isContainer: false,
          mediaType: 'video',
          title: badItem.title,
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: 0,
          lastPositionMs: 0,
          updatedAt: badItem.updatedAt,
          sourceStatus: MediaSourceStatus.available,
          sourceUri: badPath,
        ),
        bookmarkService: const LocalPathBookmarkService(),
        scraper: scraper,
        scraperSettings: const CoverScraperSettings(
          enabled: false,
          autoScrapeOnImport: false,
        ),
        contentRegistry: registry,
        logger: logger,
        onProbeError: (err) => failureErr = err,
      );
      expect(failChanged, isFalse);
      expect(failureErr?.code, EchoErrorCode.storageError);
    },
  );
}
