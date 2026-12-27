import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/adapters/dictionary_basic_gloss_adapter.dart';
import 'package:engine_language/engine_language.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

List<String> _splitTopLevelGlossTerms(String raw) {
  final terms = <String>[];
  final buf = StringBuffer();
  var depth = 0;
  for (final rune in raw.runes) {
    final ch = String.fromCharCode(rune);
    if (ch == '(' || ch == '（') {
      depth++;
      buf.write(ch);
      continue;
    }
    if ((ch == ')' || ch == '）') && depth > 0) {
      depth--;
      buf.write(ch);
      continue;
    }
    if (depth == 0 &&
        (ch == '；' || ch == ';' || ch == '，' || ch == ',' || ch == '、')) {
      final token = buf.toString().trim();
      if (token.isNotEmpty) terms.add(token);
      buf.clear();
      continue;
    }
    buf.write(ch);
  }
  final tail = buf.toString().trim();
  if (tail.isNotEmpty) terms.add(tail);
  return terms;
}

void _expectNoRepeatedGlossTerms(List<String> meanings, {String? reason}) {
  final seen = <String>{};
  for (final sense in meanings) {
    for (final term in _splitTopLevelGlossTerms(sense)) {
      final key = term.trim().toLowerCase();
      expect(
        seen.add(key),
        isTrue,
        reason:
            '${reason ?? 'Expected no repeated gloss term'}, duplicate="$term" in $meanings',
      );
    }
  }
}

