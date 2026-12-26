import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:core_foundation/core_foundation.dart';
import 'package:crypto/crypto.dart';
import 'package:engine_language/context_gloss_ports.dart';
import 'package:path/path.dart' as p;

import 'storage_paths.dart';

/// Default total on-disk footprint cap per language pack (100 MiB, ADR-0009 §5),
/// covering `manifest.json`, `NOTICE`, and all declared payload files.
const int kSemanticPackDefaultMaxExpandedBytes = 100 * 1024 * 1024;

const int _kMaxManifestBytes = 1024 * 1024;
const int _kMaxNoticeBytes = 2 * 1024 * 1024;
const int _kMaxFilterDataBytes = 8 * 1024 * 1024;

/// Languages with semantic resource pack support in Stage 2.95 F2/F3.
///
/// Non-English languages (`es`/`ja`/`zh`/`ko`) return
/// [ResourceUnavailableReason.unsupportedLanguage] with zero fallback.
final Set<StudyLibraryId> kDefaultSupportedSemanticPackLanguages =
    Set<StudyLibraryId>.unmodifiable(<StudyLibraryId>{StudyLibraryId.en});

/// Callback clearing a study library's derived `cue_gloss_cache` table during
/// zero-damage pack uninstall (ADR-0009 §5).
typedef ClearCueGlossCacheCallback = Future<Result<int, EchoError>> Function(
  StudyLibraryId studyLanguage,
);

/// Pure transport hook populating [stagingDir] during [installFromDownload].
///
/// Implementations should abort streaming once total bytes written exceed
/// [maxExpandedBytes]. Every staged file is verified against `manifest.json`,
/// non-empty `NOTICE`, `filter_data.json`, and streaming SHA-256 digests before
/// atomic promotion.
typedef SemanticPackDownloadFetcher = Future<Result<void, EchoError>> Function({
  required StudyLibraryId studyLanguage,
  required Directory stagingDir,
  required int maxExpandedBytes,
  required CancelToken cancelToken,
  required void Function(TaskProgress progress) onProgress,
});

final class _SingleDigestSink implements Sink<Digest> {
  Digest? digest;

  @override
  void add(Digest data) {
    digest = data;
  }

  @override
  void close() {}
}

final class _VerifiedPackPayload {
  const _VerifiedPackPayload({
    required this.manifest,
    required this.filterData,
  });

  final LanguageResourcePackManifest manifest;
  final LanguageFilterPackData filterData;
}

final class _VerifiedPackScope {
  final Map<StudyLibraryId, ({int generation, _VerifiedPackPayload payload})>
      verifiedByLanguage =
      <StudyLibraryId, ({int generation, _VerifiedPackPayload payload})>{};
}

/// Concrete filesystem adapter implementing [LanguageResourcePackPort] in a
/// rebuildable directory physically isolated from `study_<lang>.sqlite` and CAS
/// asset pools (ADR-0007, ADR-0009 §5).
final class SemanticResourcePackManager implements LanguageResourcePackPort {
  SemanticResourcePackManager({
    required this.packsRootDir,
    required this.onClearCueGlossCache,
    Set<StudyLibraryId>? supportedLanguages,
    Iterable<Directory> isolatedDirs = const <Directory>[],
    this.maxExpandedBytes = kSemanticPackDefaultMaxExpandedBytes,
  })  : supportedLanguages = Set<StudyLibraryId>.unmodifiable(
          supportedLanguages ?? kDefaultSupportedSemanticPackLanguages,
        ),
        _isolatedDirs = List<Directory>.unmodifiable(isolatedDirs);

  static const Set<String> _forbiddenDirNamesLower = <String>{
    'persistentassets',
    'shareddownloads',
  };

  final Object _verifiedScopeZoneKey = Object();
  int _generation = 0;
  int _fullVerificationCount = 0;

  /// Number of full on-disk directory scans + SHA-256 verifications performed
  /// by this manager instance. Exposed for verification and regression testing.
  int get fullVerificationCount => _fullVerificationCount;

  /// Explicitly invalidates any in-flight verified pack snapshot cached inside
  /// [runWithVerifiedPackScope], forcing the next lookup to re-verify on disk.
  void invalidateVerificationCache([StudyLibraryId? studyLanguage]) {
    _generation++;
    final scope = _currentVerifiedScope;
    if (scope == null) return;
    if (studyLanguage == null) {
      scope.verifiedByLanguage.clear();
    } else {
      scope.verifiedByLanguage.remove(studyLanguage);
    }
  }

  /// Runs [action] inside a verification-reuse scope bound to this manager.
  ///
  /// The first [inspectPack] or [loadFilterData] call for a language inside the
  /// scope performs full on-disk directory scanning, `NOTICE`, and streaming
  /// SHA-256 verification. Subsequent calls for the same language within the
  /// same scope and pack generation reuse that verified snapshot without
  /// re-hashing payloads. Any install, replacement, uninstall, verification
  /// failure, or [invalidateVerificationCache] immediately invalidates the
  /// snapshot and forces re-verification.
  Future<T> runWithVerifiedPackScope<T>(Future<T> Function() action) {
    if (_currentVerifiedScope != null) {
      return action();
    }
    final scope = _VerifiedPackScope();
    return runZoned<Future<T>>(
      action,
      zoneValues: <Object?, Object?>{_verifiedScopeZoneKey: scope},
    );
  }

