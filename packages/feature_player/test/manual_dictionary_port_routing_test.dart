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
  levels: <LanguageLevelEntry>[
    LanguageLevelEntry(
      cefrLevel: CefrLevel.a1,
      displayLabel: 'A1',
      descriptorZh: '入门',
    ),
  ],
);

final class _RecordedLookup {
  const _RecordedLookup({
    required this.studyLanguage,
    required this.surfaceWord,
    required this.glossLanguage,
  });

  final StudyLibraryId studyLanguage;
  final String surfaceWord;
  final LanguageTag glossLanguage;
}

final class _RecordedWordSave {
  const _RecordedWordSave({
    required this.languageCode,
    required this.lemma,
    required this.cefr,
    required this.contextSentence,
    required this.contextTrans,
    required this.mediaId,
    required this.timestampMs,
  });

  final String languageCode;
  final String lemma;
  final CefrLevel cefr;
  final String? contextSentence;
  final String? contextTrans;
  final String? mediaId;
  final int? timestampMs;
}

final class _RecordingProfileService implements LanguageProfileService {
  final InMemoryLanguageProfileService _delegate =
      InMemoryLanguageProfileService();
  final List<_RecordedWordSave> saveLog = <_RecordedWordSave>[];

  List<({String id, String languageCode, String lemma, String frontText})>
      get savedWordCards => _delegate.savedWordCards;

  @override
  Future<Result<LanguageProfileRecord, EchoError>> loadProfile(
    String languageCode,
  ) =>
      _delegate.loadProfile(languageCode);

  @override
  Future<Result<LanguageProfileRecord, EchoError>> updateCefrLevel(
    String languageCode,
    CefrLevel level,
  ) =>
      _delegate.updateCefrLevel(languageCode, level);

  @override
  Future<Result<VocabRecognitionPrefs, EchoError>> loadRecognitionPrefs(
    String languageCode,
  ) =>
      _delegate.loadRecognitionPrefs(languageCode);

  @override
  Future<Result<void, EchoError>> saveRecognitionPrefs(
    String languageCode,
    VocabRecognitionPrefs prefs,
  ) =>
      _delegate.saveRecognitionPrefs(languageCode, prefs);

  @override
  Future<Result<bool, EchoError>> isWordInFlashcards({
    required String languageCode,
    required String lemma,
  }) =>
      _delegate.isWordInFlashcards(
        languageCode: languageCode,
        lemma: lemma,
      );

  @override
  Future<Result<String, EchoError>> saveWordToFlashcard({
    required String languageCode,
    required DictEntry entry,
    String? contextSentence,
    String? contextTrans,
    String? mediaId,
    int? timestampMs,
  }) {
    saveLog.add(
      _RecordedWordSave(
        languageCode: languageCode,
        lemma: entry.lemma,
        cefr: entry.cefr,
        contextSentence: contextSentence,
        contextTrans: contextTrans,
        mediaId: mediaId,
        timestampMs: timestampMs,
      ),
    );
    return _delegate.saveWordToFlashcard(
      languageCode: languageCode,
      entry: entry,
      contextSentence: contextSentence,
      contextTrans: contextTrans,
      mediaId: mediaId,
      timestampMs: timestampMs,
    );
  }

  @override
  Future<Result<void, EchoError>> deleteWordFromFlashcard({
    required String languageCode,
    required String lemma,
  }) =>
      _delegate.deleteWordFromFlashcard(
        languageCode: languageCode,
        lemma: lemma,
      );
}

final class _SpyDictionaryPort implements DictionaryPort {
  _SpyDictionaryPort({
    required this.entriesByNormalized,
    required this.lemmaBySurface,
    this.unavailableByLanguage = const <StudyLibraryId, EchoError>{},
  });

  final Map<StudyLibraryId, Map<String, DictionaryEntryDetail>>
      entriesByNormalized;
  final Map<StudyLibraryId, Map<String, String>> lemmaBySurface;
  final Map<StudyLibraryId, EchoError> unavailableByLanguage;

