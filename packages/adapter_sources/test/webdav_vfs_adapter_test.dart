import 'dart:convert';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  const baseConfig = VfsConnectionConfig(
    id: 'conn-wd-1',
    protocol: VfsProtocol.webdav,
    name: 'Studio WebDAV',
    endpointUrl: 'https://dav.example.com/root',
    updatedAt: 1000,
    hasCredentials: true,
  );
  const creds =
      VfsCredentials(username: 'user1', password: 'secret-password-xyz');

  group('WebDavVfsAdapter', () {
    test(
      'testConnection validates 207 multistatus and maps 401/404/non-WebDAV without leaking secrets',
      () async {
        var mode = 'ok';
        final client = MockClient((req) async {
          expect(req.method, 'PROPFIND');
          expect(req.headers['Depth'], '0');
          expect(req.headers['Authorization'], creds.toBasicAuthHeader());
          switch (mode) {
            case 'ok':
              return http.Response(
                '<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:"><D:response><D:href>/root/</D:href></D:response></D:multistatus>',
                207,
              );
            case 'auth':
              return http.Response('Unauthorized', 401);
            case 'not_found':
              return http.Response('Not Found', 404);
            default:
              return http.Response('<html>Not WebDAV</html>', 200);
          }
        });

        final adapter = WebDavVfsAdapter(
          config: baseConfig,
          credentials: creds,
          httpClient: client,
        );

        expect((await adapter.testConnection()).isOk, isTrue);
        expect(
          adapter.buildPlaybackHeaders()['Authorization'],
          creds.toBasicAuthHeader(),
        );

        mode = 'auth';
        final authErr = (await adapter.testConnection()).errorOrNull!;
        expect(authErr.code, EchoErrorCode.authFailed);
        expect(authErr.toString(), isNot(contains('secret-password-xyz')));

        mode = 'not_found';
        expect(
          (await adapter.testConnection()).errorOrNull?.code,
          EchoErrorCode.notFound,
        );

        mode = 'html';
        expect(
          (await adapter.testConnection()).errorOrNull?.code,
          EchoErrorCode.invalidInput,
        );
      },
    );

    test(
      'listDirectory handles D:, d:, and default namespaces, decodes UTF-8 hrefs once, excludes self, and sorts naturally',
      () async {
        final client = MockClient((req) async {
          expect(req.method, 'PROPFIND');
          expect(req.headers['Depth'], '1');
          expect(req.url.toString(), 'https://dav.example.com/root/Podcasts/');
          const xmlBody = '''<?xml version="1.0" encoding="utf-8"?>
<multistatus xmlns="DAV:" xmlns:d="DAV:">
  <response>
    <href>/root/Podcasts/</href>
    <propstat>
      <prop><resourcetype><collection/></resourcetype></prop>
      <status>HTTP/1.1 200 OK</status>
    </propstat>
  </response>
  <d:response>
    <d:href>/root/Podcasts/%E6%96%B0%E9%97%BB/</d:href>
    <d:propstat>
      <d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop>
    </d:propstat>
  </d:response>
  <d:response>
    <d:href>/root/Podcasts/Ep2%20Intro.mp4</d:href>
    <d:propstat>
      <d:prop>
        <d:getcontentlength>4096</d:getcontentlength>
        <d:getcontenttype>video/mp4</d:getcontenttype>
        <d:getetag>"etag-ep2"</d:getetag>
      </d:prop>
    </d:propstat>
  </d:response>
  <d:response>
    <d:href>/root/Podcasts/Ep10%20Finale.srt</d:href>
    <d:propstat>
      <d:prop>
        <d:getcontentlength>512</d:getcontentlength>
        <d:getcontenttype>application/x-subrip</d:getcontenttype>
      </d:prop>
    </d:propstat>
  </d:response>
</multistatus>''';
          return http.Response.bytes(
            utf8.encode(xmlBody),
            207,
            headers: <String, String>{
              'content-type': 'application/xml; charset=utf-8',
            },
          );
        });

        final adapter = WebDavVfsAdapter(
          config: baseConfig,
          credentials: creds,
          httpClient: client,
        );

        final res = await adapter.listDirectory('/Podcasts');
        expect(res.isOk, isTrue);
        final entries = res.valueOrNull!;
        expect(entries, hasLength(3));

        expect(entries[0].isDirectory, isTrue);
        expect(entries[0].name, '新闻');
        expect(entries[0].path, '/Podcasts/新闻');

        expect(entries[1].isDirectory, isFalse);
        expect(entries[1].name, 'Ep2 Intro.mp4');
        expect(entries[1].sizeBytes, 4096);
        expect(entries[1].etag, '"etag-ep2"');
        expect(
          entries[1].downloadUri.toString(),
          'https://dav.example.com/root/Podcasts/Ep2%20Intro.mp4',
        );

        expect(entries[2].isDirectory, isFalse);
        expect(entries[2].name, 'Ep10 Finale.srt');
        expect(entries[2].sizeBytes, 512);
      },
    );

    test(
      'readRange sends exact Range header, validates 206 Content-Range, slices 200 fallback, and honors CancelToken',
      () async {
        final fullPayload =
            Uint8List.fromList(List<int>.generate(100, (i) => i));
        var force200 = false;

        final client = MockClient((req) async {
          expect(req.method, 'GET');
          expect(req.headers['Range'], 'bytes=10-19');
          if (force200) {
            return http.Response.bytes(fullPayload, 200);
          }
          return http.Response.bytes(
            fullPayload.sublist(10, 20),
            206,
            headers: <String, String>{
              'content-range': 'bytes 10-19/100',
              'etag': '"v1"',
            },
          );
        });

        final adapter = WebDavVfsAdapter(
          config: baseConfig,
          credentials: creds,
          httpClient: client,
        );

        final cancelToken = CancelToken()..cancel('user aborted');
        final cancelledRes = await adapter.readRange(
          '/Podcasts/Ep2.mp4',
          offset: 10,
          length: 10,
          cancelToken: cancelToken,
        );
        expect(cancelledRes.errorOrNull?.code, EchoErrorCode.cancelled);

        final res206 =
            await adapter.readRange('/Podcasts/Ep2.mp4', offset: 10, length: 10);
        expect(res206.isOk, isTrue);
        expect(res206.valueOrNull!.bytes, equals(fullPayload.sublist(10, 20)));
        expect(res206.valueOrNull!.totalSize, 100);
        expect(res206.valueOrNull!.etag, '"v1"');

        force200 = true;
        final res200 =
            await adapter.readRange('/Podcasts/Ep2.mp4', offset: 10, length: 10);
        expect(res200.isOk, isTrue);
        expect(res200.valueOrNull!.bytes, equals(fullPayload.sublist(10, 20)));
      },
    );

    test('testConnection retries PROPFIND with Depth 1 when server returns 405',
        () async {
      final depths = <String>[];
      final client = MockClient((req) async {
        depths.add(req.headers['Depth'] ?? '');
        if (req.headers['Depth'] == '0') {
          return http.Response('Method Not Allowed', 405);
        }
        return http.Response(
          '<?xml version="1.0" encoding="utf-8"?><D:multistatus xmlns:D="DAV:"><D:response><D:href>/root/</D:href></D:response></D:multistatus>',
          207,
        );
      });

      final adapter = WebDavVfsAdapter(
        config: baseConfig,
        credentials: creds,
        httpClient: client,
      );

      expect((await adapter.testConnection()).isOk, isTrue);
      expect(depths, <String>['0', '1']);
    });

    test('testConnection times out cleanly with localized error', () async {
      final client = MockClient((req) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('late', 207);
      });

      final adapter = WebDavVfsAdapter(
        config: baseConfig,
        credentials: creds,
        httpClient: client,
        requestTimeout: const Duration(milliseconds: 40),
      );

      final res = await adapter.testConnection();
      expect(res.isErr, isTrue);
      expect(res.errorOrNull?.code, EchoErrorCode.networkError);
      expect(res.errorOrNull?.message, contains('超时'));
    });
  });
}
