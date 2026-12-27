import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_dictionary_port.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_f2_02_root_wiring_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('cueGlossBatchExecutorProvider fails fast when not overridden', () {
    final bare = ProviderContainer();
    addTearDown(bare.dispose);
    expect(
      () => bare.read(cueGlossBatchExecutorProvider),
      throwsA(
        isA<UnboundPortError>().having(
          (e) => e.portName,
          'portName',
          'cueGlossBatchExecutor',
        ),
      ),
    );
  });

  test(
    'composition root defaults blindGlossPreAnalyzerProvider to fail-closed unavailable executor and invalidates on library/gloss/pack switches',
    () async {
      final root = await bootstrapEchoCompositionRoot(
          dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);

      expect(
        root.container.read(cueGlossBatchExecutorProvider),
        isA<UnavailableCueGlossBatchExecutor>(),
      );

      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);
      final revEn = SubtitleRevision.create(
        studyLanguage: StudyLibraryId.en,
        mediaId: 'm-1',
        primaryTrackBindingId: 'b-1',
        effectiveSubtitleDigest: 'd-1',
        glossLanguage: LanguageTag('zh-CN'),
        activeResourcePackVersion: null,
      ).valueOrNull!;
      final track = PreAnalysisTrackInput(
        subtitleRevision: revEn,
        userLevel: ObjectiveCefrLevel.a2,
        cues: const <PreAnalysisCueInput>[
          PreAnalysisCueInput(cueId: 'cue-0', cueIndex: 0, text: 'hello world'),
        ],
      );

      // Without a certified pack installed, pre-analysis fails closed cleanly.
      final unavailableRes = await analyzer.startFullTrack(track).result;
      expect(unavailableRes.isErr, isTrue);
      expect(
        unavailableRes.errorOrNull?.code,
        EchoErrorCode.resourceUnavailable,
      );
      expect(analyzer.getReadySnapshot(revEn, 'cue-0'), isNull);

      // Changing active study library cancels active handle immediately.
      final h1 = analyzer.startFullTrack(track);
      root.container.read(activeStudyLibraryIdProvider.notifier).state =
          StudyLibraryId.es;
      expect(h1.cancelToken.isCancelled, isTrue);
      await h1.result;

      // Changing gloss (native) language cancels active handle immediately.
      final h2 = analyzer.startFullTrack(track);
      root.container.read(settingsNativeLanguageProvider.notifier).state = 'ja';
      expect(h2.cancelToken.isCancelled, isTrue);
      await h2.result;

      // Refreshing semantic resource pack cancels active handle immediately.
      final h3 = analyzer.startFullTrack(track);
      root.container
          .read(semanticResourcePackRefreshTickProvider.notifier)
          .state++;
      expect(h3.cancelToken.isCancelled, isTrue);
      await h3.result;
    },
  );
}
