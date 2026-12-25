import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:adapter_media/adapter_media.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'l10n/app_localizations.dart';
import 'src/device_identity_source.dart';
import 'src/providers.dart';

/// Isolated Windows Drill 1 entrypoint proving [FrameThumbnailPort] and
/// [ClipTimelineStrategy] substitutability without modifying `feature_*`,
/// `engine_*`, `providers.dart`, or `composition_root.dart`.
///
/// CLI arguments (passed directly by `echo_app.exe`):
///   `--data-dir=<isolated temp dir>`
///   `--media=<absolute path to MP4>`
///   `--srt=<absolute path to SRT>`
///   `--tolerance-ms=<int, 0 for no-snap, 250 for wide snap>`
///   `--log=<absolute path to JSON telemetry log>`
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  final opts = _parseArgs(args);
  final dataDirPath = opts['data-dir'] ??
      Platform.environment['ECHO_DRILL_DATA_DIR'] ??
      Directory.systemTemp.createTempSync('echo_issue156_drill1_').path;
  final dataDir = Directory(dataDirPath);
  if (!dataDir.existsSync()) {
    dataDir.createSync(recursive: true);
  }
  final mediaPath =
      opts['media'] ?? Platform.environment['ECHO_DRILL_MEDIA'] ?? '';
  final srtPath = opts['srt'] ?? Platform.environment['ECHO_DRILL_SRT'] ?? '';
  final toleranceMs = int.tryParse(
        opts['tolerance-ms'] ??
            Platform.environment['ECHO_DRILL_TOLERANCE_MS'] ??
            '0',
      ) ??
      0;
  final logPath = opts['log'] ??
      Platform.environment['ECHO_DRILL_LOG'] ??
      '${dataDir.path}${Platform.pathSeparator}drill1_telemetry.json';
  final snapDemo = (opts['snap-demo'] ??
          Platform.environment['ECHO_DRILL_SNAP_DEMO'] ??
          'false') ==
      'true';

  final events = <Map<String, Object?>>[];
  final logFile = File(logPath);
  void flushLog({String? phase, Map<String, Object?>? extra}) {
    final payload = <String, Object?>{
      'drill': 'issue156_drill1_ffmpeg_and_clip_strategy',
      'phase': phase ?? 'running',
      'timestamp': DateTime.now().toIso8601String(),
      'dataDir': dataDir.path,
      'mediaPath': mediaPath,
      'srtPath': srtPath,
      'toleranceMs': toleranceMs,
      'strategyClass': 'IndexedClipTimelineStrategy',
      'thumbnailPortClass': 'FfmpegFrameThumbnailAdapter',
      'ffmpegEventCount': events.length,
      'ffmpegEvents': events,
      if (extra != null) ...extra,
    };
    logFile.parent.createSync(recursive: true);
    logFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(payload),
      flush: true,
    );
  }

  final ffmpegAdapter = FfmpegFrameThumbnailAdapter(
    onTelemetry: (event) {
      events.add(event.toJson());
      flushLog(phase: 'thumbnail_event');
    },
  );
  final strategy = IndexedClipTimelineStrategy(
    minSpanMs: 300,
    defaultToleranceMs: toleranceMs,
    detailZoomSpanMs: 4000,
  );

  final cues = _loadSrtCues(srtPath);
  final cueSpans = cues
      .map((c) => CueTimeSpan(startMs: c.startMs, endMs: c.endMs, label: c.text))
      .toList(growable: false);

  // Verify strategy behavior directly against the active cues as well.
  final probeRawStartMs = cues.isNotEmpty ? cues.first.startMs + 120 : 1120;
  final snappedProbeMs = strategy.snapPosition(probeRawStartMs, cues: cueSpans);

  final bundle = SqliteStorageBundle.open(rootDir: dataDir);
  await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
  await bundle.lifecycle.pinForegroundLibrary(StudyLibraryId.en);
  final legacyDb = EchoDatabase.inMemory();

  final launchRequest = PlayerLaunchRequest(
    mediaId: 'drill1-timecode-mp4',
    title: 'Drill 1 — ${File(mediaPath).uri.pathSegments.last}',
    sourceScheme: 'local',
    sourceUri: mediaPath,
    cues: cues,
    initialPositionMs: 0,
    primaryLanguageCode: 'en',
    primarySlotLabel: 'timecode_test_en.srt',
  );

  final overrides = buildRootProviderOverrides(
    database: legacyDb,
    storageBundle: bundle,
    initialActiveLibraryId: StudyLibraryId.en,
    storageRoot: dataDir,
    frameThumbnailPort: ffmpegAdapter,
    clipTimelineStrategy: strategy,
    hostOs: detectHostOperatingSystem(),
    hostFormFactor: DeviceFormFactor.desktop,
    seedBundledDemo: false,
    onboardingCompleted: true,
  );

  flushLog(
    phase: 'booting',
    extra: <String, Object?>{
      'probeRawStartMs': probeRawStartMs,
      'snappedProbeMs': snappedProbeMs,
      'snapDemo': snapDemo,
      'cueCount': cues.length,
    },
  );

  runApp(
    ProviderScope(
      overrides: overrides,
      child: _Drill1App(
        request: launchRequest,
        strategy: strategy,
        ffmpegAdapter: ffmpegAdapter,
        toleranceMs: toleranceMs,
        probeRawStartMs: probeRawStartMs,
        snappedProbeMs: snappedProbeMs,
        onFlushLog: flushLog,
      ),
    ),
  );
}

