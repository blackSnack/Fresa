import 'dart:async';
import 'dart:ffi';
import 'dart:typed_data';

/// Parsed uncompressed 16-bit PCM RIFF/WAVE payload.
final class Pcm16WavData {
  const Pcm16WavData({
    required this.channels,
    required this.sampleRate,
    required this.bitsPerSample,
    required this.pcmBytes,
  });

  final int channels;
  final int sampleRate;
  final int bitsPerSample;
  final Uint8List pcmBytes;

  /// Parses a RIFF/WAVE byte buffer into uncompressed 16-bit PCM metadata + samples.
  /// Walks chunks sequentially so extra `JUNK`/`LIST`/`fact` chunks are tolerated.
  static Pcm16WavData? tryParse(Uint8List bytes) {
    if (bytes.length < 44) return null;
    if (!_matchesAscii(bytes, 0, 'RIFF') || !_matchesAscii(bytes, 8, 'WAVE')) {
      return null;
    }

    final bd = ByteData.sublistView(bytes);
    int? audioFormat;
    int? channels;
    int? sampleRate;
    int? bitsPerSample;
    Uint8List? pcmBytes;

    var offset = 12;
    while (offset + 8 <= bytes.length) {
      final chunkSize = bd.getUint32(offset + 4, Endian.little);
      final dataStart = offset + 8;
      if (dataStart + chunkSize > bytes.length) break;

      if (_matchesAscii(bytes, offset, 'fmt ') && chunkSize >= 16) {
        audioFormat = bd.getUint16(dataStart, Endian.little);
        channels = bd.getUint16(dataStart + 2, Endian.little);
        sampleRate = bd.getUint32(dataStart + 4, Endian.little);
        bitsPerSample = bd.getUint16(dataStart + 14, Endian.little);
      } else if (_matchesAscii(bytes, offset, 'data')) {
        pcmBytes = Uint8List.sublistView(bytes, dataStart, dataStart + chunkSize);
      }

      // RIFF chunks are padded to even byte boundaries.
      offset = dataStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }

    if (audioFormat != 1 ||
        channels == null ||
        channels <= 0 ||
        sampleRate == null ||
        sampleRate <= 0 ||
        bitsPerSample != 16 ||
        pcmBytes == null ||
        pcmBytes.length < 2) {
      return null;
    }

    final evenLength = pcmBytes.length & ~1;
    return Pcm16WavData(
      channels: channels,
      sampleRate: sampleRate,
      bitsPerSample: 16,
      pcmBytes: evenLength == pcmBytes.length
          ? pcmBytes
          : Uint8List.sublistView(pcmBytes, 0, evenLength),
    );
  }

  static bool _matchesAscii(Uint8List bytes, int offset, String text) {
    if (offset + text.length > bytes.length) return false;
    for (var i = 0; i < text.length; i++) {
      if (bytes[offset + i] != text.codeUnitAt(i)) return false;
    }
    return true;
  }
}

/// Scales little-endian signed 16-bit PCM samples by [volumePercent] (`0..100`).
Uint8List scalePcm16Bytes(Uint8List rawPcm, int volumePercent) {
  final evenLength = rawPcm.length & ~1;
  final out = Uint8List(evenLength);
  final clamped = volumePercent.clamp(0, 100);
  if (evenLength == 0 || clamped == 0) return out;
  if (clamped == 100) {
    out.setRange(0, evenLength, rawPcm);
    return out;
  }

  final factor = clamped / 100.0;
  final src = ByteData.sublistView(rawPcm, 0, evenLength);
  final dst = ByteData.sublistView(out);
  for (var i = 0; i < evenLength; i += 2) {
    final sample = src.getInt16(i, Endian.little);
    final scaled = (sample * factor).round().clamp(-32768, 32767);
    dst.setInt16(i, scaled, Endian.little);
  }
  return out;
}

/// Abstraction over a low-latency in-memory PCM16 SFX playback engine.
abstract interface class DictationSfxBackend {
  bool playPcm16(Pcm16WavData wav, Uint8List scaledPcm);
  void stop();
  void dispose();
}

