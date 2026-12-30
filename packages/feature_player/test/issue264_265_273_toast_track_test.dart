import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

final class _CompleterEnvelopeExtractor implements MediaAudioEnvelopeExtractor {
  Completer<Result<AudioSpeechEnvelope, EchoError>> completer =
      Completer<Result<AudioSpeechEnvelope, EchoError>>();
  CancelToken? lastCancelToken;

  @override
  Future<Result<AudioSpeechEnvelope, EchoError>> extractSpeechEnvelope({
    required String sourceUri,
    int maxDurationMs = 0,
    int frameMs = 100,
    Map<String, String>? httpHeaders,
    String? audioTrackId,
    int delayMs = 0,
    int gainDb = 0,
    List<AudioProbeWindow> probeWindows = const <AudioProbeWindow>[],
    List<AudioProbeWindow> fallbackProbeWindows = const <AudioProbeWindow>[],
    CancelToken? cancelToken,
    void Function(TaskProgress)? onProgress,
  }) {
    lastCancelToken = cancelToken;
    return completer.future;
  }
}

void main() {
  const sampleEnSrt = '1\n00:00:01,000 --> 00:00:03,000\nHello Echo.\n';
  const sampleZhSrt = '1\n00:00:01,000 --> 00:00:03,000\n你好，回声。\n';

  Widget buildSheetHarness({
    required InMemorySubtitleRepository repo,
    required FakeMediaEngine engine,
    required MediaAudioEnvelopeExtractor extractor,
    required DeviceClass deviceClass,
    Brightness brightness = Brightness.light,
    Key? sheetKey,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: brightness);
    return ProviderScope(
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(engine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults(),
        ),
        subtitleRepositoryProvider.overrideWithValue(repo),
        playerAudioEnvelopeExtractorProvider.overrideWithValue(extractor),
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, brightness),
          home: Scaffold(
            body: SubtitleTrackManagerSheet(
              key: sheetKey,
              mediaId: 'm-264-265',
              repository: PlayerSubtitleTrackFacade(repo),
              sourceUri: '/tmp/demo.mp4',
              pickLocalSubtitle: () async => null,
              onTrackUpdated: (_) {},
            ),
          ),
        ),
      ),
    );
  }

  testWidgets(
      '#264/#265 primary and secondary slots share identical compact auto-align icon across iPhone/small phone/iPad/Windows with zero overflow or estimate button',
      (tester) async {
    final repo = InMemorySubtitleRepository();
    await repo.bindLocalSubtitle(
      mediaId: 'm-264-265',
      slot: SubtitleSlot.primaryTarget,
      fileName: 'Demo.en.srt',
      bytes: Uint8List.fromList(utf8.encode(sampleEnSrt)),
      languageCode: 'en',
    );
    await repo.bindLocalSubtitle(
      mediaId: 'm-264-265',
      slot: SubtitleSlot.secondaryNative,
      fileName: 'Demo.zh.srt',
      bytes: Uint8List.fromList(utf8.encode(sampleZhSrt)),
      languageCode: 'zh',
    );
    final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
    addTearDown(engine.dispose);
    final extractor = _CompleterEnvelopeExtractor();

    final variants = <({String label, Size size, DeviceClass device})>[
      (
        label: 'small phone',
        size: const Size(320, 568),
        device: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
      ),
      (
        label: 'iPhone portrait',
        size: const Size(390, 844),
        device: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
      ),
      (
        label: 'iPad portrait',
        size: const Size(768, 1024),
        device: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.tablet,
          orientation: ScreenOrientation.portrait,
        ),
      ),
      (
        label: 'Windows desktop',
        size: const Size(1280, 800),
        device: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
      ),
    ];

    for (final v in variants) {
      await tester.binding.setSurfaceSize(v.size);
      await tester.pumpWidget(
        buildSheetHarness(
          repo: repo,
          engine: engine,
          extractor: extractor,
          deviceClass: v.device,
          sheetKey: UniqueKey(),
        ),
      );
      await tester.pumpAndSettle();

      // Primary slot
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_primary_slot_card')),
      );
      await tester.pumpAndSettle();
      final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
      final plusBtn = find.byKey(const ValueKey<String>('sub_offset_plus_btn'));
      expect(alignBtn, findsOneWidget, reason: v.label);
      expect(
        find.byKey(
          const ValueKey<String>('sub_estimate_secondary_from_primary_btn'),
        ),
        findsNothing,
        reason: v.label,
      );
      expect(find.text('按主轨估算偏移'), findsNothing, reason: v.label);
      expect(find.text('自动对齐'), findsNothing, reason: v.label);
      final primarySize = tester.getSize(alignBtn);
      expect(primarySize, const Size(32, 28), reason: v.label);
      expect(
        tester.getCenter(alignBtn).dy,
        closeTo(tester.getCenter(plusBtn).dy, 0.5),
        reason: v.label,
      );
      expect(tester.takeException(), isNull, reason: v.label);

      // Secondary slot
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_secondary_slot_card')),
      );
      await tester.pumpAndSettle();
      expect(alignBtn, findsOneWidget, reason: v.label);
      expect(
        find.byKey(
          const ValueKey<String>('sub_estimate_secondary_from_primary_btn'),
        ),
        findsNothing,
        reason: v.label,
      );
      expect(find.text('按主轨估算偏移'), findsNothing, reason: v.label);
      expect(find.text('自动对齐'), findsNothing, reason: v.label);
      expect(tester.getSize(alignBtn), primarySize, reason: v.label);
      expect(
        tester.getCenter(alignBtn).dy,
        closeTo(tester.getCenter(plusBtn).dy, 0.5),
        reason: v.label,
      );
      expect(tester.takeException(), isNull, reason: v.label);
    }

    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
      '#264/#265 auto-align icon has accessible label, shows spinner while running, cancels cleanly with single warning toast and zero layout shift',
      (tester) async {
    final semanticsHandle = tester.ensureSemantics();

    final repo = InMemorySubtitleRepository();
    await repo.bindLocalSubtitle(
      mediaId: 'm-264-265',
      slot: SubtitleSlot.primaryTarget,
      fileName: 'Demo.en.srt',
      bytes: Uint8List.fromList(utf8.encode(sampleEnSrt)),
      languageCode: 'en',
    );
    final engine = FakeMediaEngine(duration: const Duration(seconds: 30));
    addTearDown(engine.dispose);
    final extractor = _CompleterEnvelopeExtractor();

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      buildSheetHarness(
        repo: repo,
        engine: engine,
        extractor: extractor,
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.ios,
          formFactor: DeviceFormFactor.phone,
          orientation: ScreenOrientation.portrait,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('sub_primary_slot_card')),
    );
    await tester.pumpAndSettle();

    final alignBtn = find.byKey(const ValueKey<String>('sub_auto_align_btn'));
    final importBtn =
        find.byKey(const ValueKey<String>('sub_import_local_btn'));
    final beforeTopLeft = tester.getTopLeft(importBtn);
    expect(tester.getSemantics(alignBtn).label, contains('自动对齐'));

    // Start alignment -> spinner appears, button stays 32x28, label switches to cancel.
    await tester.tap(alignBtn);
    await tester.pump();
    expect(
      find.descendant(
        of: alignBtn,
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(alignBtn), const Size(32, 28));
    expect(tester.getSemantics(alignBtn).label, contains('取消自动对齐'));
    expect(tester.getTopLeft(importBtn), beforeTopLeft);

    // Tap again to cancel -> single top warning toast, zero inline text, zero shift.
    await tester.tap(alignBtn);
    await tester.pump();
    expect(extractor.lastCancelToken?.isCancelled, isTrue);
    expect(
      find.byKey(const ValueKey<String>('echo_overlay_toast')),
      findsOneWidget,
    );
    expect(find.text('已取消自动对齐'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('sub_align_status_text')),
      findsNothing,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.getTopLeft(importBtn), beforeTopLeft);

    // Disposing the sheet clears the toast it created.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(
      find.byKey(const ValueKey<String>('echo_overlay_toast')),
      findsNothing,
    );

    if (!extractor.completer.isCompleted) {
      extractor.completer.complete(
        const Err<AudioSpeechEnvelope, EchoError>(
          EchoError(code: EchoErrorCode.cancelled, message: 'cancelled'),
        ),
      );
    }
    semanticsHandle.dispose();
  });

  testWidgets(
      '#273 ShadowingStudioPanel omits inline shadow_error_banner so record control never jumps',
      (tester) async {
    final fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    addTearDown(fakeEngine.dispose);
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

    Widget wrap({CueAudioPlaybackState? originalAudioState}) {
      return ProviderScope(
        overrides: <Override>[
          ...requiredFakePlayerPortOverrides(),
          playerMediaEngineProvider.overrideWithValue(fakeEngine),
          audioSessionBridgeProvider
              .overrideWithValue(FakeAudioSessionBridge()),
        ],
        child: EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.ios,
            formFactor: DeviceFormFactor.phone,
            orientation: ScreenOrientation.portrait,
          ),
          child: MaterialApp(
            theme: buildEchoTheme(tokens, Brightness.light),
            home: Scaffold(
              body: ShadowingStudioPanel(
                cueIndex: 0,
                cueText: 'Hello world.',
                originalAudioState: originalAudioState,
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(wrap());
    await tester.pumpAndSettle();
    final recordBtn = find.byKey(const ValueKey<String>('shadow_record_btn'));
    final beforeTopLeft = tester.getTopLeft(recordBtn);

    await tester.pumpWidget(
      wrap(
        originalAudioState: const CueAudioPlaybackState(
          status: CueAudioPlaybackStatus.error,
          errorMessage: '未检测到有效录音，请检查麦克风或输入设备设置',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('shadow_error_banner')),
      findsNothing,
    );
    expect(tester.getTopLeft(recordBtn), beforeTopLeft);
  });
}
