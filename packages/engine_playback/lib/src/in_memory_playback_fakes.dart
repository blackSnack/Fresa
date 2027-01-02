import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';

import 'playback_models.dart';
import 'playback_ports.dart';

/// Pure-Dart in-memory [VideoRenderSurface] used in contract tests and
/// headless environments.
final class FakeVideoRenderSurface implements VideoRenderSurface {
  FakeVideoRenderSurface({
    this.surfaceId = 'fake-surface-0',
    this.supportsFullscreen = true,
  });

  @override
  final String surfaceId;

  @override
  final bool supportsFullscreen;

  bool _isFullscreen = false;
  int toggleCalls = 0;
  int exitCalls = 0;

  @override
  bool get isFullscreen => _isFullscreen;

  @override
  Future<Result<void, EchoError>> toggleFullscreen() async {
    if (!supportsFullscreen) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Fullscreen is not supported on this surface',
        ),
      );
    }
    toggleCalls++;
    _isFullscreen = !_isFullscreen;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> exitFullscreen() async {
    exitCalls++;
    _isFullscreen = false;
    return const Ok<void, EchoError>(null);
  }
}

/// Deterministic second implementation of [PlaybackTransportPort] verifying
/// contract substitutability without `media_kit` or native codecs.
final class InMemoryPlaybackTransportPort implements PlaybackTransportPort {
  InMemoryPlaybackTransportPort({
    Duration duration = const Duration(seconds: 30),
    List<PlaybackAudioTrack> availableTracks = const <PlaybackAudioTrack>[
      PlaybackAudioTrack(id: '1', title: 'English', languageCode: 'en'),
    ],
    List<AudioOutputDeviceInfo> availableOutputDevices =
        const <AudioOutputDeviceInfo>[
      AudioOutputDeviceInfo(id: 'default', description: 'System Default'),
    ],
    FakeVideoRenderSurface? renderSurface,
    this.abLoopTolerance = const Duration(milliseconds: 25),
  })  : _renderSurface = renderSurface ?? FakeVideoRenderSurface(),
        _availableOutputDevices =
            List<AudioOutputDeviceInfo>.unmodifiable(availableOutputDevices),
        _state = PlaybackTransportState(
          duration: duration,
          audioTracks: List<PlaybackAudioTrack>.unmodifiable(availableTracks),
          activeAudioTrackId:
              availableTracks.isNotEmpty ? availableTracks.first.id : null,
        );

  final FakeVideoRenderSurface _renderSurface;
  final List<AudioOutputDeviceInfo> _availableOutputDevices;
  final Duration abLoopTolerance;

  final StreamController<PlaybackTransportState> _stateController =
      StreamController<PlaybackTransportState>.broadcast();
  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();

  PlaybackTransportState _state;
  MediaSourceHandle? _lastOpenedSource;
  AudioTrackConfig? _lastAppliedTrackConfig;
  bool _lastPreventClipping = true;
  bool _disposed = false;

  MediaSourceHandle? get lastOpenedSource => _lastOpenedSource;
  AudioTrackConfig? get lastAppliedTrackConfig => _lastAppliedTrackConfig;
  bool get lastPreventClipping => _lastPreventClipping;
  bool get isDisposed => _disposed;

  @override
  VideoRenderSurface get renderSurface => _renderSurface;

  @override
  PlaybackTransportState get currentState => _state;

