import 'package:engine_language/engine_language.dart';
import 'package:test/test.dart';

void main() {
  group('StudyLanguagePack five-language dictation tokenization & grading (#154)', () {
    test('all five base language packs implement StudyLanguagePack', () {
      for (final pack in BaseLanguagePacks.all) {
        expect(pack, isA<StudyLanguagePack>());
        expect(pack.tokenizeSentence(''), isEmpty);
        expect(pack.tokenizeSentence('   '), isEmpty);
        expect(pack.tokenizeSentence('。。。！？'), isEmpty);
        expect(pack.isWordMatchLoose('', 'a'), isFalse);
        expect(pack.isWordMatchLoose('a', ''), isFalse);
      }
    });

    test('English preserves full loose grading and apostrophe/punctuation slots', () {
      const StudyLanguagePack en = BaseLanguagePacks.en;
      expect(en.isWordMatchLoose('dont', "don't"), isTrue);
      expect(en.isWordMatchLoose('wont', 'won’t'), isTrue);
      expect(en.isWordMatchLoose('its', "It's"), isTrue);
      expect(en.isWordMatchLoose('HELLO!', 'hello'), isTrue);
      expect(en.isWordMatchLoose('walk', 'run'), isFalse);

      final tokens = en.tokenizeSentence("Wait, don't run!");
      expect(tokens.map((t) => t.word), <String>['Wait', "don't", 'run']);
      expect(tokens[0].trailingPunctuation, ',');
      expect(tokens[2].trailingPunctuation, '!');
    });

    test('Spanish preserves inverted punctuation and accented characters', () {
      const StudyLanguagePack es = BaseLanguagePacks.es;
      final tokens = es.tokenizeSentence('¿Cómo estás, niño? ¡Qué bien!');
      expect(
        tokens.map((t) => t.word).toList(),
        <String>['Cómo', 'estás', 'niño', 'Qué', 'bien'],
      );
      expect(tokens[0].leadingPunctuation, '¿');
      expect(tokens[1].trailingPunctuation, ',');
      expect(tokens[2].trailingPunctuation, '?');
      expect(tokens[3].leadingPunctuation, '¡');
      expect(tokens[4].trailingPunctuation, '!');

      expect(es.isWordMatchLoose('cómo', '¿Cómo?'), isTrue);
      expect(es.isWordMatchLoose('niño', 'Niño!'), isTrue);
      expect(es.isWordMatchLoose('nino', 'niño'), isFalse);
      expect(es.isWordMatchLoose('si', 'sí'), isFalse);

      // Unspaced comma still splits cleanly.
      final compact = es.tokenizeSentence('hola,mundo');
      expect(compact.map((t) => t.word).toList(), <String>['hola', 'mundo']);
    });

    test('Japanese splits script boundaries safely while keeping prolonged sound marks and punctuation', () {
      const StudyLanguagePack ja = BaseLanguagePacks.ja;
      final coffee = ja.tokenizeSentence('私はコーヒーを飲みます。');
      expect(
        coffee.map((t) => t.word).toList(),
        <String>['私', 'は', 'コーヒー', 'を', '飲', 'みます'],
      );
      expect(coffee.last.trailingPunctuation, '。');

      final brackets = ja.tokenizeSentence('「東京タワー」に行きました！');
      expect(
        brackets.map((t) => t.word).toList(),
        <String>['東京', 'タワー', 'に', '行', 'きました'],
      );
      expect(brackets[0].leadingPunctuation, '「');
      expect(brackets[1].trailingPunctuation, '」');
      expect(brackets.last.trailingPunctuation, '！');

      final interpunct = ja.tokenizeSentence('トーマス・エジソン');
      expect(
        interpunct.map((t) => t.word).toList(),
        <String>['トーマス', 'エジソン'],
      );

      final kanaOnly = ja.tokenizeSentence('おはようございます。');
      expect(kanaOnly.map((t) => t.word).toList(), <String>['おはようございます']);

      expect(ja.isWordMatchLoose('コーヒー', 'コーヒー。'), isTrue);
      expect(ja.isWordMatchLoose('コヒ', 'コーヒー'), isFalse);
      expect(ja.isWordMatchLoose('東京', '「東京」'), isTrue);
    });

    test('Chinese handles full-width punctuation, mixed scripts, and non-BMP surrogate pairs', () {
      const StudyLanguagePack zh = BaseLanguagePacks.zh;
      final clause = zh.tokenizeSentence('“你好，世界！”');
      expect(clause.map((t) => t.word).toList(), <String>['你好', '世界']);
      expect(clause[0].leadingPunctuation, '“');
      expect(clause[0].trailingPunctuation, '，');
      expect(clause[1].trailingPunctuation, '！”');

      final mixed = zh.tokenizeSentence('我在2026年学习Flutter。');
      expect(
        mixed.map((t) => t.word).toList(),
        <String>['我在', '2026', '年学习', 'Flutter'],
      );
      expect(mixed.last.trailingPunctuation, '。');

      // Non-BMP CJK Extension B character (𠮷, U+20BB7) must never split/crash.
      final extB = zh.tokenizeSentence('𠮷野家好吃！');
      expect(extB.map((t) => t.word).toList(), <String>['𠮷野家好吃']);
      expect(zh.isWordMatchLoose('𠮷野家好吃', '𠮷野家好吃！'), isTrue);

      // Japanese choonpu (ー, U+30FC) is not treated as a word rune in Chinese.
      final choonpu = zh.tokenizeSentence('你好ー世界');
      expect(choonpu.map((t) => t.word).toList(), <String>['你好', '世界']);
    });

    test('Korean preserves Hangul eojeols and strips surrounding punctuation safely', () {
      const StudyLanguagePack ko = BaseLanguagePacks.ko;
      final tokens = ko.tokenizeSentence('안녕하세요, 오늘 날씨가 정말 좋네요!');
      expect(
        tokens.map((t) => t.word).toList(),
        <String>['안녕하세요', '오늘', '날씨가', '정말', '좋네요'],
      );
      expect(tokens[0].trailingPunctuation, ',');
      expect(tokens.last.trailingPunctuation, '!');

      final quotes = ko.tokenizeSentence('「사랑해요」라고 말했어요.');
      expect(
        quotes.map((t) => t.word).toList(),
        <String>['사랑해요', '라고', '말했어요'],
      );
      expect(quotes[0].leadingPunctuation, '「');
      expect(quotes[0].trailingPunctuation, '」');

      expect(ko.isWordMatchLoose('안녕하세요', '안녕하세요!'), isTrue);
      expect(ko.isWordMatchLoose('오늘', '내일'), isFalse);
    });
  });
}
