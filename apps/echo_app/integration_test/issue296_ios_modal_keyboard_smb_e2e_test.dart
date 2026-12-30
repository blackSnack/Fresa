import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:adapter_sources/adapter_sources.dart';
import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/src/device_identity_source.dart';
import 'package:echo_app/src/echo_app.dart';
import 'package:echo_app/src/providers.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:feature_import/feature_import.dart';
import 'package:feature_library/feature_library.dart';
import 'package:feature_player/feature_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

/// Real iOS Simulator interactive E2E test verifying BOTH:
/// 1. #296 (P0): Real touch + REAL iOS software keyboard (`viewInsets.bottom > 100`,
///    WITHOUT mocking `testTextInput` / `tester.enterText`) across:
///    - SMB normal account (name / URL / username / password / test / save)
///    - SMB anonymous (Guest) toggle & save
///    - SMB edit existing connection
///    - WebDAV add connection
///    - Shared `showEchoModal` input dialog (`StreamUrlImportDialog`)
/// 2. #263: Real user-entry subtitle auto-alignment over isolated SMB fixture
///    AND local file, multi-track audio switching (Track 1 music-only ->
///    Track 2 English DD5.1 + BGM), Primary & Secondary tracks, onset-anchored
///    accuracy (including realistic TV reading hold), and live playback
///    verification confirming displayed subtitles match spoken timestamps.
const String _multiTrackMkvUrl = String.fromEnvironment('ECHO_TEST_MULTITRACK_MKV_URL');
const String _shotBaseUrl = String.fromEnvironment('ECHO_SIM_SHOT_BASE_URL');

const List<({int startMs, int endMs, String en, String zh})> _groundTruthCues =
    <({int startMs, int endMs, String en, String zh})>[
  (
    startMs: 3000,
    endMs: 5500,
    en: 'Welcome back to the morning language practice session.',
    zh: '欢迎回到早间语言精听练习。',
  ),
  (
    startMs: 7800,
    endMs: 10400,
    en: 'Today we are checking subtitle synchronization over the network.',
    zh: '今天我们在网络环境下验证字幕自动对齐。',
  ),
  (
    startMs: 17900,
    endMs: 20500,
    en: 'Every sentence should lock cleanly onto the spoken audio track.',
    zh: '每一句字幕都应该精准锁定在人声音轨上。',
  ),
  (
    startMs: 22600,
    endMs: 25100,
    en: 'Even when the video uses Dolby Digital five point one audio.',
    zh: '即使视频使用的是杜比五点一多声道音轨。',
  ),
  (
    startMs: 34800,
    endMs: 37400,
    en: 'Aperiodic dialogue pauses let the aligner lock onto one unique peak.',
    zh: '非周期性对话停顿让对齐算法锁定唯一峰值。',
  ),
  (
    startMs: 41200,
    endMs: 43800,
    en: 'Thank you for listening carefully to this alignment test.',
    zh: '感谢你认真聆听本次字幕对齐测试。',
  ),
];

const int _primaryInjectedShiftMs = -2400; // cues start 2400ms early -> aligner must add ~+2400ms
const int _secondaryInjectedShiftMs = 3100; // cues start 3100ms late -> aligner must add ~-3100ms
const int _tvTrailingHoldMs = 450;

String _fmtSrt(int ms) {
  final clamped = ms < 0 ? 0 : ms;
  final h = clamped ~/ 3600000;
  final m = (clamped % 3600000) ~/ 60000;
  final s = (clamped % 60000) ~/ 1000;
  final milli = clamped % 1000;
  return '${h.toString().padLeft(2, '0')}:'
      '${m.toString().padLeft(2, '0')}:'
      '${s.toString().padLeft(2, '0')},'
      '${milli.toString().padLeft(3, '0')}';
}

