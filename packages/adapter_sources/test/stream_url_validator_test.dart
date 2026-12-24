import 'dart:convert';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  group('HttpStreamUrlValidator', () {
    test('detects .m3u8 HLS playlist via #EXTM3U magic even with UTF-8 BOM',
        () async {
      final client = MockClient((req) async {
        if (req.method == 'HEAD') {
          return http.Response('', 200, headers: <String, String>{
            'content-type': 'application/vnd.apple.mpegurl',
          });
        }
        return http.Response.bytes(
          <int>[
            0xEF,
            0xBB,
            0xBF,
            ...utf8.encode('#EXTM3U\n#EXT-X-VERSION:3\n'),
          ],
          200,
          headers: <String, String>{
            'content-type': 'application/vnd.apple.mpegurl',
          },
        );
      });

      final validator = HttpStreamUrlValidator(httpClient: client);
      final res =
          await validator.validate('https://cdn.example.com/live/lecture.m3u8');
      expect(res.isOk, isTrue);
      final probe = res.valueOrNull!;
      expect(probe.isHls, isTrue);
      expect(probe.mediaType, 'video');
      expect(probe.title, 'lecture');
    });

    test(
      'falls back to bounded GET Range when HEAD returns 405 and validates MP4 ftyp magic',
      () async {
        final mp4Magic = Uint8List.fromList(<int>[
          0x00,
          0x00,
          0x00,
          0x18,
          0x66,
          0x74,
          0x79,
          0x70,
          0x6D,
          0x70,
          0x34,
          0x32,
          0x00,
          0x00,
          0x00,
          0x00,
        ]);
        var sawHead = false;
        var sawRangeGet = false;

        final client = MockClient((req) async {
          if (req.method == 'HEAD') {
            sawHead = true;
            return http.Response('Method Not Allowed', 405);
          }
          sawRangeGet = true;
          expect(req.headers['Range'], 'bytes=0-1023');
          return http.Response.bytes(
            mp4Magic,
            206,
            headers: <String, String>{
              'content-type': 'application/octet-stream',
              'content-range': 'bytes 0-15/5242880',
            },
          );
        });

        final validator = HttpStreamUrlValidator(httpClient: client);
        final res = await validator
            .validate('https://cdn.example.com/talk/keynote.mp4');
        expect(sawHead, isTrue);
        expect(sawRangeGet, isTrue);
        expect(res.isOk, isTrue);
        final probe = res.valueOrNull!;
        expect(probe.isHls, isFalse);
        expect(probe.supportsRange, isTrue);
        expect(probe.mediaType, 'video');
        expect(probe.contentLength, 5242880);
      },
    );

    test('rejects non-http(s) schemes, 404 responses, and honors CancelToken',
        () async {
      final client =
          MockClient((req) async => http.Response('Not Found', 404));
      final validator = HttpStreamUrlValidator(httpClient: client);

      expect(
        (await validator.validate('file:///local/video.mp4')).errorOrNull?.code,
        EchoErrorCode.invalidInput,
      );
      expect(
        (await validator.validate('https://cdn.example.com/missing.mp4'))
            .errorOrNull
            ?.code,
        EchoErrorCode.notFound,
      );

      final cancelled = CancelToken()..cancel('abort');
      expect(
        (await validator.validate(
          'https://cdn.example.com/video.mp4',
          cancelToken: cancelled,
        ))
            .errorOrNull
            ?.code,
        EchoErrorCode.cancelled,
      );
    });
  });
}
