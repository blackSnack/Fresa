import 'dart:async';

import 'package:core_foundation/core_foundation.dart';
import 'package:engine_playback/engine_playback.dart';

import 'track_and_skip_models.dart';

/// Immutable session state for per-media audio track selection and tuning.
final class AudioTrackSessionState {
  AudioTrackSessionState({
    required this.mediaId,
    this.containerId,
    required List<AudioTrackDescriptor> tracks,
    this.activeTrackId,
    Map<String, AudioTrackConfig> configsByTrackId =
        const <String, AudioTrackConfig>{},
    this.isLoading = false,
    this.isApplyingBatch = false,
    this.hasExplicitConfig = false,
    this.lastErrorMessage,
  })  : tracks = List<AudioTrackDescriptor>.unmodifiable(tracks),
        configsByTrackId =
            Map<String, AudioTrackConfig>.unmodifiable(configsByTrackId);

  final String mediaId;
  final String? containerId;
  final List<AudioTrackDescriptor> tracks;
  final String? activeTrackId;
  final Map<String, AudioTrackConfig> configsByTrackId;
  final bool isLoading;
  final bool isApplyingBatch;
  final bool hasExplicitConfig;
  final String? lastErrorMessage;

  /// Returns the saved [AudioTrackConfig] for [trackId], or defaults
  /// (`delayMs = 0`, `gainDb = 0`) enriched with descriptor metadata.
  AudioTrackConfig configFor(String trackId) {
    final existing = configsByTrackId[trackId];
    if (existing != null) return existing;
    final descriptor = _findTrack(trackId);
    final language = descriptor?.languageCode != null
        ? LanguageTag.parse(descriptor!.languageCode!).valueOrNull
        : null;
    return AudioTrackConfig(
      trackId: trackId,
      language: language,
      title: descriptor?.title,
      isDefault: descriptor?.isDefault ?? false,
    );
  }

  /// Active track's configuration, or `null` when no track is selected.
  AudioTrackConfig? get activeConfig {
    final id = activeTrackId;
    if (id == null) return null;
    return configFor(id);
  }

  AudioTrackDescriptor? _findTrack(String trackId) {
    for (final track in tracks) {
      if (track.id == trackId) return track;
    }
    return null;
  }

  AudioTrackSessionState copyWith({
    List<AudioTrackDescriptor>? tracks,
    String? activeTrackId,
    bool clearActiveTrackId = false,
    Map<String, AudioTrackConfig>? configsByTrackId,
    bool? isLoading,
    bool? isApplyingBatch,
    bool? hasExplicitConfig,
    String? lastErrorMessage,
    bool clearErrorMessage = false,
  }) {
    return AudioTrackSessionState(
      mediaId: mediaId,
      containerId: containerId,
      tracks: tracks ?? this.tracks,
      activeTrackId:
          clearActiveTrackId ? null : (activeTrackId ?? this.activeTrackId),
      configsByTrackId: configsByTrackId ?? this.configsByTrackId,
      isLoading: isLoading ?? this.isLoading,
      isApplyingBatch: isApplyingBatch ?? this.isApplyingBatch,
      hasExplicitConfig: hasExplicitConfig ?? this.hasExplicitConfig,
      lastErrorMessage:
          clearErrorMessage ? null : (lastErrorMessage ?? this.lastErrorMessage),
    );
  }
}

/// Pure-Dart session controller coordinating per-track audio delay/gain
/// adjustments, live playback application (D37), persistence, and explicit
/// series-wide batch sync (D38).
final class AudioTrackSessionController {
  AudioTrackSessionController({
    required String mediaId,
    String? containerId,
    required List<AudioTrackDescriptor> tracks,
    TrackAndSkipPersistencePort? persistence,
    PlaybackTransportPort? transport,
    String? initialActiveTrackId,
    int Function()? nowMs,
    bool Function()? isSessionActive,
  })  : _persistence = persistence,
        _transport = transport,
        _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        _isSessionActive = isSessionActive,
        _state = AudioTrackSessionState(
          mediaId: mediaId,
          containerId: containerId,
          tracks: tracks,
          activeTrackId:
              initialActiveTrackId ?? (tracks.isNotEmpty ? tracks.first.id : null),
        );