Uint8List _buildSrtBytes({
  required int shiftMs,
  required bool chinese,
  int trailingHoldMs = _tvTrailingHoldMs,
}) {
  final sb = StringBuffer();
  for (var i = 0; i < _groundTruthCues.length; i++) {
    final c = _groundTruthCues[i];
    final start = (c.startMs + shiftMs).clamp(0, 55000);
    final end = (c.endMs + shiftMs + trailingHoldMs).clamp(start + 200, 55000);
    sb.writeln('${i + 1}');
    sb.writeln('${_fmtSrt(start)} --> ${_fmtSrt(end)}');
    sb.writeln(chinese ? c.zh : c.en);
    sb.writeln();
  }
  return Uint8List.fromList(utf8.encode(sb.toString()));
}

Future<Uint8List> _fetchUrlBytes(String url) async {
  final client = HttpClient()..findProxy = ((_) => 'DIRECT');
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    if (res.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${res.statusCode} fetching $url');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in res) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  } finally {
    client.close(force: true);
  }
}

Future<void> _captureSimulatorScreenshot(String name) async {
  if (_shotBaseUrl.isEmpty) return;
  final client = HttpClient()..findProxy = ((_) => 'DIRECT');
  try {
    final uri = Uri.parse('$_shotBaseUrl/shot?name=${Uri.encodeQueryComponent(name)}');
    final req = await client.getUrl(uri);
    final res = await req.close();
    await res.drain<void>();
    // ignore: avoid_print
    print('[IOS-SIM-SHOT] $name status=${res.statusCode}');
  } catch (e) {
    // ignore: avoid_print
    print('[IOS-SIM-SHOT] $name failed: $e');
  } finally {
    client.close(force: true);
  }
}

/// Emits a bounded stage marker.
///
/// The CI harness waits for these markers to tell "the Simulator never
/// launched the app / the VM service never attached" apart from "the test
/// body is running but stuck". Without them an aborted run is indistinguishable
/// from a hung one (see CI run 52345528858).
void _stage(String message) {
  // ignore: avoid_print
  print('[IOS-E2E-296-STAGE] $message');
}

/// Minimal manual tap-to-lookup dictionary stub ([DictionaryPort], ADR-0009).
/// The blind-gloss pipeline is out of scope for this E2E, so every lookup
/// resolves to "no entry" while still satisfying the port contract.
final class _MinimalDictPort implements DictionaryPort {
  const _MinimalDictPort();

  @override
  Result<String, EchoError> normalizeLemma({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
  }) =>
      Ok<String, EchoError>(surfaceWord);

  @override
  Future<Result<DictionaryEntryDetail?, EchoError>> lookupWord({
    required StudyLibraryId studyLanguage,
    required String surfaceWord,
    required LanguageTag glossLanguage,
  }) async =>
      const Ok<DictionaryEntryDetail?, EchoError>(null);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 40),
  Duration step = const Duration(milliseconds: 100),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(step);
    if (predicate()) return;
  }
  expect(predicate(), isTrue, reason: reason ?? 'Condition timed out after $timeout');
}

