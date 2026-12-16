import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'online_subtitle_search_dialog.dart';
import 'player_providers.dart';

/// Selected local subtitle bytes returned by platform file picker or test double.
final class LocalSubtitlePick {
  const LocalSubtitlePick({
    required this.fileName,
    required this.bytes,
  });

  final String fileName;
  final Uint8List bytes;
}

typedef LocalSubtitlePicker = Future<LocalSubtitlePick?> Function();

/// Embedded container subtitle track descriptor displayed in Track Manager.
final class EmbeddedSubtitleTrackInfo {
  const EmbeddedSubtitleTrackInfo({
    required this.id,
    required this.label,
    required this.codec,
    this.isImageTrack = false,
  });

  final String id;
  final String label;
  final String codec;
  final bool isImageTrack;
}

/// Modal bottom sheet / dialog for dual-slot x 4-source subtitle track management.
class SubtitleTrackManagerSheet extends ConsumerStatefulWidget {
  const SubtitleTrackManagerSheet({
    super.key,
    required this.mediaId,
    required this.repository,
    required this.pickLocalSubtitle,
    required this.onTrackUpdated,
    this.embeddedTracks = const <EmbeddedSubtitleTrackInfo>[],
    this.initialSearchQuery = '',
    this.gatewayClient,
    this.translationService,
  });

  final String mediaId;
  final SubtitleRepository repository;
  final LocalSubtitlePicker pickLocalSubtitle;
  final ValueChanged<AlignedSubtitleTrack> onTrackUpdated;
  final List<EmbeddedSubtitleTrackInfo> embeddedTracks;
  final String initialSearchQuery;
  final SubtitleGatewayClient? gatewayClient;
  final SmartTranslationService? translationService;

  @override
  ConsumerState<SubtitleTrackManagerSheet> createState() =>
      _SubtitleTrackManagerSheetState();
}

