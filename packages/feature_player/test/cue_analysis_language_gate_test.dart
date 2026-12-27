import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_audio_shadow/engine_audio_shadow.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_player_ports.dart';

const BaseLanguagePack _syntheticFrenchPack = BaseLanguagePack(
  code: 'fr',
  displayNameZh: '法语',
  nativeName: 'Français',
  hasSemanticSupport: false,
  audioTagAliases: <String>{'fr', 'fra'},
  subtitleTagAliases: <String>{'fr', 'fra'},
  semanticUnavailableNoticeZh: '法语离线词汇难度分析暂不可用，手动点词不受影响',
  levels: <LanguageLevelEntry>[
    LanguageLevelEntry(
      cefrLevel: CefrLevel.a1,
      displayLabel: 'A1',
      descriptorZh: '入门',
    ),
  ],
);

final class _SpyDictionaryPort implements DictionaryPort {
  final List<({StudyLibraryId lang, String surface})> calls =
      <({StudyLibraryId lang, String surface})>[];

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
  }) async {
    calls.add((lang: studyLanguage, surface: surfaceWord));
    return Err<DictionaryEntryDetail?, EchoError>(
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
        cause: ResourceUnavailableReason.packMissing,
      ),
    );
  }
}

LanguageResourcePackAvailability _makePack({
  required StudyLibraryId studyLanguage,
  String version = '1.0.0',
  String glossLanguage = 'zh-CN',
}) {
  return LanguageResourcePackAvailability.available(
    manifest: LanguageResourcePackManifest.create(
      studyLanguage: studyLanguage,
      packId: '${studyLanguage.value}-synthetic-pack',
      version: version,
      glossLanguage: LanguageTag(glossLanguage),
      noticeSha256: 'a' * 64,
      fileSha256s: <String, String>{
        LanguageResourcePackManifest.filterDataFileName: 'b' * 64,
      },
      expandedBytes: 256,
    ).valueOrNull!,
  );
}

final class _SyntheticFrBatchExecutor implements CueGlossBatchExecutor {
  _SyntheticFrBatchExecutor(this.snapshot);

  final CueGlossSnapshot snapshot;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async =>
      Ok<CueGlossSnapshot, EchoError>(snapshot);

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}

final class _FakePackPort implements LanguageResourcePackPort {
  _FakePackPort(this.availability);

  final LanguageResourcePackAvailability availability;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageResourcePackAvailability, EchoError>(availability);

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async =>
      Ok<LanguageFilterPackData, EchoError>(
        LanguageFilterPackData.empty(availability.studyLanguage),
      );

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      const Ok<void, EchoError>(null);
}