/// Taps [fieldFinder] with real touch, waits for the REAL iOS software keyboard
/// (`MediaQuery.viewInsets.bottom > 100` — NO `testTextInput` mock!), asserts
/// the [EditableTextState] stays mounted and focused without unmounting, types
/// [text] into the live editable state, and re-asserts keyboard & focus remain
/// alive.
Future<void> _tapAndTypeWithRealIosKeyboard(
  WidgetTester tester,
  Finder fieldFinder,
  String text, {
  String? shotNameAfterTyping,
}) async {
  await tester.ensureVisible(fieldFinder);
  await tester.pump(const Duration(milliseconds: 150));
  await tester.tap(fieldFinder);
  await tester.pump(const Duration(milliseconds: 150));

  final editableFinder = find.descendant(
    of: fieldFinder,
    matching: find.byType(EditableText),
  );
  expect(editableFinder, findsOneWidget);
  final initialEditable = tester.state<EditableTextState>(editableFinder);

  double readKeyboardInset() {
    final elems = editableFinder.evaluate();
    if (elems.isEmpty) return 0;
    return MediaQuery.of(elems.first).viewInsets.bottom;
  }

  // Wait for the real iOS software keyboard to rise above 100 logical px.
  await _pumpUntil(
    tester,
    () => readKeyboardInset() > 100,
    timeout: const Duration(seconds: 20),
    reason:
        'Real iOS software keyboard did NOT appear (viewInsets.bottom=${readKeyboardInset()}) — #296 regression!',
  );
  // ignore: avoid_print
  print('[IOS-E2E-296-KB] field="$text" viewInsets.bottom=${readKeyboardInset().toStringAsFixed(1)}');

  // Let keyboard animation settle and verify no bounce/unmount occurred (#296).
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
  expect(editableFinder, findsOneWidget);
  final liveEditable = tester.state<EditableTextState>(editableFinder);
  expect(
    identical(liveEditable, initialEditable),
    isTrue,
    reason: 'EditableTextState was unmounted/remounted while keyboard rose (#296)',
  );
  expect(
    liveEditable.widget.focusNode.hasFocus,
    isTrue,
    reason: 'TextField lost focus after real iOS software keyboard appeared (#296)',
  );
  expect(
    readKeyboardInset(),
    greaterThan(100),
    reason: 'Real iOS software keyboard collapsed back down (#296)',
  );

  liveEditable.updateEditingValue(
    TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    ),
  );
  await tester.pump(const Duration(milliseconds: 250));

  expect(liveEditable.textEditingValue.text, text);
  expect(liveEditable.widget.focusNode.hasFocus, isTrue);
  expect(readKeyboardInset(), greaterThan(100));

  if (shotNameAfterTyping != null) {
    await _captureSimulatorScreenshot(shotNameAfterTyping);
  }
}

Future<void> _dismissRealIosKeyboard(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await _pumpUntil(
    tester,
    () {
      final elems = find.byType(Scaffold).evaluate();
      if (elems.isEmpty) return true;
      return MediaQuery.of(elems.first).viewInsets.bottom < 20;
    },
    timeout: const Duration(seconds: 15),
    reason: 'iOS software keyboard did not dismiss cleanly',
  );
  await tester.pump(const Duration(milliseconds: 250));
}