  final TrackAndSkipPersistencePort? _persistence;
  final PlaybackTransportPort? _transport;
  final int Function() _nowMs;
  final bool Function()? _isSessionActive;
  final StreamController<AudioTrackSessionState> _stateController =
      StreamController<AudioTrackSessionState>.broadcast();

  AudioTrackSessionState _state;
  Future<void> _mutationChain = Future<void>.value();
  int _globalSeq = 0;
  int _sessionGeneration = 0;
  final Map<String, int> _latestTrackRevision = <String, int>{};
  int _latestSelectionRevision = 0;
  String? _persistedSelectedTrackId;
  bool _loadedFromPersistence = false;
  bool _disposed = false;

  bool _isActive(int generation) =>
      !_disposed &&
      generation == _sessionGeneration &&
      (_isSessionActive?.call() ?? true);

  Result<T, EchoError> _cancelledSession<T>() => const Err<Never, EchoError>(
        EchoError(
          code: EchoErrorCode.cancelled,
          message: '音轨会话已失效',
        ),
      ) as Result<T, EchoError>;

  /// Invalidates all in-flight asynchronous reads, transport updates, and
  /// metadata writes started before this call (e.g., workspace switch).
  void invalidateSession() {
    _sessionGeneration++;
  }

  Future<Result<T, EchoError>> _enqueue<T>(
    Future<Result<T, EchoError>> Function() action,
  ) {
    final completer = Completer<Result<T, EchoError>>();
    _mutationChain = _mutationChain.catchError((Object _) {}).then((_) async {
      try {
        completer.complete(await action());
      } catch (e) {
        completer.complete(
          Err<T, EchoError>(
            EchoError(
              code: EchoErrorCode.unknown,
              message: '音轨状态更新失败',
              cause: e,
            ),
          ),
        );
      }
    });
    return completer.future;
  }

  AudioTrackSessionState get state => _state;
  Stream<AudioTrackSessionState> get stateStream => _stateController.stream;

  /// Refreshes the probed track list when playback opens asynchronously,
  /// restores persisted active track selection/adjustments if `load()` ran
  /// before tracks were available, and persists newly discovered track metadata
  /// rows without overwriting existing delay/gain values (D10, D37, D38).
  void updateTracks(
    List<AudioTrackDescriptor> nextTracks, {
    String? preferredActiveTrackId,
  }) {
    final gen = _sessionGeneration;
    if (!_isActive(gen)) return;
    final persistedId = _persistedSelectedTrackId;
    final matchedPersisted = persistedId != null &&
        nextTracks.any((t) => t.id == persistedId);
    final currentActive = _state.activeTrackId;
    final nextActive = matchedPersisted
        ? persistedId
        : (currentActive != null &&
                nextTracks.any((t) => t.id == currentActive))
            ? currentActive
            : (preferredActiveTrackId != null &&
                    nextTracks.any((t) => t.id == preferredActiveTrackId)
                ? preferredActiveTrackId
                : (nextTracks.isNotEmpty ? nextTracks.first.id : null));
    final shouldApplyRestored = _loadedFromPersistence &&
        nextActive != null &&
        (matchedPersisted || _state.configsByTrackId.containsKey(nextActive));

    _emit(
      _state.copyWith(
        tracks: nextTracks,
        activeTrackId: nextActive,
        clearActiveTrackId: nextActive == null,
        hasExplicitConfig: shouldApplyRestored || _state.hasExplicitConfig,
      ),
    );

    if (shouldApplyRestored) {
      unawaited(
        _enqueue(() async {
          final transport = _transport;
          if (transport == null || !_isActive(gen)) {
            return const Ok<void, EchoError>(null);
          }
          final cfg = _state.configFor(nextActive);
          final res = transport.currentState.activeAudioTrackId != nextActive
              ? await transport.selectAudioTrack(nextActive, config: cfg)
              : await transport.applyAudioTrackConfig(
                  cfg,
                  preventClipping: true,
                );
          if (res.isErr && _isActive(gen)) {
            _emit(_state.copyWith(lastErrorMessage: res.errorOrNull!.message));
          }
          return res;
        }),
      );
    }

    if (_persistence != null && nextTracks.isNotEmpty) {
      unawaited(_persistDiscoveredTrackMetadata(nextTracks, generation: gen));
    }
  }

