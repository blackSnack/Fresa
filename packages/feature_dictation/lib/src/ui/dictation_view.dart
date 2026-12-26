import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter/services.dart'
    show KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/dictation_grader.dart';
import '../application/dictation_models.dart';
import '../application/dictation_providers.dart';
import '../application/dictation_scheduler.dart';

/// Optional audio playback hook invoked for stripped M4A clips during dictation.
typedef DictationAudioPlayerCallback = Future<void> Function(
  Uint8List m4aBytes,
  double speed,
);

/// Tab 2 Dictation entry + Zen Mode typewriter workspace + Completion Summary.
class DictationTabView extends ConsumerStatefulWidget {
  const DictationTabView({
    super.key,
    this.animateBreathing = true,
    this.onOpenLibrary,
    this.onOpenSettings,
    this.onPlayAudioBytes,
    this.onStopAudio,
  });

  /// Gates the ambient breathing animation so off-screen tabs inside an
  /// [IndexedStack] do not block `tester.pumpAndSettle`.
  final bool animateBreathing;

  /// Kept as compatibility seams for callers that previously supplied these
  /// callbacks. The V6 entry surface intentionally never renders them.
  final VoidCallback? onOpenLibrary;
  final VoidCallback? onOpenSettings;
  final DictationAudioPlayerCallback? onPlayAudioBytes;
  final Future<void> Function()? onStopAudio;

  @override
  ConsumerState<DictationTabView> createState() => _DictationTabViewState();
}

enum _DictationStage {
  entry,
  zen,
  summary,
}

enum _WordSlotStatus {
  idle,
  correct,
  error,
}

