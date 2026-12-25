import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:adapter_media/adapter_media.dart';
import 'package:flutter_test/flutter_test.dart';

final class _MpvEvent extends Struct {
  @Int32()
  external int eventId;

  @Int32()
  external int error;

  @Uint64()
  external int replyUserdata;

  external Pointer<Void> data;
}

final class _MpvLogMessage extends Struct {
  external Pointer<Uint8> prefix;
  external Pointer<Uint8> level;
  external Pointer<Uint8> text;

  @Int32()
  external int logLevel;
}

typedef _MpvCreateNative = Pointer<Void> Function();
typedef _MpvCreateDart = Pointer<Void> Function();
typedef _MpvInitNative = Int32 Function(Pointer<Void>);
typedef _MpvInitDart = int Function(Pointer<Void>);
typedef _MpvSetStrNative = Int32 Function(
  Pointer<Void>,
  Pointer<Uint8>,
  Pointer<Uint8>,
);
typedef _MpvSetStrDart = int Function(
  Pointer<Void>,
  Pointer<Uint8>,
  Pointer<Uint8>,
);
typedef _MpvReqLogNative = Int32 Function(Pointer<Void>, Pointer<Uint8>);
typedef _MpvReqLogDart = int Function(Pointer<Void>, Pointer<Uint8>);
typedef _MpvCommandNative = Int32 Function(
  Pointer<Void>,
  Pointer<Pointer<Uint8>>,
);
typedef _MpvCommandDart = int Function(
  Pointer<Void>,
  Pointer<Pointer<Uint8>>,
);
typedef _MpvWaitEventNative = Pointer<_MpvEvent> Function(
  Pointer<Void>,
  Double,
);
typedef _MpvWaitEventDart = Pointer<_MpvEvent> Function(Pointer<Void>, double);
typedef _MpvDestroyNative = Void Function(Pointer<Void>);
typedef _MpvDestroyDart = void Function(Pointer<Void>);

typedef _MallocNative = Pointer<Void> Function(IntPtr);
typedef _MallocDart = Pointer<Void> Function(int);
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _FreeDart = void Function(Pointer<Void>);

final class _NativeAlloc {
  _NativeAlloc()
      : _malloc = DynamicLibrary.open('msvcrt.dll')
            .lookupFunction<_MallocNative, _MallocDart>('malloc'),
        _free = DynamicLibrary.open('msvcrt.dll')
            .lookupFunction<_FreeNative, _FreeDart>('free');

  final _MallocDart _malloc;
  final _FreeDart _free;
  final List<Pointer<Void>> _ptrs = <Pointer<Void>>[];

  Pointer<Uint8> cString(String value) {
    final bytes = value.codeUnits;
    final ptr = _malloc(bytes.length + 1).cast<Uint8>();
    _ptrs.add(ptr.cast<Void>());
    final list = ptr.asTypedList(bytes.length + 1);
    for (var i = 0; i < bytes.length; i++) {
      list[i] = bytes[i];
    }
    list[bytes.length] = 0;
    return ptr;
  }

  Pointer<Pointer<Uint8>> cStringArray(List<String> values) {
    final ptr = _malloc((values.length + 1) * sizeOf<Pointer<Uint8>>())
        .cast<Pointer<Uint8>>();
    _ptrs.add(ptr.cast<Void>());
    for (var i = 0; i < values.length; i++) {
      ptr[i] = cString(values[i]);
    }
    ptr[values.length] = Pointer<Uint8>.fromAddress(0);
    return ptr;
  }

  void dispose() {
    for (final ptr in _ptrs) {
      _free(ptr);
    }
    _ptrs.clear();
  }
}

String _readCString(Pointer<Uint8> ptr) {
  if (ptr.address == 0) return '';
  final bytes = <int>[];
  var i = 0;
  while (true) {
    final b = ptr[i++];
    if (b == 0) break;
    bytes.add(b);
  }
  return String.fromCharCodes(bytes);
}