/// Error hook invoked when the low-latency SFX backend fails.
typedef DictationSfxErrorCallback = void Function(
  Object error,
  StackTrace stackTrace,
);

/// Low-latency dictation SFX player designed for 20–210 ms keystroke/error WAVs.
///
/// On Windows, uses a persistent multi-voice `winmm.dll` `waveOut` pool so
/// ultra-short key clicks play instantaneously from memory with zero disk I/O
/// and zero `libmpv` WASAPI startup drops. Falls back gracefully to
/// [fallbackPlayBytes] on non-Windows platforms, unsupported formats, or device errors.
final class DictationSfxPlayer {
  DictationSfxPlayer({
    DictationSfxBackend? backend,
    bool isWindows = false,
    this.fallbackPlayBytes,
    this.onStopFallback,
    this.onError,
  }) : _backend = backend ?? _createPlatformBackend(isWindows, onError);

  final DictationSfxBackend? _backend;
  final Future<void> Function(Uint8List bytes, int volume)? fallbackPlayBytes;
  final Future<void> Function()? onStopFallback;
  final DictationSfxErrorCallback? onError;
  final Map<String, Pcm16WavData?> _parsedCache = <String, Pcm16WavData?>{};
  bool _disposed = false;

  static DictationSfxBackend? _createPlatformBackend(
    bool isWindows,
    DictationSfxErrorCallback? onError,
  ) {
    if (!isWindows) return null;
    try {
      return _WinMmWaveOutPoolBackend(onError: onError);
    } catch (err, st) {
      onError?.call(err, st);
      return null;
    }
  }

  /// Plays [wavBytes] at [volumePercent] (`0..100`). When [cacheKey] is given,
  /// the parsed RIFF/WAVE header is reused across rapid keystrokes.
  Future<void> playWavBytes(
    Uint8List wavBytes,
    int volumePercent, {
    String? cacheKey,
  }) {
    if (_disposed || wavBytes.isEmpty || volumePercent <= 0) {
      return Future<void>.value();
    }

    final backend = _backend;
    if (backend != null) {
      final parsed = cacheKey != null
          ? _parsedCache.putIfAbsent(
              cacheKey,
              () => Pcm16WavData.tryParse(wavBytes),
            )
          : Pcm16WavData.tryParse(wavBytes);
      if (parsed != null) {
        try {
          final scaled = scalePcm16Bytes(parsed.pcmBytes, volumePercent);
          if (backend.playPcm16(parsed, scaled)) {
            return Future<void>.value();
          }
        } catch (err, st) {
          onError?.call(err, st);
        }
      }
    }

    final fallback = fallbackPlayBytes;
    if (fallback != null) {
      return fallback(wavBytes, volumePercent);
    }
    return Future<void>.value();
  }

  /// Stops any currently playing keystroke/error SFX while keeping the
  /// default system output device boundary intact.
  Future<void> stop() async {
    if (_disposed) return;
    _backend?.stop();
    final stopFallback = onStopFallback;
    if (stopFallback != null) {
      await stopFallback();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _parsedCache.clear();
    _backend?.dispose();
  }
}

final class _WaveFormatEx extends Struct {
  @Uint16()
  external int wFormatTag;
  @Uint16()
  external int nChannels;
  @Uint32()
  external int nSamplesPerSec;
  @Uint32()
  external int nAvgBytesPerSec;
  @Uint16()
  external int nBlockAlign;
  @Uint16()
  external int wBitsPerSample;
  @Uint16()
  external int cbSize;
}

final class _WaveHdr extends Struct {
  external Pointer<Uint8> lpData;
  @Uint32()
  external int dwBufferLength;
  @Uint32()
  external int dwBytesRecorded;
  @IntPtr()
  external int dwUser;
  @Uint32()
  external int dwFlags;
  @Uint32()
  external int dwLoops;
  external Pointer<Void> lpNext;
  @IntPtr()
  external int reserved;
}

final class _WaveOutVoice {
  _WaveOutVoice({
    required this.hWaveOut,
    required this.formatKey,
    required this.header,
  });