class _DictationTabViewState extends ConsumerState<DictationTabView>
    with TickerProviderStateMixin {
  /// Height of the waveform's tap target / audio block. The word-slot input
  /// area is tucked against this block's lower edge (see [_kWaveToStageGap]).
  static const double _kWaveHitHeight = 56;

  /// Small gap between the waveform's lower edge and the word-slot inputs so
  /// the typing area reads as sitting directly beneath the audio block.
  static const double _kWaveToStageGap = 24;

  late final AnimationController _breathController;
  late final AnimationController _shakeController;
  late final AnimationController _waveController;

  final TextEditingController _sentenceController = TextEditingController();

  _DictationStage _stage = _DictationStage.entry;
  DictationInputMode _inputMode = DictationInputMode.wordByWord;
  List<DictationQueueItem> _batch = const <DictationQueueItem>[];
  int _itemIndex = 0;
  List<SentenceSlot> _slots = const <SentenceSlot>[];
  int _slotIndex = 0;
  int _hintLevel = 0;
  bool _isSlowRate = false;
  bool _prefsOpen = false;
  bool _audioPlaying = false;
  int _audioGeneration = 0;
  bool _isCompleting = false;
  bool? _poolEmpty;
  int _poolRefreshGeneration = 0;
  int _sessionStartGeneration = 0;
  int _sessionGeneration = 0;
  int _saveMissedGeneration = 0;
  String? _sessionLanguage;
  StudyLibraryId? _sessionLibraryId;
  int? _errorSlotIndex;
  DateTime _sentenceStart = DateTime.now();

  List<TextEditingController> _wordControllers = <TextEditingController>[];
  List<FocusNode> _wordFocusNodes = <FocusNode>[];
  List<_WordSlotStatus> _wordStatuses = <_WordSlotStatus>[];

  bool _currentSentenceHadError = false;
  int _cleanFirstTryCount = 0;
  int _completedCount = 0;
  bool _exitedEarly = false;
  final List<String> _lastSlotTexts = <String>[];
  String _lastSentenceText = '';
  final Set<String> _missedWords = <String>{};
  List<WordDiffSegment>? _fullDiffSegments;
  String? _hintTemplate;
  int? _hintSlotIndex;
  bool _normalizingWordInput = false;

  /// Enter key stage on a wrong word: 0 = none, 1 = error shown, 2 = selected.
  int _errorEnterStage = 0;

  /// Short "correct" pause before auto-advancing to the next sentence.
  Timer? _pendingAdvanceTimer;
  bool _advancePending = false;

  StreamSubscription<ClipCreatedEvent>? _clipCreatedSub;
  StreamSubscription<FlashcardReviewedEvent>? _flashcardReviewedSub;
  StreamSubscription<MediaDetachedEvent>? _mediaDetachedSub;
  StreamSubscription<LanguageChangedEvent>? _languageChangedSub;
  ProviderSubscription<DomainEventBus>? _eventBusProviderSub;
  ProviderSubscription<String>? _activeLanguageSub;
  ProviderSubscription<DictationScheduler>? _schedulerSub;

  void _invalidateSessionGuards({
    bool clearSession = false,
    bool bumpSession = true,
    bool bumpPool = false,
  }) {
    _sessionStartGeneration++;
    _saveMissedGeneration++;
    if (bumpSession) {
      _sessionGeneration++;
      _isCompleting = false;
    }
    if (bumpPool) {
      _poolRefreshGeneration++;
    }
    if (clearSession) {
      _sessionLanguage = null;
      _sessionLibraryId = null;
    }
  }

  bool _matchesSessionContext(
    String? sessionLanguage,
    StudyLibraryId? sessionLibraryId,
  ) {
    if (sessionLanguage == null ||
        sessionLibraryId == null ||
        sessionLibraryId.value != sessionLanguage) {
      return false;
    }
    return ref.read(dictationActiveLanguageProvider) == sessionLanguage &&
        ref.read(dictationSchedulerProvider).libraryId == sessionLibraryId;
  }

  bool _batchMatchesSession(String sessionLanguage) =>
      _batch.isNotEmpty &&
      _batch.every((item) => item.languageCode == sessionLanguage);

  @override
  void initState() {
    super.initState();
    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );
    _shakeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 550),
    );
    _syncBreathing();
    _eventBusProviderSub = ref.listenManual<DomainEventBus>(
      dictationEventBusProvider,
      (_, next) => _bindEventBus(next),
      fireImmediately: true,
    );
    _activeLanguageSub = ref.listenManual<String>(
      dictationActiveLanguageProvider,
      (prev, next) {
        if (prev == next) return;
        _invalidateSessionGuards(bumpSession: false);
        _clearPoolEmptyIfEntry();
        if (!mounted || _stage != _DictationStage.entry) return;
        if (ref.read(dictationSchedulerProvider).libraryId.value != next) {
          return;
        }
        unawaited(_refreshPoolAvailability());
      },
    );
    _schedulerSub = ref.listenManual<DictationScheduler>(
      dictationSchedulerProvider,
      (prev, next) {
        if (identical(prev, next)) return;
        if (prev?.libraryId != next.libraryId) {
          _invalidateSessionGuards(bumpSession: false);
          _clearPoolEmptyIfEntry();
        }
        if (!mounted || _stage != _DictationStage.entry) return;
        if (next.libraryId.value != ref.read(dictationActiveLanguageProvider)) {
          return;
        }
        unawaited(_refreshPoolAvailability());
      },
    );
    unawaited(_refreshPoolAvailability());
  }

  void _clearPoolEmptyIfEntry() {
    _poolRefreshGeneration++;
    if (!mounted || _stage != _DictationStage.entry) return;
    if (_poolEmpty != null) {
      setState(() => _poolEmpty = null);
    }
  }

  void _refreshIfEntryForLanguage(String languageCode) {
    if (!mounted || _stage != _DictationStage.entry) return;
    if (languageCode != ref.read(dictationActiveLanguageProvider)) return;
    unawaited(_refreshPoolAvailability());
  }

  void _bindEventBus(DomainEventBus bus) {
    _cancelEventSubscriptions();
    _clipCreatedSub = bus.on<ClipCreatedEvent>().listen(
      (event) => _refreshIfEntryForLanguage(event.languageCode),
    );
    _flashcardReviewedSub = bus.on<FlashcardReviewedEvent>().listen(
      (event) => _refreshIfEntryForLanguage(event.languageCode),
    );
    _mediaDetachedSub = bus.on<MediaDetachedEvent>().listen((_) {
      if (!mounted || _stage != _DictationStage.entry) return;
      unawaited(_refreshPoolAvailability());
    });
    _languageChangedSub = bus.on<LanguageChangedEvent>().listen(
      (event) => _refreshIfEntryForLanguage(event.languageCode),
    );
  }

  void _cancelEventSubscriptions() {
    unawaited(_clipCreatedSub?.cancel());
    _clipCreatedSub = null;
    unawaited(_flashcardReviewedSub?.cancel());
    _flashcardReviewedSub = null;
    unawaited(_mediaDetachedSub?.cancel());
    _mediaDetachedSub = null;
    unawaited(_languageChangedSub?.cancel());
    _languageChangedSub = null;
  }

  @override
  void didUpdateWidget(covariant DictationTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animateBreathing != widget.animateBreathing) {
      _syncBreathing();
    }
  }

  void _syncBreathing() {
    if (widget.animateBreathing && _stage == _DictationStage.entry) {
      if (!_breathController.isAnimating) {
        unawaited(_breathController.repeat());
      }
    } else {
      _breathController.stop();
    }
  }

  Future<void> _refreshPoolAvailability() async {
    if (!mounted || _stage != _DictationStage.entry) return;
    final generation = ++_poolRefreshGeneration;
    final language = ref.read(dictationActiveLanguageProvider);
    final scheduler = ref.read(dictationSchedulerProvider);
    final libraryId = scheduler.libraryId;
    final result = await scheduler.scheduleBatch(language);
    if (!mounted ||
        generation != _poolRefreshGeneration ||
        _stage != _DictationStage.entry ||
        ref.read(dictationActiveLanguageProvider) != language ||
        ref.read(dictationSchedulerProvider).libraryId != libraryId) {
      return;
    }
    result.fold(
      onOk: (items) {
        if (_poolEmpty != items.isEmpty) {
          setState(() => _poolEmpty = items.isEmpty);
        }
      },
      onErr: (_) {},
    );
  }

  @override
  void dispose() {
    _invalidateSessionGuards(bumpPool: true);
    _eventBusProviderSub?.close();
    _eventBusProviderSub = null;
    _activeLanguageSub?.close();
    _activeLanguageSub = null;
    _schedulerSub?.close();
    _schedulerSub = null;
    _cancelEventSubscriptions();
    _pendingAdvanceTimer?.cancel();
    _pendingAdvanceTimer = null;
    _breathController.stop();
    _breathController.dispose();
    _shakeController.dispose();
    _waveController.dispose();
    _sentenceController.dispose();
    _disposeWordFields();
    super.dispose();
  }

  void _disposeWordFields() {
    for (final controller in _wordControllers) {
      controller.dispose();
    }
    for (final node in _wordFocusNodes) {
      node.dispose();
    }
    _wordControllers = <TextEditingController>[];
    _wordFocusNodes = <FocusNode>[];
  }

  Future<void> _startSession() async {
    final startStage = _stage;
    if (!mounted ||
        (startStage != _DictationStage.entry &&
            startStage != _DictationStage.summary)) {
      return;
    }
    final generation = ++_sessionStartGeneration;
    _saveMissedGeneration++;
    final language = ref.read(dictationActiveLanguageProvider);
    final scheduler = ref.read(dictationSchedulerProvider);
    final libraryId = scheduler.libraryId;
    final result = await scheduler.scheduleBatch(language);
    if (!mounted ||
        generation != _sessionStartGeneration ||
        _stage != startStage ||
        ref.read(dictationActiveLanguageProvider) != language ||
        ref.read(dictationSchedulerProvider).libraryId != libraryId) {
      return;
    }
    result.fold(
      onOk: (items) {
        if (items.isEmpty) {
          _invalidateSessionGuards(clearSession: true, bumpPool: true);
          setState(() {
            _poolEmpty = true;
            _stage = _DictationStage.entry;
          });
          _syncBreathing();
          return;
        }
        _beginZenWithItems(
          items,
          language: language,
          libraryId: libraryId,
        );
      },
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  void _beginZenWithItems(
    List<DictationQueueItem> items, {
    required String language,
    required StudyLibraryId libraryId,
  }) {
    final config = ref.read(dictationConfigProvider).valueOrNull;
    final defaultMode =
        config?.defaultInputMode ?? DictationInputMode.wordByWord;
    ref.read(dictationZenModeProvider.notifier).state = true;
    _invalidateSessionGuards(bumpPool: true);
    _sessionLanguage = language;
    _sessionLibraryId = libraryId;
    setState(() {
      _stage = _DictationStage.zen;
      _inputMode = defaultMode;
      _batch = items;
      _itemIndex = 0;
      _cleanFirstTryCount = 0;
      _completedCount = 0;
      _exitedEarly = false;
      _missedWords.clear();
      _prefsOpen = false;
      _prepareCurrentSentence();
    });
    _syncBreathing();
    unawaited(_playCurrentSentenceAudio());
  }

  void _playAssetSfx(String path) {
    final sfx = ref.read(dictationSfxSettingsProvider);
    if (!sfx.enabled || sfx.volume <= 0) return;
    final play = ref.read(dictationSfxPlayAssetProvider);
    if (play != null) {
      unawaited(play(path, sfx.volume));
    }
  }

  void _playKeySfx() {
    final path = ref.read(dictationSfxSettingsProvider).keyAssetPath;
    if (path != null) _playAssetSfx(path);
  }

  void _playErrorSfx() {
    final path = ref.read(dictationSfxSettingsProvider).errorAssetPath;
    if (path != null) _playAssetSfx(path);
  }

  void _playCorrectSfx() {
    final path = ref.read(dictationSfxSettingsProvider).correctAssetPath;
    if (path != null) _playAssetSfx(path);
  }

  void _playDeleteSfx() {
    final path = ref.read(dictationSfxSettingsProvider).deleteAssetPath;
    if (path != null) _playAssetSfx(path);
  }

  static bool _isImeComposing(TextEditingValue value) =>
      value.composing.isValid && !value.composing.isCollapsed;

  void _prepareCurrentSentence() {
    final item = _batch[_itemIndex];
    final grader = ref.read(dictationActiveGraderProvider);
    _disposeWordFields();
    _slots = grader.tokenizeSentenceForSlots(item.sentenceText);
    _wordControllers = List<TextEditingController>.generate(
      _slots.length,
      (_) => TextEditingController(),
    );
    _wordFocusNodes = List<FocusNode>.generate(
      _slots.length,
      (_) => FocusNode(),
    );
    _wordStatuses = List<_WordSlotStatus>.filled(
      _slots.length,
      _WordSlotStatus.idle,
    );
    _lastSlotTexts
      ..clear()
      ..addAll(List<String>.filled(_slots.length, ''));
    _lastSentenceText = '';
    _slotIndex = 0;
    _hintLevel = 0;
    _errorSlotIndex = null;
    _errorEnterStage = 0;
    _advancePending = false;
    _pendingAdvanceTimer?.cancel();
    _pendingAdvanceTimer = null;
    _clearHintState();
    _currentSentenceHadError = false;
    _fullDiffSegments = null;
    _sentenceStart = DateTime.now();
    _sentenceController.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _stage == _DictationStage.zen) {
        _focusActiveWord();
      }
    });
  }

  void _clearHintState() {
    _hintTemplate = null;
    _hintSlotIndex = null;
  }

  void _selectNextHintPlaceholder(TextEditingController controller) {
    if (_hintTemplate == null) return;
    final blank = controller.text.indexOf('_');
    if (blank < 0) {
      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
      return;
    }
    controller.selection = TextSelection(
      baseOffset: blank,
      extentOffset: blank + 1,
    );
  }

  void _focusActiveWord() {
    if (_slotIndex >= _wordFocusNodes.length) return;
    _wordFocusNodes[_slotIndex].requestFocus();
    final controller = _wordControllers[_slotIndex];
    if (_hintSlotIndex == _slotIndex && _hintTemplate != null) {
      _selectNextHintPlaceholder(controller);
      return;
    }
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
  }

  Future<void> _playCurrentSentenceAudio() async {
    if (_itemIndex >= _batch.length) return;
    final generation = ++_audioGeneration;
    final item = _batch[_itemIndex];
    final speed = _isSlowRate ? 0.75 : 1.0;
    // Cancel any previous sentence before starting the new one. This keeps
    // audio and the visible sentence index coupled even when the learner taps
    // Next or exits while the previous backend call is still completing.
    final audio = ref.read(dictationAudioActionsProvider);
    await widget.onStopAudio?.call();
    await audio.stop();
    if (mounted && generation == _audioGeneration) {
      setState(() => _audioPlaying = true);
      unawaited(_waveController.repeat(reverse: true));
    }

    try {
      final hash = item.audioBlobHash;
      if (hash != null && hash.isNotEmpty) {
        final bytes = await audio.readAudioBytes(hash);
        if (bytes != null && bytes.isNotEmpty) {
          if (widget.onPlayAudioBytes != null) {
            await widget.onPlayAudioBytes!(bytes, speed);
          }
          return;
        }
      }
      await audio.speak(
        item.sentenceText,
        accent: PronunciationAccent.uk,
      );
    } finally {
      if (mounted && generation == _audioGeneration) {
        _waveController.stop();
        setState(() => _audioPlaying = false);
      }
    }
  }

  void _triggerHint() {
    if (_inputMode != DictationInputMode.wordByWord ||
        _slotIndex >= _slots.length ||
        _wordControllers.length != _slots.length) {
      return;
    }
    final slot = _slots[_slotIndex];
    final nextLevel = (_hintLevel + 1).clamp(1, 2).toInt();
    final hint = DictationGrader.buildHint(slot.word, level: nextLevel);
    final controller = _wordControllers[_slotIndex];
    _hintTemplate = hint;
    _hintSlotIndex = _slotIndex;
    if (_slotIndex < _lastSlotTexts.length) {
      _lastSlotTexts[_slotIndex] = hint;
    }
    setState(() {
      _hintLevel = nextLevel;
      _currentSentenceHadError = true;
      _missedWords.add(slot.word.toLowerCase());
      controller.value = TextEditingValue(
        text: hint,
        selection: TextSelection.collapsed(offset: hint.length),
      );
      _wordStatuses[_slotIndex] = _WordSlotStatus.idle;
      _errorSlotIndex = null;
    });
    _focusActiveWord();
  }

  void _onWordInputChangedAt(int index, String raw) {
    if (index < 0 ||
        index >= _wordStatuses.length ||
        index >= _wordControllers.length ||
        _normalizingWordInput) {
      return;
    }
    if (_advancePending) return;
    if (_isImeComposing(_wordControllers[index].value)) return;
    final wasError = _wordStatuses[index] == _WordSlotStatus.error;
    if (wasError) {
      setState(() {
        _wordStatuses[index] = _WordSlotStatus.idle;
        _errorEnterStage = 0;
        if (_errorSlotIndex == index) _errorSlotIndex = null;
      });
    }
    if (index != _slotIndex) return;

    // Space is a submit action, never a character. Normalize the controller
    // under a re-entry guard so the callback cannot recursively enter the
    // empty-input branch and tear down the platform TextInputConnection.
    if (raw.contains(' ')) {
      final candidate = raw.substring(0, raw.indexOf(' ')).trim();
      final controller = _wordControllers[index];
      _normalizingWordInput = true;
      controller.value = TextEditingValue(
        text: candidate,
        selection: TextSelection.collapsed(offset: candidate.length),
      );
      _normalizingWordInput = false;
      if (index < _lastSlotTexts.length) _lastSlotTexts[index] = candidate;
      if (candidate.isEmpty) {
        _failEmptySubmission(index);
      } else {
        _evaluateWordInput(index, candidate, submittedWithSpace: true);
      }
      return;
    }

    if (raw.isEmpty) {
      _clearHintState();
      if (index < _lastSlotTexts.length) {
        final prev = _lastSlotTexts[index];
        _lastSlotTexts[index] = '';
        if (prev.isNotEmpty) _playDeleteSfx();
      }
      // Do not unfocus/reconnect here. Backspace-to-empty is a normal edit and
      // must preserve the current FocusNode for the very next character.
      return;
    }
    if (index < _lastSlotTexts.length) {
      final prevText = _lastSlotTexts[index];
      _lastSlotTexts[index] = raw;
      final isDeletion = raw.length < prevText.length;
      if (DictationGrader.shouldPlayKeySfx(
        prevText,
        raw,
        allowTrailingSpace: false,
        wasError: wasError,
        isHintActive: _hintSlotIndex == index && _hintTemplate != null,
      )) {
        _playKeySfx();
      } else if (isDeletion && prevText.isNotEmpty) {
        _playDeleteSfx();
      }
    }
    if (_hintSlotIndex == index && _hintTemplate != null) {
      _selectNextHintPlaceholder(_wordControllers[index]);
    }
  }

  void _onSentenceInputChanged(String raw) {
    if (_isImeComposing(_sentenceController.value)) return;
    final prevText = _lastSentenceText;
    _lastSentenceText = raw;
    if (raw.length < prevText.length) {
      _playDeleteSfx();
    } else if (DictationGrader.shouldPlayKeySfx(
      prevText,
      raw,
      allowTrailingSpace: true,
    )) {
      _playKeySfx();
    }
  }

  void _handleWordSubmitted(int index, String value) {
    if (index != _slotIndex) return;
    if (_advancePending) return;
    final controller = _wordControllers[index];
    if (_isImeComposing(controller.value)) return;
    if (_wordStatuses[index] == _WordSlotStatus.error) {
      // Enter-cycle on a wrong word: the first Enter already showed the error;
      // the second selects the whole word; the third clears it.
      if (_errorEnterStage <= 1) {
        controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: controller.text.length,
        );
        _errorEnterStage = 2;
        return;
      }
      controller.value = const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
      if (index < _lastSlotTexts.length) _lastSlotTexts[index] = '';
      setState(() {
        _wordStatuses[index] = _WordSlotStatus.idle;
        _errorSlotIndex = null;
        _errorEnterStage = 0;
      });
      _focusActiveWord();
      return;
    }
    final candidate = value.trim();
    if (candidate.isEmpty) {
      _failEmptySubmission(index);
      return;
    }
    _evaluateWordInput(index, candidate, submittedWithSpace: true);
  }

  void _evaluateWordInput(
    int index,
    String raw, {
    bool submittedWithSpace = false,
  }) {
    if (index != _slotIndex || _slotIndex >= _slots.length) return;
    if (_advancePending) return;
    if (_isImeComposing(_wordControllers[index].value)) return;
    final candidate = raw.trim();
    if (candidate.isEmpty) {
      _failEmptySubmission(index);
      return;
    }

    final expectedSlot = _slots[_slotIndex];
    final grader = ref.read(dictationActiveGraderProvider);
    if (grader.isWordMatchLoose(candidate, expectedSlot.word)) {
      _clearHintState();
      final controller = _wordControllers[_slotIndex];
      controller.value = TextEditingValue(
        text: candidate,
        selection: TextSelection.collapsed(offset: candidate.length),
      );
      if (_slotIndex < _lastSlotTexts.length) {
        _lastSlotTexts[_slotIndex] = candidate;
      }
      final completedSentence = _slotIndex + 1 >= _slots.length;
      setState(() {
        _errorSlotIndex = null;
        _errorEnterStage = 0;
        _hintLevel = 0;
        _wordStatuses[_slotIndex] = _WordSlotStatus.correct;
        _slotIndex++;
      });
      if (completedSentence) {
        // Whole sentence typed correctly: play the success chime and let the
        // learner briefly see the green result before advancing automatically.
        _playCorrectSfx();
        _scheduleAdvance(wasCorrect: !_currentSentenceHadError);
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusActiveWord();
        });
      }
      return;
    }

    _clearHintState();
    _playErrorSfx();
    setState(() {
      _errorEnterStage = 1;
      _errorSlotIndex = index;
      _wordStatuses[index] = _WordSlotStatus.error;
      _currentSentenceHadError = true;
      _missedWords.add(expectedSlot.word.toLowerCase());
      if (submittedWithSpace) {
        final controller = _wordControllers[index];
        controller.value = TextEditingValue(
          text: candidate,
          selection: TextSelection.collapsed(offset: candidate.length),
        );
        if (index < _lastSlotTexts.length) {
          _lastSlotTexts[index] = candidate;
        }
      }
    });
    unawaited(_shakeController.forward(from: 0));
    if (submittedWithSpace) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && index == _slotIndex) _focusActiveWord();
      });
    }
  }

  /// Handles Space / Enter on an empty slot: validate (and flag an error)
  /// instead of letting the raw space character be inserted into the field.
  void _failEmptySubmission(int index) {
    if (index != _slotIndex || _advancePending) return;
    final controller = _wordControllers[index];
    if (controller.text.isNotEmpty) {
      controller.value = const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }
    if (index < _lastSlotTexts.length) _lastSlotTexts[index] = '';
    _clearHintState();
    _playErrorSfx();
    setState(() {
      _errorEnterStage = 1;
      _errorSlotIndex = index;
      _wordStatuses[index] = _WordSlotStatus.error;
      _currentSentenceHadError = true;
      if (index < _slots.length) {
        _missedWords.add(_slots[index].word.toLowerCase());
      }
    });
    unawaited(_shakeController.forward(from: 0));
    _focusActiveWord();
  }

  /// Plays the success chime, then holds the finished sentence on screen for a
  /// short beat before moving on to the next question.
  void _scheduleAdvance({required bool wasCorrect}) {
    _advancePending = true;
    _pendingAdvanceTimer?.cancel();
    _pendingAdvanceTimer = Timer(const Duration(milliseconds: 720), () {
      _advancePending = false;
      if (!mounted) return;
      unawaited(_completeCurrentSentence(wasCorrect: wasCorrect));
    });
  }

  void _submitFullSentenceDiff() {
    if (_itemIndex >= _batch.length) return;
    if (_isImeComposing(_sentenceController.value)) return;
    final expected = _batch[_itemIndex].sentenceText;
    final grader = ref.read(dictationActiveGraderProvider);
    final segments = grader.diffFullSentence(
      _sentenceController.text,
      expected,
    );
    final anyError = segments.any((s) => s.status != WordDiffStatus.correct);
    if (anyError) {
      _playErrorSfx();
    } else {
      _playCorrectSfx();
    }
    for (final segment in segments) {
      if (segment.status != WordDiffStatus.correct &&
          segment.expected != null) {
        _missedWords.add(segment.expected!.toLowerCase());
      }
    }
    setState(() {
      _fullDiffSegments = segments;
      _currentSentenceHadError = anyError;
    });
  }

  Future<void> _completeCurrentSentence({required bool wasCorrect}) async {
    if (_isCompleting ||
        _stage != _DictationStage.zen ||
        _itemIndex >= _batch.length) {
      return;
    }
    _isCompleting = true;
    final sessionGen = _sessionGeneration;
    final itemIndex = _itemIndex;
    final item = _batch[itemIndex];
    final sessionLanguage = _sessionLanguage;
    final sessionLibraryId = _sessionLibraryId;
    try {
      await _stopCurrentAudio();
      if (!mounted ||
          _stage != _DictationStage.zen ||
          sessionGen != _sessionGeneration ||
          itemIndex != _itemIndex) {
        return;
      }
      final scheduler = ref.read(dictationSchedulerProvider);
      if (!_matchesSessionContext(sessionLanguage, sessionLibraryId) ||
          item.languageCode != sessionLanguage) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('当前学习语库已切换，本次听写记录未写入')),
        );
        return;
      }
      final elapsedMs =
          DateTime.now().difference(_sentenceStart).inMilliseconds;
      final result = await scheduler.recordAttempt(
        item: item,
        wasCorrect: wasCorrect,
        elapsedMs: elapsedMs < 0 ? 0 : elapsedMs,
      );
      if (!mounted ||
          _stage != _DictationStage.zen ||
          sessionGen != _sessionGeneration ||
          itemIndex != _itemIndex ||
          !_matchesSessionContext(sessionLanguage, sessionLibraryId)) {
        return;
      }
      final error = result.errorOrNull;
      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message)),
        );
        return;
      }

      if (wasCorrect) {
        _cleanFirstTryCount++;
      }
      _completedCount++;

      if (_itemIndex + 1 >= _batch.length) {
        _invalidateSessionGuards();
        setState(() {
          _exitedEarly = false;
          _stage = _DictationStage.summary;
        });
        _syncBreathing();
        return;
      }

      setState(() {
        _itemIndex++;
        _prepareCurrentSentence();
      });
      await _playCurrentSentenceAudio();
    } finally {
      if (_sessionGeneration == sessionGen) {
        _isCompleting = false;
      }
    }
  }

  void _skipCurrentSentence() {
    if (_itemIndex >= _batch.length || _isCompleting) return;
    for (var index = _slotIndex; index < _slots.length; index++) {
      _missedWords.add(_slots[index].word.toLowerCase());
    }
    unawaited(_completeCurrentSentence(wasCorrect: false));
  }

  void _nextSentence() {
    if (_inputMode == DictationInputMode.fullSentence) {
      if (_fullDiffSegments == null) {
        _submitFullSentenceDiff();
      } else {
        unawaited(
          _completeCurrentSentence(wasCorrect: !_currentSentenceHadError),
        );
      }
      return;
    }
    if (_slotIndex < _slots.length) {
      _skipCurrentSentence();
    } else if (!_advancePending) {
      unawaited(
        _completeCurrentSentence(wasCorrect: !_currentSentenceHadError),
      );
    }
  }

  Future<void> _stopCurrentAudio() async {
    ++_audioGeneration;
    _waveController.stop();
    await widget.onStopAudio?.call();
    await ref.read(dictationAudioActionsProvider).stop();
    if (mounted) setState(() => _audioPlaying = false);
  }

  void _exitZenMode() {
    _invalidateSessionGuards();
    _pendingAdvanceTimer?.cancel();
    _pendingAdvanceTimer = null;
    _advancePending = false;
    unawaited(_stopCurrentAudio());
    _waveController.stop();
    if (_stage == _DictationStage.zen && _batch.isNotEmpty) {
      ref.read(dictationZenModeProvider.notifier).state = false;
      setState(() {
        _exitedEarly = true;
        _stage = _DictationStage.summary;
        _prefsOpen = false;
        _audioPlaying = false;
      });
      _syncBreathing();
      return;
    }
    _returnToEntry();
  }

  void _returnToEntry() {
    _invalidateSessionGuards(clearSession: true);
    _pendingAdvanceTimer?.cancel();
    _pendingAdvanceTimer = null;
    _advancePending = false;
    unawaited(_stopCurrentAudio());
    _waveController.stop();
    ref.read(dictationZenModeProvider.notifier).state = false;
    setState(() {
      _stage = _DictationStage.entry;
      _exitedEarly = false;
      _prefsOpen = false;
      _poolEmpty = null;
      _audioPlaying = false;
    });
    _syncBreathing();
    unawaited(_refreshPoolAvailability());
  }

  Future<void> _saveMissedWord(String word) async {
    final normalized = word.trim();
    if (normalized.isEmpty || _stage != _DictationStage.summary) return;
    final sessionLanguage = _sessionLanguage;
    final sessionLibraryId = _sessionLibraryId;
    final scheduler = ref.read(dictationSchedulerProvider);
    if (sessionLanguage == null ||
        !_batchMatchesSession(sessionLanguage) ||
        !_matchesSessionContext(sessionLanguage, sessionLibraryId)) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前学习语库已切换，未将原会话错词收入闪卡')),
      );
      return;
    }
    final saveGen = _saveMissedGeneration;
    final sessionGen = _sessionGeneration;
    final result = await scheduler.saveMissedWordsToFlashcards(
      languageCode: sessionLanguage,
      words: <String>[normalized],
    );
    if (!mounted ||
        saveGen != _saveMissedGeneration ||
        sessionGen != _sessionGeneration ||
        _stage != _DictationStage.summary ||
        _sessionLanguage != sessionLanguage ||
        _sessionLibraryId != sessionLibraryId ||
        !_matchesSessionContext(sessionLanguage, sessionLibraryId)) {
      return;
    }
    result.fold(
      onOk: (_) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将 $normalized 收入闪卡')),
      ),
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final languageSummary = ref.watch(dictationActiveLanguageSummaryProvider);
    final cefr = ref.watch(dictationCefrLevelProvider);
    final languageLabel =
        '${languageSummary.displayNameZh} · ${cefr.label} ${cefr.descriptorZh}';

    return switch (_stage) {
      _DictationStage.entry => _buildEntryView(tokens, languageLabel),
      _DictationStage.zen => _buildZenView(tokens),
      _DictationStage.summary => _buildSummaryView(tokens),
    };
  }

  Widget _buildEntryView(EchoStyleTokens tokens, String languageLabel) {
    // Scrollable + min-height-centred so the start button never overflows on
    // short windows while staying vertically centred on normal screens.
    return LayoutBuilder(
      builder: (context, constraints) {
        final minHeight =
            constraints.hasBoundedHeight ? constraints.maxHeight : 0.0;
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.max(0, minHeight - 24)),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    languageLabel,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 34),
                  AnimatedBuilder(
                    animation: _breathController,
                    builder: (context, child) {
                      if (!widget.animateBreathing) {
                        return SizedBox(
                          width: 177,
                          height: 177,
                          child: Stack(
                            alignment: Alignment.center,
                            children: <Widget>[
                              _buildStaticHalo(tokens),
                              child!,
                            ],
                          ),
                        );
                      }

                      final progress = _breathController.value;
                      final staggeredProgress = (progress + 0.5) % 1.0;
                      return SizedBox(
                        width: 177,
                        height: 177,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            _buildRadarRing(tokens, progress),
                            _buildRadarRing(tokens, staggeredProgress),
                            child!,
                          ],
                        ),
                      );
                    },
                    child: _buildStartButton(tokens),
                  ),
                  if (_poolEmpty == true) ...<Widget>[
                    const SizedBox(height: 24),
                    Text(
                      '暂无可用听写素材，去精听切片或配置题库',
                      key: const ValueKey<String>('dictation_empty_hint'),
                      style: TextStyle(
                        color: tokens.textTertiary,
                        fontSize: 12,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildStaticHalo(EchoStyleTokens tokens) {
    return Container(
      width: 112,
      height: 112,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: tokens.accentPrimary.withValues(alpha: 0.08),
          width: 1.5,
        ),
      ),
    );
  }

  Widget _buildRadarRing(EchoStyleTokens tokens, double phase) {
    final easedPhase = Curves.easeOutCubic.transform(phase);
    final scale = 1.0 + (0.58 * easedPhase);
    final opacity = 0.18 * (1.0 - easedPhase);
    return Transform.scale(
      scale: scale,
      child: Container(
        width: 112,
        height: 112,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: tokens.accentPrimary.withValues(alpha: opacity),
            width: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildStartButton(EchoStyleTokens tokens) {
    var pressed = false;
    return StatefulBuilder(
      builder: (context, setPressed) {
        return GestureDetector(
          key: const ValueKey<String>('dictation_start_btn'),
          onTap: _startSession,
          onTapDown: (_) => setPressed(() => pressed = true),
          onTapUp: (_) => setPressed(() => pressed = false),
          onTapCancel: () => setPressed(() => pressed = false),
          child: AnimatedScale(
            scale: pressed ? 0.94 : 1.0,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: Material(
              color: tokens.accentPrimary,
              elevation: 6,
              shadowColor: tokens.accentPrimary.withValues(alpha: 0.18),
              shape: const CircleBorder(),
              child: SizedBox(
                width: 112,
                height: 112,
                child: Center(
                  child: Text(
                    '开始',
                    style: TextStyle(
                      color: tokens.onAccentPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildZenView(EchoStyleTokens tokens) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.tab):
            _playCurrentSentenceAudio,
        const SingleActivator(LogicalKeyboardKey.keyH, control: true):
            _triggerHint,
      },
      child: Focus(
        autofocus: true,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(
              child: Container(
                color: tokens.bgCanvas,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _buildZenTopBar(tokens),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final minBodyHeight =
                              math.max(0.0, constraints.maxHeight - 44);
                          return SingleChildScrollView(
                            key: const ValueKey<String>(
                                'dictation_zen_body_scroll'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 22,
                            ),
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: minBodyHeight,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 720),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      _buildAudioPill(tokens),
                                      const SizedBox(height: _kWaveToStageGap),
                                      _inputMode ==
                                              DictationInputMode.wordByWord
                                          ? _buildWordByWordStage(tokens)
                                          : _buildFullSentenceStage(tokens),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    _buildZenToolbar(tokens),
                  ],
                ),
              ),
            ),
            if (_prefsOpen)
              Positioned(
                top: 56,
                right: 20,
                child: _buildZenPopover(tokens),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildZenTopBar(EchoStyleTokens tokens) {
    return SizedBox(
      height: 56,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned(
            left: 16,
            child: EchoNavButton.close(
              key: const ValueKey<String>('dictation_exit_zen_btn'),
              onPressed: _exitZenMode,
              tooltip: '退出专注',
              iconSize: 15,
            ),
          ),
          Text(
            '${_itemIndex + 1} / ${_batch.length}',
            style: TextStyle(
              color: tokens.textSecondary,
              fontFamily: tokens.monoFontFamily,
              fontSize: 12,
            ),
          ),
          Positioned(
            right: 16,
            child: EchoNavButton(
              key: const ValueKey<String>('dictation_zen_more_btn'),
              kind: EchoV6IconKind.more,
              iconSize: 16,
              onPressed: () => setState(() => _prefsOpen = !_prefsOpen),
              tooltip: '听写设置',
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildZenPopover(EchoStyleTokens tokens) {
    final isWordMode = _inputMode == DictationInputMode.wordByWord;
    final isSlow = _isSlowRate;
    return Material(
      color: tokens.bgSurface,
      elevation: 0,
      child: Container(
        width: 208,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
          boxShadow: tokens.cardShadows,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: tokens.bgElevated,
                borderRadius: BorderRadius.circular(tokens.controlRadius),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: _zenToggleButton(
                      tokens: tokens,
                      label: '逐词即时',
                      selected: isWordMode,
                      onTap: () => setState(() {
                        _inputMode = DictationInputMode.wordByWord;
                        _fullDiffSegments = null;
                        _prefsOpen = false;
                      }),
                    ),
                  ),
                  Expanded(
                    child: _zenToggleButton(
                      tokens: tokens,
                      label: '整句盲打',
                      selected: !isWordMode,
                      onTap: () => setState(() {
                        _inputMode = DictationInputMode.fullSentence;
                        _fullDiffSegments = null;
                        _prefsOpen = false;
                      }),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Text(
                  '语速',
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                _speedButton(
                  tokens: tokens,
                  key: const ValueKey<String>('dictation_tb_slow'),
                  label: '0.75x',
                  selected: isSlow,
                  onTap: () => setState(() => _isSlowRate = true),
                ),
                const SizedBox(width: 4),
                _speedButton(
                  tokens: tokens,
                  key: const ValueKey<String>('dictation_tb_normal'),
                  label: '1.0x',
                  selected: !isSlow,
                  onTap: () => setState(() => _isSlowRate = false),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _zenToggleButton({
    required EchoStyleTokens tokens,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      onTap: onTap,
      child: Container(
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? tokens.bgSurface : null,
          borderRadius: BorderRadius.circular(tokens.controlRadius),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? tokens.textPrimary : tokens.textSecondary,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _speedButton({
    Key? key,
    required EchoStyleTokens tokens,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? tokens.bgElevated : null,
          borderRadius: BorderRadius.circular(tokens.controlRadius),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? tokens.textPrimary : tokens.textSecondary,
            fontFamily: tokens.monoFontFamily,
            fontSize: 11,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildAudioPill(EchoStyleTokens tokens) {
    const heights = <double>[10, 18, 26, 14, 22, 12, 20, 16, 12];
    return InkWell(
      key: const ValueKey<String>('dictation_replay_pill'),
      borderRadius: BorderRadius.circular(tokens.pillRadius),
      onTap: _playCurrentSentenceAudio,
      child: Container(
        height: _kWaveHitHeight,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.pillRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
        ),
        child: AnimatedBuilder(
          animation: _waveController,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                for (var index = 0; index < heights.length; index++)
                  Padding(
                    padding: EdgeInsets.only(left: index == 0 ? 0 : 3),
                    child: Transform.scale(
                      scaleY: _audioPlaying
                          ? 0.28 +
                              (0.72 *
                                  ((index.isEven
                                      ? _waveController.value
                                      : 1 - _waveController.value)))
                          : 0.28,
                      child: Container(
                        width: 3,
                        height: heights[index],
                        decoration: BoxDecoration(
                          color: tokens.accentAcoustic,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildWordByWordStage(EchoStyleTokens tokens) {
    return Wrap(
      spacing: 10,
      runSpacing: 18,
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (var index = 0; index < _slots.length; index++)
          _buildWordSlot(tokens, index),
      ],
    );
  }

  /// Measures [text] with the word-slot typography so slot widths follow the
  /// real monospace metrics instead of a characters-times-constant guess.
  double _measureSlotTextWidth(EchoStyleTokens tokens, String text) {
    if (text.isEmpty) return 0;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: tokens.monoFontFamily,
          fontFamilyFallback: tokens.monoFontFamilyFallback,
          fontSize: 18,
          fontWeight: FontWeight.w500,
        ),
      ),
      textDirection: TextDirection.ltr,
    );
    try {
      painter.layout();
      return painter.width;
    } finally {
      painter.dispose();
    }
  }

  Widget _buildWordSlot(EchoStyleTokens tokens, int index) {
    final slot = _slots[index];
    final status = _wordStatuses.length > index
        ? _wordStatuses[index]
        : _WordSlotStatus.idle;
    final isActive = index == _slotIndex;
    final controller = _wordControllers[index];
    final focusNode = _wordFocusNodes[index];
    final fieldKey = isActive
        ? const ValueKey<String>('dictation_word_input_field')
        : ValueKey<String>('dictation_word_input_$index');
    // Rebuild on every text change so the slot grows with the live input and
    // never clips the first/last glyph (e.g. the leading "h" of "home").
    final field = ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final textWidth = math.max(
          _measureSlotTextWidth(tokens, slot.word),
          _measureSlotTextWidth(tokens, controller.text),
        );
        return SizedBox(
          width: math.max(56.0, textWidth + 32),
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (event.logicalKey != LogicalKeyboardKey.space) {
                return KeyEventResult.ignored;
              }
              if (_isImeComposing(controller.value)) {
                return KeyEventResult.ignored;
              }
              if (event is KeyDownEvent) {
                _evaluateWordInput(index, controller.text);
                return KeyEventResult.handled;
              }
              if (event is KeyRepeatEvent) {
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: TextField(
              key: fieldKey,
              controller: controller,
              focusNode: focusNode,
              autofocus: isActive,
              textAlign: TextAlign.center,
              textInputAction: TextInputAction.next,
              style: TextStyle(
                color: status == _WordSlotStatus.correct
                    ? tokens.accentAcoustic
                    : status == _WordSlotStatus.error
                        ? tokens.danger
                        : tokens.textPrimary,
                fontFamily: tokens.monoFontFamily,
                fontSize: 18,
                fontWeight: FontWeight.w500,
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: tokens.bgCanvas.withValues(alpha: 0),
                contentPadding: const EdgeInsets.only(bottom: 5),
                border: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: status == _WordSlotStatus.correct
                        ? tokens.accentAcoustic
                        : status == _WordSlotStatus.error
                            ? tokens.danger
                            : tokens.borderSubtle,
                    width: 2,
                  ),
                ),
                enabledBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: status == _WordSlotStatus.correct
                        ? tokens.accentAcoustic
                        : status == _WordSlotStatus.error
                            ? tokens.danger
                            : tokens.borderSubtle,
                    width: 2,
                  ),
                ),
                focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(
                    color: tokens.accentPrimary,
                    width: 2,
                  ),
                ),
              ),
              onChanged: (value) => _onWordInputChangedAt(index, value),
              onEditingComplete: () {},
              onSubmitted: (value) => _handleWordSubmitted(index, value),
            ),
          ),
        );
      },
    );

    final animatedField = AnimatedBuilder(
      animation: _shakeController,
      builder: (context, child) {
        final offset = _errorSlotIndex == index
            ? math.sin(_shakeController.value * math.pi * 4) * 5
            : 0.0;
        return Transform.translate(offset: Offset(offset, 0), child: child);
      },
      child: field,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        if (slot.leadingPunctuation.isNotEmpty)
          Text(
            slot.leadingPunctuation,
            style: TextStyle(
              color: tokens.textSecondary,
              fontFamily: tokens.monoFontFamily,
              fontSize: 18,
            ),
          ),
        animatedField,
        if (slot.trailingPunctuation.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 2, bottom: 5),
            child: Text(
              slot.trailingPunctuation,
              style: TextStyle(
                color: tokens.textSecondary,
                fontFamily: tokens.monoFontFamily,
                fontFamilyFallback: tokens.monoFontFamilyFallback,
                fontSize: 18,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildFullSentenceStage(EchoStyleTokens tokens) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 500),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('dictation_full_sentence_field'),
            controller: _sentenceController,
            autofocus: true,
            maxLines: 2,
            textInputAction: TextInputAction.done,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tokens.textPrimary,
              fontFamily: tokens.monoFontFamily,
              fontSize: 16,
            ),
            decoration: InputDecoration(
              hintText: '听完整句后盲打，按 Enter 批改',
              hintStyle: TextStyle(color: tokens.textTertiary, fontSize: 13),
              filled: true,
              fillColor: tokens.bgSurface,
              contentPadding: const EdgeInsets.all(16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                borderSide: tokens.subtleBorderSide,
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                borderSide: tokens.subtleBorderSide,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(tokens.cardRadius),
                borderSide: BorderSide(
                  color: tokens.accentPrimary,
                  width: tokens.borderWidth,
                ),
              ),
            ),
            onChanged: _onSentenceInputChanged,
            onSubmitted: (_) => _submitFullSentenceDiff(),
          ),
          if (_fullDiffSegments != null) ...<Widget>[
            const SizedBox(height: 18),
            _buildFullSentenceDiff(tokens),
          ],
        ],
      ),
    );
  }

  Widget _buildFullSentenceDiff(EchoStyleTokens tokens) {
    return Container(
      key: const ValueKey<String>('dictation_diff_result'),
      alignment: Alignment.center,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.center,
        children: <Widget>[
          for (final segment in _fullDiffSegments!)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
              decoration: BoxDecoration(
                color: segment.status == WordDiffStatus.correct
                    ? tokens.accentAcousticSoft
                    : tokens.dangerSoft,
                borderRadius: BorderRadius.circular(tokens.controlRadius),
              ),
              child: Text(
                switch (segment.status) {
                  WordDiffStatus.correct => segment.expected ?? '',
                  WordDiffStatus.wrong =>
                    '${segment.typed ?? ''} → ${segment.expected ?? ''}',
                  WordDiffStatus.missing => '+ ${segment.expected ?? ''}',
                  WordDiffStatus.extra => '× ${segment.typed ?? ''}',
                },
                style: TextStyle(
                  color: segment.status == WordDiffStatus.correct
                      ? tokens.accentAcoustic
                      : tokens.danger,
                  fontFamily: tokens.monoFontFamily,
                  fontFamilyFallback: tokens.monoFontFamilyFallback,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildZenToolbar(EchoStyleTokens tokens) {
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final showCenter = constraints.maxWidth >= 600;
            return Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                InkWell(
                  key: const ValueKey<String>('dictation_tb_hint'),
                  onTap: _triggerHint,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      showCenter ? '提示 (Ctrl+H)' : '提示',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
                if (showCenter)
                  Text(
                    'Tab 重播 · Ctrl+H 提示 · Enter 提交',
                    style: TextStyle(
                      color: tokens.textTertiary,
                      fontFamily: tokens.monoFontFamily,
                      fontFamilyFallback: tokens.monoFontFamilyFallback,
                      fontSize: 11,
                    ),
                  ),
                InkWell(
                  key: const ValueKey<String>('dictation_tb_next'),
                  onTap: _nextSentence,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      '下一句 →',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSummaryView(EchoStyleTokens tokens) {
    final total = _batch.length;
    final done = _exitedEarly ? _completedCount : total;
    final denom = _exitedEarly ? done : total;
    final accuracyPct = denom == 0
        ? 0
        : ((_cleanFirstTryCount / denom) * 100).round().clamp(0, 100);
    final missedList = _missedWords.toList(growable: false);

    return Container(
      key: const ValueKey<String>('dictation_summary_view'),
      color: tokens.bgCanvas,
      alignment: Alignment.center,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(tokens.cardRadius),
              border: Border.fromBorderSide(tokens.subtleBorderSide),
              boxShadow: tokens.cardShadows,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  _exitedEarly ? '本轮已提前结束' : '本轮听写完成',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (_exitedEarly) ...<Widget>[
                  const SizedBox(height: 6),
                  Text(
                    '已放弃本轮听写，可查看已完成进度与错词',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _summaryStat(
                        tokens: tokens,
                        label: _exitedEarly ? '已完成进度' : '完成句数',
                        value: _exitedEarly ? '$done / $total' : '$total',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _summaryStat(
                        tokens: tokens,
                        label: '一次拼对率',
                        value: '$accuracyPct%',
                      ),
                    ),
                  ],
                ),
                if (missedList.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 22),
                  Text(
                    '本轮错词 / 提示词',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 180),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: missedList.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, index) {
                        final word = missedList[index];
                        return Container(
                          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                          decoration: BoxDecoration(
                            color: tokens.bgElevated,
                            borderRadius:
                                BorderRadius.circular(tokens.controlRadius),
                          ),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  word,
                                  style: TextStyle(
                                    color: tokens.textPrimary,
                                    fontFamily: tokens.monoFontFamily,
                                    fontFamilyFallback:
                                        tokens.monoFontFamilyFallback,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              InkWell(
                                key: ValueKey<String>(
                                  'dictation_save_missed_btn_$word',
                                ),
                                borderRadius: BorderRadius.circular(
                                  tokens.controlRadius,
                                ),
                                onTap: () => _saveMissedWord(word),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 5,
                                  ),
                                  child: Text(
                                    '+ 收入闪卡',
                                    style: TextStyle(
                                      color: tokens.accentPrimary,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: _summaryButton(
                        tokens: tokens,
                        label: '再来一轮',
                        foreground: tokens.textPrimary,
                        background: tokens.bgElevated,
                        onTap: _startSession,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _summaryButton(
                        key: const ValueKey<String>('dictation_finish_btn'),
                        tokens: tokens,
                        label: '返回',
                        foreground: tokens.onAccentPrimary,
                        background: tokens.accentPrimary,
                        onTap: _returnToEntry,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _summaryStat({
    required EchoStyleTokens tokens,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
      ),
      child: Column(
        children: <Widget>[
          Text(
            label,
            style: TextStyle(color: tokens.textTertiary, fontSize: 11),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              color: tokens.accentAcoustic,
              fontFamily: tokens.monoFontFamily,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryButton({
    Key? key,
    required EchoStyleTokens tokens,
    required String label,
    required Color foreground,
    required Color background,
    required VoidCallback onTap,
  }) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      onTap: onTap,
      child: Container(
        height: _kWaveHitHeight,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(tokens.controlRadius),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: foreground,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
