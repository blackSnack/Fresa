import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_library/engine_library.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_library_ports.dart';

void main() {
  group('SmartDeleteDataPort contract (#13)', () {
    test('keepLearningRecords preserves CAS blob & emits MediaDetachedEvent',
        () async {
      final bus = DomainEventBus();
      addTearDown(bus.dispose);
      final cas = FakeCasAssetStore()
        ..seed('hash_m1', Uint8List.fromList(<int>[1, 2, 3, 4]));
      final port = FakeSmartDeletePort(
        eventBus: bus,
        casStore: cas,
        impacts: const <String, SmartDeleteImpact>{
          'media-b1': SmartDeleteImpact(
            clipCount: 1,
            flashcardCount: 2,
            dictationCount: 1,
          ),
        },
        blobHashesByTarget: const <String, List<String>>{
          'media-b1': <String>['hash_m1'],
        },
      );

      final events = <MediaDetachedEvent>[];
      final sub = bus.on<MediaDetachedEvent>().listen(events.add);

      final impact = (await port.inspectMediaReferences('media-b1')).valueOrNull!;
      expect(impact.hasLearningRecords, isTrue);

      final res = await port.deleteMedia(
        mediaId: 'media-b1',
        mode: SmartDeleteMode.keepLearningRecords,
      );
      await pumpEventQueue();
      await sub.cancel();

      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.detachedClipCount, 1);
      expect(res.valueOrNull!.releasedBlobCount, 0);
      expect((await cas.readBytes('hash_m1')).valueOrNull, isNotNull);
      expect(events.single.keptLearningRecords, isTrue);
    });

    test('deleteWithRecords releases CAS ref and purges records cleanly',
        () async {
      final bus = DomainEventBus();
      addTearDown(bus.dispose);
      final cas = FakeCasAssetStore()
        ..seed('hash_m2', Uint8List.fromList(<int>[5, 6, 7, 8]));
      final port = FakeSmartDeletePort(
        eventBus: bus,
        casStore: cas,
        impacts: const <String, SmartDeleteImpact>{
          'media-b2': SmartDeleteImpact(
            clipCount: 1,
            flashcardCount: 2,
            dictationCount: 1,
          ),
        },
        blobHashesByTarget: const <String, List<String>>{
          'media-b2': <String>['hash_m2'],
        },
      );

      final res = await port.deleteMedia(
        mediaId: 'media-b2',
        mode: SmartDeleteMode.deleteWithRecords,
      );
      expect(res.isOk, isTrue);
      expect(res.valueOrNull!.deletedClipCount, 1);
      expect(res.valueOrNull!.deletedFlashcardCount, 2);
      expect(res.valueOrNull!.releasedBlobCount, 1);
      expect((await cas.readBytes('hash_m2')).valueOrNull, isNull);
    });
  });

  group('SmartDeleteDialog UI', () {
    testWidgets(
        'Case B defaults to primary keep-records option & red purge option',
        (tester) async {
      SmartDeleteMode? selectedMode;

      await tester.pumpWidget(
        EchoDeviceClassScope(
          deviceClass: const DeviceClass(
            os: HostOperatingSystem.windows,
            formFactor: DeviceFormFactor.desktop,
            orientation: ScreenOrientation.landscape,
          ),
          child: MaterialApp(
            theme: ThemeData.light().copyWith(
              extensions: <ThemeExtension<dynamic>>[
                EchoStyleRegistry.cobaltLight,
              ],
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    key: const ValueKey<String>('open_dialog_btn'),
                    onPressed: () async {
                      selectedMode = await showSmartDeleteDialog(
                        context,
                        title: 'Sprite Fright',
                        impact: const SmartDeleteImpactVm(
                          clipCount: 2,
                          flashcardCount: 3,
                          dictationCount: 2,
                        ),
                      );
                    },
                    child: const Text('Delete'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey<String>('open_dialog_btn')));
      await tester.pumpAndSettle();

      expect(find.text('从资料库移除'), findsOneWidget);
      expect(find.text('仅从当前学习语库移除，不会删除设备上的原文件'), findsOneWidget);
      expect(find.text('仅移除原资源，保留学习记录'), findsOneWidget);
      expect(find.text('同时删除关联学习记录'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey<String>('smart_delete_keep_btn')));
      await tester.pumpAndSettle();
      expect(selectedMode, SmartDeleteMode.keepLearningRecords);

      await tester.tap(find.byKey(const ValueKey<String>('open_dialog_btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey<String>('smart_delete_purge_btn')));
      await tester.pumpAndSettle();
      expect(selectedMode, SmartDeleteMode.deleteWithRecords);
    });
  });
}
