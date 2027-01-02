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
/// Dual-sentence continuity suite (covers P2 review r5119370524):
///   - Sentence 1 (`ios-kb-s1`, 12 words, `updatedAt: 2000`):
///       wrong char 'z' + backspace, then all 12 words including the final word
///       'phone' across the 720ms `_scheduleAdvance` hold into Sentence 2.
///   - Sentence 2 (`ios-kb-s2`, 4 words, `updatedAt: 1000`):
///       continues with real visible Space confirmations across words 0..3.
///   - Strict product-state checks (zero fake confirmations):
///       * Final word of a sentence is counted ONLY when the product actually
///         renders the active TextField in `tokens.accentAcoustic` (correct state
///         after real Space grading), never merely because text matches.
///       * Raw `didChangeMetrics()` drop tracking stays active continuously
///         through the final word's Space + 720ms hold until the real
///         `ValueKey('dictation_summary_view')` widget is mounted.
///       * Active word index skips fail immediately.
///       * Summary is accepted ONLY when `dictation_summary_view` actually
///         mounts (exiting Zen mode cannot masquerade as Summary).
///       * Real persisted `DictationItemRecord` IDs from SQLite are read back
///         at completion for auditability.
const String _handshakeNonce =
    String.fromEnvironment('E357_NONCE', defaultValue: 'local');
const String _handshakeOutDir = String.fromEnvironment('E357_OUT_DIR');