Future<void> _ensureVisibleAndTap(
  WidgetTester tester,
  Finder finder,
) async {
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 120));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 150));
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  testWidgets(
    '#296 & #263 real iOS Simulator E2E: real touch + software keyboard across SMB/Guest/Edit/WebDAV/Stream modals + multi-track SMB/local auto-align & playback verification',
    timeout: const Timeout(Duration(minutes: 12)),
    (tester) async {
      _stage('body-start');
      expect(
        binding.registerTestTextInput,
        isFalse,
        reason: 'Must run against real native iOS UITextInput, NOT mocked TestTextInput',
      );
      expect(
        _multiTrackMkvUrl.isNotEmpty,
        isTrue,
        reason: 'Pass --dart-define=ECHO_TEST_MULTITRACK_MKV_URL=http://127.0.0.1:<port>/echo_ios_multitrack_bgm.mkv',
      );

      final mkvBytes = await _fetchUrlBytes(_multiTrackMkvUrl);
      final primarySrtBytes = _buildSrtBytes(
        shiftMs: _primaryInjectedShiftMs,
        chinese: false,
      );
      final secondarySrtBytes = _buildSrtBytes(
        shiftMs: _secondaryInjectedShiftMs,
        chinese: true,
      );

      final tempDir = Directory.systemTemp.createTempSync('echo_ios_296_e2e_');
      final localMkvFile = File('${tempDir.path}/local_episode.mkv')
        ..writeAsBytesSync(mkvBytes, flush: true);
      final eventBus = DomainEventBus();
      final storageBundle = SqliteStorageBundle.inMemory(
        rootDir: tempDir,
        eventBus: eventBus,
      );

      final smbTransport = InMemorySmbTransport(
        directories: <String, List<VfsEntry>>{
          '/': const <VfsEntry>[
            VfsEntry(path: '/Series', name: 'Series', isDirectory: true),
          ],
          '/Series': <VfsEntry>[
            VfsEntry(
              path: '/Series/Shameless.S01E01.DD51.MultiTrack.mkv',
              name: 'Shameless.S01E01.DD51.MultiTrack.mkv',
              isDirectory: false,
              sizeBytes: mkvBytes.length,
            ),
            VfsEntry(
              path: '/Series/Shameless.S01E01.DD51.MultiTrack.srt',
              name: 'Shameless.S01E01.DD51.MultiTrack.srt',
              isDirectory: false,
              sizeBytes: primarySrtBytes.length,
            ),
          ],
        },
        files: <String, Uint8List>{
          '/Series/Shameless.S01E01.DD51.MultiTrack.mkv': mkvBytes,
          '/Series/Shameless.S01E01.DD51.MultiTrack.srt': primarySrtBytes,
        },
      );

      final mockWebDavClient = MockClient((req) async {
        if (req.method == 'PROPFIND') {
          return http.Response(
            '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response><d:href>/dav/</d:href></d:response></d:multistatus>',
            207,
          );
        }
        return http.Response('ok', 200);
      });

      // Device identity must be resolved exactly like the production bootstrap
      // (`apps/echo_app/lib/main.dart`) does BEFORE the root widget is built.
      // `hostDeviceFormFactorProvider` deliberately throws on iOS when it was
      // never resolved via `resolveHostDeviceFormFactor()`, so an integration
      // test that builds `EchoApp` on its own must perform the same real
      // native `UIUserInterfaceIdiom` lookup and hand the result to the
      // provider overrides. Skipping this made the widget tree throw while
      // building `EchoApp` (#296).
      final hostOs = detectHostOperatingSystem();
      _stage('device-identity-resolving');
      // Bounded on purpose: a native channel that never answers must fail this
      // test with a readable error instead of stalling the whole CI step.
      final hostFormFactor = await resolveHostDeviceFormFactor(
        osOverride: hostOs,
      ).timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw StateError(
          'resolveHostDeviceFormFactor() did not answer within 30s: the native '
          'app.echospeak/device_identity channel is not responding on this '
          'Simulator build.',
        ),
      );
      _stage('device-identity-resolved');
      // ignore: avoid_print
      print('[IOS-E2E-296-DEVICE] os=$hostOs formFactor=$hostFormFactor');

      final container = ProviderContainer(
        // Split-DB is the single source of truth, exactly like production
        // `bootstrapEchoCompositionRoot` (which never builds a legacy
        // `EchoDatabase`). Passing `database:` here would route
        // `importRepositoryProvider`/`remoteConnectionStoreProvider` through the
        // legacy transitional path, so the SMB single-file import below would
        // land in the legacy in-memory DB while this test reads the split
        // bundle and then report "SMB episode did not import" (#296/#263).
        overrides: buildRootProviderOverrides(
          storageBundle: storageBundle,
          eventBus: eventBus,
          storageRoot: tempDir,
          initialActiveLibraryId: StudyLibraryId.en,
          // Non-const map: `StudyLibraryId` overrides `==`, so it cannot be a
          // `const` map key.
          dictionaryAdaptersByLanguage: <StudyLibraryId, DictionaryPort>{
            StudyLibraryId.en: const _MinimalDictPort(),
          },
          smbTransport: smbTransport,
          vfsHttpClient: mockWebDavClient,
          localSubtitlePicker: () async => LocalSubtitlePick(
            fileName: 'Shameless.S01E01.zh.srt',
            bytes: secondarySrtBytes,
          ),
          outboundDnsLookup: (_) async =>
              <InternetAddress>[InternetAddress('93.184.216.34')],
          onboardingCompleted: true,
          seedBundledDemo: false,
          animateDictationBreathing: false,
          hostOs: hostOs,
          hostFormFactor: hostFormFactor,
        ),
      );

      addTearDown(() async {
        container.dispose();
        await storageBundle.closeAll();
        await eventBus.dispose();
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const EchoApp(),
        ),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('echo_bottom_nav')).evaluate().isNotEmpty,
        timeout: const Duration(seconds: 90),
        reason: 'EchoShell bottom navigation did not mount on iPhone Simulator',
      );
      _stage('app-ready');

      // ======================================================================
      // PART 1 (#296): Real touch + REAL iOS software keyboard on Import modals
      // ======================================================================
      _stage('part1-real-keyboard-modals-start');
      final importTab = find.descendant(
        of: find.byKey(const ValueKey<String>('echo_bottom_nav')),
        matching: find.text('导入'),
      );
      await tester.tap(importTab);
      await tester.pump(const Duration(milliseconds: 400));

      // 1A. SMB normal account: name, URL, username, password, test, save.
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('import_smb_card')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('remote_conn_add_btn')).evaluate().isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('remote_conn_add_btn')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('webdav_form_name')).evaluate().isNotEmpty,
      );

      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_name')),
        'Home NAS',
        shotNameAfterTyping: '01_smb_name_keyboard_open',
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_url')),
        'smb://192.168.1.42/Media',
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_user')),
        'echo',
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_pass')),
        'secret123',
        shotNameAfterTyping: '02_smb_all_fields_keyboard_open',
      );

      await _dismissRealIosKeyboard(tester);

      final testBtn = find.byKey(const ValueKey<String>('remote_form_test_btn'));
      await _ensureVisibleAndTap(tester, testBtn);
      await _pumpUntil(
        tester,
        () => find.text('连接成功').evaluate().isNotEmpty,
        reason: 'SMB connection test did not succeed',
      );

      final saveBtn = find.byKey(const ValueKey<String>('webdav_form_save_btn'));
      await _ensureVisibleAndTap(tester, saveBtn);
      await _pumpUntil(
        tester,
        () =>
            saveBtn.evaluate().isEmpty &&
            find.text('Home NAS').evaluate().isNotEmpty,
        reason: 'Saved SMB connection did not appear in list after modal closed',
      );
      await tester.pump(const Duration(milliseconds: 250));

      // 1B. SMB Guest (anonymous) add & save.
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('remote_conn_add_btn')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('webdav_form_name')).evaluate().isNotEmpty,
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_name')),
        'Guest Share',
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_url')),
        'smb://192.168.1.42/Public',
      );
      await _dismissRealIosKeyboard(tester);
      final guestSwitch =
          find.byKey(const ValueKey<String>('remote_form_anonymous_switch'));
      await _ensureVisibleAndTap(tester, guestSwitch);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byKey(const ValueKey<String>('webdav_form_user')), findsNothing);
      await _ensureVisibleAndTap(tester, saveBtn);
      await _pumpUntil(
        tester,
        () =>
            saveBtn.evaluate().isEmpty &&
            find.text('Guest Share').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 250));

      // 1C. Edit existing SMB connection with real keyboard.
      final smbConns = (await container
              .read(remoteConnectionRepositoryProvider)
              .listConnections(protocol: VfsProtocol.smb))
          .valueOrNull!;
      final homeConn = smbConns.firstWhere((c) => c.name == 'Home NAS');
      await _ensureVisibleAndTap(
        tester,
        find.byKey(ValueKey<String>('remote_conn_edit_${homeConn.id}')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('webdav_form_name')).evaluate().isNotEmpty,
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_name')),
        'Home NAS Pro',
      );
      await _dismissRealIosKeyboard(tester);
      await _ensureVisibleAndTap(tester, saveBtn);
      await _pumpUntil(
        tester,
        () =>
            saveBtn.evaluate().isEmpty &&
            find.text('Home NAS Pro').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 250));

      // 1D. WebDAV add modal + shared StreamUrlImportDialog with real keyboard.
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('remote_conn_back_btn')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('import_webdav_card')).evaluate().isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('import_webdav_card')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('remote_conn_add_btn')).evaluate().isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('remote_conn_add_btn')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('webdav_form_name')).evaluate().isNotEmpty,
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_name')),
        'Cloud DAV',
        shotNameAfterTyping: '03_webdav_keyboard_open',
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('webdav_form_url')),
        'https://dav.example.com/dav',
      );
      await _dismissRealIosKeyboard(tester);
      await _ensureVisibleAndTap(tester, saveBtn);
      await _pumpUntil(
        tester,
        () =>
            saveBtn.evaluate().isEmpty &&
            find.text('Cloud DAV').evaluate().isNotEmpty,
      );
      await tester.pump(const Duration(milliseconds: 250));
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('remote_conn_back_btn')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('import_url_card')).evaluate().isNotEmpty,
      );

      // Shared modal: StreamUrlImportDialog.
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('import_url_card')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('stream_url_input')).evaluate().isNotEmpty,
      );
      await _tapAndTypeWithRealIosKeyboard(
        tester,
        find.byKey(const ValueKey<String>('stream_url_input')),
        'https://media.example.com/lesson.mp4',
      );
      await _dismissRealIosKeyboard(tester);
      Navigator.of(
        tester.element(find.byKey(const ValueKey<String>('stream_url_input'))),
      ).pop();
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('stream_url_input')).evaluate().isEmpty,
      );
      await tester.pump(const Duration(milliseconds: 250));

      // ======================================================================
      // PART 2 (#263): Real SMB browse -> import -> play -> switch Track 2 ->
      // primary & secondary auto-align -> verify live playback subtitle sync
      // ======================================================================
      _stage('part2-smb-alignment-start');
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('import_smb_card')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(ValueKey<String>('remote_conn_open_${homeConn.id}')).evaluate().isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(ValueKey<String>('remote_conn_open_${homeConn.id}')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('remote_entry_Series')).evaluate().isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('remote_entry_Series')),
      );
      await _pumpUntil(
        tester,
        () => find
            .byKey(const ValueKey<String>('remote_entry_Shameless.S01E01.DD51.MultiTrack.mkv'))
            .evaluate()
            .isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(
          const ValueKey<String>('remote_entry_Shameless.S01E01.DD51.MultiTrack.mkv'),
        ),
      );
      // Wait for async SMB import + sidecar SRT binding to persist in SQLite.
      String? importedMediaId;
      final importDeadline = DateTime.now().add(const Duration(seconds: 15));
      while (DateTime.now().isBefore(importDeadline)) {
        await tester.pump(const Duration(milliseconds: 150));
        final entries = (await storageBundle.mediaLibrary
                .listLibraryEntries(StudyLibraryId.en))
            .valueOrNull;
        if (entries == null || entries.isEmpty) continue;
        final mediaEntries = entries.where(
          (e) => !e.isContainer && e.title.contains('Shameless'),
        );
        if (mediaEntries.isEmpty) continue;
        importedMediaId = mediaEntries.first.id;
        break;
      }
      expect(importedMediaId, isNotNull, reason: 'SMB episode did not import');

      // Switch to Library tab and open the imported SMB episode in real player.
      final libraryTab = find.descendant(
        of: find.byKey(const ValueKey<String>('echo_bottom_nav')),
        matching: find.text('资料库'),
      );
      await tester.tap(libraryTab);
      final libraryCard = find.descendant(
        of: find.byType(LibraryHomeView),
        matching: find.textContaining('Shameless'),
      );
      await _pumpUntil(
        tester,
        () => libraryCard.evaluate().isNotEmpty,
        reason: 'Imported SMB episode did not appear in Library home',
      );
      await _ensureVisibleAndTap(tester, libraryCard.first);
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('detail_play_cta')).evaluate().isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('detail_play_cta')),
      );
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('player_subtitle_mgr_btn')).evaluate().isNotEmpty,
      );

      // Wait for real libmpv playback over LocalVfsStreamProxy to probe duration & 2 audio tracks.
      final mediaEngine = container.read(playerMediaEngineProvider);
      await _pumpUntil(
        tester,
        () =>
            mediaEngine.currentState.duration.inMilliseconds > 35000 &&
            mediaEngine.currentState.audioTracks.length >= 2,
        timeout: const Duration(seconds: 40),
        reason:
            'Real SMB playback failed to open multi-track MKV: '
            'dur=${mediaEngine.currentState.duration} '
            'tracks=${mediaEngine.currentState.audioTracks.length} '
            'err=${mediaEngine.currentState.errorMessage}',
      );
      // ignore: avoid_print
      print(
        '[IOS-E2E-263-PLAY] durMs=${mediaEngine.currentState.duration.inMilliseconds} '
        'tracks=${mediaEngine.currentState.audioTracks.map((t) => "${t.id}:${t.title}").join(",")}',
      );
      expect(find.byKey(const ValueKey<String>('player_media_error_banner')), findsNothing);
      await _captureSimulatorScreenshot('04_smb_player_playing');

      // Open Track Manager -> Audio Tab -> select Track 2 (English DD5.1 + BGM).
      await tester.tap(find.byKey(const ValueKey<String>('player_subtitle_mgr_btn')));
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('track_tab_audio')).evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const ValueKey<String>('track_tab_audio')));
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('audio_track_select_2')).evaluate().isNotEmpty,
        reason: 'Audio track 2 (English DD5.1 + BGM) not listed in Audio tab',
      );
      await tester.tap(find.byKey(const ValueKey<String>('audio_track_select_2')));
      await _pumpUntil(
        tester,
        () => mediaEngine.currentState.activeAudioTrackId == '2',
        timeout: const Duration(seconds: 10),
        reason:
            'Selecting audio_track_select_2 did not switch libmpv to track 2 '
            '(active=${mediaEngine.currentState.activeAudioTrackId})',
      );
      await tester.pump(const Duration(milliseconds: 250));

      // Switch back to Subtitle Tab -> Primary Slot -> tap real Auto-Align button.
      await tester.tap(find.byKey(const ValueKey<String>('track_tab_subtitle')));
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('sub_primary_slot_card')).evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const ValueKey<String>('sub_primary_slot_card')));
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('sub_auto_align_btn')).evaluate().isNotEmpty,
      );

      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('sub_auto_align_btn')),
      );
      // Wait for real native PCM decode + Silero VAD + onset-anchored alignment to complete.
      final subtitleRepo = storageBundle.subtitleRepositoryFor(StudyLibraryId.en);
      AlignedSubtitleTrack? alignedPrimary;
      final alignDeadline = DateTime.now().add(const Duration(seconds: 90));
      while (DateTime.now().isBefore(alignDeadline)) {
        await tester.pump(const Duration(milliseconds: 200));
        final t = (await subtitleRepo.loadAlignedTrack(importedMediaId!)).valueOrNull;
        if (t != null && t.primaryOffsetMs != 0) {
          alignedPrimary = t;
          break;
        }
      }
      await tester.pump(const Duration(milliseconds: 400));
      await _captureSimulatorScreenshot('05_smb_primary_aligned');

      final lastPrimaryTrack =
          (await subtitleRepo.loadAlignedTrack(importedMediaId!)).valueOrNull;
      expect(
        alignedPrimary,
        isNotNull,
        reason:
            'Primary SMB auto-align did not persist offset '
            '(activeAudioTrack=${mediaEngine.currentState.activeAudioTrackId}, '
            'primaryBinding=${lastPrimaryTrack?.primaryBindingId}, '
            'primaryOffsetMs=${lastPrimaryTrack?.primaryOffsetMs})',
      );
      const expectedPrimaryOffset = -_primaryInjectedShiftMs; // +2400ms
      final primaryErrMs = (alignedPrimary!.primaryOffsetMs - expectedPrimaryOffset).abs();
      // ignore: avoid_print
      print(
        '[IOS-E2E-263-PRIMARY] applied=${alignedPrimary.primaryOffsetMs}ms '
        'expected=${expectedPrimaryOffset}ms err=${primaryErrMs}ms',
      );
      expect(
        primaryErrMs,
        lessThanOrEqualTo(350),
        reason: 'Primary SMB alignment error too high: ${primaryErrMs}ms',
      );

      // Import shifted Secondary Chinese track (+3100ms late) through the real
      // `本地外挂字幕` UI entry point, which binds AND automatically triggers
      // post-bind auto-align (proving SMB session VAD cache reuse + secondary accuracy).
      await tester.tap(find.byKey(const ValueKey<String>('sub_mgr_close_btn')));
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('sub_secondary_slot_card')).evaluate().isNotEmpty,
      );
      await tester.tap(find.byKey(const ValueKey<String>('sub_secondary_slot_card')));
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('sub_import_local_btn')).evaluate().isNotEmpty,
      );
      await _ensureVisibleAndTap(
        tester,
        find.byKey(const ValueKey<String>('sub_import_local_btn')),
      );

      AlignedSubtitleTrack? alignedSecondary;
      final secDeadline = DateTime.now().add(const Duration(seconds: 30));
      while (DateTime.now().isBefore(secDeadline)) {
        await tester.pump(const Duration(milliseconds: 200));
        final t = (await subtitleRepo.loadAlignedTrack(importedMediaId)).valueOrNull;
        if (t != null && t.secondaryBindingId != null && t.secondaryOffsetMs != 0) {
          alignedSecondary = t;
          break;
        }
      }
      final lastSecTrack =
          (await subtitleRepo.loadAlignedTrack(importedMediaId)).valueOrNull;
      expect(
        alignedSecondary,
        isNotNull,
        reason:
            'Secondary SMB auto-align did not persist offset '
            '(activeAudioTrack=${mediaEngine.currentState.activeAudioTrackId}, '
            'secondaryBinding=${lastSecTrack?.secondaryBindingId}, '
            'secondaryOffsetMs=${lastSecTrack?.secondaryOffsetMs})',
      );
      const expectedSecOffset = -_secondaryInjectedShiftMs; // -3100ms
      final secErrMs = (alignedSecondary!.secondaryOffsetMs - expectedSecOffset).abs();
      // ignore: avoid_print
      print(
        '[IOS-E2E-263-SECONDARY] applied=${alignedSecondary.secondaryOffsetMs}ms '
        'expected=${expectedSecOffset}ms err=${secErrMs}ms',
      );
      expect(
        secErrMs,
        lessThanOrEqualTo(350),
        reason: 'Secondary SMB alignment error too high: ${secErrMs}ms',
      );

      // Close Track Manager and verify REAL LIVE PLAYBACK renders the EXACT
      // spoken sentence & Chinese translation at spoken timestamp t=18600ms
      // (Sentence #3: 17900..20500ms + 450ms hold).
      await tester.tap(find.byKey(const ValueKey<String>('track_mgr_close_btn')));
      await _pumpUntil(
        tester,
        () => find.byKey(const ValueKey<String>('track_mgr_close_btn')).evaluate().isEmpty,
      );
      await tester.pump(const Duration(milliseconds: 250));

      await mediaEngine.seek(const Duration(milliseconds: 18600));
      await mediaEngine.play();
      await _pumpUntil(
        tester,
        () =>
            find.textContaining('Every').evaluate().isNotEmpty &&
            find.textContaining('每一句字幕都应该精准锁定在人声音轨上').evaluate().isNotEmpty,
        timeout: const Duration(seconds: 15),
        reason: 'Live playback at t=18600ms did not render aligned Sentence #3 EN+ZH',
      );
      await mediaEngine.pause();
      await tester.pump(const Duration(milliseconds: 200));
      await _captureSimulatorScreenshot('06_smb_playback_synced_subtitle');

      // ======================================================================
      // PART 3 (#263): Local file alignment + vad512 disk cache verification
      // ======================================================================
      _stage('part3-local-alignment-start');
      final extractor = container.read(playerAudioEnvelopeExtractorProvider)!;
      final localEnvRes = await extractor.extractSpeechEnvelope(
        sourceUri: localMkvFile.path,
        audioTrackId: '2',
      );
      expect(localEnvRes.isOk, isTrue, reason: 'Local file VAD extraction failed: ${localEnvRes.errorOrNull?.message}');
      final localAlign = AudioSubtitleAligner.alignTimeline(
        envelope: localEnvRes.valueOrNull!,
        cues: FormatParser.parse(
          rawText: utf8.decode(_buildSrtBytes(shiftMs: -1900, chinese: false)),
          fileName: 'local.srt',
        ).valueOrNull!,
      );
      expect(localAlign.isReliable, isTrue);
      final localErrMs = (localAlign.globalOffsetMs - 1900).abs();
      // ignore: avoid_print
      print(
        '[IOS-E2E-263-LOCAL] applied=${localAlign.globalOffsetMs}ms '
        'expected=1900ms err=${localErrMs}ms',
      );
      expect(localErrMs, lessThanOrEqualTo(350));
      _stage('all-parts-done');
    },
  );
}
