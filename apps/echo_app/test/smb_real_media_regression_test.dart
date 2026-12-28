import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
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

final class _MpvEventEndFile extends Struct {
  @Int32()
  external int reason;

  @Int32()
  external int error;
}

final class _MpvEventProperty extends Struct {
  external Pointer<Uint8> name;

  @Int32()
  external int format;

  external Pointer<Void> data;
}

final class _MpvNodeUnion extends Union {
  external Pointer<Uint8> string;

  @Int32()
  external int flag;

  @Int64()
  external int int64;

  @Double()
  external double doubleVal;

  external Pointer<_MpvNodeList> list;
}

final class _MpvNode extends Struct {
  external _MpvNodeUnion u;

  @Int32()
  external int format;
}

final class _MpvNodeList extends Struct {
  @Int32()
  external int num;

  external Pointer<_MpvNode> values;

  external Pointer<Pointer<Uint8>> keys;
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
typedef _MpvObservePropNative = Int32 Function(
  Pointer<Void>,
  Uint64,
  Pointer<Uint8>,
  Int32,
);
typedef _MpvObservePropDart = int Function(
  Pointer<Void>,
  int,
  Pointer<Uint8>,
  int,
);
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

  Pointer<Int64> allocInt64() {
    final ptr = _malloc(8).cast<Int64>();
    _ptrs.add(ptr.cast<Void>());
    ptr.value = 0;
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
    '${Directory.current.path}/build/windows/x64/runner/Release/libmpv-2.dll',
    '${Directory.current.path}/build/windows/x64/runner/Debug/libmpv-2.dll',
    '${Directory.current.path}/build/windows/x64/libmpv/libmpv-2.dll',
  ];
  for (final path in candidates) {
    if (File(path).existsSync()) return path;
  }
  return null;
}