  Future<void> _persistDiscoveredTrackMetadata(
    List<AudioTrackDescriptor> discovered, {
    required int generation,
  }) async {
    final persistence = _persistence;
    if (persistence == null || !_isActive(generation)) return;
    final targetMediaId = _state.mediaId;
    await _enqueue(() async {
      if (!_isActive(generation)) return const Ok<void, EchoError>(null);
      final existingRes =
          await persistence.loadAudioTrackSettings(targetMediaId);
      if (existingRes.isErr || !_isActive(generation)) {
        return const Ok<void, EchoError>(null);
      }
      final existingIds = <String>{
        for (final r in existingRes.valueOrNull!) r.trackId,
      };
      for (final track in discovered) {
        if (!_isActive(generation)) {
          return const Ok<void, EchoError>(null);
        }
        if (existingIds.contains(track.id)) continue;
        final res = await persistence.saveAudioTrackSetting(
          MediaAudioTrackSettingRecord(
            mediaId: targetMediaId,
            trackId: track.id,
            delayMs: 0,
            gainDb: 0,
            languageCode: track.languageCode,
            title: track.title,
            isDefault: track.isDefault,
            updatedAt: _nowMs(),
          ),
          selectAsActive: false,
        );
        if (res.isErr || !_isActive(generation)) return res;
      }
      return const Ok<void, EchoError>(null);
    });
  }

