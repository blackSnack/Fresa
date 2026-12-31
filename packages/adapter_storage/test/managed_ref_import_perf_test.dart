import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

final class _SlowFailingMetadataProbe implements MediaMetadataProbe {
  int callCount = 0;

  @override
  Future<Result<MediaMetadata, EchoError>> probe(
    String sourceUri, {
    required String mediaType,
    Map<String, String> httpHeaders = const <String, String>{},
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async {
    callCount++;
    // Simulates headless libmpv timing out on an unresolvable opaque URI.
    await Future<void>.delayed(const Duration(seconds: 8));
    return const Err<MediaMetadata, EchoError>(
      EchoError(code: EchoErrorCode.unknown, message: 'probe timeout'),
    );
  }
}

final class _StubBookmarkService implements SecurityBookmarkService {
  @override
  Future<Result<String, EchoError>> createBookmark(String rawPath) async =>
      Ok<String, EchoError>(rawPath);

  @override
  Future<Result<BookmarkResolveResult, EchoError>> resolveBookmark(
    String storedReference,
  ) async =>
      Ok<BookmarkResolveResult, EchoError>(
        BookmarkResolveResult(
          status: BookmarkResolveStatus.resolved,
          resolvedPath: storedReference,
        ),
      );

  @override
  Future<Result<BookmarkAccessHandle, EchoError>> acquireAccess(
    String storedReference,
  ) async =>
      Ok<BookmarkAccessHandle, EchoError>(
        BookmarkAccessHandle(
          resolvedPath: storedReference,
          status: BookmarkResolveStatus.resolved,
          onRelease: () async {},
        ),
      );

  @override
  Future<Result<String, EchoError>> resolvePath(String storedReference) async =>
      Ok<String, EchoError>(storedReference);

  @override
  Future<Result<bool, EchoError>> exists(String storedReference) async =>
      const Ok<bool, EchoError>(true);

  @override
  Future<void> stopAccessing(String resolvedPath) async {}
}

void main() {
  test(
      'ImportRepository skips blocking synchronous metadata probe on phasset:// and local-bookmark:// imports',
      () async {
    final db = EchoDatabase.inMemory();
    final bus = DomainEventBus();
    final probe = _SlowFailingMetadataProbe();
    addTearDown(() async {
      await bus.dispose();
      await db.close();
    });

    final repo = ImportRepository(
      db: db,
      bookmarkService: _StubBookmarkService(),
      metadataProbe: probe,
      eventBus: bus,
    );

    const phRef = 'phasset://ASSET-10S%2FL0%2F001/Clip10s.mov';
    final sw = Stopwatch()..start();
    final res = await repo.importSingleMedia(
      filePath: phRef,
      mediaType: 'video',
    );
    sw.stop();

    expect(res.isOk, isTrue);
    expect(probe.callCount, 0);
    expect(sw.elapsedMilliseconds, lessThan(500));

    final items = await db.select(db.mediaItems).get();
    expect(items, hasLength(1));
    expect(items.single.sourceUri, phRef);
    expect(items.single.title, 'Clip10s');

    // Duplicate detection still blocks re-import of the same Photos reference.
    final dup = await repo.importSingleMedia(
      filePath: phRef,
      mediaType: 'video',
    );
    expect(dup.errorOrNull?.code, EchoErrorCode.duplicatePath);
    expect(probe.callCount, 0);

    // local-bookmark:// also skips the blocking probe during import.
    const bmRef = 'local-bookmark://FAKE_BOOKMARK';
    final bmSw = Stopwatch()..start();
    final bmRes = await repo.importSingleMedia(
      filePath: bmRef,
      mediaType: 'video',
    );
    bmSw.stop();
    expect(bmRes.isOk, isTrue);
    expect(probe.callCount, 0);
    expect(bmSw.elapsedMilliseconds, lessThan(500));
  });

  test(
      'LocalMediaScanner skips disk scans for opaque managed refs while still matching explicit co-selected subtitles (#334)',
      () {
    const phRef = 'phasset://ASSET-10S%2FL0%2F001/Clip10s.mov';
    expect(LocalMediaScanner.findMatchingSidecarSubtitle(phRef), isNull);
    expect(
      LocalMediaScanner.findMatchingSidecarSubtitle(
        phRef,
        companionSubtitlePaths: const <String>['/tmp/Clip10s.en.srt'],
      ),
      '/tmp/Clip10s.en.srt',
    );
    expect(
      LocalMediaScanner.findMatchingSidecarSubtitle(
        'local-bookmark://OPAQUE_TOKEN',
      ),
      isNull,
    );
  });
}
