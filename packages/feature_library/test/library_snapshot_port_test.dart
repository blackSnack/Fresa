import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_ports.dart';

void main() {
  group('MediaDetailView language mismatch banner (#153)', () {
    Widget wrapDetail({
      required String? primaryLang,
      required SubtitleLanguageMatchStatus matchStatus,
      String activeLanguageCode = 'en',
    }) {
      final port = FakeLibraryDataPort(
        mediaDetails: <String, MediaDetailSnapshot>{
          'm1': MediaDetailSnapshot(
            id: 'm1',
            mediaType: 'video',
            title: 'Snapshot Contract Film',
            sourceScheme: 'local',
            sourceUri: '/videos/contract.mp4',
            sourceLabel: '本地',
            durationMs: 60000,
            lastPositionMs: 0,
            sourceStatus: MediaSourceStatus.available,
            primaryLanguageCode: primaryLang,
            primaryLanguageMatchStatus: matchStatus,
            cues: const <LibrarySubtitleCue>[
              LibrarySubtitleCue(
                index: 0,
                startMs: 1000,
                endMs: 3000,
                text: 'Sample line.',
              ),
            ],
            words: const <MediaVocabItem>[],
            clips: const <MediaClipSummary>[],
          ),
        },
      );
      final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
      return ProviderScope(
        key: ValueKey<String>('detail_${activeLanguageCode}_${primaryLang}_$matchStatus'),
        overrides: <Override>[
          libraryDataPortProvider.overrideWithValue(port),
          languagePackRegistryProvider.overrideWithValue(
            LanguagePackRegistry.defaults(),
          ),
          libraryActiveLanguageCodeProvider
              .overrideWith((_) => activeLanguageCode),
          libraryActiveLevelLabelProvider.overrideWith((_) => 'B1'),
        ],
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: MediaDetailView(
              mediaId: 'm1',
              onBack: () {},
              onOpenPlayer: (_, {initialPositionMs = 0}) {},
            ),
          ),
        ),
      );
    }

    testWidgets(
        'shows detail_language_mismatch_banner when primary mismatches and keeps play CTA enabled',
        (tester) async {
      await tester.pumpWidget(
        wrapDetail(
          primaryLang: 'ja',
          matchStatus: SubtitleLanguageMatchStatus.mismatch,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('detail_language_mismatch_banner')),
        findsOneWidget,
      );
      expect(find.textContaining('AB'), findsOneWidget);
      expect(find.textContaining('听写'), findsOneWidget);

      final playButton = tester.widget<FilledButton>(
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      expect(playButton.onPressed, isNotNull);
    });

    testWidgets(
        'hides detail_language_mismatch_banner when primary is und or matched',
        (tester) async {
      await tester.pumpWidget(
        wrapDetail(
          primaryLang: 'und',
          matchStatus: SubtitleLanguageMatchStatus.unknown,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('detail_language_mismatch_banner')),
        findsNothing,
      );

      await tester.pumpWidget(
        wrapDetail(
          primaryLang: 'en',
          matchStatus: SubtitleLanguageMatchStatus.matched,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('detail_language_mismatch_banner')),
        findsNothing,
      );
    });

    test('librarySubtitleSnapshotPortProvider delegates cleanly when overridden',
        () async {
      final fakeSnapPort = FakeSubtitleSnapshotPort(
        (libId, mediaId, cefr) => throw StateError('not invoked'),
      );
      final container = ProviderContainer(
        overrides: <Override>[
          librarySubtitleSnapshotPortProvider.overrideWithValue(fakeSnapPort),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(librarySubtitleSnapshotPortProvider), same(fakeSnapPort));
    });
  });
}