  /// Loads persisted active track and per-track settings; applies the active
  /// track's saved settings to [transport] if present.
  Future<Result<void, EchoError>> load() {
    final persistence = _persistence;
    final gen = _sessionGeneration;
    if (persistence == null) {
      return Future<Result<void, EchoError>>.value(
        const Ok<void, EchoError>(null),
      );
    }
    if (!_isActive(gen)) {
      return Future<Result<void, EchoError>>.value(_cancelledSession<void>());
    }
    final targetMediaId = _state.mediaId;
    _emit(_state.copyWith(isLoading: true, clearErrorMessage: true));
    return _enqueue(() async {
      if (!_isActive(gen)) {
        if (!_disposed && _state.isLoading) {
          _emit(_state.copyWith(isLoading: false));
        }
        return _cancelledSession<void>();
      }
      final selectedRes =
          await persistence.loadSelectedAudioTrackId(targetMediaId);
      if (!_isActive(gen)) {
        if (!_disposed && _state.isLoading) {
          _emit(_state.copyWith(isLoading: false));
        }
        return _cancelledSession<void>();
      }
      if (selectedRes.isErr) {
        final error = selectedRes.errorOrNull!;
        _emit(_state.copyWith(isLoading: false, lastErrorMessage: error.message));
        return Err<void, EchoError>(error);
      }

      final settingsRes =
          await persistence.loadAudioTrackSettings(targetMediaId);
      if (!_isActive(gen)) {
        if (!_disposed && _state.isLoading) {
          _emit(_state.copyWith(isLoading: false));
        }
        return _cancelledSession<void>();
      }
      if (settingsRes.isErr) {
        final error = settingsRes.errorOrNull!;
        _emit(_state.copyWith(isLoading: false, lastErrorMessage: error.message));
        return Err<void, EchoError>(error);
      }

      final loadedConfigs = <String, AudioTrackConfig>{};
      for (final record in settingsRes.valueOrNull!) {
        final descriptor = _findTrack(record.trackId);
        final langRaw = record.languageCode ?? descriptor?.languageCode;
        final language =
            langRaw != null ? LanguageTag.parse(langRaw).valueOrNull : null;
        loadedConfigs[record.trackId] = AudioTrackConfig(
          trackId: record.trackId,
          delayMs: AudioTrackConfig.snapDelayMs(record.delayMs),
          gainDb: AudioTrackConfig.clampGainDb(record.gainDb),
          language: language,
          title: record.title ?? descriptor?.title,
          isDefault: descriptor?.isDefault ?? record.isDefault,
        );
      }

      final loadedSelectedId = selectedRes.valueOrNull;
      _persistedSelectedTrackId = loadedSelectedId;
      _loadedFromPersistence = true;
      final hasSavedState =
          loadedSelectedId != null || loadedConfigs.isNotEmpty;
      final matchedSelected =
          loadedSelectedId != null && _findTrack(loadedSelectedId) != null;
      final nextActiveTrackId =
          matchedSelected ? loadedSelectedId : _state.activeTrackId;

      _emit(
        _state.copyWith(
          activeTrackId: nextActiveTrackId,
          configsByTrackId: loadedConfigs,
          isLoading: false,
          hasExplicitConfig: (hasSavedState &&
                  (matchedSelected ||
                      (nextActiveTrackId != null &&
                          loadedConfigs.containsKey(nextActiveTrackId)))) ||
              _state.hasExplicitConfig,
          clearErrorMessage: true,
        ),
      );

      final transport = _transport;
      if (transport != null && nextActiveTrackId != null) {
        final activeSaved = loadedConfigs[nextActiveTrackId];
        if (activeSaved != null && _findTrack(nextActiveTrackId) != null) {
          final Result<void, EchoError> applyRes;
          if (transport.currentState.activeAudioTrackId != nextActiveTrackId) {
            applyRes = await transport.selectAudioTrack(
              nextActiveTrackId,
              config: activeSaved,
            );
          } else {
            applyRes = await transport.applyAudioTrackConfig(
              activeSaved,
              preventClipping: true,
            );
          }
          if (applyRes.isErr && _isActive(gen)) {
            _emit(
              _state.copyWith(lastErrorMessage: applyRes.errorOrNull!.message),
            );
            return applyRes;
          }
        }
      }

      return const Ok<void, EchoError>(null);
    });
  }

