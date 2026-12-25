import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:feature_import/feature_import.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_import_ports.dart';

final class _FakeVfsAdapter implements VfsAdapter {
  @override
  VfsProtocol get protocol => VfsProtocol.smb;

  @override
  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    CancelToken? cancelToken,
  }) async =>
      const Ok<List<VfsEntry>, EchoError>(<VfsEntry>[]);

  @override
  Future<Result<VfsByteSlice, EchoError>> readRange(
    String remotePath, {
    required int offset,
    required int length,
    CancelToken? cancelToken,
  }) async =>
      Ok<VfsByteSlice, EchoError>(
        VfsByteSlice(offset: offset, bytes: Uint8List(0)),
      );

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Ok<Uint8List, EchoError>(Uint8List(0));

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async =>
      const Ok<void, EchoError>(null);

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};
}

void main() {
  testWidgets(
      'NewSeriesConfirmView appends deduplicated episodes to an existing series',
      (tester) async {
    final port = FakeImportDataPort()
      ..seedContainer(id: 's-1', kind: 'series', title: 'Existing Show')
      ..seedEpisode(
        id: 'ep-1',
        containerId: 's-1',
        mediaType: 'video',
        sourceScheme: 'local',
        sourceUri: '/videos/Ep1.mp4',
        title: 'Ep1',
        episodeOrder: 1,
      );

    AppendEpisodesResultVm? appendedResult;
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          importDataPortProvider.overrideWithValue(port),
          languagePackRegistryProvider.overrideWithValue(
            LanguagePackRegistry.defaults(),
          ),
        ],
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: NewSeriesConfirmView(
              initialTitle: 'New Name',
              initialEpisodes: const <SeriesEpisodeDraftVm>[
                SeriesEpisodeDraftVm(
                  filePath: '/videos/Ep1.mp4',
                  title: 'Ep1',
                  mediaType: 'video',
                ),
                SeriesEpisodeDraftVm(
                  filePath: '/videos/Ep2.mp4',
                  title: 'Ep2',
                  mediaType: 'video',
                ),
              ],
              onCancel: () {},
              onCreated: (_) {},
              onAppended: (_, __, res) => appendedResult = res,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('series_mode_append_btn')));
    await tester.pumpAndSettle();
    expect(find.text('预计新增 1 集，自动去重跳过 1 集'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey<String>('series_confirm_btn')));
    await tester.pumpAndSettle();
    expect(appendedResult?.addedCount, 1);
    expect(appendedResult?.skippedDuplicateCount, 1);
  });

  testWidgets(
      'RemoteBrowserView exposes connection switcher dropdown when multiple connections share protocol',
      (tester) async {
    final port = FakeImportDataPort();
    final connStore = FakeRemoteConnectionStore();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final connA = VfsConnectionConfig(
      id: 'c-1',
      name: '客厅 SMB',
      protocol: VfsProtocol.smb,
      endpointUrl: 'smb://192.168.1.2/media',
      updatedAt: now,
    );
    final connB = VfsConnectionConfig(
      id: 'c-2',
      name: '书房 SMB',
      protocol: VfsProtocol.smb,
      endpointUrl: 'smb://192.168.1.3/videos',
      updatedAt: now,
    );
    connStore
      ..seed(connA)
      ..seed(connB);
    VfsConnectionConfig? switchedTo;
    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);

    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          importDataPortProvider.overrideWithValue(port),
          remoteConnectionStoreProvider.overrideWithValue(connStore),
          remoteConnectionsProvider(VfsProtocol.smb).overrideWith(
            (ref) async => <VfsConnectionConfig>[connA, connB],
          ),
          vfsAdapterFactoryProvider.overrideWithValue((_, __) => _FakeVfsAdapter()),
        ],
        child: MaterialApp(
          theme: buildEchoTheme(tokens, Brightness.light),
          home: Scaffold(
            body: RemoteBrowserView(
              connection: connA,
              onBack: () {},
              onSwitchConnection: (next) => switchedTo = next,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester
        .tap(find.byKey(const ValueKey<String>('remote_browser_conn_switcher')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书房 SMB').last);
    await tester.pumpAndSettle();
    expect(switchedTo?.id, 'c-2');
  });
}
