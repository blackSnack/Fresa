import 'dart:async';
import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_media/engine_media.dart';
import 'package:feature_library/feature_library.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'cover_asset_replacer.dart';
import 'providers.dart';

/// Opens the poster scraper dialog for [containerId], saving the selected
/// poster into `CasAssetStorePort` and updating `media_containers.cover_blob_hash`
/// through `MediaMetadataWritePort`.
Future<void> showSeriesCoverScraperDialog({
  required BuildContext context,
  required WidgetRef ref,
  required String containerId,
}) async {
  final detailRes = await ref.read(libraryRepositoryProvider).loadSeriesDetail(
        containerId,
      );
  final detail = detailRes.valueOrNull;
  if (detail == null || !context.mounted) return;
  final sampleEp =
      detail.episodes.isNotEmpty ? detail.episodes.first.title : null;

  final applied = await showDialog<bool>(
    context: context,
    builder: (_) => _SeriesCoverScraperDialog(
      containerId: detail.id,
      previousCoverHash: detail.coverBlobHash,
      initialTitle: detail.title,
      sampleEpisodeTitle: sampleEp,
    ),
  );
  if (applied == true && context.mounted) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('剧集封面已更新')),
    );
  }
}

class _SeriesCoverScraperDialog extends ConsumerStatefulWidget {
  const _SeriesCoverScraperDialog({
    required this.containerId,
    required this.previousCoverHash,
    required this.initialTitle,
    this.sampleEpisodeTitle,
  });

  final String containerId;
  final String? previousCoverHash;
  final String initialTitle;
  final String? sampleEpisodeTitle;

  @override
  ConsumerState<_SeriesCoverScraperDialog> createState() =>
      _SeriesCoverScraperDialogState();
}