  /// Switches the active audio track, immediately enabling that track's saved
  /// delay and gain (D31, D37), and persists the selection.
  Future<Result<void, EchoError>> selectTrack(String trackId) async {
    final gen = _sessionGeneration;
    if (!_isActive(gen)) {
      return _cancelledSession<void>();
    }
    final descriptor = _findTrack(trackId);
    if (descriptor == null) {
      final error = EchoError(
        code: EchoErrorCode.notFound,
        message: '未知音轨：$trackId',
      );
      _emit(_state.copyWith(lastErrorMessage: error.message));
      return Err<void, EchoError>(error);
    }

    final previousActiveId = _state.activeTrackId;
    final previousExplicit = _state.hasExplicitConfig;
    final config = _state.configFor(trackId);
    final selectionRev = ++_latestSelectionRevision;
    _emit(
      _state.copyWith(
        activeTrackId: trackId,
        hasExplicitConfig: true,
        clearErrorMessage: true,
      ),
    );

    void rollbackIfLatest() {
      if (!_disposed && selectionRev == _latestSelectionRevision) {
        _emit(
          _state.copyWith(
            activeTrackId: previousActiveId,
            clearActiveTrackId: previousActiveId == null,
            hasExplicitConfig: previousExplicit,
          ),
        );
      }
    }

    return _enqueue(() async {
      if (!_isActive(gen)) {
        rollbackIfLatest();
        return _cancelledSession<void>();
      }
      // Skip superseded intermediate switches triggered during rapid taps.
      if (selectionRev != _latestSelectionRevision) {
        return const Ok<void, EchoError>(null);
      }

      final transport = _transport;
      if (transport != null) {
        final transportRes =
            await transport.selectAudioTrack(trackId, config: config);
        if (!_isActive(gen)) {
          rollbackIfLatest();
          return _cancelledSession<void>();
        }
        if (transportRes.isErr) {
          _emit(
            _state.copyWith(
              activeTrackId: previousActiveId,
              clearActiveTrackId: previousActiveId == null,
              hasExplicitConfig: previousExplicit,
              lastErrorMessage: transportRes.errorOrNull!.message,
            ),
          );
          return transportRes;
        }
      }

      if (!_isActive(gen)) {
        rollbackIfLatest();
        return _cancelledSession<void>();
      }

      final persistence = _persistence;
      if (persistence != null) {
        final persistRes = await persistence.saveAudioTrackSetting(
          _recordFromConfig(config, descriptor),
          selectAsActive: true,
        );
        if (!_isActive(gen)) {
          rollbackIfLatest();
          return _cancelledSession<void>();
        }
        if (persistRes.isErr) {
          _emit(
            _state.copyWith(
              activeTrackId: previousActiveId,
              clearActiveTrackId: previousActiveId == null,
              hasExplicitConfig: previousExplicit,
              lastErrorMessage: persistRes.errorOrNull!.message,
            ),
          );
          return persistRes;
        }
      }

      _persistedSelectedTrackId = trackId;
      return const Ok<void, EchoError>(null);
    });
  }

  /// Updates delay and/or gain for [trackId] and persists the change.
  ///
  /// Per D37, editing the active track applies immediately to [transport] with
  /// anti-clipping enabled; editing an inactive track NEVER calls [transport].
  Future<Result<void, EchoError>> updateTrackAdjustment({
    required String trackId,
    int? delayMs,
    int? gainDb,
  }) async {
    final gen = _sessionGeneration;
    if (!_isActive(gen)) {
      return _cancelledSession<void>();
    }
    final descriptor = _findTrack(trackId);
    if (descriptor == null) {
      final error = EchoError(
        code: EchoErrorCode.notFound,
        message: '未知音轨：$trackId',
      );
      _emit(_state.copyWith(lastErrorMessage: error.message));
      return Err<void, EchoError>(error);
    }

    final previousConfigs = _state.configsByTrackId;
    final previousExplicit = _state.hasExplicitConfig;
    final current = _state.configFor(trackId);
    final nextDelay =
        delayMs != null ? AudioTrackConfig.snapDelayMs(delayMs) : current.delayMs;
    final nextGain =
        gainDb != null ? AudioTrackConfig.clampGainDb(gainDb) : current.gainDb;
    final updated = current.copyWith(delayMs: nextDelay, gainDb: nextGain);

    final nextConfigs = Map<String, AudioTrackConfig>.from(previousConfigs)
      ..[trackId] = updated;
    final rev = ++_globalSeq;
    _latestTrackRevision[trackId] = rev;
    _emit(
      _state.copyWith(
        configsByTrackId: nextConfigs,
        hasExplicitConfig: true,
        clearErrorMessage: true,
      ),
    );

    void rollbackIfLatest() {
      if (!_disposed && _latestTrackRevision[trackId] == rev) {
        _emit(
          _state.copyWith(
            configsByTrackId: previousConfigs,
            hasExplicitConfig: previousExplicit,
          ),
        );
      }
    }

    return _enqueue(() async {
      if (!_isActive(gen)) {
        rollbackIfLatest();
        return _cancelledSession<void>();
      }
      // Coalesce rapid slider drags so older async writes never overwrite newer values.
      if (_latestTrackRevision[trackId] != rev) {
        return const Ok<void, EchoError>(null);
      }

      final transport = _transport;
      if (transport != null && trackId == _state.activeTrackId) {
        final applyRes = await transport.applyAudioTrackConfig(
          updated,
          preventClipping: true,
        );
        if (!_isActive(gen)) {
          rollbackIfLatest();
          return _cancelledSession<void>();
        }
        if (applyRes.isErr) {
          if (_latestTrackRevision[trackId] == rev) {
            _emit(
              _state.copyWith(
                configsByTrackId: previousConfigs,
                hasExplicitConfig: previousExplicit,
                lastErrorMessage: applyRes.errorOrNull!.message,
              ),
            );
          }
          return applyRes;
        }
      }

      if (!_isActive(gen)) {
        rollbackIfLatest();
        return _cancelledSession<void>();
      }
      if (_latestTrackRevision[trackId] != rev) {
        return const Ok<void, EchoError>(null);
      }

      final persistence = _persistence;
      if (persistence != null) {
        final persistRes = await persistence.saveAudioTrackSetting(
          _recordFromConfig(updated, descriptor),
          selectAsActive: false,
        );
        if (!_isActive(gen)) {
          rollbackIfLatest();
          return _cancelledSession<void>();
        }
        if (persistRes.isErr) {
          if (_latestTrackRevision[trackId] == rev) {
            _emit(
              _state.copyWith(
                configsByTrackId: previousConfigs,
                hasExplicitConfig: previousExplicit,
                lastErrorMessage: persistRes.errorOrNull!.message,
              ),
            );
          }
          return persistRes;
        }
      }

      return const Ok<void, EchoError>(null);
    });
  }

