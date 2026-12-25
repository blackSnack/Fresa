import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';
import 'package:test/test.dart';

void main() {
  late Directory tempDir;
  late SqliteStorageBundle bundle;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('echo_multi_lib_146_');
    bundle = SqliteStorageBundle.open(rootDir: tempDir);
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.en);
    await bundle.lifecycle.openAndVerifyLibrary(StudyLibraryId.es);
  });

  tearDown(() async {
    await bundle.closeAll();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
      'same film imported into en and es keeps playback progress and custom groups independent (#146 AC2)',
      () async {
    const sharedPath = '/media/shared/cosmos.mp4';
    final enItem = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.en,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Cosmos EN',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: sharedPath,
        durationMs: 120000,
      ),
    ))
        .valueOrNull!;
    final esItem = (await bundle.mediaLibrary.importMediaItem(
      StudyLibraryId.es,
      const NewMediaItemRequest(
        mediaType: 'video',
        title: 'Cosmos ES',
        sourceScheme: MediaSourceScheme.local,
        sourceUri: sharedPath,
        durationMs: 120000,
      ),
    ))
        .valueOrNull!;

    // Non-reusable independent IDs across libraries.
    expect(enItem.id, isNot(esItem.id));

    // Playback progress updates stay strictly isolated per library.
    expect(
      (await bundle.mediaLibrary.updatePlaybackPosition(
        StudyLibraryId.en,
        enItem.id,
        45000,
      ))
          .isOk,
      isTrue,
    );
    expect(
      (await bundle.mediaLibrary.getMediaItem(StudyLibraryId.en, enItem.id))
          .valueOrNull!
          .lastPositionMs,
      45000,
    );
    expect(
      (await bundle.mediaLibrary.getMediaItem(StudyLibraryId.es, esItem.id))
          .valueOrNull!
          .lastPositionMs,
      0,
    );

    // Identical custom group names are allowed across libraries and stay isolated.
    final enGroup = (await bundle.containerAndGroup.createCustomGroup(
      StudyLibraryId.en,
      '精听精选',
    ))
        .valueOrNull!;
    final esGroup = (await bundle.containerAndGroup.createCustomGroup(
      StudyLibraryId.es,
      '精听精选',
    ))
        .valueOrNull!;
    expect(enGroup.id, isNot(esGroup.id));

    expect(
      (await bundle.containerAndGroup.assignToCustomGroup(
        StudyLibraryId.en,
        groupId: enGroup.id,
        memberKind: GroupMemberKind.mediaItem,
        memberId: enItem.id,
      ))
          .isOk,
      isTrue,
    );

    final enFiltered = (await bundle.mediaLibrary.listLibraryEntries(
      StudyLibraryId.en,
      customGroupId: enGroup.id,
    ))
        .valueOrNull!;
    final esFiltered = (await bundle.mediaLibrary.listLibraryEntries(
      StudyLibraryId.es,
      customGroupId: esGroup.id,
    ))
        .valueOrNull!;
    expect(enFiltered.map((e) => e.id).toList(), <String>[enItem.id]);
    expect(esFiltered, isEmpty);
  });

  test(
      'same library allows series and podcast with identical title while blocking same-kind duplicates (D27)',
      () async {
    final seriesRes = await bundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.series,
      title: 'Morning Show',
    );
    final podcastRes = await bundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.podcast,
      title: 'Morning Show',
    );
    expect(seriesRes.isOk, isTrue);
    expect(podcastRes.isOk, isTrue);

    final dupSeries = await bundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.series,
      title: 'Morning Show',
    );
    final dupPodcast = await bundle.containerAndGroup.createContainer(
      StudyLibraryId.en,
      kind: MediaContainerKind.podcast,
      title: 'Morning Show',
    );
    expect(dupSeries.isErr, isTrue);
    expect(dupPodcast.isErr, isTrue);
  });
}
