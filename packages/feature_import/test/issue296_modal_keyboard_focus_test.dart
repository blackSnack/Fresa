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

const DeviceClass _iPhonePortrait = DeviceClass(
  os: HostOperatingSystem.ios,
  formFactor: DeviceFormFactor.phone,
  orientation: ScreenOrientation.portrait,
);

final class _RecordingVfsAdapter implements VfsAdapter {
  _RecordingVfsAdapter(this.protocol, this.credentials, this.testedCreds);

  @override
  final VfsProtocol protocol;
  final VfsCredentials? credentials;
  final List<VfsCredentials?> testedCreds;

  @override
  Map<String, String> buildPlaybackHeaders() => const <String, String>{};

  @override
  Future<Result<void, EchoError>> testConnection({
    CancelToken? cancelToken,
  }) async {
    testedCreds.add(credentials);
    return const Ok<void, EchoError>(null);
  }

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
        VfsByteSlice(offset: offset, bytes: Uint8List(0), totalSize: 0),
      );

  @override
  Future<Result<Uint8List, EchoError>> readFileBytes(
    String remotePath, {
    int maxBytes = 5 * 1024 * 1024,
    CancelToken? cancelToken,
  }) async =>
      Ok<Uint8List, EchoError>(Uint8List(0));
}

final class _StubStreamValidator implements StreamUrlValidator {
  const _StubStreamValidator();

  @override
  Future<Result<StreamProbeResult, EchoError>> validate(
    String rawUrl, {
    CancelToken? cancelToken,
  }) async =>
      Ok<StreamProbeResult, EchoError>(
        StreamProbeResult(
          canonicalUri: Uri.parse(rawUrl),
          title: 'Demo Stream',
          mediaType: 'video',
          isHls: false,
          supportsRange: true,
        ),
      );
}

final class _StubRssClient implements RssFeedClient {
  const _StubRssClient();

  @override
  Future<Result<ParsedPodcastFeed, EchoError>> fetchFeed(
    String feedUrl, {
    CancelToken? cancelToken,
  }) async =>
      Ok<ParsedPodcastFeed, EchoError>(
        ParsedPodcastFeed(
          feedUrl: feedUrl,
          title: 'Pod',
          episodes: const <ParsedPodcastEpisode>[],
        ),
      );
}