  Future<Result<void, EchoError>> stepTrackDelay(String trackId, int steps) {
    final current = _state.configFor(trackId);
    return updateTrackAdjustment(
      trackId: trackId,
      delayMs: AudioTrackAdjustmentRules.stepDelayMs(current.delayMs, steps),
    );
  }

  Future<Result<void, EchoError>> stepTrackGain(String trackId, int steps) {
    final current = _state.configFor(trackId);
    return updateTrackAdjustment(
      trackId: trackId,
      gainDb: AudioTrackAdjustmentRules.stepGainDb(current.gainDb, steps),
    );
  }

  Future<Result<void, EchoError>> resetTrackDelay(String trackId) =>
      updateTrackAdjustment(trackId: trackId, delayMs: 0);

  Future<Result<void, EchoError>> resetTrackGain(String trackId) =>
      updateTrackAdjustment(trackId: trackId, gainDb: 0);

  /// Applies the active track selection and its delay/gain settings to all
  /// matching episodes in the series container. Invoke ONLY after explicit user
  /// confirmation (D38).
  Future<Result<SeriesAudioBatchOutcome, EchoError>>
      applyActiveTrackToSeries() {
    final persistence = _persistence;
    if (persistence == null) {
      const error = EchoError(
        code: EchoErrorCode.resourceUnavailable,
        message: '当前环境未挂载剧集持久化存储',
      );
      _emit(_state.copyWith(lastErrorMessage: error.message));
      return Future<Result<SeriesAudioBatchOutcome, EchoError>>.value(
        const Err<SeriesAudioBatchOutcome, EchoError>(error),
      );
    }

    final containerId = _state.containerId;
    if (containerId == null || containerId.trim().isEmpty) {
      const error = EchoError(
        code: EchoErrorCode.invalidInput,
        message: '当前媒体不属于任何剧集',
      );
      _emit(_state.copyWith(lastErrorMessage: error.message));
      return Future<Result<SeriesAudioBatchOutcome, EchoError>>.value(
        const Err<SeriesAudioBatchOutcome, EchoError>(error),
      );
    }

    final gen = _sessionGeneration;
    if (!_isActive(gen)) {
      return Future<Result<SeriesAudioBatchOutcome, EchoError>>.value(
        _cancelledSession<SeriesAudioBatchOutcome>(),
      );
    }

    Result<SeriesAudioBatchOutcome, EchoError> cancelBatch() {
      if (!_disposed && _state.isApplyingBatch) {
        _emit(_state.copyWith(isApplyingBatch: false));
      }
      return _cancelledSession<SeriesAudioBatchOutcome>();
    }

    return _enqueue(() async {
      if (!_isActive(gen)) return cancelBatch();
      final activeTrackId = _state.activeTrackId;
      final sourceTrack =
          activeTrackId != null ? _findTrack(activeTrackId) : null;
      if (sourceTrack == null) {
        const error = EchoError(
          code: EchoErrorCode.notFound,
          message: '当前没有选中的音轨',
        );
        _emit(_state.copyWith(lastErrorMessage: error.message));
        return const Err<SeriesAudioBatchOutcome, EchoError>(error);
      }

      _emit(_state.copyWith(isApplyingBatch: true, clearErrorMessage: true));

      final candidatesRes =
          await persistence.loadSeriesAudioCandidates(containerId);
      if (!_isActive(gen)) return cancelBatch();
      if (candidatesRes.isErr) {
        final error = candidatesRes.errorOrNull!;
        _emit(
          _state.copyWith(
            isApplyingBatch: false,
            lastErrorMessage: error.message,
          ),
        );
        return Err<SeriesAudioBatchOutcome, EchoError>(error);
      }

      final matchResult = SeriesAudioTrackMatcher.matchSeriesEpisodes(
        sourceTrack: sourceTrack,
        targetEpisodes: candidatesRes.valueOrNull!,
      );
      final outcomeRes = await persistence.applySeriesAudioTrackConfig(
        containerId: containerId,
        sourceConfig: _state.configFor(sourceTrack.id),
        resolvedTrackIdsByEpisode: matchResult.resolvedTrackIdsByEpisode,
      );
      if (!_isActive(gen)) return cancelBatch();
      if (outcomeRes.isErr) {
        final error = outcomeRes.errorOrNull!;
        _emit(
          _state.copyWith(
            isApplyingBatch: false,
            lastErrorMessage: error.message,
          ),
        );
        return Err<SeriesAudioBatchOutcome, EchoError>(error);
      }

      _emit(_state.copyWith(isApplyingBatch: false, clearErrorMessage: true));
      return outcomeRes;
    });
  }

