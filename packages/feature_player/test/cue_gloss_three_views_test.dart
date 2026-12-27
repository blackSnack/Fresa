import 'dart:async';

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

LanguageResourcePackAvailability _makePack({
  StudyLibraryId studyLanguage = StudyLibraryId.en,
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

final class _FakePackPort implements LanguageResourcePackPort {
  _FakePackPort(this.availability);

  LanguageResourcePackAvailability availability;

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    if (availability.studyLanguage != studyLanguage) {
      return Ok<LanguageResourcePackAvailability, EchoError>(
        LanguageResourcePackAvailability.unavailable(
          studyLanguage: studyLanguage,
          reason: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    return Ok<LanguageResourcePackAvailability, EchoError>(availability);
  }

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

final class _SyntheticBatchExecutor implements CueGlossBatchExecutor {
  _SyntheticBatchExecutor({
    required this.onAnalyze,
  });

  final Future<Result<CueGlossSnapshot, EchoError>> Function(
    CueGlossRequest request,
    CancelToken? cancelToken,
    bool highPriority,
  ) onAnalyze;

  int abortCount = 0;

  @override
  Future<Result<CueGlossSnapshot, EchoError>> analyzeCue(
    CueGlossRequest request, {
    CancelToken? cancelToken,
    bool highPriority = false,
  }) =>
      onAnalyze(request, cancelToken, highPriority);

  @override
  Future<void> abortInFlight([String? reason]) async {
    abortCount++;
  }

  @override
  Future<void> dispose() async {}
}

CueGlossTokenSnapshot _tok({
  required SubtitleRevision rev,
  required String cueId,
  required int occ,
  required int start,
  required int end,
  required String surface,
  required String lemma,
  String? pos,
  required int idx,
  required BlindRevealDecision decision,
  PersonalFamiliarityState fam = PersonalFamiliarityState.unknown,
  ObjectiveCefrLevel? layer0,
  CoarseSense? sense,
}) {
  return CueGlossTokenSnapshot.create(
    key: CueGlossEntryKey.create(
      subtitleRevision: rev,
      cueId: cueId,
      occurrenceIndex: occ,
      utf16Span: Utf16Span.create(start: start, end: end).valueOrNull!,
    ).valueOrNull!,
    surface: surface,
    lemma: lemma,
    pos: pos,
    tokenIndices: <int>[idx],
    decision: decision,
    familiarity: fam,
    layer0Difficulty: layer0,
    coarseSense: sense,
  ).valueOrNull!;
}

CueGlossSnapshot _buildHomographCueSnapshot(
  SubtitleRevision rev,
  String cueId,
  String text,
) {
  final nounBook = CoarseSense.create(
    senseId: 'cs:book:n:1',
    lemma: 'book',
    pos: 'n',
    shortGloss: '书',
    glossLanguage: rev.glossLanguage,
  ).valueOrNull!;
  final verbBook = CoarseSense.create(
    senseId: 'cs:book:v:2',
    lemma: 'book',
    pos: 'v',
    shortGloss: '预订',
    glossLanguage: rev.glossLanguage,
  ).valueOrNull!;

  final tokens = defaultTokenizeCue(text);
  final entries = <CueGlossTokenSnapshot>[];
  for (final t in tokens) {
    final lower = t.surface.toLowerCase();
    if (lower == 'hmm' || lower == 'a' || lower == 'and') {
      entries.add(
        _tok(
          rev: rev,
          cueId: cueId,
          occ: t.occurrenceIndex,
          start: t.utf16Span.start,
          end: t.utf16Span.end,
          surface: t.surface,
          lemma: lower,
          idx: t.tokenIndex,
          decision: BlindRevealDecision.skippedFiltered,
        ),
      );
    } else if (lower == 'read' || lower == 'room' || lower == 'another') {
      entries.add(
        _tok(
          rev: rev,
          cueId: cueId,
          occ: t.occurrenceIndex,
          start: t.utf16Span.start,
          end: t.utf16Span.end,
          surface: t.surface,
          lemma: lower,
          pos: lower == 'room' ? 'n' : 'v',
          idx: t.tokenIndex,
          decision: BlindRevealDecision.maskedByLayer0,
          layer0: ObjectiveCefrLevel.a1,
        ),
      );
    } else if (lower == 'book') {
      final isVerb = t.occurrenceIndex == 1;
      entries.add(
        _tok(
          rev: rev,
          cueId: cueId,
          occ: t.occurrenceIndex,
          start: t.utf16Span.start,
          end: t.utf16Span.end,
          surface: t.surface,
          lemma: 'book',
          pos: isVerb ? 'v' : 'n',
          idx: t.tokenIndex,
          decision: t.occurrenceIndex == 2
              ? BlindRevealDecision.revealedLearning
              : BlindRevealDecision.revealedByLayer0,
          fam: t.occurrenceIndex == 2
              ? PersonalFamiliarityState.learning
              : PersonalFamiliarityState.unknown,
          layer0: t.occurrenceIndex == 2 ? null : ObjectiveCefrLevel.b2,
          sense: isVerb ? verbBook : nounBook,
        ),
      );
    } else if (lower == 'cartographers') {
      // Tier-3 strict blank even though CoreEnDictionary has '地图制图师'.
      entries.add(
        _tok(
          rev: rev,
          cueId: cueId,
          occ: t.occurrenceIndex,
          start: t.utf16Span.start,
          end: t.utf16Span.end,
          surface: t.surface,
          lemma: 'cartographer',
          pos: 'n',
          idx: t.tokenIndex,
          decision: BlindRevealDecision.revealedByLayer0,
          layer0: ObjectiveCefrLevel.c2,
          sense: null,
        ),
      );
    }
  }
  return CueGlossSnapshot.create(
    subtitleRevision: rev,
    cueId: cueId,
    entries: entries,
    computedAtMs: 1000,
  ).valueOrNull!;
}

Widget _desktopScope({
  required List<Override> overrides,
  required Widget child,
}) {
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  return ProviderScope(
    overrides: overrides,
    child: EchoDeviceClassScope(
      deviceClass: const DeviceClass(
        os: HostOperatingSystem.windows,
        formFactor: DeviceFormFactor.desktop,
        orientation: ScreenOrientation.landscape,
      ),
      child: MaterialApp(
        theme: buildEchoTheme(tokens, Brightness.light),
        home: Scaffold(body: child),
      ),
    ),
  );
}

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

  testWidgets(
    'normal, fullscreen, and single-sentence views render identical CueGlossSnapshot via shared BlindGlossHint, split homographs, and never fall back on Tier-3 blank',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const cueText =
          'Hmm, read a book, book a room, and book another cartographers.';
      const req = PlayerLaunchRequest(
        mediaId: 'm-f2-04',
        title: 'Homograph Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        primaryTrackBindingId: 'bind-en-1',
        effectiveSubtitleDigest: 'digest-1',
        primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 0,
            endMs: 5000,
            text: cueText,
            translation: '嗯，读一本书，订一个房间，再拿一本书。',
          ),
        ],
      );

      final pack = _makePack();
      final preAnalyzer = BlindGlossPreAnalyzer(
        packPort: _FakePackPort(pack),
        executor: _SyntheticBatchExecutor(
          onAnalyze: (request, cancelToken, highPriority) async {
            return Ok<CueGlossSnapshot, EchoError>(
              _buildHomographCueSnapshot(
                request.subtitleRevision,
                request.cueId,
                request.cueText,
              ),
            );
          },
        ),
      );
      addTearDown(preAnalyzer.dispose);

      final overrides = <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        languageProfileServiceProvider.overrideWithValue(profileService),
        pronunciationSpeakerProvider.overrideWithValue(fakeSpeaker),
        playerBlindGlossPackAvailabilityProvider.overrideWithValue(pack),
        playerBlindGlossGlossLanguageProvider
            .overrideWithValue(LanguageTag('zh-CN')),
        playerBlindGlossPreAnalyzerProvider.overrideWithValue(preAnalyzer),
      ];

      // 1. Normal playback in Blind Mode.
      await tester.pumpWidget(
        _desktopScope(
          overrides: overrides,
          child: IntensivePlayerView(request: req, onBack: () {}),
        ),
      );
      await tester.pumpAndSettle();

      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pumpAndSettle();

      final normalHints = tester
          .widgetList<BlindGlossHint>(find.byType(BlindGlossHint))
          .toList();
      expect(
        normalHints.map((h) => h.entry?.shortGloss).toList(),
        <String?>['书', '预订', '书', null],
      );
      expect(
        tester
            .widgetList<Text>(
              find.descendant(
                of: find.byType(BlindGlossHint),
                matching: find.byType(Text),
              ),
            )
            .map((t) => (t.data, t.maxLines, t.overflow))
            .toList(),
        <(String?, int?, TextOverflow?)>[
          ('书', 1, TextOverflow.ellipsis),
          ('预订', 1, TextOverflow.ellipsis),
          ('书', 1, TextOverflow.ellipsis),
        ],
      );
      // Tier-3 blank cartographers must NOT leak '地图制图师', and Hmm must NOT leak anything.
      expect(find.text('地图制图师'), findsNothing);
      expect(find.textContaining('隐马尔可夫'), findsNothing);

      // Manual tap lookup on cartographers still works via DictionaryPort/CefrAnalyzer!
      await tester.tap(find.text('cartographers.'));
      await tester.pumpAndSettle();
      expect(find.textContaining('地图制图师'), findsOneWidget);

      // 2. Open Single-Sentence Study from Normal Playback.
      await tester.tap(
        find.byKey(const ValueKey<String>('player_sentence_info_btn')),
      );
      await tester.pumpAndSettle();

      final sheet = find.byType(SentenceStudySheet);
      expect(sheet, findsOneWidget);
      // Plain-text cue card preserved untouched.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey<String>('sentence_cue_card')),
          matching: find.text(cueText),
        ),
        findsOneWidget,
      );
      final sheetList = find.descendant(
        of: find.descendant(of: sheet, matching: find.byType(ListView)),
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(
        find.descendant(of: sheet, matching: find.text('cartographer')),
        120,
        scrollable: sheetList,
      );
      await tester.pumpAndSettle();
      final cartoHint = tester.widget<BlindGlossHint>(
        find.descendant(
          of: sheet,
          matching: find.byKey(
            const ValueKey<String>(
              'sentence_study_blind_gloss_cartographer_none',
            ),
          ),
        ),
      );
      expect(cartoHint.entry?.shortGloss, isNull);
      expect(
        tester.widgetList<BlindGlossHint>(
          find.descendant(of: sheet, matching: find.byType(BlindGlossHint)),
        ).map((h) => h.entry?.shortGloss).toList(),
        <String?>['书', '预订', null],
      );
      // Scroll back to top so 'read' and both 'book' rows are visible.
      await tester.scrollUntilVisible(
        find.descendant(of: sheet, matching: find.text('read')),
        -120,
        scrollable: sheetList,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('book'),
        ),
        findsNWidgets(2),
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('地图制图师'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('hmm'),
        ),
        findsNothing,
      );
      // Manual-only masked word rows preserved.
      expect(
        find.descendant(
          of: sheet,
          matching: find.text('read'),
        ),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('sentence_study_close_btn')),
      );
      await tester.pumpAndSettle();

      // 3. Fullscreen playback in Blind Mode reads the exact same snapshot.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey<String>('fullscreen_scope'),
          child: _desktopScope(
            overrides: overrides,
            child: FullscreenPlayerOverlay(
              request: req,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fsContainer = ProviderScope.containerOf(
        tester.element(find.byType(FullscreenPlayerOverlay)),
      );
      final fsController =
          fsContainer.read(intensivePlayerControllerProvider(req).notifier);
      fsController.cycleDisplayMode();
      fsController.cycleDisplayMode();
      await tester.pumpAndSettle();

      final fsHints = tester
          .widgetList<BlindGlossHint>(find.byType(BlindGlossHint))
          .toList();
      expect(
        fsHints.map((h) => h.entry?.shortGloss).toList(),
        <String?>['书', '预订', '书', null],
      );
      expect(find.text('地图制图师'), findsNothing);
      expect(find.textContaining('隐马尔可夫'), findsNothing);

      // Toggling blindShowGloss OFF hides BlindGlossHint in fullscreen & normal.
      fsContainer.read(subtitleAppearancePrefsProvider.notifier).state =
          const SubtitleAppearancePrefs(blindShowGloss: false);
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(BlindGlossHint),
          matching: find.byType(Text),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'Seek cancels stale pre-analysis token and revision change immediately blanks rendered hints',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final cues = <PlayerCueItem>[
        const PlayerCueItem(
          index: 0,
          startMs: 0,
          endMs: 2000,
          text: 'Book a seat.',
        ),
        const PlayerCueItem(
          index: 1,
          startMs: 2000,
          endMs: 4000,
          text: 'Read a line.',
        ),
        const PlayerCueItem(
          index: 2,
          startMs: 4000,
          endMs: 6000,
          text: 'Book a flight.',
        ),
      ];
      final reqV1 = PlayerLaunchRequest(
        mediaId: 'm-seek',
        title: 'Seek Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        primaryTrackBindingId: 'bind-1',
        effectiveSubtitleDigest: 'digest-v1',
        primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
        cues: cues,
      );

      final seenCalls = <({String cueId, bool highPriority, CancelToken? token})>[];
      final cue0Gate = Completer<Result<CueGlossSnapshot, EchoError>>();
      final cue2Gate = Completer<Result<CueGlossSnapshot, EchoError>>();
      var allowImmediate = false;

      final pack = _makePack();
      final preAnalyzer = BlindGlossPreAnalyzer(
        packPort: _FakePackPort(pack),
        executor: _SyntheticBatchExecutor(
          onAnalyze: (request, cancelToken, highPriority) {
            seenCalls.add((
              cueId: request.cueId,
              highPriority: highPriority,
              token: cancelToken,
            ));
            if (!allowImmediate && request.cueId == 'cue-0') {
              return cue0Gate.future;
            }
            if (!allowImmediate && request.cueId == 'cue-2') {
              return cue2Gate.future;
            }
            final sense = CoarseSense.create(
              senseId: 'cs:book:v:2',
              lemma: 'book',
              pos: 'v',
              shortGloss:
                  request.subtitleRevision.effectiveSubtitleDigest == 'digest-v1'
                      ? '预订V1'
                      : '预订V2',
              glossLanguage: request.subtitleRevision.glossLanguage,
            ).valueOrNull!;
            final tokens = defaultTokenizeCue(request.cueText);
            final entries = tokens.map((t) {
              final lower = t.surface.toLowerCase();
              return _tok(
                rev: request.subtitleRevision,
                cueId: request.cueId,
                occ: t.occurrenceIndex,
                start: t.utf16Span.start,
                end: t.utf16Span.end,
                surface: t.surface,
                lemma: lower,
                idx: t.tokenIndex,
                decision: lower == 'book'
                    ? BlindRevealDecision.revealedByLayer0
                    : BlindRevealDecision.maskedByLayer0,
                layer0: lower == 'book'
                    ? ObjectiveCefrLevel.b2
                    : ObjectiveCefrLevel.a1,
                sense: lower == 'book' ? sense : null,
              );
            }).toList(growable: false);
            return Future<Result<CueGlossSnapshot, EchoError>>.value(
              CueGlossSnapshot.create(
                subtitleRevision: request.subtitleRevision,
                cueId: request.cueId,
                entries: entries,
                computedAtMs: 1,
              ),
            );
          },
        ),
      );
      addTearDown(preAnalyzer.dispose);

      await tester.pumpWidget(
        _desktopScope(
          overrides: <Override>[
            ...requiredFakePlayerPortOverrides(),
            playerMediaEngineProvider.overrideWithValue(fakeEngine),
            audioSessionBridgeProvider
                .overrideWithValue(FakeAudioSessionBridge()),
            languageProfileServiceProvider.overrideWithValue(profileService),
            pronunciationSpeakerProvider.overrideWithValue(fakeSpeaker),
            playerBlindGlossPackAvailabilityProvider.overrideWithValue(pack),
            playerBlindGlossGlossLanguageProvider
                .overrideWithValue(LanguageTag('zh-CN')),
            playerBlindGlossPreAnalyzerProvider.overrideWithValue(preAnalyzer),
          ],
          child: IntensivePlayerView(request: reqV1, onBack: () {}),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 20));

      expect(seenCalls.first.cueId, 'cue-0');
      expect(seenCalls.first.token?.isCancelled, isFalse);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(IntensivePlayerView)),
      );
      final controller =
          container.read(intensivePlayerControllerProvider(reqV1).notifier);
      controller.cycleDisplayMode();
      controller.cycleDisplayMode();
      await tester.pump();

      // Seek to cue 2: must immediately cancel cue-0's token and prioritize cue-2.
      final firstToken = seenCalls.first.token!;
      await controller.jumpToCue(2);
      await tester.pump(const Duration(milliseconds: 20));

      expect(firstToken.isCancelled, isTrue);
      expect(
        seenCalls.any((c) => c.cueId == 'cue-2' && c.highPriority),
        isTrue,
      );

      // Complete stale cue-0 AFTER cancellation -> must NOT leak onto screen.
      cue0Gate.complete(
        const Err<CueGlossSnapshot, EchoError>(
          EchoError(
            code: EchoErrorCode.cancelled,
            message: 'stale cancelled',
          ),
        ),
      );
      allowImmediate = true;
      final revV1 = resolvePlayerSubtitleRevision(
        request: reqV1,
        studyLanguage: StudyLibraryId.en,
        glossLanguage: LanguageTag('zh-CN'),
        packAvailability: pack,
      )!;
      final v1Sense = CoarseSense.create(
        senseId: 'cs:book:v:2',
        lemma: 'book',
        pos: 'v',
        shortGloss: '预订V1',
        glossLanguage: LanguageTag('zh-CN'),
      ).valueOrNull!;
      cue2Gate.complete(
        CueGlossSnapshot.create(
          subtitleRevision: revV1,
          cueId: 'cue-2',
          computedAtMs: 1,
          entries: <CueGlossTokenSnapshot>[
            _tok(
              rev: revV1,
              cueId: 'cue-2',
              occ: 0,
              start: 0,
              end: 4,
              surface: 'Book',
              lemma: 'book',
              idx: 0,
              decision: BlindRevealDecision.revealedByLayer0,
              layer0: ObjectiveCefrLevel.b2,
              sense: v1Sense,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('预订V1'), findsOneWidget);

      // Change digest -> V1 gloss vanishes immediately before V2 settles, then V2 renders.
      final reqV2 = PlayerLaunchRequest(
        mediaId: 'm-seek',
        title: 'Seek Test',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        primaryTrackBindingId: 'bind-1',
        effectiveSubtitleDigest: 'digest-v2',
        primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
        cues: cues,
      );
      controller.updateCues(reqV2);
      await tester.pump();
      expect(find.text('预订V1'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('预订V2'), findsOneWidget);
    },
  );

  testWidgets(
    'unavailable semantic pack blanks all three views, disables toggle with reason, and preserves manual lookup',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const req = PlayerLaunchRequest(
        mediaId: 'm-unavail',
        title: 'Unavailable Gate A',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        primaryLanguageCode: 'en',
        primaryTrackBindingId: 'bind-1',
        effectiveSubtitleDigest: 'digest-1',
        primaryLanguageMatchStatus: SubtitleLanguageMatchStatus.matched,
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 0,
            endMs: 5000,
            text: 'Look at these cartographers!',
            translation: '看看这些制图师！',
          ),
        ],
      );

      final overrides = <Override>[
        ...requiredFakePlayerPortOverrides(),
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        audioSessionBridgeProvider.overrideWithValue(FakeAudioSessionBridge()),
        languageProfileServiceProvider.overrideWithValue(profileService),
        pronunciationSpeakerProvider.overrideWithValue(fakeSpeaker),
        playerBlindGlossPackAvailabilityProvider.overrideWithValue(
          const LanguageResourcePackAvailability.unavailable(
            studyLanguage: StudyLibraryId.en,
            reason: ResourceUnavailableReason.packMissing,
          ),
        ),
      ];

      await tester.pumpWidget(
        _desktopScope(
          overrides: overrides,
          child: IntensivePlayerView(request: req, onBack: () {}),
        ),
      );
      await tester.pumpAndSettle();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pumpAndSettle();

      expect(find.byType(BlindGlossHint), findsNothing);
      expect(find.text('地图制图师'), findsNothing);

      // Cycle back to Bilingual so visible words can be tapped for manual lookup.
      await tester
          .tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pumpAndSettle();

      // Manual word lookup still works and shows offline definition.
      await tester.tap(find.text('cartographers!'));
      await tester.pumpAndSettle();
      expect(find.textContaining('地图制图师'), findsOneWidget);
      expect(fakeSpeaker.spoken.single.text, 'cartographer');

      // Single-Sentence Study retains plain cue card and manual rows, zero BlindGlossHint.
      await tester.tap(
        find.byKey(const ValueKey<String>('player_sentence_info_btn')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SentenceStudySheet), findsOneWidget);
      expect(find.byType(BlindGlossHint), findsNothing);
      expect(find.text('cartographer'), findsWidgets);
      await tester.tap(
        find.byKey(const ValueKey<String>('sentence_study_close_btn')),
      );
      await tester.pumpAndSettle();

      // Fullscreen shows zero BlindGlossHint and disabled switch with reason.
      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey<String>('fs_unavail_scope'),
          child: _desktopScope(
            overrides: overrides,
            child: FullscreenPlayerOverlay(
              request: req,
              desktop: true,
              onExitFullscreen: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final fsContainer = ProviderScope.containerOf(
        tester.element(find.byType(FullscreenPlayerOverlay)),
      );
      final fsController =
          fsContainer.read(intensivePlayerControllerProvider(req).notifier);
      fsController.cycleDisplayMode();
      fsController.cycleDisplayMode();
      await tester.pumpAndSettle();
      expect(find.byType(BlindGlossHint), findsNothing);

      await tester.tap(
        find.byKey(const ValueKey<String>('fullscreen_subtitle_settings_btn')),
      );
      await tester.pumpAndSettle();
      final swFinder =
          find.byKey(const ValueKey<String>('player_blind_show_gloss_switch'));
      await tester.ensureVisible(swFinder);
      final tile = tester.widget<SwitchListTile>(swFinder);
      expect(tile.onChanged, isNull);
      expect(tile.value, isFalse);
      expect(
        find.byKey(const ValueKey<String>('player_blind_show_gloss_reason')),
        findsOneWidget,
      );
    },
  );
}
