import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/platform_audio_extractor.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// Standalone long-media (1h / 2h) sparse multi-anchor E2E test for #263.
///
/// Serves the generated MKV (`tool/fixtures/build_long_sparse_fixture.py`) over
/// an in-process HTTP Range loopback server with simulated network RTT
/// (default `15ms`) and live traffic counters (`rangeRequests`, `bytesServed`),
/// without buffering the full file in memory.
///
/// Contract guarantees:
/// 1. All 4 measured cold E2E shift cases (`1h`: `+3600/-14200ms`;
///    `2h`: `+12500/-18000ms`) execute through the real
///    `SubtitleTrackManagerSheet` tap -> controller -> real
///    `PlatformAudioEnvelopeExtractor` -> `autoAlignTrackWithAudio` ->
///    adaptive Pass-2 (no duplicated retry logic in the test harness).
/// 2. Each cold E2E case uses its own fresh empty VAD cache and plans probe
///    windows strictly from the user's **shifted** subtitle track.
/// 3. Tracks real HTTP Range request counts, bytes served, selected native
///    track telemetry (`align_sparse_win`), and `#153` snapshot write-back.
/// 4. Negative controls (wrong-episode, pure-noise wrong track) run through the
///    real sheet and prove errors never overwrite the existing `#153` snapshot.
/// 5. Includes BOTH:
///    - A **real native in-flight cancel** test cancelled when the first HTTP
///      Range request arrives from native `libmpv` (not pre-cancel).
///    - A separately labeled **injected cancel / media-switch UI control**
///      validating deterministic widget late-write isolation.
///
/// Does NOT touch shared CI workflows or `smb_align_and_proxy_e2e_test.dart`.
const String _mkv1hPath = String.fromEnvironment('ECHO_263_1H_MKV');
const String _manifest1hPath = String.fromEnvironment('ECHO_263_1H_MANIFEST');
const String _mkv1hUrl = String.fromEnvironment('ECHO_263_1H_MKV_URL');
const String _manifest1hUrl = String.fromEnvironment('ECHO_263_1H_MANIFEST_URL');
const String _mkv2hPath = String.fromEnvironment('ECHO_263_2H_MKV');
const String _manifest2hPath = String.fromEnvironment('ECHO_263_2H_MANIFEST');
const String _mkv2hUrl = String.fromEnvironment('ECHO_263_2H_MKV_URL');
const String _manifest2hUrl = String.fromEnvironment('ECHO_263_2H_MANIFEST_URL');
const int _rttMs = int.fromEnvironment('ECHO_263_RTT_MS', defaultValue: 15);

Future<Map<String, dynamic>> _fetchJsonManifest(String url) async {
  const maxManifestBytes = 2 * 1024 * 1024;
  final client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 6);
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close().timeout(const Duration(seconds: 15));
    expect(
      res.statusCode,
      equals(HttpStatus.ok),
      reason: 'Manifest HTTP status failed: ${res.statusCode} for $url',
    );
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      if (builder.length + chunk.length > maxManifestBytes) {
        fail('Manifest exceeded ${maxManifestBytes}B limit for $url');
      }
      builder.add(chunk);
    }
    final body = utf8.decode(builder.takeBytes());
    expect(body.trim(), isNotEmpty, reason: 'Empty manifest from $url');
    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

void _validateManifestFailClosed(Map<String, dynamic> manifest, String label) {
  final sha = ((manifest['sha256'] as String?) ?? '').trim().toLowerCase();
  expect(
    RegExp(r'^[0-9a-f]{64}$').hasMatch(sha),
    isTrue,
    reason: '$label manifest invalid sha256: $sha',
  );
  final size = (manifest['fileSizeBytes'] as num?)?.toInt() ?? 0;
  expect(size, greaterThan(0), reason: '$label manifest missing fileSizeBytes');
  final durMs = (manifest['durationMs'] as num?)?.toInt() ?? 0;
  expect(durMs, greaterThan(0), reason: '$label manifest missing durationMs');
  final streams = manifest['audioStreams'] as List<dynamic>? ?? const <dynamic>[];
  expect(streams, isNotEmpty, reason: '$label manifest missing audioStreams');
  final indices = streams
      .whereType<Map<String, dynamic>>()
      .map((s) => s['index']?.toString())
      .toSet();
  final primaryId = manifest['primaryTrackId']?.toString() ?? '';
  final musicId = manifest['musicOnlyTrackId']?.toString() ?? '';
  expect(indices.contains(primaryId), isTrue, reason: '$label primaryTrackId $primaryId missing in $indices');
  expect(indices.contains(musicId), isTrue, reason: '$label musicOnlyTrackId $musicId missing in $indices');
}

Future<Map<String, dynamic>> _callHostStatsRequired(
  Uri mkvUri, {
  required String action,
  int? gen,
}) async {
  final client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..connectionTimeout = const Duration(seconds: 3);
  try {
    final target = mkvUri.replace(
      path: '/__$action',
      query: gen == null ? '' : 'gen=$gen',
    );
    final req = action == 'reset'
        ? await client.postUrl(target)
        : await client.getUrl(target);
    final res = await req.close().timeout(const Duration(seconds: 5));
    expect(
      res.statusCode,
      equals(HttpStatus.ok),
      reason: 'Required host endpoint /__$action failed with HTTP ${res.statusCode}',
    );
    final body = await utf8.decoder.bind(res).join();
    final decoded = jsonDecode(body);
    expect(decoded, isA<Map<String, dynamic>>(), reason: 'Invalid JSON from /__$action');
    final map = decoded as Map<String, dynamic>;
    for (final key in const <String>[
      'generation_id',
      'range_requests',
      'attempted_bytes',
      'flushed_bytes',
      'aborted_writes',
      'first_range_header',
    ]) {
      expect(map.containsKey(key), isTrue, reason: '/__$action missing required key: $key');
    }
    return map;
  } finally {
    client.close(force: true);
  }
}

final class _FixtureEndpoint {
  _FixtureEndpoint({
    required this.uri,
    required this.manifest,
    this.localServer,
    required this.isHostServed,
  });

  final Uri uri;
  final Map<String, dynamic> manifest;
  final _RangeServerHandle? localServer;
  final bool isHostServed;
  int expectedGeneration = 0;

  Uri uriForGeneration(int gen, {String? caseTag}) {
    if (localServer != null && caseTag != null) {
      return uri.replace(queryParameters: <String, String>{'case': caseTag});
    }
    return uri.replace(
      queryParameters: <String, String>{
        'gen': '$gen',
        if (caseTag != null) 'case': caseTag,
      },
    );
  }