  /// Current active track parameters for NEW clipping or alignment operations
  /// (D9, D34). Never call this when replaying previously saved clips.
  ({String? audioTrackId, int delayMs, int gainDb, bool preventClipping})
      activeExtractionParams() {
    final activeId = _state.activeTrackId;
    if (activeId == null) {
      return (
        audioTrackId: null,
        delayMs: 0,
        gainDb: 0,
        preventClipping: true,
      );
    }
    final cfg = _state.configFor(activeId);
    return (
      audioTrackId: activeId,
      delayMs: cfg.delayMs,
      gainDb: cfg.gainDb,
      preventClipping: true,
    );
  }

  AudioTrackDescriptor? _findTrack(String trackId) {
    for (final track in _state.tracks) {
      if (track.id == trackId) return track;
    }
    return null;
  }

  MediaAudioTrackSettingRecord _recordFromConfig(
    AudioTrackConfig config,
    AudioTrackDescriptor descriptor,
  ) {
    return MediaAudioTrackSettingRecord(
      mediaId: _state.mediaId,
      trackId: config.trackId,
      delayMs: config.delayMs,
      gainDb: config.gainDb,
      languageCode: descriptor.languageCode ?? config.language?.canonical,
      title: descriptor.title,
      isDefault: descriptor.isDefault,
      updatedAt: _nowMs(),
    );
  }

  void _emit(AudioTrackSessionState next) {
    _state = next;
    if (!_disposed && !_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _sessionGeneration++;
    _disposed = true;
    await _stateController.close();
  }
}
