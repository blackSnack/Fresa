import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';

/// Composition-root router dispatching manual dictionary lookups strictly to
/// the adapter bound for `studyLanguage` when registered in
/// [LanguagePackRegistry], failing explicitly with
/// [EchoErrorCode.resourceUnavailable] and zero fallback to English.
///
/// Kept free of any `adapter_*` package import to preserve the strict
/// layer boundary in AGENTS.md §2.1.
final class LanguageRoutingDictionaryPort implements DictionaryPort {
  LanguageRoutingDictionaryPort({
    required this.registry,
    required Map<StudyLibraryId, DictionaryPort> adaptersByLanguage,
  }) : _adaptersByLanguage =
            Map<StudyLibraryId, DictionaryPort>.unmodifiable(
          adaptersByLanguage,
        );

  final LanguagePackRegistry registry;
  final Map<StudyLibraryId, DictionaryPort> _adaptersByLanguage;

  DictionaryPort? _resolveAdapter(StudyLibraryId studyLanguage) {
    if (registry.byCode(studyLanguage.value) == null) {
      return null;
    }
    return _adaptersByLanguage[studyLanguage];
  }

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) {
    if (registry.byCode(studyLanguage.value) == null) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '语言包 "${studyLanguage.value}" 未注册，离线词典不可用',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    final adapter = _resolveAdapter(studyLanguage);
    if (adapter == null) {
      return Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    return adapter.normalizeLemma(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
    );
  }

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async {
    if (registry.byCode(studyLanguage.value) == null) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '语言包 "${studyLanguage.value}" 未注册，离线词典不可用',
          cause: ResourceUnavailableReason.unsupportedLanguage,
        ),
      );
    }
    final adapter = _adaptersByLanguage[studyLanguage];
    if (adapter == null) {
      return Err<DictionaryEntryDetail?, EchoError>(
        EchoError(
          code: EchoErrorCode.resourceUnavailable,
          message: '当前学习语种 "${studyLanguage.value}" 离线词典暂不可用',
          cause: ResourceUnavailableReason.packMissing,
        ),
      );
    }
    return adapter.lookupWord(
      studyLanguage: studyLanguage,
      surfaceWord: surfaceWord,
      glossLanguage: glossLanguage,
    );
  }
}