class _SeriesCoverScraperDialogState
    extends ConsumerState<_SeriesCoverScraperDialog> {
  late final TextEditingController _queryController;
  final Map<String, Future<Uint8List?>> _imageCache =
      <String, Future<Uint8List?>>{};
  List<ScrapedCoverCandidate> _candidates = const <ScrapedCoverCandidate>[];
  String? _statusMessage;
  bool _loading = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _queryController = TextEditingController(text: widget.initialTitle);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_search(useSampleFallback: true));
    });
  }

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _search({required bool useSampleFallback}) async {
    if (_loading) return;
    final scraper = ref.read(coverScraperServiceProvider);
    final registry = ref.read(contentProviderRegistryProvider);
    final store = ref.read(serviceProviderStoreProvider);
    setState(() {
      _loading = true;
      _statusMessage = null;
      _candidates = const <ScrapedCoverCandidate>[];
    });
    final seedRes = await store.ensureSeededAndMigrated();
    if (seedRes.isErr) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMessage = seedRes.errorOrNull!.message;
      });
      return;
    }
    final listRes = await store.listByDomain(ServiceDomains.coverScraper);
    if (listRes.isErr) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _statusMessage = listRes.errorOrNull!.message;
      });
      return;
    }
    final coverInstances = listRes.valueOrNull!;
    final res = await scraper.searchCandidates(
      seriesTitle: _queryController.text,
      sampleEpisodeTitle: useSampleFallback ? widget.sampleEpisodeTitle : null,
      registry: registry,
      instances: coverInstances,
    );
    if (!mounted) return;
    res.fold(
      onErr: (err) => setState(() {
        _loading = false;
        _statusMessage = err.message;
      }),
      onOk: (items) => setState(() {
        _loading = false;
        _candidates = items;
        _statusMessage = items.isEmpty
            ? '未找到匹配海报，可尝试输入英文剧名后重新搜索'
            : null;
      }),
    );
  }

  Future<Uint8List?> _loadPreviewBytes(String url) {
    return _imageCache.putIfAbsent(url, () async {
      final res = await ref.read(coverScraperServiceProvider).downloadImage(url);
      return res.valueOrNull;
    });
  }

  Future<void> _selectCandidate(ScrapedCoverCandidate candidate) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _statusMessage = null;
    });
    try {
      final bytes = await _loadPreviewBytes(candidate.imageUrl);
      if (bytes == null || bytes.isEmpty) {
        if (!mounted) return;
        setState(() {
          _saving = false;
          _statusMessage = '封面下载失败，请重试或换一张海报';
        });
        return;
      }

      final fmt = sniffCoverImageFormat(bytes);

      // Swap cover ownership through the per-library asset_blob_refs ledger
      // when split storage is mounted so the old cover ref is released and
      // legacy EchoDatabase / CasAssetStore is never touched.
      final String nextCoverHash;
      final ledgerReplacer = ref.read(seriesCoverLedgerReplacerProvider);
      if (ledgerReplacer != null) {
        final ledgerRes = await ledgerReplacer(
          containerId: widget.containerId,
          bytes: bytes,
          mimeType: fmt.mimeType,
          extension: fmt.extension,
        );
        if (ledgerRes.isErr) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _statusMessage = ledgerRes.errorOrNull!.message;
          });
          return;
        }
        final sha = ledgerRes.valueOrNull;
        if (sha == null || sha.isEmpty) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _statusMessage = '剧集不存在或已被移除';
          });
          return;
        }
        nextCoverHash = sha;
      } else {
        final casStore = ref.read(echoCasAssetStoreProvider);
        final stored = await casStore.putBytes(
          bytes: bytes,
          mimeType: fmt.mimeType,
          extension: fmt.extension,
        );
        final blob = stored.valueOrNull;
        if (blob == null) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _statusMessage = '保存封面缓存失败';
          });
          return;
        }

        final writeRes = await ref
            .read(mediaMetadataWritePortProvider)
            .updateContainerCover(
              containerId: widget.containerId,
              coverBlobHash: blob.sha256,
            );
        if (writeRes.isErr) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _statusMessage = writeRes.errorOrNull!.message;
          });
          return;
        }
        nextCoverHash = blob.sha256;
      }
      final prev = widget.previousCoverHash;
      if (prev != null && prev.isNotEmpty) {
        ref.invalidate(libraryCoverBytesProvider(prev));
      }
      ref.invalidate(libraryCoverBytesProvider(nextCoverHash));
      ref.read(libraryRefreshTickProvider.notifier).state++;
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _statusMessage = '应用封面时出错，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560, maxHeight: 540),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: '刮削剧集封面',
                centered: false,
                onClose: _saving ? null : () => Navigator.of(context).pop(false),
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      key: const ValueKey<String>('cover_scraper_query_input'),
                      controller: _queryController,
                      onSubmitted: (_) =>
                          unawaited(_search(useSampleFallback: false)),
                      decoration: const InputDecoration(
                        hintText: '输入剧名（中英文均可，例如 Shameless）',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey<String>('cover_scraper_search_btn'),
                    onPressed: _loading || _saving
                        ? null
                        : () => unawaited(_search(useSampleFallback: false)),
                    child: const Text('搜索'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _candidates.isEmpty
                        ? Center(
                            child: Text(
                              _statusMessage ?? '暂无海报候选',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          )
                        : GridView.builder(
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              mainAxisSpacing: 10,
                              crossAxisSpacing: 10,
                              childAspectRatio: 0.68,
                            ),
                            itemCount: _candidates.length,
                            itemBuilder: (_, idx) {
                              final item = _candidates[idx];
                              return Material(
                                key: ValueKey<String>(
                                  'cover_scraper_candidate_$idx',
                                ),
                                color: tokens.bgElevated,
                                borderRadius:
                                    BorderRadius.circular(tokens.controlRadius),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: _saving
                                      ? null
                                      : () => unawaited(_selectCandidate(item)),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: <Widget>[
                                      Expanded(
                                        child: FutureBuilder<Uint8List?>(
                                          future:
                                              _loadPreviewBytes(item.imageUrl),
                                          builder: (_, snap) {
                                            final bytes = snap.data;
                                            if (bytes != null &&
                                                bytes.isNotEmpty) {
                                              return Image.memory(
                                                bytes,
                                                fit: BoxFit.cover,
                                                gaplessPlayback: true,
                                              );
                                            }
                                            if (snap.connectionState ==
                                                ConnectionState.waiting) {
                                              return const Center(
                                                child: SizedBox.square(
                                                  dimension: 18,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                  ),
                                                ),
                                              );
                                            }
                                            return DecoratedBox(
                                              decoration: BoxDecoration(
                                                gradient:
                                                    EchoV6Palettes.coverGradient(
                                                  idx,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(6),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              item.title,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: tokens.textPrimary,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              [
                                                item.sourceLabel,
                                                if (item.year != null) item.year!,
                                              ].join(' · '),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: tokens.textSecondary,
                                                fontSize: 10,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
              ),
              if (_statusMessage != null && _candidates.isNotEmpty) ...<Widget>[
                const SizedBox(height: 6),
                Text(
                  _statusMessage!,
                  style: TextStyle(color: tokens.danger, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
