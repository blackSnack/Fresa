import 'dart:async';
import 'dart:io';

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeHeadlessWorker implements HeadlessMediaWorkerBackend {
  _FakeHeadlessWorker({
    required this.onOpen,
    required this.onScreenshot,
    this.duration = const Duration(seconds: 15),
    this.errorMessage,
  });

  final void Function(MediaSourceHandle source) onOpen;
  final Uint8List? Function(Duration position, MediaSourceHandle source)
      onScreenshot;
  final Duration duration;
  final String? errorMessage;
  final List<Duration> seekHistory = <Duration>[];
  final List<bool> openPreciseSeekCalls = <bool>[];
  final List<PlaybackAudioTrack> tracks = const <PlaybackAudioTrack>[
    PlaybackAudioTrack(id: '1', title: 'Track 1', languageCode: 'en'),
    PlaybackAudioTrack(id: '2', title: 'Track 2', languageCode: 'ja'),
  ];

  MediaSourceHandle? _source;
  Duration _position = Duration.zero;
  bool disposed = false;

  @override
  String? get lastError => errorMessage;

  @override
  Future<void> open(
    MediaSourceHandle source, {
    bool preciseSeek = false,
  }) async {
    _source = source;
    openPreciseSeekCalls.add(preciseSeek);
    onOpen(source);
  }

  @override
  Future<Duration> waitForDuration(Duration timeout) async => duration;

  @override
  Future<void> seek(Duration position) async {
    _position = position;
    seekHistory.add(position);
  }

  @override
  Future<Uint8List?> screenshotJpeg({
    bool waitForSeekFlush = false,
    CancelToken? cancelToken,
  }) async =>
      onScreenshot(_position, _source!);

  @override
  Future<List<PlaybackAudioTrack>> listAudioTracks() async => tracks;

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

final class _DelayedFakeWorker implements HeadlessMediaWorkerBackend {
  _DelayedFakeWorker({required this.openGate});

  final Future<void> openGate;
  bool disposed = false;

  @override
  String? get lastError => null;

  @override
  Future<void> open(
    MediaSourceHandle source, {
    bool preciseSeek = false,
  }) =>
      openGate;

  @override
  Future<Duration> waitForDuration(Duration timeout) async =>
      const Duration(seconds: 10);

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<Uint8List?> screenshotJpeg({
    bool waitForSeekFlush = false,
    CancelToken? cancelToken,
  }) async =>
      Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xD9]);

  @override
  Future<List<PlaybackAudioTrack>> listAudioTracks() async =>
      const <PlaybackAudioTrack>[];

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

final class _TrackingDisposeWorker implements HeadlessMediaWorkerBackend {
  _TrackingDisposeWorker({
    required this.id,
    required this.onDisposeStart,
    required this.onDisposeEnd,
    this.openGate,
  });

  final int id;
  final Future<void>? openGate;
  final void Function() onDisposeStart;
  final void Function() onDisposeEnd;

  @override
  String? get lastError => null;

  @override
  Future<void> open(
    MediaSourceHandle source, {
    bool preciseSeek = false,
  }) async {
    if (openGate != null) {
      await openGate;
    }
  }

  @override
  Future<Duration> waitForDuration(Duration timeout) async =>
      const Duration(seconds: 10);

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<Uint8List?> screenshotJpeg({
    bool waitForSeekFlush = false,
    CancelToken? cancelToken,
  }) async =>
      Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xD9]);

  @override
  Future<List<PlaybackAudioTrack>> listAudioTracks() async =>
      const <PlaybackAudioTrack>[];

  @override
  Future<void> dispose() async {
    onDisposeStart();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    onDisposeEnd();
  }
}

