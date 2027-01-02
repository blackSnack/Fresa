import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

/// Second independent implementation of [PlaybackTransportPort] backed by a
/// minimal state record to prove substitutability alongside
/// [InMemoryPlaybackTransportPort].
final class _RecordingPlaybackTransportPort implements PlaybackTransportPort {
  _RecordingPlaybackTransportPort({
    Duration duration = const Duration(seconds: 30),
    List<PlaybackAudioTrack> tracks = const <PlaybackAudioTrack>[
      PlaybackAudioTrack(id: '1', title: 'Track 1', languageCode: 'en'),
      PlaybackAudioTrack(id: '2', title: 'Track 2', languageCode: 'ja'),
    ],
    List<AudioOutputDeviceInfo> devices = const <AudioOutputDeviceInfo>[
      AudioOutputDeviceInfo(id: 'spk-1', description: 'Speakers'),
    ],
  })  : _devices = devices,
        _state = PlaybackTransportState(
          duration: duration,
          audioTracks: tracks,
          activeAudioTrackId: tracks.first.id,
        );

  final FakeVideoRenderSurface _surface =
      FakeVideoRenderSurface(surfaceId: 'recording-surface-1');
  final List<AudioOutputDeviceInfo> _devices;
  PlaybackTransportState _state;

  @override
  VideoRenderSurface get renderSurface => _surface;

  @override
  PlaybackTransportState get currentState => _state;

  @override
  Stream<PlaybackTransportState> get stateStream =>
      const Stream<PlaybackTransportState>.empty();

  @override
  Stream<Duration> get positionStream => const Stream<Duration>.empty();

  @override
  Future<Result<void, EchoError>> open(
    MediaSourceHandle source, {
    Duration initialPosition = Duration.zero,
  }) async {
    _state = _state.copyWith(
      source: source,
      position: initialPosition < Duration.zero ? Duration.zero : initialPosition,
      isPlaying: false,
      clearAbLoop: true,
      clearErrorMessage: true,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> play() async {
    _state = _state.copyWith(isPlaying: true);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    _state = _state.copyWith(isPlaying: false);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    final clamped = position < Duration.zero
        ? Duration.zero
        : (position > _state.duration ? _state.duration : position);
    _state = _state.copyWith(position: clamped);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async {
    if (rate < PlaybackTransportPort.minRate ||
        rate > PlaybackTransportPort.maxRate) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'rate out of bounds'),
      );
    }
    _state = _state.copyWith(rate: rate);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(
    String trackId, {
    AudioTrackConfig? config,
  }) async {
    if (!_state.audioTracks.any((t) => t.id == trackId)) {
      return Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'missing $trackId'),
      );
    }
    if (config != null && config.trackId != trackId) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'mismatched track'),
      );
    }
    _state = _state.copyWith(
      activeAudioTrackId: trackId,
      activeTrackConfig: config,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> applyAudioTrackConfig(
    AudioTrackConfig config, {
    bool preventClipping = true,
  }) async {
    if (!_state.audioTracks.any((t) => t.id == config.trackId)) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'missing track'),
      );
    }
    _state = _state.copyWith(
      activeAudioTrackId: config.trackId,
      activeTrackConfig: config,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setPreferredOutputDevice(
    String? deviceId, {
    String? deviceName,
  }) async {
    if ((deviceId == null || deviceId.isEmpty) &&
        (deviceName == null || deviceName.isEmpty)) {
      _state = _state.copyWith(clearPreferredOutputDeviceId: true);
      return const Ok<void, EchoError>(null);
    }
    final match = _devices.where((d) =>
        (deviceId != null && d.id == deviceId) ||
        (deviceName != null &&
            d.description.toLowerCase().contains(deviceName.toLowerCase())));
    if (match.isEmpty) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'device not found'),
      );
    }
    _state = _state.copyWith(preferredOutputDeviceId: match.first.id);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async {
    if (start < Duration.zero || end <= start) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'invalid loop'),
      );
    }
    _state = _state.copyWith(abLoop: PlaybackAbLoop(start: start, end: end));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> clearAbLoop() async {
    _state = _state.copyWith(clearAbLoop: true);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<CapturedVideoFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    return Ok<CapturedVideoFrame, EchoError>(
      CapturedVideoFrame(
        width: maxWidth,
        height: (maxWidth * 9 / 16).round(),
        jpegBytes: Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xD9]),
      ),
    );
  }

  @override
  Future<void> dispose() async {}
}

/// Second independent implementation of [FrameThumbnailPort] without shared
/// implementation code.
final class _AltFrameThumbnailPort implements FrameThumbnailPort {
  final List<FrameThumbnailRequest> seen = <FrameThumbnailRequest>[];
  bool _disposed = false;

