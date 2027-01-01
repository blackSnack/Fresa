import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:echo_app/src/composition_root.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:feature_dictation/feature_dictation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/test_dictionary_port.dart';

/// Real Flutter runtime telemetry host for #357 XCUITest software-keyboard E2E:
/// `tool/rehearsal/ios_uitest_issue357/Issue357KeyboardUITests.swift`.
///
/// Intentionally uses REAL `WidgetsFlutterBinding` + `runApp(...)` instead of
/// `IntegrationTestWidgetsFlutterBinding` / `testWidgets` because real runs
/// 53182821183 / 53185975131 / 53190789429 proved `IntegrationTestWidgetsFlutterBinding`
/// omits Flutter semantics in XCUITest (empty `Other` subtree even after
/// `ensureSemantics()`) and drops real OS touches inside the `tester.pump` loop.
///
/// Reads raw `PlatformDispatcher.views.first.viewInsets.bottom` inside
/// `didChangeMetrics()` and on every 30ms tick, inspects the live element tree
/// for the unique missing `dictation_word_slot_$i` active index, verifies each
/// confirmed slot's exact text, and logs wrong-char, backspace-revert, and
/// composing events.
const String _handshakeNonce =
    String.fromEnvironment('E357_NONCE', defaultValue: 'local');
const String _handshakeOutDir = String.fromEnvironment('E357_OUT_DIR');

const List<String> _words = <String>[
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
  tmp.writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert(payload),
    flush: true,
  );
  tmp.renameSync(path);
}

Element? _findElementByKey(Key key) {
  final root = WidgetsBinding.instance.rootElement;
  if (root == null) return null;
  Element? match;
  void visit(Element el) {
    if (match != null) return;
    if (el.widget.key == key) {
      match = el;
      return;
    }
    el.visitChildElements(visit);
  }

  visit(root);
  return match;
}

String _readTextInsideElement(Element container) {
  String? found;
  void visit(Element el) {
    if (found != null) return;
    final w = el.widget;
    if (w is Text) {
      found = w.data ?? w.textSpan?.toPlainText() ?? '';
      return;
    }
    el.visitChildElements(visit);
  }

  visit(container);
  return found ?? '';
}

double? _readPillY() {
  final el = _findElementByKey(const ValueKey<String>('dictation_replay_pill'));
  final ro = el?.renderObject;
  if (ro is RenderBox && ro.hasSize && ro.attached) {
    return ro.localToGlobal(Offset.zero).dy;
  }
  return null;
}

int? _findUniqueActiveWordIndex() {
  int? active;
  for (var i = 0; i < _words.length; i++) {
    final slotEl =
        _findElementByKey(ValueKey<String>('dictation_word_slot_$i'));
    if (slotEl == null) {
      if (active != null) return null;
      active = i;
    }
  }
  return active;
}

final class _RawMetricsTelemetryObserver with WidgetsBindingObserver {
  final List<Map<String, Object?>> events = <Map<String, Object?>>[];
  final Stopwatch _sw = Stopwatch()..start();
  void Function(double rawInset, int tMs)? onMetricsChanged;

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
    onMetricsChanged?.call(rawInset, tMs);
    // ignore: avoid_print
    print(
      '[E357_METRICS] nonce=$_handshakeNonce tMs=$tMs '
      'rawInset=${rawInset.toStringAsFixed(2)} '
      'physInset=${physInset.toStringAsFixed(1)} dpr=$dpr',
    );
  }
}

final class _TelemetryCoordinator {
  _TelemetryCoordinator({required this.observer});

  final _RawMetricsTelemetryObserver observer;
  final Stopwatch _sw = Stopwatch()..start();
  Timer? _timer;
  bool _finished = false;
  bool _kbOpened = false;
  int _firstKbOpenMs = -1;
  double _baseInset = 0;
  double _minInsetAfterOpen = 0;
  double? _basePillY;
  double _maxPillDrift = 0;
  int _confirmedCount = 0;
  int _lastActiveIndex = 0;
  String _lastSeenText = '';
  bool _lastSeenComposing = false;
  bool _sawWrongInput = false;
  bool _sawBackspaceRevert = false;
  bool _sawComposing = false;
  final List<Map<String, Object?>> _transientDrops = <Map<String, Object?>>[];
  final List<Map<String, Object?>> _wordEvents = <Map<String, Object?>>[];
  final List<Map<String, Object?>> _textEvents = <Map<String, Object?>>[];

