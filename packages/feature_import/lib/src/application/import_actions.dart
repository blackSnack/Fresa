import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:riverpod/riverpod.dart';

import 'import_providers.dart';
import 'import_view_models.dart';
import 'import_vm_mappers.dart';
import 'local_media_scanner.dart';
import 'media_path_classifier.dart';
import 'natural_sort.dart';

/// Pure-Dart remote path normalization delegated to `engine_vfs` so UI stays
/// free of `engine_*` imports.
String normalizeBrowserPath(String rawPath) => normalizeRemotePath(rawPath);

/// Pure-Dart UI action facade for local single/batch/series import and dynamic
/// subtitle language matching via [LanguagePackRegistry].
final class ImportLocalActions {
  const ImportLocalActions({
    required ImportDataPort importPort,
    required LocalMediaPicker mediaPicker,
    required LocalFolderPicker folderPicker,
    required LocalGalleryPicker galleryPicker,
    required String activeLanguageCode,
    required LanguagePackRegistry? languageRegistry,
  })  : _importPort = importPort,
        _mediaPicker = mediaPicker,
        _folderPicker = folderPicker,
        _galleryPicker = galleryPicker,
        _activeLanguageCode = activeLanguageCode,
        _languageRegistry = languageRegistry;

  final ImportDataPort _importPort;
  final LocalMediaPicker _mediaPicker;
  final LocalFolderPicker _folderPicker;
  final LocalGalleryPicker _galleryPicker;
  final String _activeLanguageCode;
  final LanguagePackRegistry? _languageRegistry;

  SubtitleLanguageMatchVm matchSubtitleStatus(String? subtitleName) {
    final clean = subtitleName?.trim();
    if (clean == null || clean.isEmpty) {
      return const SubtitleLanguageMatchVm(
        inferredLanguageCode: null,
        isMatched: false,
      );
    }
    final registry = _languageRegistry;
    if (registry == null) {
      return const SubtitleLanguageMatchVm(
        inferredLanguageCode: 'und',
        isMatched: false,
      );
    }
    final inferred = registry.inferKnownLanguageTagFromFileName(clean);
    final activePack = registry.byCode(_activeLanguageCode);
    final matched = activePack != null &&
        inferred != 'und' &&
        activePack.matchesSubtitleTag(inferred);
    return SubtitleLanguageMatchVm(
      inferredLanguageCode: inferred,
      isMatched: matched,
    );
  }

  Future<Result<BatchImportSummaryVm?, EchoError>> pickAndIngestFiles({
    required String mediaType,
    bool useGallery = false,
  }) async {
    final PickedLocalFiles? picked;
    try {
      picked = useGallery
          ? await _galleryPicker()
          : await _mediaPicker(mediaType: mediaType, allowMultiple: true);
    } on Object catch (e) {
      return Err<BatchImportSummaryVm?, EchoError>(
        EchoError(
          code: EchoErrorCode.unknown,
          message: e.toString(),
          cause: e,
        ),
      );
    }
    if (picked == null) {
      return const Ok<BatchImportSummaryVm?, EchoError>(null);
    }
    if (picked.filePaths.isEmpty) {
      if (picked.failedCount > 0) {
        return Err<BatchImportSummaryVm?, EchoError>(
          EchoError(
            code: EchoErrorCode.unknown,
            message: picked.failureMessage ??
                '有 ${picked.failedCount} 个所选文件无法读取',
          ),
        );
      }
      return const Ok<BatchImportSummaryVm?, EchoError>(null);
    }
    final res = await _importPort.importPickedFiles(
      picked,
      fallbackMediaType: mediaType,
      targetLanguageCode: _activeLanguageCode,
    );
    return res.map((raw) {
      final vm = batchImportResultToVm(raw);
      if (picked!.failedCount == 0 && picked.failureMessage == null) {
        return vm;
      }
      return BatchImportSummaryVm(
        importedMediaIds: vm.importedMediaIds,
        duplicatePaths: vm.duplicatePaths,
        autoBoundSubtitleCount: vm.autoBoundSubtitleCount,
        matchPreviews: vm.matchPreviews,
        pickerFailedCount: picked.failedCount,
        pickerFailureMessage: picked.failureMessage,
      );
    });
  }