  @override
  Future<Result<Uint8List, EchoError>> captureThumbnail(
    FrameThumbnailRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (_disposed) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'disposed'),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
    }
    if (request.maxWidth <= 0) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: 'bad width'),
      );
    }
    seen.add(request);
    final tag = request.source.httpHeaders.values.join('|').length & 0xFF;
    return Ok<Uint8List, EchoError>(
      Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, tag, request.maxWidth & 0xFF]),
    );
  }

  @override
  Future<Result<MediaProbeResult, EchoError>> probeMedia(
    MediaSourceHandle source, {
    required String mediaType,
    int maxThumbnailWidth = 720,
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async {
    if (_disposed) {
      return const Err<MediaProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.unknown, message: 'disposed'),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
    }
    return Ok<MediaProbeResult, EchoError>(
      MediaProbeResult(
        durationMs: 24000,
        firstFrameJpeg: (mediaType == 'video' && captureFrame)
            ? Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xD9])
            : null,
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
  }
}

/// Second independent implementation of [AudioExtractionPort] returning minimal
/// valid ISO-BMFF M4A segments matching the exact port contract.
final class _AltAudioExtractionPort implements AudioExtractionPort {
  final List<AudioExtractionRequest> clipRequests = <AudioExtractionRequest>[];
  final List<PcmExtractionRequest> pcmRequests = <PcmExtractionRequest>[];

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
    }
    final valid = request.validate();
    if (valid.isErr) {
      return Err<ExtractedAudioClip, EchoError>(valid.errorOrNull!);
    }
    clipRequests.add(request);
    onProgress?.call(const TaskProgress(completed: 1, total: 2, message: 'start'));
    final spanMs = (request.endMs - request.startMs).clamp(500, 600000);
    final size = ((spanMs / 1000.0) * (request.targetBitrateBps / 8.0))
        .round()
        .clamp(4096, 240000);
    final buf = Uint8List(size);
    buf.setRange(0, 12, const <int>[
      0x00, 0x00, 0x00, 0x18,
      0x66, 0x74, 0x79, 0x70,
      0x4D, 0x34, 0x41, 0x20,
    ]);
    onProgress?.call(
      const TaskProgress(completed: 2, total: 2, message: 'done', isDone: true),
    );
    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: buf,
        durationMs: spanMs,
        peakLimited: request.preventClipping && request.gainDb > 0,
      ),
    );
  }

  @override
  Future<Result<ExtractedPcmAudio, EchoError>> extractPcm16(
    PcmExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedPcmAudio, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
    }
    final valid = request.validate();
    if (valid.isErr) {
      return Err<ExtractedPcmAudio, EchoError>(valid.errorOrNull!);
    }
    pcmRequests.add(request);
    final durMs = request.maxDurationMs > 0 ? request.maxDurationMs : 1000;
    final byteLen = (request.sampleRateHz * durMs / 1000.0).round() * 2;
    return Ok<ExtractedPcmAudio, EchoError>(
      ExtractedPcmAudio(
        outputPath: request.outputPath,
        sampleRateHz: request.sampleRateHz,
        byteLength: byteLen,
        peakLimited: request.preventClipping && request.gainDb > 0,
      ),
    );
  }
}