  final int hWaveOut;
  final String formatKey;
  final Pointer<_WaveHdr> header;
  Pointer<Uint8> pcmBuffer = nullptr;
  int pcmCapacity = 0;
  bool inFlight = false;
  int lastStartedMicros = 0;
}

typedef _WaveOutOpenNative = Uint32 Function(
  Pointer<IntPtr> phwo,
  Uint32 uDeviceId,
  Pointer<_WaveFormatEx> pwfx,
  IntPtr dwCallback,
  IntPtr dwInstance,
  Uint32 fdwOpen,
);
typedef _WaveOutOpenDart = int Function(
  Pointer<IntPtr> phwo,
  int uDeviceId,
  Pointer<_WaveFormatEx> pwfx,
  int dwCallback,
  int dwInstance,
  int fdwOpen,
);

typedef _WaveOutHeaderOpNative = Uint32 Function(
  IntPtr hwo,
  Pointer<_WaveHdr> pwh,
  Uint32 cbwh,
);
typedef _WaveOutHeaderOpDart = int Function(
  int hwo,
  Pointer<_WaveHdr> pwh,
  int cbwh,
);

typedef _WaveOutControlNative = Uint32 Function(IntPtr hwo);
typedef _WaveOutControlDart = int Function(int hwo);

typedef _GetProcessHeapNative = IntPtr Function();
typedef _GetProcessHeapDart = int Function();

typedef _HeapAllocNative = Pointer<Void> Function(
  IntPtr hHeap,
  Uint32 dwFlags,
  Size dwBytes,
);
typedef _HeapAllocDart = Pointer<Void> Function(
  int hHeap,
  int dwFlags,
  int dwBytes,
);

typedef _HeapFreeNative = Int32 Function(
  IntPtr hHeap,
  Uint32 dwFlags,
  Pointer<Void> lpMem,
);
typedef _HeapFreeDart = int Function(
  int hHeap,
  int dwFlags,
  Pointer<Void> lpMem,
);

/// Persistent 4-voice `winmm.dll` `waveOut` pool (zero callbacks, zero disk I/O).
/// Keeping handles open avoids WASAPI cold-start clipping of 22–48 ms clicks.
final class _WinMmWaveOutPoolBackend implements DictationSfxBackend {
  _WinMmWaveOutPoolBackend({this.onError}) {
    final winmm = DynamicLibrary.open('winmm.dll');
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    _waveOutOpen =
        winmm.lookupFunction<_WaveOutOpenNative, _WaveOutOpenDart>('waveOutOpen');
    _waveOutPrepareHeader =
        winmm.lookupFunction<_WaveOutHeaderOpNative, _WaveOutHeaderOpDart>(
      'waveOutPrepareHeader',
    );
    _waveOutWrite =
        winmm.lookupFunction<_WaveOutHeaderOpNative, _WaveOutHeaderOpDart>(
      'waveOutWrite',
    );
    _waveOutUnprepareHeader =
        winmm.lookupFunction<_WaveOutHeaderOpNative, _WaveOutHeaderOpDart>(
      'waveOutUnprepareHeader',
    );
    _waveOutReset =
        winmm.lookupFunction<_WaveOutControlNative, _WaveOutControlDart>(
      'waveOutReset',
    );
    _waveOutClose =
        winmm.lookupFunction<_WaveOutControlNative, _WaveOutControlDart>(
      'waveOutClose',
    );
    _getProcessHeap =
        kernel32.lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>(
      'GetProcessHeap',
    );
    _heapAlloc =
        kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>('HeapAlloc');
    _heapFree =
        kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>('HeapFree');
    _processHeap = _getProcessHeap();
  }

  final DictationSfxErrorCallback? onError;
  static const int _waveMapper = 0xFFFFFFFF;
  static const int _waveFormatPcm = 1;
  static const int _callbackNull = 0;
  static const int _whdrDone = 0x00000001;
  static const int _heapZeroMemory = 0x00000008;
  static const int _maxVoicesPerFormat = 4;

