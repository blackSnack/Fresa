import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:riverpod/riverpod.dart';
import 'package:test/test.dart';

void main() {
  group('engine_library port placeholders', () {
    test('every port provider throws UnboundPortError when not overridden', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final providers = <Provider<Object>>[
        globalStoragePortProvider,
        studyLibraryLifecyclePortProvider,
        mediaLibraryPortProvider,
        containerAndGroupPortProvider,
        learningRecordPortProvider,
        assetLedgerPortProvider,
        smartDeletePortProvider,
        personalFamiliarityStorePortProvider,
        cueGlossCachePortProvider,
      ];

      for (final provider in providers) {
        expect(
          () => container.read(provider),
          throwsA(isA<UnboundPortError>()),
        );
      }
    });
  });
}
