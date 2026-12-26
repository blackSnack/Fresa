import 'dart:io';

import 'package:adapter_storage/adapter_storage.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// Standalone F2 contract verification against a built Layer 0 + Tier-1
/// semantic resource pack (Issue #164).
///
/// Skips cleanly in CI when `FRESA_V34_PACK_DIR` is absent so no candidate pack
/// ever enters git or the base app bundle.
const int _kMaxPackBytes = 25 * 1024 * 1024;
const String _kExpectedVersion = '3.4.0-rc1-internal';

void main() {
  final packDirPath = Platform.environment['FRESA_V34_PACK_DIR'];
  final hasPack =
      packDirPath != null &&
      packDirPath.trim().isNotEmpty &&
      Directory(packDirPath).existsSync();

  test(
    'v3.4 internal candidate pack satisfies SemanticResourcePackManager v1 contract and <=25 MiB cap',
    () async {
      final tmp = await Directory.systemTemp.createTemp('fresa_v34_pack_test_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final packsRoot = Directory(p.join(tmp.path, 'packs'));
      final isolatedDbDir = Directory(p.join(tmp.path, 'study_dbs'));
      await isolatedDbDir.create(recursive: true);

      final clearedLanguages = <StudyLibraryId>[];
      final manager = SemanticResourcePackManager(
        packsRootDir: packsRoot,
        isolatedDirs: <Directory>[isolatedDbDir],
        maxExpandedBytes: _kMaxPackBytes,
        onClearCueGlossCache: (lang) async {
          clearedLanguages.add(lang);
          return const Ok<int, EchoError>(0);
        },
      );

      final sourceDir = Directory(packDirPath!);
      final installHandle = manager.installFromDirectory(
        studyLanguage: StudyLibraryId.en,
        sourceDir: sourceDir,
      );
      final installRes = await installHandle.result;
      expect(installRes.isOk, isTrue, reason: '${installRes.errorOrNull}');
      final manifest = installRes.valueOrNull!;
      expect(manifest.studyLanguage, StudyLibraryId.en);
      expect(manifest.version, _kExpectedVersion);
      expect(manifest.glossLanguage.canonical, 'zh-Hans');
      expect(
        manifest.fileSha256s.containsKey(
          'isolated_cc_by_sa/octanove/octanove-vocabulary-profile-c1c2-1.0.csv',
        ),
        isTrue,
      );
      expect(
        manifest.fileSha256s.containsKey('layer0/cefrj-vocabulary-profile-1.5.csv'),
        isTrue,
      );
      expect(
        manifest.fileSha256s.containsKey('gloss_db.sqlite'),
        isTrue,
      );

      final manifestFile = File(
        p.join(manager.packDirFor(StudyLibraryId.en).path, 'manifest.json'),
      );
      final totalWithManifest = manifest.expandedBytes + await manifestFile.length();
      expect(totalWithManifest, lessThanOrEqualTo(_kMaxPackBytes));

      final availRes = await manager.inspectPack(StudyLibraryId.en);
      expect(availRes.isOk, isTrue);
      expect(availRes.valueOrNull!.isAvailable, isTrue);

      final filterRes = await manager.loadFilterData(StudyLibraryId.en);
      expect(filterRes.isOk, isTrue, reason: '${filterRes.errorOrNull}');
      final fd = filterRes.valueOrNull!;
      expect(fd.filterWords.contains('hmm'), isTrue);
      expect(fd.uppercaseTechnicalAcronyms.contains('HMM'), isTrue);
      expect(fd.uppercaseTechnicalAcronyms.contains('hmm'), isFalse);
      expect(fd.abbreviationExclusions.contains('mr'), isTrue);

      // Zero-damage rollback/uninstall clears cache hook & pack dir only.
      final uninstallRes = await manager.uninstallPack(StudyLibraryId.en);
      expect(uninstallRes.isOk, isTrue, reason: '${uninstallRes.errorOrNull}');
      expect(clearedLanguages, equals(<StudyLibraryId>[StudyLibraryId.en]));
      expect(await manager.packDirFor(StudyLibraryId.en).exists(), isFalse);
      expect(await isolatedDbDir.exists(), isTrue);

      final afterRes = await manager.inspectPack(StudyLibraryId.en);
      expect(afterRes.isOk, isTrue);
      expect(afterRes.valueOrNull!.isAvailable, isFalse);
      expect(
        afterRes.valueOrNull!.unavailableReason,
        ResourceUnavailableReason.packUninstalled,
      );
    },
    skip: hasPack
        ? false
        : 'Set FRESA_V34_PACK_DIR to run local v3.4 pack contract test.',
  );

  test(
    'v3.4 internal candidate pack rejects tampered gloss_db.sqlite',
    () async {
      final tmp = await Directory.systemTemp.createTemp('fresa_v34_tamper_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final copiedPack = Directory(p.join(tmp.path, 'src'));
      await copiedPack.create(recursive: true);
      final sourceDir = Directory(packDirPath!);
      await for (final entity in sourceDir.list(recursive: true, followLinks: false)) {
        final rel = p.relative(entity.path, from: sourceDir.path);
        final dstPath = p.join(copiedPack.path, rel);
        if (entity is Directory) {
          await Directory(dstPath).create(recursive: true);
        } else if (entity is File) {
          await Directory(p.dirname(dstPath)).create(recursive: true);
          await entity.copy(dstPath);
        }
      }

      // Flip 1 byte in copied gloss_db.sqlite.
      final dbFile = File(p.join(copiedPack.path, 'gloss_db.sqlite'));
      final raf = await dbFile.open(mode: FileMode.append);
      await raf.writeByte(0x5A);
      await raf.close();

      final manager = SemanticResourcePackManager(
        packsRootDir: Directory(p.join(tmp.path, 'packs')),
        maxExpandedBytes: _kMaxPackBytes,
        onClearCueGlossCache: (_) async => const Ok<int, EchoError>(0),
      );
      final res = await manager
          .installFromDirectory(
            studyLanguage: StudyLibraryId.en,
            sourceDir: copiedPack,
          )
          .result;
      expect(res.isErr, isTrue);
      expect(
        res.errorOrNull!.cause,
        ResourceUnavailableReason.integrityCheckFailed,
      );
    },
    skip: hasPack
        ? false
        : 'Set FRESA_V34_PACK_DIR to run local v3.4 pack tamper test.',
  );
}
