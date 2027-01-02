import 'dart:async';
import 'dart:io';

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_providers/adapter_providers.dart';
import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/platform_bookmarks.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support/test_dictionary_port.dart';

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

  test(
    'SMB 5-episode series backfill resolves via LocalVfsStreamProxy, extracts cover & durations incrementally, and leaks zero proxy entries (#228)',
    () async {
      final dummyVideoBytes = Uint8List.fromList(
        List<int>.generate(4096, (i) => (i * 19 + 3) & 0xFF),
      );
      final files = <String, Uint8List>{
        for (var i = 1; i <= 5; i++)
          '/Shameless/S01/Shameless.S01E0$i.mkv': dummyVideoBytes,
      };
      final smbTransport = InMemorySmbTransport(
        expectedCredentials: const VfsCredentials(
          username: 'tester',
          password: 'pw',
        ),
        files: files,
      );
      final savedConn = (await bundle.remoteConnections.saveConnection(
        protocol: VfsProtocol.smb,
        name: 'Home SMB',
        endpointUrl: 'smb://192.168.1.10/Media',
        credentials: const VfsCredentials(username: 'tester', password: 'pw'),
      ))
          .valueOrNull!;

      final series = (await bundle.containerAndGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Shameless S01',
      ))
          .valueOrNull!;
      for (var i = 1; i <= 5; i++) {
        await bundle.mediaLibrary.importMediaItem(
          StudyLibraryId.en,
          NewMediaItemRequest(
            mediaType: 'video',
            title: 'Shameless.S01E0$i',
            containerId: series.id,
            episodeOrder: i,
            sourceScheme: MediaSourceScheme.smb,
            sourceUri:
                'smb://192.168.1.10/Media/Shameless/S01/Shameless.S01E0$i.mkv',
            sourceConnId: savedConn.id,
            durationMs: 0,
          ),
        );
      }

      final proxy = LocalVfsStreamProxy();
      addTearDown(proxy.dispose);

      final fakeJpeg =
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x42, 0x43]);
      final seenCaptureFlags = <bool>[];
      final seenUris = <String>[];
      final thumbPort = _RecordingFrameThumbPort(
        onProbe: (source, captureFrame) {
          seenUris.add(source.uri);
          seenCaptureFlags.add(captureFrame);
          return Ok<MediaProbeResult, EchoError>(
            MediaProbeResult(
              durationMs: 3200000,
              firstFrameJpeg: captureFrame ? fakeJpeg : null,
            ),
          );
        },
      );
      final probe = FrameThumbnailMetadataProbe(thumbnailPort: thumbPort);

      var partialUpdates = 0;
      EchoError? reportedErr;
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
          sourceScheme: 'smb',
          sourceLabel: 'SMB',
          durationMs: 0,
          lastPositionMs: 0,
          episodeCount: 5,
          updatedAt: series.updatedAt,
          sourceStatus: MediaSourceStatus.available,
          sourceUri:
              'smb://192.168.1.10/Media/Shameless/S01/Shameless.S01E01.mkv',
        ),
        bookmarkService: const LocalPathBookmarkService(),
        scraper: scraper,
        scraperSettings: const CoverScraperSettings(
          enabled: false,
          autoScrapeOnImport: false,
        ),
        contentRegistry: registry,
        remoteConnectionStore: bundle.remoteConnections,
        vfsAdapterFactory: (config, creds) => SmbVfsAdapter(
          config: config,
          credentials: creds,
          transport: smbTransport,
        ),
        streamProxy: proxy,
        logger: logger,
        onPartialUpdate: () => partialUpdates++,
        onProbeError: (err) => reportedErr = err,
      );

      expect(changed, isTrue);
      expect(reportedErr, isNull);
      expect(partialUpdates, 5);
      // Every episode was resolved via loopback HTTP proxy, not raw smb://
      expect(seenUris, hasLength(5));
      for (final uri in seenUris) {
        expect(uri, startsWith('http://127.0.0.1:'));
      }
      // Episode 1 captured cover frame; episodes 2..5 skipped frame capture.
      expect(seenCaptureFlags, <bool>[true, false, false, false, false]);
      // Zero leaked stream proxy registrations.
      expect(proxy.registeredCount, 0);

      final entriesRes =
          await bundle.mediaLibrary.listLibraryEntries(StudyLibraryId.en);
      final seriesEntry =
          entriesRes.valueOrNull!.singleWhere((e) => e.id == series.id);
      expect(seriesEntry.durationMs, 3200000 * 5);
      expect(seriesEntry.coverBlobHash, isNotNull);
      final storedCover = (await bundle.assetLedger.readAssetBytes(
        StudyLibraryId.en,
        seriesEntry.coverBlobHash!,
      ))
          .valueOrNull;
      expect(storedCover, equals(fakeJpeg));
    },
  );

  test(
    'SMB series auto-scrape falls back to candidate #2 on image download failure and skips all video frame captures (#228)',
    () async {
      final dummyVideoBytes = Uint8List.fromList(List<int>.filled(2048, 7));
      final smbTransport = InMemorySmbTransport(
        files: <String, Uint8List>{
          '/Shameless/S01/Shameless.S01E01.mkv': dummyVideoBytes,
          '/Shameless/S01/Shameless.S01E02.mkv': dummyVideoBytes,
        },
      );
      final savedConn = (await bundle.remoteConnections.saveConnection(
        protocol: VfsProtocol.smb,
        name: 'LAN SMB',
        endpointUrl: 'smb://192.168.1.20/Share',
      ))
          .valueOrNull!;
      final series = (await bundle.containerAndGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Shameless S01',
      ))
          .valueOrNull!;
      for (var i = 1; i <= 2; i++) {
        await bundle.mediaLibrary.importMediaItem(
          StudyLibraryId.en,
          NewMediaItemRequest(
            mediaType: 'video',
            title: 'Shameless.S01E0$i',
            containerId: series.id,
            episodeOrder: i,
            sourceScheme: MediaSourceScheme.smb,
            sourceUri:
                'smb://192.168.1.20/Share/Shameless/S01/Shameless.S01E0$i.mkv',
            sourceConnId: savedConn.id,
            durationMs: 0,
          ),
        );
      }

      final posterJpeg =
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x99, 0x88]);
      final fallbackScraperClient = MockClient((req) async {
        if (req.url.path.contains('cand1.jpg')) {
          return http.Response('timeout', 503);
        }
        if (req.url.path.contains('cand2.jpg')) {
          return http.Response.bytes(
            posterJpeg,
            200,
            headers: const <String, String>{'content-type': 'image/jpeg'},
          );
        }
        return http.Response('not found', 404);
      });
      final customScraper = CoverScraperService(httpClient: fallbackScraperClient);
      final customRegistry = ServiceProviderRegistry();
      customRegistry.register(
        descriptor: CoverScraperDescriptors.tvmaze,
        factory: (inst) => _StubCoverProvider(
          instance: inst,
          candidates: const <ScrapedCoverCandidate>[
            ScrapedCoverCandidate(
              title: 'Shameless',
              imageUrl: 'https://1.1.1.1/cand1.jpg',
              sourceLabel: 'TVmaze',
            ),
            ScrapedCoverCandidate(
              title: 'Shameless',
              imageUrl: 'https://1.1.1.1/cand2.jpg',
              sourceLabel: 'TVmaze',
            ),
          ],
        ),
      );

      final proxy = LocalVfsStreamProxy();
      addTearDown(proxy.dispose);
      final seenCaptureFlags = <bool>[];
      final thumbPort = _RecordingFrameThumbPort(
        onProbe: (source, captureFrame) {
          seenCaptureFlags.add(captureFrame);
          return const Ok<MediaProbeResult, EchoError>(
            MediaProbeResult(durationMs: 2800000),
          );
        },
      );

      var partialUpdates = 0;
      final changed = await backfillSplitDbLibraryEntryMetadata(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
        assetLedger: bundle.assetLedger,
        serviceProviderStore: bundle.serviceProviderStore,
        probe: FrameThumbnailMetadataProbe(thumbnailPort: thumbPort),
        entry: LibraryEntry(
          id: series.id,
          isContainer: true,
          mediaType: 'series',
          title: series.title,
          sourceScheme: 'smb',
          sourceLabel: 'SMB',
          durationMs: 0,
          lastPositionMs: 0,
          episodeCount: 2,
          updatedAt: series.updatedAt,
          sourceStatus: MediaSourceStatus.available,
          sourceUri:
              'smb://192.168.1.20/Share/Shameless/S01/Shameless.S01E01.mkv',
        ),
        bookmarkService: const LocalPathBookmarkService(),
        scraper: customScraper,
        scraperSettings: const CoverScraperSettings(
          enabled: true,
          autoScrapeOnImport: true,
        ),
        contentRegistry: customRegistry,
        remoteConnectionStore: bundle.remoteConnections,
        vfsAdapterFactory: (config, creds) => SmbVfsAdapter(
          config: config,
          credentials: creds,
          transport: smbTransport,
        ),
        streamProxy: proxy,
        logger: logger,
        onPartialUpdate: () => partialUpdates++,
      );

      expect(changed, isTrue);
      // 1 update for scraped poster + 2 updates for episode durations.
      expect(partialUpdates, 3);
      // Poster already applied, so neither episode needed frame capture.
      expect(seenCaptureFlags, <bool>[false, false]);
      expect(proxy.registeredCount, 0);

      final entriesRes =
          await bundle.mediaLibrary.listLibraryEntries(StudyLibraryId.en);
      final seriesEntry =
          entriesRes.valueOrNull!.singleWhere((e) => e.id == series.id);
      expect(seriesEntry.durationMs, 2800000 * 2);
      expect(seriesEntry.coverBlobHash, isNotNull);
      expect(
        (await bundle.assetLedger.readAssetBytes(
          StudyLibraryId.en,
          seriesEntry.coverBlobHash!,
        ))
            .valueOrNull,
        equals(posterJpeg),
      );
    },
  );

  test(
    'standalone SMB video backfill extracts cover & duration and offline SMB reports explicit error (#228)',
    () async {
      final dummyBytes = Uint8List.fromList(List<int>.filled(1024, 9));
      final onlineTransport = InMemorySmbTransport(
        files: <String, Uint8List>{'/movie.mkv': dummyBytes},
      );
      final offlineTransport = InMemorySmbTransport(isOnline: false);
      final savedConn = (await bundle.remoteConnections.saveConnection(
        protocol: VfsProtocol.smb,
        name: 'Single SMB',
        endpointUrl: 'smb://192.168.1.30/Videos',
      ))
          .valueOrNull!;
      final item = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Single SMB Movie',
          sourceScheme: MediaSourceScheme.smb,
          sourceUri: 'smb://192.168.1.30/Videos/movie.mkv',
          sourceConnId: savedConn.id,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;

      final proxy = LocalVfsStreamProxy();
      addTearDown(proxy.dispose);
      final fakeJpeg =
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x11, 0x22]);

      EchoError? offlineErr;
      final offlineChanged = await backfillSplitDbLibraryEntryMetadata(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
        assetLedger: bundle.assetLedger,
        serviceProviderStore: bundle.serviceProviderStore,
        probe: _FakeProbe(
          (_, __) async => Ok<MediaMetadata, EchoError>(
            MediaMetadata(durationMs: 123000, firstFrameJpeg: fakeJpeg),
          ),
        ),
        entry: LibraryEntry(
          id: item.id,
          isContainer: false,
          mediaType: 'video',
          title: item.title,
          sourceScheme: 'smb',
          sourceLabel: 'SMB',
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
        remoteConnectionStore: bundle.remoteConnections,
        vfsAdapterFactory: (config, creds) => SmbVfsAdapter(
          config: config,
          credentials: creds,
          transport: offlineTransport,
        ),
        streamProxy: proxy,
        logger: logger,
        onProbeError: (err) => offlineErr = err,
      );
      expect(offlineChanged, isFalse);
      expect(offlineErr?.code, EchoErrorCode.networkError);
      expect(proxy.registeredCount, 0);

      EchoError? onlineErr;
      final onlineChanged = await backfillSplitDbLibraryEntryMetadata(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
        assetLedger: bundle.assetLedger,
        serviceProviderStore: bundle.serviceProviderStore,
        probe: _FakeProbe(
          (uri, __) async {
            expect(uri, startsWith('http://127.0.0.1:'));
            return Ok<MediaMetadata, EchoError>(
              MediaMetadata(durationMs: 456000, firstFrameJpeg: fakeJpeg),
            );
          },
        ),
        entry: LibraryEntry(
          id: item.id,
          isContainer: false,
          mediaType: 'video',
          title: item.title,
          sourceScheme: 'smb',
          sourceLabel: 'SMB',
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
        remoteConnectionStore: bundle.remoteConnections,
        vfsAdapterFactory: (config, creds) => SmbVfsAdapter(
          config: config,
          credentials: creds,
          transport: onlineTransport,
        ),
        streamProxy: proxy,
        logger: logger,
        onProbeError: (err) => onlineErr = err,
      );
      expect(onlineChanged, isTrue);
      expect(onlineErr, isNull);
      expect(proxy.registeredCount, 0);

      final updated = (await bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        item.id,
      ))
          .valueOrNull!;
      expect(updated.durationMs, 456000);
      expect(updated.coverBlobHash, isNotNull);
    },
  );

  test(
    'production composition root keeps smbTransportProvider null (preserving Windows loopback proxy routing), shares one CompositeSmbTransport via vfsAdapterFactoryProvider, wraps RemoteConnectionStore, and disposes pool on root.dispose()',
    () async {
      for (final hostOs in <HostOperatingSystem>[
        HostOperatingSystem.windows,
        HostOperatingSystem.ios,
      ]) {
        final rootDir =
            await Directory.systemTemp.createTemp('echo_smb_root_lifecycle_');
        addTearDown(() async {
          if (rootDir.existsSync()) {
            await rootDir.delete(recursive: true);
          }
        });

        final root = await bootstrapEchoCompositionRoot(
          storageRoot: rootDir,
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
          mediaEngine: FakeMediaEngine(),
          playbackTransport: InMemoryPlaybackTransportPort(),
          hostOs: hostOs,
          hostFormFactor: hostOs == HostOperatingSystem.windows
              ? DeviceFormFactor.desktop
              : DeviceFormFactor.phone,
          animateDictationBreathing: false,
        );

        // Must remain null in production so EchoShell's Windows loopback proxy
        // check `(!isWindowsHost || injectedTransport == null)` stays true.
        expect(root.container.read(smbTransportProvider), isNull);
        expect(
          root.container.read(remoteConnectionStoreProvider),
          isA<SmbSessionEvictingConnectionStore>(),
        );

        final factory = root.container.read(vfsAdapterFactoryProvider);
        final smbAdapter = factory(
          const VfsConnectionConfig(
            id: 'smb-prod-1',
            protocol: VfsProtocol.smb,
            name: 'Prod NAS',
            endpointUrl: 'smb://192.168.1.99:445/TV',
            updatedAt: 0,
          ),
          null,
        );
        expect(smbAdapter, isA<SmbVfsAdapter>());

        final webDavAdapter = factory(
          const VfsConnectionConfig(
            id: 'dav-prod-1',
            protocol: VfsProtocol.webdav,
            name: 'Prod WebDAV',
            endpointUrl: 'https://dav.example.com/media',
            updatedAt: 0,
          ),
          null,
        );
        expect(webDavAdapter, isA<WebDavVfsAdapter>());

        await root.dispose();

        // After composition root disposal, the shared SMB transport pool owned
        // by vfsAdapterFactoryProvider is closed and rejects new reads without
        // spawning connections or idle timers.
        final postDispose = await smbAdapter.readRange(
          '/Shameless/S01E01.mkv',
          offset: 0,
          length: 64,
        );
        expect(postDispose.isErr, isTrue);
        expect(postDispose.errorOrNull!.code, EchoErrorCode.cancelled);
      }
    },
  );

  test(
    'SmbSessionEvictingConnectionStore evicts old and new SMB endpoints on save/update/delete while ignoring non-SMB connections',
    () async {
      final evicted = <String>[];
      final store = SmbSessionEvictingConnectionStore(
        inner: bundle.remoteConnections,
        onEvictSmbEndpoint: (host, port) async {
          evicted.add('$host:$port');
        },
      );

      final created = (await store.saveConnection(
        protocol: VfsProtocol.smb,
        name: 'NAS 1',
        endpointUrl: 'smb://192.168.1.10/Movies',
        credentials: const VfsCredentials(username: 'u1', password: 'p1'),
      ))
          .valueOrNull!;
      expect(evicted, <String>['192.168.1.10:445']);

      evicted.clear();
      // Updating credentials on the same host evicts once (deduplicated).
      final updatedSameHost = (await store.saveConnection(
        id: created.id,
        protocol: VfsProtocol.smb,
        name: 'NAS 1',
        endpointUrl: 'smb://192.168.1.10/Movies',
        credentials: const VfsCredentials(username: 'u1', password: 'p2'),
      ))
          .valueOrNull!;
      expect(evicted, <String>['192.168.1.10:445']);

      evicted.clear();
      // Replacing host evicts both the previous host and the new host.
      final movedHost = (await store.saveConnection(
        id: updatedSameHost.id,
        protocol: VfsProtocol.smb,
        name: 'NAS 2',
        endpointUrl: 'smb://192.168.1.20:1445/Shows',
      ))
          .valueOrNull!;
      expect(evicted, <String>['192.168.1.10:445', '192.168.1.20:1445']);

      evicted.clear();
      // Deleting the SMB connection evicts its endpoint.
      expect((await store.deleteConnection(movedHost.id)).isOk, isTrue);
      expect(evicted, <String>['192.168.1.20:1445']);

      evicted.clear();
      // WebDAV save & delete never trigger SMB eviction.
      final webdav = (await store.saveConnection(
        protocol: VfsProtocol.webdav,
        name: 'WebDAV',
        endpointUrl: 'https://dav.example.com/media',
      ))
          .valueOrNull!;
      expect((await store.deleteConnection(webdav.id)).isOk, isTrue);
      expect(evicted, isEmpty);
    },
  );

  test(
    'iOS phasset:// metadata backfill uses native PhotoKit probe directly without calling resolveAsset or libmpv (#334)',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const photoChannel = MethodChannel('app.echospeak/photo_picker_test_334');
      const bmChannel =
          MethodChannel('app.echospeak/security_bookmark_test_334');
      final nativeJpeg =
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x11, 0x22]);
      final invokedMethods = <String>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(photoChannel, (call) async {
        invokedMethods.add(call.method);
        if (call.method == 'probeAssetMetadata') {
          return <String, Object?>{
            'status': 'ok',
            'durationMs': 420000,
            'thumbnailBytes': nativeJpeg,
          };
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(photoChannel, null);
      });

      const phRef = 'phasset://LARGE-VIDEO%2FL0%2F001/BigLecture.mov';
      final item = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        const NewMediaItemRequest(
          mediaType: 'video',
          title: 'BigLecture',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: phRef,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;

      final probe = _FakeProbe(
        (_, __) async => fail('libmpv probe must not run for iOS phasset://'),
      );
      final bookmarks = PlatformSecurityBookmarkService(
        channel: bmChannel,
        photoChannel: photoChannel,
        isIosOverride: true,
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
          sourceUri: phRef,
        ),
        bookmarkService: bookmarks,
        scraper: scraper,
        scraperSettings: const CoverScraperSettings(
          enabled: false,
          autoScrapeOnImport: false,
        ),
        contentRegistry: registry,
        logger: logger,
      );

      expect(changed, isTrue);
      expect(invokedMethods, <String>['probeAssetMetadata']);
      expect(probe.probedUris, isEmpty);

      final updated = (await bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        item.id,
      ))
          .valueOrNull!;
      expect(updated.durationMs, 420000);
      expect(updated.coverBlobHash, isNotNull);
      expect(
        (await bundle.assetLedger.readAssetBytes(
          StudyLibraryId.en,
          updated.coverBlobHash!,
        ))
            .valueOrNull,
        equals(nativeJpeg),
      );
    },
  );

  test(
    'iOS local unsupported container (.mkv) cleanly falls back from native probe to libmpv (#334)',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const photoChannel =
          MethodChannel('app.echospeak/photo_picker_test_334_mkv');
      const bmChannel =
          MethodChannel('app.echospeak/security_bookmark_test_334_mkv');
      final fallbackJpeg =
          Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x33, 0x44]);
      final invokedMethods = <String>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(photoChannel, (call) async {
        invokedMethods.add(call.method);
        if (call.method == 'probeAssetMetadata') {
          return <String, Object?>{'status': 'unsupported'};
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(photoChannel, null);
      });

      final mkvPath = '${tempDir.path}${Platform.pathSeparator}lesson.mkv';
      File(mkvPath).writeAsBytesSync(<int>[1, 2, 3, 4]);
      final item = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'LessonMkv',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: mkvPath,
          durationMs: 0,
        ),
      ))
          .valueOrNull!;

      final probe = _FakeProbe(
        (_, __) async => Ok<MediaMetadata, EchoError>(
          MediaMetadata(durationMs: 91000, firstFrameJpeg: fallbackJpeg),
        ),
      );
      final bookmarks = PlatformSecurityBookmarkService(
        channel: bmChannel,
        photoChannel: photoChannel,
        isIosOverride: true,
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
          sourceUri: mkvPath,
        ),
        bookmarkService: bookmarks,
        scraper: scraper,
        scraperSettings: const CoverScraperSettings(
          enabled: false,
          autoScrapeOnImport: false,
        ),
        contentRegistry: registry,
        logger: logger,
      );

      expect(changed, isTrue);
      expect(invokedMethods, <String>['probeAssetMetadata']);
      expect(probe.probedUris, <String>[mkvPath]);

      final updated = (await bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        item.id,
      ))
          .valueOrNull!;
      expect(updated.durationMs, 91000);
      expect(updated.coverBlobHash, isNotNull);
    },
  );

  test(
    'background cover/duration backfill preserves concurrent playback progress updates for series episodes and standalone items',
    () async {
      final container = (await bundle.containerAndGroup.createContainer(
        StudyLibraryId.en,
        kind: MediaContainerKind.series,
        title: 'Concurrent Progress Series',
      ))
          .valueOrNull!;
      final ep1 = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Ep1',
          containerId: container.id,
          episodeOrder: 1,
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '${tempDir.path}/ep1.mkv',
          durationMs: 40000,
        ),
      ))
          .valueOrNull!;
      final standalone = (await bundle.mediaLibrary.importMediaItem(
        StudyLibraryId.en,
        NewMediaItemRequest(
          mediaType: 'video',
          title: 'Standalone Video',
          sourceScheme: MediaSourceScheme.local,
          sourceUri: '${tempDir.path}/standalone.mkv',
          durationMs: 0,
        ),
      ))
          .valueOrNull!;

      final fakeJpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);
      final epProbeStarted = Completer<void>();
      final releaseEpProbe = Completer<void>();
      final epProbe = _FakeProbe((_, __) async {
        if (!epProbeStarted.isCompleted) epProbeStarted.complete();
        await releaseEpProbe.future;
        return Ok<MediaMetadata, EchoError>(
          MediaMetadata(durationMs: 40000, firstFrameJpeg: fakeJpeg),
        );
      });

      final epBackfillFuture = backfillSplitDbLibraryEntryMetadata(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
        assetLedger: bundle.assetLedger,
        serviceProviderStore: bundle.serviceProviderStore,
        probe: epProbe,
        entry: LibraryEntry(
          id: container.id,
          isContainer: true,
          mediaType: 'series',
          title: container.title,
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: 40000,
          lastPositionMs: 0,
          updatedAt: container.updatedAt,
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

      await epProbeStarted.future;
      // Simulate playback saving Ep1 position while cover backfill probe is in flight.
      final saveEpPos = await bundle.mediaLibrary.updatePlaybackPosition(
        StudyLibraryId.en,
        ep1.id,
        5400,
      );
      expect(saveEpPos.isOk, isTrue);
      releaseEpProbe.complete();
      expect(await epBackfillFuture, isTrue);

      final ep1After = (await bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        ep1.id,
      ))
          .valueOrNull!;
      expect(ep1After.coverBlobHash, isNotNull);
      expect(ep1After.lastPositionMs, 5400);

      // Same race check for standalone item whose duration AND cover are backfilled.
      final singleProbeStarted = Completer<void>();
      final releaseSingleProbe = Completer<void>();
      final singleProbe = _FakeProbe((_, __) async {
        if (!singleProbeStarted.isCompleted) singleProbeStarted.complete();
        await releaseSingleProbe.future;
        return Ok<MediaMetadata, EchoError>(
          MediaMetadata(durationMs: 40021, firstFrameJpeg: fakeJpeg),
        );
      });

      final singleBackfillFuture = backfillSplitDbLibraryEntryMetadata(
        libraryId: StudyLibraryId.en,
        mediaLibrary: bundle.mediaLibrary,
        containerAndGroup: bundle.containerAndGroup,
        assetLedger: bundle.assetLedger,
        serviceProviderStore: bundle.serviceProviderStore,
        probe: singleProbe,
        entry: LibraryEntry(
          id: standalone.id,
          isContainer: false,
          mediaType: 'video',
          title: standalone.title,
          sourceScheme: 'local',
          sourceLabel: '本地',
          durationMs: 0,
          lastPositionMs: 0,
          updatedAt: standalone.updatedAt,
          sourceStatus: MediaSourceStatus.available,
          sourceUri: standalone.sourceUri,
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

      await singleProbeStarted.future;
      final saveSinglePos = await bundle.mediaLibrary.updatePlaybackPosition(
        StudyLibraryId.en,
        standalone.id,
        11200,
      );
      expect(saveSinglePos.isOk, isTrue);
      releaseSingleProbe.complete();
      expect(await singleBackfillFuture, isTrue);

      final singleAfter = (await bundle.mediaLibrary.getMediaItem(
        StudyLibraryId.en,
        standalone.id,
      ))
          .valueOrNull!;
      expect(singleAfter.coverBlobHash, isNotNull);
      expect(singleAfter.durationMs, 40021);
      expect(singleAfter.lastPositionMs, 11200);
    },
  );
}