  late final _WaveOutOpenDart _waveOutOpen;
  late final _WaveOutHeaderOpDart _waveOutPrepareHeader;
  late final _WaveOutHeaderOpDart _waveOutWrite;
  late final _WaveOutHeaderOpDart _waveOutUnprepareHeader;
  late final _WaveOutControlDart _waveOutReset;
  late final _WaveOutControlDart _waveOutClose;
  late final _GetProcessHeapDart _getProcessHeap;
  late final _HeapAllocDart _heapAlloc;
  late final _HeapFreeDart _heapFree;
  late final int _processHeap;

  final Map<String, List<_WaveOutVoice>> _pools =
      <String, List<_WaveOutVoice>>{};
  bool _disposed = false;

  Pointer<T> _alloc<T extends NativeType>(int byteCount) {
    final ptr = _heapAlloc(_processHeap, _heapZeroMemory, byteCount);
    return ptr.cast<T>();
  }

  void _free(Pointer<NativeType> ptr) {
    if (ptr == nullptr) return;
    _heapFree(_processHeap, 0, ptr.cast<Void>());
  }

  void _reclaimIfDone(_WaveOutVoice voice) {
    if (!voice.inFlight) return;
    if ((voice.header.ref.dwFlags & _whdrDone) != 0) {
      _waveOutUnprepareHeader(voice.hWaveOut, voice.header, sizeOf<_WaveHdr>());
      voice.inFlight = false;
    }
  }

  _WaveOutVoice? _openVoice(Pcm16WavData wav, String formatKey) {
    final fmt = _alloc<_WaveFormatEx>(sizeOf<_WaveFormatEx>());
    final phwo = _alloc<IntPtr>(sizeOf<IntPtr>());
    try {
      final blockAlign = wav.channels * (wav.bitsPerSample ~/ 8);
      fmt.ref.wFormatTag = _waveFormatPcm;
      fmt.ref.nChannels = wav.channels;
      fmt.ref.nSamplesPerSec = wav.sampleRate;
      fmt.ref.nAvgBytesPerSec = wav.sampleRate * blockAlign;
      fmt.ref.nBlockAlign = blockAlign;
      fmt.ref.wBitsPerSample = wav.bitsPerSample;
      fmt.ref.cbSize = 0;

      final rc = _waveOutOpen(
        phwo,
        _waveMapper,
        fmt,
        0,
        0,
        _callbackNull,
      );
      if (rc != 0 || phwo.value == 0) {
        if (rc != 0) {
          onError?.call(StateError('waveOutOpen failed (rc=$rc)'), StackTrace.current);
        }
        return null;
      }

      final header = _alloc<_WaveHdr>(sizeOf<_WaveHdr>());
      if (header == nullptr) {
        _waveOutClose(phwo.value);
        return null;
      }
      return _WaveOutVoice(
        hWaveOut: phwo.value,
        formatKey: formatKey,
        header: header,
      );
    } finally {
      _free(fmt);
      _free(phwo);
    }
  }

  void _closeVoice(_WaveOutVoice voice) {
    _waveOutReset(voice.hWaveOut);
    if (voice.inFlight) {
      _waveOutUnprepareHeader(voice.hWaveOut, voice.header, sizeOf<_WaveHdr>());
      voice.inFlight = false;
    }
    _waveOutClose(voice.hWaveOut);
    _free(voice.pcmBuffer);
    voice.pcmBuffer = nullptr;
    voice.pcmCapacity = 0;
    _free(voice.header);
  }

