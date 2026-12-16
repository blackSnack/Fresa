import 'dart:convert';
import 'dart:typed_data';

import 'package:core_database/core_database.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeMediaEngine fakeEngine;
  late EchoDatabase db;

  setUp(() {
    fakeEngine = FakeMediaEngine(duration: const Duration(seconds: 30));
    db = EchoDatabase.inMemory();
  });

  tearDown(() async {
    await fakeEngine.dispose();
    await db.close();
  });

  Widget buildHarness({
    required PlayerLaunchRequest request,
    EchoDatabase? overrideDb,
    LocalSubtitlePicker? picker,
  }) {
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    return ProviderScope(
      overrides: [
        playerMediaEngineProvider.overrideWithValue(fakeEngine),
        if (overrideDb != null)
          playerDatabaseProvider.overrideWithValue(overrideDb),
        if (picker != null)
          localSubtitlePickerProvider.overrideWithValue(picker),
      ],
      child: MaterialApp(
        theme: buildEchoTheme(tokens, Brightness.light),
        home: Scaffold(
          body: IntensivePlayerView(
            request: request,
            onBack: () {},
          ),
        ),
      ),
    );
  }

  void assertNoWhisperCopy(WidgetTester tester) {
    for (final textWidget in tester.widgetList<Text>(find.byType(Text))) {
      final data = textWidget.data ?? textWidget.textSpan?.toPlainText() ?? '';
      expect(data.toLowerCase(), isNot(contains('whisper')));
    }
  }

  group('Ticket #4: 3-state subtitle mode, empty guide & track manager', () {
    testWidgets(
        'cycles 3-state subtitle modes and preserves mode across independent hide toggle',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const request = PlayerLaunchRequest(
        mediaId: 'm-mode',
        title: 'Mode Test Video',
        sourceScheme: 'asset',
        sourceUri: 'assets/demo/demo_sprite_fright.mp4',
        cues: <PlayerCueItem>[
          PlayerCueItem(
            index: 0,
            startMs: 500,
            endMs: 4500,
            text: 'Hello adorable creature.',
            translation: '你好可爱的小生物。',
          ),
        ],
      );

      await tester.pumpWidget(buildHarness(request: request));
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey<String>('player_subtitle_stage'));
      Finder stageText(String text) =>
          find.descendant(of: stage, matching: find.text(text));

      // Starts in Bilingual (双语)
      expect(find.widgetWithText(OutlinedButton, '双语'), findsOneWidget);
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsOneWidget);

      // Cycle -> Target Only (仅学习语)
      await tester.tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      expect(find.widgetWithText(OutlinedButton, '仅学习语'), findsOneWidget);
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsNothing);

      // Independent hide toggle hides cue text while preserving 仅学习语 mode
      await tester.tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
      await tester.pump();
      expect(stageText('字幕已隐藏（点击眼睛图标恢复）'), findsOneWidget);
      expect(stageText('adorable'), findsNothing);
      expect(find.widgetWithText(OutlinedButton, '仅学习语'), findsOneWidget);

      // Restore hide toggle -> still 仅学习语
      await tester.tap(find.byKey(const ValueKey<String>('player_sub_hide_btn')));
      await tester.pump();
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsNothing);

      // Cycle -> Blind (盲听) -> back to 双语
      await tester.tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      expect(find.widgetWithText(OutlinedButton, '盲听'), findsOneWidget);
      // Known A1 word 'Hello' is masked while C1 'adorable' is revealed by default
      expect(stageText('Hello'), findsNothing);
      expect(stageText('adorable'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('player_sub_mode_btn')));
      await tester.pump();
      expect(find.widgetWithText(OutlinedButton, '双语'), findsOneWidget);
      expect(stageText('adorable'), findsOneWidget);
      expect(stageText('你好可爱的小生物。'), findsOneWidget);
    });

    testWidgets(
        'renders 3-action unsubtitled guide without mentioning Whisper anywhere',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      const request = PlayerLaunchRequest(
        mediaId: 'm-empty',
        title: 'Unsubtitled Video',
        sourceScheme: 'local',
        sourceUri: '/tmp/unsubtitled.mp4',
        cues: <PlayerCueItem>[],
      );

      await tester.pumpWidget(
        buildHarness(request: request, overrideDb: db),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('empty_sub_local_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('empty_sub_online_btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('empty_sub_ai_btn')),
        findsOneWidget,
      );
      expect(find.text('本地外挂字幕'), findsOneWidget);
      expect(find.text('在线检索字幕'), findsOneWidget);
      expect(find.text('AI 生成字幕'), findsOneWidget);
      assertNoWhisperCopy(tester);

      await tester.tap(find.byKey(const ValueKey<String>('empty_sub_ai_btn')));
      await tester.pump();
      expect(find.textContaining('AI 生成字幕'), findsWidgets);
      assertNoWhisperCopy(tester);
    });

    testWidgets(
        'nudges secondary track delay by ±0.1s and persists offsetMs in EchoDatabase',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-offset',
              mediaType: 'video',
              title: 'Offset Test',
              sourceScheme: 'local',
              sourceUri: '/tmp/offset.mp4',
              updatedAt: now,
            ),
          );

      final repo = SubtitleRepository(db: db);
      const enSrt = '1\n00:00:01,000 --> 00:00:04,000\nHello world!\n';
      const zhSrt = '1\n00:00:01,000 --> 00:00:04,000\n你好世界！\n';

      await repo.bindLocalSubtitle(
        mediaId: 'm-offset',
        slot: SubtitleSlot.primaryTarget,
        languageCode: 'en',
        bytes: Uint8List.fromList(utf8.encode(enSrt)),
        fileName: 'en.srt',
      );
      await repo.bindLocalSubtitle(
        mediaId: 'm-offset',
        slot: SubtitleSlot.secondaryNative,
        languageCode: 'zh',
        bytes: Uint8List.fromList(utf8.encode(zhSrt)),
        fileName: 'zh.srt',
      );

      final track = (await repo.loadAlignedTrack('m-offset')).valueOrNull!;
      final request = PlayerLaunchRequest(
        mediaId: 'm-offset',
        title: 'Offset Test',
        sourceScheme: 'local',
        sourceUri: '/tmp/offset.mp4',
        cues: track.cues
            .map(
              (c) => PlayerCueItem(
                index: c.index,
                startMs: c.startMs,
                endMs: c.endMs,
                text: c.text,
                translation: c.translation,
              ),
            )
            .toList(growable: false),
      );

      await tester.pumpWidget(buildHarness(request: request, overrideDb: db));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('player_subtitle_mgr_btn')),
      );
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('sub_offset_value')))
            .data,
        '0.0s',
      );
      assertNoWhisperCopy(tester);

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_offset_plus_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('sub_offset_value')))
            .data,
        '0.1s',
      );

      var bindings = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-offset' && b.slot == 'secondary_native')
          .toList();
      expect(bindings.single.offsetMs, 100);

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_offset_minus_btn')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_offset_minus_btn')),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey<String>('sub_offset_value')))
            .data,
        '-0.1s',
      );

      bindings = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-offset' && b.slot == 'secondary_native')
          .toList();
      expect(bindings.single.offsetMs, -100);
    });

    testWidgets(
        'imports mixed bilingual SRT, confirms split into dual tracks, indexes FTS5 & updates player',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.into(db.mediaItems).insert(
            MediaItemsCompanion.insert(
              id: 'm-bilingual',
              mediaType: 'video',
              title: 'Bilingual Import Test',
              sourceScheme: 'local',
              sourceUri: '/tmp/bi.mp4',
              updatedAt: now,
            ),
          );

      const mixedSrt = '''
1
00:00:00,500 --> 00:00:04,500
Hello Mr. Snail!
你好，蜗牛先生！

2
00:00:05,000 --> 00:00:09,000
Welcome aboard our explorer.
欢迎登上我们的探索船。
''';

      const request = PlayerLaunchRequest(
        mediaId: 'm-bilingual',
        title: 'Bilingual Import Test',
        sourceScheme: 'local',
        sourceUri: '/tmp/bi.mp4',
        cues: <PlayerCueItem>[],
      );

      await tester.pumpWidget(
        buildHarness(
          request: request,
          overrideDb: db,
          picker: () async => LocalSubtitlePick(
            fileName: 'bilingual_demo.srt',
            bytes: Uint8List.fromList(utf8.encode(mixedSrt)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open Track Manager directly from unsubtitled empty-state local action
      await tester.tap(
        find.byKey(const ValueKey<String>('empty_sub_local_btn')),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('sub_import_local_btn')),
      );
      await tester.pumpAndSettle();

      // Mixed bilingual confirmation prompt
      expect(find.text('检测到双语混排字幕'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey<String>('bilingual_split_confirm_btn')),
      );
      await tester.pumpAndSettle();

      // Verify DB dual bindings & FTS5 index
      final bindings = (await db.select(db.subtitleBindings).get())
          .where((b) => b.mediaId == 'm-bilingual')
          .toList();
      expect(bindings, hasLength(2));
      expect(
        bindings.map((b) => b.slot).toSet(),
        equals(<String>{'primary_target', 'secondary_native'}),
      );

      final fts = await db.searchSubtitleFts('Snail');
      expect(fts, hasLength(1));
      expect(fts.single.mediaId, 'm-bilingual');

      // Close sheet -> player stage immediately displays imported bilingual cue
      await tester.tap(
        find.byKey(const ValueKey<String>('sub_mgr_close_btn')),
      );
      await tester.pumpAndSettle();

      expect(find.text('Snail!'), findsOneWidget);
      expect(find.text('你好，蜗牛先生！'), findsWidgets);
    });
  });
}