final class _RecordingFrameThumbPort implements FrameThumbnailPort {
  _RecordingFrameThumbPort({required this.onProbe});

  final Result<MediaProbeResult, EchoError> Function(
    MediaSourceHandle source,
    bool captureFrame,
  ) onProbe;

  @override
  Future<Result<Uint8List, EchoError>> captureThumbnail(
    FrameThumbnailRequest request, {
    CancelToken? cancelToken,
  }) async =>
      const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'unused'),
      );

  @override
  Future<Result<MediaProbeResult, EchoError>> probeMedia(
    MediaSourceHandle source, {
    required String mediaType,
    int maxThumbnailWidth = 720,
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async =>
      onProbe(source, captureFrame);

  @override
  Future<void> dispose() async {}
}

final class _StubCoverProvider implements CoverScraperProvider {
  const _StubCoverProvider({
    required this.instance,
    required this.candidates,
  });

  @override
  ServiceProviderDescriptor get descriptor => CoverScraperDescriptors.tvmaze;

  @override
  final ServiceProviderInstance instance;
  final List<ScrapedCoverCandidate> candidates;

  @override
  Future<Result<List<ScrapedCoverCandidate>, EchoError>> searchCovers({
    required ParsedMediaQuery query,
    CancelToken? cancelToken,
  }) async =>
      Ok<List<ScrapedCoverCandidate>, EchoError>(candidates);
}