String? _locateLibmpv() {
  if (!Platform.isWindows) return null;
  final env = Platform.environment['LIBMPV_PATH'];
  if (env != null && env.isNotEmpty && File(env).existsSync()) {
    return env;
  }
  final candidates = <String>[
    '${Directory.current.path}/../../apps/echo_app/build/windows/x64/libmpv/libmpv-2.dll',
    '${Directory.current.path}/../../apps/echo_app/build/windows/x64/runner/Release/libmpv-2.dll',
    r'D:\orca-workspace\Fresa\apps\echo_app\build\windows\x64\libmpv\libmpv-2.dll',
    r'D:\orca-workspace\Fresa\apps\echo_app\build\windows\x64\runner\Release\libmpv-2.dll',
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

void _writeSineWav(String path, {required double amplitude}) {
  const sampleRate = 48000;
  const numSamples = 12000; // 0.25s
  const dataBytes = numSamples * 2;
  final header = ByteData(44 + dataBytes);
  void writeAscii(int offset, String s) {
    for (var i = 0; i < s.length; i++) {
      header.setUint8(offset + i, s.codeUnitAt(i));
    }
  }

  writeAscii(0, 'RIFF');
  header.setUint32(4, 36 + dataBytes, Endian.little);
  writeAscii(8, 'WAVE');
  writeAscii(12, 'fmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // mono
  header.setUint32(24, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  writeAscii(36, 'data');
  header.setUint32(40, dataBytes, Endian.little);

  for (var i = 0; i < numSamples; i++) {
    final sample = (amplitude * 32767.0 * math.sin(2 * math.pi * 440 * i / sampleRate))
        .round()
        .clamp(-32768, 32767);
    header.setInt16(44 + i * 2, sample, Endian.little);
  }
  File(path).writeAsBytesSync(header.buffer.asUint8List(), flush: true);
}

({double? peak, List<String> errors}) _runLibmpvWithGain({
  required String dllPath,
  required String inputWav,
  required String outputRaw,
  required int gainDb,
  required bool preventClipping,
}) {
  final outFile = File(outputRaw);
  if (outFile.existsSync()) outFile.deleteSync();

  final lib = DynamicLibrary.open(dllPath);
  final create = lib.lookupFunction<_MpvCreateNative, _MpvCreateDart>('mpv_create');
  final initialize =
      lib.lookupFunction<_MpvInitNative, _MpvInitDart>('mpv_initialize');
  final setOption = lib.lookupFunction<_MpvSetStrNative, _MpvSetStrDart>(
    'mpv_set_option_string',
  );
  final setProp = lib.lookupFunction<_MpvSetStrNative, _MpvSetStrDart>(
    'mpv_set_property_string',
  );
  final reqLog = lib.lookupFunction<_MpvReqLogNative, _MpvReqLogDart>(
    'mpv_request_log_messages',
  );
  final command = lib.lookupFunction<_MpvCommandNative, _MpvCommandDart>(
    'mpv_command',
  );
  final waitEvent = lib.lookupFunction<_MpvWaitEventNative, _MpvWaitEventDart>(
    'mpv_wait_event',
  );
  final destroy = lib.lookupFunction<_MpvDestroyNative, _MpvDestroyDart>(
    'mpv_terminate_destroy',
  );

  final alloc = _NativeAlloc();
  final errors = <String>[];
  final handle = create();
  try {
    reqLog(handle, alloc.cString('warn'));
    setOption(handle, alloc.cString('vo'), alloc.cString('null'));
    setOption(handle, alloc.cString('ao'), alloc.cString('pcm'));
    setOption(handle, alloc.cString('ao-pcm-file'), alloc.cString(outputRaw));
    setOption(handle, alloc.cString('ao-pcm-waveheader'), alloc.cString('no'));
    setOption(handle, alloc.cString('ao-pcm-append'), alloc.cString('no'));
    setOption(handle, alloc.cString('audio-channels'), alloc.cString('mono'));
    setOption(handle, alloc.cString('audio-format'), alloc.cString('float'));
    expect(initialize(handle), 0);

    final afChain = MpvAudioFilterBuilder.buildAudioFilterChain(
      gainDb: gainDb,
      preventClipping: preventClipping,
    );
    final rcAf = setProp(handle, alloc.cString('af'), alloc.cString(afChain));
    if (rcAf != 0) {
      errors.add('setProperty(af, "$afChain") returned $rcAf');
    }
    final rcVolMax = setProp(
      handle,
      alloc.cString('volume-max'),
      alloc.cString(MpvAudioFilterBuilder.playbackVolumeMax),
    );
    if (rcVolMax != 0) {
      errors.add('setProperty(volume-max) returned $rcVolMax');
    }
    final volPercent = MpvAudioFilterBuilder.buildPlaybackVolumePercent(gainDb);
    final rcVol = setProp(
      handle,
      alloc.cString('volume'),
      alloc.cString(volPercent),
    );
    if (rcVol != 0) {
      errors.add('setProperty(volume, "$volPercent") returned $rcVol');
    }

    command(handle, alloc.cStringArray(<String>['loadfile', inputWav]));
    final deadline = DateTime.now().add(const Duration(seconds: 3));
    while (DateTime.now().isBefore(deadline)) {
      final ev = waitEvent(handle, 0.05).ref;
      if (ev.eventId == 2 && ev.data.address != 0) {
        final lm = ev.data.cast<_MpvLogMessage>().ref;
        final level = _readCString(lm.level);
        if (level == 'error' || level == 'fatal') {
          errors.add(
            '$level:${_readCString(lm.prefix)}:${_readCString(lm.text).trim()}',
          );
        }
      } else if (ev.eventId == 7) {
        break;
      }
    }
  } finally {
    destroy(handle);
    alloc.dispose();
  }

  double? peak;
  if (outFile.existsSync()) {
    final bytes = outFile.readAsBytesSync();
    final sampleCount = bytes.length ~/ 4;
    if (sampleCount > 0) {
      final bd = ByteData.sublistView(bytes);
      var maxAbs = 0.0;
      for (var i = 0; i < sampleCount; i++) {
        final v = bd.getFloat32(i * 4, Endian.little).abs();
        if (v > maxAbs) maxAbs = v;
      }
      peak = maxAbs;
    }
  }
  return (peak: peak, errors: errors);
}

void main() {
  final dllPath = _locateLibmpv();
  late Directory tempDir;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('echo_libmpv_af_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test(
    'real libmpv accepts MpvAudioFilterBuilder gain settings with zero AVFilterGraph errors and accurate dB output',
    () {
      final inWav = '${tempDir.path}/sine_headroom.wav';
      _writeSineWav(inWav, amplitude: 0.1);

      for (final gainDb in <int>[0, 2, 6, 12, 20, -6, -20]) {
        final outRaw = '${tempDir.path}/out_$gainDb.raw';
        final result = _runLibmpvWithGain(
          dllPath: dllPath!,
          inputWav: inWav,
          outputRaw: outRaw,
          gainDb: gainDb,
          preventClipping: true,
        );
        expect(
          result.errors,
          isEmpty,
          reason: 'gainDb=$gainDb emitted libmpv errors: ${result.errors}',
        );
        expect(result.peak, isNotNull, reason: 'gainDb=$gainDb produced no PCM');
        final measuredDb = 20.0 * (math.log(result.peak! / 0.1) / math.ln10);
        expect(
          measuredDb,
          closeTo(gainDb.toDouble(), 0.25),
          reason: 'gainDb=$gainDb expected ~$gainDb dB, got $measuredDb dB',
        );
      }
    },
    skip: dllPath == null ? 'libmpv-2.dll not found on this host' : false,
  );

  test(
    'real libmpv resets gain cleanly across sequential loads on one handle and bounds hot peaks',
    () {
      final inWav = '${tempDir.path}/sine_hot.wav';
      _writeSineWav(inWav, amplitude: 0.5);

      // Verify hot boost (+12 dB on 0.5 amplitude) produces zero AVFilterGraph
      // errors and non-wrapping bounded output (stock libmpv-2.dll omits
      // FFmpeg alimiter; soft-knee 0.95 limiting runs in native extraction).
      final hotRaw = '${tempDir.path}/hot_plus12.raw';
      final hotRes = _runLibmpvWithGain(
        dllPath: dllPath!,
        inputWav: inWav,
        outputRaw: hotRaw,
        gainDb: 12,
        preventClipping: true,
      );
      expect(hotRes.errors, isEmpty);
      expect(hotRes.peak, isNotNull);
      expect(hotRes.peak!, lessThanOrEqualTo(1.0));
      expect(hotRes.peak!, greaterThan(0.9));

      // Verify +2 dB followed by reset (0 dB, af='', audio-delay='0.000') on
      // the same handle emits zero errors and restores unity gain.
      final lib = DynamicLibrary.open(dllPath);
      final create =
          lib.lookupFunction<_MpvCreateNative, _MpvCreateDart>('mpv_create');
      final initialize =
          lib.lookupFunction<_MpvInitNative, _MpvInitDart>('mpv_initialize');
      final setOption = lib.lookupFunction<_MpvSetStrNative, _MpvSetStrDart>(
        'mpv_set_option_string',
      );
      final setProp = lib.lookupFunction<_MpvSetStrNative, _MpvSetStrDart>(
        'mpv_set_property_string',
      );
      final reqLog = lib.lookupFunction<_MpvReqLogNative, _MpvReqLogDart>(
        'mpv_request_log_messages',
      );
      final command = lib.lookupFunction<_MpvCommandNative, _MpvCommandDart>(
        'mpv_command',
      );
      final waitEvent =
          lib.lookupFunction<_MpvWaitEventNative, _MpvWaitEventDart>(
        'mpv_wait_event',
      );
      final destroy = lib.lookupFunction<_MpvDestroyNative, _MpvDestroyDart>(
        'mpv_terminate_destroy',
      );

      final outRaw = '${tempDir.path}/reused_reset.raw';
      final alloc = _NativeAlloc();
      final errors = <String>[];
      final handle = create();
      try {
        reqLog(handle, alloc.cString('warn'));
        setOption(handle, alloc.cString('vo'), alloc.cString('null'));
        setOption(handle, alloc.cString('ao'), alloc.cString('pcm'));
        setOption(handle, alloc.cString('ao-pcm-file'), alloc.cString(outRaw));
        setOption(
          handle,
          alloc.cString('ao-pcm-waveheader'),
          alloc.cString('no'),
        );
        setOption(handle, alloc.cString('ao-pcm-append'), alloc.cString('no'));
        setOption(handle, alloc.cString('audio-channels'), alloc.cString('mono'));
        setOption(handle, alloc.cString('audio-format'), alloc.cString('float'));
        expect(initialize(handle), 0);

        // First media sets +2 dB and non-zero delay.
        expect(setProp(handle, alloc.cString('audio-delay'), alloc.cString('0.250')), 0);
        expect(
          setProp(
            handle,
            alloc.cString('af'),
            alloc.cString(MpvAudioFilterBuilder.buildAudioFilterChain(gainDb: 2)),
          ),
          0,
        );
        expect(
          setProp(
            handle,
            alloc.cString('volume-max'),
            alloc.cString(MpvAudioFilterBuilder.playbackVolumeMax),
          ),
          0,
        );
        expect(
          setProp(
            handle,
            alloc.cString('volume'),
            alloc.cString(MpvAudioFilterBuilder.buildPlaybackVolumePercent(2)),
          ),
          0,
        );

        // Second media resets before load.
        expect(setProp(handle, alloc.cString('af'), alloc.cString('')), 0);
        expect(setProp(handle, alloc.cString('audio-delay'), alloc.cString('0.000')), 0);
        expect(
          setProp(
            handle,
            alloc.cString('volume'),
            alloc.cString(MpvAudioFilterBuilder.buildPlaybackVolumePercent(0)),
          ),
          0,
        );

        command(handle, alloc.cStringArray(<String>['loadfile', inWav]));
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (DateTime.now().isBefore(deadline)) {
          final ev = waitEvent(handle, 0.05).ref;
          if (ev.eventId == 2 && ev.data.address != 0) {
            final lm = ev.data.cast<_MpvLogMessage>().ref;
            final level = _readCString(lm.level);
            if (level == 'error' || level == 'fatal') {
              errors.add(
                '$level:${_readCString(lm.prefix)}:${_readCString(lm.text).trim()}',
              );
            }
          } else if (ev.eventId == 7) {
            break;
          }
        }
      } finally {
        destroy(handle);
        alloc.dispose();
      }
      expect(errors, isEmpty);
      final bytes = File(outRaw).readAsBytesSync();
      final bd = ByteData.sublistView(bytes);
      var maxAbs = 0.0;
      for (var i = 0; i < bytes.length ~/ 4; i++) {
        final v = bd.getFloat32(i * 4, Endian.little).abs();
        if (v > maxAbs) maxAbs = v;
      }
      expect(maxAbs, closeTo(0.5, 0.01));
    },
    skip: dllPath == null ? 'libmpv-2.dll not found on this host' : false,
  );
}
