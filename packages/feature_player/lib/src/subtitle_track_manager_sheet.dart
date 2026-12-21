import 'dart:typed_data';

import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:engine_subtitle/engine_subtitle.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'online_subtitle_search_dialog.dart';
import 'player_providers.dart';

/// Selected local subtitle bytes returned by a platform picker or test double.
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

/// V6 bottom sheet for dual-slot, four-source subtitle management.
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
  SubtitleSlot? _selectedSlot;

  late final TextEditingController _onlineQueryController;
  List<OnlineSubtitleCandidate> _onlineResults =
      const <OnlineSubtitleCandidate>[];
  bool _onlineSearching = false;
  String? _onlineError;
  CancelToken? _onlineCancelToken;

  @override
  void initState() {
    super.initState();
    _onlineQueryController =
        TextEditingController(text: _cleanQuery(widget.initialSearchQuery));
    _reload();
  }

  @override
  void dispose() {
    _translateCancelToken?.cancel('sheet disposed');
    _onlineCancelToken?.cancel('sheet disposed');
    _onlineQueryController.dispose();
    super.dispose();
  }

  static String _cleanQuery(String raw) => raw
      .trim()
      .replaceFirst(
        RegExp(r'\.(mp4|mkv|mov|webm|avi|mp3|m4a|flac|wav|m3u8)$',
            caseSensitive: false),
        '',
      )
      .replaceAll('_', ' ')
      .trim();

  Future<void> _reload() async {
    final res = await widget.repository.loadAlignedTrack(widget.mediaId);
    if (!mounted) return;
    res.fold(
      onOk: (track) => setState(() {
        _track = track;
        _loading = false;
      }),
      onErr: (error) => setState(() {
        _statusMessage = error.message;
        _isError = true;
        _loading = false;
      }),
    );
  }

  Future<void> _nudgeSecondaryOffset(int deltaMs) async {
    final current = _track?.secondaryOffsetMs ?? 0;
    final res = await widget.repository.updateSecondaryOffset(
      mediaId: widget.mediaId,
      offsetMs: current + deltaMs,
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
      onErr: (error) => setState(() {
        _statusMessage = error.message;
        _isError = true;
      }),
    );
  }

  Future<void> _importLocalSubtitle(SubtitleSlot targetSlot) async {
    final pick = await widget.pickLocalSubtitle();
    if (pick == null || !mounted) return;

    final decoded = EncodingDetector.detectAndDecode(pick.bytes);
    if (decoded.isErr) {
      _setError(decoded.errorOrNull!.message);
      return;
    }
    final parsed = FormatParser.parse(
      rawText: decoded.valueOrNull!.text,
      fileName: pick.fileName,
      rawBytes: pick.bytes,
    );
    if (parsed.isErr) {
      _setError(parsed.errorOrNull!.message);
      return;
    }

    final normalized = SubtitleNormalizer.normalize(parsed.valueOrNull!);
    var splitBilingual = false;
    if (targetSlot == SubtitleSlot.primaryTarget) {
      final splitPreview = SubtitleNormalizer.detectAndSplitBilingual(normalized);
      if (splitPreview.isBilingualDetected && mounted) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('检测到双语混排字幕'),
            content: const Text(
              '检测到该文件同时包含学习语与母语双行字幕，是否自动拆分为「学习语主轨 + 母语副轨」？',
            ),
            actions: <Widget>[
              TextButton(
                key: const ValueKey<String>('bilingual_keep_single_btn'),
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('仅作单轨'),
              ),
              FilledButton(
                key: const ValueKey<String>('bilingual_split_confirm_btn'),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('拆分绑定双轨'),
              ),
            ],
          ),
        );
        if (!mounted) return;
        splitBilingual = confirmed ?? false;
      }
    }

    final result = await widget.repository.bindLocalSubtitle(
      mediaId: widget.mediaId,
      slot: targetSlot,
      languageCode: targetSlot == SubtitleSlot.primaryTarget ? 'en' : 'zh',
      bytes: pick.bytes,
      fileName: pick.fileName,
      splitBilingual: splitBilingual,
    );
    if (!mounted) return;
    result.fold(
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
      onErr: (error) => _setError(error.message),
    );
  }

  void _setError(String message) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _isError = true;
    });
  }

  SubtitleGatewayClient _gateway() =>
      widget.gatewayClient ?? ref.read(subtitleGatewayClientProvider);

  Future<void> _searchOnlineInline() async {
    final query = _onlineQueryController.text.trim();
    if (query.isEmpty) {
      setState(() => _onlineError = '请输入检索关键词');
      return;
    }
    _onlineCancelToken?.cancel();
    final token = CancelToken();
    _onlineCancelToken = token;
    setState(() {
      _onlineSearching = true;
      _onlineError = null;
    });
    final result = await _gateway().searchSubtitles(
      query: query,
      language: _selectedSlot == SubtitleSlot.secondaryNative ? 'zh' : 'en',
      cancelToken: token,
    );
    if (!mounted || token.isCancelled) return;
    result.fold(
      onOk: (data) => setState(() {
        _onlineSearching = false;
        _onlineResults = data.items;
      }),
      onErr: (error) => setState(() {
        _onlineSearching = false;
        _onlineError = error.message;
      }),
    );
  }

  Future<void> _bindInlineOnline(OnlineSubtitleCandidate item) async {
    final slot = _selectedSlot;
    if (slot == null) return;
    final token = CancelToken();
    _onlineCancelToken?.cancel();
    _onlineCancelToken = token;
    setState(() {
      _onlineSearching = true;
      _onlineError = null;
    });
    final downloaded = await _gateway().downloadSubtitle(
      provider: item.provider,
      downloadToken: item.downloadToken,
      fileName: item.title,
      cancelToken: token,
    );
    if (!mounted || token.isCancelled) return;
    if (downloaded.isErr) {
      setState(() {
        _onlineSearching = false;
        _onlineError = downloaded.errorOrNull!.message;
      });
      return;
    }
    final bytes = downloaded.valueOrNull!.bytes;
    final result = await widget.repository.bindLocalSubtitle(
      mediaId: widget.mediaId,
      slot: slot,
      languageCode: item.language.trim().isEmpty
          ? (slot == SubtitleSlot.primaryTarget ? 'en' : 'zh')
          : item.language.trim().toLowerCase(),
      bytes: bytes,
      fileName: downloaded.valueOrNull!.fileName,
      originType: SubtitleOriginType.onlineDl,
    );
    if (!mounted) return;
    result.fold(
      onOk: (updated) {
        setState(() {
          _track = updated;
          _onlineSearching = false;
          _statusMessage = '已下载并绑定在线字幕';
          _isError = false;
        });
        widget.onTrackUpdated(updated);
      },
      onErr: (error) => setState(() {
        _onlineSearching = false;
        _onlineError = error.message;
      }),
    );
  }

  Future<void> _openOnlineFallback() async {
    final slot = _selectedSlot ?? SubtitleSlot.primaryTarget;
    await showDialog<AlignedSubtitleTrack>(
      context: context,
      builder: (_) => OnlineSubtitleSearchDialog(
        mediaId: widget.mediaId,
        repository: widget.repository,
        initialQuery: _onlineQueryController.text,
        initialSlot: slot,
        gatewayClient: widget.gatewayClient,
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
    final service = widget.translationService ??
        ref.read(smartTranslationServiceProvider) ??
        SmartTranslationService(repository: widget.repository, gateway: _gateway());
    final token = CancelToken();
    _translateCancelToken = token;
    setState(() {
      _translating = true;
      _translateProgress = null;
      _statusMessage = null;
      _isError = false;
    });
    final result = await service.translateMediaSecondaryTrack(
      mediaId: widget.mediaId,
      targetLanguageCode: 'zh',
      cancelToken: token,
      onProgress: (progress) {
        if (!mounted || token.isCancelled) return;
        setState(() => _translateProgress = progress);
      },
    );
    if (!mounted) return;
    result.fold(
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
      onErr: (error) => setState(() {
        _translating = false;
        _translateProgress = null;
        _statusMessage = error.message;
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
    final offsetText = ((track?.secondaryOffsetMs ?? 0) / 1000).toStringAsFixed(1);

    return Material(
      color: tokens.bgCanvas,
      child: SafeArea(
        top: false,
        child: Container(
          constraints: const BoxConstraints(maxHeight: 760),
          decoration: BoxDecoration(
            color: tokens.bgCanvas,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(tokens.sheetRadius),
            ),
          ),
          child: _loading
              ? const SizedBox(
                  height: 260,
                  child: Center(child: CircularProgressIndicator()),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SizedBox(
                        height: 38,
                        child: Stack(
                          alignment: Alignment.center,
                          children: <Widget>[
                            Text(
                              _selectedSlot == null ? '字幕轨道管理' : '选择字幕来源',
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: _SheetCircleButton(
                                key: const ValueKey<String>('sub_mgr_close_btn'),
                                onPressed: () {
                                  if (_selectedSlot != null) {
                                    setState(() => _selectedSlot = null);
                                  } else {
                                    Navigator.of(context).pop();
                                  }
                                },
                                child: EchoV6Icon(
                                  _selectedSlot == null
                                      ? EchoV6IconKind.close
                                      : EchoV6IconKind.back,
                                  size: 15,
                                  color: tokens.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_statusMessage != null) ...<Widget>[
                        const SizedBox(height: 8),
                        Container(
                          key: const ValueKey<String>('sub_mgr_status_banner'),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: tokens.bgSurface,
                            borderRadius:
                                BorderRadius.circular(tokens.controlRadius),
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
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      if (_selectedSlot == null)
                        _buildSlotChooser(context, tokens, track, offsetText)
                      else
                        _buildSourcePicker(context, tokens),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildSlotChooser(
    BuildContext context,
    EchoStyleTokens tokens,
    AlignedSubtitleTrack? track,
    String offsetText,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SlotCard(
          key: const ValueKey<String>('sub_primary_slot_card'),
          title: '主轨',
          subtitle: track?.primaryBindingId != null
              ? '已绑定 · ${track!.primaryLanguageCode} (${track.cues.length} 句)'
              : '未绑定主字幕',
          onTap: () => setState(() => _selectedSlot = SubtitleSlot.primaryTarget),
        ),
        const SizedBox(height: 8),
        _SlotCard(
          key: const ValueKey<String>('sub_secondary_slot_card'),
          title: '副轨',
          subtitle: track?.secondaryBindingId != null
              ? '已绑定 · ${track!.secondaryLanguageCode}'
              : '未绑定副字幕',
          onTap: () =>
              setState(() => _selectedSlot = SubtitleSlot.secondaryNative),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(tokens.cardRadius),
            border: Border.fromBorderSide(tokens.subtleBorderSide),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '副字幕延迟微调',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              _OffsetButton(
                key: const ValueKey<String>('sub_offset_minus_btn'),
                label: '-',
                onPressed: () => _nudgeSecondaryOffset(-100),
              ),
              SizedBox(
                width: 52,
                child: Text(
                  '${offsetText}s',
                  key: const ValueKey<String>('sub_offset_value'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 12,
                  ),
                ),
              ),
              _OffsetButton(
                key: const ValueKey<String>('sub_offset_plus_btn'),
                label: '+',
                onPressed: () => _nudgeSecondaryOffset(100),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSourcePicker(BuildContext context, EchoStyleTokens tokens) {
    final slot = _selectedSlot!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _SourceCard(
          number: '1',
          title: '视频内嵌字幕',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (widget.embeddedTracks.isEmpty)
                Text(
                  '未发现可绑定的内嵌文字轨道',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                )
              else
                for (final embedded in widget.embeddedTracks)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      '${embedded.label} · ${embedded.codec}',
                      style: TextStyle(
                        color: embedded.isImageTrack
                            ? tokens.danger
                            : tokens.textPrimary,
                        fontSize: 12,
                      ),
                    ),
                  ),
              const SizedBox(height: 3),
              Text(
                'PGS 图片字幕暂不支持查词，请选择本地、在线或 AI 来源。',
                style: TextStyle(color: tokens.textTertiary, fontSize: 11),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _SourceCard(
          number: '2',
          title: '本地外挂字幕文件',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                'SRT / ASS / SSA / VTT / LRC / SMI',
                style: TextStyle(color: tokens.textSecondary, fontSize: 11),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey<String>('sub_import_local_btn'),
                onPressed: () => _importLocalSubtitle(slot),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(
                    color: tokens.borderSubtle,
                    width: tokens.borderWidth,
                    style: BorderStyle.solid,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(tokens.controlRadius),
                  ),
                ),
                child: const Text('+ 导入本地字幕文件'),
              ),
              if (slot == SubtitleSlot.secondaryNative)
                Text(
                  '当前将绑定到副轨',
                  style: TextStyle(color: tokens.textTertiary, fontSize: 11),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        _SourceCard(
          number: '3',
          title: '在线检索字幕',
          child: _buildInlineOnlineSearch(context, tokens),
        ),
        const SizedBox(height: 8),
        _SourceCard(
          number: '4',
          title: 'AI 生成字幕',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '端侧生成进度与来源绑定状态会保留在当前轨道。',
                style: TextStyle(color: tokens.textSecondary, fontSize: 11),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton(
                      key: const ValueKey<String>('sub_ai_gen_btn'),
                      onPressed: () => _showStageNotice(
                        'AI 生成字幕将在端侧离线识别引擎接入后开始',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: tokens.accentPrimary,
                        foregroundColor: tokens.onAccentPrimary,
                      ),
                      child: const Text('AI 生成字幕'),
                    ),
                  ),
                  if (slot == SubtitleSlot.secondaryNative) ...<Widget>[
                    const SizedBox(width: 7),
                    Expanded(
                      child: OutlinedButton(
                        key: const ValueKey<String>('sub_smart_translate_btn'),
                        onPressed: _translating ? null : _runSmartTranslation,
                        child: const Text('智能翻译'),
                      ),
                    ),
                  ],
                ],
              ),
              if (_translating) ...<Widget>[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  key: const ValueKey<String>('sub_ai_progress'),
                  value: _translateProgress?.fraction,
                  color: tokens.accentAcoustic,
                  backgroundColor: tokens.bgElevated,
                ),
                const SizedBox(height: 5),
                Text(
                  _translateProgress?.message ?? '正在准备智能翻译...',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInlineOnlineSearch(BuildContext context, EchoStyleTokens tokens) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                key: const ValueKey<String>('online_sub_query_input'),
                controller: _onlineQueryController,
                decoration: const InputDecoration(
                  labelText: '剧名 / 影片名 / 季集关键词',
                  isDense: true,
                ),
                onSubmitted: (_) => _searchOnlineInline(),
              ),
            ),
            const SizedBox(width: 7),
            FilledButton(
              key: const ValueKey<String>('online_sub_search_btn'),
              onPressed: _onlineSearching ? null : _searchOnlineInline,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(_onlineSearching ? '检索中...' : '检索'),
            ),
          ],
        ),
        if (_onlineError != null) ...<Widget>[
          const SizedBox(height: 6),
          Text(
            _onlineError!,
            style: TextStyle(color: tokens.danger, fontSize: 11),
          ),
          TextButton(
            key: const ValueKey<String>('sub_online_fallback_btn'),
            onPressed: _openOnlineFallback,
            child: const Text('打开完整在线检索'),
          ),
        ],
        if (_onlineResults.isNotEmpty) ...<Widget>[
          const SizedBox(height: 7),
          for (final item in _onlineResults.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                decoration: BoxDecoration(
                  color: tokens.bgElevated,
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                  border: Border.fromBorderSide(tokens.subtleBorderSide),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${item.title} · ${item.language}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    TextButton(
                      key: ValueKey<String>('online_sub_bind_${item.id}'),
                      onPressed: _onlineSearching
                          ? null
                          : () => _bindInlineOnline(item),
                      child: const Text('下载绑定'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class _SlotCard extends StatelessWidget {
  const _SlotCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        child: Padding(
          padding: const EdgeInsets.all(13),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(color: tokens.textSecondary, fontSize: 11),
                    ),
                  ],
                ),
              ),
              EchoV6Icon(
                EchoV6IconKind.chev,
                size: 16,
                color: tokens.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SourceCard extends StatelessWidget {
  const _SourceCard({
    required this.number,
    required this.title,
    required this.child,
  });

  final String number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.bgElevated,
                  shape: BoxShape.circle,
                ),
                child: Text(
                  number,
                  style: TextStyle(
                    color: tokens.accentAcoustic,
                    fontFamily: tokens.monoFontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                title,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 9),
          child,
        ],
      ),
    );
  }
}

class _OffsetButton extends StatelessWidget {
  const _OffsetButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        side: tokens.subtleBorderSide,
      ),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: SizedBox(
          width: 30,
          height: 28,
          child: Center(
            child: Text(
              label,
              style: TextStyle(color: tokens.textPrimary, fontSize: 14),
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetCircleButton extends StatelessWidget {
  const _SheetCircleButton({
    super.key,
    required this.onPressed,
    required this.child,
  });

  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Material(
      color: tokens.bgElevated,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox.square(
          dimension: 32,
          child: Center(child: child),
        ),
      ),
    );
  }
}
