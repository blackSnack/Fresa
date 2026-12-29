import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/adapters/dictionary_basic_gloss_adapter.dart';
import 'package:echo_app/src/device_identity_source.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:engine_srs/engine_srs.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

/// Shared `EchoApp` test bootstrap helper encapsulating required ADR-0005
/// [DeviceClass] overrides (`hostOs` + `hostFormFactor`) so widget and
/// integration tests never fail on missing device-identity providers (#308).
List<Override> buildEchoAppTestOverrides({
  HostOperatingSystem hostOs = HostOperatingSystem.windows,
  DeviceFormFactor hostFormFactor = DeviceFormFactor.desktop,
  DevicePreviewOverride? initialDebugDeviceOverride,
  EchoDatabase? database,
  SqliteStorageBundle? storageBundle,
  BackgroundTaskCenterPort? backgroundTaskCenter,
  StudyLibraryId? initialActiveLibraryId,
  LanguagePackRegistry? languagePackRegistry,
  Map<StudyLibraryId, DictionaryPort>? dictionaryAdaptersByLanguage,
  BasicLexiconGlossPort? basicLexiconGlossPort,
  Map<StudyLibraryId, BasicLexiconMetadata>? basicLexiconMetadataByLanguage,
  LanguageBlindAdapterRegistry? languageBlindAdapterRegistry,
  LanguageResourcePackPort? languageResourcePackPort,
  LemmaDifficultyPort? lemmaDifficultyPort,
  ContextSenseResolverPort? contextSenseResolverPort,
  ContextGlossPort? contextGlossPort,
  CueGlossBatchExecutor? cueGlossBatchExecutor,
  bool enableCandidateSemanticPack = false,
  DomainEventBus? eventBus,
  Directory? storageRoot,
  CoreEnDictionary? coreEnDictionary,
  SqliteBaseEnLexiconBackend? baseEnLexicon,
  EchoLogger? logger,
  AssetStringLoader? assetStringLoader,
  IMediaEngine? mediaEngine,
  PlaybackTransportPort? playbackTransport,
  FrameThumbnailPort? frameThumbnailPort,
  AudioExtractionPort? audioExtractionPort,
  ClipTimelineStrategy? clipTimelineStrategy,
  MediaMetadataProbe? mediaMetadataProbe,
  LocalSubtitlePicker? localSubtitlePicker,
  LocalMediaPicker? localMediaPicker,
  LocalFolderPicker? localFolderPicker,
  LocalGalleryPicker? localGalleryPicker,
  PronunciationSpeaker? pronunciationSpeaker,
  AudioExtractor? audioExtractor,
  ReviewSchedulerPort? reviewScheduler,
  http.Client? vfsHttpClient,
  ServiceProviderRegistry? contentProviderRegistry,
  SmbTransport? smbTransport,
  SecurityBookmarkService? securityBookmarkService,
  AudioSessionPlatformBridge? audioSessionBridge,
  ShadowAudioRecorder? shadowAudioRecorder,
  Future<void> Function(Uint8List m4aBytes, double speed)? onPlayCasAudioBytes,
  bool animateDictationBreathing = false,
  ThemeMode? initialThemeMode,
  String? initialStyleId,
  Locale? initialLocale,
  String? initialNativeLanguageCode,
  DictationSfxSettings? initialDictationSfx,
  CefrLevel? initialCefrLevel,
  VocabRecognitionPrefs? initialVocabPrefs,
  CoverScraperSettings? initialCoverScraperSettings,
  StudyPlaybackSettings? initialStudyPlayback,
  bool onboardingCompleted = true,
  bool seedBundledDemo = true,
  Future<List<InternetAddress>> Function(String host)? outboundDnsLookup,
  List<Override> extraOverrides = const <Override>[],
}) {
  return <Override>[
    ...buildRootProviderOverrides(
      hostOs: hostOs,
      hostFormFactor: hostFormFactor,
      initialDebugDeviceOverride: initialDebugDeviceOverride,
      database: database,
      storageBundle: storageBundle,
      backgroundTaskCenter: backgroundTaskCenter,
      initialActiveLibraryId: initialActiveLibraryId,
      languagePackRegistry: languagePackRegistry,
      dictionaryAdaptersByLanguage: dictionaryAdaptersByLanguage,
      basicLexiconGlossPort: basicLexiconGlossPort,
      basicLexiconMetadataByLanguage: basicLexiconMetadataByLanguage,
      languageBlindAdapterRegistry: languageBlindAdapterRegistry,
      languageResourcePackPort: languageResourcePackPort,
      lemmaDifficultyPort: lemmaDifficultyPort,
      contextSenseResolverPort: contextSenseResolverPort,
      contextGlossPort: contextGlossPort,
      cueGlossBatchExecutor: cueGlossBatchExecutor,
      enableCandidateSemanticPack: enableCandidateSemanticPack,
      eventBus: eventBus,
      storageRoot: storageRoot,
      coreEnDictionary: coreEnDictionary,
      baseEnLexicon: baseEnLexicon,
      logger: logger,
      assetStringLoader: assetStringLoader,
      mediaEngine: mediaEngine,
      playbackTransport: playbackTransport,
      frameThumbnailPort: frameThumbnailPort,
      audioExtractionPort: audioExtractionPort,
      clipTimelineStrategy: clipTimelineStrategy,
      mediaMetadataProbe: mediaMetadataProbe,
      localSubtitlePicker: localSubtitlePicker,
      localMediaPicker: localMediaPicker,
      localFolderPicker: localFolderPicker,
      localGalleryPicker: localGalleryPicker,
      pronunciationSpeaker: pronunciationSpeaker,
      audioExtractor: audioExtractor,
      reviewScheduler: reviewScheduler,
      vfsHttpClient: vfsHttpClient,
      contentProviderRegistry: contentProviderRegistry,
      smbTransport: smbTransport,
      securityBookmarkService: securityBookmarkService,
      audioSessionBridge: audioSessionBridge,
      shadowAudioRecorder: shadowAudioRecorder,
      onPlayCasAudioBytes: onPlayCasAudioBytes,
      animateDictationBreathing: animateDictationBreathing,
      initialThemeMode: initialThemeMode,
      initialStyleId: initialStyleId,
      initialLocale: initialLocale,
      initialNativeLanguageCode: initialNativeLanguageCode,
      initialDictationSfx: initialDictationSfx,
      initialCefrLevel: initialCefrLevel,
      initialVocabPrefs: initialVocabPrefs,
      initialCoverScraperSettings: initialCoverScraperSettings,
      initialStudyPlayback: initialStudyPlayback,
      onboardingCompleted: onboardingCompleted,
      seedBundledDemo: seedBundledDemo,
      outboundDnsLookup: outboundDnsLookup,
    ),
    ...extraOverrides,
  ];
}

/// Resolves real host [HostOperatingSystem] and [DeviceFormFactor] for live
/// `integration_test/` suites running on real Windows/iOS/macOS hardware or
/// simulators.
Future<({HostOperatingSystem hostOs, DeviceFormFactor hostFormFactor})>
    resolveLiveHostDeviceIdentity() async {
  final hostOs = detectHostOperatingSystem();
  final hostFormFactor = await resolveHostDeviceFormFactor(osOverride: hostOs);
  return (hostOs: hostOs, hostFormFactor: hostFormFactor);
}

/// Wraps [EchoApp] inside a [ProviderScope] pre-wired with [overrides] (from
/// [buildEchoAppTestOverrides]) and an optional [builder] (e.g. viewport
/// wrapper or `RepaintBoundary`).
Widget buildEchoAppTestWidget({
  required List<Override> overrides,
  Widget Function(Widget app)? builder,
}) {
  const Widget app = EchoApp();
  return ProviderScope(
    overrides: overrides,
    child: builder != null ? builder(app) : app,
  );
}
