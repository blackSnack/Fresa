import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

import 'support/loopback_smb2_wire_fixture.dart';

String _xmlEscape(String input) => input
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

final class _LoopbackWebDavServer {
  _LoopbackWebDavServer._(this._server);

  final HttpServer _server;
  int propfindCount = 0;
  int rangeGetCount = 0;
  int authRejectCount = 0;
  int injectedDrops = 0;
  int injected503s = 0;
  final Set<int> dropSocketOnRangeNumbers = <int>{};
  final Set<int> return503OnRangeNumbers = <int>{};

  int get port => _server.port;

  Future<void> close() => _server.close(force: true);

  static Future<_LoopbackWebDavServer> start({
    required Directory rootDir,
    required String username,
    required String password,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final wrapper = _LoopbackWebDavServer._(server);
    final expectedAuth =
        'Basic ${base64Encode(utf8.encode('$username:$password'))}';

    server.listen((HttpRequest req) async {
      try {
        final auth = req.headers.value(HttpHeaders.authorizationHeader);
        if (auth != expectedAuth) {
          wrapper.authRejectCount++;
          req.response.statusCode = HttpStatus.unauthorized;
          req.response.headers
              .set('WWW-Authenticate', 'Basic realm="EchoLoopbackDAV"');
          await req.response.close();
          return;
        }

        final relSegs =
            req.uri.pathSegments.where((s) => s.isNotEmpty).toList();
        if (relSegs.any((s) => s == '..')) {
          req.response.statusCode = HttpStatus.forbidden;
          await req.response.close();
          return;
        }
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
          wrapper.propfindCount++;
          final depth = req.headers.value('depth') ?? '1';
          final entities = <FileSystemEntity>[
            type == FileSystemEntityType.directory
                ? Directory(fsPath)
                : File(fsPath),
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
              ..writeln(
                '    </d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat>',
              )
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
          if (req.method == 'GET') {
            wrapper.rangeGetCount++;
            final n = wrapper.rangeGetCount;
            if (wrapper.dropSocketOnRangeNumbers.remove(n)) {
              wrapper.injectedDrops++;
              final sock = await req.response.detachSocket(writeHeaders: false);
              sock.destroy();
              return;
            }
            if (wrapper.return503OnRangeNumbers.remove(n)) {
              wrapper.injected503s++;
              req.response.statusCode = HttpStatus.serviceUnavailable;
              await req.response.close();
              return;
            }
          }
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
        try {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
        } catch (_) {}
      }
    });
    return wrapper;
  }
}

Future<({int statusCode, Uint8List body, String? contentRange})> _httpRangeGet(
  Uri uri, {
  required int start,
  required int end,
}) async {
  final client = HttpClient()..findProxy = ((_) => 'DIRECT');
  try {
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
    final res = await req.close().timeout(const Duration(seconds: 8));
    final bytes = await res.fold<List<int>>(
      <int>[],
      (acc, chunk) => acc..addAll(chunk),
    );
    return (
      statusCode: res.statusCode,
      body: Uint8List.fromList(bytes),
      contentRange: res.headers.value(HttpHeaders.contentRangeHeader),
    );
  } finally {
    client.close(force: true);
  }
}

Future<File> _synthesizeRealMp4OrDeterministicBytes(
  Directory dir,
  String fileName,
) async {
  final target = File('${dir.path}${Platform.pathSeparator}$fileName');
  try {
    final res = await Process.run(
      'ffmpeg',
      <String>[
        '-y',
        '-v',
        'error',
        '-f',
        'lavfi',
        '-i',
        'testsrc2=size=640x360:rate=15:duration=12',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:sample_rate=48000:duration=12',
        '-c:v',
        'libx264',
        '-preset',
        'ultrafast',
        '-pix_fmt',
        'yuv420p',
        '-b:v',
        '800k',
        '-c:a',
        'aac',
        '-b:a',
        '64k',
        '-movflags',
        '+faststart',
        target.path,
      ],
    ).timeout(const Duration(seconds: 25));
    if (res.exitCode == 0 && target.existsSync() && target.lengthSync() > 64000) {
      return target;
    }
  } catch (_) {}
  // Fallback when ffmpeg is unavailable in minimal test containers.
  final fallback = Uint8List.fromList(
    List<int>.generate(512 * 1024, (i) => (i * 37 + 13) & 0xFF),
  );
  target.writeAsBytesSync(fallback, flush: true);
  return target;
}

// --- Minimal FFI binding for optional native libmpv-2.dll Windows playback test ---
final class _MpvEvent extends Struct {
  @Int32()
  external int eventId;

  @Int32()
  external int error;

  @Uint64()
  external int replyUserdata;

  external Pointer<Void> data;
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
typedef _MpvGetDoubleNative = Int32 Function(
  Pointer<Void>,
  Pointer<Uint8>,
  Int32,
  Pointer<Double>,
);
typedef _MpvGetDoubleDart = int Function(
  Pointer<Void>,
  Pointer<Uint8>,
  int,
  Pointer<Double>,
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

String? _locateLibmpv() {
  if (!Platform.isWindows) return null;
  final env = Platform.environment['LIBMPV_PATH'];
  if (env != null && env.isNotEmpty && File(env).existsSync()) {
    return env;
  }
  final candidates = <String>[
    '${Directory.current.path}/../../apps/echo_app/build/windows/x64/libmpv/libmpv-2.dll',
    '${Directory.current.path}/../../apps/echo_app/build/windows/x64/runner/Release/libmpv-2.dll',
  ];
  for (final p in candidates) {
    if (File(p).existsSync()) return p;
  }
  return null;
}

Future<({double durationSec, double maxTimePosSec, List<double> cyclePositions})>
    _runRealLibmpvRebindCycles({
  required String dllPath,
  required LocalVfsStreamProxy proxy,
  required Uri initialUri,
  required int cycles,
}) async {
  final lib = DynamicLibrary.open(dllPath);
  final create = lib.lookupFunction<_MpvCreateNative, _MpvCreateDart>('mpv_create');
  final init = lib.lookupFunction<_MpvInitNative, _MpvInitDart>('mpv_initialize');
  final setOpt = lib.lookupFunction<_MpvSetStrNative, _MpvSetStrDart>(
    'mpv_set_option_string',
  );
  final setProp = lib.lookupFunction<_MpvSetStrNative, _MpvSetStrDart>(
    'mpv_set_property_string',
  );
  final cmd = lib.lookupFunction<_MpvCommandNative, _MpvCommandDart>('mpv_command');
  final getProp = lib.lookupFunction<_MpvGetDoubleNative, _MpvGetDoubleDart>(
    'mpv_get_property',
  );
  final waitEv = lib.lookupFunction<_MpvWaitEventNative, _MpvWaitEventDart>(
    'mpv_wait_event',
  );
  final destroy = lib.lookupFunction<_MpvDestroyNative, _MpvDestroyDart>(
    'mpv_terminate_destroy',
  );
  final malloc = DynamicLibrary.open('msvcrt.dll')
      .lookupFunction<_MallocNative, _MallocDart>('malloc');
  final free = DynamicLibrary.open('msvcrt.dll')
      .lookupFunction<_FreeNative, _FreeDart>('free');

  final ptrs = <Pointer<Void>>[];
  Pointer<Uint8> cstr(String s) {
    final bytes = utf8.encode(s);
    final ptr = malloc(bytes.length + 1).cast<Uint8>();
    ptrs.add(ptr.cast<Void>());
    ptr.asTypedList(bytes.length + 1)
      ..setRange(0, bytes.length, bytes)
      ..[bytes.length] = 0;
    return ptr;
  }

  Pointer<Pointer<Uint8>> carray(List<String> values) {
    final ptr = malloc((values.length + 1) * sizeOf<Pointer<Uint8>>())
        .cast<Pointer<Uint8>>();
    ptrs.add(ptr.cast<Void>());
    for (var i = 0; i < values.length; i++) {
      ptr[i] = cstr(values[i]);
    }
    ptr[values.length] = Pointer<Uint8>.fromAddress(0);
    return ptr;
  }

  final outDouble = malloc(sizeOf<Double>()).cast<Double>();
  ptrs.add(outDouble.cast<Void>());

  double readDoubleProp(Pointer<Void> h, String name) {
    const mpvFormatDouble = 5;
    outDouble.value = -1.0;
    final rc = getProp(h, cstr(name), mpvFormatDouble, outDouble);
    return rc == 0 ? outDouble.value : -1.0;
  }

  final handle = create();
  var durationSec = -1.0;
  var maxPos = 0.0;
  final cyclePositions = <double>[];
  var currentUri = initialUri;

  try {
    setOpt(handle, cstr('vo'), cstr('null'));
    setOpt(handle, cstr('ao'), cstr('null'));
    setOpt(handle, cstr('vid'), cstr('auto'));
    setOpt(handle, cstr('aid'), cstr('auto'));
    setOpt(handle, cstr('cache'), cstr('yes'));
    setOpt(handle, cstr('demuxer-max-bytes'), cstr('8MiB'));
    expect(init(handle), 0);

    Future<double> waitForAdvance(double targetMinSec) async {
      final deadline = DateTime.now().add(const Duration(seconds: 8));
      var latest = -1.0;
      while (DateTime.now().isBefore(deadline)) {
        // Yield to Dart event loop so LocalVfsStreamProxy + loopback servers run!
        await Future<void>.delayed(const Duration(milliseconds: 25));
        for (var i = 0; i < 8; i++) {
          final ev = waitEv(handle, 0.0).ref;
          if (ev.eventId == 0) break;
        }
        final dur = readDoubleProp(handle, 'duration');
        if (dur > durationSec) durationSec = dur;
        final pos = readDoubleProp(handle, 'time-pos');
        if (pos > latest) latest = pos;
        if (pos > maxPos) maxPos = pos;
        if (pos >= targetMinSec) return pos;
      }
      return latest;
    }

    // Initial open & advance
    expect(
      cmd(handle, carray(<String>['loadfile', currentUri.toString(), 'replace'])),
      0,
    );
    final pos0 = await waitForAdvance(0.6);
    expect(pos0, greaterThanOrEqualTo(0.6), reason: 'initial stream failed to advance');
    cyclePositions.add(pos0);

    // Repeated bg/fg proxy rebind cycles (simulating iOS loopback port reclamation)
    for (var c = 1; c <= cycles; c++) {
      expect(setProp(handle, cstr('pause'), cstr('yes')), 0);
      final savedPos = readDoubleProp(handle, 'time-pos');
      final prevPort = currentUri.port;
      final rebound = await proxy.resolveOrRebindUri(currentUri, forceRebind: true);
      expect(rebound, isNotNull);
      expect(rebound!.port, isNot(prevPort));
      currentUri = rebound;

      final startSec = (savedPos > 0 ? savedPos : c * 1.0).toStringAsFixed(2);
      expect(
        cmd(
          handle,
          carray(<String>[
            'loadfile',
            currentUri.toString(),
            'replace',
            'start=$startSec',
          ]),
        ),
        0,
      );
      expect(setProp(handle, cstr('pause'), cstr('no')), 0);
      final afterPos = await waitForAdvance(double.parse(startSec) + 0.5);
      expect(
        afterPos,
        greaterThanOrEqualTo(double.parse(startSec) + 0.5),
        reason: 'cycle $c stalled after proxy rebind (start=$startSec, got=$afterPos)',
      );
      cyclePositions.add(afterPos);
    }

    return (
      durationSec: durationSec,
      maxTimePosSec: maxPos,
      cyclePositions: cyclePositions,
    );
  } finally {
    destroy(handle);
    for (final p in ptrs) {
      free(p);
    }
  }
}

void main() {
  group('Isolated loopback synthetic SMB 2.1 wire fixture + stability E2E', () {
    test(
      'enforces NTLMv2 auth + HMAC-SHA256 signing, lists share, reads SRT & MP4 ranges, survives 10 bg/fg proxy rebinds',
      () async {
        final rootDir =
            Directory.systemTemp.createTempSync('echo_loopback_smb2_');
        addTearDown(() async {
          if (rootDir.existsSync()) await rootDir.delete(recursive: true);
        });

        final mp4File =
            await _synthesizeRealMp4OrDeterministicBytes(rootDir, 'ep01.mp4');
        final mp4Bytes = mp4File.readAsBytesSync();
        const srtContent =
            '1\n00:00:00,000 --> 00:00:03,000\nLoopback SMB2 real protocol subtitle.\n';
        File('${rootDir.path}${Platform.pathSeparator}ep01.en.srt')
            .writeAsStringSync(srtContent);

        final smbServer = await LoopbackSmb2TestServer.start(
          rootDir: rootDir,
          shareName: 'EchoTest',
          username: 'echo_user',
          password: 'echo_smb2_secret_pw',
        );
        addTearDown(smbServer.close);

        final baseConfig = VfsConnectionConfig(
          id: 'smb-loopback',
          protocol: VfsProtocol.smb,
          name: 'Isolated Loopback SMB2',
          endpointUrl: 'smb://127.0.0.1:${smbServer.port}/EchoTest',
          updatedAt: 0,
          hasCredentials: true,
        );

        // 1. Negative control: wrong NTLMv2 password -> real STATUS_LOGON_FAILURE -> authFailed.
        final badTransport = SmbConnectTransport();
        addTearDown(badTransport.dispose);
        final badAdapter = SmbVfsAdapter(
          config: baseConfig,
          credentials: const VfsCredentials(
            username: 'echo_user',
            password: 'wrong_password',
          ),
          transport: badTransport,
        );
        final badRes = await badAdapter.testConnection();
        expect(badRes.isErr, isTrue);
        expect(badRes.errorOrNull!.code, EchoErrorCode.authFailed);
        expect(smbServer.stats.sessionSetupFailCount, greaterThanOrEqualTo(1));

        // 2. Negative control: bad share name -> real STATUS_BAD_NETWORK_NAME.
        final badShareTransport = SmbConnectTransport();
        addTearDown(badShareTransport.dispose);
        final badShareAdapter = SmbVfsAdapter(
          config: VfsConnectionConfig(
            id: 'smb-bad-share',
            protocol: VfsProtocol.smb,
            name: 'Bad Share',
            endpointUrl: 'smb://127.0.0.1:${smbServer.port}/DoesNotExist',
            updatedAt: 0,
            hasCredentials: true,
          ),
          credentials: const VfsCredentials(
            username: 'echo_user',
            password: 'echo_smb2_secret_pw',
          ),
          transport: badShareTransport,
        );
        final badShareRes = await badShareAdapter.listDirectory('/');
        expect(
          badShareRes.isErr,
          isTrue,
          reason:
              'badShareRes=${badShareRes.valueOrNull} treeCount=${smbServer.stats.treeConnectCount} createCount=${smbServer.stats.createCount}',
        );

        // 3. Real authenticated SMB 2.1 session (with HMAC-SHA256 signing verified by smb_connect!).
        final transport = SmbConnectTransport();
        addTearDown(transport.dispose);
        final adapter = SmbVfsAdapter(
          config: baseConfig,
          credentials: const VfsCredentials(
            username: 'echo_user',
            password: 'echo_smb2_secret_pw',
          ),
          transport: transport,
        );

        final connRes = await adapter.testConnection();
        expect(
          connRes.isOk,
          isTrue,
          reason:
              'err=${connRes.errorOrNull} stats=(accept=${smbServer.stats.tcpAccepts}, '
              'nego=${smbServer.stats.negotiateCount}, '
              'sessOk=${smbServer.stats.sessionSetupSuccessCount}, '
              'sessFail=${smbServer.stats.sessionSetupFailCount}, '
              'tree=${smbServer.stats.treeConnectCount}, '
              'create=${smbServer.stats.createCount})',
        );
        expect(smbServer.stats.sessionSetupSuccessCount, greaterThanOrEqualTo(1));

        final listRes = await adapter.listDirectory('/');
        expect(listRes.isOk, isTrue, reason: '${listRes.errorOrNull}');
        final entries = listRes.valueOrNull!;
        expect(entries.any((e) => e.name == 'ep01.mp4'), isTrue);
        expect(entries.any((e) => e.name == 'ep01.en.srt'), isTrue);

        final srtRes = await adapter.readFileBytes('/ep01.en.srt');
        expect(srtRes.isOk, isTrue);
        expect(utf8.decode(srtRes.valueOrNull!), srtContent);

        // 4. Register on real LocalVfsStreamProxy and stress 10 bg/fg proxy rebind cycles.
        final proxy = LocalVfsStreamProxy();
        addTearDown(proxy.dispose);
        var streamUri = await proxy.register(
          adapter,
          '/ep01.mp4',
          fileName: 'ep01.mp4',
        );

        for (var cycle = 0; cycle < 10; cycle++) {
          final off = (cycle * 17389) % (mp4Bytes.length - 8192);
          final res = await _httpRangeGet(streamUri, start: off, end: off + 4095);
          expect(res.statusCode, HttpStatus.partialContent);
          expect(res.body, mp4Bytes.sublist(off, off + 4096));

          final prevPort = streamUri.port;
          final rebound =
              await proxy.resolveOrRebindUri(streamUri, forceRebind: true);
          expect(rebound, isNotNull);
          expect(rebound!.port, isNot(prevPort));
          streamUri = rebound;
        }

        // 5. Real Windows native libmpv-2.dll streaming playback across 3 bg/fg rebind cycles!
        final dllPath = _locateLibmpv();
        if (dllPath != null) {
          final mpvRes = await _runRealLibmpvRebindCycles(
            dllPath: dllPath,
            proxy: proxy,
            initialUri: streamUri,
            cycles: 3,
          );
          expect(mpvRes.durationSec, greaterThan(8.0));
          expect(mpvRes.cyclePositions.length, 4);
          // ignore: avoid_print
          print(
            '[SMB2_REAL_LIBMPV] PASS dur=${mpvRes.durationSec.toStringAsFixed(2)}s '
            'cycles=${mpvRes.cyclePositions.map((p) => p.toStringAsFixed(2)).toList()} '
            'smbReads=${smbServer.stats.readCount} smbBytes=${smbServer.stats.bytesServed} '
            'tcpAccepts=${smbServer.stats.tcpAccepts}',
          );
        }
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'fault-injection repro: mid-stream SMB2 TCP reset during SMB2_READ exposes dead-socket hang & unhandled StreamSink error unless fixed',
      () async {
        final rootDir =
            Directory.systemTemp.createTempSync('echo_loopback_smb2_drop_');
        addTearDown(() async {
          if (rootDir.existsSync()) await rootDir.delete(recursive: true);
        });
        final payload = Uint8List.fromList(
          List<int>.generate(128 * 1024, (i) => (i * 29 + 7) & 0xFF),
        );
        File('${rootDir.path}${Platform.pathSeparator}drop.mp4')
            .writeAsBytesSync(payload, flush: true);

        final smbServer = await LoopbackSmb2TestServer.start(
          rootDir: rootDir,
          shareName: 'EchoTest',
          username: 'echo_user',
          password: 'echo_smb2_secret_pw',
        );
        addTearDown(smbServer.close);

        final transport = SmbConnectTransport();
        addTearDown(transport.dispose);
        final adapter = SmbVfsAdapter(
          config: VfsConnectionConfig(
            id: 'smb-drop',
            protocol: VfsProtocol.smb,
            name: 'Drop SMB2',
            endpointUrl: 'smb://127.0.0.1:${smbServer.port}/EchoTest',
            updatedAt: 0,
            hasCredentials: true,
          ),
          credentials: const VfsCredentials(
            username: 'echo_user',
            password: 'echo_smb2_secret_pw',
          ),
          transport: transport,
        );
        final proxy = LocalVfsStreamProxy();
        addTearDown(proxy.dispose);
        final streamUri = await proxy.register(
          adapter,
          '/drop.mp4',
          fileName: 'drop.mp4',
        );

        // Warm up the pooled SMB2 session with an initial range read.
        final warm = await _httpRangeGet(streamUri, start: 0, end: 4095);
        expect(warm.statusCode, HttpStatus.partialContent);
        expect(warm.body, payload.sublist(0, 4096));

        // Read past SmbRandomAccessFile's 64KB internal read-ahead buffer so a
        // real SMB2_READ hits the wire, then destroy the server TCP socket mid-read.
        final acceptsBeforeDrop = smbServer.stats.tcpAccepts;
        smbServer.dropSocketOnReadNumbers.add(smbServer.stats.readCount + 1);
        final sw = Stopwatch()..start();
        final afterDrop = await _httpRangeGet(streamUri, start: 80000, end: 84095);
        sw.stop();
        expect(smbServer.stats.injectedSocketDrops, 1);
        if (afterDrop.statusCode == HttpStatus.partialContent &&
            afterDrop.body.length == 4096) {
          expect(afterDrop.body, payload.sublist(80000, 84096));
        } else {
          final recovery =
              await _httpRangeGet(streamUri, start: 80000, end: 84095);
          expect(recovery.statusCode, HttpStatus.partialContent);
          expect(recovery.body, payload.sublist(80000, 84096));
        }
        expect(smbServer.stats.tcpAccepts, greaterThan(acceptsBeforeDrop));
        expect(
          sw.elapsedMilliseconds,
          lessThan(5000),
          reason: 'dead-socket SMB2_READ recovery stalled for ${sw.elapsedMilliseconds}ms',
        );

        // Also verify partial/truncated SMB2_READ packet EOF recovery without stall or unhandled error.
        final acceptsBeforeTrunc = smbServer.stats.tcpAccepts;
        smbServer.truncatePacketOnReadNumbers.add(smbServer.stats.readCount + 1);
        final truncSw = Stopwatch()..start();
        final truncRes = await _httpRangeGet(streamUri, start: 80000, end: 84095);
        truncSw.stop();
        expect(smbServer.stats.injectedTruncatedPackets, 1);
        if (truncRes.statusCode == HttpStatus.partialContent &&
            truncRes.body.length == 4096) {
          expect(truncRes.body, payload.sublist(80000, 84096));
        } else {
          final truncRecover =
              await _httpRangeGet(streamUri, start: 80000, end: 84095);
          expect(truncRecover.statusCode, HttpStatus.partialContent);
          expect(truncRecover.body, payload.sublist(80000, 84096));
        }
        expect(smbServer.stats.tcpAccepts, greaterThan(acceptsBeforeTrunc));
        expect(truncSw.elapsedMilliseconds, lessThan(5000));

        // Also verify STATUS_USER_SESSION_DELETED (0xC0000203) mid-stream recovery.
        smbServer.sessionDeletedOnReadNumbers.add(smbServer.stats.readCount + 1);
        final sessRes = await _httpRangeGet(streamUri, start: 16384, end: 20479);
        expect(smbServer.stats.injectedStatusErrors, 1);
        if (sessRes.statusCode == HttpStatus.partialContent &&
            sessRes.body.length == 4096) {
          expect(sessRes.body, payload.sublist(16384, 20480));
        } else {
          final sessRecover =
              await _httpRangeGet(streamUri, start: 16384, end: 20479);
          expect(sessRecover.statusCode, HttpStatus.partialContent);
          expect(sessRecover.body, payload.sublist(16384, 20480));
        }

        // Parallel concurrent range requests across a mid-stream TCP drop recover cleanly.
        smbServer.dropSocketOnReadNumbers.add(smbServer.stats.readCount + 1);
        final parallelRes = await Future.wait(<Future<({int statusCode, Uint8List body, String? contentRange})>>[
          _httpRangeGet(streamUri, start: 96000, end: 100095),
          _httpRangeGet(streamUri, start: 104000, end: 108095),
        ]);
        for (var i = 0; i < parallelRes.length; i++) {
          final start = i == 0 ? 96000 : 104000;
          final r = parallelRes[i];
          if (r.statusCode == HttpStatus.partialContent && r.body.length == 4096) {
            expect(r.body, payload.sublist(start, start + 4096));
          } else {
            final retry = await _httpRangeGet(streamUri, start: start, end: start + 4095);
            expect(retry.statusCode, HttpStatus.partialContent);
            expect(retry.body, payload.sublist(start, start + 4096));
          }
        }
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );
  });

  group('Isolated loopback synthetic WebDAV fixture + stability E2E', () {
    test(
      'enforces Basic Auth + PROPFIND + 206 Range, survives 10 bg/fg proxy rebinds, mid-stream HTTP socket drop & 503 recovery',
      () async {
        final rootDir =
            Directory.systemTemp.createTempSync('echo_loopback_webdav_');
        addTearDown(() async {
          if (rootDir.existsSync()) await rootDir.delete(recursive: true);
        });

        final mp4File =
            await _synthesizeRealMp4OrDeterministicBytes(rootDir, 'ep02.mp4');
        final mp4Bytes = mp4File.readAsBytesSync();
        const srtContent =
            '1\n00:00:00,000 --> 00:00:03,000\nLoopback WebDAV real protocol subtitle.\n';
        File('${rootDir.path}${Platform.pathSeparator}ep02.en.srt')
            .writeAsStringSync(srtContent);

        final davServer = await _LoopbackWebDavServer.start(
          rootDir: rootDir,
          username: 'dav_user',
          password: 'dav_secret_pw',
        );
        addTearDown(davServer.close);

        final config = VfsConnectionConfig(
          id: 'dav-loopback',
          protocol: VfsProtocol.webdav,
          name: 'Isolated Loopback WebDAV',
          endpointUrl: 'http://127.0.0.1:${davServer.port}',
          updatedAt: 0,
          hasCredentials: true,
        );

        // 1. Negative control: wrong credentials -> 401 -> authFailed.
        final badAdapter = WebDavVfsAdapter(
          config: config,
          credentials: const VfsCredentials(
            username: 'dav_user',
            password: 'bad',
          ),
        );
        addTearDown(badAdapter.dispose);
        expect(
          (await badAdapter.testConnection()).errorOrNull?.code,
          EchoErrorCode.authFailed,
        );
        expect(davServer.authRejectCount, greaterThanOrEqualTo(1));

        // 2. Real PROPFIND + SRT + LocalVfsStreamProxy 10-cycle rebind stress.
        final adapter = WebDavVfsAdapter(
          config: config,
          credentials: const VfsCredentials(
            username: 'dav_user',
            password: 'dav_secret_pw',
          ),
        );
        addTearDown(adapter.dispose);
        final davConnRes = await adapter.testConnection();
        expect(davConnRes.isOk, isTrue, reason: '${davConnRes.errorOrNull}');
        final listRes = await adapter.listDirectory('/');
        expect(listRes.isOk, isTrue);
        expect(listRes.valueOrNull!.any((e) => e.name == 'ep02.mp4'), isTrue);
        expect(
          utf8.decode((await adapter.readFileBytes('/ep02.en.srt')).valueOrNull!),
          srtContent,
        );

        final proxy = LocalVfsStreamProxy();
        addTearDown(proxy.dispose);
        var streamUri = await proxy.register(
          adapter,
          '/ep02.mp4',
          fileName: 'ep02.mp4',
        );

        for (var cycle = 0; cycle < 10; cycle++) {
          final off = (cycle * 19137) % (mp4Bytes.length - 8192);
          final res = await _httpRangeGet(streamUri, start: off, end: off + 4095);
          expect(res.statusCode, HttpStatus.partialContent);
          expect(res.body, mp4Bytes.sublist(off, off + 4096));

          final prevPort = streamUri.port;
          final rebound =
              await proxy.resolveOrRebindUri(streamUri, forceRebind: true);
          expect(rebound, isNotNull);
          expect(rebound!.port, isNot(prevPort));
          streamUri = rebound;
        }

        // 3. Fault injection: mid-stream HTTP socket drop + 503 transient -> immediate recovery.
        davServer.dropSocketOnRangeNumbers.add(davServer.rangeGetCount + 1);
        final dropRes = await _httpRangeGet(streamUri, start: 8192, end: 12287);
        expect(davServer.injectedDrops, 1);
        expect(dropRes.statusCode, isNot(HttpStatus.partialContent));
        final recoverDrop =
            await _httpRangeGet(streamUri, start: 8192, end: 12287);
        expect(recoverDrop.statusCode, HttpStatus.partialContent);
        expect(recoverDrop.body, mp4Bytes.sublist(8192, 12288));

        davServer.return503OnRangeNumbers.add(davServer.rangeGetCount + 1);
        final s503Res = await _httpRangeGet(streamUri, start: 16384, end: 20479);
        expect(davServer.injected503s, 1);
        expect(s503Res.statusCode, isNot(HttpStatus.partialContent));
        final recover503 =
            await _httpRangeGet(streamUri, start: 16384, end: 20479);
        expect(recover503.statusCode, HttpStatus.partialContent);
        expect(recover503.body, mp4Bytes.sublist(16384, 20480));

        // 4. Real Windows native libmpv-2.dll streaming playback across 3 bg/fg rebind cycles!
        final dllPath = _locateLibmpv();
        if (dllPath != null) {
          final mpvRes = await _runRealLibmpvRebindCycles(
            dllPath: dllPath,
            proxy: proxy,
            initialUri: streamUri,
            cycles: 3,
          );
          expect(mpvRes.durationSec, greaterThan(8.0));
          expect(mpvRes.cyclePositions.length, 4);
          // ignore: avoid_print
          print(
            '[WEBDAV_REAL_LIBMPV] PASS dur=${mpvRes.durationSec.toStringAsFixed(2)}s '
            'cycles=${mpvRes.cyclePositions.map((p) => p.toStringAsFixed(2)).toList()} '
            'propfinds=${davServer.propfindCount} rangeGets=${davServer.rangeGetCount}',
          );
        }
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });
}