Map<String, String> _parseArgs(List<String> args) {
  final result = <String, String>{};
  for (final arg in args) {
    if (!arg.startsWith('--')) continue;
    final idx = arg.indexOf('=');
    if (idx <= 2) continue;
    result[arg.substring(2, idx)] = arg.substring(idx + 1);
  }
  return result;
}

List<PlayerCueItem> _loadSrtCues(String srtPath) {
  if (srtPath.isEmpty || !File(srtPath).existsSync()) {
    return const <PlayerCueItem>[
      PlayerCueItem(
        index: 1,
        startMs: 1000,
        endMs: 4500,
        text: 'Welcome to the timeline substitution drill.',
      ),
      PlayerCueItem(
        index: 2,
        startMs: 5500,
        endMs: 9000,
        text: 'FFmpeg extracts isolated frames without libmpv.',
      ),
    ];
  }
  final raw = File(srtPath).readAsStringSync();
  final parsed = FormatParser.parse(rawText: raw, fileName: 'cues.srt');
  if (parsed.isErr) {
    return const <PlayerCueItem>[];
  }
  return parsed.valueOrNull!
      .asMap()
      .entries
      .map(
        (entry) => PlayerCueItem(
          index: entry.key + 1,
          startMs: entry.value.startMs,
          endMs: entry.value.endMs,
          text: entry.value.text,
        ),
      )
      .toList(growable: false);
}

class _Drill1App extends ConsumerStatefulWidget {
  const _Drill1App({
    required this.request,
    required this.strategy,
    required this.ffmpegAdapter,
    required this.toleranceMs,
    required this.probeRawStartMs,
    required this.snappedProbeMs,
    required this.onFlushLog,
  });

  final PlayerLaunchRequest request;
  final IndexedClipTimelineStrategy strategy;
  final FfmpegFrameThumbnailAdapter ffmpegAdapter;
  final int toleranceMs;
  final int probeRawStartMs;
  final int snappedProbeMs;
  final void Function({String? phase, Map<String, Object?>? extra}) onFlushLog;

  @override
  ConsumerState<_Drill1App> createState() => _Drill1AppState();
}

class _Drill1AppState extends ConsumerState<_Drill1App> {
  bool _clipperOpened = false;
  Timer? _statusTimer;
  String _statusLine = 'Booting real IntensivePlayerView + MagneticClipperPanel...';

  @override
  void initState() {
    super.initState();
    // Auto-select cue #2 (5500ms-9000ms) while playback sits at 0ms so ALL
    // 12 timeline tiles route through FfmpegFrameThumbnailAdapter instead of
    // live-frame shortcut, proving 100% ffmpeg subprocess extraction.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      if (!mounted) return;
      final controller =
          ref.read(intensivePlayerControllerProvider(widget.request).notifier);
      // Pause playback at 0ms and jump active cue to #2 (5500ms).
      await ref.read(playerMediaEngineProvider).pause();
      await controller.jumpToCue(1);
      await ref.read(playerMediaEngineProvider).pause();
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      _openClipperIfClosed();
    });

    _statusTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!mounted) return;
      final procCount = widget.ffmpegAdapter.captureProcessCount;
      final cacheHits = widget.ffmpegAdapter.cacheHitCount;
      final nextLine =
          'DRILL 1 | FfmpegFrameThumbnailAdapter (proc=$procCount, cache=$cacheHits) | '
          'IndexedClipTimelineStrategy(tol=${widget.toleranceMs}ms: '
          'raw ${widget.probeRawStartMs}ms -> ${widget.snappedProbeMs}ms)';
      if (nextLine != _statusLine) {
        setState(() => _statusLine = nextLine);
        widget.onFlushLog(
          phase: procCount >= 12 ? 'timeline_ready' : 'loading_thumbnails',
          extra: <String, Object?>{
            'captureProcessCount': procCount,
            'cacheHitCount': cacheHits,
            'probeRawStartMs': widget.probeRawStartMs,
            'snappedProbeMs': widget.snappedProbeMs,
          },
        );
      }
    });
  }

  void _openClipperIfClosed() {
    if (_clipperOpened) return;
    final state = ref.read(intensivePlayerControllerProvider(widget.request));
    if (state.isClipperExpanded) {
      _clipperOpened = true;
      return;
    }
    ref
        .read(intensivePlayerControllerProvider(widget.request).notifier)
        .toggleClipperExpanded();
    _clipperOpened = true;
    widget.onFlushLog(phase: 'clipper_opened');
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lightTokens = EchoStyleRegistry.resolve(
      styleId: EchoStyleRegistry.defaultStyleId,
      brightness: Brightness.light,
    );
    final darkTokens = EchoStyleRegistry.resolve(
      styleId: EchoStyleRegistry.defaultStyleId,
      brightness: Brightness.dark,
    );

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Echo Speak — Issue #156 Drill 1 (FFmpeg + Strategy)',
      locale: const Locale('zh'),
      supportedLocales: const <Locale>[Locale('zh'), Locale('en')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: ThemeMode.dark,
      theme: buildEchoTheme(lightTokens, Brightness.light),
      darkTheme: buildEchoTheme(darkTokens, Brightness.dark),
      builder: (context, child) => EchoDeviceClassScope(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(
        body: Column(
          children: <Widget>[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              color: darkTokens.accentPrimary,
              child: Text(
                _statusLine,
                style: TextStyle(
                  color: darkTokens.mediaOverlayForeground,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Expanded(
              child: IntensivePlayerView(
                request: widget.request,
                onBack: () {},
              ),
            ),
          ],
        ),
      ),
    );
  }
}
