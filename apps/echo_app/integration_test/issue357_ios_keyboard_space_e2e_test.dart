import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_dictionary_port.dart';

/// Pure telemetry host for the real XCUITest software-keyboard driver (#357):
/// `tool/rehearsal/ios_uitest_issue357/Issue357KeyboardUITests.swift`.
///
/// NO `tester.enterText(...)` and NO `testTextInput` mocks!
/// Driven strictly by real iOS visible software-keyboard key taps from XCUITest
/// attached via `app.activate()` (never `app.launch()`).
///
/// Reads raw `PlatformDispatcher.views.first.viewInsets.bottom` (never stale
/// `MediaQuery`) inside `didChangeMetrics()` and on every frame poll, tracks
/// the true active word index (the unique slot replaced by
/// `dictation_word_input_field`), asserts each confirmed slot's exact text,
/// and logs wrong-char, backspace-revert, and composing events.
const String _handshakeNonce =
    String.fromEnvironment('E357_NONCE', defaultValue: 'local');
const String _handshakeOutDir = String.fromEnvironment('E357_OUT_DIR');

double _readRawViewInsetBottom() {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  return view.viewInsets.bottom / view.devicePixelRatio;
}

double _readPhysicalViewInsetBottom() {
  return WidgetsBinding.instance.platformDispatcher.views.first.viewInsets.bottom;
}

double _readDevicePixelRatio() {
  return WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
}

void _writeJsonAtomically(String path, Map<String, Object?> payload) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  final tmp = File('$path.tmp');
  tmp.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(payload),
      flush: true);
  tmp.renameSync(path);
}

final class _RawMetricsTelemetryObserver with WidgetsBindingObserver {
  final List<Map<String, Object?>> events = <Map<String, Object?>>[];
  final Stopwatch _sw = Stopwatch()..start();

