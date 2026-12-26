import 'package:core_foundation/core_foundation.dart';

import 'dictation_models.dart';
import 'dictation_scheduler.dart';

/// Lifecycle stage of a dictation session.
enum DictationSessionStage {
  entry,
  zen,
  summary,
}

/// Outcome returned by [DictationSessionController.startSession].
sealed class DictationStartOutcome {
  const DictationStartOutcome();
}

final class DictationStartIgnored extends DictationStartOutcome {
  const DictationStartIgnored();
}

final class DictationStartEmpty extends DictationStartOutcome {
  const DictationStartEmpty();
}

final class DictationStartStarted extends DictationStartOutcome {
  const DictationStartStarted(this.items);

  final List<DictationQueueItem> items;
}

final class DictationStartFailed extends DictationStartOutcome {
  const DictationStartFailed(this.error);

  final EchoError error;
}

/// Outcome returned by [DictationSessionController.completeCurrentSentence].
sealed class DictationAttemptOutcome {
  const DictationAttemptOutcome();
}

final class DictationAttemptIgnored extends DictationAttemptOutcome {
  const DictationAttemptIgnored();
}

final class DictationAttemptAdvanced extends DictationAttemptOutcome {
  const DictationAttemptAdvanced({
    required this.nextItemIndex,
    required this.enteredSummary,
  });

  final int nextItemIndex;
  final bool enteredSummary;
}

final class DictationAttemptFailed extends DictationAttemptOutcome {
  const DictationAttemptFailed(this.error);

  final EchoError error;
}

/// Outcome returned by [DictationSessionController.saveMissedWord].
sealed class DictationSaveMissedOutcome {
  const DictationSaveMissedOutcome();
}

final class DictationSaveMissedIgnored extends DictationSaveMissedOutcome {
  const DictationSaveMissedIgnored();
}

final class DictationSaveMissedSaved extends DictationSaveMissedOutcome {
  const DictationSaveMissedSaved(this.word);

  final String word;
}

final class DictationSaveMissedFailed extends DictationSaveMissedOutcome {
  const DictationSaveMissedFailed(this.error);

  final EchoError error;
}

final class _PendingDictationAttempt {
  const _PendingDictationAttempt({
    required this.attemptId,
    required this.item,
    required this.wasCorrect,
    required this.elapsedMs,
  });

  final String attemptId;
  final DictationQueueItem item;
  final bool wasCorrect;
  final int elapsedMs;
}

/// Pure-Dart application controller owning dictation session cancellation,
/// late-write ownership, stable immutable pending attempts, and cross-library
/// guards.
final class DictationSessionController {
  DictationSessionController({
    required this.readActiveLanguage,
    required this.readScheduler,
    String Function()? nextAttemptId,
  }) : _nextAttemptId = nextAttemptId ?? UuidV7.generate;

  final String Function() readActiveLanguage;
  final DictationScheduler Function() readScheduler;
  final String Function() _nextAttemptId;

  DictationSessionStage _stage = DictationSessionStage.entry;
  List<DictationQueueItem> _batch = const <DictationQueueItem>[];
  int _itemIndex = 0;
  int _cleanFirstTryCount = 0;
  int _completedCount = 0;
  bool _exitedEarly = false;
  bool _isCompleting = false;
  bool _disposed = false;

  int _sessionStartGeneration = 0;
  int _sessionGeneration = 0;
  int _contextGeneration = 0;
  int _saveMissedGeneration = 0;
  String? _sessionLanguage;
  StudyLibraryId? _sessionLibraryId;
  _PendingDictationAttempt? _pendingAttempt;

  DictationSessionStage get stage => _stage;
  List<DictationQueueItem> get batch => _batch;
  int get itemIndex => _itemIndex;
  int get cleanFirstTryCount => _cleanFirstTryCount;
  int get completedCount => _completedCount;
  bool get exitedEarly => _exitedEarly;
  bool get isCompleting => _isCompleting;
  bool get hasPendingAttempt => _pendingAttempt != null;
  String? get sessionLanguage => _sessionLanguage;
  StudyLibraryId? get sessionLibraryId => _sessionLibraryId;

