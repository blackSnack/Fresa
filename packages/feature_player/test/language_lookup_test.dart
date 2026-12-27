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

void main() {
  late FakeMediaEngine fakeEngine;
  late FakePronunciationSpeaker fakeSpeaker;
  late InMemoryLanguageProfileService profileService;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    fakeSpeaker = FakePronunciationSpeaker();
    profileService = InMemoryLanguageProfileService();
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  LanguageResourcePackAvailability makeAvailablePack() =>
      LanguageResourcePackAvailability.available(
        manifest: LanguageResourcePackManifest.create(
          studyLanguage: StudyLibraryId.en,
          packId: 'en-test-pack',
          version: '1.0.0',
          glossLanguage: LanguageTag('zh-CN'),
          noticeSha256: 'a' * 64,
          fileSha256s: <String, String>{
            LanguageResourcePackManifest.filterDataFileName: 'b' * 64,
          },
          expandedBytes: 128,
        ).valueOrNull!,
      );

  BlindGlossPreAnalyzer makeSyntheticAnalyzer(
    LanguageResourcePackAvailability pack,
  ) =>
      BlindGlossPreAnalyzer(
        packPort: _InlineTestPackPort(pack),
        executor: _InlineTestGlossExecutor(),
      );

  Widget buildHarness({
    required PlayerLaunchRequest request,
    CefrLevel initialLevel = CefrLevel.b1,
    VocabRecognitionPrefs initialPrefs = const VocabRecognitionPrefs.defaults(),
    LanguageResourcePackAvailability? packAvailability,
    BlindGlossPreAnalyzer? preAnalyzer,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        languageProfileServiceProvider.overrideWithValue(profileService),
        pronunciationSpeakerProvider.overrideWithValue(fakeSpeaker),
        activeCefrLevelProvider.overrideWith((_) => initialLevel),
        vocabRecognitionPrefsProvider.overrideWith((_) => initialPrefs),
        if (packAvailability != null)
          playerBlindGlossPackAvailabilityProvider
              .overrideWithValue(packAvailability),
        if (preAnalyzer != null) ...<Override>[
          playerBlindGlossGlossLanguageProvider
              .overrideWithValue(LanguageTag('zh-CN')),
          playerBlindGlossPreAnalyzerProvider.overrideWithValue(preAnalyzer),
        ],
      ],
      child: EchoDeviceClassScope(
        deviceClass: const DeviceClass(
          os: HostOperatingSystem.windows,
          formFactor: DeviceFormFactor.desktop,
          orientation: ScreenOrientation.landscape,
        ),
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: IntensivePlayerView(
              request: request,
              onBack: () {},
            ),
          ),
        ),
      ),
    );
  }

  group('Ticket #5: Offline EN CEFR highlighting, Blind Mode & lookup', () {
    testWidgets(
        'highlights only words above CEFR threshold and reveals only unfamiliar words in Blind Mode',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const request = PlayerLaunchRequest(
        mediaId: 'lang-1',
        title: 'CEFR Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        primaryTrackBindingId: 'bind-lang-1',
        effectiveSubtitleDigest: 'digest-lang-1',
        primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 500,
            endMs: 5000,
            text: 'Hello, adorable creature cartographers!',
            translation: '你好，可爱的生物制图师！',
          ),
        ],
      );

      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      Finder stageText(String s) =>
          find.descendant(of: stage, matching: find.text(s));
      final pack = makeAvailablePack();
      final preAnalyzer = makeSyntheticAnalyzer(pack);
      addTearDown(preAnalyzer.dispose);

      await tester.pumpWidget(
        buildHarness(
          request: request,
          packAvailability: pack,
          preAnalyzer: preAnalyzer,
        ),
      );
      await tester.pumpAndSettle();

      // At B1: Hello, (A1) & creature (B1) stay textPrimary; adorable (C1) & cartographers! (C2) highlight
      final helloStyle = tester.widget<Text>(stageText('Hello,')).style!;
      final adorableStyle = tester.widget<Text>(stageText('adorable')).style!;
      final cartoStyle =
          tester.widget<Text>(stageText('cartographers!')).style!;
      expect(helloStyle.color, tokens.textPrimary);
      expect(adorableStyle.color, tokens.textPrimary);
      // V6 underline uses an accent-acoustic container border while the word itself stays textPrimary.
      expect(adorableStyle.decoration, isNull);
      expect(cartoStyle.color, tokens.textPrimary);

      // Cycle twice -> Blind Mode: known words masked, only C1/C2 unfamiliar words revealed
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();

      expect(stageText('Hello,'), findsNothing);
      expect(stageText('creature'), findsNothing);
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('cartographers!'), findsOneWidget);
      // Native short gloss from CueGlossSnapshot appears under revealed tokens.
      expect(
        find.byKey(const ValueKey<String>('blind_gloss_adorable_0')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('blind_gloss_cartographer_0')),
          matching: find.text('地图制图师'),
        ),
        findsOneWidget,
      );

      // Toggling blindRevealUnfamiliarOnly OFF masks even unfamiliar words immediately
      final container = ProviderScope.containerOf(tester.element(stage));
      container.read(vocabRecognitionPrefsProvider.notifier).state =
          const VocabRecognitionPrefs(
        highlightUnfamiliar: true,
        blindRevealUnfamiliarOnly: false,
      );
      await tester.pump();
      expect(stageText('adorable'), findsNothing);
      expect(stageText('cartographers!'), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('blind_gloss_cartographer_0')),
        findsNothing,
      );
    });

    testWidgets(
        'tap-to-lookup pauses playback, pronounces UK/US distinctly, opens (i) sheet, and saves flashcard only on click',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const request = PlayerLaunchRequest(
        mediaId: 'lang-2',
        title: 'Lookup Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 500,
            endMs: 5000,
            text: 'Look at these cartographers!',
            translation: '看看这些制图师！',
          ),
        ],
      );

      await tester.pumpWidget(
        buildHarness(
          request: request,
          packAvailability: makeAvailablePack(),
        ),
      );
      await tester.pumpAndSettle();

      await fakeEngine.play();
      await tester.pump();
      expect(fakeEngine.currentState.isPlaying, isTrue);

      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      await tester.tap(
        find.descendant(of: stage, matching: find.text('cartographers!')),
      );
      await tester.pumpAndSettle();

      // Pauses playback, lemmatizes to cartographer, shows C2 + definition, zero flashcards auto-created
      expect(fakeEngine.currentState.isPlaying, isFalse);
      expect(find.text('cartographer'), findsWidgets);
      expect(find.textContaining('n. 地图制图师'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('player_dict_card')),
          matching: find.text('C2'),
        ),
        findsOneWidget,
      );
      expect(profileService.savedWordCards, isEmpty);

      // Tapping the word itself already auto-pronounces it (UK default).
      expect(fakeSpeaker.spoken, hasLength(1));
      expect(fakeSpeaker.spoken[0].text, 'cartographer');
      expect(fakeSpeaker.spoken[0].accent, PronunciationAccent.uk);

      // Distinct UK & US PronunciationSpeaker calls from the dictionary card
      await tester.tap(find.byKey(const ValueKey<String>('pronounce_uk_btn')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey<String>('pronounce_us_btn')));
      await tester.pump();
      expect(fakeSpeaker.spoken, hasLength(3));
      expect(fakeSpeaker.spoken[1].text, 'cartographer');
      expect(fakeSpeaker.spoken[1].accent, PronunciationAccent.uk);
      expect(fakeSpeaker.spoken[2].text, 'cartographer');
      expect(fakeSpeaker.spoken[2].accent, PronunciationAccent.us);

      // Explicit "+ 收入闪卡" inserts 1 'word' card
      await tester.tap(
        find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
      );
      await tester.pumpAndSettle();

      final cards = profileService.savedWordCards;
      expect(cards, hasLength(1));
      expect(cards.single.frontText, 'cartographer');
      expect(cards.single.languageCode, 'en');

      // Open (i) Sentence Deep-Study sheet
      await tester.tap(
        find.byKey(const ValueKey<String>('player_sentence_info_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('单词'), findsOneWidget);
      expect(find.text('跟读'), findsOneWidget);
      expect(find.text('语法'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('sentence_study_close_btn')),
      );
      await tester.pumpAndSettle();
    });

    testWidgets(
        'suppresses auto blind glosses by default when pack is unavailable without blocking manual word lookup',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const request = PlayerLaunchRequest(
        mediaId: 'lang-unavailable',
        title: 'Unavailable Pack Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 500,
            endMs: 5000,
            text: 'Hello, adorable creature cartographers!',
            translation: '你好，可爱的生物制图师！',
          ),
        ],
      );

      // Explicit unavailable override -> fail-closed packMissing blanks auto glosses.
      await tester.pumpWidget(
        buildHarness(
          request: request,
          packAvailability: const LanguageResourcePackAvailability.unavailable(
            studyLanguage: StudyLibraryId.en,
            reason: ResourceUnavailableReason.packMissing,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();

      expect(
        find.byKey(const ValueKey<String>('blind_gloss_adorable_0')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey<String>('blind_gloss_cartographer_0')),
        findsNothing,
      );
      expect(find.byType(BlindGlossHint), findsNothing);

      // Cycle back to Bilingual so manual tap-to-lookup remains completely unaffected.
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('cartographers!'));
      await tester.pumpAndSettle();
      expect(fakeSpeaker.spoken, hasLength(1));
      expect(fakeSpeaker.spoken.single.text, 'cartographer');
    });
  });
}