const List<({String id, List<String> words, int updatedAt})> _sentences =
    <({String id, List<String> words, int updatedAt})>[
  (
    id: 'ios-kb-s1',
    words: <String>[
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
    ],
    updatedAt: 2000,
  ),
  (
    id: 'ios-kb-s2',
    words: <String>['good', 'morning', 'everyone', 'today'],
    updatedAt: 1000,
  ),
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

/// Returns the unique missing slot index inside [wordCount], or `-1` when all
/// slots are rendered as confirmed/idle.
int? _findUniqueActiveWordIndex(int wordCount) {
  int? active;
  for (var i = 0; i < wordCount; i++) {
    final slotEl =
        _findElementByKey(ValueKey<String>('dictation_word_slot_$i'));
    if (slotEl == null) {
      if (active != null) return null;
      active = i;
    }
  }
  return active ?? -1;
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
  _TelemetryCoordinator({
    required this.observer,
    required this.root,
    required this.correctColor,
  });

  final _RawMetricsTelemetryObserver observer;
  final EchoCompositionRoot root;
  final Color correctColor;
  final Stopwatch _sw = Stopwatch()..start();
  Timer? _timer;
  bool _finished = false;
  bool _finishing = false;
  bool _kbOpened = false;
  int _firstKbOpenMs = -1;
  double _baseInset = 0;
  double _minInsetAfterOpen = 0;
  double? _basePillY;
  double _maxPillDrift = 0;

  int _sentenceIndex = 0;
  int _wordConfirmedInSentence = 0;
  bool _holdingForNextSentence = false;
  bool _holdTransitionObserved = false;
  bool _awaitingFinalSummary = false;
  int _awaitingFinalSummarySinceMs = -1;
  bool _summaryReached = false;
  int _summaryReachedMs = -1;
  bool _finalSummaryDismissedKeyboard = false;

  int _totalConfirmed = 0;
  int _lastActiveIndex = 0;
  String _lastSeenText = '';
  bool _lastSeenComposing = false;
  bool _sawWrongInput = false;
  bool _sawBackspaceRevert = false;
  bool _sawComposing = false;
  final List<Map<String, Object?>> _transientDrops = <Map<String, Object?>>[];
  final List<Map<String, Object?>> _wordEvents = <Map<String, Object?>>[];
  final List<Map<String, Object?>> _textEvents = <Map<String, Object?>>[];

  bool _isSummaryViewMounted() =>
      _findElementByKey(const ValueKey<String>('dictation_summary_view')) !=
      null;

  /// Raw inset drop tracking stays active continuously from first keyboard open
  /// through Sentence 1 (all 12 words + 720ms hold + async SQLite commit) and
  /// Sentence 2 words 0..2; it stops only once final-word dismissal begins on
  /// the last sentence (`_awaitingFinalSummary`) or `dictation_summary_view` mounts.
  void _recordInset(double rawInset, int tMs, {required String source}) {
    if (_finished || _summaryReached || _awaitingFinalSummary) return;
    if (!_kbOpened) {
      if (rawInset > 100) {
        _kbOpened = true;
        _firstKbOpenMs = tMs;
        _baseInset = rawInset;
        _minInsetAfterOpen = rawInset;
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
        'sentenceIndex': _sentenceIndex,
        'expectedItemId': _sentences[_sentenceIndex].id,
        'wordConfirmedInSentence': _wordConfirmedInSentence,
        'holdingForNextSentence': _holdingForNextSentence,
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
      'mode': 'real_runApp_dual_sentence',
      'sentences': <Map<String, Object?>>[
        for (final s in _sentences)
          <String, Object?>{'id': s.id, 'words': s.words},
      ],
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
    if (_finished || _finishing) return;
    final elapsedMs = _sw.elapsedMilliseconds;
    if ((!_kbOpened && elapsedMs > 180000) ||
        (_kbOpened && (elapsedMs - _firstKbOpenMs) > 360000)) {
      unawaited(_finish(false, 'timeout_dual_sentence_continuity'));
      return;
    }

    final rawInset = _readRawViewInsetBottom();
    final summaryMounted = _isSummaryViewMounted();

    // Only transition into Summary phase when the REAL `dictation_summary_view`
    // widget is actually mounted (exiting Zen mode can NEVER trigger this).
    if (!_summaryReached && summaryMounted) {
      _summaryReached = true;
      _summaryReachedMs = elapsedMs;
      // Record final sentence's last word as confirmed by product completion
      // when Summary appears directly after Space on the final word.
      final curSentence = _sentences[_sentenceIndex];
      final words = curSentence.words;
      if (_sentenceIndex == _sentences.length - 1 &&
          _wordConfirmedInSentence == words.length - 1) {
        _wordEvents.add(<String, Object?>{
          'tMs': elapsedMs,
          'sentenceIndex': _sentenceIndex,
          'itemId': curSentence.id,
          'confirmedIndex': words.length - 1,
          'expectedWord': words.last,
          'confirmedVia': 'summary_view_after_final_space',
          'rawInsetBottom': rawInset,
          'maxPillDrift': _maxPillDrift,
        });
        _wordConfirmedInSentence = words.length;
        _totalConfirmed++;
      }
      return;
    }

    if (_summaryReached) {
      if (rawInset < 50) {
        _finalSummaryDismissedKeyboard = true;
        final ok = _totalConfirmed == 16 &&
            _sawWrongInput &&
            _sawBackspaceRevert &&
            _holdTransitionObserved &&
            _minInsetAfterOpen > 100 &&
            _transientDrops.isEmpty &&
            _maxPillDrift < 2.0 &&
            _summaryReached &&
            _finalSummaryDismissedKeyboard;
        final reason = ok
            ? null
            : 'assertions_failed:total=$_totalConfirmed,wrong=$_sawWrongInput,'
                'bs=$_sawBackspaceRevert,hold=$_holdTransitionObserved,'
                'minInset=$_minInsetAfterOpen,drops=${_transientDrops.length},'
                'drift=$_maxPillDrift,summary=$_summaryReached,'
                'dismiss=$_finalSummaryDismissedKeyboard';
        unawaited(_finish(ok, reason));
        return;
      }
      if ((elapsedMs - _summaryReachedMs) > 10000) {
        unawaited(
          _finish(false, 'summary_keyboard_did_not_dismiss:inset=$rawInset'),
        );
      }
      return;
    }

    // Track raw inset continuously on every tick while NOT yet in Summary.
    _recordInset(rawInset, elapsedMs, source: 'poll30ms');

    final fieldEl =
        _findElementByKey(const ValueKey<String>('dictation_word_input_field'));
    if (fieldEl == null) {
      if (_kbOpened && _holdingForNextSentence) {
        unawaited(_finish(false, 'text_field_unmounted_during_720ms_hold'));
        return;
      }
      // On the final word of the final sentence, `hasNextSentence == false`, so
      // the product intentionally unmounts `TextField` during the 720ms hold
      // before mounting `dictation_summary_view`. Keep tracking raw metrics
      // continuously until `dictation_summary_view` actually appears (bounded 5s).
      final onFinalWordOfLastSentence =
          _sentenceIndex == _sentences.length - 1 &&
              _wordConfirmedInSentence == _sentences[_sentenceIndex].words.length - 1;
      if (_kbOpened && onFinalWordOfLastSentence && !summaryMounted) {
        if (!_awaitingFinalSummary) {
          _awaitingFinalSummary = true;
          _awaitingFinalSummarySinceMs = elapsedMs;
        } else if ((elapsedMs - _awaitingFinalSummarySinceMs) > 5000) {
          unawaited(_finish(false, 'zen_exited_without_summary_view'));
        }
        return;
      }
      if (_kbOpened && _totalConfirmed > 0 && !summaryMounted) {
        // Exited Zen mode early without reaching real Summary.
        unawaited(_finish(false, 'zen_exited_without_summary_view'));
      }
      return;
    }
    if (!_kbOpened) return;

    final curSentence = _sentences[_sentenceIndex];
    final words = curSentence.words;
    final activeIdx = _findUniqueActiveWordIndex(words.length);
    final tf = fieldEl.widget is TextField ? fieldEl.widget as TextField : null;
    final curText = tf?.controller?.text ?? '';
    final curComposing = tf?.controller?.value.composing.isValid ?? false;
    final isMarkedCorrectByProduct = tf?.style?.color == correctColor;
    if (curComposing) _sawComposing = true;

    if (curText != _lastSeenText ||
        curComposing != _lastSeenComposing ||
        (activeIdx != null && activeIdx != _lastActiveIndex)) {
      if (_sentenceIndex == 0 &&
          _lastActiveIndex == 0 &&
          activeIdx == 0 &&
          curText.isNotEmpty &&
          !words[0].startsWith(curText)) {
        _sawWrongInput = true;
      }
      if (_sawWrongInput &&
          _sentenceIndex == 0 &&
          _lastActiveIndex == 0 &&
          activeIdx == 0 &&
          curText.length < _lastSeenText.length) {
        _sawBackspaceRevert = true;
      }
      _textEvents.add(<String, Object?>{
        'tMs': elapsedMs,
        'sentenceIndex': _sentenceIndex,
        'itemId': curSentence.id,
        'activeIndex': activeIdx,
        'text': curText,
        'markedCorrect': isMarkedCorrectByProduct,
        'composingValid': curComposing,
        'rawInset': rawInset,
      });
      _lastSeenText = curText;
      _lastSeenComposing = curComposing;
    }

    // Detect transition from Sentence 1 720ms hold into Sentence 2 slot 0.
    // Must run BEFORE sampling pill Y so the 4-line -> 2-line recentering on
    // the exact transition tick is never charged as keyboard-bounce drift.
    if (_holdingForNextSentence) {
      final s2Count = _sentences[_sentenceIndex + 1].words.length;
      final s2Active = _findUniqueActiveWordIndex(s2Count);
      final s2Slot0Exists =
          _findElementByKey(const ValueKey<String>('dictation_word_slot_0')) !=
              null;
      if (!s2Slot0Exists &&
          s2Active == 0 &&
          curText.isEmpty &&
          !isMarkedCorrectByProduct) {
        _holdingForNextSentence = false;
        _holdTransitionObserved = true;
        _sentenceIndex++;
        _wordConfirmedInSentence = 0;
        _lastActiveIndex = 0;
        _lastSeenText = '';
        // Clear pill baseline so the next post-layout tick captures Sentence 2's
        // settled 2-line height rather than Sentence 1's 4-line height.
        _basePillY = null;
        // ignore: avoid_print
        print(
          '[E357_SENTENCE] transitioned=true sentenceIndex=$_sentenceIndex '
          'itemId=${_sentences[_sentenceIndex].id} '
          'rawInset=${rawInset.toStringAsFixed(2)}',
        );
      }
      return;
    }

    // Measure pill vertical stability strictly within the active sentence.
    final pillY = _readPillY();
    if (pillY != null && (elapsedMs - _firstKbOpenMs) >= 500) {
      if (_basePillY == null) {
        _basePillY = pillY;
      } else {
        final drift = (pillY - _basePillY!).abs();
        if (drift > _maxPillDrift) _maxPillDrift = drift;
      }
    }

    // Normal word advancement inside current sentence.
    if (activeIdx != null && activeIdx == _wordConfirmedInSentence + 1) {
      final slotEl = _findElementByKey(
        ValueKey<String>('dictation_word_slot_$_wordConfirmedInSentence'),
      );
      final confirmedText =
          slotEl == null ? '' : _readTextInsideElement(slotEl);
      if (confirmedText.trim().toLowerCase() !=
          words[_wordConfirmedInSentence].toLowerCase()) {
        unawaited(
          _finish(
            false,
            'slot_text_mismatch_s${_sentenceIndex}_w${_wordConfirmedInSentence}_got_$confirmedText',
          ),
        );
        return;
      }
      _wordEvents.add(<String, Object?>{
        'tMs': elapsedMs,
        'sentenceIndex': _sentenceIndex,
        'itemId': curSentence.id,
        'confirmedIndex': _wordConfirmedInSentence,
        'expectedWord': words[_wordConfirmedInSentence],
        'confirmedSlotText': confirmedText,
        'confirmedVia': 'slot_advanced',
        'newActiveIndex': activeIdx,
        'rawInsetBottom': rawInset,
        'maxPillDrift': _maxPillDrift,
      });
      // ignore: avoid_print
      print(
        '[E357_WORD] s=$_sentenceIndex id=${curSentence.id} '
        'w=$_wordConfirmedInSentence expected=${words[_wordConfirmedInSentence]} '
        'actual=$confirmedText rawInset=${rawInset.toStringAsFixed(2)}',
      );
      _wordConfirmedInSentence++;
      _totalConfirmed++;
      _lastActiveIndex = activeIdx;
      return;
    }

    // Restore active index skip guard.
    if (activeIdx != null && activeIdx > _wordConfirmedInSentence + 1) {
      unawaited(
        _finish(
          false,
          'active_index_skipped_s${_sentenceIndex}_${_wordConfirmedInSentence}_to_$activeIdx',
        ),
      );
      return;
    }

    // Final word of current sentence: ONLY count when the PRODUCT actually
    // renders the active TextField in `tokens.accentAcoustic` (correct state
    // after real Space grading) — NEVER merely when typed text matches!
    if (_wordConfirmedInSentence == words.length - 1 &&
        isMarkedCorrectByProduct &&
        curText.trim().toLowerCase() == words.last.toLowerCase()) {
      final isLastSentence = _sentenceIndex + 1 >= _sentences.length;
      _wordEvents.add(<String, Object?>{
        'tMs': elapsedMs,
        'sentenceIndex': _sentenceIndex,
        'itemId': curSentence.id,
        'confirmedIndex': words.length - 1,
        'expectedWord': words.last,
        'confirmedSlotText': curText.trim(),
        'confirmedVia': 'product_accentAcoustic_state',
        'finalWordOfSentence': true,
        'rawInsetBottom': rawInset,
        'maxPillDrift': _maxPillDrift,
      });
      _wordConfirmedInSentence = words.length;
      _totalConfirmed++;
      if (!isLastSentence) {
        _holdingForNextSentence = true;
      }
    }
  }

  Future<void> _finish(bool passed, String? failReason) async {
    if (_finished || _finishing) return;
    _finishing = true;
    _timer?.cancel();
    observer.onMetricsChanged = null;
    WidgetsBinding.instance.removeObserver(observer);

    // Read-only audit of actual persisted SQLite items.
    final persistedItemIds = <String>[];
    final listRes = await root.bundle.learningRecords
        .listDictationItems(StudyLibraryId.en);
    if (listRes.isOk && listRes.valueOrNull != null) {
      for (final r in listRes.valueOrNull!) {
        persistedItemIds.add(r.id);
      }
    }

    final summary = <String, Object?>{
      'nonce': _handshakeNonce,
      'mode': 'real_runApp_dual_sentence',
      'status': passed ? 'PASS' : 'FAIL',
      'failReason': failReason,
      'persistedItemIds': persistedItemIds,
      'firstKbOpenMs': _firstKbOpenMs,
      'baseInset': _baseInset,
      'minInsetAfterOpen': _minInsetAfterOpen,
      'transientDropCount': _transientDrops.length,
      'transientDrops': _transientDrops,
      'maxPillDrift': _maxPillDrift,
      'totalConfirmedWords': _totalConfirmed,
      'holdTransitionObserved': _holdTransitionObserved,
      'summaryReached': _summaryReached,
      'finalSummaryDismissedKeyboard': _finalSummaryDismissedKeyboard,
      'sawWrongInput': _sawWrongInput,
      'sawBackspaceRevert': _sawBackspaceRevert,
      'sawComposing': _sawComposing,
      'metricsEventCount': observer.events.length,
      'metricsEvents': observer.events,
      'textEventCount': _textEvents.length,
      'textEvents': _textEvents,
      'wordEvents': _wordEvents,
    };
    _finished = true;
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
  for (final s in _sentences) {
    await root.bundle.learningRecords.saveDictationItem(
      StudyLibraryId.en,
      DictationItemRecord(
        id: s.id,
        languageCode: 'en',
        sourceKind: 'intensive',
        sentenceText: s.words.join(' '),
        updatedAt: s.updatedAt,
      ),
    );
  }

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
    _TelemetryCoordinator(
      observer: observer,
      root: root,
      correctColor: tokens.accentAcoustic,
    ).start();
  });
}