  void _recordInset(double rawInset, int tMs, {required String source}) {
    if (_finished) return;
    if (!_kbOpened) {
      if (rawInset > 100) {
        _kbOpened = true;
        _firstKbOpenMs = tMs;
        _baseInset = rawInset;
        _minInsetAfterOpen = rawInset;
        // Do NOT sample _basePillY on the first inset frame: Scaffold has not
        // yet shifted the centered body up by 336/2 = 168px. We capture
        // _basePillY once the keyboard layout has settled (first tick >= 500ms).
      }
      return;
    }
    if (rawInset < _minInsetAfterOpen) {
      _minInsetAfterOpen = rawInset;
    }
    if (rawInset <= 100) {
      _transientDrops.add(<String, Object?>{
        'tMs': tMs,
        'source': source,
        'rawInsetBottom': rawInset,
        'confirmedCount': _confirmedCount,
      });
    }
  }

  void start() {
    observer.onMetricsChanged = (rawInset, tMs) {
      _recordInset(rawInset, tMs, source: 'didChangeMetrics');
    };
    final readyPayload = <String, Object?>{
      'nonce': _handshakeNonce,
      'status': 'READY',
      'mode': 'real_runApp',
      'wordCount': _words.length,
      'words': _words,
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
    _timer = Timer.periodic(const Duration(milliseconds: 30), (_) => _tick());
  }

  void _tick() {
    if (_finished) return;
    final elapsedMs = _sw.elapsedMilliseconds;
    // Allow up to 180s for XCUITest runner startup before first keyboard open,
    // and 240s after keyboard open to complete all 11 real key-tap words.
    if ((!_kbOpened && elapsedMs > 180000) ||
        (_kbOpened && (elapsedMs - _firstKbOpenMs) > 240000)) {
      _finish(false, 'timeout_waiting_for_11_confirmations');
      return;
    }

    final fieldEl =
        _findElementByKey(const ValueKey<String>('dictation_word_input_field'));
    if (fieldEl == null) return;

    final rawInset = _readRawViewInsetBottom();
    _recordInset(rawInset, _sw.elapsedMilliseconds, source: 'poll30ms');
    if (!_kbOpened) return;
    final pillY = _readPillY();
    if (pillY != null && (_sw.elapsedMilliseconds - _firstKbOpenMs) >= 500) {
      if (_basePillY == null) {
        _basePillY = pillY;
      } else {
        final drift = (pillY - _basePillY!).abs();
        if (drift > _maxPillDrift) _maxPillDrift = drift;
      }
    }

    final activeIdx = _findUniqueActiveWordIndex();
    final tf = fieldEl.widget is TextField ? fieldEl.widget as TextField : null;
    final curText = tf?.controller?.text ?? '';
    final curComposing = tf?.controller?.value.composing.isValid ?? false;
    if (curComposing) _sawComposing = true;

    if (curText != _lastSeenText ||
        curComposing != _lastSeenComposing ||
        (activeIdx != null && activeIdx != _lastActiveIndex)) {
      if (_lastActiveIndex == 0 &&
          activeIdx == 0 &&
          curText.isNotEmpty &&
          !_words[0].startsWith(curText)) {
        _sawWrongInput = true;
      }
      if (_sawWrongInput &&
          _lastActiveIndex == 0 &&
          activeIdx == 0 &&
          curText.length < _lastSeenText.length) {
        _sawBackspaceRevert = true;
      }
      _textEvents.add(<String, Object?>{
        'tMs': _sw.elapsedMilliseconds,
        'activeIndex': activeIdx,
        'text': curText,
        'composingValid': curComposing,
        'rawInset': rawInset,
      });
      _lastSeenText = curText;
      _lastSeenComposing = curComposing;
    }

    if (activeIdx != null && activeIdx == _confirmedCount + 1) {
      final slotEl = _findElementByKey(
        ValueKey<String>('dictation_word_slot_$_confirmedCount'),
      );
      final confirmedText =
          slotEl == null ? '' : _readTextInsideElement(slotEl);
      _wordEvents.add(<String, Object?>{
        'tMs': _sw.elapsedMilliseconds,
        'confirmedIndex': _confirmedCount,
        'expectedWord': _words[_confirmedCount],
        'confirmedSlotText': confirmedText,
        'newActiveIndex': activeIdx,
        'newFieldText': curText,
        'composingValid': curComposing,
        'rawInsetBottom': rawInset,
        'maxPillDrift': _maxPillDrift,
      });
      // ignore: avoid_print
      print(
        '[E357_WORD] confirmedIndex=$_confirmedCount '
        'expected=${_words[_confirmedCount]} actual=$confirmedText '
        'newActive=$activeIdx rawInset=${rawInset.toStringAsFixed(2)}',
      );
      // Match Echo Speak's loose dictation grading invariant: iOS autocorrect
      // capitalizes 'english' -> 'English' on Space confirmation.
      if (confirmedText.trim().toLowerCase() !=
          _words[_confirmedCount].toLowerCase()) {
        _finish(
          false,
          'slot_text_mismatch_idx_${_confirmedCount}_got_$confirmedText',
        );
        return;
      }
      _confirmedCount++;
      _lastActiveIndex = activeIdx;
      if (_confirmedCount >= 11) {
        final ok = _sawWrongInput &&
            _sawBackspaceRevert &&
            _minInsetAfterOpen > 100 &&
            _transientDrops.isEmpty &&
            _maxPillDrift < 2.0;
        final reason = ok
            ? null
            : 'assertions_failed:wrong=$_sawWrongInput,bs=$_sawBackspaceRevert,'
                'minInset=$_minInsetAfterOpen,transientDrops=${_transientDrops.length},'
                'maxDrift=$_maxPillDrift';
        _finish(ok, reason);
      }
    } else if (activeIdx != null && activeIdx > _confirmedCount + 1) {
      _finish(false, 'active_index_skipped_${_confirmedCount}_to_$activeIdx');
    }
  }

  void _finish(bool passed, String? failReason) {
    if (_finished) return;
    _finished = true;
    _timer?.cancel();
    observer.onMetricsChanged = null;
    WidgetsBinding.instance.removeObserver(observer);
    final summary = <String, Object?>{
      'nonce': _handshakeNonce,
      'mode': 'real_runApp',
      'status': passed ? 'PASS' : 'FAIL',
      'failReason': failReason,
      'firstKbOpenMs': _firstKbOpenMs,
      'baseInset': _baseInset,
      'minInsetAfterOpen': _minInsetAfterOpen,
      'transientDropCount': _transientDrops.length,
      'transientDrops': _transientDrops,
      'maxPillDrift': _maxPillDrift,
      'confirmedCount': _confirmedCount,
      'sawWrongInput': _sawWrongInput,
      'sawBackspaceRevert': _sawBackspaceRevert,
      'sawComposing': _sawComposing,
      'metricsEventCount': observer.events.length,
      'metricsEvents': observer.events,
      'textEventCount': _textEvents.length,
      'textEvents': _textEvents,
      'wordEvents': _wordEvents,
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
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  await root.bundle.learningRecords.saveDictationItem(
    StudyLibraryId.en,
    DictationItemRecord(
      id: 'ios-kb-12-words',
      languageCode: 'en',
      sourceKind: 'intensive',
      sentenceText: _words.join(' '),
      updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
    ),
  );

  final observer = _RawMetricsTelemetryObserver();
  WidgetsBinding.instance.addObserver(observer);
  final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
  runApp(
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

  WidgetsBinding.instance.addPostFrameCallback((_) {
    _TelemetryCoordinator(observer: observer).start();
  });
}