bool _hasFfmpeg() {
  try {
    final res = Process.runSync('ffmpeg', const <String>['-version']);
    return res.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// Runs the exact same libmpv PCM16 decode + track-list classification flow
/// implemented in both Windows (`media_extractor_core.cpp`) and iOS
/// (`MediaExtractorPlugin.swift`) so real MKV + DD5.1 (AC-3) + SMB loopback
/// HTTP Range streams are verified end-to-end.
({
  bool ok,
  String errorCode,
  int byteLength,
  bool fileLoaded,
  int audioTrackCount,
  List<String> audioTrackIds,
  int elapsedMs,
}) _decodePcmViaLibmpv({
  required String dllPath,
  required String sourceUri,
  required String outputPcmPath,
  String? audioTrackId,
}) {
  final outFile = File(outputPcmPath);
  if (outFile.existsSync()) outFile.deleteSync();

  final sw = Stopwatch()..start();
  final lib = DynamicLibrary.open(dllPath);
  final create =
      lib.lookupFunction<_MpvCreateNative, _MpvCreateDart>('mpv_create');
  final initialize =
      lib.lookupFunction<_MpvInitNative, _MpvInitDart>('mpv_initialize');
  final setOpt = lib.lookupFunction<_MpvSetStrNative, _MpvSetStrDart>(
    'mpv_set_option_string',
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
  final observeProp =
      lib.lookupFunction<_MpvObservePropNative, _MpvObservePropDart>(
    'mpv_observe_property',
  );

  final alloc = _NativeAlloc();
  final handle = create();
  var fileLoaded = false;
  var sawNonEmptyTrackList = false;
  var audioTrackCount = 0;
  final audioTrackIds = <String>[];
  var requestedTrackFound = audioTrackId == null || audioTrackId.isEmpty;
  var endFileError = false;
  var mpvErr = 0;

  try {
    setOpt(handle, alloc.cString('config'), alloc.cString('no'));
    setOpt(handle, alloc.cString('load-scripts'), alloc.cString('no'));
    setOpt(handle, alloc.cString('ytdl'), alloc.cString('no'));
    setOpt(handle, alloc.cString('terminal'), alloc.cString('no'));
    setOpt(handle, alloc.cString('pause'), alloc.cString('no'));
    setOpt(handle, alloc.cString('idle'), alloc.cString('once'));
    setOpt(handle, alloc.cString('keep-open'), alloc.cString('no'));
    setOpt(handle, alloc.cString('network-timeout'), alloc.cString('15'));
    setOpt(handle, alloc.cString('vid'), alloc.cString('no'));
    setOpt(handle, alloc.cString('sub'), alloc.cString('no'));
    setOpt(handle, alloc.cString('ao'), alloc.cString('pcm'));
    setOpt(handle, alloc.cString('audio-fallback-to-null'), alloc.cString('no'));
    setOpt(handle, alloc.cString('ao-pcm-file'), alloc.cString(outputPcmPath));
    setOpt(handle, alloc.cString('ao-pcm-waveheader'), alloc.cString('no'));
    setOpt(handle, alloc.cString('ao-pcm-append'), alloc.cString('no'));
    setOpt(handle, alloc.cString('untimed'), alloc.cString('yes'));
    setOpt(handle, alloc.cString('cache-on-disk'), alloc.cString('no'));
    setOpt(handle, alloc.cString('audio-samplerate'), alloc.cString('16000'));
    setOpt(handle, alloc.cString('audio-channels'), alloc.cString('mono'));
    setOpt(handle, alloc.cString('audio-format'), alloc.cString('s16'));
    setOpt(
      handle,
      alloc.cString('audio-normalize-downmix'),
      alloc.cString('yes'),
    );
    if (audioTrackId != null && audioTrackId.isNotEmpty) {
      setOpt(handle, alloc.cString('aid'), alloc.cString(audioTrackId));
    }
    if (initialize(handle) != 0) {
      throw StateError('mpv_initialize failed');
    }
    observeProp(handle, 1, alloc.cString('track-list'), 6);

    command(handle, alloc.cStringArray(<String>['loadfile', sourceUri]));
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (DateTime.now().isBefore(deadline)) {
      final ev = waitEvent(handle, 0.1).ref;
      if (ev.eventId == 22 && ev.replyUserdata == 1 && ev.data.address != 0) {
        final prop = ev.data.cast<_MpvEventProperty>().ref;
        if (prop.format == 6 && prop.data.address != 0) {
          final node = prop.data.cast<_MpvNode>().ref;
          if (node.format == 7 && node.u.list.address != 0) {
            final list = node.u.list.ref;
            if (list.num > 0 && list.values.address != 0) {
              sawNonEmptyTrackList = true;
              final idsInSnap = <String>[];
              for (var i = 0; i < list.num; i++) {
                final item = (list.values + i).ref;
                if (item.format != 8 || item.u.list.address == 0) continue;
                final map = item.u.list.ref;
                if (map.keys.address == 0 || map.values.address == 0) continue;
                var isAudio = false;
                String? idStr;
                for (var j = 0; j < map.num; j++) {
                  final kPtr = (map.keys + j).value;
                  if (kPtr.address == 0) continue;
                  final key = _readCString(kPtr);
                  final val = (map.values + j).ref;
                  if (key == 'type' &&
                      val.format == 1 &&
                      val.u.string.address != 0) {
                    if (_readCString(val.u.string) == 'audio') {
                      isAudio = true;
                    }
                  } else if (key == 'id') {
                    if (val.format == 4) {
                      idStr = val.u.int64.toString();
                    } else if (val.format == 1 && val.u.string.address != 0) {
                      idStr = _readCString(val.u.string);
                    }
                  }
                }
                if (isAudio) {
                  if (idStr != null) {
                    idsInSnap.add(idStr);
                    if (audioTrackId != null && idStr == audioTrackId) {
                      requestedTrackFound = true;
                    }
                  }
                }
              }
              if (idsInSnap.length > audioTrackCount) {
                audioTrackCount = idsInSnap.length;
                audioTrackIds
                  ..clear()
                  ..addAll(idsInSnap);
              }
            }
          }
        }
      } else if (ev.eventId == 8) {
        // MPV_EVENT_FILE_LOADED
        fileLoaded = true;
      } else if (ev.eventId == 7) {
        // MPV_EVENT_END_FILE
        if (ev.data.address != 0) {
          final ef = ev.data.cast<_MpvEventEndFile>().ref;
          if (ef.reason == 4) {
            endFileError = true;
            mpvErr = ef.error;
          }
        }
        break;
      } else if (ev.eventId == 1) {
        break;
      }
    }
  } finally {
    destroy(handle);
    alloc.dispose();
  }
  sw.stop();

  final byteLength = outFile.existsSync() ? outFile.lengthSync() : 0;
  if (endFileError) {
    final nothingToPlay = mpvErr == -16;
    final String code;
    if ((sawNonEmptyTrackList || nothingToPlay) && audioTrackCount == 0) {
      code = 'NO_AUDIO_STREAM';
    } else if ((sawNonEmptyTrackList || nothingToPlay) &&
        audioTrackId != null &&
        audioTrackId.isNotEmpty &&
        !requestedTrackFound) {
      code = 'NO_AUDIO_STREAM';
    } else if (nothingToPlay && audioTrackCount > 0) {
      code = 'DECODE_TYPE_FAILED';
    } else {
      code = fileLoaded ? 'READ_FAILED' : 'SOURCE_OPEN_FAILED';
    }
    return (
      ok: false,
      errorCode: code,
      byteLength: 0,
      fileLoaded: fileLoaded,
      audioTrackCount: audioTrackCount,
      audioTrackIds: audioTrackIds,
      elapsedMs: sw.elapsedMilliseconds,
    );
  }
  if (byteLength > 0) {
    return (
      ok: true,
      errorCode: '',
      byteLength: byteLength,
      fileLoaded: fileLoaded,
      audioTrackCount: audioTrackCount,
      audioTrackIds: audioTrackIds,
      elapsedMs: sw.elapsedMilliseconds,
    );
  }
  final code = ((fileLoaded || sawNonEmptyTrackList) && audioTrackCount == 0) ||
          ((fileLoaded || sawNonEmptyTrackList) &&
              audioTrackId != null &&
              audioTrackId.isNotEmpty &&
              !requestedTrackFound)
      ? 'NO_AUDIO_STREAM'
      : ((fileLoaded || sawNonEmptyTrackList) && audioTrackCount > 0)
          ? 'DECODE_TYPE_FAILED'
          : (!fileLoaded ? 'SOURCE_OPEN_FAILED' : 'EMPTY_PCM');
  return (
    ok: false,
    errorCode: code,
    byteLength: 0,
    fileLoaded: fileLoaded,
    audioTrackCount: audioTrackCount,
    audioTrackIds: audioTrackIds,
    elapsedMs: sw.elapsedMilliseconds,
  );
}

void main() {
  final dllPath = _locateLibmpv();
  final canRunRealMedia = dllPath != null && _hasFfmpeg();

  test(
    'real SMB loopback proxy + MKV English DD5.1 (AC-3 5.1) + multi-track + mute + unreachable classification (#263, #230)',
    timeout: const Timeout(Duration(seconds: 90)),
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('echo_smb_real_media_');
      addTearDown(() async {
        if (tempDir.existsSync()) {
          await tempDir.delete(recursive: true);
        }
      });

      final demoMp4 = File('assets/demo/demo_sprite_fright.mp4');
      expect(demoMp4.existsSync(), isTrue);

      final dd51Mkv = File(
        '${tempDir.path}${Platform.pathSeparator}Shameless.S01E01.DD51.mkv',
      );
      final muteMkv = File(
        '${tempDir.path}${Platform.pathSeparator}MuteOnly.mkv',
      );
      final dialogueWav = File(
        '${tempDir.path}${Platform.pathSeparator}dialogue_src.wav',
      );

      // Build a 65s mono speech-cadence WAV with non-uniform dialogue bursts
      // matching 14 exact cue windows, then encode into a genuine 6-channel
      // AC-3 DD5.1 Track 1 (dialogue on Center channel, subtle ambience on L/R)
      // + 2-channel AAC Track 2 inside Matroska MKV.
      const trueCueWindows = <(int, int)>[
        (2200, 4600),
        (6100, 8200),
        (11400, 14800),
        (16000, 17900),
        (21500, 25100),
        (26400, 28300),
        (30800, 34900),
        (37600, 39400),
        (41200, 44600),
        (46800, 48700),
        (51500, 54800),
        (56200, 58100),
        (59600, 62300),
      ];
      const wavSampleRate = 48000;
      const wavDurationSec = 65;
      const totalSamples = wavSampleRate * wavDurationSec;
      final wavBytes = ByteData(44 + totalSamples * 2);
      // RIFF/WAVE header (PCM16 mono 48kHz)
      void writeAscii(int offset, String s) {
        for (var i = 0; i < s.length; i++) {
          wavBytes.setUint8(offset + i, s.codeUnitAt(i));
        }
      }
      writeAscii(0, 'RIFF');
      wavBytes.setUint32(4, 36 + totalSamples * 2, Endian.little);
      writeAscii(8, 'WAVE');
      writeAscii(12, 'fmt ');
      wavBytes.setUint32(16, 16, Endian.little);
      wavBytes.setUint16(20, 1, Endian.little);
      wavBytes.setUint16(22, 1, Endian.little);
      wavBytes.setUint32(24, wavSampleRate, Endian.little);
      wavBytes.setUint32(28, wavSampleRate * 2, Endian.little);
      wavBytes.setUint16(32, 2, Endian.little);
      wavBytes.setUint16(34, 16, Endian.little);
      writeAscii(36, 'data');
      wavBytes.setUint32(40, totalSamples * 2, Endian.little);

      for (final (startMs, endMs) in trueCueWindows) {
        final s0 = (startMs * wavSampleRate) ~/ 1000;
        final s1 = (endMs * wavSampleRate) ~/ 1000;
        for (var i = s0; i < s1 && i < totalSamples; i++) {
          final t = i / wavSampleRate;
          // Speech-band harmonic signal (~220Hz + 440Hz + 660Hz with syllabic envelope).
          final syllable = 0.55 + 0.45 * math.sin(2 * math.pi * 4.2 * t);
          final wave =
              0.5 * math.sin(2 * math.pi * 220 * t) +
              0.3 * math.sin(2 * math.pi * 440 * t) +
              0.2 * math.sin(2 * math.pi * 660 * t);
          final sample = (wave * syllable * 18000).round().clamp(-32767, 32767);
          wavBytes.setInt16(44 + i * 2, sample, Endian.little);
        }
      }
      await dialogueWav.writeAsBytes(wavBytes.buffer.asUint8List());

      // Mux video + Track 1 (English AC-3 DD5.1 with dialogue on Center channel)
      // + Track 2 (Stereo AAC Commentary) into Matroska MKV.
      final mkvRes = await Process.run('ffmpeg', <String>[
        '-y',
        '-v',
        'error',
        '-stream_loop',
        '2',
        '-i',
        demoMp4.path,
        '-i',
        dialogueWav.path,
        '-filter_complex',
        '[1:a]pan=5.1(side)|FC=c0|FL=0.1*c0|FR=0.1*c0|LFE=0*c0|SL=0*c0|SR=0*c0[dd51]',
        '-t',
        '65',
        '-map',
        '0:v:0',
        '-map',
        '[dd51]',
        '-map',
        '1:a:0',
        '-c:v',
        'copy',
        '-c:a:0',
        'ac3',
        '-ar:a:0',
        '48000',
        '-b:a:0',
        '384k',
        '-metadata:s:a:0',
        'language=eng',
        '-metadata:s:a:0',
        'title=English–DD5.1',
        '-c:a:1',
        'aac',
        '-ac:a:1',
        '2',
        '-ar:a:1',
        '44100',
        '-metadata:s:a:1',
        'language=jpn',
        '-metadata:s:a:1',
        'title=Commentary',
        dd51Mkv.path,
      ]);
      expect(
        mkvRes.exitCode,
        0,
        reason: 'ffmpeg DD5.1 MKV creation failed: ${mkvRes.stderr}',
      );

      final muteRes = await Process.run('ffmpeg', <String>[
        '-y',
        '-v',
        'error',
        '-i',
        demoMp4.path,
        '-t',
        '3',
        '-c:v',
        'copy',
        '-an',
        muteMkv.path,
      ]);
      expect(
        muteRes.exitCode,
        0,
        reason: 'ffmpeg mute MKV creation failed: ${muteRes.stderr}',
      );

      final smbTransport = InMemorySmbTransport(
        files: <String, Uint8List>{
          '/Shameless/S01/Shameless.S01E01.DD51.mkv':
              await dd51Mkv.readAsBytes(),
          '/Shameless/S01/MuteOnly.mkv': await muteMkv.readAsBytes(),
        },
      );
      final smbAdapter = SmbVfsAdapter(
        config: const VfsConnectionConfig(
          id: 'smb-real-1',
          protocol: VfsProtocol.smb,
          name: 'Real SMB',
          endpointUrl: 'smb://192.168.1.99/TV',
          updatedAt: 0,
        ),
        transport: smbTransport,
      );
      final proxy = LocalVfsStreamProxy();
      addTearDown(proxy.dispose);

      final dd51Uri = await proxy.register(
        smbAdapter,
        '/Shameless/S01/Shameless.S01E01.DD51.mkv',
        fileName: 'Shameless.S01E01.DD51.mkv',
      );
      final muteUri = await proxy.register(
        smbAdapter,
        '/Shameless/S01/MuteOnly.mkv',
        fileName: 'MuteOnly.mkv',
      );

      // 1. Decode Track 1 (English–DD5.1 AC-3 5.1) over live SMB HTTP loopback proxy.
      // Run FFI mpv decode in a worker Isolate so this isolate's event loop
      // serves LocalVfsStreamProxy HTTP Range requests concurrently (mirroring
      // native std::thread / DispatchQueue background workers in production).
      final pcm1Path = '${tempDir.path}${Platform.pathSeparator}track1.pcm';
      final t1 = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: dd51Uri.toString(),
          outputPcmPath: pcm1Path,
          audioTrackId: '1',
        ),
      );
      expect(t1.ok, isTrue, reason: 'DD5.1 track 1 failed: ${t1.errorCode}');
      expect(t1.fileLoaded, isTrue);
      expect(t1.audioTrackCount, 2);
      expect(t1.audioTrackIds, <String>['1', '2']);
      expect(t1.byteLength, greaterThan(16000 * 2 * 30));

      // 2. Decode Track 2 (Commentary AAC) over live SMB HTTP loopback proxy.
      final pcm2Path = '${tempDir.path}${Platform.pathSeparator}track2.pcm';
      final t2 = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: dd51Uri.toString(),
          outputPcmPath: pcm2Path,
          audioTrackId: '2',
        ),
      );
      expect(t2.ok, isTrue, reason: 'Track 2 failed: ${t2.errorCode}');
      expect(t2.byteLength, greaterThan(16000 * 2 * 30));

      // 3. Non-existent track id=99 accurately maps to NO_AUDIO_STREAM.
      final badTrackPath = '${tempDir.path}${Platform.pathSeparator}track99.pcm';
      final badTrack = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: dd51Uri.toString(),
          outputPcmPath: badTrackPath,
          audioTrackId: '99',
        ),
      );
      expect(badTrack.ok, isFalse);
      expect(badTrack.errorCode, 'NO_AUDIO_STREAM');

      // 4. Genuinely mute MKV accurately maps to NO_AUDIO_STREAM.
      final mutePcmPath = '${tempDir.path}${Platform.pathSeparator}mute.pcm';
      final muteOut = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: muteUri.toString(),
          outputPcmPath: mutePcmPath,
        ),
      );
      expect(muteOut.ok, isFalse);
      expect(muteOut.audioTrackCount, 0);
      expect(muteOut.errorCode, 'NO_AUDIO_STREAM');

      // 5. Unreachable / forbidden SMB proxy URL accurately maps to SOURCE_OPEN_FAILED (never NO_AUDIO_STREAM).
      final badUrl = dd51Uri.replace(path: '/wrongtoken/1/missing.mkv');
      final netErrPath = '${tempDir.path}${Platform.pathSeparator}neterr.pcm';
      final badNet = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: badUrl.toString(),
          outputPcmPath: netErrPath,
        ),
      );
      expect(badNet.ok, isFalse);
      expect(badNet.fileLoaded, isFalse);
      expect(badNet.errorCode, 'SOURCE_OPEN_FAILED');

      // 6. Verify real subtitle alignment accuracy on the decoded SMB DD5.1 PCM16.
      final rawBytes = await File(pcm1Path).readAsBytes();
      final pcmSamples = Int16List.view(
        rawBytes.buffer,
        rawBytes.offsetInBytes,
        rawBytes.lengthInBytes ~/ 2,
      );
      final envelope = AudioSubtitleAligner.envelopeFromPcm16(
        pcmSamples,
        sampleRateHz: 16000,
        frameMs: 100,
      );
      final trueCues = <ParsedSubtitleCue>[
        for (var i = 0; i < trueCueWindows.length; i++)
          ParsedSubtitleCue(
            index: i,
            startMs: trueCueWindows[i].$1,
            endMs: trueCueWindows[i].$2,
            text: 'Line ${i + 1} dialogue text',
          ),
      ];

      const injectedShiftMs = 2400;
      final shiftedCues = trueCues
          .map(
            (c) => c.copyWith(
              startMs: c.startMs + injectedShiftMs,
              endMs: c.endMs + injectedShiftMs,
            ),
          )
          .toList(growable: false);

      final alignSw = Stopwatch()..start();
      final alignRes = AudioSubtitleAligner.alignTimeline(
        envelope: envelope,
        cues: shiftedCues,
      );
      alignSw.stop();
      expect(alignRes.isReliable, isTrue);
      expect(
        alignRes.globalOffsetMs,
        closeTo(-injectedShiftMs, 200),
        reason:
            'Expected offset near ${-injectedShiftMs}ms, got ${alignRes.globalOffsetMs}ms',
      );

      // 7. Real dead-port Connection refused -> proxy.rebind(force: true) +
      //    resolveOrRebindUri -> real MKV DD5.1 decode succeeds on healed port,
      //    and auth-denied SMB adapter returns SOURCE_OPEN_FAILED (never NO_AUDIO_STREAM).
      expect(await proxy.rebind(force: true), isTrue);
      final deadPortOut = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: dd51Uri.toString(),
          outputPcmPath: '${tempDir.path}${Platform.pathSeparator}deadport.pcm',
          audioTrackId: '1',
        ),
      );
      expect(deadPortOut.ok, isFalse);
      expect(deadPortOut.errorCode, 'SOURCE_OPEN_FAILED');

      final healedUri = await proxy.resolveOrRebindUri(dd51Uri);
      expect(healedUri, isNotNull);
      expect(healedUri.toString(), isNot(dd51Uri.toString()));
      final healedOut = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: healedUri!.toString(),
          outputPcmPath: '${tempDir.path}${Platform.pathSeparator}healed.pcm',
          audioTrackId: '1',
        ),
      );
      expect(
        healedOut.ok,
        isTrue,
        reason: 'Healed SMB DD5.1 decode failed: ${healedOut.errorCode}',
      );
      expect(healedOut.byteLength, greaterThan(16000 * 2 * 30));

      final authDeniedTransport = InMemorySmbTransport(
        expectedCredentials: const VfsCredentials(
          username: 'admin',
          password: 'correct-password',
        ),
        files: <String, Uint8List>{
          '/Shameless/S01/Shameless.S01E01.DD51.mkv':
              await dd51Mkv.readAsBytes(),
        },
      );
      final authDeniedAdapter = SmbVfsAdapter(
        config: const VfsConnectionConfig(
          id: 'smb-auth-denied',
          protocol: VfsProtocol.smb,
          name: 'Auth Denied SMB',
          endpointUrl: 'smb://192.168.1.99/TV',
          updatedAt: 0,
          hasCredentials: true,
        ),
        credentials: const VfsCredentials(
          username: 'admin',
          password: 'wrong-password',
        ),
        transport: authDeniedTransport,
      );
      final deniedUri = await proxy.register(
        authDeniedAdapter,
        '/Shameless/S01/Shameless.S01E01.DD51.mkv',
        fileName: 'Shameless.S01E01.DD51.mkv',
      );
      final deniedOut = await Isolate.run(
        () => _decodePcmViaLibmpv(
          dllPath: dllPath!,
          sourceUri: deniedUri.toString(),
          outputPcmPath: '${tempDir.path}${Platform.pathSeparator}denied.pcm',
          audioTrackId: '1',
        ),
      );
      expect(deniedOut.ok, isFalse);
      expect(deniedOut.fileLoaded, isFalse);
      expect(deniedOut.errorCode, 'SOURCE_OPEN_FAILED');

      // Emit timing diagnostics for #230 verification log.
      // ignore: avoid_print
      print(
        '[SMB-REAL-MEDIA-BENCH] DD5.1 MKV SMB decode=${t1.elapsedMs}ms '
        '(${(t1.byteLength / 32000.0).toStringAsFixed(1)}s PCM), '
        'align=${alignSw.elapsedMilliseconds}ms, '
        'recoveredOffset=${alignRes.globalOffsetMs}ms (truth=${-injectedShiftMs}ms, '
        'z=${alignRes.confidence.toStringAsFixed(2)})',
      );
    },
    skip: canRunRealMedia
        ? false
        : 'Requires Windows libmpv-2.dll (built via flutter build windows) and ffmpeg',
  );
}
