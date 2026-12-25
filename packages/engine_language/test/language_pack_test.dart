import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:test/test.dart';

void main() {
  group('BaseLanguagePacks', () {
    test('registers all five base packs with frozen names, codes, starting levels, and semantic flags', () {
      expect(
        BaseLanguagePacks.all.map((p) => p.code).toList(),
        <String>['en', 'es', 'ja', 'zh', 'ko'],
      );

      final en = BaseLanguagePacks.requireByCode('en');
      expect(en.displayNameZh, '英语');
      expect(en.startingLevel.displayLabel, 'A1');
      expect(en.startingLevel.cefrLevel, CefrLevel.a1);
      expect(en.hasSemanticSupport, isTrue);

      final es = BaseLanguagePacks.requireByCode('es');
      expect(es.displayNameZh, '西班牙语');
      expect(es.startingLevel.displayLabel, 'A1');
      expect(es.startingLevel.cefrLevel, CefrLevel.a1);
      expect(es.hasSemanticSupport, isFalse);

      final ja = BaseLanguagePacks.requireByCode('ja');
      expect(ja.displayNameZh, '日语');
      expect(ja.startingLevel.displayLabel, 'N5');
      expect(ja.startingLevel.cefrLevel, CefrLevel.a1);
      expect(ja.hasSemanticSupport, isFalse);

      final zh = BaseLanguagePacks.requireByCode('zh');
      expect(zh.displayNameZh, '中文');
      expect(zh.startingLevel.displayLabel, 'HSK1');
      expect(zh.startingLevel.cefrLevel, CefrLevel.a1);
      expect(zh.hasSemanticSupport, isFalse);

      final ko = BaseLanguagePacks.requireByCode('ko');
      expect(ko.displayNameZh, '韩语');
      expect(ko.startingLevel.displayLabel, 'TOPIK 1');
      expect(ko.startingLevel.cefrLevel, CefrLevel.a1);
      expect(ko.hasSemanticSupport, isFalse);
    });

    test('displayLabelForCefr returns ONLY the language own scale label without double tags or descriptors', () {
      expect(BaseLanguagePacks.requireByCode('en').displayLabelForCefr('A1'), 'A1');
      expect(BaseLanguagePacks.requireByCode('es').displayLabelForCefr('C2'), 'C2');
      expect(BaseLanguagePacks.requireByCode('ja').displayLabelForCefr('A1'), 'N5');
      expect(BaseLanguagePacks.requireByCode('ja').displayLabelForCefr('B1'), 'N3');
      expect(BaseLanguagePacks.requireByCode('ja').displayLabelForCefr('C2'), 'N1+');
      expect(BaseLanguagePacks.requireByCode('zh').displayLabelForCefr('A1'), 'HSK1');
      expect(BaseLanguagePacks.requireByCode('zh').displayLabelForCefr('B1'), 'HSK3-4');
      expect(BaseLanguagePacks.requireByCode('zh').displayLabelForCefr('C2'), 'HSK7-9');
      expect(BaseLanguagePacks.requireByCode('ko').displayLabelForCefr('A1'), 'TOPIK 1');
      expect(BaseLanguagePacks.requireByCode('ko').displayLabelForCefr('C1'), 'TOPIK 5');

      // Unknown raw label falls back to that language's starting label.
      expect(BaseLanguagePacks.requireByCode('ja').displayLabelForCefr('???'), 'N5');
      expect(BaseLanguagePacks.requireByCode('ko').parseLevel('topik1').cefrLevel, CefrLevel.a1);
      expect(BaseLanguagePacks.requireByCode('ja').parseLevel('N2').cefrLevel, CefrLevel.b2);
      expect(BaseLanguagePacks.requireByCode('zh').parseLevel('HSK5').displayLabel, 'HSK5');
    });

    test('matchAudioTrack follows D10: prefer default among matches, then first match, then container default', () {
      final ja = BaseLanguagePacks.requireByCode('ja');
      const tracks = <MediaTrackCandidate>[
        MediaTrackCandidate(id: 'a0', label: 'English', languageTag: 'eng', isDefault: true),
        MediaTrackCandidate(id: 'a1', label: 'Japanese Commentary', languageTag: 'jpn', isDefault: false),
        MediaTrackCandidate(id: 'a2', label: 'Japanese Main', languageTag: 'ja-JP', isDefault: true),
      ];
      expect(ja.matchAudioTrack(tracks)?.id, 'a2');

      const noDefaultMatch = <MediaTrackCandidate>[
        MediaTrackCandidate(id: 'a0', label: 'English', languageTag: 'en', isDefault: true),
        MediaTrackCandidate(id: 'a1', label: 'Spanish 1', languageTag: 'spa', isDefault: false),
        MediaTrackCandidate(id: 'a2', label: 'Spanish 2', languageTag: 'es-MX', isDefault: false),
      ];
      expect(BaseLanguagePacks.requireByCode('es').matchAudioTrack(noDefaultMatch)?.id, 'a1');

      // Zero language match -> fall back to container default track (D10).
      expect(BaseLanguagePacks.requireByCode('ko').matchAudioTrack(noDefaultMatch)?.id, 'a0');
    });

    test('matchPrimarySubtitle follows D12: unknown or mismatched stays null without guessing', () {
      final zh = BaseLanguagePacks.requireByCode('zh');
      const subs = <MediaTrackCandidate>[
        MediaTrackCandidate(id: 's0', label: 'Unknown', languageTag: 'und', isDefault: true),
        MediaTrackCandidate(id: 's1', label: 'English', languageTag: 'en', isDefault: false),
      ];
      expect(zh.matchPrimarySubtitle(subs), isNull);

      const withZh = <MediaTrackCandidate>[
        MediaTrackCandidate(id: 's0', label: 'English', languageTag: 'en', isDefault: true),
        MediaTrackCandidate(id: 's1', label: 'Simplified Chinese', languageTag: 'zh-Hans', isDefault: false),
        MediaTrackCandidate(id: 's2', label: 'Mandarin Default', languageTag: 'cmn', isDefault: true),
      ];
      expect(zh.matchPrimarySubtitle(withZh)?.id, 's2');
    });

    test('inferKnownLanguageTagFromFileName uses filename evidence and returns und when absent', () {
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Ep1.srt'), 'und');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Ep1.bonus.srt'), 'und');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Movie.en.srt'), 'en');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Movie.eng.vtt'), 'en');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Show.es-ES.ass'), 'es');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Anime.jpn.srt'), 'ja');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Doc.zh-CN.srt'), 'zh');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Drama.kor.srt'), 'ko');
      expect(BaseLanguagePacks.inferKnownLanguageTagFromFileName('Film.fr.srt'), 'und');
    });

    test('LanguageProfileService initializes new profiles at each language starting level and keeps existing levels', () async {
      final db = EchoDatabase.inMemory();
      final bus = DomainEventBus();
      try {
        final service = LanguageProfileService(db: db, eventBus: bus);
        for (final pack in BaseLanguagePacks.all) {
          final created = (await service.loadProfile(pack.code)).valueOrNull!;
          expect(created.cefrLevel, pack.startingLevel.cefrLevel.label);
        }

        // Existing saved level is preserved on subsequent load.
        await service.updateCefrLevel('en', CefrLevel.c1);
        final reloaded = (await service.loadProfile('en')).valueOrNull!;
        expect(reloaded.cefrLevel, 'C1');
      } finally {
        await bus.dispose();
        await db.close();
      }
    });
  });
}
