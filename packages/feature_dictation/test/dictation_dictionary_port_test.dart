import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_dictation_ports.dart';

final class _SpyDictPort implements DictionaryPort {
  _SpyDictPort({
    required this.entriesByLemma,
    this.errorByLanguage = const <StudyLibraryId, EchoError>{},
  });

  final Map<String, DictionaryEntryDetail> entriesByLemma;
  final Map<StudyLibraryId, EchoError> errorByLanguage;

  final List<({StudyLibraryId lang, String surface, LanguageTag gloss})>
      lookupCalls =
      <({StudyLibraryId lang, String surface, LanguageTag gloss})>[];

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    final err = errorByLanguage[studyLanguage];
    if (err != null) return Err<String, EchoError>(err);
    return Ok<String, EchoError>(surfaceWord.trim().toLowerCase());
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    lookupCalls.add((
      lang: studyLanguage,
      surface: surfaceWord,
      gloss: glossLanguage,
    ));
    final err = errorByLanguage[studyLanguage];
    if (err != null) return Err<DictionaryEntryDetail?, EchoError>(err);
    final key = surfaceWord.trim().toLowerCase();
    return Ok<DictionaryEntryDetail?, EchoError>(entriesByLemma[key]);
  }
}

void main() {
  const desktopClass = DeviceClass(
    os: HostOperatingSystem.windows,
    formFactor: DeviceFormFactor.desktop,
    orientation: ScreenOrientation.landscape,
  );

  Widget buildHost({
    required List<Override> overrides,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      key: UniqueKey(),
      overrides: overrides,
      child: EchoDeviceClassScope(
        deviceClass: desktopClass,
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: const Scaffold(
            body: DictationTabView(animateBreathing: false),
          ),
        ),
      ),
    );
  }

  testWidgets(
    'Summary _saveMissedWord routes through DictionaryPort with glossLanguage and shows explicit unavailable error on packMissing without writing',
    (tester) async {
      final spy = _SpyDictPort(
        entriesByLemma: <String, DictionaryEntryDetail>{
          'stay': DictionaryEntryDetail(
            lemma: 'stay',
            pos: 'v.',
            ipaUk: '/steɪ/',
            ipaUs: '/steɪ/',
            meanings: const <String>['保持（SPY）'],
            cefrLevel: CefrLevel.a2,
            sourceId: 'spy-en',
          ),
        },
        errorByLanguage: <StudyLibraryId, EchoError>{
          StudyLibraryId.ja: const EchoError(
            code: EchoErrorCode.resourceUnavailable,
            message: '当前学习语种 "ja" 离线词典暂不可用',
            cause: ResourceUnavailableReason.packMissing,
          ),
        },
      );
      final enRecords = InMemoryLearningRecordPort();
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await enRecords.saveDictationItem(
        StudyLibraryId.en,
        DictationItemRecord(
          id: 'en-dict-1',
          languageCode: 'en',
          sourceKind: 'intensive',
          sentenceText: 'Stay brave.',
          updatedAt: now,
        ),
      );

      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        buildHost(
          overrides: buildFakeDictationOverrides(
            languageCode: 'en',
            learningRecords: enRecords,
            dictionaryPort: spy,
            glossLanguage: LanguageTag('zh-Hans'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('dictation_word_input_field')),
        'wrong ',
      );
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('dictation_save_missed_btn_stay')),
      );
      await tester.pumpAndSettle();

      expect(spy.lookupCalls, hasLength(1));
      expect(spy.lookupCalls.single.lang, StudyLibraryId.en);
      expect(spy.lookupCalls.single.surface, 'stay');
      expect(spy.lookupCalls.single.gloss, LanguageTag('zh-Hans'));
      final enCards = enRecords.flashcards.values.toList();
      expect(enCards, hasLength(1));
      expect(enCards.single.frontText, 'stay');
      expect(enCards.single.backMeaning, 'v. 保持（SPY）');
      expect(enCards.single.cefrLevel, 'A2');

      // Now JA with missing dictionary: explicit error SnackBar, zero writes.
      spy.lookupCalls.clear();
      final jaRecords = InMemoryLearningRecordPort();
      await jaRecords.saveDictationItem(
        StudyLibraryId.ja,
        DictationItemRecord(
          id: 'ja-dict-1',
          languageCode: 'ja',
          sourceKind: 'intensive',
          sentenceText: '学生 です。',
          updatedAt: now,
        ),
      );
      await tester.pumpWidget(
        buildHost(
          overrides: buildFakeDictationOverrides(
            languageCode: 'ja',
            learningRecords: jaRecords,
            dictionaryPort: spy,
            glossLanguage: LanguageTag('zh-Hans'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey<String>('dictation_word_input_field')),
        'wrong ',
      );
      await tester.pump();
      await tester
          .tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
      await tester.pumpAndSettle();

      final jaBtn = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>)
                .value
                .startsWith('dictation_save_missed_btn_'),
      );
      await tester.tap(jaBtn.first);
      await tester.pumpAndSettle();

      expect(spy.lookupCalls, hasLength(1));
      expect(spy.lookupCalls.single.lang, StudyLibraryId.ja);
      expect(jaRecords.flashcards, isEmpty);
      expect(find.textContaining('离线词典暂不可用'), findsOneWidget);
    },
  );
}