  Future<int> resetCounters({bool armFirstRequest = false}) async {
    if (localServer != null) {
      localServer!.resetCounters(armFirstRequest: armFirstRequest);
      expectedGeneration++;
      return expectedGeneration;
    }
    final res = await _callHostStatsRequired(uri, action: 'reset');
    expectedGeneration = (res['generation_id'] as num).toInt();
    return expectedGeneration;
  }

  Future<void> waitForCurrentCaseFirstRangeRequest({
    required int expectedGen,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (localServer != null) {
      await localServer!.firstRequestSeen!.future.timeout(timeout);
      return;
    }
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final s = await _callHostStatsRequired(
        uri,
        action: 'stats',
        gen: expectedGen,
      );
      final gen = (s['generation_id'] as num).toInt();
      final reqs = (s['range_requests'] as num).toInt();
      if (gen == expectedGen && reqs >= 1) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail(
      'Timed out waiting for first Range request for generation_id=$expectedGen on host server',
    );
  }

  Future<({
    int generationId,
    int rangeRequests,
    int attemptedBytes,
    int flushedBytes,
    int abortedWrites,
    String firstRangeHeader,
  })> readCounters() async {
    if (localServer != null) {
      return (
        generationId: expectedGeneration,
        rangeRequests: localServer!.rangeRequests,
        attemptedBytes: localServer!.attemptedBytes,
        flushedBytes: localServer!.flushedBytes,
        abortedWrites: localServer!.abortedWrites,
        firstRangeHeader: localServer!.firstRangeHeader ?? '',
      );
    }
    final s = await _callHostStatsRequired(
      uri,
      action: 'stats',
      gen: expectedGeneration,
    );
    final gen = (s['generation_id'] as num).toInt();
    expect(
      gen,
      equals(expectedGeneration),
      reason: 'Stale/mismatched host stats generation_id: got $gen != expected $expectedGeneration',
    );
    return (
      generationId: gen,
      rangeRequests: (s['range_requests'] as num).toInt(),
      attemptedBytes: (s['attempted_bytes'] as num).toInt(),
      flushedBytes: (s['flushed_bytes'] as num).toInt(),
      abortedWrites: (s['aborted_writes'] as num).toInt(),
      firstRangeHeader: (s['first_range_header'] as String?) ?? '',
    );
  }

  Future<void> close() async {
    if (localServer != null) {
      await localServer!.server.close(force: true);
    }
  }
}

Future<_FixtureEndpoint> _openFixtureEndpoint({
  required String tierLabel,
  required String mkvPath,
  required String manifestPath,
  required String mkvUrl,
  required String manifestUrl,
}) async {
  if (mkvUrl.isNotEmpty && manifestUrl.isNotEmpty) {
    final manifest = await _fetchJsonManifest(manifestUrl);
    _validateManifestFailClosed(manifest, tierLabel);
    final sha = manifest['sha256'] as String;
    final size = (manifest['fileSizeBytes'] as num).toInt();
    final durMs = (manifest['durationMs'] as num).toInt();
    // ignore: avoid_print
    print(
      '[E263_FIXTURE] tier=$tierLabel mode=host_url status=200 '
      'durMs=$durMs size=$size sha256=$sha mkvUrl=$mkvUrl manifestUrl=$manifestUrl',
    );
    return _FixtureEndpoint(
      uri: Uri.parse(mkvUrl),
      manifest: manifest,
      isHostServed: true,
    );
  }
  final mkvFile = File(mkvPath);
  final manifestFile = File(manifestPath);
  expect(mkvFile.existsSync(), isTrue, reason: 'Missing MKV fixture: $mkvPath');
  expect(manifestFile.existsSync(), isTrue, reason: 'Missing manifest JSON: $manifestPath');
  final manifest =
      jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
  _validateManifestFailClosed(manifest, tierLabel);
  final srv = await _startRangeServer(file: mkvFile, rttMs: _rttMs);
  return _FixtureEndpoint(
    uri: srv.uri,
    manifest: manifest,
    localServer: srv,
    isHostServed: false,
  );
}

final class _RangeServerHandle {
  _RangeServerHandle(this.server, this.uri);

  final HttpServer server;
  final Uri uri;
  int rangeRequests = 0;
  int attemptedBytes = 0;
  int flushedBytes = 0;
  int abortedWrites = 0;
  String? firstRangeHeader;
  Completer<void>? firstRequestSeen;

  void resetCounters({bool armFirstRequest = false}) {
    rangeRequests = 0;
    attemptedBytes = 0;
    flushedBytes = 0;
    abortedWrites = 0;
    firstRangeHeader = null;
    firstRequestSeen = armFirstRequest ? Completer<void>() : null;
  }
}

Future<_RangeServerHandle> _startRangeServer({
  required File file,
  required int rttMs,
}) async {
  final totalLen = await file.length();
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final handle = _RangeServerHandle(
    server,
    Uri.parse('http://127.0.0.1:${server.port}/fixture.mkv'),
  );
  server.listen((HttpRequest req) async {
    try {
      final seen = handle.firstRequestSeen;
      if (seen != null && !seen.isCompleted) {
        seen.complete();
      }
      if (rttMs > 0) {
        await Future<void>.delayed(Duration(milliseconds: rttMs));
      }
      req.response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      req.response.headers.contentType = ContentType('video', 'x-matroska');
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      var start = 0;
      var end = totalLen - 1;
      if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
        handle.rangeRequests++;
        handle.firstRangeHeader ??= rangeHeader;
        final spec =
            rangeHeader.substring('bytes='.length).split(',').first.trim();
        final parts = spec.split('-');
        if (parts.length == 2) {
          start = int.tryParse(parts[0]) ?? 0;
          end = parts[1].isEmpty
              ? (totalLen - 1)
              : (int.tryParse(parts[1]) ?? (totalLen - 1));
        }
        start = start.clamp(0, totalLen - 1);
        end = end.clamp(start, totalLen - 1);
        req.response.statusCode = HttpStatus.partialContent;
        req.response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes $start-$end/$totalLen',
        );
      } else {
        req.response.statusCode = HttpStatus.ok;
      }
      final length = end - start + 1;
      req.response.contentLength = length;
      if (req.method != 'HEAD') {
        try {
          await for (final chunk in file.openRead(start, end + 1)) {
            handle.attemptedBytes += chunk.length;
            req.response.add(chunk);
            await req.response.flush();
            handle.flushedBytes += chunk.length;
          }
        } on SocketException {
          handle.abortedWrites++;
        } on HttpException {
          handle.abortedWrites++;
        }
      }
      await req.response.close();
    } catch (_) {
      try {
        await req.response.close();
      } catch (_) {}
    }
  });
  return handle;
}

String _fmtSrtTime(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final h = clamped ~/ 3600000;
  final m = (clamped % 3600000) ~/ 60000;
  final s = (clamped % 60000) ~/ 1000;
  final rem = clamped % 1000;
  return '${h.toString().padLeft(2, '0')}:'
      '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')},'
      '${rem.toString().padLeft(3, '0')}';
}