  @override
  void didChangeMetrics() {
    final rawInset = _readRawViewInsetBottom();
    final physInset = _readPhysicalViewInsetBottom();
    final dpr = _readDevicePixelRatio();
    final tMs = _sw.elapsedMilliseconds;
    events.add(<String, Object?>{
      'tMs': tMs,
      'rawInsetBottom': rawInset,
      'physicalInsetBottom': physInset,
      'devicePixelRatio': dpr,
    });
    // ignore: avoid_print
    print(
      '[E357_METRICS] nonce=$_handshakeNonce tMs=$tMs '
      'rawInset=${rawInset.toStringAsFixed(2)} '
      'physInset=${physInset.toStringAsFixed(1)} dpr=$dpr',
    );
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    '#357 real iOS XCUITest software keyboard host tracks true active index, confirmed text, raw PlatformDispatcher viewInsets, backspace, and composing',
    timeout: const Timeout(Duration(minutes: 4)),
    (tester) async {
      // IntegrationTestWidgetsFlutterBinding does not auto-enable platform
      // semantics; XCUITest requires ensureSemantics() to see Flutter controls
      // ('开始', TextField, etc.).
      final semanticsHandle = tester.ensureSemantics();
      addTearDown(semanticsHandle.dispose);

      const words = <String>[
        'welcome',
        'everyone',
        'to',
        'the',
        'daily',
        'english',
        'listening',
        'practice',
        'session',
        'on',
        'mobile',
        'phone',
      ];
      final tempDir = await Directory.systemTemp.createTemp('echo_357_ios_kb_');
      final root = await bootstrapEchoCompositionRoot(
        dictionaryAdaptersByLanguage: testEnDictionaryAdapters(),
        storageRoot: tempDir,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.ios,
        hostFormFactor: DeviceFormFactor.phone,
        animateDictationBreathing: false,
      );

      final observer = _RawMetricsTelemetryObserver();
      WidgetsBinding.instance.addObserver(observer);

      bool allPassed = false;
      String? failReason;
      double baseInset = 0;
      double minInsetAfterOpen = 0;
      double maxPillDrift = 0;
      int confirmedCount = 0;
      bool sawWrongInput = false;
      bool sawBackspaceRevert = false;
      bool sawComposing = false;
      final wordEvents = <Map<String, Object?>>[];
      final textEvents = <Map<String, Object?>>[];

      addTearDown(() async {
        WidgetsBinding.instance.removeObserver(observer);
        await root.dispose();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      int? findUniqueActiveWordIndex() {
        int? active;
        for (var i = 0; i < words.length; i++) {
          final slotExists = find
              .byKey(ValueKey<String>('dictation_word_slot_$i'))
              .evaluate()
              .isNotEmpty;
          if (!slotExists) {
            if (active != null) return null; // ambiguous
            active = i;
          }
        }
        return active;
      }

      String readSlotText(int index) {
        final slotFinder =
            find.byKey(ValueKey<String>('dictation_word_slot_$index'));
        final textFinder = find.descendant(
          of: slotFinder,
          matching: find.byType(Text),
        );
        if (textFinder.evaluate().isEmpty) return '';
        final widget = tester.widget<Text>(textFinder.first);
        return widget.data ?? '';
      }

      try {
        final saveRes = await root.bundle.learningRecords.saveDictationItem(
          StudyLibraryId.en,
          DictationItemRecord(
            id: 'ios-kb-12-words',
            languageCode: 'en',
            sourceKind: 'intensive',
            sentenceText: words.join(' '),
            updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
          ),
        );
        expect(saveRes.isOk, isTrue);

        final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: root.container,
            child: EchoDeviceClassScope(
              deviceClass: const DeviceClass(
                os: HostOperatingSystem.ios,
                formFactor: DeviceFormFactor.phone,
                orientation: ScreenOrientation.portrait,
              ),
              child: MaterialApp(
                theme: buildEchoTheme(tokens, Brightness.light),
                home: const Scaffold(
                  body: DictationTabView(animateBreathing: false),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Atomic ready handshake for XCUITest sidecar (uses app.activate()).
        final readyPayload = <String, Object?>{
          'nonce': _handshakeNonce,
          'status': 'READY',
          'wordCount': words.length,
          'words': words,
          'tMs': DateTime.now().toUtc().millisecondsSinceEpoch,
        };
        if (_handshakeOutDir.isNotEmpty) {
          _writeJsonAtomically(
            '$_handshakeOutDir/issue357_ready.json',
            readyPayload,
          );
        }
        // ignore: avoid_print
        print('[E357_READY] ${jsonEncode(readyPayload)}');

        final fieldFinder =
            find.byKey(const ValueKey<String>('dictation_word_input_field'));
        final pillFinder =
            find.byKey(const ValueKey<String>('dictation_replay_pill'));

        // Wait for XCUITest to tap Start and focus the TextField via real taps.
        final startDeadline = DateTime.now().add(const Duration(seconds: 90));
        while (DateTime.now().isBefore(startDeadline) &&
            fieldFinder.evaluate().isEmpty) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(fieldFinder, findsOneWidget,
            reason: 'XCUITest did not start dictation session within 90s');

        final kbDeadline = DateTime.now().add(const Duration(seconds: 30));
        while (DateTime.now().isBefore(kbDeadline) &&
            _readRawViewInsetBottom() < 100) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        baseInset = _readRawViewInsetBottom();
        minInsetAfterOpen = baseInset;
        final basePillY = tester.getTopLeft(pillFinder).dy;
        expect(baseInset, greaterThan(100),
            reason:
                'Real iOS software keyboard did not open (rawInset=$baseInset)');

        final initialActive = findUniqueActiveWordIndex();
        expect(initialActive, 0,
            reason: 'Initial active word index must be 0, got $initialActive');

        // Continuously observe real XCUITest input until active index reaches 11.
        String lastSeenText = '';
        bool lastSeenComposing = false;
        int lastActiveIndex = 0;
        final loopSw = Stopwatch()..start();
        final loopDeadline = DateTime.now().add(const Duration(seconds: 150));

        while (DateTime.now().isBefore(loopDeadline) && confirmedCount < 11) {
          await tester.pump(const Duration(milliseconds: 25));
          final curInset = _readRawViewInsetBottom();
          if (curInset < minInsetAfterOpen) {
            minInsetAfterOpen = curInset;
          }
          if (pillFinder.evaluate().isNotEmpty) {
            final drift = (tester.getTopLeft(pillFinder).dy - basePillY).abs();
            if (drift > maxPillDrift) maxPillDrift = drift;
          }

          final activeIdx = findUniqueActiveWordIndex();
          final tf = fieldFinder.evaluate().isNotEmpty
              ? tester.widget<TextField>(fieldFinder)
              : null;
          final curText = tf?.controller?.text ?? '';
          final curComposing = tf?.controller?.value.composing.isValid ?? false;

          if (curComposing) sawComposing = true;

          if (curText != lastSeenText ||
              curComposing != lastSeenComposing ||
              (activeIdx != null && activeIdx != lastActiveIndex)) {
            if (lastActiveIndex == 0 &&
                activeIdx == 0 &&
                curText.isNotEmpty &&
                !words[0].startsWith(curText)) {
              sawWrongInput = true;
            }
            if (sawWrongInput &&
                lastActiveIndex == 0 &&
                activeIdx == 0 &&
                curText.length < lastSeenText.length) {
              sawBackspaceRevert = true;
            }
            textEvents.add(<String, Object?>{
              'tMs': loopSw.elapsedMilliseconds,
              'activeIndex': activeIdx,
              'text': curText,
              'composingValid': curComposing,
              'rawInset': curInset,
            });
            lastSeenText = curText;
            lastSeenComposing = curComposing;
          }

          if (activeIdx != null && activeIdx == confirmedCount + 1) {
            final confirmedText = readSlotText(confirmedCount);
            wordEvents.add(<String, Object?>{
              'tMs': loopSw.elapsedMilliseconds,
              'confirmedIndex': confirmedCount,
              'expectedWord': words[confirmedCount],
              'confirmedSlotText': confirmedText,
              'newActiveIndex': activeIdx,
              'newFieldText': curText,
              'composingValid': curComposing,
              'rawInsetBottom': curInset,
              'maxPillDrift': maxPillDrift,
            });
            // ignore: avoid_print
            print(
              '[E357_WORD] confirmedIndex=$confirmedCount '
              'expected=${words[confirmedCount]} actual=$confirmedText '
              'newActive=$activeIdx rawInset=${curInset.toStringAsFixed(2)}',
            );
            expect(
              confirmedText.trim(),
              words[confirmedCount],
              reason:
                  'Confirmed slot $confirmedCount text mismatch: got "$confirmedText"',
            );
            confirmedCount++;
            lastActiveIndex = activeIdx;
          } else if (activeIdx != null && activeIdx > confirmedCount + 1) {
            throw StateError(
              'Active word index skipped from $confirmedCount to $activeIdx',
            );
          }
        }

        expect(confirmedCount, 11,
            reason:
                'Expected monotonic progression 0->11 from XCUITest, got $confirmedCount');
        expect(sawWrongInput, isTrue,
            reason: 'Expected wrong-char input evidence on word 0');
        expect(sawBackspaceRevert, isTrue,
            reason: 'Expected backspace revert evidence on word 0');
        expect(minInsetAfterOpen, greaterThan(100),
            reason:
                'Real keyboard dropped (raw PlatformDispatcher): minInset=$minInsetAfterOpen');
        expect(maxPillDrift, lessThan(2.0),
            reason: 'Audio pill jumped: maxPillDrift=$maxPillDrift');
        allPassed = true;
      } catch (e) {
        failReason = e.toString();
        rethrow;
      } finally {
        final summary = <String, Object?>{
          'nonce': _handshakeNonce,
          'status': allPassed ? 'PASS' : 'FAIL',
          'failReason': failReason,
          'baseInset': baseInset,
          'minInsetAfterOpen': minInsetAfterOpen,
          'maxPillDrift': maxPillDrift,
          'confirmedCount': confirmedCount,
          'sawWrongInput': sawWrongInput,
          'sawBackspaceRevert': sawBackspaceRevert,
          'sawComposing': sawComposing,
          'metricsEventCount': observer.events.length,
          'metricsEvents': observer.events,
          'textEventCount': textEvents.length,
          'textEvents': textEvents,
          'wordEvents': wordEvents,
        };
        if (_handshakeOutDir.isNotEmpty) {
          _writeJsonAtomically(
            '$_handshakeOutDir/issue357_dart_result.json',
            summary,
          );
        }
        // ignore: avoid_print
        print('[E357_SUMMARY] ${jsonEncode(summary)}');
      }
    },
  );
}