  @override
  Stream<PlaybackTransportState> get stateStream => _stateController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Future<Result<void, EchoError>> open(
    MediaSourceHandle source, {
    Duration initialPosition = Duration.zero,
  }) async {
    if (_disposed) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Playback transport has been disposed',
        ),
      );
    }
    _lastOpenedSource = source;
    final safeStart =
        initialPosition < Duration.zero ? Duration.zero : initialPosition;
    _emitState(
      _state.copyWith(
        source: source,
        position: safeStart,
        isPlaying: false,
        clearAbLoop: true,
        clearErrorMessage: true,
      ),
      emitPosition: true,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> play() async {
    _emitState(_state.copyWith(isPlaying: true));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> pause() async {
    _emitState(_state.copyWith(isPlaying: false), emitPosition: true);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> seek(Duration position) async {
    final clamped = position < Duration.zero
        ? Duration.zero
        : (position > _state.duration ? _state.duration : position);
    _emitState(_state.copyWith(position: clamped), emitPosition: true);
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setRate(double rate) async {
    if (rate < PlaybackTransportPort.minRate ||
        rate > PlaybackTransportPort.maxRate) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Playback rate must be between 0.5 and 2.0',
        ),
      );
    }
    _emitState(_state.copyWith(rate: rate));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> selectAudioTrack(
    String trackId, {
    AudioTrackConfig? config,
  }) async {
    final exists = _state.audioTracks.any((t) => t.id == trackId);
    if (!exists) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Unknown audio track: $trackId',
        ),
      );
    }
    if (config != null && config.trackId != trackId) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Track config id "${config.trackId}" does not match "$trackId"',
        ),
      );
    }
    _lastAppliedTrackConfig = config ?? _lastAppliedTrackConfig;
    _emitState(
      _state.copyWith(
        activeAudioTrackId: trackId,
        activeTrackConfig: config,
      ),
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> applyAudioTrackConfig(
    AudioTrackConfig config, {
    bool preventClipping = true,
  }) async {
    final exists = _state.audioTracks.any((t) => t.id == config.trackId);
    if (!exists) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Unknown audio track: ${config.trackId}',
        ),
      );
    }
    _lastAppliedTrackConfig = config;
    _lastPreventClipping = preventClipping;
    _emitState(
      _state.copyWith(
        activeAudioTrackId: config.trackId,
        activeTrackConfig: config,
      ),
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
      _emitState(_state.copyWith(clearPreferredOutputDeviceId: true));
      return const Ok<void, EchoError>(null);
    }
    AudioOutputDeviceInfo? match;
    if (deviceId != null && deviceId.isNotEmpty) {
      for (final device in _availableOutputDevices) {
        if (device.id == deviceId || device.id.contains(deviceId)) {
          match = device;
          break;
        }
      }
    }
    if (match == null && deviceName != null && deviceName.isNotEmpty) {
      final lowerTarget = deviceName.toLowerCase();
      for (final device in _availableOutputDevices) {
        final lowerDesc = device.description.toLowerCase();
        if (lowerDesc == lowerTarget ||
            lowerDesc.contains(lowerTarget) ||
            lowerTarget.contains(lowerDesc)) {
          match = device;
          break;
        }
      }
    }
    if (match == null) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Audio output device not found: ${deviceId ?? deviceName}',
        ),
      );
    }
    _emitState(_state.copyWith(preferredOutputDeviceId: match.id));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> setAbLoop(Duration start, Duration end) async {
    if (start < Duration.zero || end <= start) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'A-B loop end must be greater than start',
        ),
      );
    }
    _emitState(_state.copyWith(abLoop: PlaybackAbLoop(start: start, end: end)));
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> clearAbLoop() async {
    _emitState(_state.copyWith(clearAbLoop: true));
    return const Ok<void, EchoError>(null);
  }

  /// Advances simulated playback position and applies A-B loop rewind.
  void advance(Duration delta) {
    var next = _state.position + delta;
    if (next > _state.duration) {
      next = _state.duration;
    }
    final loop = _state.abLoop;
    if (loop != null && next >= loop.end - abLoopTolerance) {
      next = loop.start;
    }
    _emitState(_state.copyWith(position: next), emitPosition: true);
  }

  @override
  Future<Result<CapturedVideoFrame, EchoError>> captureCurrentFrame({
    int maxWidth = 720,
  }) async {
    final safeWidth = maxWidth <= 0 ? 720 : maxWidth;
    final height = (safeWidth * 9 / 16).round();
    return Ok<CapturedVideoFrame, EchoError>(
      CapturedVideoFrame(
        width: safeWidth,
        height: height,
        jpegBytes: Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xD9]),
      ),
    );
  }

  void _emitState(PlaybackTransportState next, {bool emitPosition = false}) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(_state);
    }
    if (emitPosition && !_positionController.isClosed) {
      _positionController.add(_state.position);
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await _stateController.close();
    await _positionController.close();
  }
}

/// Deterministic in-memory [FrameThumbnailPort] that preserves and keys on
/// full [MediaSourceHandle] header context.
final class InMemoryFrameThumbnailPort implements FrameThumbnailPort {
  InMemoryFrameThumbnailPort({
    this.probeDurationMs = 30000,
    this.probeTracks = const <PlaybackAudioTrack>[
      PlaybackAudioTrack(id: '1', title: 'English', languageCode: 'en'),
    ],
  });

  final int probeDurationMs;
  final List<PlaybackAudioTrack> probeTracks;
  final List<FrameThumbnailRequest> thumbnailRequests =
      <FrameThumbnailRequest>[];
  final List<MediaSourceHandle> probeRequests = <MediaSourceHandle>[];
  final Map<String, Uint8List> _cache = <String, Uint8List>{};
  bool disposed = false;