Uint8List _buildSrtBytes(List<dynamic> raw, {int shiftMs = 0}) {
  final buf = StringBuffer();
  var idx = 1;
  for (final item in raw) {
    final m = item as Map<String, dynamic>;
    final startMs = (m['startMs'] as num).toInt() + shiftMs;
    final endMs = (m['endMs'] as num).toInt() + shiftMs;
    if (endMs <= startMs || startMs < 0) continue;
    buf.writeln(idx++);
    buf.writeln('${_fmtSrtTime(startMs)} --> ${_fmtSrtTime(endMs)}');
    buf.writeln(m['text'] as String);
    buf.writeln();
  }
  return Uint8List.fromList(utf8.encode(buf.toString()));
}

Future<String> _importAndBind({
  required SqliteStorageBundle bundle,
  required String title,
  required String sourceUri,
  required int durationMs,
  required Uint8List srtBytes,
}) async {
  final imp = await bundle.mediaLibrary.importMediaItem(
    StudyLibraryId.en,
    NewMediaItemRequest(
      title: title,
      mediaType: 'video',
      sourceScheme: MediaSourceScheme.smb,
      sourceUri: sourceUri,
      durationMs: durationMs,
    ),
  );
  expect(imp.isOk, isTrue, reason: 'importMediaItem failed: ${imp.errorOrNull?.message}');
  final mediaId = imp.valueOrNull!.id;
  final repo = bundle.subtitleRepositoryFor(StudyLibraryId.en);
  final bind = await repo.bindLocalSubtitle(
    mediaId: mediaId,
    slot: SubtitleSlot.primaryTarget,
    languageCode: 'en',
    bytes: srtBytes,
    fileName: '$title.en.srt',
  );
  expect(bind.isOk, isTrue, reason: 'bindLocalSubtitle failed: ${bind.errorOrNull?.message}');
  return mediaId;
}

final class _CapturingEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  _CapturingEnvelopeExtractor(this._inner);

  final PlatformAudioEnvelopeExtractor _inner;
  final Completer<void> completed = Completer<void>();
  AudioSpeechEnvelope? lastEnvelope;
  String? lastError;
  Stopwatch? refSw;
  int? extractStartMs;
  int? extractDoneMs;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    extractStartMs ??= refSw?.elapsedMilliseconds;
    final res = await _inner.extractSpeechEnvelope(
      sourceUri: sourceUri,
      frameMs: frameMs,
      maxDurationMs: maxDurationMs,
      httpHeaders: httpHeaders,
      audioTrackId: audioTrackId,
      delayMs: delayMs,
      gainDb: gainDb,
      probeWindows: probeWindows,
      fallbackProbeWindows: fallbackProbeWindows,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    extractDoneMs = refSw?.elapsedMilliseconds;
    if (res.isOk) {
      lastEnvelope = res.valueOrNull;
    } else {
      lastError = res.errorOrNull?.message;
    }
    if (!completed.isCompleted) completed.complete();
    return res;
  }
}

Future<({
  int elapsedMs,
  int extractStartMs,
  int extractDoneMs,
  int updateCbMs,
  int uiIdleMs,
  int settleDoneMs,
  AlignedSubtitleTrack? updatedTrack,
  List<String> diag,
  int rangeRequests,
  int attemptedBytes,
  int flushedBytes,
  int abortedWrites,
  String firstRangeHeader,
  AudioSpeechEnvelope? envelope,
  String? extractError,
})> _runRealSheetAlign({
  required WidgetTester tester,
  required SqliteStorageBundle bundle,
  required _FixtureEndpoint endpoint,
  required String mediaId,
  required String audioTrackId,
  required Directory caseCacheDir,
  required Duration maxWait,
  int? vadNumThreadsOverride,
}) async {
  final diag = <String>[];
  final inner = PlatformAudioEnvelopeExtractor(
    cacheDirectory: caseCacheDir,
    onDiagnostic: diag.add,
    vadNumThreadsOverride: vadNumThreadsOverride,
  );
  final extractor = _CapturingEnvelopeExtractor(inner);
  final facade = PlayerSubtitleTrackFacade(
    bundle.subtitleRepositoryFor(StudyLibraryId.en),
  );
  final audioController = AudioTrackSessionController(
    mediaId: mediaId,
    tracks: const <AudioTrackDescriptor>[
      AudioTrackDescriptor(id: '1', title: 'Primary Speech', languageCode: 'eng'),
      AudioTrackDescriptor(id: '2', title: 'Ambient Only', languageCode: 'und'),
    ],
    initialActiveTrackId: audioTrackId,
  );
  final slotController = ValueNotifier<SubtitleSlot?>(SubtitleSlot.primaryTarget);
  AlignedSubtitleTrack? updated;
  final updateDone = Completer<void>();
  int? updateCbMs;
  int? uiIdleMs;
  final sw = Stopwatch();
  extractor.refSw = sw;

  final gen = await endpoint.resetCounters();
  final caseUri = endpoint.uriForGeneration(gen, caseTag: mediaId);
  try {
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          languagePackRegistryProvider.overrideWithValue(
            LanguagePackRegistry.defaults(),
          ),
          playerAudioEnvelopeExtractorProvider.overrideWithValue(extractor),
        ],
        child: MaterialApp(
          theme: buildEchoTheme(
            EchoStyleRegistry.resolve(brightness: Brightness.light),
            Brightness.light,
          ),
          home: Scaffold(
            body: SubtitleTrackManagerSheet(
              key: ValueKey<String>(mediaId),
              mediaId: mediaId,
              repository: facade,
              pickLocalSubtitle: () async => null,
              onTrackUpdated: (t) {
                updated = t;
                updateCbMs ??= sw.elapsedMilliseconds;
                if (!updateDone.isCompleted) updateDone.complete();
              },
              sourceScheme: 'smb',
              sourceUri: caseUri.toString(),
              audioController: audioController,
              slotController: slotController,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
    expect(alignBtn, findsOneWidget);

    sw.start();
    await tester.tap(alignBtn);
    // Allow real native async extraction + repository write-back + UI settle.
    final deadline = DateTime.now().add(maxWait);
    while (DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 50));
      final idle = find.byType(CircularProgressIndicator).evaluate().isEmpty;
      if (idle && extractor.completed.isCompleted) {
        uiIdleMs ??= sw.elapsedMilliseconds;
      }
      if (updateDone.isCompleted || (extractor.completed.isCompleted && idle)) {
        break;
      }
    }
    final preSettleMs = sw.elapsedMilliseconds;
    await tester.pumpAndSettle();
    sw.stop();
    final settleDoneMs = sw.elapsedMilliseconds;

    final counters = await endpoint.readCounters();
    // ignore: avoid_print
    print(
      '[E263_PHASES] media=$mediaId threads=${vadNumThreadsOverride ?? 1} '
      'extStart=${extractor.extractStartMs ?? -1} '
      'extDone=${extractor.extractDoneMs ?? -1} '
      'updateCb=${updateCbMs ?? -1} '
      'uiIdle=${uiIdleMs ?? preSettleMs} '
      'preSettle=$preSettleMs settleDone=$settleDoneMs',
    );
    return (
      elapsedMs: settleDoneMs,
      extractStartMs: extractor.extractStartMs ?? -1,
      extractDoneMs: extractor.extractDoneMs ?? -1,
      updateCbMs: updateCbMs ?? -1,
      uiIdleMs: uiIdleMs ?? preSettleMs,
      settleDoneMs: settleDoneMs,
      updatedTrack: updated,
      diag: diag,
      rangeRequests: counters.rangeRequests,
      attemptedBytes: counters.attemptedBytes,
      flushedBytes: counters.flushedBytes,
      abortedWrites: counters.abortedWrites,
      firstRangeHeader: counters.firstRangeHeader,
      envelope: extractor.lastEnvelope,
      extractError: extractor.lastError,
    );
  } finally {
    slotController.dispose();
    await audioController.dispose();
  }
}

