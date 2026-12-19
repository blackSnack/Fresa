// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Echo Speak';

  @override
  String get tabLibrary => 'Library';

  @override
  String get tabDictation => 'Dictation';

  @override
  String get tabFlashcards => 'Flashcards';

  @override
  String get tabImport => 'Import';

  @override
  String get tabProfile => 'Me';

  @override
  String get currentLanguageLevel => 'English · B1 Intermediate';

  @override
  String get librarySubtitle =>
      'Unified media library · Auto-detects language from primary subtitle';

  @override
  String get dictationSubtitle =>
      'Minimalist breathing dictation · Stage 1 placeholder';

  @override
  String get flashcardsSubtitle =>
      'FSRS spaced-repetition flashcards · Stage 1 placeholder';

  @override
  String get importSubtitle =>
      'Local media & virtual series import · Stage 1 placeholder';

  @override
  String get profileSubtitle =>
      'Language levels, appearance & diagnostics · Stage 1 placeholder';

  @override
  String get themeToggleLabel => 'Toggle Light/Dark';
}