  Future<SeriesDraftSelectionVm> pickSeriesFromFolder() async {
    final dirPath = await _folderPicker();
    if (dirPath == null || dirPath.isEmpty) {
      return const SeriesDraftSelectionVm();
    }
    final scanned = LocalMediaScanner.scanDirectoryNonRecursive(dirPath);
    if (scanned.isEmpty) {
      return const SeriesDraftSelectionVm(
        errorMessage: '该文件夹当前层级未发现受支持的视频或音频文件',
      );
    }
    final drafts = scanned.map(scannedMediaToDraftVm).toList()
      ..sort((a, b) => NaturalSort.compare(a.title, b.title));
    return SeriesDraftSelectionVm(
      suggestedTitle: NaturalSort.inferSeriesTitle(
        drafts.map((d) => d.title).toList(growable: false),
        folderName: MediaPathClassifier.basenameOf(dirPath),
      ),
      browseDirectory: dirPath,
      drafts: drafts,
    );
  }

  Future<SeriesDraftSelectionVm> pickSeriesFromFiles() async {
    final picked = await _mediaPicker(mediaType: 'video', allowMultiple: true);
    if (picked == null || picked.filePaths.isEmpty) {
      return const SeriesDraftSelectionVm();
    }
    final subPaths = picked.filePaths
        .where(MediaPathClassifier.isSubtitleFile)
        .toList(growable: false);
    final drafts = <SeriesEpisodeDraftVm>[];
    String? browseDir;
    for (final filePath in picked.filePaths) {
      if (MediaPathClassifier.isSubtitleFile(filePath)) continue;
      final type = MediaPathClassifier.classifyMediaType(filePath) ?? 'video';
      browseDir ??= MediaPathClassifier.dirnameOf(filePath);
      drafts.add(
        SeriesEpisodeDraftVm(
          filePath: filePath,
          title: MediaPathClassifier.stemOf(
            MediaPathClassifier.basenameOf(filePath),
          ),
          mediaType: type,
          sidecarSubtitlePath: LocalMediaScanner.findMatchingSidecarSubtitle(
            filePath,
            companionSubtitlePaths: subPaths,
          ),
        ),
      );
    }
    if (drafts.isEmpty) {
      return const SeriesDraftSelectionVm(
        errorMessage: '未选择有效的分集媒体文件',
      );
    }
    drafts.sort((a, b) => NaturalSort.compare(a.title, b.title));
    return SeriesDraftSelectionVm(
      suggestedTitle: NaturalSort.inferSeriesTitle(
        drafts.map((d) => d.title).toList(growable: false),
      ),
      browseDirectory: browseDir,
      drafts: drafts,
    );
  }

  Future<Result<AppendEpisodesResultVm?, EchoError>>
      pickAndAppendLocalEpisodes(String containerId) async {
    final selection = await pickSeriesFromFiles();
    if (selection.isCancelled) {
      return const Ok<AppendEpisodesResultVm?, EchoError>(null);
    }
    if (selection.errorMessage != null) {
      return Err<AppendEpisodesResultVm?, EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: selection.errorMessage == '未选择有效的分集媒体文件'
              ? '未选择有效的媒体文件'
              : selection.errorMessage!,
        ),
      );
    }
    final res = await appendEpisodesToSeries(
      containerId: containerId,
      candidates: selection.drafts,
      lastBrowseDir: selection.browseDirectory,
      deferMetadataProbe: true,
    );
    return res.map((v) => v);
  }

  Future<Result<bool, EchoError>> isContainerNameTaken(
    String title, {
    String kind = 'series',
  }) =>
      _importPort.isContainerNameTaken(title, kind: kind);

  Future<Result<List<ExistingSeriesSummaryVm>, EchoError>>
      listExistingSeries() async {
    final res = await _importPort.listExistingSeries();
    return res.map(
      (items) => items.map(existingSeriesToVm).toList(growable: false),
    );
  }

  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraftVm> episodes,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) =>
      _importPort.createVirtualSeries(
        title: title,
        episodes:
            episodes.map(seriesEpisodeDraftFromVm).toList(growable: false),
        lastBrowseDir: lastBrowseDir,
        deferMetadataProbe: deferMetadataProbe,
      );

  Future<Result<AppendEpisodesResultVm, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraftVm> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async {
    final res = await _importPort.appendEpisodesToSeries(
      containerId: containerId,
      candidates:
          candidates.map(seriesEpisodeDraftFromVm).toList(growable: false),
      lastBrowseDir: lastBrowseDir,
      deferMetadataProbe: deferMetadataProbe,
    );
    return res.map(appendEpisodesResultToVm);
  }
}