const String _kNoSpeechVadError = 'Silero VAD 未检测到有效人声区间，请手动微调延迟';

({
  int winCount,
  int totalSpans,
  bool allDecodedPositiveBytes,
  bool allHaveTracks,
  int doneWindows,
  int doneSpans,
  bool hasDone,
}) _parseSparseDiagnostics(List<String> diag) {
  final winBytesRe = RegExp(r'\bbytes=(\d+)\b');
  final winTracksRe = RegExp(r'\btracks=(\d+)\b');
  final winSpansRe = RegExp(r'\bspans=(\d+)\b');
  final doneRe = RegExp(r'align_sparse_done\s+windows=(\d+)\s+spans=(\d+)\b');
  var winCount = 0;
  var totalSpans = 0;
  var allBytesOk = true;
  var allTracksOk = true;
  var doneWindows = 0;
  var doneSpans = 0;
  var hasDone = false;

  for (final line in diag) {
    if (line.startsWith('align_sparse_win ')) {
      winCount++;
      final b = int.tryParse(winBytesRe.firstMatch(line)?.group(1) ?? '') ?? 0;
      final t = int.tryParse(winTracksRe.firstMatch(line)?.group(1) ?? '') ?? 0;
      final s = int.tryParse(winSpansRe.firstMatch(line)?.group(1) ?? '') ?? -1;
      if (b <= 0) allBytesOk = false;
      if (t < 2) allTracksOk = false;
      if (s > 0) totalSpans += s;
    } else if (line.startsWith('align_sparse_done ')) {
      final m = doneRe.firstMatch(line);
      if (m != null) {
        hasDone = true;
        doneWindows = int.tryParse(m.group(1) ?? '') ?? 0;
        doneSpans = int.tryParse(m.group(2) ?? '') ?? -1;
      }
    }
  }
  return (
    winCount: winCount,
    totalSpans: totalSpans,
    allDecodedPositiveBytes: winCount > 0 && allBytesOk,
    allHaveTracks: winCount > 0 && allTracksOk,
    doneWindows: doneWindows,
    doneSpans: doneSpans,
    hasDone: hasDone,
  );
}

bool _isVerifiedNoSpeechDecode({
  required String? extractError,
  required int rangeRequests,
  required List<String> diag,
}) {
  if (extractError != _kNoSpeechVadError) return false;
  if (rangeRequests <= 0) return false;
  final parsed = _parseSparseDiagnostics(diag);
  return parsed.hasDone &&
      parsed.doneWindows > 0 &&
      parsed.doneSpans == 0 &&
      parsed.winCount >= parsed.doneWindows &&
      parsed.allDecodedPositiveBytes &&
      parsed.allHaveTracks;
}

/// Builds a wrong-rhythm subtitle set anchored at the SAME real speech-bearing
/// timestamps as [rawCues] so sparse probe windows genuinely hit decoded speech
/// while cue cadence/durations no longer match the episode's dialogue.
List<Map<String, dynamic>> _buildWrongRhythmCuesAtSpeechAnchors(
  List<dynamic> rawCues,
) {
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < rawCues.length; i++) {
    final c = rawCues[i] as Map<String, dynamic>;
    // Deterministic per-cue jitter (±1.8s..±5.4s) + altered duration breaks
    // multi-cue constant-shift consensus while staying inside the same
    // speech-bearing probe windows.
    final jitterMs = ((i * 2719) % 7200) - 3600;
    final durMs = 700 + ((i * 1103) % 2100);
    final rawStartMs = (c['startMs'] as num).toInt();
    final startMs = math.max<int>(1000, rawStartMs + jitterMs);
    out.add(<String, dynamic>{
      'index': (c['index'] as num).toInt(),
      'startMs': startMs,
      'endMs': startMs + durMs,
      'text': c['text'] as String,
    });
  }
  return out;
}