Uint8List _validM4aBytes() {
  return Uint8List.fromList(<int>[
    0x00, 0x00, 0x00, 0x18, // size 24
    0x66, 0x74, 0x79, 0x70, // 'ftyp'
    0x4D, 0x34, 0x41, 0x20, // 'M4A '
    0x00, 0x00, 0x00, 0x00,
    0x4D, 0x34, 0x41, 0x20,
    0x6D, 0x70, 0x34, 0x32,
    0x01, 0x02, 0x03, 0x04,
  ]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MpvAudioFilterBuilder', () {
    test('sanitizes HTTP headers against CRLF injection and builds deterministic digests', () {
      final fields = MpvAudioFilterBuilder.sanitizeHeaderFields(
        const <String, String>{
          'Authorization': 'Bearer abc\r\nX-Injected: evil',
          'Bad:Key': 'nope',
          '   ': 'empty',
        },
      );
      expect(fields, <String>['Authorization: Bearer abcX-Injected: evil']);

      final d1 = MpvAudioFilterBuilder.canonicalHeadersDigest(
        const <String, String>{'Authorization': 'Bearer 1', 'X-A': '2'},
      );
      final d2 = MpvAudioFilterBuilder.canonicalHeadersDigest(
        const <String, String>{'x-a': '2', 'authorization': 'Bearer 1'},
      );
      final d3 = MpvAudioFilterBuilder.canonicalHeadersDigest(
        const <String, String>{'Authorization': 'Bearer other', 'X-A': '2'},
      );
      expect(d1, d2);
      expect(d1, isNot(d3));
    });

    test('validates track IDs and builds delay/gain/anti-clipping filters', () {
      expect(MpvAudioFilterBuilder.sanitizeAudioTrackId('2'), '2');
      expect(MpvAudioFilterBuilder.sanitizeAudioTrackId('auto'), isNull);
      expect(MpvAudioFilterBuilder.sanitizeAudioTrackId('no'), isNull);
      expect(MpvAudioFilterBuilder.sanitizeAudioTrackId('1;rm'), isNull);

      expect(MpvAudioFilterBuilder.buildAudioDelaySeconds(250), '0.250');
      expect(MpvAudioFilterBuilder.buildAudioDelaySeconds(-500), '-0.500');
      expect(MpvAudioFilterBuilder.buildAudioDelaySeconds(99999), '10.000');

      expect(
        MpvAudioFilterBuilder.buildAudioFilterChain(gainDb: 0),
        '',
      );
      expect(
        MpvAudioFilterBuilder.buildAudioFilterChain(
          gainDb: 12,
          preventClipping: true,
        ),
        '',
      );
      expect(
        MpvAudioFilterBuilder.buildAudioFilterChain(
          gainDb: 12,
          preventClipping: false,
        ),
        '',
      );
      expect(
        MpvAudioFilterBuilder.buildAudioFilterChain(gainDb: -6),
        '',
      );
      expect(MpvAudioFilterBuilder.playbackVolumeMax, '250');
      expect(MpvAudioFilterBuilder.buildPlaybackVolumePercent(0), '100');
      expect(MpvAudioFilterBuilder.buildPlaybackVolumePercent(2), '107.9775');
      expect(MpvAudioFilterBuilder.buildPlaybackVolumePercent(12), '158.4893');
      expect(MpvAudioFilterBuilder.buildPlaybackVolumePercent(20), '215.4435');
      expect(MpvAudioFilterBuilder.buildPlaybackVolumePercent(99), '215.4435');
      expect(MpvAudioFilterBuilder.buildPlaybackVolumePercent(-6), '79.4328');
      expect(MpvAudioFilterBuilder.buildPlaybackVolumePercent(-99), '46.4159');
    });
  });

  group('MediaKitFrameThumbnailAdapter (FrameThumbnailPort)', () {
    test('forwards WebDAV httpHeaders, isolates cache by header digest, and probes metadata', () async {
      final openedSources = <MediaSourceHandle>[];
      final workers = <_FakeHeadlessWorker>[];
      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: 2,
        workerFactory: ({required int maxWidth}) {
          final w = _FakeHeadlessWorker(
            onOpen: openedSources.add,
            onScreenshot: (pos, src) => Uint8List.fromList(<int>[
              0xFF,
              0xD8,
              0xFF,
              0xE0,
              (src.httpHeaders['Authorization'] ?? '').length,
              pos.inSeconds & 0xFF,
            ]),
          );
          workers.add(w);
          return w;
        },
      );
      addTearDown(adapter.dispose);

      final srcA = MediaSourceHandle(
        uri: 'https://dav.example.com/ep1.mkv',
        scheme: MediaSourceScheme.webdav,
        httpHeaders: const <String, String>{'Authorization': 'Bearer aaa'},
      );
      final srcB = srcA.copyWith(
        httpHeaders: const <String, String>{'Authorization': 'Bearer longer-b'},
      );

      final frameA1 = await adapter.captureThumbnail(
        FrameThumbnailRequest(source: srcA, position: const Duration(seconds: 3)),
      );
      final frameA2 = await adapter.captureThumbnail(
        FrameThumbnailRequest(source: srcA, position: const Duration(seconds: 3)),
      );
      expect(frameA1.isOk, isTrue);
      expect(frameA2.isOk, isTrue);
      expect(openedSources, hasLength(1));
      expect(openedSources.first.httpHeaders['Authorization'], 'Bearer aaa');

      final frameB = await adapter.captureThumbnail(
        FrameThumbnailRequest(source: srcB, position: const Duration(seconds: 3)),
      );
      expect(frameB.isOk, isTrue);
      expect(frameB.valueOrNull, isNot(equals(frameA1.valueOrNull)));
      expect(openedSources, hasLength(2));
      expect(
        openedSources.last.httpHeaders['Authorization'],
        'Bearer longer-b',
      );
      expect(workers.first.disposed, isTrue);

      final probeRes = await adapter.probeMedia(srcB, mediaType: 'video');
      expect(probeRes.isOk, isTrue);
      expect(probeRes.valueOrNull!.durationMs, 15000);
      expect(probeRes.valueOrNull!.audioTracks, hasLength(2));
      expect(probeRes.valueOrNull!.firstFrameJpeg, isNotNull);
      expect(workers.last.disposed, isTrue);
    });

    test('retires in-flight worker on key change without aborting active capture', () async {
      final gate = Completer<void>();
      final workers = <_DelayedFakeWorker>[];
      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: 2,
        workerFactory: ({required int maxWidth}) {
          final w = _DelayedFakeWorker(
            openGate: workers.isEmpty ? gate.future : Future<void>.value(),
          );
          workers.add(w);
          return w;
        },
      );
      addTearDown(adapter.dispose);

      final srcA = MediaSourceHandle(
        uri: 'https://dav.example.com/a.mkv',
        scheme: MediaSourceScheme.webdav,
        httpHeaders: const <String, String>{'Authorization': 'Bearer a'},
      );
      final srcB = srcA.copyWith(
        httpHeaders: const <String, String>{'Authorization': 'Bearer b'},
      );

      final futureA = adapter.captureThumbnail(
        FrameThumbnailRequest(source: srcA, position: const Duration(seconds: 1)),
      );
      await Future<void>.delayed(Duration.zero);
      final futureB = adapter.captureThumbnail(
        FrameThumbnailRequest(source: srcB, position: const Duration(seconds: 1)),
      );
      await Future<void>.delayed(Duration.zero);
      expect(workers, hasLength(2));
      expect(workers.first.disposed, isFalse);

      gate.complete();
      final results = await Future.wait([futureA, futureB]);
      expect(results[0].isOk, isTrue);
      expect(results[1].isOk, isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(workers.first.disposed, isTrue);
      expect(workers.last.disposed, isFalse);
    });

    test('reuses pooled worker across same-header URI switches without disposing and isolates cache by URI', () async {
      final openedUris = <String>[];
      final workers = <_FakeHeadlessWorker>[];
      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: 2,
        workerFactory: ({required int maxWidth}) {
          final w = _FakeHeadlessWorker(
            onOpen: (src) => openedUris.add(src.uri),
            onScreenshot: (pos, src) => Uint8List.fromList(<int>[
              0xFF,
              0xD8,
              0xFF,
              0xE0,
              src.uri.hashCode & 0xFF,
              pos.inSeconds & 0xFF,
            ]),
          );
          workers.add(w);
          return w;
        },
      );
      addTearDown(adapter.dispose);

      final localSrc = MediaSourceHandle(
        uri: r'C:\Videos\local_ep1.mkv',
        scheme: MediaSourceScheme.local,
      );
      final smbSrc = MediaSourceHandle(
        uri: 'http://127.0.0.1:45123/tok/1/ep1.mkv',
        scheme: MediaSourceScheme.smb,
      );

      final localFrame = await adapter.captureThumbnail(
        FrameThumbnailRequest(
          source: localSrc,
          position: const Duration(seconds: 5),
        ),
      );
      final smbFrame = await adapter.captureThumbnail(
        FrameThumbnailRequest(
          source: smbSrc,
          position: const Duration(seconds: 5),
        ),
      );
      expect(localFrame.isOk, isTrue);
      expect(smbFrame.isOk, isTrue);
      expect(smbFrame.valueOrNull, isNot(equals(localFrame.valueOrNull)));
      expect(workers, hasLength(1));
      expect(workers.single.disposed, isFalse);
      expect(openedUris, <String>[localSrc.uri, smbSrc.uri]);

      // Switching back to the cached local URI returns the cached frame
      // without re-opening or disposing the worker.
      final cachedLocalFrame = await adapter.captureThumbnail(
        FrameThumbnailRequest(
          source: localSrc,
          position: const Duration(seconds: 5),
        ),
      );
      expect(cachedLocalFrame.isOk, isTrue);
      expect(cachedLocalFrame.valueOrNull, equals(localFrame.valueOrNull));
      expect(openedUris, <String>[localSrc.uri, smbSrc.uri]);
    });

    test('serializes retired worker disposals on header digest change without overlapping native teardown', () async {
      var activeDisposes = 0;
      var maxConcurrentDisposes = 0;
      final disposeOrder = <int>[];
      final openGates = <Completer<void>>[Completer<void>(), Completer<void>()];
      final workers = <HeadlessMediaWorkerBackend>[];

      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: 2,
        workerFactory: ({required int maxWidth}) {
          final id = workers.length;
          final worker = _TrackingDisposeWorker(
            id: id,
            openGate: id < openGates.length ? openGates[id].future : null,
            onDisposeStart: () {
              activeDisposes++;
              if (activeDisposes > maxConcurrentDisposes) {
                maxConcurrentDisposes = activeDisposes;
              }
            },
            onDisposeEnd: () {
              activeDisposes--;
              disposeOrder.add(id);
            },
          );
          workers.add(worker);
          return worker;
        },
      );

      final srcA = MediaSourceHandle(
        uri: 'http://127.0.0.1:45123/tok/1/ep1.mkv',
        scheme: MediaSourceScheme.smb,
      );
      final srcB = MediaSourceHandle(
        uri: 'https://dav.example.com/ep1.mkv',
        scheme: MediaSourceScheme.webdav,
        httpHeaders: const <String, String>{'Authorization': 'Bearer new-cred'},
      );

      // Spin up 2 workers concurrently on pool A, then release both into idle.
      final f1 = adapter.captureThumbnail(
        FrameThumbnailRequest(
          source: srcA,
          position: const Duration(seconds: 1),
        ),
      );
      final f2 = adapter.captureThumbnail(
        FrameThumbnailRequest(
          source: srcA,
          position: const Duration(seconds: 2),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      openGates[0].complete();
      openGates[1].complete();
      await Future.wait([f1, f2]);
      expect(workers, hasLength(2));

      // Switch to different auth headers -> retires both workers from pool A.
      final f3 = await adapter.captureThumbnail(
        FrameThumbnailRequest(
          source: srcB,
          position: const Duration(seconds: 1),
        ),
      );
      expect(f3.isOk, isTrue);

      await adapter.dispose();
      expect(maxConcurrentDisposes, 1);
      expect(disposeOrder, containsAll(<int>[0, 1, 2]));
    });

    test('probeMedia uses preciseSeek, skips solid-black candidate frames, and returns diagnostic reason on failure', () async {
      final blackJpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00]);
      final realJpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x77]);
      final workers = <_FakeHeadlessWorker>[];
      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: 1,
        blankFrameDetector: (bytes) async => bytes[4] == 0x00,
        workerFactory: ({required int maxWidth}) {
          final w = _FakeHeadlessWorker(
            duration: const Duration(minutes: 53, seconds: 5),
            onOpen: (_) {},
            onScreenshot: (pos, _) {
              // Simulate black fade-in at 3s, real scene at 10% (~318.5s).
              if (pos.inMilliseconds < 10000) return blackJpeg;
              return realJpeg;
            },
          );
          workers.add(w);
          return w;
        },
      );
      addTearDown(adapter.dispose);

      final src = MediaSourceHandle(
        uri: r'C:\Videos\Understand FAST English in 2027 [480p].mp4',
        scheme: MediaSourceScheme.local,
      );
      final okRes = await adapter.probeMedia(src, mediaType: 'video');
      expect(okRes.isOk, isTrue);
      expect(workers.single.openPreciseSeekCalls, <bool>[true]);
      expect(workers.single.seekHistory.first, const Duration(seconds: 3));
      expect(workers.single.seekHistory.length, greaterThanOrEqualTo(2));
      expect(okRes.valueOrNull!.firstFrameJpeg, equals(realJpeg));
      expect(okRes.valueOrNull!.thumbnailFailureReason, isNull);

      // captureThumbnail keeps fast non-precise seek for timeline scrubbing.
      final thumbRes = await adapter.captureThumbnail(
        FrameThumbnailRequest(source: src, position: const Duration(seconds: 2)),
      );
      expect(thumbRes.isOk, isTrue);
      expect(workers.last.openPreciseSeekCalls, <bool>[false]);

      // All-black video falls back to first decoded valid JPEG rather than dropping cover.
      final allBlackAdapter = MediaKitFrameThumbnailAdapter(
        workerCount: 1,
        blankFrameDetector: (_) async => true,
        workerFactory: ({required int maxWidth}) => _FakeHeadlessWorker(
          duration: const Duration(seconds: 12),
          onOpen: (_) {},
          onScreenshot: (_, __) => blackJpeg,
        ),
      );
      addTearDown(allBlackAdapter.dispose);
      final darkRes = await allBlackAdapter.probeMedia(src, mediaType: 'video');
      expect(darkRes.isOk, isTrue);
      expect(darkRes.valueOrNull!.firstFrameJpeg, equals(blackJpeg));
      expect(darkRes.valueOrNull!.thumbnailFailureReason, isNull);

      // Failure to capture any valid JPEG yields explicit diagnosable reason.
      final failAdapter = MediaKitFrameThumbnailAdapter(
        workerCount: 1,
        workerFactory: ({required int maxWidth}) => _FakeHeadlessWorker(
          duration: const Duration(seconds: 12),
          errorMessage: 'decoder failed',
          onOpen: (_) {},
          onScreenshot: (_, __) => null,
        ),
      );
      addTearDown(failAdapter.dispose);
      final failRes = await failAdapter.probeMedia(src, mediaType: 'video');
      expect(failRes.isOk, isTrue);
      expect(failRes.valueOrNull!.firstFrameJpeg, isNull);
      expect(
        failRes.valueOrNull!.thumbnailFailureReason,
        contains('decoder failed'),
      );
    });

    test('captureThumbnail rejects non-JPEG bytes and FrameThumbnailMetadataProbe forwards cancelToken and diagnostic reason', () async {
      final invalidAdapter = MediaKitFrameThumbnailAdapter(
        workerCount: 1,
        workerFactory: ({required int maxWidth}) => _FakeHeadlessWorker(
          onOpen: (_) {},
          onScreenshot: (_, __) => Uint8List.fromList(<int>[1, 2, 3, 4]),
        ),
      );
      addTearDown(invalidAdapter.dispose);

      final src = MediaSourceHandle(
        uri: r'C:\Videos\bad_frame.mp4',
        scheme: MediaSourceScheme.local,
      );
      final thumbRes = await invalidAdapter.captureThumbnail(
        FrameThumbnailRequest(source: src, position: const Duration(seconds: 1)),
      );
      expect(thumbRes.isErr, isTrue);

      final token = CancelToken();
      final cancelWorker = _FakeHeadlessWorker(
        onOpen: (_) {},
        onScreenshot: (_, __) {
          token.cancel('user switched library');
          return Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00]);
        },
      );
      final cancelAdapter = MediaKitFrameThumbnailAdapter(
        workerCount: 1,
        blankFrameDetector: (_) async => true,
        workerFactory: ({required int maxWidth}) => cancelWorker,
      );
      addTearDown(cancelAdapter.dispose);

      final probe = FrameThumbnailMetadataProbe(thumbnailPort: cancelAdapter);
      final cancelRes = await probe.probe(
        src.uri,
        mediaType: 'video',
        cancelToken: token,
      );
      expect(cancelRes.isErr, isTrue);
      expect(cancelRes.errorOrNull!.code, EchoErrorCode.cancelled);
      expect(cancelWorker.disposed, isTrue);

      final diagProbe = FrameThumbnailMetadataProbe(thumbnailPort: invalidAdapter);
      final diagRes = await diagProbe.probe(src.uri, mediaType: 'video');
      expect(diagRes.isOk, isTrue);
      expect(diagRes.valueOrNull!.firstFrameJpeg, isNull);
      expect(diagRes.valueOrNull!.thumbnailFailureReason, isNotNull);

      // Raw managed opaque references must fail fast (0ms, no libmpv stall).
      for (final rawRef in const <String>[
        'phasset://ASSET-10S%2FL0%2F001/Clip10s.mov',
        'local-bookmark://FAKE_TOKEN',
      ]) {
        final rawRes = await diagProbe.probe(rawRef, mediaType: 'video');
        expect(rawRes.isErr, isTrue);
        expect(rawRes.errorOrNull!.code, EchoErrorCode.invalidInput);
      }
    });

    test('probeMedia skips frame extraction when captureFrame=false and uses fast keyframe seek for remote HTTP/SMB sources', () async {
      final realJpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 0x55]);
      final workers = <_FakeHeadlessWorker>[];
      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: 1,
        blankFrameDetector: (_) async => false,
        workerFactory: ({required int maxWidth}) {
          final w = _FakeHeadlessWorker(
            duration: const Duration(minutes: 45),
            onOpen: (_) {},
            onScreenshot: (_, __) => realJpeg,
          );
          workers.add(w);
          return w;
        },
      );
      addTearDown(adapter.dispose);

      final remoteSrc = MediaSourceHandle(
        uri: 'http://127.0.0.1:45678/tok/1/Shameless.S01E01.mkv',
        scheme: MediaSourceScheme.smb,
      );
      final coverRes = await adapter.probeMedia(
        remoteSrc,
        mediaType: 'video',
        captureFrame: true,
      );
      expect(coverRes.isOk, isTrue);
      expect(coverRes.valueOrNull!.durationMs, const Duration(minutes: 45).inMilliseconds);
      expect(coverRes.valueOrNull!.firstFrameJpeg, equals(realJpeg));
      expect(workers.last.openPreciseSeekCalls, <bool>[false]);
      expect(workers.last.seekHistory, isNotEmpty);

      final durOnlyRes = await adapter.probeMedia(
        remoteSrc,
        mediaType: 'video',
        captureFrame: false,
      );
      expect(durOnlyRes.isOk, isTrue);
      expect(durOnlyRes.valueOrNull!.durationMs, const Duration(minutes: 45).inMilliseconds);
      expect(durOnlyRes.valueOrNull!.firstFrameJpeg, isNull);
      expect(workers.last.openPreciseSeekCalls, <bool>[false]);
      expect(workers.last.seekHistory, isEmpty);
    });

    test('retryScreenshotWithBackoff retries delayed null frames and restores pause state', () async {
      var plays = 0;
      var pauses = 0;
      var attempts = 0;
      var playing = false;
      final validJpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9, 0x11]);
      final bytes = await captureJpegWithRetry(
        isPlaying: () => playing,
        play: () async {
          plays++;
          playing = true;
        },
        pause: () async {
          pauses++;
          playing = false;
        },
        takeScreenshot: () async {
          attempts++;
          return attempts < 4 ? null : validJpeg;
        },
        delays: const <Duration>[
          Duration.zero,
          Duration.zero,
          Duration.zero,
          Duration.zero,
        ],
      );
      expect(bytes, equals(validJpeg));
      expect(attempts, 4);
      expect(plays, 1);
      expect(pauses, 1);
      expect(playing, isFalse);
    });
  });

  group('PlatformAudioExtractionAdapter (AudioExtractionPort)', () {
    const channel = MethodChannel('app.echospeak/media_extractor_test');
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('echo_adapter_media_');
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('forwards httpHeaders, audioTrackId, delayMs, gainDb, preventClipping and releases bookmarks', () async {
      final capturedCalls = <MethodCall>[];
      var bookmarkReleased = 0;

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        capturedCalls.add(call);
        final args = call.arguments as Map<Object?, Object?>;
        final outPath = args['outputPath'] as String;
        if (call.method == 'extractClipToM4a') {
          File(outPath).writeAsBytesSync(_validM4aBytes(), flush: true);
          return <String, Object?>{
            'outputPath': outPath,
            'durationMs': 4000,
            'peakLimited': true,
          };
        }
        if (call.method == 'extractPcm16ToFile') {
          File(outPath).writeAsBytesSync(Uint8List(3200), flush: true);
          return <String, Object?>{
            'outputPath': outPath,
            'sampleRate': 16000,
            'byteLength': 3200,
            'peakLimited': true,
          };
        }
        return null;
      });

      final localFile = File('${tempDir.path}/sample.mkv')
        ..writeAsBytesSync(<int>[1, 2, 3]);

      final adapter = PlatformAudioExtractionAdapter(
        channel: channel,
        tempDirectory: tempDir,
        bookmarkResolver: (uri) async => Ok((
          resolvedPath: localFile.path,
          release: () async {
            bookmarkReleased++;
          },
        )),
        supportsNative: true,
      );

      final webDavSource = MediaSourceHandle(
        uri: 'https://dav.example.com/talk.mkv',
        scheme: MediaSourceScheme.webdav,
        httpHeaders: const <String, String>{'Authorization': 'Bearer tok123'},
      );
      final clipRes = await adapter.extractClip(
        AudioExtractionRequest(
          source: webDavSource,
          startMs: 1000,
          endMs: 5000,
          audioTrackId: '2',
          delayMs: 350,
          gainDb: 18,
          preventClipping: true,
        ),
      );
      expect(clipRes.isOk, isTrue);
      expect(clipRes.valueOrNull!.peakLimited, isTrue);
      final clipArgs = capturedCalls.single.arguments as Map<Object?, Object?>;
      expect(clipArgs['sourcePath'], webDavSource.uri);
      expect(
        (clipArgs['httpHeaders'] as Map)['Authorization'],
        'Bearer tok123',
      );
      expect(clipArgs['audioTrackId'], '2');
      expect(clipArgs['delayMs'], 350);
      expect(clipArgs['gainDb'], 18);
      expect(clipArgs['preventClipping'], isTrue);

      final pcmPath = '${tempDir.path}/out.pcm';
      final pcmRes = await adapter.extractPcm16(
        PcmExtractionRequest(
          source: MediaSourceHandle(
            uri: 'local-bookmark://TOK',
            scheme: MediaSourceScheme.local,
          ),
          outputPath: pcmPath,
          audioTrackId: '2',
          delayMs: -150,
          gainDb: 6,
          preventClipping: true,
        ),
      );
      expect(pcmRes.isOk, isTrue);
      expect(pcmRes.valueOrNull!.peakLimited, isTrue);
      expect(bookmarkReleased, 1);

      // Verify phasset:// references route through bookmarkResolver for PCM too.
      final phRes = await adapter.extractPcm16(
        PcmExtractionRequest(
          source: MediaSourceHandle(
            uri: 'phasset://ASSET-99%2FL0%2F001/Lesson.mov',
            scheme: MediaSourceScheme.local,
          ),
          outputPath: '${tempDir.path}/out_ph.pcm',
        ),
      );
      expect(phRes.isOk, isTrue);
      expect(bookmarkReleased, 2);

      final bridge = AudioExtractionPortAdapter(adapter);
      final bridgedRes = await bridge.extractClip(
        sourceUri: webDavSource.uri,
        startMs: 1000,
        endMs: 5000,
        httpHeaders: webDavSource.httpHeaders,
        audioTrackId: '2',
        delayMs: 100,
        gainDb: 4,
      );
      expect(bridgedRes.isOk, isTrue);
      final bridgedArgs = capturedCalls.last.arguments as Map<Object?, Object?>;
      expect(
        (bridgedArgs['httpHeaders'] as Map)['Authorization'],
        'Bearer tok123',
      );
      expect(bridgedArgs['audioTrackId'], '2');
      expect(bridgedArgs['delayMs'], 100);
      expect(bridgedArgs['gainDb'], 4);
    });

    test('never falls back silently when native channel is unavailable', () async {
      final adapter = PlatformAudioExtractionAdapter(
        channel: channel,
        tempDirectory: tempDir,
        supportsNative: true,
      );
      final localFile = File('${tempDir.path}/sample.opus')
        ..writeAsBytesSync(<int>[1, 2, 3]);
      final res = await adapter.extractClip(
        AudioExtractionRequest(
          source: MediaSourceHandle(
            uri: localFile.path,
            scheme: MediaSourceScheme.local,
          ),
          startMs: 0,
          endMs: 2000,
        ),
      );
      expect(res.isErr, isTrue);
      expect(res.errorOrNull!.code, EchoErrorCode.unknown);
    });
  });

  group('TransportMediaEngineBridge', () {
    test('bridges IMediaEngine calls and preserves httpHeaders into PlaybackTransportPort', () async {
      final transport = InMemoryPlaybackTransportPort(
        availableTracks: const <PlaybackAudioTrack>[
          PlaybackAudioTrack(id: '1', title: 'English', languageCode: 'en'),
        ],
      );
      final bridge = TransportMediaEngineBridge(transport);
      addTearDown(() async {
        await bridge.dispose();
        await transport.dispose();
      });

      final openRes = await bridge.open(
        'https://dav.example.com/movie.mkv',
        initialPosition: const Duration(seconds: 2),
        httpHeaders: const <String, String>{'Authorization': 'Bearer bridge'},
      );
      expect(openRes.isOk, isTrue);
      expect(
        transport.lastOpenedSource?.httpHeaders['Authorization'],
        'Bearer bridge',
      );
      expect(bridge.currentState.position, const Duration(seconds: 2));
    });
  });

  group('MediaKitFrameThumbnailAdapter idempotent dispose', () {
    test('double dispose tears down each worker exactly once', () async {
      var disposeCount = 0;
      final adapter = MediaKitFrameThumbnailAdapter(
        workerCount: 2,
        workerFactory: ({required int maxWidth}) => _CountingDisposeWorker(
          onDispose: () => disposeCount++,
        ),
      );
      final src = MediaSourceHandle(
        uri: '/tmp/idempotent.mkv',
        scheme: MediaSourceScheme.local,
      );
      final res = await adapter.captureThumbnail(
        FrameThumbnailRequest(
          source: src,
          position: const Duration(seconds: 1),
          maxWidth: 160,
        ),
      );
      expect(res.isOk, isTrue);

      await Future.wait<void>(<Future<void>>[
        adapter.dispose(),
        adapter.dispose(),
      ]);
      await adapter.dispose();
      expect(disposeCount, 1);
    });
  });
}

final class _CountingDisposeWorker implements HeadlessMediaWorkerBackend {
  _CountingDisposeWorker({required this.onDispose});

  final VoidCallback onDispose;

  @override
  String? get lastError => null;

  @override
  Future<void> open(MediaSourceHandle source, {bool preciseSeek = false}) async {}

  @override
  Future<Duration> waitForDuration(Duration timeout) async =>
      const Duration(seconds: 10);

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<Uint8List?> screenshotJpeg({
    bool waitForSeekFlush = false,
    CancelToken? cancelToken,
  }) async =>
      Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]);

  @override
  Future<List<PlaybackAudioTrack>> listAudioTracks() async =>
      const <PlaybackAudioTrack>[];

  @override
  Future<void> dispose() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    onDispose();
  }
}