/// Active directory browsing session isolating `RemoteBrowserView` from
/// `VfsAdapter` and `engine_vfs`.
final class RemoteBrowserSession {
  RemoteBrowserSession({
    required VfsConnectionConfig connection,
    required RemoteConnectionStore connections,
    required VfsAdapterFactory adapterFactory,
    required ImportDataPort importPort,
  })  : _connection = connection,
        _connections = connections,
        _adapterFactory = adapterFactory,
        _importPort = importPort;

  final VfsConnectionConfig _connection;
  final RemoteConnectionStore _connections;
  final VfsAdapterFactory _adapterFactory;
  final ImportDataPort _importPort;
  VfsAdapter? _adapter;

  Future<Result<VfsAdapter, EchoError>> _ensureAdapter() async {
    final cached = _adapter;
    if (cached != null) return Ok<VfsAdapter, EchoError>(cached);
    final credsRes = await _connections.loadCredentials(_connection.id);
    if (credsRes.isErr) {
      return Err<VfsAdapter, EchoError>(credsRes.errorOrNull!);
    }
    final adapter = _adapterFactory(_connection, credsRes.valueOrNull);
    _adapter = adapter;
    return Ok<VfsAdapter, EchoError>(adapter);
  }

  Future<Result<List<VfsEntry>, EchoError>> listDirectory(
    String dirPath, {
    required bool persistLastDir,
  }) async {
    final norm = normalizeRemotePath(dirPath);
    if (persistLastDir) {
      await _connections.updateLastBrowseDir(_connection.id, norm);
    }
    final adapterRes = await _ensureAdapter();
    if (adapterRes.isErr) {
      return Err<List<VfsEntry>, EchoError>(adapterRes.errorOrNull!);
    }
    return adapterRes.valueOrNull!.listDirectory(norm);
  }

  VfsEntry? findMatchingSubtitle(
    VfsEntry mediaEntry,
    List<VfsEntry> siblingEntries,
  ) {
    VfsEntry? best;
    var bestScore = 0;
    for (final candidate in siblingEntries) {
      if (candidate.isDirectory) continue;
      final score = MediaPathClassifier.subtitleMatchPriority(
        mediaEntry.name,
        candidate.name,
      );
      if (score > bestScore) {
        bestScore = score;
        best = candidate;
      }
    }
    return best;
  }

  Future<({Uint8List? bytes, String? fileName})> _fetchSidecarBytes(
    VfsAdapter adapter,
    VfsEntry mediaEntry,
    List<VfsEntry> siblingEntries,
  ) async {
    final subEntry = findMatchingSubtitle(mediaEntry, siblingEntries);
    if (subEntry == null) return (bytes: null, fileName: null);
    final res = await adapter.readFileBytes(subEntry.path);
    return res.fold(
      onOk: (bytes) => (bytes: bytes, fileName: subEntry.name),
      onErr: (_) => (bytes: null, fileName: null),
    );
  }

  Future<Result<({String mediaId, String? subtitleFileName}), EchoError>>
      importSingleFile(
    VfsEntry entry,
    List<VfsEntry> siblingEntries,
  ) async {
    final mediaType = MediaPathClassifier.classifyMediaType(entry.name);
    if (mediaType == null) {
      return const Err<({String mediaId, String? subtitleFileName}), EchoError>(
        EchoError(
          code: EchoErrorCode.invalidInput,
          message: '不支持作为独立音频/视频导入的文件类型',
        ),
      );
    }
    final adapterRes = await _ensureAdapter();
    if (adapterRes.isErr) {
      return Err<({String mediaId, String? subtitleFileName}), EchoError>(
        adapterRes.errorOrNull!,
      );
    }
    final adapter = adapterRes.valueOrNull!;
    final sub = await _fetchSidecarBytes(adapter, entry, siblingEntries);
    final sourceUri =
        entry.downloadUri?.toString() ?? '${_connection.endpointUrl}${entry.path}';
    final res = await _importPort.importRemoteMedia(
      sourceScheme: _connection.protocol.dbValue,
      sourceUri: sourceUri,
      title: MediaPathClassifier.stemOf(entry.name),
      mediaType: mediaType,
      sourceConnId: _connection.id,
      sidecarSubtitleBytes: sub.bytes,
      sidecarSubtitleFileName: sub.fileName,
    );
    return res.map((id) => (mediaId: id, subtitleFileName: sub.fileName));
  }

