import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:test/test.dart';

void main() {
  group('Result', () {
    test('Ok carries value and transforms via map/fold', () {
      const Result<int, EchoError> res = Ok(21);
      expect(res.isOk, isTrue);
      expect(res.isErr, isFalse);
      expect(res.valueOrNull, 21);
      expect(res.errorOrNull, isNull);

      final doubled = res.map((v) => v * 2);
      expect(
        doubled.fold(
          onOk: (v) => 'ok:$v',
          onErr: (e) => 'err:${e.code}',
        ),
        'ok:42',
      );
    });

    test('Err carries EchoError and short-circuits map', () {
      const err = EchoError(
        code: EchoErrorCode.fileMoved,
        message: 'Source file moved',
      );
      const Result<int, EchoError> res = Err(err);
      expect(res.isOk, isFalse);
      expect(res.isErr, isTrue);
      expect(res.valueOrNull, isNull);
      expect(res.errorOrNull, err);

      final mapped = res.map((v) => v * 2);
      expect(mapped.errorOrNull?.code, EchoErrorCode.fileMoved);
    });
  });

  group('CancelToken & TaskProgress', () {
    test('notifies listeners once on cancel and tracks reason', () {
      final token = CancelToken();
      var calls = 0;
      token.addListener(() => calls++);

      expect(token.isCancelled, isFalse);
      token.cancel('user aborted');
      expect(token.isCancelled, isTrue);
      expect(token.reason, 'user aborted');
      expect(calls, 1);

      // Idempotent repeat cancel does not re-fire
      token.cancel('again');
      expect(calls, 1);

      // Late listener fires immediately
      var lateCalls = 0;
      token.addListener(() => lateCalls++);
      expect(lateCalls, 1);
    });

    test('TaskProgress clamps ratio and exposes completion state', () {
      const p1 = TaskProgress(completed: 3, total: 10, message: 'parsing');
      expect(p1.fraction, closeTo(0.3, 1e-6));
      expect(p1.isDone, isFalse);

      const p2 = TaskProgress(completed: 10, total: 10, isDone: true);
      expect(p2.fraction, 1.0);
      expect(p2.isDone, isTrue);
    });
  });

  group('DomainEventBus', () {
    test('delivers typed events to matching subscribers only', () async {
      final bus = DomainEventBus();
      final clipEvents = <ClipCreatedEvent>[];
      final detachEvents = <MediaDetachedEvent>[];

      final sub1 = bus.on<ClipCreatedEvent>().listen(clipEvents.add);
      final sub2 = bus.on<MediaDetachedEvent>().listen(detachEvents.add);

      bus.emit(
        ClipCreatedEvent(
          clipId: 'c1',
          mediaId: 'm1',
          languageCode: 'en',
        ),
      );
      bus.emit(MediaDetachedEvent(mediaId: 'm1', keptLearningRecords: true));

      await Future<void>.delayed(Duration.zero);

      expect(clipEvents, hasLength(1));
      expect(clipEvents.single.clipId, 'c1');
      expect(detachEvents, hasLength(1));
      expect(detachEvents.single.keptLearningRecords, isTrue);

      await sub1.cancel();
      await sub2.cancel();
      await bus.dispose();
    });
  });

  group('UuidV7', () {
    test('generates valid v7 UUIDs that preserve time ordering', () async {
      final ids = <String>[];
      for (var i = 0; i < 20; i++) {
        ids.add(UuidV7.generate());
      }
      final v7Pattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      for (final id in ids) {
        expect(v7Pattern.hasMatch(id), isTrue, reason: 'Invalid UUIDv7: $id');
      }
      final sorted = [...ids]..sort();
      expect(ids, sorted);
      expect(ids.toSet(), hasLength(20));
    });
  });

  group('FeatureFlags', () {
    test('unlocks core Stage 1 capabilities by default without paywall', () {
      const flags = FeatureFlags.stage1Defaults();
      expect(flags.paywallEnabled, isFalse);
      expect(flags.cloudRelayEnabled, isFalse);
      expect(flags.onlineSubtitleGatewayEnabled, isFalse);
      expect(flags.unlimitedLocalLibrary, isTrue);
    });
  });

  group('EchoLogger', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('echo_logger_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('redacts sensitive secrets and exports combined log bundle', () async {
      final logger = EchoLogger(
        logDirectory: tempDir,
        maxFileBytes: 4096,
        maxBackupFiles: 2,
      );

      await logger.info(
        'Connecting token=secret_abc_123 password=MySecret! authorization: Bearer jwt_xyz_999 path=C:\\Users\\Alice\\secret.mp4',
      );
      await logger.info(
        'Failed to open http://127.0.0.1:57770/0123456789abcdef0123456789abcdef/4/Shameless%20(US)%20-%20S01E01,%20Pilot.mkv '
        'from smb://admin:hunter2@192.168.1.42/TV/Shameless(US),S01/ep1.mkv '
        'and https://alice:topsecret@webdav.local/media/ep1.mkv '
        'and \\\\192.168.1.42\\My Share\\Shameless\\ep1.mkv',
      );
      await logger.warn('Normal diagnostic entry');

      final logContent = await logger.readRecentLogs();
      expect(logContent, isNot(contains('secret_abc_123')));
      expect(logContent, isNot(contains('MySecret!')));
      expect(logContent, isNot(contains('jwt_xyz_999')));
      expect(logContent, isNot(contains('Alice')));
      expect(logContent, isNot(contains('0123456789abcdef0123456789abcdef')));
      expect(logContent, isNot(contains('Shameless')));
      expect(logContent, isNot(contains('Pilot.mkv')));
      expect(logContent, isNot(contains('My Share')));
      expect(logContent, isNot(contains('hunter2')));
      expect(logContent, isNot(contains('topsecret')));
      expect(logContent, isNot(contains('192.168.1.42')));
      expect(logContent, contains('https://[REDACTED_CREDS]@webdav.local'));
      // Diagnostic port and entry ID remain intact for troubleshooting.
      expect(
        logContent,
        contains('http://127.0.0.1:57770/[REDACTED_TOKEN]/4/[REDACTED_PATH]'),
      );
      expect(logContent, contains('smb://[REDACTED_SMB]'));
      expect(logContent, contains(r'\\[REDACTED_UNC]'));
      expect(logContent, contains('[REDACTED]'));
      expect(logContent, contains('[REDACTED_USER]'));

      final exported = await logger.exportSanitizedArchive(
        Directory(tempDir.path),
      );
      expect(exported.isOk, isTrue);
      final archiveFile = File(exported.valueOrNull!);
      expect(await archiveFile.exists(), isTrue);
      final bytes = await archiveFile.readAsBytes();
      expect(bytes, isNotEmpty);
      await logger.dispose();
    });

    test('rotates log files when exceeding maxFileBytes', () async {
      final logger = EchoLogger(
        logDirectory: tempDir,
        maxFileBytes: 256,
        maxBackupFiles: 2,
      );
      for (var i = 0; i < 20; i++) {
        await logger
            .warn('Rotation padding entry #$i abcdefghijklmnopqrstuvwxyz');
      }

      final recent = await logger.readRecentLogs();
      expect(recent, contains('Rotation padding entry #19'));
      expect(recent, isNot(contains('Rotation padding entry #0')));
      expect(
        File('${tempDir.path}${Platform.pathSeparator}echo.log.1').existsSync(),
        isTrue,
      );
      await logger.dispose();
    });

    test('appends sanitized diagnostic summary block to exported archive only',
        () async {
      final logger = EchoLogger(logDirectory: tempDir);
      await logger.info('normal hydration entry');

      logger.registerDiagnosticSummaryProvider(
        'blind_gloss',
        () => const BlindGlossDiagnosticSummary(
          glossRevision: 'v2|mode=basic|adapter=en-blind-v2|lvl=A1',
          status: BlindGlossRunStatus.completed,
          hydrated: 3,
          recomputed: 1,
          failed: 0,
        ).toDiagnosticLine(),
      );
      logger.registerDiagnosticSummaryProvider(
        'leaky',
        () => 'token=secret_in_summary path=C:\\Users\\Alice\\logs',
      );

      final exported = await logger.exportSanitizedArchive(tempDir);
      expect(exported.isOk, isTrue);
      final text = utf8.decode(
        gzip.decode(await File(exported.valueOrNull!).readAsBytes()),
      );
      expect(text, contains('normal hydration entry'));
      expect(text, contains(EchoLogger.diagnosticSummaryHeader));
      expect(
        text,
        contains(
            'blind_gloss glossRevision=v2|mode=basic|adapter=en-blind-v2|lvl=A1'),
      );
      expect(text, contains('status=completed'));
      expect(text, contains('hydrated=3'));
      expect(text, contains('recomputed=1'));
      expect(text, contains('failed=0'));
      expect(text, isNot(contains('secret_in_summary')));
      expect(text, isNot(contains('Alice')));
      expect(text, contains('token=[REDACTED]'));

      logger.unregisterDiagnosticSummaryProvider('leaky');
      final secondExport = await logger.exportSanitizedArchive(tempDir);
      final secondText = utf8.decode(
        gzip.decode(await File(secondExport.valueOrNull!).readAsBytes()),
      );
      expect(secondText, contains('blind_gloss glossRevision='));
      expect(secondText, isNot(contains('token=[REDACTED]')));
      await logger.dispose();
    });

    test(
        'exports failed diagnostic summary counters and tolerates throwing providers',
        () async {
      final logger = EchoLogger(logDirectory: tempDir);
      logger.registerDiagnosticSummaryProvider(
        'blind_gloss',
        () => const BlindGlossDiagnosticSummary(
          glossRevision: 'v2|mode=basic|adapter=en-blind-v2|lvl=A1',
          status: BlindGlossRunStatus.failed,
          hydrated: 0,
          recomputed: 1,
          failed: 2,
          lastErrorCode: EchoErrorCode.storageError,
        ).toDiagnosticLine(),
      );
      logger.registerDiagnosticSummaryProvider(
        'broken',
        () => throw StateError('summary boom'),
      );

      final exported = await logger.exportSanitizedArchive(tempDir);
      expect(exported.isOk, isTrue);
      final text = utf8.decode(
        gzip.decode(await File(exported.valueOrNull!).readAsBytes()),
      );
      expect(text, contains('status=failed'));
      expect(text, contains('hydrated=0'));
      expect(text, contains('recomputed=1'));
      expect(text, contains('failed=2'));
      expect(text, contains('lastError=storageError'));
      expect(text, contains('broken: unavailable (StateError)'));
      await logger.dispose();
    });
  });

  group('MediaSourceHandle managed local-reference contract (#261, #308)', () {
    test('classifies local-bookmark:// and phasset:// exclusively via canonical prefixes', () {
      const bookmarkRef =
          '${MediaSourceHandle.localBookmarkSchemePrefix}BASE64_TOKEN';
      const photoRef =
          '${MediaSourceHandle.photoAssetSchemePrefix}ASSET-1%2FL0%2F001/Clip.mov';

      expect(MediaSourceHandle.isManagedLocalReference(bookmarkRef), isTrue);
      expect(MediaSourceHandle.isPhotoAssetReference(bookmarkRef), isFalse);

      expect(MediaSourceHandle.isManagedLocalReference(photoRef), isTrue);
      expect(MediaSourceHandle.isPhotoAssetReference(photoRef), isTrue);

      for (final nonManaged in const <String>[
        '/var/mobile/Media/lesson.mp4',
        r'C:\Videos\lesson.mp4',
        'smb://nas.local/Share/ep1.mkv',
        'https://example.com/audio.mp3',
        '',
      ]) {
        expect(MediaSourceHandle.isManagedLocalReference(nonManaged), isFalse);
        expect(MediaSourceHandle.isPhotoAssetReference(nonManaged), isFalse);
      }
    });
  });
}
