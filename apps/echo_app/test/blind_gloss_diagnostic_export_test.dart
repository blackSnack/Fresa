import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_settings/feature_settings.dart';
import 'package:flutter_test/flutter_test.dart';

const String _diagnosticFingerprint =
    'v2|mode=enhanced|base=-:-|pack=en-pack-1.0|model=-|adapter=en-blind-v2|lvl=A1|fam=0';

final class _FakeDictionaryPort implements DictionaryPort {
  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      Ok<String, EchoError>(surfaceWord.trim().toLowerCase());

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async =>
      const Ok<DictionaryEntryDetail?, EchoError>(null);
}

final class _DiagnosticPackPort implements LanguageResourcePackPort {
  const _DiagnosticPackPort();

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    final manifest = LanguageResourcePackManifest.create(
      studyLanguage: studyLanguage,
      packId: '${studyLanguage.value}-diagnostic',
      version: 'en-pack-1.0',
      glossLanguage: LanguageTag('zh-Hans'),
      noticeSha256: 'a' * 64,
      fileSha256s: <String, String>{'filter_data.json': 'b' * 64},
      expandedBytes: 128,
    ).valueOrNull!;
    return Ok<LanguageResourcePackAvailability, EchoError>(
      LanguageResourcePackAvailability.available(manifest: manifest),
    );
  }

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageFilterPackData, EchoError>(
        LanguageFilterPackData.empty(studyLanguage),
      );

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      const Ok<void, EchoError>(null);
}

final class _DiagnosticExecutor implements CueGlossBatchExecutor {
  bool failNextRun = false;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async {
    if (failNextRun) {
      failNextRun = false;
      return const Err<CueGlossSnapshot, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'injected pre-analysis failure',
        ),
      );
    }
    return CueGlossSnapshot.create(
      subtitleRevision: request.subtitleRevision,
      cueId: request.cueId,
      entries: const <CueGlossTokenSnapshot>[],
      computedAtMs: 5000,
    );
  }

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

SubtitleRevision _buildRevision({
  String mediaId = 'media-1',
  String fingerprint = _diagnosticFingerprint,
}) =>
    SubtitleRevision.create(
      studyLanguage: StudyLibraryId.en,
      mediaId: mediaId,
      primaryTrackBindingId: 'bind-1',
      effectiveSubtitleDigest: 'digest-1',
      glossLanguage: LanguageTag('zh-Hans'),
      activeResourcePackVersion: fingerprint,
    ).valueOrNull!;

PreAnalysisTrackInput _buildTrack(SubtitleRevision revision,
        {int cueCount = 2}) =>
    PreAnalysisTrackInput(
      subtitleRevision: revision,
      userLevel: ObjectiveCefrLevel.a1,
      cues: List<PreAnalysisCueInput>.generate(
        cueCount,
        (i) => PreAnalysisCueInput(
          cueId: 'cue-$i',
          cueIndex: i,
          text: 'quantum line $i',
        ),
      ),
    );

String _readExportArchive(String path) =>
    utf8.decode(gzip.decode(File(path).readAsBytesSync()));

void main() {
  late Directory tempDir;
  late EchoCompositionRoot root;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_315_diag_export_');
    root = await bootstrapEchoCompositionRoot(
      storageRoot: tempDir,
      dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
        StudyLibraryId.en: _FakeDictionaryPort(),
      },
      languageResourcePackPort: const _DiagnosticPackPort(),
      cueGlossBatchExecutor: _DiagnosticExecutor(),
      mediaEngine: FakeMediaEngine(),
      playbackTransport: InMemoryPlaybackTransportPort(),
      hostOs: HostOperatingSystem.windows,
      hostFormFactor: DeviceFormFactor.desktop,
      animateDictationBreathing: false,
    );
  });

  tearDown(() async {
    await root.dispose();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
    'existing settings diagnostic log export appends glossRevision and hydrated/recomputed/failed summary with zero new UI switches (Ref #315)',
    () async {
      final exportLogs = root.container.read(settingsExportLogsProvider);
      expect(exportLogs, isNotNull);

      // Export before any pre-analysis run still exposes the idle summary.
      final idleExport = await exportLogs!();
      expect(idleExport.isOk, isTrue);
      final idleText = _readExportArchive(idleExport.valueOrNull!);
      expect(idleText, contains(EchoLogger.diagnosticSummaryHeader));
      expect(
        idleText,
        contains(
          'blind_gloss glossRevision=none status=idle '
          'hydrated=0 recomputed=0 failed=0',
        ),
      );

      final rev = _buildRevision();
      final track = _buildTrack(rev, cueCount: 2);
      final analyzer = root.container.read(blindGlossPreAnalyzerProvider);

      final firstRun = await analyzer.startFullTrack(track).result;
      expect(firstRun.isOk, isTrue, reason: '${firstRun.errorOrNull}');
      final recomputedExport = await exportLogs();
      expect(recomputedExport.isOk, isTrue);
      final recomputedText = _readExportArchive(recomputedExport.valueOrNull!);
      expect(
        recomputedText,
        contains('blind_gloss glossRevision=$_diagnosticFingerprint'),
      );
      expect(recomputedText, contains('status=completed'));
      expect(recomputedText, contains('hydrated=0'));
      expect(recomputedText, contains('recomputed=2'));
      expect(recomputedText, contains('failed=0'));

      // Invalidate in-memory state only; the next run must hydrate persisted
      // rows from SQLite and report hydrated counts without recomputation.
      await analyzer.invalidateRevision(revision: rev, purgeCache: false);
      final hydratedRun = await analyzer.startFullTrack(track).result;
      expect(hydratedRun.isOk, isTrue);
      final hydratedExport = await exportLogs();
      final hydratedText = _readExportArchive(hydratedExport.valueOrNull!);
      expect(
        hydratedText,
        contains('blind_gloss glossRevision=$_diagnosticFingerprint'),
      );
      expect(hydratedText, contains('status=completed'));
      expect(hydratedText, contains('hydrated=2'));
      expect(hydratedText, contains('recomputed=0'));
      expect(hydratedText, contains('failed=0'));

      // Injected error path surfaces a failed run and failed counter in export.
      final diagnosticExecutor = root.container.read(
        cueGlossBatchExecutorProvider,
      ) as _DiagnosticExecutor;
      diagnosticExecutor.failNextRun = true;
      final failingRev = _buildRevision(mediaId: 'media-fail');
      final failedRun = await analyzer
          .startFullTrack(_buildTrack(failingRev, cueCount: 1))
          .result;
      expect(failedRun.isErr, isTrue);
      final failedExport = await exportLogs();
      final failedText = _readExportArchive(failedExport.valueOrNull!);
      expect(
        failedText,
        contains('blind_gloss glossRevision=$_diagnosticFingerprint'),
      );
      expect(failedText, contains('status=failed'));
      expect(failedText, contains('failed=1'));
      expect(failedText, contains('lastError=storageError'));
    },
  );
}
