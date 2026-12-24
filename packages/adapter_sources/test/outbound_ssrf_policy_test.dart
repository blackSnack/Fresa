import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  const blockedUrls = <String>[
    'http://127.0.0.1/media.mp4',
    'http://127.0.0.1:8080/feed.xml',
    'http://localhost/feed.xml',
    'http://sub.localhost/feed.xml',
    'http://service.local/media.mp4',
    'http://metadata.google.internal/computeMetadata/v1/',
    'http://10.0.0.1/secret.mp4',
    'http://172.16.0.1/secret.mp4',
    'http://192.168.1.10/secret.mp4',
    'http://169.254.169.254/latest/meta-data/',
    'http://100.64.0.1/secret.mp4',
    'http://[::1]/secret.mp4',
    'http://[::ffff:127.0.0.1]/secret.mp4',
    'http://[fc00::1]/secret.mp4',
    'http://[fe80::1]/secret.mp4',
  ];

  group('OutboundUrlPolicy enforcement across adapter_sources', () {
    test('HttpStreamUrlValidator blocks private/loopback URLs by default',
        () async {
      var httpCalls = 0;
      final client = MockClient((_) async {
        httpCalls++;
        return http.Response('unexpected', 200);
      });
      final validator = HttpStreamUrlValidator(httpClient: client);

      for (final url in blockedUrls) {
        final res = await validator.validate(url);
        expect(res.isErr, isTrue, reason: 'Expected SSRF block for $url');
        expect(
          res.errorOrNull?.code,
          EchoErrorCode.permissionDenied,
          reason: 'Expected permissionDenied for $url',
        );
      }
      expect(httpCalls, 0);
    });

    test(
        'HttpStreamUrlValidator blocks redirects and DNS rebinding to restricted hosts',
        () async {
      final requested = <String>[];
      final redirectClient = MockClient((req) async {
        requested.add(req.url.toString());
        if (req.url.host == 'cdn.example.com') {
          return http.Response(
            '',
            302,
            headers: const <String, String>{
              'location': 'http://169.254.169.254/latest/meta-data/',
            },
          );
        }
        return http.Response('must-not-reach', 200);
      });

      final redirectValidator = HttpStreamUrlValidator(
        httpClient: redirectClient,
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('93.184.216.34')],
      );
      final redirectRes = await redirectValidator.validate(
        'https://cdn.example.com/start.mp4',
      );
      expect(redirectRes.errorOrNull?.code, EchoErrorCode.permissionDenied);
      expect(requested, <String>['https://cdn.example.com/start.mp4']);

      var dnsHttpCalls = 0;
      final rebindValidator = HttpStreamUrlValidator(
        httpClient: MockClient((_) async {
          dnsHttpCalls++;
          return http.Response('must-not-reach', 200);
        }),
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('10.0.0.8')],
      );
      final rebindRes = await rebindValidator.validate(
        'https://rebind.example.com/video.mp4',
      );
      expect(rebindRes.errorOrNull?.code, EchoErrorCode.permissionDenied);
      expect(dnsHttpCalls, 0);
    });

    test(
        'HttpStreamUrlValidator also enforces SSRF on GET Range redirect fallback',
        () async {
      final requested = <String>[];
      final client = MockClient((req) async {
        requested.add('${req.method} ${req.url}');
        if (req.method == 'HEAD') {
          return http.Response('no head', 405);
        }
        if (req.url.host == 'cdn.example.com') {
          return http.Response(
            '',
            302,
            headers: const <String, String>{
              'location': 'http://127.0.0.1:9000/internal.mp4',
            },
          );
        }
        return http.Response('must-not-reach', 200);
      });
      final validator = HttpStreamUrlValidator(
        httpClient: client,
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('93.184.216.34')],
      );
      final res = await validator.validate('https://cdn.example.com/clip.mp4');
      expect(res.errorOrNull?.code, EchoErrorCode.permissionDenied);
      expect(requested, <String>[
        'HEAD https://cdn.example.com/clip.mp4',
        'GET https://cdn.example.com/clip.mp4',
      ]);
    });

    test('HttpRssFeedClient blocks private URLs, redirects, and DNS rebinding by default',
        () async {
      var httpCalls = 0;
      final client = MockClient((_) async {
        httpCalls++;
        return http.Response('unexpected', 200);
      });
      final rssClient = HttpRssFeedClient(httpClient: client);

      for (final url in blockedUrls) {
        final res = await rssClient.fetchFeed(url);
        expect(res.isErr, isTrue, reason: 'Expected RSS SSRF block for $url');
        expect(res.errorOrNull?.code, EchoErrorCode.permissionDenied);
      }
      expect(httpCalls, 0);

      final redirectRequested = <String>[];
      final redirectRss = HttpRssFeedClient(
        httpClient: MockClient((req) async {
          redirectRequested.add(req.url.toString());
          return http.Response(
            '',
            302,
            headers: const <String, String>{
              'location': 'http://192.168.1.50/private.xml',
            },
          );
        }),
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('93.184.216.34')],
      );
      final redirectRes =
          await redirectRss.fetchFeed('https://pod.example.com/feed.xml');
      expect(redirectRes.errorOrNull?.code, EchoErrorCode.permissionDenied);
      expect(redirectRequested, <String>['https://pod.example.com/feed.xml']);

      var rebindCalls = 0;
      final rebindRss = HttpRssFeedClient(
        httpClient: MockClient((_) async {
          rebindCalls++;
          return http.Response('nope', 200);
        }),
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('127.0.0.1')],
      );
      final rebindRes =
          await rebindRss.fetchFeed('https://rebind-pod.example.com/feed.xml');
      expect(rebindRes.errorOrNull?.code, EchoErrorCode.permissionDenied);
      expect(rebindCalls, 0);
    });

    test(
        'WebDavVfsAdapter blocks private hosts when allowPrivateNetwork is false and blocks cross-origin credential redirects',
        () async {
      var blockedCalls = 0;
      final strictAdapter = WebDavVfsAdapter(
        config: const VfsConnectionConfig(
          id: 'dav-strict',
          protocol: VfsProtocol.webdav,
          name: 'Strict DAV',
          endpointUrl: 'http://127.0.0.1:8080/dav',
          updatedAt: 0,
        ),
        allowPrivateNetwork: false,
        httpClient: MockClient((_) async {
          blockedCalls++;
          return http.Response('nope', 207);
        }),
      );
      final strictRes = await strictAdapter.testConnection();
      expect(strictRes.errorOrNull?.code, EchoErrorCode.permissionDenied);
      expect(blockedCalls, 0);

      final crossOriginCalls = <String>[];
      final redirectAdapter = WebDavVfsAdapter(
        config: const VfsConnectionConfig(
          id: 'dav-redir',
          protocol: VfsProtocol.webdav,
          name: 'Redir DAV',
          endpointUrl: 'https://dav.example.com/root',
          updatedAt: 0,
          hasCredentials: true,
        ),
        credentials: const VfsCredentials(username: 'alice', password: 'pw'),
        allowPrivateNetwork: false,
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('93.184.216.34')],
        httpClient: MockClient((req) async {
          crossOriginCalls.add(req.url.toString());
          return http.Response(
            '',
            302,
            headers: const <String, String>{
              'location': 'https://evil.example.org/steal',
            },
          );
        }),
      );
      final redirRes = await redirectAdapter.testConnection();
      expect(redirRes.errorOrNull?.code, EchoErrorCode.authFailed);
      expect(crossOriginCalls, <String>['https://dav.example.com/root/']);
    });

    test('RssFeedParser parses RSS 2.0 and Atom 1.0 and ignores non-http enclosures',
        () {
      const rssXml = '''<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>Echo Daily English</title>
    <itunes:image href="https://pod.example.com/cover.jpg" />
    <item>
      <title>Blocked local enclosure</title>
      <enclosure url="file:///etc/passwd" type="audio/mpeg" />
    </item>
    <item>
      <title>Ep 2 - Morning Coffee</title>
      <itunes:duration>03:20</itunes:duration>
      <enclosure url="/audio/ep2.mp3" type="audio/mpeg" />
    </item>
  </channel>
</rss>''';
      final rssRes = RssFeedParser.parse(
        rssXml,
        baseUri: Uri.parse('https://pod.example.com/feed.xml'),
      );
      expect(rssRes.isOk, isTrue);
      final feed = rssRes.valueOrNull!;
      expect(feed.episodes, hasLength(1));
      expect(
        feed.episodes.single.enclosureUrl,
        'https://pod.example.com/audio/ep2.mp3',
      );
      expect(feed.episodes.single.durationMs, 200000);

      const atomXml = '''<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom">
  <title>Atom Cast</title>
  <entry>
    <id>atom-1</id>
    <title>Lesson One</title>
    <link rel="enclosure" type="audio/mpeg" href="https://atom.example.com/1.mp3" />
  </entry>
</feed>''';
      final atomRes = RssFeedParser.parse(
        atomXml,
        baseUri: Uri.parse('https://atom.example.com/atom.xml'),
      );
      expect(atomRes.isOk, isTrue);
      expect(
        atomRes.valueOrNull!.episodes.single.enclosureUrl,
        'https://atom.example.com/1.mp3',
      );
    });

    test('HttpStreamUrlValidator rejects invalid magic/non-media payloads', () async {
      final client = MockClient((req) async {
        return http.Response.bytes(
          utf8.encode('<html>hello</html>'),
          200,
          headers: const <String, String>{'content-type': 'text/html'},
        );
      });
      final validator = HttpStreamUrlValidator(
        httpClient: client,
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('93.184.216.34')],
      );
      final res = await validator.validate('https://example.com/page');
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
    });

    test('HttpRssFeedClient enforces maxFeedBytes cap', () async {
      final client = MockClient((_) async {
        return http.Response.bytes(
          Uint8List(1024),
          200,
          headers: const <String, String>{'content-type': 'application/xml'},
        );
      });
      final rss = HttpRssFeedClient(
        httpClient: client,
        maxFeedBytes: 128,
        dnsLookup: (_) async => <InternetAddress>[InternetAddress('93.184.216.34')],
      );
      final res = await rss.fetchFeed('https://pod.example.com/huge.xml');
      expect(res.errorOrNull?.code, EchoErrorCode.invalidInput);
    });
  });
}