  _WaveOutVoice? _acquireVoice(Pcm16WavData wav) {
    final formatKey = '${wav.channels}:${wav.sampleRate}:${wav.bitsPerSample}';
    final pool = _pools.putIfAbsent(formatKey, () => <_WaveOutVoice>[]);

    for (final voice in pool) {
      _reclaimIfDone(voice);
      if (!voice.inFlight) return voice;
    }

    if (pool.length < _maxVoicesPerFormat) {
      final created = _openVoice(wav, formatKey);
      if (created != null) {
        pool.add(created);
        return created;
      }
    }

    if (pool.isEmpty) return null;

    // Steal the oldest in-flight voice when typing faster than 4 overlapping clips.
    var oldest = pool.first;
    for (final voice in pool.skip(1)) {
      if (voice.lastStartedMicros < oldest.lastStartedMicros) {
        oldest = voice;
      }
    }
    _waveOutReset(oldest.hWaveOut);
    if (oldest.inFlight) {
      _waveOutUnprepareHeader(
        oldest.hWaveOut,
        oldest.header,
        sizeOf<_WaveHdr>(),
      );
      oldest.inFlight = false;
    }
    return oldest;
  }

  bool _writeToVoice(_WaveOutVoice voice, Uint8List scaledPcm) {
    if (voice.pcmCapacity < scaledPcm.length) {
      _free(voice.pcmBuffer);
      final nextBuf = _alloc<Uint8>(scaledPcm.length);
      if (nextBuf == nullptr) {
        voice.pcmBuffer = nullptr;
        voice.pcmCapacity = 0;
        return false;
      }
      voice.pcmBuffer = nextBuf;
      voice.pcmCapacity = scaledPcm.length;
    }

    voice.pcmBuffer.asTypedList(scaledPcm.length).setAll(0, scaledPcm);
    final hdr = voice.header;
    hdr.ref.lpData = voice.pcmBuffer;
    hdr.ref.dwBufferLength = scaledPcm.length;
    hdr.ref.dwBytesRecorded = 0;
    hdr.ref.dwUser = 0;
    hdr.ref.dwFlags = 0;
    hdr.ref.dwLoops = 0;
    hdr.ref.lpNext = nullptr;
    hdr.ref.reserved = 0;

    final prepRc = _waveOutPrepareHeader(
      voice.hWaveOut,
      hdr,
      sizeOf<_WaveHdr>(),
    );
    if (prepRc != 0) {
      onError?.call(
        StateError('waveOutPrepareHeader failed (rc=$prepRc)'),
        StackTrace.current,
      );
      return false;
    }

    final writeRc = _waveOutWrite(
      voice.hWaveOut,
      hdr,
      sizeOf<_WaveHdr>(),
    );
    if (writeRc != 0) {
      onError?.call(
        StateError('waveOutWrite failed (rc=$writeRc)'),
        StackTrace.current,
      );
      _waveOutUnprepareHeader(voice.hWaveOut, hdr, sizeOf<_WaveHdr>());
      return false;
    }
    voice.inFlight = true;
    voice.lastStartedMicros = DateTime.now().microsecondsSinceEpoch;
    return true;
  }

  @override
  bool playPcm16(Pcm16WavData wav, Uint8List scaledPcm) {
    if (_disposed || scaledPcm.isEmpty) return false;
    final voice = _acquireVoice(wav);
    if (voice == null) return false;
    if (_writeToVoice(voice, scaledPcm)) return true;

    // Output endpoint may have changed (e.g. headphones unplugged); reopen once.
    final pool = _pools[voice.formatKey];
    pool?.remove(voice);
    _closeVoice(voice);
    final reopened = _openVoice(wav, voice.formatKey);
    if (reopened == null) return false;
    pool?.add(reopened);
    return _writeToVoice(reopened, scaledPcm);
  }

  @override
  void stop() {
    if (_disposed) return;
    for (final pool in _pools.values) {
      for (final voice in pool) {
        _waveOutReset(voice.hWaveOut);
        if (voice.inFlight) {
          _waveOutUnprepareHeader(
            voice.hWaveOut,
            voice.header,
            sizeOf<_WaveHdr>(),
          );
          voice.inFlight = false;
        }
      }
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final pool in _pools.values) {
      for (final voice in pool) {
        _closeVoice(voice);
      }
      pool.clear();
    }
    _pools.clear();
  }
}