  _VerifiedPackScope? get _currentVerifiedScope {
    final value = Zone.current[_verifiedScopeZoneKey];
    return value is _VerifiedPackScope ? value : null;
  }

  final Directory packsRootDir;

  /// Required cache-clearing hook invoked before deleting pack files on disk so
  /// uninstall cannot silently leave stale `cue_gloss_cache` entries behind.
  final ClearCueGlossCacheCallback onClearCueGlossCache;
  final Set<StudyLibraryId> supportedLanguages;
  final List<Directory> _isolatedDirs;

  /// Maximum total pack footprint on disk (including `manifest.json`, `NOTICE`,
  /// and all payload files declared in `fileSha256s`).
  final int maxExpandedBytes;

  final Map<StudyLibraryId, Future<void>> _languageLocks =
      <StudyLibraryId, Future<void>>{};

  /// Active pack directory for [studyLanguage].
  Directory packDirFor(StudyLibraryId studyLanguage) =>
      Directory(p.join(packsRootDir.path, studyLanguage.value));

  Directory get _stagingRootDir => Directory(p.join(packsRootDir.path, '.staging'));
  Directory get _stateDir => Directory(p.join(packsRootDir.path, '.state'));

  File _uninstalledMarkerFile(StudyLibraryId studyLanguage) =>
      File(p.join(_stateDir.path, '${studyLanguage.value}.uninstalled'));

  @override
  Future<Result<LanguageResourcePackAvailability, EchoError>> inspectPack(
    StudyLibraryId studyLanguage,
  ) async {
    final loaded = await _loadVerifiedPack(studyLanguage);
    if (loaded.isOk) {
      return Ok<LanguageResourcePackAvailability, EchoError>(
        LanguageResourcePackAvailability.available(
          manifest: loaded.valueOrNull!.manifest,
        ),
      );
    }
    final err = loaded.errorOrNull!;
    if (err.code == EchoErrorCode.resourceUnavailable &&
        err.cause is ResourceUnavailableReason) {
      return Ok<LanguageResourcePackAvailability, EchoError>(
        LanguageResourcePackAvailability.unavailable(
          studyLanguage: studyLanguage,
          reason: err.cause! as ResourceUnavailableReason,
        ),
      );
    }
    return Err<LanguageResourcePackAvailability, EchoError>(err);
  }

  @override
  Future<Result<LanguageFilterPackData, EchoError>> loadFilterData(
    StudyLibraryId studyLanguage,
  ) async {
    final loaded = await _loadVerifiedPack(studyLanguage);
    return loaded.map((v) => v.filterData);
  }

  /// Copies an unpacked pack from [sourceDir] into `.staging/`, verifies
  /// `manifest.json`, `NOTICE`, `filter_data.json`, and SHA-256 digests, and
  /// atomically promotes it into `<packsRootDir>/<lang>/`.
  TaskHandle<LanguageResourcePackManifest> installFromDirectory({
    required StudyLibraryId studyLanguage,
    required Directory sourceDir,
    CancelToken? cancelToken,
  }) {
    final token = cancelToken ?? CancelToken();
    return _startInstallTask(
      studyLanguage: studyLanguage,
      cancelToken: token,
      populateStaging: (stagingDir, emit) => _copySourceToStaging(
        sourceDir: sourceDir,
        stagingDir: stagingDir,
        cancelToken: token,
        onProgress: emit,
      ),
    );
  }

  /// Calls [fetcher] to populate `.staging/`, verifies every file and `NOTICE`
  /// strictly, and atomically promotes it into `<packsRootDir>/<lang>/`.
  TaskHandle<LanguageResourcePackManifest> installFromDownload({
    required StudyLibraryId studyLanguage,
    required SemanticPackDownloadFetcher fetcher,
    CancelToken? cancelToken,
  }) {
    final token = cancelToken ?? CancelToken();
    return _startInstallTask(
      studyLanguage: studyLanguage,
      cancelToken: token,
      populateStaging: (stagingDir, emit) async {
        final fetchRes = await fetcher(
          studyLanguage: studyLanguage,
          stagingDir: stagingDir,
          maxExpandedBytes: maxExpandedBytes,
          cancelToken: token,
          onProgress: emit,
        );
        if (fetchRes.isErr) return fetchRes;
        if (token.isCancelled) {
          return const Err<void, EchoError>(
            EchoError(
              code: EchoErrorCode.cancelled,
              message: 'Semantic resource pack download cancelled',
            ),
          );
        }
        return const Ok<void, EchoError>(null);
      },
    );
  }