Future<void> _runTier({
  required WidgetTester tester,
  required String tierLabel,
  required String mkvPath,
  required String manifestPath,
  required String mkvUrl,
  required String manifestUrl,
  required int budgetMs,
  required List<int> coldE2eShiftsMs,
}) async {
  final endpoint = await _openFixtureEndpoint(
    tierLabel: tierLabel,
    mkvPath: mkvPath,
    manifestPath: manifestPath,
    mkvUrl: mkvUrl,
    manifestUrl: manifestUrl,
  );
  final manifest = endpoint.manifest;
  final durationMs = (manifest['durationMs'] as num).toInt();
  final primaryTrackId = manifest['primaryTrackId'] as String;
  final musicOnlyTrackId = manifest['musicOnlyTrackId'] as String;
  final rawCues = manifest['cues'] as List<dynamic>;
  final rawWrongCues = manifest['wrongEpisodeCues'] as List<dynamic>;
  final firstGroundCueStartMs =
      (rawCues.first as Map<String, dynamic>)['startMs'] as int;

  final tmpDir = await Directory.systemTemp.createTemp('echo_263_${tierLabel}_');
  final bundle = SqliteStorageBundle.open(
    rootDir: tmpDir,
    eventBus: DomainEventBus(),
  );
  await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
  try {
    final failures = <String>[];

    // 1. Cold E2E runs routed through the REAL SubtitleTrackManagerSheet UI.
    //    Collect failures per case so one timeout/budget FAIL never skips the
    //    remaining negative-shift, wrong-episode, or pure-noise cases.
    for (var i = 0; i < coldE2eShiftsMs.length; i++) {
      final shiftMs = coldE2eShiftsMs[i];
      final caseCache = Directory('${tmpDir.path}${Platform.pathSeparator}vad_cold_$i');
      final mediaId = await _importAndBind(
        bundle: bundle,
        title: '${tierLabel}_cold_$shiftMs',
        sourceUri: '${endpoint.uri}?case=${tierLabel}_cold_$shiftMs',
        durationMs: durationMs,
        srtBytes: _buildSrtBytes(rawCues, shiftMs: shiftMs),
      );

      final res = await _runRealSheetAlign(
        tester: tester,
        bundle: bundle,
        endpoint: endpoint,
        mediaId: mediaId,
        audioTrackId: primaryTrackId,
        caseCacheDir: caseCache,
        maxWait: const Duration(seconds: 45),
      );
      final snap =
          await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, mediaId);
      final snapOk = snap.isOk;
      final appliedDeltaMs = snapOk
          ? snap.valueOrNull!.cues.first.startMs - (firstGroundCueStartMs + shiftMs)
          : 0;
      final errMs = snapOk
          ? (snap.valueOrNull!.cues.first.startMs - firstGroundCueStartMs).abs()
          : -1;
      final winLogs = res.diag.where((e) => e.contains('align_sparse_win')).join(' | ');
      // ignore: avoid_print
      print(
        '[E263_REAL_UI] tier=$tierLabel case=cold_e2e shiftMs=$shiftMs '
        'track=$primaryTrackId elapsedMs=${res.elapsedMs} budgetMs=$budgetMs '
        'appliedDeltaMs=$appliedDeltaMs errMs=$errMs '
        'rangeReqs=${res.rangeRequests} firstRange="${res.firstRangeHeader}" '
        'attemptedBytes=${res.attemptedBytes} flushedBytes=${res.flushedBytes} '
        'abortedWrites=${res.abortedWrites} '
        'rttMs=$_rttMs updated=${res.updatedTrack != null} '
        'err="${res.extractError ?? ''}" wins="$winLogs"',
      );
      if (!snapOk) failures.add('$tierLabel shift=$shiftMs snapshot read failed');
      if (res.updatedTrack == null) {
        failures.add('$tierLabel shift=$shiftMs did not update via UI');
      }
      if (errMs < 0 || errMs > 250) {
        failures.add('$tierLabel shift=$shiftMs err=${errMs}ms > 250ms');
      }
      if (res.elapsedMs > budgetMs) {
        failures.add('$tierLabel shift=$shiftMs exceeded budget: ${res.elapsedMs}ms > ${budgetMs}ms');
      }
      if (res.rangeRequests <= 0) {
        failures.add('$tierLabel shift=$shiftMs rangeRequests=${res.rangeRequests} <= 0');
      }
    }

    // 2. Negative control through real UI: wrong-episode MUST NOT overwrite snapshot.
    final wrongId = await _importAndBind(
      bundle: bundle,
      title: '${tierLabel}_wrong_ep',
      sourceUri: '${endpoint.uri}?case=${tierLabel}_wrong_ep',
      durationMs: durationMs,
      srtBytes: _buildSrtBytes(rawWrongCues),
    );
    final wrongBefore =
        (await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, wrongId))
            .valueOrNull!
            .cues
            .first
            .startMs;
    final wrongRes = await _runRealSheetAlign(
      tester: tester,
      bundle: bundle,
      endpoint: endpoint,
      mediaId: wrongId,
      audioTrackId: primaryTrackId,
      caseCacheDir: Directory('${tmpDir.path}${Platform.pathSeparator}vad_wrong_ep'),
      maxWait: const Duration(seconds: 45),
    );
    final wrongAfter =
        (await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, wrongId))
            .valueOrNull!
            .cues
            .first
            .startMs;
    final wrongDiag = _parseSparseDiagnostics(wrongRes.diag);
    final wrongEnv = wrongRes.envelope;
    final wrongWinCount = wrongEnv?.probeWindows.length ?? wrongDiag.winCount;
    final wrongSpeechSpans = wrongEnv?.probeWindows.fold<int>(
          0,
          (sum, w) => sum + w.speechSpans.length,
        ) ??
        wrongDiag.totalSpans;
    final wrongNoSpeechVerified = _isVerifiedNoSpeechDecode(
      extractError: wrongRes.extractError,
      rangeRequests: wrongRes.rangeRequests,
      diag: wrongRes.diag,
    );
    // ignore: avoid_print
    print(
      '[E263_NEG] tier=$tierLabel case=wrong_ep updated=${wrongRes.updatedTrack != null} '
      'updatedMediaId=${wrongRes.updatedTrack?.mediaId} before=$wrongBefore after=$wrongAfter '
      'delta=${wrongAfter - wrongBefore} extractError="${wrongRes.extractError ?? ""}" '
      'wins=$wrongWinCount speechSpans=$wrongSpeechSpans '
      'done=${wrongDiag.hasDone}(${wrongDiag.doneWindows}/${wrongDiag.doneSpans}) '
      'noSpeechVerified=$wrongNoSpeechVerified '
      'rangeReqs=${wrongRes.rangeRequests} '
      'attemptedBytes=${wrongRes.attemptedBytes} flushedBytes=${wrongRes.flushedBytes} '
      'abortedWrites=${wrongRes.abortedWrites}',
    );
    if (wrongRes.extractError == null) {
      if (wrongRes.rangeRequests <= 0 || wrongWinCount == 0 || wrongSpeechSpans == 0) {
        failures.add(
          '$tierLabel wrong_ep lacked decoded speech evidence '
          '(rangeReqs=${wrongRes.rangeRequests}, wins=$wrongWinCount, speechSpans=$wrongSpeechSpans)',
        );
      }
    } else if (!wrongNoSpeechVerified) {
      failures.add(
        '$tierLabel wrong_ep failed without verified no-speech decode evidence: ${wrongRes.extractError}',
      );
    }
    if (wrongRes.updatedTrack != null || wrongAfter != wrongBefore) {
      failures.add('$tierLabel accepted wrong-episode cues (delta=${wrongAfter - wrongBefore}ms)');
    }

    // 2b. On tiers where manifest wrongEpisodeCues landed in silent windows,
    // also run a deterministic WITH-SPEECH wrong-rhythm negative control so
    // algorithmic rejection against real decoded speech is always proven.
    if (wrongNoSpeechVerified) {
      final rhythmCues = _buildWrongRhythmCuesAtSpeechAnchors(rawCues);
      final rhythmId = await _importAndBind(
        bundle: bundle,
        title: '${tierLabel}_wrong_rhythm_speech',
        sourceUri: '${endpoint.uri}?case=${tierLabel}_wrong_rhythm_speech',
        durationMs: durationMs,
        srtBytes: _buildSrtBytes(rhythmCues),
      );
      final rhythmBefore =
          (await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, rhythmId))
              .valueOrNull!
              .cues
              .first
              .startMs;
      final rhythmRes = await _runRealSheetAlign(
        tester: tester,
        bundle: bundle,
        endpoint: endpoint,
        mediaId: rhythmId,
        audioTrackId: primaryTrackId,
        caseCacheDir: Directory('${tmpDir.path}${Platform.pathSeparator}vad_wrong_rhythm'),
        maxWait: const Duration(seconds: 45),
      );
      final rhythmAfter =
          (await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, rhythmId))
              .valueOrNull!
              .cues
              .first
              .startMs;
      final rhythmEnv = rhythmRes.envelope;
      final rhythmWinCount = rhythmEnv?.probeWindows.length ?? 0;
      final rhythmSpeechSpans = rhythmEnv?.probeWindows.fold<int>(
            0,
            (sum, w) => sum + w.speechSpans.length,
          ) ??
          0;
      // ignore: avoid_print
      print(
        '[E263_NEG] tier=$tierLabel case=wrong_rhythm_speech '
        'updated=${rhythmRes.updatedTrack != null} before=$rhythmBefore after=$rhythmAfter '
        'delta=${rhythmAfter - rhythmBefore} extractError="${rhythmRes.extractError ?? ""}" '
        'wins=$rhythmWinCount speechSpans=$rhythmSpeechSpans '
        'rangeReqs=${rhythmRes.rangeRequests} flushedBytes=${rhythmRes.flushedBytes}',
      );
      if (rhythmRes.extractError != null) {
        failures.add(
          '$tierLabel wrong_rhythm_speech extraction failed instead of exercising with-speech rejection: ${rhythmRes.extractError}',
        );
      }
      if (rhythmRes.rangeRequests <= 0 || rhythmWinCount == 0 || rhythmSpeechSpans == 0) {
        failures.add(
          '$tierLabel wrong_rhythm_speech lacked decoded speech evidence '
          '(rangeReqs=${rhythmRes.rangeRequests}, wins=$rhythmWinCount, speechSpans=$rhythmSpeechSpans)',
        );
      }
      if (rhythmRes.updatedTrack != null || rhythmAfter != rhythmBefore) {
        failures.add(
          '$tierLabel accepted wrong_rhythm_speech cues (delta=${rhythmAfter - rhythmBefore}ms)',
        );
      }
    }

    // 3. Negative control through real UI: wrong pure-noise track MUST NOT overwrite snapshot.
    final musicId = await _importAndBind(
      bundle: bundle,
      title: '${tierLabel}_music_track',
      sourceUri: '${endpoint.uri}?case=${tierLabel}_music_track',
      durationMs: durationMs,
      srtBytes: _buildSrtBytes(rawCues, shiftMs: 3600),
    );
    final musicBefore =
        (await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, musicId))
            .valueOrNull!
            .cues
            .first
            .startMs;
    final musicRes = await _runRealSheetAlign(
      tester: tester,
      bundle: bundle,
      endpoint: endpoint,
      mediaId: musicId,
      audioTrackId: musicOnlyTrackId,
      caseCacheDir: Directory('${tmpDir.path}${Platform.pathSeparator}vad_music'),
      maxWait: const Duration(seconds: 45),
    );
    final musicAfter =
        (await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, musicId))
            .valueOrNull!
            .cues
            .first
            .startMs;
    final musicDiag = _parseSparseDiagnostics(musicRes.diag);
    final musicNoSpeechVerified = _isVerifiedNoSpeechDecode(
      extractError: musicRes.extractError,
      rangeRequests: musicRes.rangeRequests,
      diag: musicRes.diag,
    );
    // ignore: avoid_print
    print(
      '[E263_NEG] tier=$tierLabel case=music_track updated=${musicRes.updatedTrack != null} '
      'before=$musicBefore after=$musicAfter delta=${musicAfter - musicBefore} '
      'extractError="${musicRes.extractError ?? ""}" '
      'wins=${musicDiag.winCount} done=${musicDiag.hasDone}(${musicDiag.doneWindows}/${musicDiag.doneSpans}) '
      'bytesOk=${musicDiag.allDecodedPositiveBytes} tracksOk=${musicDiag.allHaveTracks} '
      'noSpeechVerified=$musicNoSpeechVerified '
      'rangeReqs=${musicRes.rangeRequests} flushedBytes=${musicRes.flushedBytes}',
    );
    if (!musicNoSpeechVerified) {
      failures.add(
        '$tierLabel music_track lacked verified no-speech decode evidence '
        '(err="${musicRes.extractError ?? ""}", rangeReqs=${musicRes.rangeRequests}, '
        'wins=${musicDiag.winCount}, done=${musicDiag.hasDone}/${musicDiag.doneWindows}/${musicDiag.doneSpans}, '
        'bytesOk=${musicDiag.allDecodedPositiveBytes}, tracksOk=${musicDiag.allHaveTracks})',
      );
    }
    if (musicRes.updatedTrack != null || musicAfter != musicBefore) {
      failures.add('$tierLabel accepted pure-noise track (delta=${musicAfter - musicBefore}ms)');
    }

    // Fail-closed overall gate for this tier after ALL independent cases ran.
    expect(failures, isEmpty, reason: failures.join('; '));
  } finally {
    await endpoint.close();
    await bundle.closeAll();
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
  }
}