class _SubtitleTrackManagerSheetState
    extends ConsumerState<SubtitleTrackManagerSheet> {
  AlignedSubtitleTrack? _track;
  String? _statusMessage;
  bool _isError = false;
  bool _loading = true;
  bool _translating = false;
  TaskProgress? _translateProgress;
  CancelToken? _translateCancelToken;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _translateCancelToken?.cancel('sheet disposed');
    super.dispose();
  }

  Future<void> _reload() async {
    final res = await widget.repository.loadAlignedTrack(widget.mediaId);
    if (!mounted) return;
    res.fold(
      onOk: (track) => setState(() {
        _track = track;
        _loading = false;
      }),
      onErr: (err) => setState(() {
        _statusMessage = err.message;
        _isError = true;
        _loading = false;
      }),
    );
  }

  Future<void> _nudgeSecondaryOffset(int deltaMs) async {
    final current = _track?.secondaryOffsetMs ?? 0;
    final next = current + deltaMs;
    final res = await widget.repository.updateSecondaryOffset(
      mediaId: widget.mediaId,
      offsetMs: next,
    );
    if (!mounted) return;
    res.fold(
      onOk: (updated) {
        setState(() {
          _track = updated;
          _statusMessage =
              '副轨延迟已调为 ${(updated.secondaryOffsetMs / 1000).toStringAsFixed(1)}s';
          _isError = false;
        });
        widget.onTrackUpdated(updated);
      },
      onErr: (err) => setState(() {
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  Future<void> _importLocalSubtitle(SubtitleSlot targetSlot) async {
    final pick = await widget.pickLocalSubtitle();
    if (pick == null || !mounted) return;

    final decodedRes = EncodingDetector.detectAndDecode(pick.bytes);
    if (decodedRes.isErr) {
      setState(() {
        _statusMessage = decodedRes.errorOrNull!.message;
        _isError = true;
      });
      return;
    }

    final parsedRes = FormatParser.parse(
      rawText: decodedRes.valueOrNull!.text,
      fileName: pick.fileName,
      rawBytes: pick.bytes,
    );
    if (parsedRes.isErr) {
      setState(() {
        _statusMessage = parsedRes.errorOrNull!.message;
        _isError = true;
      });
      return;
    }

    final normalized = SubtitleNormalizer.normalize(parsedRes.valueOrNull!);
    var splitBilingual = false;
    if (targetSlot == SubtitleSlot.primaryTarget) {
      final splitPreview = SubtitleNormalizer.detectAndSplitBilingual(normalized);
      if (splitPreview.isBilingualDetected && mounted) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('检测到双语混排字幕'),
            content: const Text(
              '检测到该文件同时包含学习语与母语双行字幕，是否自动拆分为「学习语主轨 + 母语副轨」？',
            ),
            actions: <Widget>[
              TextButton(
                key: const ValueKey<String>('bilingual_keep_single_btn'),
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('仅作单轨'),
              ),
              FilledButton(
                key: const ValueKey<String>('bilingual_split_confirm_btn'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('拆分绑定双轨'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        splitBilingual = confirmed ?? false;
      }
    }

    final bindRes = await widget.repository.bindLocalSubtitle(
      mediaId: widget.mediaId,
      slot: targetSlot,
      languageCode: targetSlot == SubtitleSlot.primaryTarget ? 'en' : 'zh',
      bytes: pick.bytes,
      fileName: pick.fileName,
      splitBilingual: splitBilingual,
    );
    if (!mounted) return;
    bindRes.fold(
      onOk: (updated) {
        setState(() {
          _track = updated;
          _statusMessage = splitBilingual
              ? '已自动拆分并绑定双轨字幕 (${pick.fileName})'
              : '已导入本地外挂字幕 (${pick.fileName})';
          _isError = false;
        });
        widget.onTrackUpdated(updated);
      },
      onErr: (err) => setState(() {
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  Future<void> _openOnlineSubtitleSearch() async {
    final SubtitleGatewayClient gateway =
        widget.gatewayClient ?? ref.read(subtitleGatewayClientProvider);
    await showDialog<AlignedSubtitleTrack>(
      context: context,
      builder: (_) => OnlineSubtitleSearchDialog(
        mediaId: widget.mediaId,
        repository: widget.repository,
        initialQuery: widget.initialSearchQuery,
        gatewayClient: gateway,
        onBound: (updated) {
          if (!mounted) return;
          setState(() {
            _track = updated;
            _statusMessage = '已下载并绑定在线字幕';
            _isError = false;
          });
          widget.onTrackUpdated(updated);
        },
      ),
    );
  }

  Future<void> _runSmartTranslation() async {
    if (_translating) return;
    final SubtitleGatewayClient gateway =
        widget.gatewayClient ?? ref.read(subtitleGatewayClientProvider);
    final service = widget.translationService ??
        ref.read(smartTranslationServiceProvider) ??
        SmartTranslationService(
          repository: widget.repository,
          gateway: gateway,
        );

    final token = CancelToken();
    _translateCancelToken = token;
    setState(() {
      _translating = true;
      _translateProgress = null;
      _statusMessage = null;
      _isError = false;
    });

    final res = await service.translateMediaSecondaryTrack(
      mediaId: widget.mediaId,
      targetLanguageCode: 'zh',
      cancelToken: token,
      onProgress: (p) {
        if (!mounted || token.isCancelled) return;
        setState(() => _translateProgress = p);
      },
    );

    if (!mounted) return;
    res.fold(
      onOk: (outcome) {
        setState(() {
          _translating = false;
          _translateProgress = null;
          _track = outcome.track;
          _statusMessage = outcome.fromLocalCache
              ? '已命中本地智能翻译缓存（零网络请求）'
              : '智能翻译已完成并永久缓存本地';
          _isError = false;
        });
        widget.onTrackUpdated(outcome.track);
      },
      onErr: (err) => setState(() {
        _translating = false;
        _translateProgress = null;
        _statusMessage = err.message;
        _isError = true;
      }),
    );
  }

  void _showStageNotice(String message) {
    setState(() {
      _statusMessage = message;
      _isError = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final track = _track;
    final offsetSec = ((track?.secondaryOffsetMs ?? 0) / 1000).toStringAsFixed(1);

    return Dialog(
      backgroundColor: tokens.bgSurface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '双轨四源字幕轨道管理',
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey<String>('sub_mgr_close_btn'),
                            onPressed: () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                      if (_statusMessage != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Container(
                          key: const ValueKey<String>('sub_mgr_status_banner'),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: tokens.bgElevated,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _isError
                                  ? tokens.danger
                                  : tokens.accentPrimary,
                              width: tokens.borderWidth,
                            ),
                          ),
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(
                              color: _isError
                                  ? tokens.danger
                                  : tokens.textPrimary,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Card(
                         color: tokens.bgElevated,
                         shape: RoundedRectangleBorder(
                           borderRadius: BorderRadius.circular(tokens.cardRadius),
                           side: tokens.subtleBorderSide,
                         ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                '学习语字幕（主轨 · 驱动语种识别与 CEFR 高亮）',
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                track?.primaryBindingId != null
                                    ? '已绑定 · ${track!.primaryLanguageCode} (${track.cues.length} 句)'
                                    : '未绑定主字幕',
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                         color: tokens.bgElevated,
                         shape: RoundedRectangleBorder(
                           borderRadius: BorderRadius.circular(tokens.cardRadius),
                           side: tokens.subtleBorderSide,
                         ),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: <Widget>[
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      '母语字幕（副轨 · 时间重叠自动对齐）',
                                      style: TextStyle(
                                        color: tokens.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      track?.secondaryBindingId != null
                                          ? '已绑定 · ${track!.secondaryLanguageCode}'
                                          : '未绑定副字幕',
                                      style: TextStyle(
                                        color: tokens.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton(
                                key: const ValueKey<String>(
                                  'sub_offset_minus_btn',
                                ),
                                onPressed: () => _nudgeSecondaryOffset(-100),
                                child: const Text('-0.1s'),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: Text(
                                  '${offsetSec}s',
                                  key: const ValueKey<String>(
                                    'sub_offset_value',
                                  ),
                                  style: TextStyle(
                                    fontFamily: tokens.monoFontFamily,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              OutlinedButton(
                                key: const ValueKey<String>(
                                  'sub_offset_plus_btn',
                                ),
                                onPressed: () => _nudgeSecondaryOffset(100),
                                child: const Text('+0.1s'),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '切换或获取字幕来源：',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (widget.embeddedTracks.isNotEmpty) ...<Widget>[
                        for (final emb in widget.embeddedTracks)
                          ListTile(
                            dense: true,
                            title: Text(emb.label),
                            subtitle: Text(
                              emb.isImageTrack
                                  ? '${emb.codec} · 图片字幕暂不支持点词查义，建议使用在线检索字幕或 AI 生成字幕'
                                  : emb.codec,
                            ),
                            trailing: emb.isImageTrack
                                ? Icon(
                                    Icons.warning_amber_rounded,
                                    color: tokens.danger,
                                  )
                                : const Icon(Icons.check_circle_outline),
                          ),
                        const SizedBox(height: 6),
                      ],
                      GridView.count(
                        crossAxisCount: 2,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 3.2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        children: <Widget>[
                          FilledButton.icon(
                            key: const ValueKey<String>('sub_import_local_btn'),
                            onPressed: () => _importLocalSubtitle(
                              SubtitleSlot.primaryTarget,
                            ),
                            icon: const Icon(Icons.folder_open, size: 16),
                            label: const Text('+ 导入本地字幕文件'),
                          ),
                          OutlinedButton(
                            key: const ValueKey<String>(
                              'sub_import_secondary_btn',
                            ),
                            onPressed: () => _importLocalSubtitle(
                              SubtitleSlot.secondaryNative,
                            ),
                            child: const Text('导入本地副轨'),
                          ),
                          OutlinedButton(
                            key: const ValueKey<String>('sub_online_btn'),
                            onPressed: _openOnlineSubtitleSearch,
                            child: const Text('在线检索字幕'),
                          ),
                          OutlinedButton(
                            key: const ValueKey<String>('sub_ai_gen_btn'),
                            onPressed: () => _showStageNotice(
                              'AI 生成字幕将在 Stage 3 接入端侧离线识别引擎',
                            ),
                            child: const Text('AI 生成字幕'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (_translating) ...<Widget>[
                        LinearProgressIndicator(
                          value: _translateProgress?.fraction,
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: Text(
                                _translateProgress?.message ?? '正在准备智能翻译...',
                                style: TextStyle(
                                  color: tokens.textSecondary,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            TextButton(
                              key: const ValueKey<String>(
                                'sub_smart_translate_cancel_btn',
                              ),
                              onPressed: () =>
                                  _translateCancelToken?.cancel('user cancelled'),
                              child: const Text('取消'),
                            ),
                          ],
                        ),
                      ] else
                        OutlinedButton.icon(
                          key: const ValueKey<String>('sub_smart_translate_btn'),
                          onPressed: _runSmartTranslation,
                          icon: const Icon(Icons.translate, size: 16),
                          label: const Text('副轨「智能翻译」'),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