  Future<List<SeriesEpisodeDraftVm>> buildDrafts(
    List<VfsEntry> mediaEntries,
    List<VfsEntry> siblingEntries,
  ) async {
    final adapterRes = await _ensureAdapter();
    if (adapterRes.isErr) return const <SeriesEpisodeDraftVm>[];
    final adapter = adapterRes.valueOrNull!;
    final sorted = List<VfsEntry>.from(mediaEntries)
      ..sort((a, b) => NaturalSort.compare(a.name, b.name));
    final drafts = <SeriesEpisodeDraftVm>[];
    for (final ep in sorted) {
      final type = MediaPathClassifier.classifyMediaType(ep.name) ?? 'video';
      final sub = await _fetchSidecarBytes(adapter, ep, siblingEntries);
      final uri =
          ep.downloadUri?.toString() ?? '${_connection.endpointUrl}${ep.path}';
      drafts.add(
        SeriesEpisodeDraftVm(
          filePath: uri,
          title: MediaPathClassifier.stemOf(ep.name),
          mediaType: type,
          sourceScheme: _connection.protocol.dbValue,
          sourceConnId: _connection.id,
          preloadedSubtitleBytes: sub.bytes,
          preloadedSubtitleFileName: sub.fileName,
        ),
      );
    }
    return drafts;
  }
}

/// Pure-Dart UI action facade for saved remote connections and VFS browsing.
final class ImportRemoteActions {
  const ImportRemoteActions({
    required RemoteConnectionStore connections,
    required VfsAdapterFactory adapterFactory,
    required ImportDataPort importPort,
  })  : _connections = connections,
        _adapterFactory = adapterFactory,
        _importPort = importPort;

  final RemoteConnectionStore _connections;
  final VfsAdapterFactory _adapterFactory;
  final ImportDataPort _importPort;

  Future<Result<List<VfsConnectionConfig>, EchoError>> listConnections({
    VfsProtocol? protocol,
  }) =>
      _connections.listConnections(protocol: protocol);

  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(String id) =>
      _connections.getConnection(id);

  Future<Result<VfsConnectionConfig, EchoError>> saveConnection({
    String? id,
    required VfsProtocol protocol,
    required String name,
    required String endpointUrl,
    VfsCredentials? credentials,
    bool clearCredentials = false,
  }) =>
      _connections.saveConnection(
        id: id,
        protocol: protocol,
        name: name,
        endpointUrl: endpointUrl,
        credentials: credentials,
        clearCredentials: clearCredentials,
      );

  Future<Result<void, EchoError>> deleteConnection(String id) =>
      _connections.deleteConnection(id);

  Future<Result<void, EchoError>> testSavedConnection(
    VfsConnectionConfig conn,
  ) async {
    final credsRes = await _connections.loadCredentials(conn.id);
    if (credsRes.isErr) {
      return Err<void, EchoError>(credsRes.errorOrNull!);
    }
    final adapter = _adapterFactory(conn, credsRes.valueOrNull);
    return adapter.testConnection();
  }

  Result<String, EchoError> validateEndpointUrl({
    required VfsProtocol protocol,
    required String rawUrl,
  }) {
    if (protocol == VfsProtocol.smb) {
      return validateSmbUrl(rawUrl).map((endpoint) => endpoint.canonicalUrl);
    }
    return validateHttpUrl(rawUrl).map((uri) => uri.toString());
  }

  Future<Result<void, EchoError>> testDraftConnection({
    required VfsProtocol protocol,
    required String name,
    required String normalizedUrl,
    String? existingConnectionId,
    bool existingHasCredentials = false,
    bool anonymous = false,
    VfsCredentials? inputCredentials,
  }) async {
    VfsCredentials? creds;
    if (!(protocol == VfsProtocol.smb && anonymous)) {
      if (inputCredentials != null) {
        creds = inputCredentials;
      } else if (existingConnectionId != null && existingHasCredentials) {
        final loaded = await _connections.loadCredentials(existingConnectionId);
        creds = loaded.valueOrNull;
      }
    }
    final draftConfig = VfsConnectionConfig(
      id: existingConnectionId ?? 'draft-test',
      protocol: protocol,
      name: name.trim(),
      endpointUrl: normalizedUrl,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      hasCredentials: creds != null,
    );
    final adapter = _adapterFactory(draftConfig, creds);
    return adapter.testConnection();
  }