  /// Clears `<lang>`'s `cue_gloss_cache` first, then deletes only
  /// `<packsRootDir>/<lang>/` asynchronously and records the uninstalled
  /// marker for supported languages. Never touches learning tables or CAS.
  @override
  Future<Result<void, EchoError>> uninstallPack(
    StudyLibraryId studyLanguage,
  ) =>
      _withLanguageLock(studyLanguage, () async {
        final isolationErr = await _checkRootAndMetaIsolation();
        if (isolationErr != null) {
          return Err<void, EchoError>(isolationErr);
        }

        final clearRes = await onClearCueGlossCache(studyLanguage);
        if (clearRes.isErr) {
          return Err<void, EchoError>(clearRes.errorOrNull!);
        }

        final removeErr = await _removeEntitySafelyAsync(
          packDirFor(studyLanguage).path,
          mustBeInside: packsRootDir,
        );
        if (removeErr != null) {
          invalidateVerificationCache(studyLanguage);
          return Err<void, EchoError>(removeErr);
        }

        invalidateVerificationCache(studyLanguage);

        if (supportedLanguages.contains(studyLanguage)) {
          try {
            await _stateDir.create(recursive: true);
            final marker = _uninstalledMarkerFile(studyLanguage);
            final markerType =
                await FileSystemEntity.type(marker.path, followLinks: false);
            if (markerType == FileSystemEntityType.link) {
              return Err<void, EchoError>(
                EchoError(
                  code: EchoErrorCode.storageError,
                  message: 'Refused to write symlinked uninstall marker: ${marker.path}',
                ),
              );
            }
            await marker.writeAsString(
              DateTime.now().toUtc().toIso8601String(),
            );
          } catch (e) {
            return Err<void, EchoError>(
              EchoError(
                code: EchoErrorCode.storageError,
                message:
                    'Failed to persist uninstalled marker for "${studyLanguage.value}"',
                cause: e,
              ),
            );
          }
        }
        return const Ok<void, EchoError>(null);
      });

  TaskHandle<LanguageResourcePackManifest> _startInstallTask({
    required StudyLibraryId studyLanguage,
    required CancelToken cancelToken,
    required Future<Result<void, EchoError>> Function(
      Directory stagingDir,
      void Function(TaskProgress progress) emit,
    ) populateStaging,
  }) {
    final controller = StreamController<TaskProgress>();
    void emit(TaskProgress progress) {
      if (!controller.isClosed) controller.add(progress);
    }

    final resultFuture = _runInstall(
      studyLanguage: studyLanguage,
      cancelToken: cancelToken,
      emit: emit,
      populateStaging: populateStaging,
    ).whenComplete(() {
      if (!controller.isClosed) unawaited(controller.close());
    });

    return TaskHandle<LanguageResourcePackManifest>(
      progress: controller.stream,
      result: resultFuture,
      cancelToken: cancelToken,
    );
  }

