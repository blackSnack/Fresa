import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_language/engine_language.dart';
import 'package:engine_library/engine_library.dart';
import 'package:engine_vfs/engine_vfs.dart';

/// Builds a synthetic 6th language pack (`fr`) to verify no 5-language
/// hardcoding remains in `feature_import`.
BaseLanguagePack buildSyntheticFrenchPack() {
  return const BaseLanguagePack(
    code: 'fr',
    displayNameZh: '法语',
    nativeName: 'Français',
    levels: <LanguageLevelEntry>[
      LanguageLevelEntry(
        cefrLevel: CefrLevel.a1,
        displayLabel: 'A1',
        descriptorZh: '入门',
      ),
      LanguageLevelEntry(
        cefrLevel: CefrLevel.b1,
        displayLabel: 'B1',
        descriptorZh: '中级',
      ),
    ],
    audioTagAliases: <String>{'fr', 'fra', 'fre', 'french', 'français'},
    subtitleTagAliases: <String>{'fr', 'fra', 'fre', 'french', '法语'},
    hasSemanticSupport: false,
  );
}

/// Deterministic pure-Dart test-only [CredentialCipher] used strictly in unit
/// tests (production AEAD cipher lives in `adapter_storage` / `adapter_sources`).
final class FakeCredentialCipher implements CredentialCipher {
  FakeCredentialCipher({Random? random}) : _random = random ?? Random(11);

  final Random _random;

  static int _checksum(Uint8List data, Uint8List key, Uint8List? aad) {
    var hash = 0x811c9dc5;
    for (final byte in <int>[...key, ...?aad, ...data]) {
      hash ^= byte;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return hash;
  }

  @override
  Uint8List seal(
    Uint8List plaintext, {
    required Uint8List key,
    Uint8List? aad,
  }) {
    final nonce = List<int>.generate(4, (_) => _random.nextInt(256));
    final body = Uint8List(plaintext.length);
    for (var i = 0; i < plaintext.length; i++) {
      body[i] = plaintext[i] ^ key[i % key.length] ^ nonce[i % nonce.length];
    }
    final payload = Uint8List.fromList(<int>[...nonce, ...body]);
    final tag = _checksum(payload, key, aad);
    return Uint8List.fromList(<int>[
      ...payload,
      (tag >> 24) & 0xff,
      (tag >> 16) & 0xff,
      (tag >> 8) & 0xff,
      tag & 0xff,
    ]);
  }

  @override
  Result<Uint8List, EchoError> open(
    Uint8List envelope, {
    required Uint8List key,
    Uint8List? aad,
  }) {
    if (envelope.length < 8) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '密文格式无效'),
      );
    }
    final payload = envelope.sublist(0, envelope.length - 4);
    final storedTag = (envelope[envelope.length - 4] << 24) |
        (envelope[envelope.length - 3] << 16) |
        (envelope[envelope.length - 2] << 8) |
        envelope[envelope.length - 1];
    if (_checksum(payload, key, aad) != storedTag) {
      return const Err<Uint8List, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '凭据校验失败'),
      );
    }
    final nonce = payload.sublist(0, 4);
    final body = payload.sublist(4);
    final plain = Uint8List(body.length);
    for (var i = 0; i < body.length; i++) {
      plain[i] = body[i] ^ key[i % key.length] ^ nonce[i % nonce.length];
    }
    return Ok<Uint8List, EchoError>(plain);
  }
}

final class FakeMediaRecord {
  FakeMediaRecord({
    required this.id,
    required this.mediaType,
    required this.title,
    required this.sourceScheme,
    required this.sourceUri,
    this.containerId,
    this.episodeOrder = 0,
    this.sourceConnId,
    this.sidecarSubtitleFileName,
  });

  final String id;
  final String mediaType;
  final String title;
  final String sourceScheme;
  String sourceUri;
  final String? containerId;
  final int episodeOrder;
  String? sourceConnId;
  String? sidecarSubtitleFileName;
}

final class FakeContainerRecord {
  FakeContainerRecord({
    required this.id,
    required this.kind,
    required this.title,
    this.rssConnId,
  });

  final String id;
  final String kind;
  final String title;
  String? rssConnId;
}

final class FakeImportDataPort implements ImportDataPort {
  FakeImportDataPort({
    this.eventBus,
    this.connections,
  });