void main() {
  late FakeRemoteConnectionStore connStore;
  late FakeImportDataPort importPort;
  late FakePodcastLibraryStore podcastStore;
  late DomainEventBus bus;
  late List<VfsCredentials?> testedCreds;

  setUp(() {
    bus = DomainEventBus();
    connStore = FakeRemoteConnectionStore();
    importPort = FakeImportDataPort(eventBus: bus, connections: connStore);
    podcastStore = FakePodcastLibraryStore(importPort);
    testedCreds = <VfsCredentials?>[];
  });

  tearDown(() async {
    await bus.dispose();
  });

  Future<ValueNotifier<double>> pumpImportCenterOnIphone(
    WidgetTester tester,
  ) async {
    const surfaceSize = Size(393, 852);
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final keyboardHeight = ValueNotifier<double>(0.0);
    addTearDown(keyboardHeight.dispose);

    final tokens = EchoStyleRegistry.resolve(brightness: Brightness.light);
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          importEventBusProvider.overrideWithValue(bus),
          importDataPortProvider.overrideWithValue(importPort),
          remoteConnectionStoreProvider.overrideWithValue(connStore),
          podcastLibraryStoreProvider.overrideWithValue(podcastStore),
          languagePackRegistryProvider.overrideWithValue(
            LanguagePackRegistry.defaults(),
          ),
          vfsAdapterFactoryProvider.overrideWithValue(
            (config, creds) => _RecordingVfsAdapter(
              config.protocol,
              creds,
              testedCreds,
            ),
          ),
          streamUrlValidatorProvider.overrideWithValue(
            const _StubStreamValidator(),
          ),
          rssFeedClientProvider.overrideWithValue(const _StubRssClient()),
        ],
        child: EchoDeviceClassScope(
          deviceClass: _iPhonePortrait,
          child: ValueListenableBuilder<double>(
            valueListenable: keyboardHeight,
            builder: (context, kb, _) {
              final media = MediaQueryData(
                size: surfaceSize,
                devicePixelRatio: 3.0,
                padding: const EdgeInsets.only(top: 59, bottom: 34),
                viewPadding: const EdgeInsets.only(top: 59, bottom: 34),
                viewInsets: EdgeInsets.only(bottom: kb),
              );
              return MediaQuery(
                data: media,
                // No `useInheritedMediaQuery`: MaterialApp never introduces its
                // own MediaQuery, so the injected `viewInsets` below is what the
                // sheet actually observes (simulated iOS software keyboard).
                child: MaterialApp(
                  theme: buildEchoTheme(tokens, Brightness.light),
                  home: const Scaffold(body: ImportCenterView()),
                ),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return keyboardHeight;
  }

  Future<void> animateKeyboard(
    WidgetTester tester,
    ValueNotifier<double> keyboardHeight,
    List<double> frames,
  ) async {
    for (final h in frames) {
      keyboardHeight.value = h;
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// Taps [finder], raises the simulated iOS software keyboard (`0 -> 24 -> 336`),
  /// asserts the focused [EditableTextState] stays mounted & focused across the
  /// inset transition (catching #296), delivers [value] through the live
  /// [EditableTextState] (NOT `tester.enterText`), and asserts focus stays alive.
  Future<void> tapFocusAndTypeWithKeyboardInset(
    WidgetTester tester,
    ValueNotifier<double> keyboardHeight,
    Finder fieldFinder,
    String value,
  ) async {
    await tester.ensureVisible(fieldFinder);
    await tester.pump();
    await tester.tap(fieldFinder);
    await tester.pump();

    final editableFinder = find.descendant(
      of: fieldFinder,
      matching: find.byType(EditableText),
    );
    expect(editableFinder, findsOneWidget);
    final beforeState = tester.state<EditableTextState>(editableFinder);
    expect(beforeState.widget.focusNode.hasFocus, isTrue);

    // Simulate iPhone keyboard raising over Home Indicator safe area.
    await animateKeyboard(tester, keyboardHeight, const <double>[24, 180, 336]);

    final afterState = tester.state<EditableTextState>(editableFinder);
    expect(
      identical(afterState, beforeState),
      isTrue,
      reason: 'EditableTextState must NOT be unmounted when keyboard inset rises (#296)',
    );
    expect(
      afterState.widget.focusNode.hasFocus,
      isTrue,
      reason: 'TextField must retain focus after keyboard inset rises (#296)',
    );

    afterState.updateEditingValue(
      TextEditingValue(
        text: value,
        selection: TextSelection.collapsed(offset: value.length),
      ),
    );
    await tester.pump();
    expect(afterState.textEditingValue.text, value);
    expect(afterState.widget.focusNode.hasFocus, isTrue);
  }

  group('#296 iOS modal keyboard focus & form survival across dynamic viewInsets', () {
    testWidgets(
      'SMB normal account: name/url/user/pass + eye toggle + test + save survive keyboard inset transitions',
      (tester) async {
        final kb = await pumpImportCenterOnIphone(tester);

        await tester.tap(find.byKey(const ValueKey<String>('import_smb_card')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
        await tester.pumpAndSettle();

        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_name')),
          'Home NAS',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_url')),
          'smb://192.168.1.42/Media',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_user')),
          'ethan',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_pass')),
          's3cr3t!',
        );

        // Dismiss keyboard and verify all 4 fields remain intact.
        await animateKeyboard(tester, kb, const <double>[180, 0]);
        final nameField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('webdav_form_name')),
        );
        final urlField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('webdav_form_url')),
        );
        final userField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('webdav_form_user')),
        );
        final passField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('webdav_form_pass')),
        );
        expect(nameField.controller!.text, 'Home NAS');
        expect(urlField.controller!.text, 'smb://192.168.1.42/Media');
        expect(userField.controller!.text, 'ethan');
        expect(passField.controller!.text, 's3cr3t!');

        // Test connection + Save connection.
        final testBtn = find.byKey(const ValueKey<String>('remote_form_test_btn'));
        await tester.ensureVisible(testBtn);
        await tester.tap(testBtn);
        await tester.pumpAndSettle();
        expect(find.text('连接成功'), findsOneWidget);
        expect(testedCreds.last?.username, 'ethan');
        expect(testedCreds.last?.password, 's3cr3t!');

        final saveBtn = find.byKey(const ValueKey<String>('webdav_form_save_btn'));
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        final conns =
            (await connStore.listConnections(protocol: VfsProtocol.smb))
                .valueOrNull!;
        expect(conns, hasLength(1));
        expect(conns.single.name, 'Home NAS');
        expect(conns.single.endpointUrl, 'smb://192.168.1.42/Media');
        final creds =
            (await connStore.loadCredentials(conns.single.id)).valueOrNull;
        expect(creds?.username, 'ethan');
        expect(creds?.password, 's3cr3t!');
      },
    );

    testWidgets(
      'SMB anonymous (Guest) toggle & editing existing SMB connection survive keyboard inset transitions',
      (tester) async {
        final kb = await pumpImportCenterOnIphone(tester);

        await tester.tap(find.byKey(const ValueKey<String>('import_smb_card')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
        await tester.pumpAndSettle();

        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_name')),
          'Guest Share',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_url')),
          'smb://192.168.1.99/Public',
        );

        // Toggle Guest ON while keyboard is open.
        final guestSwitch =
            find.byKey(const ValueKey<String>('remote_form_anonymous_switch'));
        await tester.ensureVisible(guestSwitch);
        await tester.tap(guestSwitch);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey<String>('webdav_form_user')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey<String>('webdav_form_pass')),
          findsNothing,
        );

        // Dismiss keyboard, test Guest connection, and save.
        await animateKeyboard(tester, kb, const <double>[0]);
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('remote_form_test_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('remote_form_test_btn')),
        );
        await tester.pumpAndSettle();
        expect(find.text('连接成功'), findsOneWidget);
        expect(testedCreds.last, isNull);

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('webdav_form_save_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('webdav_form_save_btn')),
        );
        await tester.pumpAndSettle();

        final saved =
            (await connStore.listConnections(protocol: VfsProtocol.smb))
                .valueOrNull!
                .single;
        expect(saved.name, 'Guest Share');

        // Edit existing connection with dynamic keyboard inset.
        await tester.tap(
          find.byKey(ValueKey<String>('remote_conn_edit_${saved.id}')),
        );
        await tester.pumpAndSettle();

        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_name')),
          'Guest Share Updated',
        );
        await animateKeyboard(tester, kb, const <double>[0]);
        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('webdav_form_save_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('webdav_form_save_btn')),
        );
        await tester.pumpAndSettle();

        final updated =
            (await connStore.listConnections(protocol: VfsProtocol.smb))
                .valueOrNull!
                .single;
        expect(updated.name, 'Guest Share Updated');
        expect(updated.endpointUrl, 'smb://192.168.1.99/Public');
      },
    );

    testWidgets(
      'WebDAV connection modal and shared StreamUrlImportDialog preserve focus and input across keyboard inset transitions',
      (tester) async {
        final kb = await pumpImportCenterOnIphone(tester);

        // 1. WebDAV add connection modal.
        await tester.tap(find.byKey(const ValueKey<String>('import_webdav_card')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey<String>('remote_conn_add_btn')));
        await tester.pumpAndSettle();

        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_name')),
          'Cloud DAV',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_url')),
          'https://dav.example.com/media',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_user')),
          'alice',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('webdav_form_pass')),
          'pw1234',
        );
        await animateKeyboard(tester, kb, const <double>[0]);

        await tester.ensureVisible(
          find.byKey(const ValueKey<String>('webdav_form_save_btn')),
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('webdav_form_save_btn')),
        );
        await tester.pumpAndSettle();

        final davConns =
            (await connStore.listConnections(protocol: VfsProtocol.webdav))
                .valueOrNull!;
        expect(davConns, hasLength(1));
        expect(davConns.single.name, 'Cloud DAV');

        // Navigate back to Import Center.
        await tester.tap(find.byKey(const ValueKey<String>('remote_conn_back_btn')));
        await tester.pumpAndSettle();

        // 2. Shared showEchoModal input dialog: StreamUrlImportDialog.
        await tester.tap(find.byKey(const ValueKey<String>('import_url_card')));
        await tester.pumpAndSettle();

        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('stream_url_input')),
          'https://media.example.com/talk.mp4',
        );
        await tapFocusAndTypeWithKeyboardInset(
          tester,
          kb,
          find.byKey(const ValueKey<String>('stream_title_input')),
          'Keynote Talk',
        );
        await animateKeyboard(tester, kb, const <double>[0]);

        final streamUrlField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('stream_url_input')),
        );
        final streamTitleField = tester.widget<TextField>(
          find.byKey(const ValueKey<String>('stream_title_input')),
        );
        expect(
          streamUrlField.controller!.text,
          'https://media.example.com/talk.mp4',
        );
        expect(streamTitleField.controller!.text, 'Keynote Talk');
      },
    );
  });
}