final class _GatedEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  final Completer<void> started = Completer<void>();
  final Completer<Result<AudioSpeechEnvelope, EchoError>> release =
      Completer<Result<AudioSpeechEnvelope, EchoError>>();
  CancelToken? lastCancelToken;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int frameMs = 100,
    int maxDurationMs = 0,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) async {
    lastCancelToken = cancelToken;
    if (!started.isCompleted) started.complete();
    final res = await release.future;
    if (cancelToken?.isCancelled ?? false) {
      return const Err<AudioSpeechEnvelope, EchoError>(
        EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
      );
    }
    return res;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final has1h = (_mkv1hPath.isNotEmpty && _manifest1hPath.isNotEmpty) ||
      (_mkv1hUrl.isNotEmpty && _manifest1hUrl.isNotEmpty);
  final has2h = (_mkv2hPath.isNotEmpty && _manifest2hPath.isNotEmpty) ||
      (_mkv2hUrl.isNotEmpty && _manifest2hUrl.isNotEmpty);

  testWidgets(
    '#263 1h real SubtitleTrackManagerSheet cold E2E (shifted-cue plan, <=10s per case, native cancel)',
    timeout: const Timeout(Duration(minutes: 4)),
    skip: !has1h,
    (tester) async {
      await _runTier(
        tester: tester,
        tierLabel: '1h',
        mkvPath: _mkv1hPath,
        manifestPath: _manifest1hPath,
        mkvUrl: _mkv1hUrl,
        manifestUrl: _manifest1hUrl,
        budgetMs: 10000,
        coldE2eShiftsMs: const <int>[3600, -14200],
      );
    },
  );

  testWidgets(
    '#263 2h real SubtitleTrackManagerSheet cold E2E (shifted-cue plan, <=15s per case)',
    timeout: const Timeout(Duration(minutes: 4)),
    skip: !has2h,
    (tester) async {
      await _runTier(
        tester: tester,
        tierLabel: '2h',
        mkvPath: _mkv2hPath,
        manifestPath: _manifest2hPath,
        mkvUrl: _mkv2hUrl,
        manifestUrl: _manifest2hUrl,
        budgetMs: 15000,
        coldE2eShiftsMs: const <int>[12500, -18000],
      );
    },
  );

  testWidgets(
    '#263 1h same-runner ABBA numThreads=1 vs numThreads=2 comparison (fresh cache each)',
    timeout: const Timeout(Duration(minutes: 4)),
    skip: !has1h,
    (tester) async {
      final endpoint = await _openFixtureEndpoint(
        tierLabel: '1h_abba',
        mkvPath: _mkv1hPath,
        manifestPath: _manifest1hPath,
        mkvUrl: _mkv1hUrl,
        manifestUrl: _manifest1hUrl,
      );
      final manifest = endpoint.manifest;
      final durationMs = (manifest['durationMs'] as num).toInt();
      final primaryTrackId = manifest['primaryTrackId'] as String;
      final rawCues = manifest['cues'] as List<dynamic>;
      final firstGroundCueStartMs =
          (rawCues.first as Map<String, dynamic>)['startMs'] as int;
      final tmpDir = await Directory.systemTemp.createTemp('echo_263_abba_');
      final bundle = SqliteStorageBundle.open(
        rootDir: tmpDir,
        eventBus: DomainEventBus(),
      );
      await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
      try {
        // True ABBA ordering on the exact same runner and exact same fixture bytes.
        const order = <int>[1, 2, 2, 1];
        String? baselineSpans;
        for (var i = 0; i < order.length; i++) {
          final threads = order[i];
          final mediaId = await _importAndBind(
            bundle: bundle,
            title: '1h_abba_r${i}_t$threads',
            sourceUri: '${endpoint.uri}?case=1h_abba_r${i}_t$threads',
            durationMs: durationMs,
            srtBytes: _buildSrtBytes(rawCues, shiftMs: 3600),
          );
          final res = await _runRealSheetAlign(
            tester: tester,
            bundle: bundle,
            endpoint: endpoint,
            mediaId: mediaId,
            audioTrackId: primaryTrackId,
            caseCacheDir: Directory('${tmpDir.path}${Platform.pathSeparator}vad_abba_$i'),
            maxWait: const Duration(seconds: 45),
            vadNumThreadsOverride: threads,
          );
          final snap = await bundle.subtitleSnapshot
              .loadEffectiveSnapshot(StudyLibraryId.en, mediaId);
          final errMs =
              (snap.valueOrNull!.cues.first.startMs - firstGroundCueStartMs).abs();
          final sig = res.envelope?.speechSpans
                  .map((s) => '${s.startMs}-${s.endMs}')
                  .join(',') ??
              '';
          baselineSpans ??= sig;
          final winLogs = res.diag.where((e) => e.contains('align_sparse_win')).join(' | ');
          // ignore: avoid_print
          print(
            '[E263_ABBA] round=$i threads=$threads '
            'extStart=${res.extractStartMs} extDone=${res.extractDoneMs} '
            'updateCb=${res.updateCbMs} uiIdle=${res.uiIdleMs} '
            'settleDone=${res.settleDoneMs} errMs=$errMs '
            'spanEq=${sig == baselineSpans} wins="$winLogs"',
          );
          expect(res.updatedTrack, isNotNull);
          expect(errMs, lessThanOrEqualTo(250));
          expect(sig, equals(baselineSpans));
        }
      } finally {
        await endpoint.close();
        await bundle.closeAll();
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      }
    },
  );

  testWidgets(
    '#263 1h real native libmpv in-flight cancellation (independent of wrong_ep)',
    timeout: const Timeout(Duration(seconds: 45)),
    skip: !has1h,
    (tester) async {
      final endpoint = await _openFixtureEndpoint(
        tierLabel: '1h_cancel',
        mkvPath: _mkv1hPath,
        manifestPath: _manifest1hPath,
        mkvUrl: _mkv1hUrl,
        manifestUrl: _manifest1hUrl,
      );
      final manifest = endpoint.manifest;
      final durationMs = (manifest['durationMs'] as num).toInt();
      final primaryTrackId = manifest['primaryTrackId'] as String;
      final rawCues = manifest['cues'] as List<dynamic>;
      final tmpDir = await Directory.systemTemp.createTemp('echo_263_native_cancel_');
      try {
        final expectedGen = await endpoint.resetCounters(armFirstRequest: true);
        final cancelUri = endpoint.uriForGeneration(expectedGen, caseTag: 'native_cancel');
        final cancelToken = CancelToken();
        final realExtractor = PlatformAudioEnvelopeExtractor(
          cacheDirectory: tmpDir,
        );
        final plan = AudioSubtitleAligner.planProbeWindows(
          cues: rawCues
              .map((e) => e as Map<String, dynamic>)
              .map(
                (m) => ParsedSubtitleCue(
                  index: (m['index'] as num).toInt(),
                  startMs: (m['startMs'] as num).toInt() + 3600,
                  endMs: (m['endMs'] as num).toInt() + 3600,
                  text: m['text'] as String,
                ),
              )
              .toList(),
          mediaDurationMs: durationMs,
        );
        final swCancel = Stopwatch()..start();
        final future = realExtractor.extractSpeechEnvelope(
          sourceUri: cancelUri.toString(),
          audioTrackId: primaryTrackId,
          probeWindows: plan.primary,
          cancelToken: cancelToken,
        );
        await endpoint.waitForCurrentCaseFirstRangeRequest(
          expectedGen: expectedGen,
          timeout: const Duration(seconds: 5),
        );
        cancelToken.cancel();
        final cancelRes = await future;
        swCancel.stop();
        final counters = await endpoint.readCounters();
        // ignore: avoid_print
        print(
          '[E263_NATIVE_CANCEL] tier=1h gen=${counters.generationId} ok=${cancelRes.isOk} '
          'code=${cancelRes.errorOrNull?.code.name} elapsedMs=${swCancel.elapsedMilliseconds} '
          'rangeReqs=${counters.rangeRequests} attemptedBytes=${counters.attemptedBytes} '
          'flushedBytes=${counters.flushedBytes} abortedWrites=${counters.abortedWrites}',
        );
        expect(cancelRes.isErr, isTrue);
        expect(cancelRes.errorOrNull?.code, equals(EchoErrorCode.cancelled));
        expect(counters.rangeRequests, greaterThanOrEqualTo(1));
        expect(swCancel.elapsedMilliseconds, lessThan(6000));
      } finally {
        await endpoint.close();
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      }
    },
  );

  testWidgets(
    '#263 [injected cancel control] SubtitleTrackManagerSheet media-switch late-write isolation',
    timeout: const Timeout(Duration(seconds: 45)),
    (tester) async {
      final tmpDir = await Directory.systemTemp.createTemp('echo_263_ui_guard_');
      final bundle = SqliteStorageBundle.open(
        rootDir: tmpDir,
        eventBus: DomainEventBus(),
      );
      await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
      try {
        final rawCues = <Map<String, dynamic>>[
          {'index': 1, 'startMs': 5000, 'endMs': 7000, 'text': 'Line one.'},
          {'index': 2, 'startMs': 12000, 'endMs': 14000, 'text': 'Line two.'},
        ];
        final mediaA = await _importAndBind(
          bundle: bundle,
          title: 'media_A',
          sourceUri: 'smb://example.invalid/a.mkv',
          durationMs: 60000,
          srtBytes: _buildSrtBytes(rawCues),
        );
        final mediaB = await _importAndBind(
          bundle: bundle,
          title: 'media_B',
          sourceUri: 'smb://example.invalid/b.mkv',
          durationMs: 60000,
          srtBytes: _buildSrtBytes(rawCues, shiftMs: 4000),
        );
        final snapBBefore =
            await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, mediaB);
        final facade = PlayerSubtitleTrackFacade(
          bundle.subtitleRepositoryFor(StudyLibraryId.en),
        );
        final gated = _GatedEnvelopeExtractor();
        final updatedMediaIds = <String>[];
        final slotController =
            ValueNotifier<SubtitleSlot?>(SubtitleSlot.primaryTarget);
        addTearDown(slotController.dispose);

        Widget buildSheet(String mediaId) {
          return ProviderScope(
            overrides: <Override>[
              languagePackRegistryProvider.overrideWithValue(
                LanguagePackRegistry.defaults(),
              ),
              playerAudioEnvelopeExtractorProvider.overrideWithValue(gated),
            ],
            child: MaterialApp(
              theme: buildEchoTheme(
                EchoStyleRegistry.resolve(brightness: Brightness.light),
                Brightness.light,
              ),
              home: Scaffold(
                body: SubtitleTrackManagerSheet(
                  mediaId: mediaId,
                  repository: facade,
                  pickLocalSubtitle: () async => null,
                  onTrackUpdated: (t) => updatedMediaIds.add(t.mediaId),
                  sourceScheme: 'smb',
                  sourceUri: 'smb://example.invalid/$mediaId.mkv',
                  slotController: slotController,
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildSheet(mediaA));
        await tester.pumpAndSettle();

        final alignBtn =
            find.byKey(const ValueKey<String>('sub_auto_align_btn'));
        expect(alignBtn, findsOneWidget);
        await tester.tap(alignBtn);
        await tester.pump();
        await gated.started.future;
        expect(gated.lastCancelToken?.isCancelled, isFalse);

        await tester.pumpWidget(buildSheet(mediaB));
        await tester.pumpAndSettle();
        expect(gated.lastCancelToken?.isCancelled, isTrue);

        gated.release.complete(
          Ok(
            AudioSpeechEnvelope.fromSpeechSpans(
              const <AudioSpeechSpan>[
                AudioSpeechSpan(startMs: 3000, endMs: 5000),
                AudioSpeechSpan(startMs: 10000, endMs: 12000),
              ],
              durationMs: 60000,
              isNeuralVad: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(updatedMediaIds, isNot(contains(mediaB)));
        final snapBAfter =
            await bundle.subtitleSnapshot.loadEffectiveSnapshot(StudyLibraryId.en, mediaB);
        expect(
          snapBAfter.valueOrNull!.cues.first.startMs,
          equals(snapBBefore.valueOrNull!.cues.first.startMs),
        );
      } finally {
        await bundle.closeAll();
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      }
    },
  );

  test('#263 negative-control diagnostic verifier rejects network/codec/partial failures', () {
    const validDiag = <String>[
      'align_sparse_win idx=0 reqStartMs=1000 actualStartMs=1000 firstPosMs=1000 bytes=1280000 pcmDurMs=40000 openMs=10 decodeMs=20 vadMs=30 tracks=2 spans=0 cov=0.00',
      'align_sparse_win idx=1 reqStartMs=2000 actualStartMs=2000 firstPosMs=2000 bytes=1280000 pcmDurMs=40000 openMs=10 decodeMs=20 vadMs=30 tracks=2 spans=0 cov=0.00',
      'align_sparse_done windows=2 spans=0 elapsedMs=100',
    ];
    expect(
      _isVerifiedNoSpeechDecode(
        extractError: _kNoSpeechVadError,
        rangeRequests: 6,
        diag: validDiag,
      ),
      isTrue,
    );
    // Network / codec error MUST fail.
    expect(
      _isVerifiedNoSpeechDecode(
        extractError: '网络连接失败',
        rangeRequests: 6,
        diag: validDiag,
      ),
      isFalse,
    );
    // Missing Range traffic MUST fail.
    expect(
      _isVerifiedNoSpeechDecode(
        extractError: _kNoSpeechVadError,
        rangeRequests: 0,
        diag: validDiag,
      ),
      isFalse,
    );
    // Missing align_sparse_done MUST fail.
    expect(
      _isVerifiedNoSpeechDecode(
        extractError: _kNoSpeechVadError,
        rangeRequests: 6,
        diag: validDiag.sublist(0, 2),
      ),
      isFalse,
    );
    // Zero-byte window or non-zero speech spans MUST fail.
    expect(
      _isVerifiedNoSpeechDecode(
        extractError: _kNoSpeechVadError,
        rangeRequests: 6,
        diag: const <String>[
          'align_sparse_win idx=0 reqStartMs=1000 actualStartMs=1000 firstPosMs=1000 bytes=0 pcmDurMs=0 openMs=10 decodeMs=20 vadMs=30 tracks=2 spans=0 cov=0.00',
          'align_sparse_done windows=1 spans=0 elapsedMs=10',
        ],
      ),
      isFalse,
    );
    expect(
      _isVerifiedNoSpeechDecode(
        extractError: _kNoSpeechVadError,
        rangeRequests: 6,
        diag: const <String>[
          'align_sparse_win idx=0 reqStartMs=1000 actualStartMs=1000 firstPosMs=1000 bytes=1280000 pcmDurMs=40000 openMs=10 decodeMs=20 vadMs=30 tracks=2 spans=2 cov=0.20',
          'align_sparse_done windows=1 spans=2 elapsedMs=10',
        ],
      ),
      isFalse,
    );
  });
}
