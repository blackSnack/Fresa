import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'mid-session exit routes to summary view and SFX hooks fire on key & error',
      (tester) async {
    final db = EchoDatabase.inMemory();
    addTearDown(db.close);
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await db.into(db.dictationItems).insert(
          DictationItemsCompanion.insert(
            id: 'd-sfx-1',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: 'Hello world',
            updatedAt: now,
          ),
        );

    final played = <({String assetPath, int volume})>[];
    late ProviderContainer container;
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          dictationDatabaseProvider.overrideWithValue(db),
          dictationSfxSettingsProvider.overrideWith(
            (_) => const DictationSfxSettings(
              enabled: true,
              volume: 70,
              keySfxId: '02',
              errorSfxId: '05',
            ),
          ),
          dictationSfxPlayAssetProvider.overrideWithValue(
            (assetPath, volume) async {
              played.add((assetPath: assetPath, volume: volume));
            },
          ),
        ],
        child: Builder(
          builder: (ctx) {
            container = ProviderScope.containerOf(ctx);
            return MaterialApp(
              theme: buildEchoTheme(tokens, Brightness.light),
              home: const Scaffold(
                body: DictationTabView(animateBreathing: false),
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('dictation_start_btn')));
    await tester.pumpAndSettle();
    expect(container.read(dictationZenModeProvider), isTrue);

    // Type a wrong word and submit with Space -> triggers key SFX then error SFX.
    await tester.enterText(
      find.byKey(const ValueKey<String>('dictation_word_input_field')),
      'wrng ',
    );
    await tester.pump();
    expect(
      played.any((e) => e.assetPath == 'assets/sfx/05/Error_05_Mellow_Chime.wav' && e.volume == 70),
      isTrue,
    );

    // Type a valid character -> triggers key SFX for set 02.
    await tester.enterText(
      find.byKey(const ValueKey<String>('dictation_word_input_field')),
      'h',
    );
    await tester.pump();
    expect(
      played.any((e) => e.assetPath == 'assets/sfx/02/Key_02_Wood.wav' && e.volume == 70),
      isTrue,
    );

    // Mid-session exit -> shows early-exit summary instead of jumping straight to entry.
    await tester.tap(find.byKey(const ValueKey<String>('dictation_exit_zen_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('dictation_summary_view')), findsOneWidget);
    expect(find.text('本轮已提前结束'), findsOneWidget);
    expect(find.text('0 / 1'), findsOneWidget);
    expect(container.read(dictationZenModeProvider), isFalse);

    // Returning from summary goes back to entry screen.
    await tester.tap(find.byKey(const ValueKey<String>('dictation_finish_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('dictation_start_btn')), findsOneWidget);
  });
}