  static String _cacheKey(FrameThumbnailRequest request) {
    final canonicalHeaders = request.source.httpHeaders.entries
        .map((e) => '${e.key.toLowerCase()}:${e.value}')
        .toList()
      ..sort();
    return '${request.source.uri}|${canonicalHeaders.join(';')}'
        '|${request.position.inMilliseconds}|${request.maxWidth}';
  }

  static Uint8List _syntheticJpeg(String key) {
    final seed = utf8.encode(key);
    var checksum = 0;
    for (final b in seed) {
      checksum = (checksum * 31 + b) & 0xFF;
    }
    return Uint8List.fromList(<int>[
      0xFF,
      0xD8,
      0xFF,
      0xE0,
      checksum,
      seed.length & 0xFF,
      0xFF,
      0xD9,
    ]);
  }

  @override
  Future<Result<Uint8List, EchoError>> captureThumbnail(
    FrameThumbnailRequest request, {
    CancelToken? cancelToken,
  }) async {
    if (disposed) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Frame thumbnail port has been disposed',
        ),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '缩略图抽帧已取消'),
      );
    }
    if (request.maxWidth <= 0) {
      return const Err<Uint8List, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'maxWidth must be positive',
        ),
      );
    }
    thumbnailRequests.add(request);
    final key = _cacheKey(request);
    final bytes = _cache.putIfAbsent(key, () => _syntheticJpeg(key));
    return Ok<Uint8List, EchoError>(Uint8List.fromList(bytes));
  }

  @override
  Future<Result<MediaProbeResult, EchoError>> probeMedia(
    MediaSourceHandle source, {
    required String mediaType,
    int maxThumbnailWidth = 720,
    bool captureFrame = true,
    CancelToken? cancelToken,
  }) async {
    if (disposed) {
      return const Err<MediaProbeResult, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: 'Frame thumbnail port has been disposed',
        ),
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      return const Err<MediaProbeResult, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '媒体探测已取消'),
      );
    }
    probeRequests.add(source);
    final frame = (mediaType == 'video' && captureFrame)
        ? _syntheticJpeg('${source.uri}|probe|$maxThumbnailWidth')
        : null;
    return Ok<MediaProbeResult, EchoError>(
      MediaProbeResult(
        durationMs: probeDurationMs,
        firstFrameJpeg: frame,
        audioTracks: List<PlaybackAudioTrack>.unmodifiable(probeTracks),
      ),
    );
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    _cache.clear();
  }
}

/// Deterministic in-memory [AudioExtractionPort] recording every forwarded
/// header/track/delay/gain/anti-clipping parameter for contract testing.
final class InMemoryAudioExtractionPort implements AudioExtractionPort {
  final List<AudioExtractionRequest> clipRequests = <AudioExtractionRequest>[];
  final List<PcmExtractionRequest> pcmRequests = <PcmExtractionRequest>[];
  final Map<String, Uint8List> writtenPcmFiles = <String, Uint8List>{};

  @override
  Future<Result<ExtractedAudioClip, EchoError>> extractClip(
    AudioExtractionRequest request, {
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
      );
    }
    final valid = request.validate();
    if (valid.isErr) {
      return Err<ExtractedAudioClip, EchoError>(valid.errorOrNull!);
    }
    clipRequests.add(request);