  void _invalidateGuards({
    bool clearSession = false,
    bool bumpSession = true,
  }) {
    _sessionStartGeneration++;
    _contextGeneration++;
    _saveMissedGeneration++;
    if (bumpSession) {
      _sessionGeneration++;
      _isCompleting = false;
      _pendingAttempt = null;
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
    return readActiveLanguage() == sessionLanguage &&
        readScheduler().libraryId == sessionLibraryId;
  }

  bool _batchMatchesSession(String sessionLanguage) =>
      _batch.isNotEmpty &&
      _batch.every((item) => item.languageCode == sessionLanguage);

  /// Notifies the controller that the active study language changed.
  void onActiveLanguageChanged() {
    _invalidateGuards(bumpSession: false);
  }

  /// Notifies the controller that the bound [StudyLibraryId] changed.
  void onLibraryChanged() {
    _invalidateGuards(bumpSession: false);
  }

  /// Schedules a batch for the active language/library while guarding against
  /// stale cross-language, superseded, or post-dispose completions.
  Future<DictationStartOutcome> startSession() async {
    final startStage = _stage;
    if (_disposed ||
        (startStage != DictationSessionStage.entry &&
            startStage != DictationSessionStage.summary)) {
      return const DictationStartIgnored();
    }
    final generation = ++_sessionStartGeneration;
    _saveMissedGeneration++;
    final language = readActiveLanguage();
    final scheduler = readScheduler();
    final libraryId = scheduler.libraryId;
    final result = await scheduler.scheduleBatch(language);
    if (_disposed ||
        generation != _sessionStartGeneration ||
        _stage != startStage ||
        readActiveLanguage() != language ||
        readScheduler().libraryId != libraryId) {
      return const DictationStartIgnored();
    }
    return result.fold(
      onOk: (items) {
        if (items.isEmpty) {
          _invalidateGuards(clearSession: true);
          _stage = DictationSessionStage.entry;
          return const DictationStartEmpty();
        }
        _invalidateGuards();
        _sessionLanguage = language;
        _sessionLibraryId = libraryId;
        _stage = DictationSessionStage.zen;
        _batch = List<DictationQueueItem>.unmodifiable(items);
        _itemIndex = 0;
        _cleanFirstTryCount = 0;
        _completedCount = 0;
        _exitedEarly = false;
        return DictationStartStarted(_batch);
      },
      onErr: DictationStartFailed.new,
    );
  }

  /// Persists the active sentence outcome atomically with a stable per-attempt
  /// ID retained across retries of the same sentence.
  Future<DictationAttemptOutcome> completeCurrentSentence({
    required bool wasCorrect,
    required int elapsedMs,
    Future<void> Function()? beforeRecord,
  }) async {
    if (_disposed ||
        _isCompleting ||
        _stage != DictationSessionStage.zen ||
        _itemIndex >= _batch.length) {
      return const DictationAttemptIgnored();
    }
    _isCompleting = true;
    final sessionGen = _sessionGeneration;
    final contextGen = _contextGeneration;
    final capturedIndex = _itemIndex;
    final item = _batch[capturedIndex];
    final sessionLanguage = _sessionLanguage;
    final sessionLibraryId = _sessionLibraryId;
    try {
      await beforeRecord?.call();
      if (_disposed ||
          _stage != DictationSessionStage.zen ||
          sessionGen != _sessionGeneration ||
          contextGen != _contextGeneration ||
          capturedIndex != _itemIndex) {
        return const DictationAttemptIgnored();
      }
      final scheduler = readScheduler();
      final pendingCheckItem = _pendingAttempt?.item ?? item;
      if (!_matchesSessionContext(sessionLanguage, sessionLibraryId) ||
          pendingCheckItem.languageCode != sessionLanguage) {
        return const DictationAttemptFailed(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: '当前学习语库已切换，本次听写记录未写入',
          ),
        );
      }
      final pending = _pendingAttempt ??= _PendingDictationAttempt(
        attemptId: _nextAttemptId(),
        item: item,
        wasCorrect: wasCorrect,
        elapsedMs: elapsedMs < 0 ? 0 : elapsedMs,
      );
      final result = await scheduler.recordAttempt(
        item: pending.item,
        wasCorrect: pending.wasCorrect,
        elapsedMs: pending.elapsedMs,
        attemptId: pending.attemptId,
      );
      if (_disposed ||
          _stage != DictationSessionStage.zen ||
          sessionGen != _sessionGeneration ||
          contextGen != _contextGeneration ||
          capturedIndex != _itemIndex ||
          !_matchesSessionContext(sessionLanguage, sessionLibraryId)) {
        return const DictationAttemptIgnored();
      }
      final error = result.errorOrNull;
      if (error != null) {
        return DictationAttemptFailed(error);
      }

      _pendingAttempt = null;
      if (pending.wasCorrect) {
        _cleanFirstTryCount++;
      }
      _completedCount++;

      if (_itemIndex + 1 >= _batch.length) {
        _invalidateGuards();
        _exitedEarly = false;
        _stage = DictationSessionStage.summary;
        return DictationAttemptAdvanced(
          nextItemIndex: _itemIndex,
          enteredSummary: true,
        );
      }

      _itemIndex++;
      return DictationAttemptAdvanced(
        nextItemIndex: _itemIndex,
        enteredSummary: false,
      );
    } finally {
      if (_sessionGeneration == sessionGen) {
        _isCompleting = false;
      }
    }
  }

