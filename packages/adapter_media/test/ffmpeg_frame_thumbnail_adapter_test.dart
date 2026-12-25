import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_media/adapter_media.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final validJpeg = Uint8List.fromList(const <int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00]);

  test('captureThumbnail forwards HTTP headers, caches hits, and validates input',
      () async {
    final calls = <(String, List<String>)>[];
    final adapter = FfmpegFrameThumbnailAdapter(
      processRunner: (executable, arguments, {cancelToken}) async {
        calls.add((executable, arguments));
        return ExternalProcessOutput(
          exitCode: 0,
          stdoutBytes: validJpeg,
          stderrText: '',
        );
      },
    );
    addTearDown(adapter.dispose);

    final source = MediaSourceHandle.create(
      uri: 'https://example.com/clip.mp4',
      scheme: MediaSourceScheme.stream,
      httpHeaders: const <String, String>{'Authorization': 'Basic abc'},
    ).valueOrNull!;

    final badWidth = await adapter.captureThumbnail(
      FrameThumbnailRequest(
        source: source,
        position: const Duration(seconds: 2),
        maxWidth: 0,
      ),
    );
    expect(badWidth.isErr, isTrue);
    expect(badWidth.errorOrNull?.code, EchoErrorCode.invalidInput);

    final cancelled = CancelToken()..cancel();
    final cancelRes = await adapter.captureThumbnail(
      FrameThumbnailRequest(
        source: source,
        position: const Duration(seconds: 2),
      ),
      cancelToken: cancelled,
    );
    expect(cancelRes.errorOrNull?.code, EchoErrorCode.cancelled);
    expect(calls, isEmpty);

    final first = await adapter.captureThumbnail(
      FrameThumbnailRequest(
        source: source,
        position: const Duration(milliseconds: 2500),
        maxWidth: 96,
      ),
    );
    expect(first.isOk, isTrue);
    expect(first.valueOrNull, equals(validJpeg));
    expect(calls, hasLength(1));
    expect(calls.first.$1, 'ffmpeg');
    expect(calls.first.$2, contains('-headers'));
    expect(
      calls.first.$2.join(' '),
      contains('Authorization: Basic abc\r\n'),
    );

    final second = await adapter.captureThumbnail(
      FrameThumbnailRequest(
        source: source,
        position: const Duration(milliseconds: 2500),
        maxWidth: 96,
      ),
    );
    expect(second.isOk, isTrue);
    expect(calls, hasLength(1));
    expect(adapter.captureProcessCount, 1);
    expect(adapter.cacheHitCount, 1);
  });

  test('captureThumbnail rejects non-JPEG bytes and non-zero exit codes',
      () async {
    final failAdapter = FfmpegFrameThumbnailAdapter(
      processRunner: (_, __, {cancelToken}) async => ExternalProcessOutput(
        exitCode: 1,
        stdoutBytes: Uint8List(0),
        stderrText: 'decode error',
      ),
    );
    addTearDown(failAdapter.dispose);

    final source = MediaSourceHandle.create(
      uri: 'C:/video/test.mp4',
      scheme: MediaSourceScheme.local,
    ).valueOrNull!;
    final failRes = await failAdapter.captureThumbnail(
      FrameThumbnailRequest(source: source, position: Duration.zero),
    );
    expect(failRes.isErr, isTrue);
    expect(failRes.errorOrNull?.message, contains('decode error'));

    final badJpegAdapter = FfmpegFrameThumbnailAdapter(
      processRunner: (_, __, {cancelToken}) async => ExternalProcessOutput(
        exitCode: 0,
        stdoutBytes: Uint8List.fromList(const <int>[0x00, 0x01, 0x02, 0x03]),
        stderrText: '',
      ),
    );
    addTearDown(badJpegAdapter.dispose);
    final badRes = await badJpegAdapter.captureThumbnail(
      FrameThumbnailRequest(source: source, position: Duration.zero),
    );
    expect(badRes.isErr, isTrue);
    expect(badRes.errorOrNull?.message, contains('invalid JPEG'));
  });

  test('probeMedia parses ffprobe duration and audio tracks and grabs cover',
      () async {
    final calls = <String>[];
    final adapter = FfmpegFrameThumbnailAdapter(
      processRunner: (executable, arguments, {cancelToken}) async {
        calls.add(executable);
        if (executable == 'ffprobe') {
          final payload = jsonEncode(<String, Object?>{
            'format': <String, Object?>{'duration': '12.345'},
            'streams': <Object?>[
              <String, Object?>{'index': 0, 'codec_type': 'video'},
              <String, Object?>{
                'index': 1,
                'codec_type': 'audio',
                'tags': <String, Object?>{'language': 'eng', 'title': 'English'},
              },
              <String, Object?>{
                'index': 2,
                'codec_type': 'audio',
                'tags': <String, Object?>{'language': 'jpn'},
              },
            ],
          });
          return ExternalProcessOutput(
            exitCode: 0,
            stdoutBytes: Uint8List.fromList(utf8.encode(payload)),
            stderrText: '',
          );
        }
        return ExternalProcessOutput(
          exitCode: 0,
          stdoutBytes: validJpeg,
          stderrText: '',
        );
      },
    );
    addTearDown(adapter.dispose);

    final source = MediaSourceHandle.create(
      uri: 'C:/video/sample.mp4',
      scheme: MediaSourceScheme.local,
    ).valueOrNull!;
    final res = await adapter.probeMedia(source, mediaType: 'video');
    expect(res.isOk, isTrue);
    expect(res.valueOrNull!.durationMs, 12345);
    expect(res.valueOrNull!.audioTracks, hasLength(2));
    expect(res.valueOrNull!.audioTracks.first.title, 'English');
    expect(res.valueOrNull!.audioTracks.last.languageCode, 'jpn');
    expect(res.valueOrNull!.firstFrameJpeg, equals(validJpeg));
    expect(calls, <String>['ffprobe', 'ffmpeg']);
  });

  test('real ffmpeg extracts JPEG frames on Windows when available', () async {
    final mp4Path =
        '${Directory.current.path}${Platform.pathSeparator}..${Platform.pathSeparator}..${Platform.pathSeparator}apps${Platform.pathSeparator}echo_app${Platform.pathSeparator}assets${Platform.pathSeparator}demo${Platform.pathSeparator}demo_sprite_fright.mp4';
    if (!File(mp4Path).existsSync()) {
      return;
    }
    try {
      final probe = await Process.run('ffmpeg', const <String>['-version']);
      if (probe.exitCode != 0) return;
    } catch (_) {
      return;
    }

    final adapter = FfmpegFrameThumbnailAdapter();
    addTearDown(adapter.dispose);

    final source = MediaSourceHandle.create(
      uri: File(mp4Path).absolute.path,
      scheme: MediaSourceScheme.local,
    ).valueOrNull!;

    final probed = await adapter.probeMedia(source, mediaType: 'video');
    expect(probed.isOk, isTrue);
    expect(probed.valueOrNull!.durationMs, greaterThan(20000));
    expect(probed.valueOrNull!.firstFrameJpeg, isNotNull);

    final frame = await adapter.captureThumbnail(
      FrameThumbnailRequest(
        source: source,
        position: const Duration(seconds: 7),
        maxWidth: 96,
      ),
    );
    expect(frame.isOk, isTrue);
    expect(frame.valueOrNull!.take(2), <int>[0xFF, 0xD8]);
    expect(adapter.captureProcessCount, 2);
  });
}