void main() {
  late SqliteBaseEnLexiconBackend lexicon;
  late BaseEnLexiconPortAdapter adapter;

  setUpAll(() {
    lexicon = openBaseEnLexiconFile('assets/dict/en_base_lexicon.sqlite');
    adapter = BaseEnLexiconPortAdapter(lexicon);
  });

  tearDownAll(() {
    lexicon.close();
  });

  test(
    'real en_base_lexicon.sqlite help lookup eliminates duplicate synonymous senses while preserving order, POS, CEFR, source, and distinct meanings',
    () async {
      final res = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'help',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(res.isOk, isTrue);
      final detail = res.valueOrNull!;
      expect(detail.lemma, 'help');
      expect(detail.pos, 'v./n.');
      expect(detail.cefrLevel, CefrLevel.a1);
      expect(detail.sourceId, 'echo-en-base-lexicon-v1');
      expect(detail.ipaUk, isNotEmpty);
      expect(detail.ipaUs, isNotEmpty);
      expect(detail.examples, isNotEmpty);

      // First sense order must remain intact.
      expect(detail.meanings.first, '帮忙；援助；帮；帮助');

      // Permuted duplicate from sense 2 must not appear.
      expect(detail.meanings, isNot(contains('帮助；帮忙；帮；援助')));

      // Every normalized gloss term appears at most once across senses.
      _expectNoRepeatedGlossTerms(detail.meanings, reason: 'help');

      // Genuine distinct senses must be retained.
      final joined = detail.meanings.join(' · ');
      expect(joined, contains('有用'));
      expect(joined, contains('起作用'));
      expect(joined, contains('能控制'));
      expect(joined, contains('帮助者'));

      // Single-sentence top-3 summary must have no repeated terms.
      expect(
        detail.meanings.take(3).join(' · '),
        '帮忙；援助；帮；帮助 · 有用；起作用 · 能自已；能控制',
      );
    },
  );

  test(
    'real en_base_lexicon.sqlite polysemous, overlapping, subset, inflected, cross-POS, unrated, and unknown words behave consistently',
    () async {
      // Disjoint polysemy preserved verbatim.
      final bank = (await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'bank',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull!;
      expect(bank.pos, 'n./v.');
      expect(bank.meanings.take(3).toList(), <String>[
        '河边；岸；岸边',
        '银行；存放款金融机构',
        '倾斜飞行；带坡度转弯',
      ]);

      // Overlapping / subset / exact-dup words have zero repeated terms.
      for (final word in <String>[
        'support',
        'book',
        'lead',
        'avoid',
        'run',
        'play',
        'give',
        'light',
      ]) {
        final detail = (await adapter.lookupWord(
          studyLanguage: StudyLibraryId.en,
          surfaceWord: word,
          glossLanguage: LanguageTag('zh-Hans'),
        ))
            .valueOrNull!;
        expect(detail.meanings, isNotEmpty, reason: word);
        _expectNoRepeatedGlossTerms(detail.meanings, reason: word);
      }

      // Inflected forms resolve to the same deduplicated help meanings.
      final base = (await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'help',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull!;
      for (final surface in <String>['helped', 'helps', 'Help!']) {
        final inflected = (await adapter.lookupWord(
          studyLanguage: StudyLibraryId.en,
          surfaceWord: surface,
          glossLanguage: LanguageTag('zh-Hans'),
        ))
            .valueOrNull!;
        expect(inflected.lemma, 'help', reason: surface);
        expect(inflected.meanings, base.meanings, reason: surface);
      }

      // Direct headword homograph stays distinct (no false lemmatization).
      final helping = (await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'helping',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull!;
      expect(helping.lemma, 'helping');
      expect(helping.pos, 'n.');
      expect(helping.cefrLevel, isNull);
      expect(helping.meanings, <String>['份；份量']);

      // Unrated word keeps null CEFR and empty meanings (blank, never fabricated).
      final shameless = (await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'shameless',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull!;
      expect(shameless.cefrLevel, isNull);
      expect(shameless.meanings, isEmpty);

      // Unknown word returns null.
      final unknown = await adapter.lookupWord(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'unlistedwordxyz',
        glossLanguage: LanguageTag('zh-Hans'),
      );
      expect(unknown.isOk, isTrue);
      expect(unknown.valueOrNull, isNull);
    },
  );

  test(
    'DictionaryBasicGlossAdapter, manualWordLookupProvider, and flashcard conversion consume deduplicated meanings consistently',
    () async {
      final basicAdapter = DictionaryBasicGlossAdapter(
        dictionaryPort: adapter,
        registry: LanguagePackRegistry.defaults(),
        lexiconMetadataByLanguage: <StudyLibraryId, BasicLexiconMetadata>{
          StudyLibraryId.en: const BasicLexiconMetadata(
            lexiconId: 'echo-en-base-lexicon-v1',
            version: '1.0.0',
          ),
        },
      );

      // Automatic short gloss preserves first sense and A1 level.
      final autoHelp = (await basicAdapter.lookupBasicGloss(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'help',
        lemma: 'help',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull!;
      expect(autoHelp.shortGloss, '帮忙；援助；帮；帮助');
      expect(autoHelp.cefrLevel, ObjectiveCefrLevel.a1);
      expect(autoHelp.sourceId, 'echo-en-base-lexicon-v1');

      // Unrated / no-zh-gloss word stays null (no fabricated level or gloss).
      final autoShameless = (await basicAdapter.lookupBasicGloss(
        studyLanguage: StudyLibraryId.en,
        surfaceWord: 'shameless',
        lemma: 'shameless',
        glossLanguage: LanguageTag('zh-Hans'),
      ))
          .valueOrNull;
      expect(autoShameless, isNull);

      // Manual lookup provider + flashcard entry stay aligned and deduped.
      final container = ProviderContainer(
        overrides: <Override>[
          dictionaryPortProvider.overrideWithValue(adapter),
          playerBlindGlossGlossLanguageProvider.overrideWithValue(
            LanguageTag('zh-Hans'),
          ),
        ],
      );
      addTearDown(container.dispose);

      final view = await container.read(
        manualWordLookupProvider(
          (
            studyLanguage: StudyLibraryId.en,
            surfaceWord: 'help',
            isMismatch: false,
          ),
        ).future,
      );
      expect(view.isFound, isTrue);
      expect(view.cefrLevel, CefrLevel.a1);
      expect(view.pos, 'v./n.');
      expect(
        view.meaningPrimary,
        '帮忙；援助；帮；帮助 · 有用；起作用 · 能自已；能控制',
      );
      expect(view.ipaUk, isNotEmpty);
      expect(view.ipaUs, isNotEmpty);

      final cardEntry = view.toFlashcardDictEntry();
      expect(cardEntry, isNotNull);
      expect(cardEntry!.meaningZh, view.meaningPrimary);
      expect(cardEntry.cefr, CefrLevel.a1);
      expect(cardEntry.pos, 'v./n.');

      // No-gloss unrated word renders blank meaningPrimary and null CEFR.
      final blankView = await container.read(
        manualWordLookupProvider(
          (
            studyLanguage: StudyLibraryId.en,
            surfaceWord: 'shameless',
            isMismatch: false,
          ),
        ).future,
      );
      expect(blankView.isFound, isTrue);
      expect(blankView.cefrLevel, isNull);
      expect(blankView.meaningPrimary, isEmpty);
    },
  );

  test(
    'dedupeDictionaryMeanings handles permutations, punctuation, whitespace, case, subsets, overlaps, intra-sense dupes, parentheticals, and blank inputs',
    () {
      // Exact duplicate and reordered permutation with mixed delimiters & punctuation.
      expect(
        dedupeDictionaryMeanings(<String>[
          '帮忙；援助；帮；帮助',
          '帮助; 帮忙, 援助、帮。',
          '帮忙；援助；帮；帮助',
        ]),
        <String>['帮忙；援助；帮；帮助'],
      );

      // Intra-sense duplicates preserve first-occurrence order.
      expect(
        dedupeDictionaryMeanings(<String>['帮助；帮忙；帮助；援助；帮忙']),
        <String>['帮助；帮忙；援助'],
      );

      // Partial overlap strips seen terms and keeps novel terms in original order.
      expect(
        dedupeDictionaryMeanings(<String>[
          '帮忙；援助；帮；帮助',
          '有用；帮忙；帮助；起作用',
          '帮忙；帮助',
          '帮助者；帮手',
        ]),
        <String>['帮忙；援助；帮；帮助', '有用；起作用', '帮助者；帮手'],
      );

      // Strict subset suppressed.
      expect(
        dedupeDictionaryMeanings(<String>['书籍；书；著作；图书', '书籍；书；图书']),
        <String>['书籍；书；著作；图书'],
      );

      // Disjoint polysemy preserved verbatim (including original separators).
      expect(
        dedupeDictionaryMeanings(<String>['河边, 岸', '银行；金融机构']),
        <String>['河边, 岸', '银行；金融机构'],
      );

      // Parenthetical qualifiers containing delimiters stay intact.
      expect(
        dedupeDictionaryMeanings(<String>[
          '是（be 的第一人称，单数；现在式）',
          '存在',
        ]),
        <String>['是（be 的第一人称，单数；现在式）', '存在'],
      );

      // Case and whitespace normalization for Latin terms.
      expect(
        dedupeDictionaryMeanings(<String>['Give   Help; Aid', 'give help, Support']),
        <String>['Give   Help; Aid', 'Support'],
      );

      // Empty and punctuation-only entries dropped; all-empty returns empty list.
      expect(
        dedupeDictionaryMeanings(<String>['', '   ', '；，、。', '帮助']),
        <String>['帮助'],
      );
      expect(
        dedupeDictionaryMeanings(<String>['', '   ', '；，、。']),
        isEmpty,
      );
    },
  );
}