  /// Saves a missed word strictly into the session's bound language/library,
  /// refusing cross-library writes and dropping late switch/exit completions.
  Future<DictationSaveMissedOutcome> saveMissedWord(String word) async {
    final normalized = word.trim();
    if (_disposed ||
        normalized.isEmpty ||
        _stage != DictationSessionStage.summary) {
      return const DictationSaveMissedIgnored();
    }
    final sessionLanguage = _sessionLanguage;
    final sessionLibraryId = _sessionLibraryId;
    final scheduler = readScheduler();
    if (sessionLanguage == null ||
        !_batchMatchesSession(sessionLanguage) ||
        !_matchesSessionContext(sessionLanguage, sessionLibraryId)) {
      return const DictationSaveMissedFailed(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '当前学习语库已切换，未将原会话错词收入闪卡',
        ),
      );
    }
    final saveGen = _saveMissedGeneration;
    final sessionGen = _sessionGeneration;
    final result = await scheduler.saveMissedWordsToFlashcards(
      languageCode: sessionLanguage,
      words: <String>[normalized],
    );
    if (_disposed ||
        saveGen != _saveMissedGeneration ||
        sessionGen != _sessionGeneration ||
        _stage != DictationSessionStage.summary ||
        _sessionLanguage != sessionLanguage ||
        _sessionLibraryId != sessionLibraryId ||
        !_matchesSessionContext(sessionLanguage, sessionLibraryId)) {
      return const DictationSaveMissedIgnored();
    }
    return result.fold(
      onOk: (_) => DictationSaveMissedSaved(normalized),
      onErr: DictationSaveMissedFailed.new,
    );
  }

  /// Exits active Zen mode. Returns `true` if transitioned to early-exit
  /// summary, or `false` if reset to entry.
  bool exitZenMode() {
    _invalidateGuards();
    if (_stage == DictationSessionStage.zen && _batch.isNotEmpty) {
      _exitedEarly = true;
      _stage = DictationSessionStage.summary;
      return true;
    }
    returnToEntry();
    return false;
  }

  /// Resets the session back to entry and clears bound session ownership.
  void returnToEntry() {
    _invalidateGuards(clearSession: true);
    _stage = DictationSessionStage.entry;
    _exitedEarly = false;
  }

  /// Invalidates all pending operations when the owning view is disposed.
  void dispose() {
    _disposed = true;
    _invalidateGuards();
  }
}