void main() {
  final webDavSource = MediaSourceHandle(
    uri: 'https://dav.example.com/media/lecture.mkv',
    scheme: MediaSourceScheme.webdav,
    httpHeaders: const <String, String>{'Authorization': 'Bearer secret-token'},
  );

  group('Fail-fast port placeholders (ADR-0007)', () {
    test('all three engine_playback providers throw UnboundPortError without override', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      expect(
        () => container.read(playbackTransportPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(frameThumbnailPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
      expect(
        () => container.read(audioExtractionPortProvider),
        throwsA(isA<UnboundPortError>()),
      );
    });
  });

  group('PlaybackTransportPort + VideoRenderSurface dual-implementation contract', () {
    final factories = <String, PlaybackTransportPort Function()>{
      'InMemoryPlaybackTransportPort': () => InMemoryPlaybackTransportPort(
            availableTracks: const <PlaybackAudioTrack>[
              PlaybackAudioTrack(id: '1', title: 'EN', languageCode: 'en'),
              PlaybackAudioTrack(id: '2', title: 'JA', languageCode: 'ja'),
            ],
            availableOutputDevices: const <AudioOutputDeviceInfo>[
              AudioOutputDeviceInfo(id: 'spk-1', description: 'Speakers'),
            ],
          ),
      'RecordingPlaybackTransportPort': () => _RecordingPlaybackTransportPort(),
    };

    for (final entry in factories.entries) {
      test('${entry.key} honors transport, headers, track config, device routing, AB loop, and opaque surface', () async {
        final port = entry.value();
        addTearDown(port.dispose);

        expect(port.renderSurface.surfaceId, isNotEmpty);
        expect(port.renderSurface.supportsFullscreen, isTrue);
        expect(port.renderSurface.isFullscreen, isFalse);
        expect((await port.renderSurface.toggleFullscreen()).isOk, isTrue);
        expect(port.renderSurface.isFullscreen, isTrue);
        expect((await port.renderSurface.exitFullscreen()).isOk, isTrue);
        expect(port.renderSurface.isFullscreen, isFalse);

        final openRes = await port.open(
          webDavSource,
          initialPosition: const Duration(milliseconds: 1200),
        );
        expect(openRes.isOk, isTrue);
        expect(port.currentState.source?.httpHeaders['Authorization'],
            'Bearer secret-token');
        expect(port.currentState.position, const Duration(milliseconds: 1200));

        expect((await port.play()).isOk, isTrue);
        expect(port.currentState.isPlaying, isTrue);
        expect((await port.pause()).isOk, isTrue);
        expect(port.currentState.isPlaying, isFalse);

        expect((await port.setRate(0.4)).isErr, isTrue);
        expect((await port.setRate(3.5)).isErr, isTrue);
        expect((await port.setRate(3.0)).isOk, isTrue);
        expect((await port.setRate(1.5)).isOk, isTrue);
        expect(port.currentState.rate, 1.5);

        final cfg = AudioTrackConfig(trackId: '2', delayMs: 250, gainDb: 6);
        expect((await port.selectAudioTrack('missing')).isErr, isTrue);
        expect(
          (await port.selectAudioTrack('1', config: cfg)).isErr,
          isTrue,
        );
        expect((await port.selectAudioTrack('2', config: cfg)).isOk, isTrue);
        expect(port.currentState.activeAudioTrackId, '2');
        expect(port.currentState.activeTrackConfig, cfg);
        expect(
          (await port.applyAudioTrackConfig(
            AudioTrackConfig(trackId: 'missing', delayMs: 0, gainDb: 0),
          ))
              .isErr,
          isTrue,
        );

        expect(
          (await port.setPreferredOutputDevice('nonexistent')).isErr,
          isTrue,
        );
        expect((await port.setPreferredOutputDevice('spk-1')).isOk, isTrue);
        expect(port.currentState.preferredOutputDeviceId, 'spk-1');
        expect((await port.setPreferredOutputDevice(null)).isOk, isTrue);
        expect(port.currentState.preferredOutputDeviceId, isNull);

        expect(
          (await port.setAbLoop(
            const Duration(seconds: 5),
            const Duration(seconds: 3),
          ))
              .isErr,
          isTrue,
        );
        expect(
          (await port.setAbLoop(
            const Duration(seconds: 2),
            const Duration(seconds: 6),
          ))
              .isOk,
          isTrue,
        );
        expect(
          port.currentState.abLoop,
          const PlaybackAbLoop(
            start: Duration(seconds: 2),
            end: Duration(seconds: 6),
          ),
        );
        expect((await port.clearAbLoop()).isOk, isTrue);
        expect(port.currentState.abLoop, isNull);
      });
    }
  });

  group('FrameThumbnailPort dual-implementation contract', () {
    final factories = <String, FrameThumbnailPort Function()>{
      'InMemoryFrameThumbnailPort': () => InMemoryFrameThumbnailPort(),
      'AltFrameThumbnailPort': () => _AltFrameThumbnailPort(),
    };

    for (final entry in factories.entries) {
      test('${entry.key} isolates header contexts, validates width, probes metadata, and honors CancelToken', () async {
        final port = entry.value();
        addTearDown(port.dispose);

        final altSource = webDavSource.copyWith(
          httpHeaders: const <String, String>{'Authorization': 'Bearer other-long'},
        );
        final first = await port.captureThumbnail(
          FrameThumbnailRequest(
            source: webDavSource,
            position: const Duration(seconds: 2),
          ),
        );
        final second = await port.captureThumbnail(
          FrameThumbnailRequest(
            source: altSource,
            position: const Duration(seconds: 2),
          ),
        );
        expect(first.isOk, isTrue);
        expect(second.isOk, isTrue);
        expect(first.valueOrNull, isNot(equals(second.valueOrNull)));

        final badWidth = await port.captureThumbnail(
          FrameThumbnailRequest(
            source: webDavSource,
            position: const Duration(seconds: 2),
            maxWidth: 0,
          ),
        );
        expect(badWidth.isErr, isTrue);
        expect(badWidth.errorOrNull?.code, EchoErrorCode.invalidInput);

        final cancelled = CancelToken()..cancel('abort');
        final cancelRes = await port.captureThumbnail(
          FrameThumbnailRequest(
            source: webDavSource,
            position: const Duration(seconds: 4),
          ),
          cancelToken: cancelled,
        );
        expect(cancelRes.isErr, isTrue);
        expect(cancelRes.errorOrNull?.code, EchoErrorCode.cancelled);

        final videoProbe = await port.probeMedia(webDavSource, mediaType: 'video');
        expect(videoProbe.isOk, isTrue);
        expect(videoProbe.valueOrNull!.durationMs, greaterThan(0));
        expect(videoProbe.valueOrNull!.firstFrameJpeg, isNotNull);

        final audioProbe = await port.probeMedia(webDavSource, mediaType: 'audio');
        expect(audioProbe.isOk, isTrue);
        expect(audioProbe.valueOrNull!.firstFrameJpeg, isNull);
      });
    }
  });

  group('AudioExtractionPort dual-implementation contract', () {
    final factories = <String, AudioExtractionPort Function()>{
      'InMemoryAudioExtractionPort': () => InMemoryAudioExtractionPort(),
      'AltAudioExtractionPort': () => _AltAudioExtractionPort(),
    };

    for (final entry in factories.entries) {
      test('${entry.key} validates bounds, emits ~80KB M4A, tracks peak limiting, handles PCM, and honors CancelToken', () async {
        final port = entry.value();

        final badDelay = await port.extractClip(
          AudioExtractionRequest(
            source: webDavSource,
            startMs: 0,
            endMs: 2000,
            delayMs: 20000,
          ),
        );
        expect(badDelay.isErr, isTrue);
        expect(badDelay.errorOrNull?.code, EchoErrorCode.invalidInput);

        final badGain = await port.extractClip(
          AudioExtractionRequest(
            source: webDavSource,
            startMs: 0,
            endMs: 2000,
            gainDb: 25,
          ),
        );
        expect(badGain.isErr, isTrue);

        final cancelled = CancelToken()..cancel('abort');
        final cancelRes = await port.extractClip(
          AudioExtractionRequest(
            source: webDavSource,
            startMs: 0,
            endMs: 2000,
          ),
          cancelToken: cancelled,
        );
        expect(cancelRes.isErr, isTrue);
        expect(cancelRes.errorOrNull?.code, EchoErrorCode.cancelled);

        final progress = <TaskProgress>[];
        final res = await port.extractClip(
          AudioExtractionRequest(
            source: webDavSource,
            startMs: 1000,
            endMs: 11000,
            audioTrackId: '2',
            delayMs: -300,
            gainDb: 12,
            preventClipping: true,
          ),
          onProgress: progress.add,
        );
        expect(res.isOk, isTrue);
        final clip = res.valueOrNull!;
        expect(Mp4ContainerHeader.isValidFtypHeader(clip.m4aBytes), isTrue);
        expect(Mp4ContainerHeader.readMajorBrand(clip.m4aBytes), 'M4A ');
        expect(clip.m4aBytes.length, inInclusiveRange(75000, 100000));
        expect(clip.peakLimited, isTrue);
        expect(progress.last.isDone, isTrue);

        final zeroGain = await port.extractClip(
          AudioExtractionRequest(
            source: webDavSource,
            startMs: 0,
            endMs: 2000,
            gainDb: 0,
            preventClipping: true,
          ),
        );
        expect(zeroGain.isOk, isTrue);
        expect(zeroGain.valueOrNull!.peakLimited, isFalse);

        final pcmRes = await port.extractPcm16(
          PcmExtractionRequest(
            source: webDavSource,
            outputPath: 'memory://out.pcm',
            sampleRateHz: 16000,
            maxDurationMs: 500,
            audioTrackId: '2',
            delayMs: 150,
            gainDb: 6,
            preventClipping: true,
          ),
        );
        expect(pcmRes.isOk, isTrue);
        expect(pcmRes.valueOrNull!.byteLength, 16000);
        expect(pcmRes.valueOrNull!.peakLimited, isTrue);
      });
    }
  });

  group('PlaybackAudioTrack.isDefault and request validation bounds', () {
    test('PlaybackAudioTrack defaults isDefault to false and includes it in equality, hashCode, and toString', () {
      const implicitDefault = PlaybackAudioTrack(
        id: '1',
        title: 'English',
        languageCode: 'en',
      );
      const explicitFalse = PlaybackAudioTrack(
        id: '1',
        title: 'English',
        languageCode: 'en',
        isDefault: false,
      );
      const explicitTrue = PlaybackAudioTrack(
        id: '1',
        title: 'English',
        languageCode: 'en',
        isDefault: true,
      );

      expect(implicitDefault.isDefault, isFalse);
      expect(implicitDefault, explicitFalse);
      expect(implicitDefault.hashCode, explicitFalse.hashCode);
      expect(implicitDefault, isNot(explicitTrue));
      expect(explicitTrue.isDefault, isTrue);
      expect(explicitTrue.toString(), contains('isDefault: true'));
      expect(implicitDefault.toString(), contains('isDefault: false'));
    });

    test('AudioExtractionRequest.validate enforces exact delayMs and gainDb bounds', () {
      for (final validDelay in const <int>[-10000, 0, 10000]) {
        final res = AudioExtractionRequest(
          source: webDavSource,
          startMs: 0,
          endMs: 1000,
          delayMs: validDelay,
        ).validate();
        expect(res.isOk, isTrue, reason: 'delayMs=$validDelay should be valid');
      }
      for (final invalidDelay in const <int>[-10001, 10001]) {
        final res = AudioExtractionRequest(
          source: webDavSource,
          startMs: 0,
          endMs: 1000,
          delayMs: invalidDelay,
        ).validate();
        expect(res.isErr, isTrue, reason: 'delayMs=$invalidDelay should fail');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }

      for (final validGain in const <int>[-20, 0, 20]) {
        final res = AudioExtractionRequest(
          source: webDavSource,
          startMs: 0,
          endMs: 1000,
          gainDb: validGain,
        ).validate();
        expect(res.isOk, isTrue, reason: 'gainDb=$validGain should be valid');
      }
      for (final invalidGain in const <int>[-21, 21]) {
        final res = AudioExtractionRequest(
          source: webDavSource,
          startMs: 0,
          endMs: 1000,
          gainDb: invalidGain,
        ).validate();
        expect(res.isErr, isTrue, reason: 'gainDb=$invalidGain should fail');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }
    });

    test('PcmExtractionRequest.validate enforces exact delayMs and gainDb bounds', () {
      for (final validDelay in const <int>[-10000, 0, 10000]) {
        final res = PcmExtractionRequest(
          source: webDavSource,
          outputPath: 'memory://out.pcm',
          delayMs: validDelay,
        ).validate();
        expect(res.isOk, isTrue, reason: 'delayMs=$validDelay should be valid');
      }
      for (final invalidDelay in const <int>[-10001, 10001]) {
        final res = PcmExtractionRequest(
          source: webDavSource,
          outputPath: 'memory://out.pcm',
          delayMs: invalidDelay,
        ).validate();
        expect(res.isErr, isTrue, reason: 'delayMs=$invalidDelay should fail');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }

      for (final validGain in const <int>[-20, 0, 20]) {
        final res = PcmExtractionRequest(
          source: webDavSource,
          outputPath: 'memory://out.pcm',
          gainDb: validGain,
        ).validate();
        expect(res.isOk, isTrue, reason: 'gainDb=$validGain should be valid');
      }
      for (final invalidGain in const <int>[-21, 21]) {
        final res = PcmExtractionRequest(
          source: webDavSource,
          outputPath: 'memory://out.pcm',
          gainDb: invalidGain,
        ).validate();
        expect(res.isErr, isTrue, reason: 'gainDb=$invalidGain should fail');
        expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
      }
    });

    test('deviceMediaControlPortProvider throws when unoverridden and fake clamps bounds', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(
        () => container.read(deviceMediaControlPortProvider),
        throwsA(isA<UnboundPortError>()),
      );

      final fake = InMemoryDeviceMediaControlFake(
        initialVolume: 0.5,
        initialBrightness: 0.6,
      );
      expect((await fake.setVolume(1.5)).valueOrNull, 1.0);
      expect((await fake.setVolume(-0.2)).valueOrNull, 0.0);
      expect((await fake.setBrightness(0.01)).valueOrNull, 0.1);
      expect((await fake.setBrightness(1.4)).valueOrNull, 1.0);

      final unsupported = InMemoryDeviceMediaControlFake(
        supportsVolumeControl: false,
        supportsBrightnessControl: false,
      );
      expect((await unsupported.getVolume()).errorOrNull?.code,
          EchoErrorCode.resourceUnavailable);
      expect((await unsupported.setBrightness(0.5)).errorOrNull?.code,
          EchoErrorCode.resourceUnavailable);
    });
  });
}