  final List<_RecordedLookup> lookupCalls = <_RecordedLookup>[];
  final List<({StudyLibraryId studyLanguage, String surfaceWord})>
      normalizeCalls =
      <({StudyLibraryId studyLanguage, String surfaceWord})>[];

  List<_RecordedLookup> callsFor(StudyLibraryId language) =>
      lookupCalls.where((c) => c.studyLanguage == language).toList();

  static String _strip(String raw) {
    var clean =
        raw.trim().toLowerCase().replaceAll(RegExp(r'^[^\w\x27]+|[^\w\x27]+$'), '');
    if (clean.endsWith("'s") && clean.length > 2) {
      clean = clean.substring(0, clean.length - 2);
    }
    return clean;
  }

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    normalizeCalls.add((studyLanguage: studyLanguage, surfaceWord: surfaceWord));
    final unavailable = unavailableByLanguage[studyLanguage];
    if (unavailable != null) {
      return Err<String, EchoError>(unavailable);
    }
    final stripped = _strip(surfaceWord);
    final langMap = lemmaBySurface[studyLanguage];
    return Ok<String, EchoError>(langMap?[stripped] ?? stripped);
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    lookupCalls.add(
      _RecordedLookup(
        studyLanguage: studyLanguage,
        surfaceWord: surfaceWord,
        glossLanguage: glossLanguage,
      ),
    );
    final unavailable = unavailableByLanguage[studyLanguage];
    if (unavailable != null) {
      return Err<DictionaryEntryDetail?, EchoError>(unavailable);
    }
    final stripped = _strip(surfaceWord);
    final langEntries = entriesByNormalized[studyLanguage];
    if (langEntries == null) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    final mappedLemma = lemmaBySurface[studyLanguage]?[stripped] ?? stripped;
    final entry = langEntries[stripped] ?? langEntries[mappedLemma];
    return Ok<DictionaryEntryDetail?, EchoError>(entry);
  }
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
  late _RecordingProfileService profileService;
  late _SpyDictionaryPort spyDict;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    fakeSpeaker = FakePronunciationSpeaker();
    profileService = _RecordingProfileService();
    spyDict = _SpyDictionaryPort(
      entriesByNormalized: <StudyLibraryId, Map<String, DictionaryEntryDetail>>{
        StudyLibraryId.en: <String, DictionaryEntryDetail>{
          'cartographer': DictionaryEntryDetail(
            lemma: 'cartographer',
            pos: 'n.',
            ipaUk: '/kɑːˈtɒɡrəfə/',
            ipaUs: '/kɑːrˈtɑːɡrəfər/',
            meanings: const <String>['制图师（SPY-EN）'],
            meaningEn: 'spy english definition',
            examples: const <String>['The cartographer drew the island.'],
            cefrLevel: CefrLevel.c2,
            sourceId: 'spy-en',
          ),
        },
        StudyLibraryId.es: <String, DictionaryEntryDetail>{
          'hablar': DictionaryEntryDetail(
            lemma: 'hablar',
            pos: 'v.',
            ipaUk: '/aˈβlaɾ/',
            ipaUs: '/aˈβlaɾ/',
            meanings: const <String>['说话（SPY-ES）'],
            meaningEn: 'to speak (synthetic)',
            examples: const <String>['Quiero hablar español.'],
            cefrLevel: CefrLevel.a2,
            sourceId: 'spy-es',
          ),
        },
        StudyLibraryId('fr'): <String, DictionaryEntryDetail>{
          'parler': DictionaryEntryDetail(
            lemma: 'parler',
            pos: 'v.',
            ipaUk: '/paʁ.le/',
            ipaUs: '/paʁ.le/',
            meanings: const <String>['交谈（SPY-FR）'],
            meaningEn: 'to talk (synthetic)',
            examples: const <String>['Je veux parler français.'],
            cefrLevel: CefrLevel.b1,
            sourceId: 'spy-fr',
          ),
        },
      },
      lemmaBySurface: <StudyLibraryId, Map<String, String>>{
        StudyLibraryId.en: <String, String>{
          'cartographers': 'cartographer',
          'quizzicallys': 'quizzically',
          'unlistedings': 'unlisted',
        },
        StudyLibraryId.es: <String, String>{
          'hablando': 'hablar',
        },
        StudyLibraryId('fr'): <String, String>{
          'parlant': 'parler',
        },
      },
      unavailableByLanguage: <StudyLibraryId, EchoError>{
        StudyLibraryId.ja: const EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "ja" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
        StudyLibraryId('xx'): const EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '语言包 "xx" 未注册，离线词典不可用',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      },
    );
  });

  tearDown(() async {
    await fakeEngine.dispose();
  });

  Widget buildHarness({
    required Widget child,
    DeviceClass deviceClass = desktopClass,
    StudyLibraryId studyLanguage = StudyLibraryId.en,
    LanguageTag? glossLanguage,
    List<Override> extraOverrides = const <Override>[],
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      key: UniqueKey(),
      overrides: <Override>[
        ...requiredFakePlayerPortOverrides(),
        languagePackRegistryProvider.overrideWithValue(
          LanguagePackRegistry.defaults().withPack(_syntheticFrenchPack),
        ),
        dictionaryPortProvider.overrideWith((_) => spyDict),
        playerActiveLibraryIdProvider.overrideWith((_) => studyLanguage),
        playerBlindGlossGlossLanguageProvider.overrideWithValue(
          glossLanguage ?? LanguageTag('zh-Hans'),
        ),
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
    String? primaryLanguageCode = 'en',
    SubtitleLanguageMatchStatus matchStatus =
        SubtitleLanguageMatchStatus.matched,
  }) =>
      PlayerLaunchRequest(
        mediaId: mediaId,
        title: 'Dict Routing Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: primaryLanguageCode,
        primaryLanguageMatchStatus: matchStatus,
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

  group('F2-01A manual dictionary 4-entry routing to DictionaryPort', () {
    testWidgets(
      'TC-1 desktop/phone/fullscreen/sentence-study route EN hits, pronunciation, and unknown-word diffs through DictionaryPort',
      (tester) async {
        final request = makeRequest(
          mediaId: 'm-en',
          text: "cartographers's, unlistedings",
          primaryLanguageCode: null,
        );

        // 1. Desktop inline inspector card
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            child: IntensivePlayerView(
              key: const ValueKey<String>('desktop_view'),
              request: request,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        final desktopStage =
            find.byKey(const ValueKey<String>('player_subtitle_stage'));
        await tester.tap(
          find.descendant(
            of: desktopStage,
            matching: find.text("cartographers's,"),
          ),
        );
        await tester.pumpAndSettle();

        expect(spyDict.callsFor(StudyLibraryId.en), isNotEmpty);
        expect(
          spyDict.callsFor(StudyLibraryId.en).last.glossLanguage,
          LanguageTag('zh-Hans'),
        );
        final desktopCard =
            find.byKey(const ValueKey<String>('player_dict_card'));
        expect(
          find.descendant(
            of: desktopCard,
            matching: find.text('n. 制图师（SPY-EN）'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: desktopCard, matching: find.text('C2')),
          findsOneWidget,
        );
        // Desktop preserves legacy visibility: no IPA or English gloss lines.
        expect(
          find.descendant(
            of: desktopCard,
            matching: find.textContaining('/kɑːˈtɒɡrəfə/'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: desktopCard,
            matching: find.text('spy english definition'),
          ),
          findsNothing,
        );
        expect(fakeSpeaker.spoken.last.text, 'cartographer');
        expect(fakeSpeaker.spoken.last.accent, PronunciationAccent.uk);

        await tester.tap(find.byKey(const ValueKey<String>('pronounce_us_btn')));
        await tester.pump();
        expect(fakeSpeaker.spoken.last.text, 'cartographer');
        expect(fakeSpeaker.spoken.last.accent, PronunciationAccent.us);

        // Save flashcard uses playerActiveLibraryIdProvider ('en'), never 'und'.
        await tester.tap(
          find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
        );
        await tester.pumpAndSettle();
        expect(profileService.savedWordCards, hasLength(1));
        expect(profileService.savedWordCards.single.languageCode, 'en');
        expect(profileService.savedWordCards.single.frontText, 'cartographer');
        expect(profileService.saveLog.single.cefr, CefrLevel.c2);
        expect(
          profileService.saveLog.single.contextSentence,
          "cartographers's, unlistedings",
        );
        expect(profileService.saveLog.single.contextTrans, '测试译文');
        expect(profileService.saveLog.single.mediaId, 'm-en');
        expect(profileService.saveLog.single.timestampMs, 500);
        expect(find.text('删除闪卡'), findsOneWidget);

        // EN unknown word on desktop retains '离线词库暂无详释' + enabled button + normalized lemma.
        await tester.tap(
          find.descendant(
            of: desktopStage,
            matching: find.text('unlistedings'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: desktopCard, matching: find.text('unlisted')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: desktopCard,
            matching: find.text('word 离线词库暂无详释'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: desktopCard, matching: find.text('C1')),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
              )
              .onPressed,
          isNotNull,
        );

        // 2. Phone word popover preserves IPA & meaningEn visibility.
        final callsBeforePhone = spyDict.callsFor(StudyLibraryId.en).length;
        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: phoneClass,
            child: IntensivePlayerView(
              key: const ValueKey<String>('phone_view'),
              request: request,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text("cartographers's,"),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          spyDict.callsFor(StudyLibraryId.en).length,
          greaterThan(callsBeforePhone),
        );
        final phonePopover =
            find.byKey(const ValueKey<String>('player_word_popover'));
        expect(
          find.descendant(
            of: phonePopover,
            matching: find.textContaining('UK /kɑːˈtɒɡrəfə/'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: phonePopover,
            matching: find.text('spy english definition'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: phonePopover, matching: find.text('移出闪卡')),
          findsOneWidget,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('phone_pronounce_uk_btn')),
        );
        await tester.pump();
        expect(fakeSpeaker.spoken.last.text, 'cartographer');
        expect(fakeSpeaker.spoken.last.accent, PronunciationAccent.uk);
        // Remove and re-save on Phone keeps a single deduplicated card.
        await tester.tap(
          find.byKey(const ValueKey<String>('phone_add_word_flashcard_btn')),
        );
        await tester.pumpAndSettle();
        expect(profileService.savedWordCards, isEmpty);
        await tester.tap(
          find.byKey(const ValueKey<String>('phone_add_word_flashcard_btn')),
        );
        await tester.pumpAndSettle();
        expect(profileService.savedWordCards, hasLength(1));

        // Phone unknown word retains '离线词库暂无详释' & enabled button.
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('unlistedings'),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: phonePopover,
            matching: find.textContaining('离线词库暂无详释'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('phone_add_word_flashcard_btn')),
              )
              .onPressed,
          isNotNull,
        );

        // 3. Fullscreen word popover routes raw surface word to SpyDictionaryPort.
        final callsBeforeFs = spyDict.callsFor(StudyLibraryId.en).length;
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            child: FullscreenPlayerOverlay(
              key: const ValueKey<String>('fs_view'),
              request: request,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text("cartographers's,"));
        await tester.pumpAndSettle();
        expect(
          spyDict.callsFor(StudyLibraryId.en).length,
          greaterThan(callsBeforeFs),
        );
        expect(
          spyDict.callsFor(StudyLibraryId.en).last.surfaceWord,
          "cartographers's,",
        );
        final fsPopover =
            find.byKey(const ValueKey<String>('fullscreen_word_popover'));
        expect(
          find.descendant(
            of: fsPopover,
            matching: find.textContaining('UK /kɑːˈtɒɡrəfə/'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: fsPopover,
            matching: find.text('spy english definition'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: fsPopover, matching: find.text('移出闪卡')),
          findsOneWidget,
        );
        await tester.tap(
          find.descendant(of: fsPopover, matching: find.text('US /kɑːrˈtɑːɡrəfər/')),
        );
        await tester.pump();
        expect(fakeSpeaker.spoken.last.text, 'cartographer');
        expect(fakeSpeaker.spoken.last.accent, PronunciationAccent.us);

        await tester.tap(find.text('unlistedings'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: fsPopover,
            matching: find.textContaining('离线词库暂无详释'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<EchoPillButton>(
                find.byKey(
                  const ValueKey<String>('fullscreen_add_word_flashcard_btn'),
                ),
              )
              .onTap,
          isNotNull,
        );

        // 4. SentenceStudySheet routes lookups through DictionaryPort and preserves disabled '+ 闪卡' on unknown words.
        final callsBeforeSheet = spyDict.callsFor(StudyLibraryId.en).length;
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            child: SentenceStudySheet(
              cue: request.cues.first,
              mediaId: request.mediaId,
              languageCode: 'und',
              libraryId: StudyLibraryId.en,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          spyDict.callsFor(StudyLibraryId.en).length,
          greaterThan(callsBeforeSheet),
        );
        expect(find.text('n. 制图师（SPY-EN）'), findsOneWidget);
        expect(find.text('离线基础词汇'), findsOneWidget);
        final buttons = tester.widgetList<FilledButton>(
          find.widgetWithText(FilledButton, '+ 闪卡'),
        ).toList();
        expect(buttons, hasLength(2));
        expect(buttons[0].onPressed, isNotNull);
        expect(buttons[1].onPressed, isNull);
        await tester.tap(find.widgetWithText(OutlinedButton, 'UK').first);
        await tester.pump();
        expect(fakeSpeaker.spoken.last.text, 'cartographer');
        expect(fakeSpeaker.spoken.last.accent, PronunciationAccent.uk);
        await tester.tap(find.widgetWithText(FilledButton, '+ 闪卡').first);
        await tester.pumpAndSettle();
        expect(profileService.savedWordCards, hasLength(1));
        expect(profileService.saveLog.last.languageCode, 'en');
      },
    );

    testWidgets(
      'TC-3 switching active study language to synthetic ES/FR calls the matching DictionaryPort with glossLanguage and zero EN calls',
      (tester) async {
        final esRequest = makeRequest(
          mediaId: 'm-es',
          text: 'hablando',
          primaryLanguageCode: 'es',
        );
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.es,
            glossLanguage: LanguageTag('zh-Hant'),
            child: IntensivePlayerView(
              key: const ValueKey<String>('es_desktop'),
              request: esRequest,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('hablando'),
          ),
        );
        await tester.pumpAndSettle();

        expect(spyDict.callsFor(StudyLibraryId.en), isEmpty);
        expect(spyDict.callsFor(StudyLibraryId.es), isNotEmpty);
        expect(
          spyDict.callsFor(StudyLibraryId.es).last.glossLanguage,
          LanguageTag('zh-Hant'),
        );
        expect(find.text('v. 说话（SPY-ES）'), findsOneWidget);
        expect(fakeSpeaker.spoken.last.text, 'hablar');

        await tester.tap(
          find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
        );
        await tester.pumpAndSettle();
        expect(profileService.savedWordCards.single.languageCode, 'es');
        expect(profileService.savedWordCards.single.frontText, 'hablar');

        // Synthetic 6th language (fr) works cleanly through the same port.
        final frId = StudyLibraryId('fr');
        final frRequest = makeRequest(
          mediaId: 'm-fr',
          text: 'parlant',
          primaryLanguageCode: 'fr',
        );
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: frId,
            glossLanguage: LanguageTag('en'),
            child: SentenceStudySheet(
              cue: frRequest.cues.first,
              mediaId: frRequest.mediaId,
              languageCode: 'fr',
              libraryId: frId,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(spyDict.callsFor(StudyLibraryId.en), isEmpty);
        expect(spyDict.callsFor(frId), isNotEmpty);
        expect(spyDict.callsFor(frId).last.glossLanguage, LanguageTag('en'));
        expect(find.text('v. 交谈（SPY-FR）'), findsOneWidget);

        // SentenceStudySheet stays pinned to originLibraryId even if the global
        // active library changes underneath it.
        spyDict.lookupCalls.clear();
        final sheetContainer = ProviderScope.containerOf(
          tester.element(find.byType(SentenceStudySheet)),
        );
        sheetContainer.read(playerActiveLibraryIdProvider.notifier).state =
            StudyLibraryId.es;
        await tester.pumpAndSettle();
        expect(spyDict.callsFor(StudyLibraryId.es), isEmpty);
        expect(find.text('v. 交谈（SPY-FR）'), findsOneWidget);

        // Live switching playerActiveLibraryIdProvider on a mounted desktop
        // IntensivePlayerView re-routes lookup from EN -> ES with no EN fallback.
        spyDict.lookupCalls.clear();
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.en,
            glossLanguage: LanguageTag('zh-Hans'),
            child: IntensivePlayerView(
              key: const ValueKey<String>('live_switch_desktop'),
              request: esRequest,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('hablando'),
          ),
        );
        await tester.pumpAndSettle();
        expect(spyDict.callsFor(StudyLibraryId.en), isNotEmpty);

        spyDict.lookupCalls.clear();
        final liveContainer = ProviderScope.containerOf(
          tester.element(find.byKey(const ValueKey<String>('live_switch_desktop'))),
        );
        liveContainer.read(playerActiveLibraryIdProvider.notifier).state =
            StudyLibraryId.es;
        await tester.pumpAndSettle();
        expect(spyDict.callsFor(StudyLibraryId.en), isEmpty);
        expect(spyDict.callsFor(StudyLibraryId.es), isNotEmpty);
        expect(find.text('v. 说话（SPY-ES）'), findsOneWidget);
      },
    );

    testWidgets(
      'TC-4 missing dictionary (ja), unregistered pack (xx), and mismatch show explicit unavailable/mismatch states with disabled flashcard buttons and zero EN fallback',
      (tester) async {
        // 1. Registered but missing dictionary (ja) on Desktop, Phone, Fullscreen, SentenceStudySheet
        final jaRequest = makeRequest(
          mediaId: 'm-ja',
          text: 'cartographer',
          primaryLanguageCode: 'ja',
        );
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.ja,
            child: IntensivePlayerView(
              key: const ValueKey<String>('ja_desktop'),
              request: jaRequest,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('cartographer'),
          ),
        );
        await tester.pumpAndSettle();

        expect(spyDict.callsFor(StudyLibraryId.en), isEmpty);
        expect(spyDict.callsFor(StudyLibraryId.ja), isNotEmpty);
        final desktopCard =
            find.byKey(const ValueKey<String>('player_dict_card'));
        expect(
          find.descendant(
            of: desktopCard,
            matching: find.textContaining('离线词典暂不可用'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: desktopCard, matching: find.textContaining('离线词库暂无详释')),
          findsNothing,
        );
        expect(
          find.descendant(of: desktopCard, matching: find.text('C1')),
          findsNothing,
        );
        expect(
          find.descendant(of: desktopCard, matching: find.text('C2')),
          findsNothing,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
              )
              .onPressed,
          isNull,
        );

        // SentenceStudySheet missing dictionary (ja)
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.ja,
            child: SentenceStudySheet(
              cue: jaRequest.cues.first,
              mediaId: jaRequest.mediaId,
              languageCode: 'ja',
              libraryId: StudyLibraryId.ja,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('离线词典暂不可用'), findsOneWidget);
        expect(find.text('离线基础词汇'), findsNothing);
        expect(
          tester
              .widget<FilledButton>(find.widgetWithText(FilledButton, '+ 闪卡'))
              .onPressed,
          isNull,
        );

        // 2. Unregistered language pack (xx) on Fullscreen & Phone
        final xxId = StudyLibraryId('xx');
        final xxRequest = makeRequest(
          mediaId: 'm-xx',
          text: 'cartographer',
          primaryLanguageCode: 'xx',
        );
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: xxId,
            child: FullscreenPlayerOverlay(
              key: const ValueKey<String>('xx_fs'),
              request: xxRequest,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('cartographer'));
        await tester.pumpAndSettle();
        expect(spyDict.callsFor(StudyLibraryId.en), isEmpty);
        expect(find.textContaining('未注册'), findsOneWidget);
        expect(
          tester
              .widget<EchoPillButton>(
                find.byKey(
                  const ValueKey<String>('fullscreen_add_word_flashcard_btn'),
                ),
              )
              .onTap,
          isNull,
        );

        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: phoneClass,
            studyLanguage: xxId,
            child: IntensivePlayerView(
              key: const ValueKey<String>('xx_phone'),
              request: xxRequest,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('cartographer'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('未注册'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('phone_add_word_flashcard_btn')),
              )
              .onPressed,
          isNull,
        );

        // 3. Mismatch short-circuits with zero DictionaryPort calls across all 4 entries.
        spyDict.lookupCalls.clear();
        spyDict.normalizeCalls.clear();
        final mismatchRequest = makeRequest(
          mediaId: 'm-mismatch',
          text: 'cartographer',
          primaryLanguageCode: 'es',
          matchStatus: SubtitleLanguageMatchStatus.mismatch,
        );
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.en,
            child: IntensivePlayerView(
              key: const ValueKey<String>('mismatch_desktop'),
              request: mismatchRequest,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('cartographer'),
          ),
        );
        await tester.pumpAndSettle();
        expect(spyDict.lookupCalls, isEmpty);
        expect(spyDict.normalizeCalls, isEmpty);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('add_word_flashcard_btn')),
              )
              .onPressed,
          isNull,
        );

        await tester.binding.setSurfaceSize(const Size(390, 844));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: phoneClass,
            studyLanguage: StudyLibraryId.en,
            child: IntensivePlayerView(
              key: const ValueKey<String>('mismatch_phone'),
              request: mismatchRequest,
              onBack: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey<String>('player_subtitle_stage')),
            matching: find.text('cartographer'),
          ),
        );
        await tester.pumpAndSettle();
        expect(spyDict.lookupCalls, isEmpty);
        expect(spyDict.normalizeCalls, isEmpty);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const ValueKey<String>('phone_add_word_flashcard_btn')),
              )
              .onPressed,
          isNull,
        );

        await tester.binding.setSurfaceSize(const Size(1280, 800));
        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.en,
            child: FullscreenPlayerOverlay(
              key: const ValueKey<String>('mismatch_fs'),
              request: mismatchRequest,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('cartographer'));
        await tester.pumpAndSettle();
        expect(spyDict.lookupCalls, isEmpty);
        expect(spyDict.normalizeCalls, isEmpty);
        expect(
          tester
              .widget<EchoPillButton>(
                find.byKey(
                  const ValueKey<String>('fullscreen_add_word_flashcard_btn'),
                ),
              )
              .onTap,
          isNull,
        );

        await tester.pumpWidget(
          buildHarness(
            deviceClass: desktopClass,
            studyLanguage: StudyLibraryId.en,
            child: SentenceStudySheet(
              cue: mismatchRequest.cues.first,
              mediaId: mismatchRequest.mediaId,
              languageCode: 'en',
              libraryId: StudyLibraryId.en,
              isPrimaryLanguageMismatch: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(spyDict.lookupCalls, isEmpty);
        expect(spyDict.normalizeCalls, isEmpty);
      },
    );
  });
}