final class _InlineTestPackPort implements LanguageResourcePackPort {
  _InlineTestPackPort(this.availability);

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
      const Ok<LanguageFilterPackData, EchoError>(
        LanguageFilterPackData.empty(StudyLibraryId.en),
      );

  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) async =>
      const Ok<void, EchoError>(null);
}

final class _InlineTestGlossExecutor implements CueGlossBatchExecutor {
  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) async {
    final rev = request.subtitleRevision;
    final entries = <CueGlossTokenSnapshot>[];
    for (final tok in request.tokens) {
      final lower = tok.surface.toLowerCase();
      final isAdorable = lower == 'adorable';
      final isCarto = lower == 'cartographers';
      final sense = isAdorable
          ? CoarseSense.create(
              senseId: 'cs:adorable:a:1',
              lemma: 'adorable',
              pos: 'a',
              shortGloss: '可爱的',
              glossLanguage: rev.glossLanguage,
            ).valueOrNull
          : (isCarto
              ? CoarseSense.create(
                  senseId: 'cs:cartographer:n:1',
                  lemma: 'cartographer',
                  pos: 'n',
                  shortGloss: '地图制图师',
                  glossLanguage: rev.glossLanguage,
                ).valueOrNull
              : null);
      final revealed = isAdorable || isCarto;
      entries.add(
        CueGlossTokenSnapshot.create(
          key: CueGlossEntryKey.create(
            subtitleRevision: rev,
            cueId: request.cueId,
            occurrenceIndex: tok.occurrenceIndex,
            utf16Span: tok.utf16Span,
          ).valueOrNull!,
          surface: tok.surface,
          lemma: isCarto ? 'cartographer' : lower,
          pos: isCarto ? 'n' : (isAdorable ? 'a' : null),
          tokenIndices: <int>[tok.tokenIndex],
          decision: revealed
              ? BlindRevealDecision.revealedByLayer0
              : BlindRevealDecision.maskedByLayer0,
          familiarity: PersonalFamiliarityState.unknown,
          layer0Difficulty: isCarto
              ? ObjectiveCefrLevel.c2
              : (isAdorable ? ObjectiveCefrLevel.c1 : ObjectiveCefrLevel.a1),
          coarseSense: sense,
        ).valueOrNull!,
      );
    }
    return CueGlossSnapshot.create(
      subtitleRevision: rev,
      cueId: request.cueId,
      entries: entries,
      computedAtMs: 1,
    );
  }

  @override
  Future<void> abortInFlight([String? reason]) async {}

  @override
  Future<void> dispose() async {}
}