  RemoteBrowserSession createBrowserSession(VfsConnectionConfig connection) {
    return RemoteBrowserSession(
      connection: connection,
      connections: _connections,
      adapterFactory: _adapterFactory,
      importPort: _importPort,
    );
  }
}

/// Pure-Dart UI action facade for RSS podcast feed parsing and subscription.
final class ImportRssActions {
  const ImportRssActions({
    required RssPodcastService rssService,
    required RemoteConnectionStore connections,
  })  : _rssService = rssService,
        _connections = connections;

  final RssPodcastService _rssService;
  final RemoteConnectionStore _connections;

  Future<Result<RemotePodcastFeedVm, EchoError>> fetchFeed(
    String feedUrl,
  ) async {
    final res = await _rssService.fetchFeed(feedUrl);
    return res.map(podcastFeedToVm);
  }

  Future<Result<String, EchoError>> subscribePodcast(
    RemotePodcastFeedVm feed, {
    String? customTitle,
  }) =>
      _rssService.subscribePodcast(
        podcastFeedFromVm(feed),
        customTitle: customTitle,
      );

  Future<Result<List<String>, EchoError>> importSelectedEpisodes(
    RemotePodcastFeedVm feed, {
    required Set<String> selectedEnclosureUrls,
  }) =>
      _rssService.importSelectedEpisodes(
        podcastFeedFromVm(feed),
        selectedEnclosureUrls: selectedEnclosureUrls,
      );

  Future<Result<void, EchoError>> deleteSavedSource(String connectionId) =>
      _connections.deleteConnection(connectionId);
}

/// Pure-Dart UI action facade for direct stream URL validation & import.
final class ImportStreamActions {
  const ImportStreamActions({
    required StreamUrlValidator validator,
    required ImportDataPort importPort,
  })  : _validator = validator,
        _importPort = importPort;

  final StreamUrlValidator _validator;
  final ImportDataPort _importPort;

  Future<Result<StreamProbeVm, EchoError>> validateUrl(String rawUrl) async {
    final res = await _validator.validate(rawUrl);
    return res.map(streamProbeToVm);
  }

  Future<Result<String, EchoError>> importStream({
    required StreamProbeVm probe,
    required String title,
  }) {
    final cleanTitle = title.trim().isNotEmpty ? title.trim() : probe.title;
    return _importPort.importRemoteMedia(
      sourceScheme: 'stream',
      sourceUri: probe.canonicalUri.toString(),
      title: cleanTitle,
      mediaType: probe.mediaType,
    );
  }
}

final importLocalActionsProvider = Provider<ImportLocalActions>((ref) {
  return ImportLocalActions(
    importPort: ref.watch(importDataPortProvider),
    mediaPicker: ref.watch(localMediaPickerProvider),
    folderPicker: ref.watch(localFolderPickerProvider),
    galleryPicker: ref.watch(localGalleryPickerProvider),
    activeLanguageCode: ref.watch(importActiveLanguageCodeProvider),
    languageRegistry: ref.watch(languagePackRegistryProvider),
  );
});

final importRemoteActionsProvider = Provider<ImportRemoteActions>((ref) {
  return ImportRemoteActions(
    connections: ref.watch(remoteConnectionStoreProvider),
    adapterFactory: ref.watch(vfsAdapterFactoryProvider),
    importPort: ref.watch(importDataPortProvider),
  );
});

final importRssActionsProvider = Provider<ImportRssActions>((ref) {
  return ImportRssActions(
    rssService: ref.watch(rssPodcastServiceProvider),
    connections: ref.watch(remoteConnectionStoreProvider),
  );
});

final importStreamActionsProvider = Provider<ImportStreamActions>((ref) {
  return ImportStreamActions(
    validator: ref.watch(streamUrlValidatorProvider),
    importPort: ref.watch(importDataPortProvider),
  );
});
