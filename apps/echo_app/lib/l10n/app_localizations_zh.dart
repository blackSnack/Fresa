// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'Echo Speak';

  @override
  String get tabLibrary => '资料库';

  @override
  String get tabDictation => '听写';

  @override
  String get tabFlashcards => '闪卡';

  @override
  String get tabImport => '导入';

  @override
  String get tabProfile => '我的';

  @override
  String get currentLanguageLevel => '英语 · B1 中级';

  @override
  String get librarySubtitle => '统一影音库 · 自动随主字幕切换学习语种';

  @override
  String get dictationSubtitle => '极简呼吸听写入口 · Stage 1 占位视图';

  @override
  String get flashcardsSubtitle => 'FSRS 间隔重复闪卡 · Stage 1 占位视图';

  @override
  String get importSubtitle => '本地导入与虚拟剧集 · Stage 1 占位视图';

  @override
  String get profileSubtitle => '语言等级、外观与诊断 · Stage 1 占位视图';

  @override
  String get themeToggleLabel => '切换浅色/深色';
}