void main() {
  const desktopClass = DeviceClass(
    os: HostOperatingSystem.windows,
    formFactor: DeviceFormFactor.desktop,
    orientation: ScreenOrientation.landscape,
  );
  const phoneClass = DeviceClass(
    os: HostOperatingSystem.ios,
    formFactor: DeviceFormFactor.phone,
    orientation: ScreenOrientation.portrait,
  );

  late FakeMediaEngine fakeEngine;
  late FakePronunciationSpeaker fakeSpeaker;
  late InMemoryLanguageProfileService profileService;
  late _SpyDictionaryPort spyDict;
  late int coreEnDictReadCount;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    fakeSpeaker = FakePronunciationSpeaker();
    profileService = InMemoryLanguageProfileService();
    spyDict = _SpyDictionaryPort();
    coreEnDictReadCount = 0;
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildHarness({
    required Widget child,
    DeviceClass deviceClass = desktopClass,
    StudyLibraryId studyLanguage = StudyLibraryId.en,
    LanguagePackRegistry? registry,
    CoreEnDictionary? enDict,
    List<Override> extraOverrides = const <Override>[],
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      key: UniqueKey(),
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        languagePackRegistryProvider.overrideWithValue(
          registry ?? LanguagePackRegistry.defaults().withPack(_syntheticFrenchPack),
        ),
        coreEnDictionaryProvider.overrideWith((ref) {
          coreEnDictReadCount++;
          final dict = enDict ?? CoreEnDictionary.inMemory();
          if (enDict == null) ref.onDispose(dict.dispose);
          return dict;
        }),
        dictionaryPortProvider.overrideWith((_) => spyDict),
        playerActiveLibraryIdProvider.overrideWith((_) => studyLanguage),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        languageProfileServiceProvider.overrideWithValue(profileService),
        pronunciationSpeakerProvider.overrideWithValue(fakeSpeaker),
        ...extraOverrides,
      ],
      child: EchoDeviceClassScope(
        deviceClass: deviceClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(body: child),
        ),
      ),
    );
  }

  PlayerLaunchRequest makeRequest({
    required String mediaId,
    required String text,
    String primaryLanguageCode = 'es',
    SubtitleLanguageMatchStatus matchStatus =
        SubtitleLanguageMatchStatus.matched,
    String? bindingId,
    String? digest,
  }) =>
      PlayerLaunchRequest(
        mediaId: mediaId,
        title: 'Cue Gate Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: primaryLanguageCode,
        primaryLanguageMatchStatus: matchStatus,
        primaryTrackBindingId: bindingId,
        effectiveSubtitleDigest: digest,
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 500,
            endMs: 5000,
            text: text,
            translation: '测试译文',
          ),
        ],
      );

  group('F2-01C three-view analyzeCue language-pack capability gating', () {
    testWidgets(
      'non-EN (es / ja / zh / ko / synthetic fr / unregistered xx) and mismatch never read coreEnDictionaryProvider or fabricate English CEFR across all 3 views',
      (tester) async {
        // Seed an English homograph ('pain' = bread in FR, 'pan' = bread in ES)
        // that old CefrAnalyzer would wrongly tag as English C1/B2!
        final enDict = CoreEnDictionary.inMemory()
          ..upsertEntries(const <DictEntry>[
            DictEntry(
              lemma: 'pain',
              cefr: CefrLevel.c2,
              ipaUk: '/peɪn/',
              ipaUs: '/peɪn/',
              pos: 'n.',
              meaningZh: '疼痛',
              meaningEn: 'physical suffering',
            ),
            DictEntry(
              lemma: 'hablando',
              cefr: CefrLevel.c1,
              ipaUk: '',
              ipaUs: '',
              pos: 'n.',
              meaningZh: '假英语词条',
              meaningEn: 'fake english',
            ),
          ]);
        addTearDown(enDict.dispose);

        final esReq = makeRequest(
          mediaId: 'm-es',
          text: '♪ pain — hablando 😊',
          primaryLanguageCode: 'es',
        );

        // 1. Desktop IntensivePlayerView (ES) preserves standalone punctuation/symbols/emoji
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.es,
            enDict: enDict,
            child: IntensivePlayerView(
              key: const ValueKey<String>('es_desktop'),
              request: esReq,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('C2'), findsNothing);
        expect(find.text('C1'), findsNothing);
        expect(find.text('♪'), findsOneWidget);
        expect(find.text('—'), findsOneWidget);
        expect(find.text('😊'), findsOneWidget);

        // Switch to Blind Mode: non-EN without semantic pack masks words cleanly (no fake English reveals),
        // while keeping standalone punctuation/symbols visible.
        await tester
            .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
        await tester.pump();
        await tester
            .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('hablando'), findsNothing);
        expect(find.text('♪'), findsOneWidget);
        expect(find.text('—'), findsOneWidget);
        expect(find.text('😊'), findsOneWidget);

        // 2. FullscreenPlayerOverlay (ES)
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.es,
            enDict: enDict,
            child: FullscreenPlayerOverlay(
              key: const ValueKey<String>('es_fs'),
              request: esReq,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('C2'), findsNothing);
        expect(find.text('C1'), findsNothing);
        expect(find.text('♪'), findsOneWidget);
        expect(find.text('—'), findsOneWidget);
        expect(find.text('😊'), findsOneWidget);

        // 3. SentenceStudySheet (ES, JA, synthetic FR, unregistered XX)
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.es,
            enDict: enDict,
            child: SentenceStudySheet(
              cue: esReq.cues.first,
              mediaId: esReq.mediaId,
              languageCode: 'es',
              libraryId: StudyLibraryId.es,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('C2'), findsNothing);
        expect(find.text('C1'), findsNothing);
        expect(find.textContaining('离线语义能力暂不可用'), findsOneWidget);

        // JA / ZH / KO show zero EN reads and pack-tokenized rows without CEFR.
        for (final entry in <({StudyLibraryId id, String text, String token})>[
          (id: StudyLibraryId.ja, text: '学生です。', token: '学生'),
          (id: StudyLibraryId('zh'), text: '你好世界。', token: '你好世界'),
          (id: StudyLibraryId('ko'), text: '안녕하세요 친구', token: '안녕하세요'),
        ]) {
          final req = makeRequest(
            mediaId: 'm-${entry.id.value}',
            text: entry.text,
            primaryLanguageCode: entry.id.value,
          );
          await tester.pumpWidget(
            buildHarness(
              deviceClass: desktopClass,
              studyLanguage: entry.id,
              enDict: enDict,
              child: SentenceStudySheet(
                cue: req.cues.first,
                mediaId: req.mediaId,
                languageCode: entry.id.value,
                libraryId: entry.id,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(coreEnDictReadCount, 0);
          expect(find.text('C2'), findsNothing);
          expect(find.text('C1'), findsNothing);
          expect(find.text(entry.token), findsOneWidget);
        }

        // Synthetic FR shows pack-specific unavailable notice and 0 EN reads.
        final frId = StudyLibraryId('fr');
        final frReq = makeRequest(
          mediaId: 'm-fr',
          text: 'pain parler',
          primaryLanguageCode: 'fr',
        );
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: frId,
            enDict: enDict,
            child: SentenceStudySheet(
              cue: frReq.cues.first,
              mediaId: frReq.mediaId,
              languageCode: 'fr',
              libraryId: frId,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.textContaining('法语离线词汇难度分析暂不可用'), findsOneWidget);
        expect(find.text('C2'), findsNothing);

        // Unregistered XX on Phone & SentenceStudySheet: 0 EN reads and explicit notice.
        final xxId = StudyLibraryId('xx');
        final xxReq = makeRequest(
          mediaId: 'm-xx',
          text: 'pain parler',
          primaryLanguageCode: 'xx',
        );
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: phoneClass,
            studyLanguage: xxId,
            enDict: enDict,
            child: IntensivePlayerView(
              key: const ValueKey<String>('xx_phone'),
              request: xxReq,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('C2'), findsNothing);

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: xxId,
            enDict: enDict,
            child: SentenceStudySheet(
              cue: xxReq.cues.first,
              mediaId: xxReq.mediaId,
              languageCode: 'xx',
              libraryId: xxId,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.textContaining('暂不支持'), findsOneWidget);
        expect(find.text('pain'), findsNothing);

        // Mismatch across Desktop: 0 EN reads.
        final mismatchReq = makeRequest(
          mediaId: 'm-mismatch',
          text: 'pain',
          primaryLanguageCode: 'es',
          matchStatus: SubtitleLanguageMatchStatus.mismatch,
        );
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.en,
            enDict: enDict,
            child: IntensivePlayerView(
              key: const ValueKey<String>('mismatch_desktop'),
              request: mismatchReq,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
      },
    );

    testWidgets(
      'synthetic non-EN (fr) with certified CueGlossSnapshot renders identically across all 3 views with zero coreEnDictionaryProvider reads',
      (tester) async {
        final frId = StudyLibraryId('fr');
        final pack = _makePack(studyLanguage: frId, glossLanguage: 'zh-CN');
        final req = makeRequest(
          mediaId: 'm-fr-snap',
          text: 'parler',
          primaryLanguageCode: 'fr',
          bindingId: 'bind-fr-1',
          digest: 'digest-fr-1',
        );
        final rev = SubtitleRevision.create(
          studyLanguage: frId,
          mediaId: 'm-fr-snap',
          primaryTrackBindingId: 'bind-fr-1',
          effectiveSubtitleDigest: 'digest-fr-1',
          glossLanguage: LanguageTag('zh-CN'),
          activeResourcePackVersion: '1.0.0',
        ).valueOrNull!;
        final snap = CueGlossSnapshot.create(
          subtitleRevision: rev,
          cueId: 'cue-0',
          computedAtMs: 1000,
          entries: <CueGlossTokenSnapshot>[
            CueGlossTokenSnapshot.create(
              key: CueGlossEntryKey.create(
                subtitleRevision: rev,
                cueId: 'cue-0',
                occurrenceIndex: 0,
                utf16Span: Utf16Span.create(start: 0, end: 6).valueOrNull!,
              ).valueOrNull!,
              surface: 'parler',
              lemma: 'parler',
              pos: 'v.',
              tokenIndices: const <int>[0],
              decision: BlindRevealDecision.revealedByLayer0,
              familiarity: PersonalFamiliarityState.unknown,
              layer0Difficulty: ObjectiveCefrLevel.b1,
              coarseSense: CoarseSense.create(
                senseId: 'fr-s1',
                lemma: 'parler',
                pos: 'v.',
                objectiveLevel: ObjectiveCefrLevel.b1,
                shortGloss: '说话',
                glossLanguage: LanguageTag('zh-CN'),
              ).valueOrNull!,
            ).valueOrNull!,
          ],
        ).valueOrNull!;

        final preAnalyzer = BlindGlossPreAnalyzer(
          packPort: _FakePackPort(pack),
          executor: _SyntheticFrBatchExecutor(snap),
        );
        addTearDown(preAnalyzer.dispose);

        final extra = <Override>[
          playerBlindGlossPackAvailabilityProvider.overrideWithValue(pack),
          playerBlindGlossGlossLanguageProvider
              .overrideWithValue(LanguageTag('zh-CN')),
          playerBlindGlossPreAnalyzerProvider.overrideWithValue(preAnalyzer),
        ];

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // 1. Desktop IntensivePlayerView (Blind Mode)
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: frId,
            extraOverrides: extra,
            child: IntensivePlayerView(
              key: const ValueKey<String>('fr_snap_desktop'),
              request: req,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
        await tester.pump();
        await tester
            .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(
          tester
              .widget<BlindGlossHint>(find.byType(BlindGlossHint))
              .entry
              ?.shortGloss,
          '说话',
        );

        // 2. FullscreenPlayerOverlay (Blind Mode)
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: frId,
            extraOverrides: extra,
            child: FullscreenPlayerOverlay(
              key: const ValueKey<String>('fr_snap_fs'),
              request: req,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        final fsController = ProviderScope.containerOf(
          tester.element(find.byKey(const ValueKey<String>('fr_snap_fs'))),
        ).read(intensivePlayerControllerProvider(req).notifier);
        fsController.cycleDisplayMode();
        fsController.cycleDisplayMode();
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('parler'), findsOneWidget);
        expect(
          tester
              .widget<BlindGlossHint>(find.byType(BlindGlossHint))
              .entry
              ?.shortGloss,
          '说话',
        );

        // 3. SentenceStudySheet
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: frId,
            extraOverrides: extra,
            child: SentenceStudySheet(
              cue: req.cues.first,
              mediaId: req.mediaId,
              languageCode: 'fr',
              libraryId: frId,
              subtitleRevision: rev,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(
          tester
              .widget<BlindGlossHint>(find.byType(BlindGlossHint))
              .entry
              ?.shortGloss,
          '说话',
        );
      },
    );

    testWidgets(
      'EN uses universal CueGlossSnapshot basic mode with zero legacy CefrAnalyzer reads and switches cleanly to ES/FR',
      (tester) async {
        final enDict = CoreEnDictionary.inMemory()
          ..upsertEntries(const <DictEntry>[
            DictEntry(
              lemma: 'cartographer',
              cefr: CefrLevel.c2,
              ipaUk: '',
              ipaUs: '',
              pos: 'n.',
              meaningZh: '制图师',
              meaningEn: 'a person who draws maps',
            ),
          ]);
        addTearDown(enDict.dispose);

        final enReq = makeRequest(
          mediaId: 'm-en',
          text: 'cartographers',
          primaryLanguageCode: 'en',
          bindingId: 'bind-m-en',
          digest: 'digest-m-en',
        );
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final enDictOverride = dictionaryPortProvider.overrideWith(
          (ref) => _InlineEnDictionaryPort(enDict),
        );

        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.en,
            enDict: enDict,
            extraOverrides: <Override>[enDictOverride],
            child: IntensivePlayerView(
              key: const ValueKey<String>('en_legacy_desktop'),
              request: enReq,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        // Universal basic-mode CueGlossSnapshot highlights C2 via DictionaryPort/BasicLexiconGlossPort.
        expect(find.text('C2'), findsOneWidget);
        expect(coreEnDictReadCount, 0);

        // Live switching EN -> ES -> FR on a mounted view gates EN reads cleanly.
        final container = ProviderScope.containerOf(
          tester.element(find.byKey(const ValueKey<String>('en_legacy_desktop'))),
        );
        container.read(playerActiveLibraryIdProvider.notifier).state =
            StudyLibraryId.es;
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('C2'), findsNothing);

        container.read(playerActiveLibraryIdProvider.notifier).state =
            StudyLibraryId('fr');
        await tester.pumpAndSettle();
        expect(coreEnDictReadCount, 0);
        expect(find.text('C2'), findsNothing);

        // SentenceStudySheet reads the same ready CueGlossSnapshot when revision matches.
        container.read(playerActiveLibraryIdProvider.notifier).state =
            StudyLibraryId.en;
        await tester.pumpAndSettle();
        final activeRev = container.read(playerSubtitleRevisionProvider(enReq));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.en,
            enDict: enDict,
            extraOverrides: <Override>[enDictOverride],
            child: SentenceStudySheet(
              cue: enReq.cues.first,
              mediaId: enReq.mediaId,
              languageCode: 'en',
              libraryId: StudyLibraryId.en,
              subtitleRevision: activeRev,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('cartographers'), findsWidgets);
      },
    );
  });
}

final class _InlineEnDictionaryPort implements DictionaryPort {
  _InlineEnDictionaryPort(this._dict)
      : _lemmatizer = EnglishLemmatizer(hasHeadword: _dict.containsLemma);

  final CoreEnDictionary _dict;
  final EnglishLemmatizer _lemmatizer;

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      Ok<String, EchoError>(_lemmatizer.lemmatize(surfaceWord));

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    if (studyLanguage != StudyLibraryId.en) {
      return const Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: 'unavailable',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    final lemma = _lemmatizer.lemmatize(surfaceWord);
    final entry = _dict.findExact(lemma);
    if (entry == null) return const Ok<DictionaryEntryDetail?, EchoError>(null);
    return Ok<DictionaryEntryDetail?, EchoError>(
      DictionaryEntryDetail(
        lemma: entry.lemma,
        pos: entry.pos,
        ipaUk: entry.ipaUk,
        ipaUs: entry.ipaUs,
        meanings: <String>[entry.meaningZh],
        cefrLevel: entry.cefr,
        meaningEn: entry.meaningEn,
        sourceId: 'inline-en-test',
      ),
    );
  }
}
