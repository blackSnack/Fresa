import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:test/test.dart';

String _xmlEscape(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

Future<HttpServer> _startRealWebDavServer({
  required Directory rootDir,
  required String username,
  required String password,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final expectedAuth = 'Basic ${base64Encode(utf8.encode('$username:$password'))}';

  server.listen((HttpRequest req) async {
    try {
      final auth = req.headers.value(HttpHeaders.authorizationHeader);
      if (auth != expectedAuth) {
        req.response.statusCode = HttpStatus.unauthorized;
        req.response.headers.set('WWW-Authenticate', 'Basic realm="EchoTestDAV"');
        await req.response.close();
        return;
      }

      final relSegs = req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
      final sep = Platform.pathSeparator;
      final fsPath = relSegs.isEmpty
          ? rootDir.path
          : '${rootDir.path}$sep${relSegs.join(sep)}';

      final type = FileSystemEntity.typeSync(fsPath);
      if (type == FileSystemEntityType.notFound) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      if (req.method == 'PROPFIND') {
        final depth = req.headers.value('depth') ?? '1';
        final entities = <FileSystemEntity>[
          type == FileSystemEntityType.directory ? Directory(fsPath) : File(fsPath),
        ];
        if (type == FileSystemEntityType.directory && depth != '0') {
          entities.addAll(Directory(fsPath).listSync(followLinks: false));
        }

        final buf = StringBuffer()
          ..writeln('<?xml version="1.0" encoding="utf-8"?>')
          ..writeln('<d:multistatus xmlns:d="DAV:">');
        for (final entity in entities) {
          final isDir = entity is Directory;
          final rel = entity.path
              .substring(rootDir.path.length)
              .replaceAll('\\', '/');
          final parts = rel.split('/').where((s) => s.isNotEmpty).toList();
          final href = parts.isEmpty
              ? '/'
              : '/${parts.map(Uri.encodeComponent).join('/')}${isDir ? '/' : ''}';
          final len = isDir ? 0 : (entity as File).lengthSync();
          buf
            ..writeln('  <d:response>')
            ..writeln('    <d:href>${_xmlEscape(href)}</d:href>')
            ..writeln('    <d:propstat><d:prop>')
            ..writeln(
              isDir
                  ? '      <d:resourcetype><d:collection/></d:resourcetype>'
                  : '      <d:resourcetype/>',
            )
            ..writeln('      <d:getcontentlength>$len</d:getcontentlength>')
            ..writeln('    </d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>')
            ..writeln('  </d:response>');
        }
        buf.writeln('</d:multistatus>');

        req.response.statusCode = 207;
        req.response.headers.contentType =
            ContentType('application', 'xml', charset: 'utf-8');
        req.response.write(buf.toString());
        await req.response.close();
        return;
      }

      if (type == FileSystemEntityType.file &&
          (req.method == 'GET' || req.method == 'HEAD')) {
        final file = File(fsPath);
        final total = file.lengthSync();
        req.response.headers.set('Accept-Ranges', 'bytes');
        final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
        if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
          final spec = rangeHeader.substring('bytes='.length).split('-');
          final start = int.parse(spec[0]);
          final end = spec.length > 1 && spec[1].isNotEmpty
              ? int.parse(spec[1]).clamp(start, total - 1)
              : total - 1;
          final len = end - start + 1;
          req.response.statusCode = HttpStatus.partialContent;
          req.response.headers.set(
            HttpHeaders.contentRangeHeader,
            'bytes $start-$end/$total',
          );
          req.response.contentLength = len;
          if (req.method == 'GET') {
            await req.response.addStream(file.openRead(start, end + 1));
          }
          await req.response.close();
          return;
        }
        req.response.statusCode = HttpStatus.ok;
        req.response.contentLength = total;
        if (req.method == 'GET') {
          await req.response.addStream(file.openRead());
        }
        await req.response.close();
        return;
      }

      req.response.statusCode = HttpStatus.methodNotAllowed;
      await req.response.close();
    } catch (_) {
      req.response.statusCode = HttpStatus.internalServerError;
      await req.response.close();
    }
  });
  return server;
}

void main() {
  group('Live authenticated WebDAV server E2E (#15)', () {
    test(
      'rejects bad credentials, lists directory, streams byte ranges, and downloads real SRT',
      () async {
        final videoTestDir = Directory(r'H:\video-test');
        late Directory rootDir;
        late bool cleanup;
        late String videoFileName;
        late String srtFileName;

        if (videoTestDir.existsSync() &&
            File(r'H:\video-test\Understand FAST English in 2027 [480p].mp4')
                .existsSync()) {
          rootDir = videoTestDir;
          cleanup = false;
          videoFileName = 'Understand FAST English in 2027 [480p].mp4';
          srtFileName = 'Understand FAST English in 2027 [480p].en.srt';
        } else {
          rootDir = Directory.systemTemp.createTempSync('echo_live_dav_');
          cleanup = true;
          videoFileName = 'sample.mp4';
          srtFileName = 'sample.en.srt';
          File('${rootDir.path}${Platform.pathSeparator}$videoFileName')
              .writeAsBytesSync(Uint8List.fromList(List<int>.generate(2048, (i) => i % 251)));
          File('${rootDir.path}${Platform.pathSeparator}$srtFileName')
              .writeAsStringSync('1\n00:00:00,000 --> 00:00:02,000\nHello WebDAV.\n');
        }
        addTearDown(() {
          if (cleanup && rootDir.existsSync()) rootDir.deleteSync(recursive: true);
        });

        final server = await _startRealWebDavServer(
          rootDir: rootDir,
          username: 'echo_user',
          password: 'echo_secret_pw',
        );
        addTearDown(() => server.close(force: true));

        final baseUrl = 'http://127.0.0.1:${server.port}';
        final config = VfsConnectionConfig(
          id: 'dav-live',
          protocol: VfsProtocol.webdav,
          name: 'Local WebDAV',
          endpointUrl: baseUrl,
          updatedAt: 0,
          hasCredentials: true,
        );

        final badAdapter = WebDavVfsAdapter(
          config: config,
          credentials: const VfsCredentials(username: 'echo_user', password: 'wrong'),
        );
        addTearDown(badAdapter.dispose);
        final badRes = await badAdapter.testConnection();
        expect(badRes.isErr, isTrue);
        expect(badRes.errorOrNull!.code, EchoErrorCode.authFailed);

        final goodAdapter = WebDavVfsAdapter(
          config: config,
          credentials: const VfsCredentials(
            username: 'echo_user',
            password: 'echo_secret_pw',
          ),
        );
        addTearDown(goodAdapter.dispose);
        expect((await goodAdapter.testConnection()).isOk, isTrue);

        final listRes = await goodAdapter.listDirectory('/');
        expect(listRes.isOk, isTrue);
        final entries = listRes.valueOrNull!;
        expect(entries.any((e) => e.name == videoFileName), isTrue);
        expect(entries.any((e) => e.name == srtFileName), isTrue);

        // Verify byte-range streaming matches real disk bytes both at offset 0 and mid-file.
        final diskFile = File('${rootDir.path}${Platform.pathSeparator}$videoFileName');
        final diskLen = diskFile.lengthSync();
        final headerSlice = await goodAdapter.readRange(
          '/$videoFileName',
          offset: 0,
          length: 64,
        );
        expect(headerSlice.isOk, isTrue);
        final expectedHeader = await diskFile.openRead(0, 64).fold<List<int>>(
          <int>[],
          (acc, chunk) => acc..addAll(chunk),
        );
        expect(headerSlice.valueOrNull!.bytes, expectedHeader);
        expect(headerSlice.valueOrNull!.totalSize, diskLen);

        final midOffset = diskLen > 2 * 1024 * 1024 ? 1024 * 1024 : 256;
        final midSlice = await goodAdapter.readRange(
          '/$videoFileName',
          offset: midOffset,
          length: 512,
        );
        expect(midSlice.isOk, isTrue);
        final expectedMid = await diskFile
            .openRead(midOffset, midOffset + 512)
            .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk));
        expect(midSlice.valueOrNull!.bytes, expectedMid);

        // Verify full sidecar SRT download matches disk bytes.
        final srtBytesRes = await goodAdapter.readFileBytes('/$srtFileName');
        expect(srtBytesRes.isOk, isTrue);
        final expectedSrt =
            File('${rootDir.path}${Platform.pathSeparator}$srtFileName')
                .readAsBytesSync();
        expect(srtBytesRes.valueOrNull!, expectedSrt);
      },
    );
  });
}
