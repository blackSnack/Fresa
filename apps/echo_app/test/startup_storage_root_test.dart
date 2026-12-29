import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:echo_app/main.dart' show loadBundledBaseEnLexicon;
import 'package:echo_app/src/composition_root.dart';
import 'package:echo_app/src/startup_storage_root.dart';
import 'package:engine_media/engine_media.dart';
import 'package:engine_playback/engine_playback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempRoot;

  setUp(() {
    tempRoot = Directory.systemTemp.createTempSync('echo_startup_root_test_');
  });

  tearDown(() async {
    if (tempRoot.existsSync()) {
      await tempRoot.delete(recursive: true);
    }
  });

  group('parseStartupDataDirArg', () {
    test('returns null when flag is absent', () {
      expect(parseStartupDataDirArg(const <String>[]), isNull);
      expect(
        parseStartupDataDirArg(const <String>['--verbose', 'foo']),
        isNull,
      );
    });

    test('parses --data-dir <path> and trims whitespace', () {
      expect(
        parseStartupDataDirArg(const <String>['--data-dir', '  /tmp/qa  ']),
        '/tmp/qa',
      );
      expect(
        parseStartupDataDirArg(
          const <String>['--other', '--data-dir', 'C:\\qa dir\\sub', '--flag'],
        ),
        'C:\\qa dir\\sub',
      );
    });

    test('parses --data-dir=<path> including spaces and = in path', () {
      expect(
        parseStartupDataDirArg(
          const <String>['--data-dir=  C:\\qa dir\\a=b\\data  '],
        ),
        'C:\\qa dir\\a=b\\data',
      );
    });

    test('ignores empty, whitespace-only, dangling, or post-separator flags', () {
      expect(
        parseStartupDataDirArg(const <String>['--data-dir']),
        isNull,
      );
      expect(
        parseStartupDataDirArg(const <String>['--data-dir', '']),
        isNull,
      );
      expect(
        parseStartupDataDirArg(const <String>['--data-dir', '   \t  ']),
        isNull,
      );
      expect(
        parseStartupDataDirArg(const <String>['--data-dir=']),
        isNull,
      );
      expect(
        parseStartupDataDirArg(const <String>['--data-dir=   ']),
        isNull,
      );
      expect(
        parseStartupDataDirArg(const <String>['--data-dir', '--other-flag']),
        isNull,
      );
      expect(
        parseStartupDataDirArg(
          const <String>['--', '--data-dir', '/should/be/ignored'],
        ),
        isNull,
      );
    });

    test('uses last valid --data-dir when repeated', () {
      expect(
        parseStartupDataDirArg(
          const <String>[
            '--data-dir',
            '/first',
            '--data-dir=/second',
          ],
        ),
        '/second',
      );
      expect(
        parseStartupDataDirArg(
          const <String>[
            '--data-dir',
            '--data-dir',
            '/recovered',
          ],
        ),
        '/recovered',
      );
    });
  });

  group('resolveStartupStorageRoot', () {
    test('falls back to defaultSupportDirProvider when no override is set',
        () async {
      final defaultPath = p.join(tempRoot.path, 'default_nested', 'support');
      var defaultCalls = 0;

      final resolved = await resolveStartupStorageRoot(
        args: const <String>[],
        environment: const <String, String>{},
        defaultSupportDirProvider: () async {
          defaultCalls++;
          return Directory(defaultPath);
        },
      );

      expect(defaultCalls, 1);
      expect(resolved.source, StartupStorageRootSource.defaultSupportDirectory);
      expect(resolved.directory.path, defaultPath);
      expect(resolved.directory.existsSync(), isTrue);
    });

    test(
        'uses --data-dir <path>, creates nested directories, and never calls default provider',
        () async {
      final cliPath = p.join(tempRoot.path, 'cli_nested', 'a', 'b');
      var defaultCalls = 0;

      final resolved = await resolveStartupStorageRoot(
        args: <String>['--data-dir', '  $cliPath  '],
        environment: const <String, String>{},
        defaultSupportDirProvider: () async {
          defaultCalls++;
          throw StateError('defaultSupportDirProvider must not be called');
        },
      );

      expect(defaultCalls, 0);
      expect(resolved.source, StartupStorageRootSource.cliFlag);
      expect(resolved.directory.path, Directory(cliPath).absolute.path);
      expect(resolved.directory.existsSync(), isTrue);
    });

    test(
        'uses --data-dir=<path>, creates nested directories, and never calls default provider',
        () async {
      final cliPath = p.join(tempRoot.path, 'cli equals', 'nested=1', 'root');
      var defaultCalls = 0;

      final resolved = await resolveStartupStorageRoot(
        args: <String>['--data-dir=$cliPath'],
        environment: const <String, String>{},
        defaultSupportDirProvider: () async {
          defaultCalls++;
          throw StateError('defaultSupportDirProvider must not be called');
        },
      );

      expect(defaultCalls, 0);
      expect(resolved.source, StartupStorageRootSource.cliFlag);
      expect(resolved.directory.path, Directory(cliPath).absolute.path);
      expect(resolved.directory.existsSync(), isTrue);
    });

    test(
        'uses ECHO_SPEAK_DATA_DIR when CLI flag is absent and never calls default provider',
        () async {
      final envPath = p.join(tempRoot.path, 'env_nested', 'profile');
      var defaultCalls = 0;

      final resolved = await resolveStartupStorageRoot(
        args: const <String>[],
        environment: <String, String>{
          kStartupDataDirEnvVar: '  $envPath  ',
        },
        defaultSupportDirProvider: () async {
          defaultCalls++;
          throw StateError('defaultSupportDirProvider must not be called');
        },
      );

      expect(defaultCalls, 0);
      expect(resolved.source, StartupStorageRootSource.environmentVariable);
      expect(resolved.directory.path, Directory(envPath).absolute.path);
      expect(resolved.directory.existsSync(), isTrue);
    });

    test('gives --data-dir strict precedence over ECHO_SPEAK_DATA_DIR',
        () async {
      final cliPath = p.join(tempRoot.path, 'winner_cli');
      final envPath = p.join(tempRoot.path, 'loser_env');

      final resolvedTwoToken = await resolveStartupStorageRoot(
        args: <String>['--data-dir', cliPath],
        environment: <String, String>{kStartupDataDirEnvVar: envPath},
        defaultSupportDirProvider: () async =>
            throw StateError('defaultSupportDirProvider must not be called'),
      );
      expect(resolvedTwoToken.source, StartupStorageRootSource.cliFlag);
      expect(resolvedTwoToken.directory.path, Directory(cliPath).absolute.path);
      expect(Directory(cliPath).existsSync(), isTrue);
      expect(Directory(envPath).existsSync(), isFalse);

      final cliEqualsPath = p.join(tempRoot.path, 'winner_cli_equals');
      final resolvedEquals = await resolveStartupStorageRoot(
        args: <String>['--data-dir=$cliEqualsPath'],
        environment: <String, String>{kStartupDataDirEnvVar: envPath},
        defaultSupportDirProvider: () async =>
            throw StateError('defaultSupportDirProvider must not be called'),
      );
      expect(resolvedEquals.source, StartupStorageRootSource.cliFlag);
      expect(
        resolvedEquals.directory.path,
        Directory(cliEqualsPath).absolute.path,
      );
      expect(Directory(cliEqualsPath).existsSync(), isTrue);
      expect(Directory(envPath).existsSync(), isFalse);
    });

    test('falls back cleanly when overrides are empty or whitespace-only',
        () async {
      final envPath = p.join(tempRoot.path, 'env_fallback');
      final resolvedFromEnv = await resolveStartupStorageRoot(
        args: const <String>['--data-dir', '   '],
        environment: <String, String>{kStartupDataDirEnvVar: envPath},
        defaultSupportDirProvider: () async =>
            throw StateError('defaultSupportDirProvider must not be called'),
      );
      expect(
        resolvedFromEnv.source,
        StartupStorageRootSource.environmentVariable,
      );
      expect(resolvedFromEnv.directory.path, Directory(envPath).absolute.path);

      final defaultPath = p.join(tempRoot.path, 'default_fallback');
      final resolvedFromDefault = await resolveStartupStorageRoot(
        args: const <String>['--data-dir=   '],
        environment: const <String, String>{kStartupDataDirEnvVar: '  \t '},
        defaultSupportDirProvider: () async => Directory(defaultPath),
      );
      expect(
        resolvedFromDefault.source,
        StartupStorageRootSource.defaultSupportDirectory,
      );
      expect(resolvedFromDefault.directory.path, defaultPath);
      expect(Directory(defaultPath).existsSync(), isTrue);
    });

    test('fails fast when override path is an existing regular file', () async {
      final blockerFile = File(p.join(tempRoot.path, 'occupied_file'));
      await blockerFile.writeAsString('not a directory');

      await expectLater(
        () => resolveStartupStorageRoot(
          args: <String>['--data-dir', blockerFile.path],
          environment: const <String, String>{},
          defaultSupportDirProvider: () async =>
              throw StateError('defaultSupportDirProvider must not be called'),
        ),
        throwsA(isA<FileSystemException>()),
      );
    });
  });

  group('Headless startup isolation proof', () {
    test(
        'extracts bundled lexicon + Octanove CSV and bootstraps split-DB strictly inside --data-dir',
        () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final isolatedPath = p.join(tempRoot.path, 'isolated_qa', 'run1');
      var defaultCalls = 0;

      final resolved = await resolveStartupStorageRoot(
        args: <String>['--data-dir', isolatedPath],
        environment: const <String, String>{},
        defaultSupportDirProvider: () async {
          defaultCalls++;
          throw StateError('defaultSupportDirProvider must not be called');
        },
      );
      expect(defaultCalls, 0);

      final baseEnLexicon = await loadBundledBaseEnLexicon(resolved.directory);
      final root = await bootstrapEchoCompositionRoot(
        storageRoot: resolved.directory,
        baseEnLexicon: baseEnLexicon,
        mediaEngine: FakeMediaEngine(),
        playbackTransport: InMemoryPlaybackTransportPort(),
        hostOs: HostOperatingSystem.windows,
        hostFormFactor: DeviceFormFactor.desktop,
        animateDictationBreathing: false,
      );
      addTearDown(root.dispose);
      addTearDown(baseEnLexicon.close);

      expect(
        File(p.join(isolatedPath, 'en_base_lexicon.sqlite')).existsSync(),
        isTrue,
      );
      expect(
        File(
          p.join(
            isolatedPath,
            'isolated_cc_by_sa',
            'octanove',
            'octanove-vocabulary-profile-c1c2-1.0.csv',
          ),
        ).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(isolatedPath, 'global.sqlite')).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(isolatedPath, 'study_en.sqlite')).existsSync(),
        isTrue,
      );
    });
  });
}
