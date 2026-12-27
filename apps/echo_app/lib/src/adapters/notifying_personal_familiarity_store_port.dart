import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';

/// Composition-root decorator around [PersonalFamiliarityStorePort] that bumps
/// the reactive familiarity revision counter immediately after any committed
/// write (`upsertFamiliarity` / `deleteFamiliarity`), ensuring Q4 automatic
/// pre-analysis cancellation and cache-fingerprint isolation (ADR-0010).
final class NotifyingPersonalFamiliarityStorePort
    implements PersonalFamiliarityStorePort {
  NotifyingPersonalFamiliarityStorePort({
    required PersonalFamiliarityStorePort delegate,
    required void Function() onMutated,
  })  : _delegate = delegate,
        _onMutated = onMutated;

  final PersonalFamiliarityStorePort _delegate;
  final void Function() _onMutated;

  @override
  Future<Result<PersonalFamiliarityRecord?, EchoError>> getFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  ) =>
      _delegate.getFamiliarity(libraryId, lemma);

  @override
  Future<Result<Map<String, PersonalFamiliarityState>, EchoError>>
      getFamiliarityMap(
    StudyLibraryId libraryId,
    Iterable<String> lemmas,
  ) =>
      _delegate.getFamiliarityMap(libraryId, lemmas);

  @override
  Future<Result<List<PersonalFamiliarityRecord>, EchoError>> listFamiliarities(
    StudyLibraryId libraryId, {
    PersonalFamiliarityState? state,
  }) =>
      _delegate.listFamiliarities(libraryId, state: state);

  @override
  Future<Result<void, EchoError>> upsertFamiliarity(
    StudyLibraryId libraryId,
    PersonalFamiliarityRecord record,
  ) async {
    final res = await _delegate.upsertFamiliarity(libraryId, record);
    if (res.isOk) {
      _onMutated();
    }
    return res;
  }

  @override
  Future<Result<void, EchoError>> deleteFamiliarity(
    StudyLibraryId libraryId,
    String lemma,
  ) async {
    final res = await _delegate.deleteFamiliarity(libraryId, lemma);
    if (res.isOk) {
      _onMutated();
    }
    return res;
  }
}
