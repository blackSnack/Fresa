import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_player/src/application/audio_track_session_controller.dart';
import 'package:feature_player/src/application/track_and_skip_models.dart';
import 'package:feature_player/src/ui/skip_intro_outro_dialog.dart';
import 'package:feature_player/src/ui/track_manager_shell.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _wrapWithStyle(
  Widget child, {
  String styleId = EchoStyleRegistry.defaultStyleId,
  Brightness brightness = Brightness.light,
  DeviceFormFactor formFactor = DeviceFormFactor.desktop,
}) {
  final tokens = EchoStyleRegistry.resolve(
    styleId: styleId,
    brightness: brightness,
  );
  return MaterialApp(
    theme: buildEchoTheme(tokens, brightness).copyWith(
      splashFactory: NoSplash.splashFactory,
    ),
    home: EchoDeviceClassScope(
      deviceClass: DeviceClass(
        os: formFactor == DeviceFormFactor.phone
            ? HostOperatingSystem.ios
            : HostOperatingSystem.windows,
        formFactor: formFactor,
        orientation: formFactor == DeviceFormFactor.phone
            ? ScreenOrientation.portrait
            : ScreenOrientation.landscape,
      ),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

void main() {
  const tracks = <AudioTrackDescriptor>[
    AudioTrackDescriptor(
      id: '1',
      title: 'English (Main)',
      languageCode: 'en',
      isDefault: true,
    ),
    AudioTrackDescriptor(
      id: '2',
      title: 'Español (Dub)',
      languageCode: 'es',
    ),
  ];

  group('TrackManagerShell & AudioTrack UI (D30–D38)', () {
    testWidgets(
      'level 1 shows two tabs, hides delay/gain/codec metadata, separates select and settings',
      (tester) async {
        final persistence = InMemoryTrackAndSkipPersistence(
          selectedTrackIdByMedia: <String, String>{'ep1': '1'},
          trackSettingsByMedia: <String, List<MediaAudioTrackSettingRecord>>{
            'ep1': <MediaAudioTrackSettingRecord>[
              const MediaAudioTrackSettingRecord(
                mediaId: 'ep1',
                trackId: '1',
                delayMs: 500,
                gainDb: 4,
                languageCode: 'en',
                title: 'English (Main)',
                isDefault: true,
                updatedAt: 1,
              ),
              const MediaAudioTrackSettingRecord(
                mediaId: 'ep1',
                trackId: '2',
                delayMs: -250,
                gainDb: -3,
                languageCode: 'es',
                title: 'Español (Dub)',
                updatedAt: 1,
              ),
            ],
          },
          seriesCandidatesByContainer:
              <String, List<SeriesAudioEpisodeCandidate>>{
            'series-1': const <SeriesAudioEpisodeCandidate>[
              SeriesAudioEpisodeCandidate(episodeId: 'ep1', tracks: tracks),
              SeriesAudioEpisodeCandidate(
                episodeId: 'ep2',
                tracks: <AudioTrackDescriptor>[
                  AudioTrackDescriptor(
                    id: '9',
                    title: 'Spanish Track',
                    languageCode: 'es',
                  ),
                ],
              ),
              SeriesAudioEpisodeCandidate(
                episodeId: 'ep3',
                tracks: <AudioTrackDescriptor>[
                  AudioTrackDescriptor(
                    id: '3',
                    title: 'Japanese Track',
                    languageCode: 'ja',
                  ),
                ],
              ),
            ],
          },
        );
        final transport = InMemoryPlaybackTransportPort(
          availableTracks: const <PlaybackAudioTrack>[
            PlaybackAudioTrack(
              id: '1',
              title: 'English (Main)',
              languageCode: 'en',
            ),
            PlaybackAudioTrack(
              id: '2',
              title: 'Español (Dub)',
              languageCode: 'es',
            ),
          ],
        );
        final controller = AudioTrackSessionController(
          mediaId: 'ep1',
          containerId: 'series-1',
          tracks: tracks,
          persistence: persistence,
          transport: transport,
          initialActiveTrackId: '1',
        );
        addTearDown(controller.dispose);
        addTearDown(transport.dispose);
        await controller.load();

        await tester.pumpWidget(
          _wrapWithStyle(
            TrackManagerShell(
              audioController: controller,
              isSeriesEpisode: true,
              subtitleTabBuilder: (_) => const Text('字幕槽位占位'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('轨道管理'), findsOneWidget);
        expect(find.text('字幕轨道'), findsOneWidget);
        expect(find.text('音频轨道'), findsOneWidget);
        expect(find.text('字幕槽位占位'), findsOneWidget);

        // Switch to Audio tab.
        await tester.tap(find.byKey(const ValueKey<String>('track_tab_audio')));
        await tester.pumpAndSettle();

        expect(find.text('English (Main)'), findsOneWidget);
        expect(find.text('Español (Dub)'), findsOneWidget);

        // Level 1 must NOT show delay/gain numbers or technical metadata.
        expect(find.textContaining('500 ms'), findsNothing);
        expect(find.textContaining('-250 ms'), findsNothing);
        expect(find.textContaining('+4 dB'), findsNothing);
        expect(find.textContaining('-3 dB'), findsNothing);
        expect(find.textContaining('48kHz'), findsNothing);
        expect(find.textContaining('AAC'), findsNothing);

        // Tapping settings icon on inactive track 2 opens level 2 WITHOUT switching track.
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_track_settings_2')),
        );
        await tester.pumpAndSettle();

        expect(controller.state.activeTrackId, '1');
        expect(transport.currentState.activeAudioTrackId, '1');
        expect(find.text('Español (Dub)'), findsOneWidget);
        expect(find.text('-250 ms'), findsOneWidget);
        expect(find.text('-3 dB'), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('audio_inactive_track_hint')),
          findsOneWidget,
        );
        // No Save/Confirm button (D37 real-time auto-save).
        expect(find.text('保存'), findsNothing);
        expect(find.text('确认'), findsNothing);

        // Stepper increments delay by +50ms and gain by +1dB without switching track.
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_delay_plus_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_gain_plus_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('-200 ms'), findsOneWidget);
        expect(find.text('-2 dB'), findsOneWidget);
        expect(controller.state.activeTrackId, '1');

        // Independent reset: reset delay only, gain stays -2 dB.
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_delay_reset_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('0 ms'), findsOneWidget);
        expect(find.text('-2 dB'), findsOneWidget);

        // Reset gain only.
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_gain_reset_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('0 dB'), findsOneWidget);

        // Back to level 1 and select track 2 immediately switches active track.
        await tester.tap(find.byKey(const ValueKey<String>('track_mgr_back_btn')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_track_select_2')),
        );
        await tester.pumpAndSettle();
        expect(controller.state.activeTrackId, '2');
        expect(transport.currentState.activeAudioTrackId, '2');
      },
    );

    testWidgets(
      'batch apply to series requires explicit confirmation and cancel keeps other episodes untouched',
      (tester) async {
        final persistence = InMemoryTrackAndSkipPersistence(
          selectedTrackIdByMedia: <String, String>{
            'ep1': '1',
            'ep2': 'orig-2',
            'ep3': 'orig-3',
          },
          trackSettingsByMedia: <String, List<MediaAudioTrackSettingRecord>>{
            'ep1': const <MediaAudioTrackSettingRecord>[
              MediaAudioTrackSettingRecord(
                mediaId: 'ep1',
                trackId: '1',
                delayMs: 300,
                gainDb: 2,
                languageCode: 'en',
                title: 'English (Main)',
                isDefault: true,
                updatedAt: 1,
              ),
            ],
            'ep2': const <MediaAudioTrackSettingRecord>[
              MediaAudioTrackSettingRecord(
                mediaId: 'ep2',
                trackId: 'orig-2',
                delayMs: 0,
                gainDb: 0,
                languageCode: 'es',
                updatedAt: 1,
              ),
            ],
          },
          seriesCandidatesByContainer:
              const <String, List<SeriesAudioEpisodeCandidate>>{
            'series-1': <SeriesAudioEpisodeCandidate>[
              SeriesAudioEpisodeCandidate(episodeId: 'ep1', tracks: tracks),
              SeriesAudioEpisodeCandidate(
                episodeId: 'ep2',
                tracks: <AudioTrackDescriptor>[
                  AudioTrackDescriptor(
                    id: '9',
                    title: 'English',
                    languageCode: 'en',
                  ),
                ],
              ),
              SeriesAudioEpisodeCandidate(
                episodeId: 'ep3',
                tracks: <AudioTrackDescriptor>[
                  AudioTrackDescriptor(
                    id: '7',
                    title: 'Japanese',
                    languageCode: 'ja',
                  ),
                ],
              ),
            ],
          },
        );
        final controller = AudioTrackSessionController(
          mediaId: 'ep1',
          containerId: 'series-1',
          tracks: tracks,
          persistence: persistence,
          initialActiveTrackId: '1',
        );
        addTearDown(controller.dispose);
        await controller.load();

        await tester.pumpWidget(
          _wrapWithStyle(
            TrackManagerShell(
              audioController: controller,
              initialTab: TrackManagerTab.audio,
              isSeriesEpisode: true,
              subtitleTabBuilder: (_) => const SizedBox.shrink(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Cancel leaves ep2 and ep3 untouched while keeping ep1 and snaps switch back OFF.
        expect(
          tester
              .widget<Switch>(
                find.byKey(const ValueKey<String>('audio_apply_series_switch')),
              )
              .value,
          isFalse,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_switch')),
        );
        await tester.pumpAndSettle();
        // No extra checkboxes in batch confirmation dialog (D38).
        expect(find.byType(Checkbox), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_cancel_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Switch>(
                find.byKey(const ValueKey<String>('audio_apply_series_switch')),
              )
              .value,
          isFalse,
        );
        expect(
          (await persistence.loadSelectedAudioTrackId('ep2')).valueOrNull,
          'orig-2',
        );
        expect(
          (await persistence.loadSelectedAudioTrackId('ep1')).valueOrNull,
          '1',
        );

        // Confirm applies to matched ep2 (track 9) and skips unmatched ep3.
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_switch')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('audio_apply_series_confirm_btn')),
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Switch>(
                find.byKey(const ValueKey<String>('audio_apply_series_switch')),
              )
              .value,
          isFalse,
        );

        expect(
          (await persistence.loadSelectedAudioTrackId('ep2')).valueOrNull,
          '9',
        );
        expect(
          (await persistence.loadSelectedAudioTrackId('ep3')).valueOrNull,
          'orig-3',
        );
        final ep2Settings =
            (await persistence.loadAudioTrackSettings('ep2')).valueOrNull!;
        final ep2En = ep2Settings.firstWhere((s) => s.trackId == '9');
        expect(ep2En.delayMs, 300);
        expect(ep2En.gainDb, 2);
      },
    );

    testWidgets(
      'audio level 1 and level 2 render cleanly across all 3 skins and both brightnesses without overflow',
      (tester) async {
        for (final preset in EchoStyleRegistry.presets) {
          for (final brightness in Brightness.values) {
            final persistence = InMemoryTrackAndSkipPersistence();
            final controller = AudioTrackSessionController(
              mediaId: 'ep1',
              tracks: tracks,
              persistence: persistence,
              initialActiveTrackId: '1',
            );
            await controller.load();
            await tester.pumpWidget(
              _wrapWithStyle(
                SizedBox(
                  width: 390,
                  child: TrackManagerShell(
                    key: ValueKey<String>('${preset.id}_${brightness.name}'),
                    audioController: controller,
                    initialTab: TrackManagerTab.audio,
                    subtitleTabBuilder: (_) => const SizedBox.shrink(),
                  ),
                ),
                styleId: preset.id,
                brightness: brightness,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await tester.tap(
              find.byKey(const ValueKey<String>('audio_track_settings_1')),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            await controller.dispose();
          }
        }
      },
    );
  });

  group('PlayerMoreMenuButton & SkipIntroOutroDialog (D39–D43)', () {
    testWidgets(
      'more menu is icon-only and contains only Skip Intro/Outro item with compact summary',
      (tester) async {
        var opened = false;
        await tester.pumpWidget(
          _wrapWithStyle(
            PlayerMoreMenuButton(
              skipConfig: SkipIntroOutroConfig(
                introDurationMs: 90000,
                outroDurationMs: 120000,
              ),
              onOpenSkipIntroOutro: () => opened = true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('更多'), findsNothing);
        await tester.tap(
          find.byKey(const ValueKey<String>('player_more_menu_btn')),
        );
        await tester.pumpAndSettle();

        expect(find.text('跳过片头片尾'), findsOneWidget);
        expect(find.text('01:30 · 02:00'), findsOneWidget);
        expect(find.byType(PopupMenuItem<Object?>), findsNothing); // typed enum
        await tester.tap(
          find.byKey(const ValueKey<String>('player_more_skip_item')),
        );
        await tester.pumpAndSettle();
        expect(opened, isTrue);
      },
    );

    testWidgets(
      'centered dialog supports MM:SS edit, steppers, use current position, and explicit series batch confirm/cancel',
      (tester) async {
        var saved = SkipIntroOutroConfig.disabled;
        SkipIntroOutroConfig? batchApplied;

        await tester.pumpWidget(
          _wrapWithStyle(
            SkipIntroOutroDialog(
              initialConfig: SkipIntroOutroConfig.disabled,
              currentPositionMs: 43 * 60 * 1000,
              totalDurationMs: 45 * 60 * 1000,
              isSeriesEpisode: true,
              onSaveCurrentEpisode: (cfg) => saved = cfg,
              onApplyToSeries: (cfg) async {
                batchApplied = cfg;
                return const Ok<int, EchoError>(3);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Use current position for outro on 45-min episode at 43:00 -> 02:00.
        await tester.tap(
          find.byKey(const ValueKey<String>('skip_outro_use_current_btn')),
        );
        await tester.pumpAndSettle();
        expect(saved.outroDurationMs, 120000);
        expect(saved.outroStartMsFor(50 * 60 * 1000), 48 * 60 * 1000);

        // Edit intro directly as MM:SS.
        await tester.enterText(
          find.byKey(const ValueKey<String>('skip_intro_input')),
          '01:30',
        );
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(saved.introDurationMs, 90000);

        // Stepper +10s.
        await tester.tap(
          find.byKey(const ValueKey<String>('skip_intro_plus_btn')),
        );
        await tester.pumpAndSettle();
        expect(saved.introDurationMs, 100000);

        // Cancel series batch apply does not call onApplyToSeries; keeps current episode.
        await tester.tap(
          find.byKey(const ValueKey<String>('skip_apply_series_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('skip_apply_series_cancel_btn')),
        );
        await tester.pumpAndSettle();
        expect(batchApplied, isNull);
        expect(saved.introDurationMs, 100000);
        expect(saved.outroDurationMs, 120000);

        // Confirm series batch apply propagates both durations.
        await tester.tap(
          find.byKey(const ValueKey<String>('skip_apply_series_btn')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey<String>('skip_apply_series_confirm_btn')),
        );
        await tester.pumpAndSettle();
        expect(batchApplied?.introDurationMs, 100000);
        expect(batchApplied?.outroDurationMs, 120000);
      },
    );

    testWidgets(
      'showSkipIntroOutroDialog opens as centered Dialog even on phone form factor (Variant B)',
      (tester) async {
        var livePosMs = 60000;
        var saved = SkipIntroOutroConfig.disabled;
        await tester.pumpWidget(
          _wrapWithStyle(
            Builder(
              builder: (context) => ElevatedButton(
                key: const ValueKey<String>('open_skip_btn'),
                onPressed: () => showSkipIntroOutroDialog(
                  context: context,
                  initialConfig: SkipIntroOutroConfig.disabled,
                  currentPositionMs: 60000,
                  totalDurationMs: 300000,
                  readCurrentPositionMs: () => livePosMs,
                  onSaveCurrentEpisode: (cfg) => saved = cfg,
                ),
                child: const Text('open'),
              ),
            ),
            formFactor: DeviceFormFactor.phone,
          ),
        );
        await tester.tap(find.byKey(const ValueKey<String>('open_skip_btn')));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(
          find.byKey(const ValueKey<String>('skip_intro_outro_dialog')),
          findsOneWidget,
        );

        // Playback advances after dialog opened; button reads live position.
        livePosMs = 125000;
        await tester.tap(
          find.byKey(const ValueKey<String>('skip_intro_use_current_btn')),
        );
        await tester.pumpAndSettle();
        expect(saved.introDurationMs, 125000);
      },
    );
  });
}