  final DomainEventBus? eventBus;
  final FakeRemoteConnectionStore? connections;
  final List<FakeMediaRecord> mediaItems = <FakeMediaRecord>[];
  final List<FakeContainerRecord> containers = <FakeContainerRecord>[];
  String? lastBrowseDir;
  String? lastTargetLanguageCode;
  SingleBatchImportResult? nextBatchResult;
  int _nextId = 1;

  void seedContainer({
    required String id,
    required String kind,
    required String title,
    String? rssConnId,
  }) {
    containers.add(
      FakeContainerRecord(
        id: id,
        kind: kind,
        title: title,
        rssConnId: rssConnId,
      ),
    );
  }

  void seedEpisode({
    required String id,
    required String containerId,
    required String title,
    required String mediaType,
    required String sourceScheme,
    required String sourceUri,
    required int episodeOrder,
    String? sourceConnId,
  }) {
    mediaItems.add(
      FakeMediaRecord(
        id: id,
        containerId: containerId,
        title: title,
        mediaType: mediaType,
        sourceScheme: sourceScheme,
        sourceUri: sourceUri,
        episodeOrder: episodeOrder,
        sourceConnId: sourceConnId,
      ),
    );
  }

  @override
  Future<Result<String, EchoError>> importSingleMedia({
    required String filePath,
    required String mediaType,
    String? sidecarSubtitlePath,
    List<String> companionSubtitlePaths = const <String>[],
    int durationMs = 0,
  }) async {
    if (mediaItems.any((m) => m.sourceScheme == 'local' && m.sourceUri == filePath)) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.duplicatePath, message: '资料库中已存在'),
      );
    }
    final id = 'm_${_nextId++}';
    mediaItems.add(
      FakeMediaRecord(
        id: id,
        mediaType: mediaType,
        title: filePath.split(RegExp(r'[\\/]')).last,
        sourceScheme: 'local',
        sourceUri: filePath,
        sidecarSubtitleFileName: sidecarSubtitlePath,
      ),
    );
    eventBus?.emit(MediaLibraryChangedEvent(mediaId: id, reason: 'import_single'));
    return Ok<String, EchoError>(id);
  }

  @override
  Future<Result<String, EchoError>> importRemoteMedia({
    required String sourceScheme,
    required String sourceUri,
    required String title,
    required String mediaType,
    String? sourceConnId,
    int durationMs = 0,
    Uint8List? sidecarSubtitleBytes,
    String? sidecarSubtitleFileName,
  }) async {
    if (mediaItems.any(
      (m) => m.sourceScheme == sourceScheme && m.sourceUri == sourceUri,
    )) {
      return const Err<String, EchoError>(
        EchoError(code: EchoErrorCode.duplicatePath, message: '资料库中已存在'),
      );
    }
    final id = 'rm_${_nextId++}';
    mediaItems.add(
      FakeMediaRecord(
        id: id,
        mediaType: mediaType,
        title: title,
        sourceScheme: sourceScheme,
        sourceUri: sourceUri,
        sourceConnId: sourceConnId,
        sidecarSubtitleFileName: sidecarSubtitleFileName,
      ),
    );
    eventBus?.emit(MediaLibraryChangedEvent(mediaId: id, reason: 'import_remote'));
    return Ok<String, EchoError>(id);
  }

  @override
  Future<Result<SingleBatchImportResult, EchoError>> importPickedFiles(
    PickedLocalFiles picked, {
    String? fallbackMediaType,
    String? targetLanguageCode,
  }) async {
    lastTargetLanguageCode = targetLanguageCode;
    final preset = nextBatchResult;
    if (preset != null) {
      return Ok<SingleBatchImportResult, EchoError>(preset);
    }
    final imported = <String>[];
    final duplicates = <String>[];
    var boundSubs = 0;
    for (final path in picked.filePaths) {
      final lower = path.toLowerCase();
      if (lower.endsWith('.srt') ||
          lower.endsWith('.vtt') ||
          lower.endsWith('.ass')) {
        boundSubs++;
        continue;
      }
      final res = await importSingleMedia(
        filePath: path,
        mediaType: fallbackMediaType ?? 'video',
      );
      res.fold(
        onOk: imported.add,
        onErr: (_) => duplicates.add(path),
      );
    }
    return Ok<SingleBatchImportResult, EchoError>(
      SingleBatchImportResult(
        importedMediaIds: imported,
        duplicatePaths: duplicates,
        autoBoundSubtitleCount: boundSubs,
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> relinkMissingMedia({
    required String mediaId,
    required String newFilePath,
  }) async {
    final item = mediaItems.where((m) => m.id == mediaId).firstOrNull;
    if (item == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '媒体不存在'),
      );
    }
    item.sourceUri = newFilePath;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> updateResolvedBookmark({
    required String mediaId,
    required String refreshedBookmark,
  }) async {
    final item = mediaItems.where((m) => m.id == mediaId).firstOrNull;
    if (item == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '媒体不存在'),
      );
    }
    item.sourceUri = refreshedBookmark;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> relinkMediaConnection({
    required String mediaId,
    required String connectionId,
  }) async {
    final item = mediaItems.where((m) => m.id == mediaId).firstOrNull;
    if (item == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '媒体不存在'),
      );
    }
    final conn = (await connections?.getConnection(connectionId))?.valueOrNull;
    if (conn == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '连接不存在'),
      );
    }
    if (!item.sourceUri.startsWith(conn.endpointUrl)) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '连接地址与媒体来源不匹配'),
      );
    }
    item.sourceConnId = connectionId;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> relinkPodcastConnection({
    required String containerId,
    required String connectionId,
  }) async {
    final c = containers.where((e) => e.id == containerId).firstOrNull;
    if (c == null) {
      return const Err<void, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '播客不存在'),
      );
    }
    c.rssConnId = connectionId;
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<bool, EchoError>> isContainerNameTaken(
    String title, {
    String kind = 'series',
  }) async {
    final norm = title.trim().toLowerCase();
    final taken = containers.any(
      (c) => c.kind == kind && c.title.trim().toLowerCase() == norm,
    );
    return Ok<bool, EchoError>(taken);
  }

  @override
  Future<Result<List<ExistingSeriesSummary>, EchoError>>
      listExistingSeries() async {
    final summaries = containers
        .where((c) => c.kind == 'series')
        .map((c) {
          final eps = mediaItems.where((m) => m.containerId == c.id).toList();
          return ExistingSeriesSummary(
            id: c.id,
            title: c.title,
            episodeCount: eps.length,
            sourceKeys:
                eps.map((e) => '${e.sourceScheme}|${e.sourceUri}').toSet(),
          );
        })
        .toList(growable: false);
    return Ok<List<ExistingSeriesSummary>, EchoError>(summaries);
  }

  @override
  Future<Result<String, EchoError>> createVirtualSeries({
    required String title,
    required List<SeriesEpisodeDraft> episodes,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async {
    final trimmed = title.trim();
    final dup = await isContainerNameTaken(trimmed, kind: 'series');
    if (dup.valueOrNull == true) {
      return const Err<String, EchoError>(
        EchoError(
          code: EchoErrorCode.duplicateSeriesName,
          message: '已存在同名剧集，请修改名称',
        ),
      );
    }
    final containerId = 'ser_${_nextId++}';
    containers.add(
      FakeContainerRecord(id: containerId, kind: 'series', title: trimmed),
    );
    if (lastBrowseDir != null) {
      this.lastBrowseDir = lastBrowseDir;
    }
    for (var i = 0; i < episodes.length; i++) {
      final ep = episodes[i];
      mediaItems.add(
        FakeMediaRecord(
          id: 'ep_${_nextId++}',
          containerId: containerId,
          title: ep.title,
          mediaType: ep.mediaType,
          sourceScheme: ep.sourceScheme,
          sourceUri: ep.filePath,
          episodeOrder: i + 1,
          sourceConnId: ep.sourceConnId,
          sidecarSubtitleFileName:
              ep.preloadedSubtitleFileName ?? ep.sidecarSubtitlePath,
        ),
      );
    }
    eventBus?.emit(
      MediaLibraryChangedEvent(containerId: containerId, reason: 'create_series'),
    );
    return Ok<String, EchoError>(containerId);
  }

  @override
  Future<Result<AppendEpisodesResult, EchoError>> appendEpisodesToSeries({
    required String containerId,
    required List<SeriesEpisodeDraft> candidates,
    String? lastBrowseDir,
    bool deferMetadataProbe = false,
  }) async {
    if (lastBrowseDir != null) {
      this.lastBrowseDir = lastBrowseDir;
    }
    final existing = mediaItems.where((m) => m.containerId == containerId);
    final keys = existing.map((e) => '${e.sourceScheme}|${e.sourceUri}').toSet();
    var maxOrder = 0;
    for (final ep in existing) {
      if (ep.episodeOrder > maxOrder) maxOrder = ep.episodeOrder;
    }
    var added = 0;
    var skipped = 0;
    for (final c in candidates) {
      final key = '${c.sourceScheme}|${c.filePath}';
      if (!keys.add(key)) {
        skipped++;
        continue;
      }
      maxOrder++;
      mediaItems.add(
        FakeMediaRecord(
          id: 'ep_${_nextId++}',
          containerId: containerId,
          title: c.title,
          mediaType: c.mediaType,
          sourceScheme: c.sourceScheme,
          sourceUri: c.filePath,
          episodeOrder: maxOrder,
          sourceConnId: c.sourceConnId,
          sidecarSubtitleFileName:
              c.preloadedSubtitleFileName ?? c.sidecarSubtitlePath,
        ),
      );
      added++;
    }
    return Ok<AppendEpisodesResult, EchoError>(
      AppendEpisodesResult(addedCount: added, skippedDuplicateCount: skipped),
    );
  }
}

final class FakeRemoteConnectionStore implements RemoteConnectionStore {
  FakeRemoteConnectionStore({Random? random})
      : _cipher = FakeCredentialCipher(random: random ?? Random(11)),
        _key = Uint8List.fromList(List<int>.generate(32, (i) => (i * 7 + 3) & 0xff));

  final CredentialCipher _cipher;
  final Uint8List _key;
  final Map<String, VfsConnectionConfig> _configs =
      <String, VfsConnectionConfig>{};
  final Map<String, Uint8List> _ciphertexts = <String, Uint8List>{};
  int _nextId = 1;

  Uint8List? rawCiphertextFor(String id) => _ciphertexts[id];

  static Uint8List _aad(String id, VfsProtocol protocol) =>
      Uint8List.fromList(utf8.encode('$id|${protocol.dbValue}'));

  void seed(VfsConnectionConfig config) {
    _configs[config.id] = config;
  }

  @override
  Future<Result<List<VfsConnectionConfig>, EchoError>> listConnections({
    VfsProtocol? protocol,
  }) async {
    final items = _configs.values
        .where((c) => protocol == null || c.protocol == protocol)
        .toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return Ok<List<VfsConnectionConfig>, EchoError>(items);
  }

  @override
  Future<Result<VfsConnectionConfig?, EchoError>> getConnection(
    String id,
  ) async =>
      Ok<VfsConnectionConfig?, EchoError>(_configs[id]);

  @override
  Future<Result<VfsConnectionConfig, EchoError>> saveConnection({
    String? id,
    required VfsProtocol protocol,
    required String name,
    required String endpointUrl,
    VfsCredentials? credentials,
    bool clearCredentials = false,
    String? lastBrowseDir,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      return const Err<VfsConnectionConfig, EchoError>(
        EchoError(code: EchoErrorCode.invalidInput, message: '连接名称不能为空'),
      );
    }
    final normalizedUrl = protocol == VfsProtocol.smb
        ? validateSmbUrl(endpointUrl).fold(
            onOk: (e) => e.canonicalUrl,
            onErr: (_) => endpointUrl.trim(),
          )
        : validateHttpUrl(endpointUrl).fold(
            onOk: (u) => u.toString(),
            onErr: (_) => endpointUrl.trim(),
          );
    final connId = id ?? 'conn_${_nextId++}';
    final existing = _configs[connId];
    if (clearCredentials) {
      _ciphertexts.remove(connId);
    } else if (credentials != null) {
      final plain = Uint8List.fromList(utf8.encode(jsonEncode(credentials.toJson())));
      _ciphertexts[connId] = _cipher.seal(plain, key: _key, aad: _aad(connId, protocol));
    }
    final saved = VfsConnectionConfig(
      id: connId,
      protocol: protocol,
      name: cleanName,
      endpointUrl: normalizedUrl,
      lastBrowseDir: lastBrowseDir ?? existing?.lastBrowseDir,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      hasCredentials: _ciphertexts.containsKey(connId),
    );
    _configs[connId] = saved;
    return Ok<VfsConnectionConfig, EchoError>(saved);
  }

  @override
  Future<Result<VfsCredentials?, EchoError>> loadCredentials(String id) async {
    if (!_configs.containsKey(id)) {
      return const Err<VfsCredentials?, EchoError>(
        EchoError(code: EchoErrorCode.notFound, message: '来源不可用：连接已移除'),
      );
    }
    final env = _ciphertexts[id];
    if (env == null) return const Ok<VfsCredentials?, EchoError>(null);
    final protocol = _configs[id]!.protocol;
    final opened = _cipher.open(env, key: _key, aad: _aad(id, protocol));
    return opened.map(
      (bytes) => VfsCredentials.fromJson(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
      ),
    );
  }

  @override
  Future<Result<void, EchoError>> updateLastBrowseDir(
    String id,
    String dirPath,
  ) async {
    final existing = _configs[id];
    if (existing == null) return const Ok<void, EchoError>(null);
    _configs[id] = VfsConnectionConfig(
      id: existing.id,
      protocol: existing.protocol,
      name: existing.name,
      endpointUrl: existing.endpointUrl,
      lastBrowseDir: dirPath,
      updatedAt: existing.updatedAt,
      hasCredentials: existing.hasCredentials,
    );
    return const Ok<void, EchoError>(null);
  }

  @override
  Future<Result<void, EchoError>> deleteConnection(String id) async {
    _configs.remove(id);
    _ciphertexts.remove(id);
    return const Ok<void, EchoError>(null);
  }
}

final class FakePodcastLibraryStore implements PodcastLibraryStore {
  FakePodcastLibraryStore(this.importPort);

  final FakeImportDataPort importPort;
  int _nextId = 1;

  @override
  Future<Result<bool, EchoError>> hasContainerNamed(String title) async =>
      importPort.isContainerNameTaken(title, kind: 'podcast');

  @override
  Future<Result<String, EchoError>> createPodcastSubscription({
    required String title,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    final id = 'pod_${_nextId++}';
    importPort.seedContainer(
      id: id,
      kind: 'podcast',
      title: title,
      rssConnId: rssConnId,
    );
    for (var i = 0; i < episodesOldestFirst.length; i++) {
      final ep = episodesOldestFirst[i];
      importPort.seedEpisode(
        id: 'pod_ep_${_nextId++}',
        containerId: id,
        title: ep.title,
        mediaType: ep.mediaType,
        sourceScheme: 'rss',
        sourceUri: ep.enclosureUrl,
        episodeOrder: i + 1,
        sourceConnId: rssConnId,
      );
    }
    return Ok<String, EchoError>(id);
  }

  @override
  Future<Result<List<String>, EchoError>> importStandaloneEpisodes(
    List<ParsedPodcastEpisode> episodes,
  ) async {
    final ids = <String>[];
    for (final ep in episodes) {
      final res = await importPort.importRemoteMedia(
        sourceScheme: 'rss',
        sourceUri: ep.enclosureUrl,
        title: ep.title,
        mediaType: ep.mediaType,
        durationMs: ep.durationMs,
      );
      res.fold(onOk: ids.add, onErr: (_) {});
    }
    return Ok<List<String>, EchoError>(ids);
  }

  @override
  Future<Result<PodcastContainerSnapshot?, EchoError>> loadPodcastContainer(
    String containerId,
  ) async {
    final c =
        importPort.containers.where((e) => e.id == containerId).firstOrNull;
    if (c == null) {
      return const Ok<PodcastContainerSnapshot?, EchoError>(null);
    }
    final eps =
        importPort.mediaItems.where((m) => m.containerId == containerId);
    var maxOrder = 0;
    for (final ep in eps) {
      if (ep.episodeOrder > maxOrder) maxOrder = ep.episodeOrder;
    }
    return Ok<PodcastContainerSnapshot?, EchoError>(
      PodcastContainerSnapshot(
        id: c.id,
        title: c.title,
        rssConnId: c.rssConnId,
        existingEpisodeUris: eps.map((e) => e.sourceUri).toSet(),
        maxEpisodeOrder: maxOrder,
      ),
    );
  }

  @override
  Future<Result<int, EchoError>> appendPodcastEpisodes({
    required String containerId,
    required String rssConnId,
    required List<ParsedPodcastEpisode> episodesOldestFirst,
  }) async {
    final existing =
        importPort.mediaItems.where((m) => m.containerId == containerId);
    final existingUris = existing.map((e) => e.sourceUri).toSet();
    var maxOrder = 0;
    for (final ep in existing) {
      if (ep.episodeOrder > maxOrder) maxOrder = ep.episodeOrder;
    }
    var added = 0;
    for (final ep in episodesOldestFirst) {
      if (!existingUris.add(ep.enclosureUrl)) continue;
      maxOrder++;
      importPort.seedEpisode(
        id: 'pod_ep_${_nextId++}',
        containerId: containerId,
        title: ep.title,
        mediaType: ep.mediaType,
        sourceScheme: 'rss',
        sourceUri: ep.enclosureUrl,
        episodeOrder: maxOrder,
        sourceConnId: rssConnId,
      );
      added++;
    }
    return Ok<int, EchoError>(added);
  }
}