  Future<Result<_VerifiedPackPayload, EchoError>> _loadVerifiedPack(
    StudyLibraryId studyLanguage,
  ) async {
    final scope = _currentVerifiedScope;
    if (scope != null) {
      final cached = scope.verifiedByLanguage[studyLanguage];
      if (cached != null && cached.generation == _generation) {
        return Ok<_VerifiedPackPayload, EchoError>(cached.payload);
      }
      scope.verifiedByLanguage.remove(studyLanguage);
    }

    final generationAtStart = _generation;
    if (!supportedLanguages.contains(studyLanguage)) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.unsupportedLanguage,
          'Semantic resource packs are not supported for "${studyLanguage.value}"',
        ),
      );
    }

    final isolationErr = await _checkRootAndMetaIsolation();
    if (isolationErr != null) {
      return Err<_VerifiedPackPayload, EchoError>(isolationErr);
    }

    final packDir = packDirFor(studyLanguage);
    final entityType =
        await FileSystemEntity.type(packDir.path, followLinks: false);
    if (entityType == FileSystemEntityType.notFound) {
      if (await _hasOrphanedBackup(studyLanguage)) {
        return Err<_VerifiedPackPayload, EchoError>(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            'Interrupted swap backup detected for "${studyLanguage.value}"',
          ),
        );
      }
      final reason = await _hasUninstalledMarker(studyLanguage)
          ? ResourceUnavailableReason.packUninstalled
          : ResourceUnavailableReason.packMissing;
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          reason,
          'Semantic resource pack for "${studyLanguage.value}" is ${reason.dbValue}',
        ),
      );
    }
    if (entityType != FileSystemEntityType.directory) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Pack path for "${studyLanguage.value}" is not a regular directory',
        ),
      );
    }
    final verified = await _verifyPackDirectory(
      packDir: packDir,
      studyLanguage: studyLanguage,
    );
    if (verified.isOk && scope != null && _generation == generationAtStart) {
      scope.verifiedByLanguage[studyLanguage] = (
        generation: generationAtStart,
        payload: verified.valueOrNull!,
      );
    } else if (verified.isErr) {
      scope?.verifiedByLanguage.remove(studyLanguage);
    }
    return verified;
  }

  Future<Result<LanguageResourcePackManifest, EchoError>> _runInstall({
    required StudyLibraryId studyLanguage,
    required CancelToken cancelToken,
    required void Function(TaskProgress progress) emit,
    required Future<Result<void, EchoError>> Function(
      Directory stagingDir,
      void Function(TaskProgress progress) emit,
    ) populateStaging,
  }) async {
    if (cancelToken.isCancelled) {
      return const Err<LanguageResourcePackManifest, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: 'Semantic resource pack install cancelled before start',
        ),
      );
    }
    if (!supportedLanguages.contains(studyLanguage)) {
      return Err<LanguageResourcePackManifest, EchoError>(
        _unavailable(
          ResourceUnavailableReason.unsupportedLanguage,
          'Semantic resource packs are not supported for "${studyLanguage.value}"',
        ),
      );
    }

    return _withLanguageLock(studyLanguage, () async {
      final isolationErr = await _checkRootAndMetaIsolation();
      if (isolationErr != null) {
        return Err<LanguageResourcePackManifest, EchoError>(isolationErr);
      }

      await _stagingRootDir.create(recursive: true);
      final installId = UuidV4.generate();
      final stagingDir = Directory(
        p.join(_stagingRootDir.path, '${studyLanguage.value}-$installId'),
      );
      final backupDir = Directory(
        p.join(_stagingRootDir.path, 'backup-${studyLanguage.value}-$installId'),
      );
      var keepBackupForRecovery = false;

      try {
        await stagingDir.create(recursive: true);
        final populateRes = await populateStaging(stagingDir, emit);
        if (populateRes.isErr) {
          return Err<LanguageResourcePackManifest, EchoError>(
            populateRes.errorOrNull!,
          );
        }
        if (cancelToken.isCancelled) {
          return const Err<LanguageResourcePackManifest, EchoError>(
            EchoError(
              code: EchoErrorCode.cancelled,
              message: 'Semantic resource pack install cancelled before verify',
            ),
          );
        }

        final verified = await _verifyPackDirectory(
          packDir: stagingDir,
          studyLanguage: studyLanguage,
          cancelToken: cancelToken,
          onProgress: emit,
        );
        if (verified.isErr) {
          return Err<LanguageResourcePackManifest, EchoError>(
            verified.errorOrNull!,
          );
        }
        if (cancelToken.isCancelled) {
          return const Err<LanguageResourcePackManifest, EchoError>(
            EchoError(
              code: EchoErrorCode.cancelled,
              message: 'Semantic resource pack install cancelled before commit',
            ),
          );
        }

        final recheckErr = await _checkRootAndMetaIsolation();
        if (recheckErr != null) {
          return Err<LanguageResourcePackManifest, EchoError>(recheckErr);
        }

        final targetDir = packDirFor(studyLanguage);
        final targetType =
            await FileSystemEntity.type(targetDir.path, followLinks: false);
        var movedExistingToBackup = false;
        if (targetType == FileSystemEntityType.directory) {
          await targetDir.rename(backupDir.path);
          movedExistingToBackup = true;
        } else if (targetType != FileSystemEntityType.notFound) {
          final removeErr = await _removeEntitySafelyAsync(
            targetDir.path,
            mustBeInside: packsRootDir,
          );
          if (removeErr != null) {
            return Err<LanguageResourcePackManifest, EchoError>(removeErr);
          }
        }

        try {
          await stagingDir.rename(targetDir.path);
        } catch (commitError) {
          String? rollbackDetail;
          if (movedExistingToBackup) {
            try {
              await backupDir.rename(targetDir.path);
            } catch (rollbackError) {
              // Preserve the only known-good pack backup for recovery.
              keepBackupForRecovery = true;
              rollbackDetail =
                  ' (rollback failed; backup preserved at ${backupDir.path}: $rollbackError)';
            }
          }
          return Err<LanguageResourcePackManifest, EchoError>(
            EchoError(
              code: EchoErrorCode.storageError,
              message:
                  'Failed to commit pack for "${studyLanguage.value}"${rollbackDetail ?? ''}',
              cause: commitError,
            ),
          );
        }

        await StoragePaths.deleteFileAsync(_uninstalledMarkerFile(studyLanguage));
        invalidateVerificationCache(studyLanguage);
        final manifest = verified.valueOrNull!.manifest;
        emit(
          TaskProgress(
            completed: manifest.fileSha256s.length + 1,
            total: manifest.fileSha256s.length + 1,
            message: 'installed:${manifest.version}',
            isDone: true,
          ),
        );
        return Ok<LanguageResourcePackManifest, EchoError>(manifest);
      } catch (e) {
        return Err<LanguageResourcePackManifest, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message:
                'Unexpected error installing pack for "${studyLanguage.value}"',
            cause: e,
          ),
        );
      } finally {
        await _removeEntitySafelyAsync(
          stagingDir.path,
          mustBeInside: _stagingRootDir,
        );
        if (!keepBackupForRecovery) {
          await _removeEntitySafelyAsync(
            backupDir.path,
            mustBeInside: _stagingRootDir,
          );
        }
      }
    });
  }

  Future<Result<void, EchoError>> _copySourceToStaging({
    required Directory sourceDir,
    required Directory stagingDir,
    required CancelToken cancelToken,
    required void Function(TaskProgress progress) onProgress,
  }) async {
    final sourceType =
        await FileSystemEntity.type(sourceDir.path, followLinks: false);
    if (sourceType != FileSystemEntityType.directory) {
      return Err<void, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Source pack directory is missing or not a regular directory: ${sourceDir.path}',
        ),
      );
    }

    if (await _dirsOverlap(sourceDir, packsRootDir)) {
      return const Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Source pack directory must not overlap pack root',
        ),
      );
    }
    for (final iso in _isolatedDirs) {
      if (await _dirsOverlap(sourceDir, iso)) {
        return const Err<void, EchoError>(
          EchoError(
            code: EchoErrorCode.storageError,
            message: 'Source pack directory must not overlap isolated DB/CAS dir',
          ),
        );
      }
    }

    final files = <String>[];
    try {
      await for (final entity
          in sourceDir.list(recursive: true, followLinks: false)) {
        if (cancelToken.isCancelled) {
          return const Err<void, EchoError>(
            EchoError(code: EchoErrorCode.cancelled, message: 'Copy cancelled'),
          );
        }
        final type = await FileSystemEntity.type(entity.path, followLinks: false);
        if (type == FileSystemEntityType.link) {
          return Err<void, EchoError>(
            _unavailable(
              ResourceUnavailableReason.integrityCheckFailed,
              'Pack source contains forbidden symbolic link: ${entity.path}',
            ),
          );
        }
        if (type == FileSystemEntityType.file) {
          final rel = _relPosix(sourceDir.path, entity.path);
          if (rel != LanguageResourcePackManifest.manifestFileName &&
              rel != LanguageResourcePackManifest.noticeFileName &&
              !LanguageResourcePackManifest.isSafeRelativePackPath(rel)) {
            return Err<void, EchoError>(
              _unavailable(
                ResourceUnavailableReason.integrityCheckFailed,
                'Pack source contains unsafe relative path: "$rel"',
              ),
            );
          }
          files.add(rel);
        }
      }
    } catch (e) {
      return Err<void, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed enumerating source pack directory',
          cause: e,
        ),
      );
    }

    files.sort();
    var copiedBytes = 0;
    for (var i = 0; i < files.length; i++) {
      final rel = files[i];
      final srcFile = _resolveInside(sourceDir, rel);
      final dstFile = _resolveInside(stagingDir, rel);
      if (srcFile == null || dstFile == null) {
        return Err<void, EchoError>(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            'Pack source path escapes boundary: "$rel"',
          ),
        );
      }
      await dstFile.parent.create(recursive: true);
      final sink = dstFile.openWrite();
      try {
        await for (final chunk in srcFile.openRead()) {
          if (cancelToken.isCancelled) {
            return const Err<void, EchoError>(
              EchoError(code: EchoErrorCode.cancelled, message: 'Copy cancelled'),
            );
          }
          copiedBytes += chunk.length;
          if (copiedBytes > maxExpandedBytes) {
            return Err<void, EchoError>(
              _unavailable(
                ResourceUnavailableReason.integrityCheckFailed,
                'Pack footprint exceeds maxExpandedBytes ($maxExpandedBytes)',
              ),
            );
          }
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      onProgress(
        TaskProgress(completed: i + 1, total: files.length, message: 'copy:$rel'),
      );
    }
    return const Ok<void, EchoError>(null);
  }

  Future<Result<_VerifiedPackPayload, EchoError>> _verifyPackDirectory({
    required Directory packDir,
    required StudyLibraryId studyLanguage,
    CancelToken? cancelToken,
    void Function(TaskProgress progress)? onProgress,
  }) async {
    _fullVerificationCount++;
    final scanRes = await _scanPackEntries(packDir, cancelToken: cancelToken);
    if (scanRes.isErr) {
      return Err<_VerifiedPackPayload, EchoError>(scanRes.errorOrNull!);
    }
    final (:actualFiles, :actualDirs, :lowerToActual) = scanRes.valueOrNull!;

    const manifestName = LanguageResourcePackManifest.manifestFileName;
    const noticeName = LanguageResourcePackManifest.noticeFileName;
    const filterName = LanguageResourcePackManifest.filterDataFileName;

    if (!actualFiles.contains(manifestName)) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Missing required "$manifestName"',
        ),
      );
    }
    final manifestRes = await _readJsonObject(
      packDir: packDir,
      relPath: manifestName,
      maxBytes: _kMaxManifestBytes,
    );
    if (manifestRes.isErr) {
      return Err<_VerifiedPackPayload, EchoError>(manifestRes.errorOrNull!);
    }
    final (json: manifestJson, byteCount: manifestBytes) =
        manifestRes.valueOrNull!;
    final parsedManifest = LanguageResourcePackManifest.fromJson(manifestJson);
    if (parsedManifest.isErr) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Invalid manifest: ${parsedManifest.errorOrNull!.message}',
        ),
      );
    }
    final manifest = parsedManifest.valueOrNull!;
    if (manifest.studyLanguage != studyLanguage) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Manifest studyLanguage (${manifest.studyLanguage.value}) != "${studyLanguage.value}"',
        ),
      );
    }
    if (manifest.fileSha256s.isEmpty ||
        !manifest.fileSha256s.containsKey(filterName)) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Manifest must declare "$filterName" in fileSha256s',
        ),
      );
    }
    if (manifest.expandedBytes + manifestBytes > maxExpandedBytes) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Pack footprint exceeds maxExpandedBytes ($maxExpandedBytes)',
        ),
      );
    }

    final allowedFiles = <String>{
      manifestName,
      noticeName,
      ...manifest.fileSha256s.keys,
    };
    final allowedDirs = <String>{
      for (final filePath in manifest.fileSha256s.keys)
        ..._ancestorDirs(filePath),
    };
    if (actualFiles.any((f) => !allowedFiles.contains(f)) ||
        actualDirs.any((d) => !allowedDirs.contains(d))) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Unexpected unlisted file or directory inside semantic resource pack',
        ),
      );
    }
    // Ensure case-insensitive filesystems never alias two manifest keys onto one inode.
    for (final declared in allowedFiles) {
      if (lowerToActual[declared.toLowerCase()] != declared) {
        return Err<_VerifiedPackPayload, EchoError>(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            'Missing or case-aliased pack file: "$declared"',
          ),
        );
      }
    }

    final noticeRes = await _verifyNotice(packDir, manifest.noticeSha256);
    if (noticeRes.isErr) {
      return Err<_VerifiedPackPayload, EchoError>(noticeRes.errorOrNull!);
    }
    var totalPayloadBytes = noticeRes.valueOrNull!;

    final sortedPaths = manifest.fileSha256s.keys.toList(growable: false)..sort();
    final totalSteps = sortedPaths.length + 1;
    onProgress?.call(
      TaskProgress(completed: 1, total: totalSteps, message: 'verify:$noticeName'),
    );

    for (var i = 0; i < sortedPaths.length; i++) {
      final relPath = sortedPaths[i];
      final file = _resolveInside(packDir, relPath);
      if (file == null) {
        return Err<_VerifiedPackPayload, EchoError>(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            'Pack file escapes directory boundary: "$relPath"',
          ),
        );
      }
      final hashRes = await _streamSha256(file, cancelToken: cancelToken);
      if (hashRes.isErr) {
        return Err<_VerifiedPackPayload, EchoError>(hashRes.errorOrNull!);
      }
      final (:digest, :byteCount) = hashRes.valueOrNull!;
      if (digest != manifest.fileSha256s[relPath]) {
        return Err<_VerifiedPackPayload, EchoError>(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            'SHA-256 mismatch for "$relPath"',
          ),
        );
      }
      totalPayloadBytes += byteCount;
      if (totalPayloadBytes + manifestBytes > maxExpandedBytes) {
        return Err<_VerifiedPackPayload, EchoError>(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            'Pack footprint exceeds maxExpandedBytes ($maxExpandedBytes)',
          ),
        );
      }
      onProgress?.call(
        TaskProgress(completed: i + 2, total: totalSteps, message: 'verify:$relPath'),
      );
    }

    if (totalPayloadBytes != manifest.expandedBytes) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Expanded byte size mismatch (expected ${manifest.expandedBytes}, got $totalPayloadBytes)',
        ),
      );
    }

    final filterJsonRes = await _readJsonObject(
      packDir: packDir,
      relPath: filterName,
      maxBytes: _kMaxFilterDataBytes,
    );
    if (filterJsonRes.isErr) {
      return Err<_VerifiedPackPayload, EchoError>(filterJsonRes.errorOrNull!);
    }
    final filterRes = LanguageFilterPackData.fromJson(
      filterJsonRes.valueOrNull!.json,
      expectedStudyLanguage: studyLanguage,
    );
    if (filterRes.isErr) {
      return Err<_VerifiedPackPayload, EchoError>(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Invalid "$filterName": ${filterRes.errorOrNull!.message}',
        ),
      );
    }

    return Ok<_VerifiedPackPayload, EchoError>(
      _VerifiedPackPayload(
        manifest: manifest,
        filterData: filterRes.valueOrNull!,
      ),
    );
  }

  Future<
      Result<
          ({
            Set<String> actualFiles,
            Set<String> actualDirs,
            Map<String, String> lowerToActual,
          }),
          EchoError>> _scanPackEntries(
    Directory packDir, {
    CancelToken? cancelToken,
  }) async {
    final actualFiles = <String>{};
    final actualDirs = <String>{};
    final lowerToActual = <String, String>{};
    try {
      await for (final entity
          in packDir.list(recursive: true, followLinks: false)) {
        if (cancelToken?.isCancelled == true) {
          return const Err(
            EchoError(
              code: EchoErrorCode.cancelled,
              message: 'Semantic resource pack verification cancelled',
            ),
          );
        }
        final type = await FileSystemEntity.type(entity.path, followLinks: false);
        if (type == FileSystemEntityType.link) {
          return Err(
            _unavailable(
              ResourceUnavailableReason.integrityCheckFailed,
              'Semantic resource pack contains forbidden symlink: ${entity.path}',
            ),
          );
        }
        final rel = _relPosix(packDir.path, entity.path);
        if (type == FileSystemEntityType.file) {
          final lower = rel.toLowerCase();
          if (lowerToActual.containsKey(lower)) {
            return Err(
              _unavailable(
                ResourceUnavailableReason.integrityCheckFailed,
                'Case-colliding files inside pack: "$rel"',
              ),
            );
          }
          lowerToActual[lower] = rel;
          actualFiles.add(rel);
        } else if (type == FileSystemEntityType.directory) {
          actualDirs.add(rel);
        } else {
          return Err(
            _unavailable(
              ResourceUnavailableReason.integrityCheckFailed,
              'Unsupported filesystem entry inside pack: "$rel"',
            ),
          );
        }
      }
      return Ok(
        (
          actualFiles: actualFiles,
          actualDirs: actualDirs,
          lowerToActual: lowerToActual,
        ),
      );
    } catch (e) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Failed scanning semantic resource pack directory: $e',
        ),
      );
    }
  }

  Future<Result<int, EchoError>> _verifyNotice(
    Directory packDir,
    String expectedSha256,
  ) async {
    const noticeName = LanguageResourcePackManifest.noticeFileName;
    final noticeFile = _resolveInside(packDir, noticeName);
    if (noticeFile == null) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Invalid $noticeName path',
        ),
      );
    }
    final bytesRes = await _readBoundedBytes(noticeFile, _kMaxNoticeBytes);
    if (bytesRes.isErr) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Invalid $noticeName: ${bytesRes.errorOrNull!.message}',
        ),
      );
    }
    final bytes = bytesRes.valueOrNull!;
    try {
      if (utf8.decode(bytes, allowMalformed: false).trim().isEmpty) {
        return Err(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            '"$noticeName" must not be empty',
          ),
        );
      }
    } catch (e) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          '"$noticeName" is not valid UTF-8: $e',
        ),
      );
    }
    if (sha256.convert(bytes).toString() != expectedSha256) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          '"$noticeName" SHA-256 mismatch',
        ),
      );
    }
    return Ok<int, EchoError>(bytes.length);
  }

  Future<Result<({Map<String, dynamic> json, int byteCount}), EchoError>>
      _readJsonObject({
    required Directory packDir,
    required String relPath,
    required int maxBytes,
  }) async {
    final file = _resolveInside(packDir, relPath);
    if (file == null) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Invalid path for "$relPath"',
        ),
      );
    }
    final bytesRes = await _readBoundedBytes(file, maxBytes);
    if (bytesRes.isErr) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Invalid "$relPath": ${bytesRes.errorOrNull!.message}',
        ),
      );
    }
    final bytes = bytesRes.valueOrNull!;
    try {
      final decoded = jsonDecode(utf8.decode(bytes, allowMalformed: false));
      if (decoded is! Map<String, dynamic>) {
        return Err(
          _unavailable(
            ResourceUnavailableReason.integrityCheckFailed,
            '"$relPath" root must be a JSON object',
          ),
        );
      }
      return Ok((json: decoded, byteCount: bytes.length));
    } catch (e) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Corrupt "$relPath" JSON: $e',
        ),
      );
    }
  }

  Future<EchoError?> _checkRootAndMetaIsolation() async {
    final realRoot = await _resolveRealPath(packsRootDir);
    for (final seg in p.split(realRoot).map((s) => s.toLowerCase())) {
      if (_forbiddenDirNamesLower.contains(seg)) {
        return EchoError(
          code: EchoErrorCode.storageError,
          message:
              'Pack root must be isolated from CAS/SharedDownloads: ${packsRootDir.path}',
        );
      }
    }
    for (final isolated in _isolatedDirs) {
      if (await _dirsOverlap(packsRootDir, isolated)) {
        return EchoError(
          code: EchoErrorCode.storageError,
          message:
              'Pack root (${packsRootDir.path}) overlaps isolated dir (${isolated.path})',
        );
      }
    }

    final rootType =
        await FileSystemEntity.type(packsRootDir.path, followLinks: false);
    if (rootType == FileSystemEntityType.link ||
        rootType == FileSystemEntityType.file) {
      return EchoError(
        code: EchoErrorCode.storageError,
        message: 'Pack root must be a regular directory: ${packsRootDir.path}',
      );
    }
    for (final metaDir in <Directory>[_stagingRootDir, _stateDir]) {
      final metaType =
          await FileSystemEntity.type(metaDir.path, followLinks: false);
      if (metaType == FileSystemEntityType.link ||
          metaType == FileSystemEntityType.file) {
        return EchoError(
          code: EchoErrorCode.storageError,
          message: 'Pack metadata path must not be a symlink or file: ${metaDir.path}',
        );
      }
    }
    if (rootType == FileSystemEntityType.directory) {
      try {
        await for (final entity in packsRootDir.list(followLinks: false)) {
          final lower = p.basename(entity.path).toLowerCase();
          if (lower.endsWith('.sqlite') ||
              lower.endsWith('.sqlite-wal') ||
              lower.endsWith('.sqlite-shm') ||
              lower.endsWith('.db')) {
            return EchoError(
              code: EchoErrorCode.storageError,
              message:
                  'Pack root must not share a directory with SQLite DBs: ${entity.path}',
            );
          }
        }
      } catch (e) {
        return EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed inspecting pack root directory',
          cause: e,
        );
      }
    }
    return null;
  }

  Future<bool> _hasOrphanedBackup(StudyLibraryId studyLanguage) async {
    final type =
        await FileSystemEntity.type(_stagingRootDir.path, followLinks: false);
    if (type != FileSystemEntityType.directory) return false;
    final prefix = 'backup-${studyLanguage.value}-';
    await for (final entity in _stagingRootDir.list(followLinks: false)) {
      if (p.basename(entity.path).startsWith(prefix)) return true;
    }
    return false;
  }

  Future<bool> _hasUninstalledMarker(StudyLibraryId studyLanguage) async {
    final type = await FileSystemEntity.type(
      _uninstalledMarkerFile(studyLanguage).path,
      followLinks: false,
    );
    return type == FileSystemEntityType.file;
  }

  Future<Result<({String digest, int byteCount}), EchoError>> _streamSha256(
    File file, {
    CancelToken? cancelToken,
  }) async {
    final digestSink = _SingleDigestSink();
    final inputSink = sha256.startChunkedConversion(digestSink);
    var byteCount = 0;
    try {
      await for (final chunk in file.openRead()) {
        if (cancelToken?.isCancelled == true) {
          inputSink.close();
          return const Err(
            EchoError(
              code: EchoErrorCode.cancelled,
              message: 'SHA-256 verification cancelled',
            ),
          );
        }
        inputSink.add(chunk);
        byteCount += chunk.length;
      }
      inputSink.close();
      return Ok((digest: digestSink.digest.toString(), byteCount: byteCount));
    } catch (e) {
      return Err(
        _unavailable(
          ResourceUnavailableReason.integrityCheckFailed,
          'Failed reading pack file "${file.path}": $e',
        ),
      );
    }
  }

  Future<Result<List<int>, EchoError>> _readBoundedBytes(
    File file,
    int maxBytes,
  ) async {
    try {
      final length = await file.length();
      if (length > maxBytes) {
        return Err(
          EchoError(
            code: EchoErrorCode.invalidInput,
            message: 'File size ($length) exceeds limit ($maxBytes)',
          ),
        );
      }
      return Ok<List<int>, EchoError>(await file.readAsBytes());
    } catch (e) {
      return Err(
        EchoError(
          code: EchoErrorCode.storageError,
          message: 'Failed reading file "${file.path}": $e',
        ),
      );
    }
  }

  Future<T> _withLanguageLock<T>(
    StudyLibraryId studyLanguage,
    Future<T> Function() action,
  ) async {
    final previous = _languageLocks[studyLanguage] ?? Future<void>.value();
    final completer = Completer<void>();
    final chained = previous.then((_) => completer.future);
    _languageLocks[studyLanguage] = chained;
    await previous;
    try {
      return await action();
    } finally {
      completer.complete();
      if (identical(_languageLocks[studyLanguage], chained)) {
        unawaited(_languageLocks.remove(studyLanguage));
      }
    }
  }

  static Future<String> _resolveRealPath(Directory dir) async {
    var probe = p.normalize(p.absolute(dir.path));
    final missingSegments = <String>[];
    while (true) {
      final type = await FileSystemEntity.type(probe, followLinks: false);
      if (type != FileSystemEntityType.notFound) {
        final resolved = await Directory(probe).resolveSymbolicLinks();
        if (missingSegments.isEmpty) return p.normalize(resolved);
        return p.normalize(
          p.joinAll(<String>[resolved, ...missingSegments.reversed]),
        );
      }
      final parent = p.dirname(probe);
      if (parent == probe) return p.normalize(p.absolute(dir.path));
      missingSegments.add(p.basename(probe));
      probe = parent;
    }
  }

  static Future<bool> _dirsOverlap(Directory a, Directory b) async {
    final normA = p.canonicalize(await _resolveRealPath(a));
    final normB = p.canonicalize(await _resolveRealPath(b));
    return p.equals(normA, normB) ||
        p.isWithin(normA, normB) ||
        p.isWithin(normB, normA);
  }

  static File? _resolveInside(Directory root, String relPosixPath) {
    final candidate = File(p.joinAll(<String>[root.path, ...relPosixPath.split('/')]));
    return StoragePaths.isStrictlyInside(root, candidate) ? candidate : null;
  }

  static String _relPosix(String rootPath, String entityPath) => p.posix.normalize(
        p.relative(entityPath, from: rootPath).replaceAll(r'\', '/'),
      );

  static Iterable<String> _ancestorDirs(String relPosixPath) sync* {
    var parent = p.posix.dirname(relPosixPath);
    while (parent != '.' && parent != '/' && parent.isNotEmpty) {
      yield parent;
      parent = p.posix.dirname(parent);
    }
  }

  static Future<EchoError?> _removeEntitySafelyAsync(
    String targetPath, {
    required Directory mustBeInside,
  }) async {
    final normRoot = p.normalize(p.absolute(mustBeInside.path));
    final normTarget = p.normalize(p.absolute(targetPath));
    if (!p.isWithin(normRoot, normTarget)) {
      return EchoError(
        code: EchoErrorCode.storageError,
        message: 'Refused to delete path outside $normRoot: $normTarget',
      );
    }
    try {
      final type = await FileSystemEntity.type(targetPath, followLinks: false);
      switch (type) {
        case FileSystemEntityType.notFound:
          return null;
        case FileSystemEntityType.link:
          await Link(targetPath).delete();
          return null;
        case FileSystemEntityType.file:
          await StoragePaths.deleteFileAsync(File(targetPath));
          return null;
        case FileSystemEntityType.directory:
          await Directory(targetPath).delete(recursive: true);
          return null;
        case FileSystemEntityType.pipe:
        case FileSystemEntityType.unixDomainSock:
          await File(targetPath).delete();
          return null;
        default:
          return EchoError(
            code: EchoErrorCode.storageError,
            message: 'Unsupported filesystem entry at "$targetPath": $type',
          );
      }
    } on PathNotFoundException {
      return null;
    } catch (e) {
      return EchoError(
        code: EchoErrorCode.storageError,
        message: 'Failed removing pack path "$targetPath"',
        cause: e,
      );
    }
  }

  static EchoError _unavailable(ResourceUnavailableReason reason, String message) =>
      EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: message,
        cause: reason,
      );
}
