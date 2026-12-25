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
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'l10n/app_localizations.dart';
import 'src/device_identity_source.dart';
import 'src/providers.dart';

/// Disposable Windows Spike entrypoint proving [PlaybackTransportPort] and
/// opaque [VideoRenderSurface] substitutability with native Windows Media
/// Foundation (`IMFMediaEngine`).
///
/// Deliberately NEVER imports or calls `MediaKit.ensureInitialized()`.
/// **SPIKE ONLY — MUST NOT BE MERGED TO `master`.**
Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  final opts = _parseArgs(args);
  final dataDirPath = opts['data-dir'] ??
      Platform.environment['ECHO_SPIKE_DATA_DIR'] ??
      Directory.systemTemp.createTempSync('echo_issue156_spike_mf_').path;
  final dataDir = Directory(dataDirPath);
  if (!dataDir.existsSync()) {
    dataDir.createSync(recursive: true);
  }
  final mediaPath =
      opts['media'] ?? Platform.environment['ECHO_SPIKE_MEDIA'] ?? '';
  final srtPath = opts['srt'] ?? Platform.environment['ECHO_SPIKE_SRT'] ?? '';
  final logPath = opts['log'] ??
      Platform.environment['ECHO_SPIKE_LOG'] ??
      '${dataDir.path}${Platform.pathSeparator}spike_mf_telemetry.json';
  final mode = opts['mode'] ?? 'initial';
  final seekTargetMs = int.tryParse(opts['seek-ms'] ?? '12500') ?? 12500;

  final events = <Map<String, Object?>>[];
  final logFile = File(logPath);
  void flushLog(String phase, Map<String, Object?> snapshot) {
    events.add(<String, Object?>{
      'phase': phase,
      'ts': DateTime.now().toIso8601String(),
      ...snapshot,
    });
    logFile.parent.createSync(recursive: true);
    logFile.writeAsStringSync(
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'spike': 'issue156_mf_playback_kernel',
        'mediaKitInitialized': false,
        'mode': mode,
        'mediaPath': mediaPath,
        'dataDir': dataDir.path,
        'seekTargetMs': seekTargetMs,
        'latestPhase': phase,
        'latest': snapshot,
        'eventCount': events.length,
        'events': events.length > 40
            ? events.sublist(events.length - 40)
            : events,
      }),
      flush: true,
    );
  }

  final mfAdapter = MfPlaybackTransportAdapter(
    onTelemetry: (snap) {
      // Throttle stream logging to phase milestones and periodic samples.
      if (events.isEmpty ||
          events.length < 5 ||
          events.last['isPlaying'] != snap['isPlaying'] ||
          events.last['videoWidth'] != snap['videoWidth'] ||
          ((snap['framesTransferred'] as int? ?? 0) -
                      (events.last['framesTransferred'] as int? ?? 0))
                  .abs() >=
              15) {
        flushLog('state_update', snap);
      }
    },
  );
  final fakeThumbPort = InMemoryFrameThumbnailPort();
  final bundle = SqliteStorageBundle.open(rootDir: dataDir);
  await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
  await bundle.lifecycle.pinForegroundLibrary(StudyLibraryId.en);
  final legacyDb = EchoDatabase.inMemory();

  final launchRequest = PlayerLaunchRequest(
    mediaId: 'spike-mf-timecode-mp4',
    title: 'MF Spike — ${File(mediaPath).uri.pathSegments.last}',
    sourceScheme: 'local',
    sourceUri: mediaPath,
    cues: _loadSrtCues(srtPath),
    initialPositionMs: 0,
    primaryLanguageCode: 'en',
    primarySlotLabel: 'timecode_test_en.srt',
  );

  final baseOverrides = buildRootProviderOverrides(
    database: legacyDb,
    storageBundle: bundle,
    initialActiveLibraryId: StudyLibraryId.en,
    storageRoot: dataDir,
    playbackTransport: mfAdapter,
    frameThumbnailPort: fakeThumbPort,
    clipTimelineStrategy: const MagneticClipTimelineStrategy(),
    hostOs: detectHostOperatingSystem(),
    hostFormFactor: DeviceFormFactor.desktop,
    seedBundledDemo: false,
    onboardingCompleted: true,
  );

  runApp(
    ProviderScope(
      overrides: <Override>[
        ...baseOverrides,
        videoSurfaceWidgetBuilderProvider.overrideWithValue(buildMfVideoSurface),
      ],
      child: _SpikeMfApp(
        request: launchRequest,
        mfAdapter: mfAdapter,
        mode: mode,
        seekTargetMs: seekTargetMs,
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
    return const <PlayerCueItem>[];
  }
  final parsed = FormatParser.parse(
    rawText: File(srtPath).readAsStringSync(),
    fileName: 'cues.srt',
  );
  if (parsed.isErr) return const <PlayerCueItem>[];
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

class _SpikeMfApp extends ConsumerStatefulWidget {
  const _SpikeMfApp({
    required this.request,
    required this.mfAdapter,
    required this.mode,
    required this.seekTargetMs,
    required this.onFlushLog,
  });

  final PlayerLaunchRequest request;
  final MfPlaybackTransportAdapter mfAdapter;
  final String mode;
  final int seekTargetMs;
  final void Function(String phase, Map<String, Object?> snapshot) onFlushLog;

  @override
  ConsumerState<_SpikeMfApp> createState() => _SpikeMfAppState();
}

class _SpikeMfAppState extends ConsumerState<_SpikeMfApp> {
  Timer? _statusTimer;
  String _phaseLabel = 'init';
  String _statusText = 'SPIKE: Windows Media Foundation (media_kit OFF)';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_runMode()));
    _statusTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (!mounted) return;
      final snap = widget.mfAdapter.telemetrySnapshot();
      final posMs = snap['positionMs'] as int? ?? 0;
      final durMs = snap['durationMs'] as int? ?? 0;
      final frames = snap['framesTransferred'] as int? ?? 0;
      final playing = snap['isPlaying'] == true;
      final w = snap['videoWidth'] as int? ?? 0;
      final h = snap['videoHeight'] as int? ?? 0;
      final tex = snap['textureId'];
      setState(() {
        _statusText =
            'SPIKE [$_phaseLabel] | MF IMFMediaEngine (no libmpv) | tex=$tex '
            '${w}x$h | frames=$frames | playing=$playing | pos=${posMs}ms / ${durMs}ms';
      });
    });
  }

  Future<void> _runMode() async {
    // Wait for IntensivePlayerView to call open() via PlaybackTransportPort.
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;
    _phaseLabel = 'opened';
    widget.onFlushLog('opened', widget.mfAdapter.telemetrySnapshot());

    if (widget.mode == 'play_pause_seek') {
      // Hold briefly after initial open so the paused first frame is clearly captured.
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      await widget.mfAdapter.play();
      _phaseLabel = 'playing';
      widget.onFlushLog('playing_started', widget.mfAdapter.telemetrySnapshot());
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      if (!mounted) return;
      widget.onFlushLog('playing_advanced', widget.mfAdapter.telemetrySnapshot());

      await widget.mfAdapter.pause();
      _phaseLabel = 'paused';
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (!mounted) return;
      final pauseSnap1 = widget.mfAdapter.telemetrySnapshot();
      widget.onFlushLog('paused_1', pauseSnap1);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      if (!mounted) return;
      final pauseSnap2 = widget.mfAdapter.telemetrySnapshot();
      widget.onFlushLog('paused_2', pauseSnap2);

      await widget.mfAdapter.seek(Duration(milliseconds: widget.seekTargetMs));
      final seekDeadline = DateTime.now().add(const Duration(seconds: 4));
      while (mounted && DateTime.now().isBefore(seekDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final snap = widget.mfAdapter.telemetrySnapshot();
        if (snap['isSeeking'] == false &&
            (snap['seekEventCount'] as int? ?? 0) >= 1) {
          break;
        }
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      _phaseLabel = 'seeked_${widget.seekTargetMs}ms';
      widget.onFlushLog('seeked', widget.mfAdapter.telemetrySnapshot());
    } else if (widget.mode == 'play') {
      await widget.mfAdapter.play();
      _phaseLabel = 'playing';
      widget.onFlushLog('playing_started', widget.mfAdapter.telemetrySnapshot());
    } else if (widget.mode == 'seek') {
      await widget.mfAdapter.pause();
      await widget.mfAdapter.seek(Duration(milliseconds: widget.seekTargetMs));
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (!mounted) return;
      _phaseLabel = 'seeked_${widget.seekTargetMs}ms';
      widget.onFlushLog('seeked', widget.mfAdapter.telemetrySnapshot());
    }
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
      title: 'Echo Speak — Issue #156 Spike (Media Foundation)',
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
                _statusText,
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