    onProgress?.call(
      const TaskProgress(completed: 1, total: 3, message: '提取音轨参数'),
    );
    if (cancelToken?.isCancelled ?? false) {
      return const Err<ExtractedAudioClip, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: '音频剥离已取消'),
      );
    }

    final spanMs = (request.endMs - request.startMs).clamp(500, 600000);
    final bytesPerSec = request.targetBitrateBps / 8.0;
    final targetBytes =
        ((spanMs / 1000.0) * bytesPerSec).round().clamp(4096, 240000);
    final payload = Uint8List(targetBytes);
    const ftypHeader = <int>[
      0x00, 0x00, 0x00, 0x18, // size 24
      0x66, 0x74, 0x79, 0x70, // 'ftyp'
      0x4D, 0x34, 0x41, 0x20, // 'M4A '
      0x00, 0x00, 0x00, 0x00, // minor version
      0x4D, 0x34, 0x41, 0x20, // compatible brand 'M4A '
      0x6D, 0x70, 0x34, 0x32, // compatible brand 'mp42'
    ];
    payload.setRange(0, ftypHeader.length, ftypHeader);

    final seedBytes = utf8.encode(
      '${request.source.uri}|${request.audioTrackId ?? ''}|'
      '${request.delayMs}|${request.gainDb}|${request.preventClipping}|'
      '${request.startMs}|${request.endMs}',
    );
    var acc = 17;
    for (final b in seedBytes) {
      acc = (acc * 31 + b) & 0xFF;
    }
    for (var i = ftypHeader.length; i < targetBytes; i++) {
      acc = (acc * 73 + i) & 0xFF;
      payload[i] = acc;
    }

    onProgress?.call(
      const TaskProgress(
        completed: 3,
        total: 3,
        message: '完成 M4A 音频编码',
        isDone: true,
      ),
    );

    return Ok<ExtractedAudioClip, EchoError>(
      ExtractedAudioClip(
        m4aBytes: payload,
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
        EchoError(code: EchoErrorCode.cancelled, message: 'PCM 解码已取消'),
      );
    }
    final valid = request.validate();
    if (valid.isErr) {
      return Err<ExtractedPcmAudio, EchoError>(valid.errorOrNull!);
    }
    pcmRequests.add(request);
    onProgress?.call(
      const TaskProgress(completed: 1, total: 2, message: '正在解码 PCM'),
    );
    final durationMs =
        request.maxDurationMs > 0 ? request.maxDurationMs : 1000;
    final sampleCount = (request.sampleRateHz * durationMs / 1000.0).round();
    final bytes = Uint8List(sampleCount * 2);
    writtenPcmFiles[request.outputPath] = bytes;
    onProgress?.call(
      const TaskProgress(
        completed: 2,
        total: 2,
        message: '完成 PCM 解码',
        isDone: true,
      ),
    );
    return Ok<ExtractedPcmAudio, EchoError>(
      ExtractedPcmAudio(
        outputPath: request.outputPath,
        sampleRateHz: request.sampleRateHz,
        byteLength: bytes.length,
        peakLimited: request.preventClipping && request.gainDb > 0,
      ),
    );
  }
}

/// Deterministic in-memory fake for [DeviceMediaControlPort] used in tests.
final class InMemoryDeviceMediaControlFake implements DeviceMediaControlPort {
  InMemoryDeviceMediaControlFake({
    this.supportsVolumeControl = true,
    this.supportsBrightnessControl = true,
    double initialVolume = 0.68,
    double initialBrightness = 0.80,
  })  : _volume = initialVolume.clamp(
          DeviceMediaControlPort.minVolume,
          DeviceMediaControlPort.maxVolume,
        ),
        _brightness = initialBrightness.clamp(
          DeviceMediaControlPort.minBrightness,
          DeviceMediaControlPort.maxBrightness,
        );

  @override
  final bool supportsVolumeControl;

  @override
  final bool supportsBrightnessControl;

  double _volume;
  double _brightness;

  final List<double> setVolumeCalls = <double>[];
  final List<double> setBrightnessCalls = <double>[];

  double get currentVolume => _volume;
  double get currentBrightness => _brightness;

  @override
  Future<Result<double, EchoError>> getVolume() async {
    if (!supportsVolumeControl) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前平台暂不支持系统音量调节',
        ),
      );
    }
    return Ok<double, EchoError>(_volume);
  }

  @override
  Future<Result<double, EchoError>> setVolume(double volume) async {
    if (!supportsVolumeControl) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前平台暂不支持系统音量调节',
        ),
      );
    }
    if (!volume.isFinite) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Volume must be a finite number',
        ),
      );
    }
    _volume = volume.clamp(
      DeviceMediaControlPort.minVolume,
      DeviceMediaControlPort.maxVolume,
    );
    setVolumeCalls.add(_volume);
    return Ok<double, EchoError>(_volume);
  }

  @override
  Future<Result<double, EchoError>> getBrightness() async {
    if (!supportsBrightnessControl) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前平台暂不支持屏幕亮度调节',
        ),
      );
    }
    return Ok<double, EchoError>(_brightness);
  }

  @override
  Future<Result<double, EchoError>> setBrightness(double brightness) async {
    if (!supportsBrightnessControl) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前平台暂不支持屏幕亮度调节',
        ),
      );
    }
    if (!brightness.isFinite) {
      return const Err<double, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: 'Brightness must be a finite number',
        ),
      );
    }
    _brightness = brightness.clamp(
      DeviceMediaControlPort.minBrightness,
      DeviceMediaControlPort.maxBrightness,
    );
    setBrightnessCalls.add(_brightness);
    return Ok<double, EchoError>(_brightness);
  }
}
