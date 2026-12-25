import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/import_actions.dart';
import '../application/import_view_models.dart';
import 'remote_browser_view.dart';

/// `+ 添加分集` modal offering deduplicated `本地文件`, `WebDAV`, and `SMB`
/// remote browsing append.
class AddEpisodesSheet extends ConsumerStatefulWidget {
  const AddEpisodesSheet({
    super.key,
    required this.containerId,
    this.onCompleted,
  });

  final String containerId;
  final ValueChanged<AppendEpisodesResultVm>? onCompleted;

  @override
  ConsumerState<AddEpisodesSheet> createState() => _AddEpisodesSheetState();
}

class _AddEpisodesSheetState extends ConsumerState<AddEpisodesSheet> {
  String? _statusMessage;
  bool _isError = false;
  bool _busy = false;
  VfsProtocol? _pickingProtocol;
  List<VfsConnectionConfig>? _remoteChoices;
  VfsConnectionConfig? _activeRemoteConn;

  Future<void> _pickAndAppendLocalFiles() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res = await ref
          .read(importLocalActionsProvider)
          .pickAndAppendLocalEpisodes(widget.containerId);
      if (!mounted) return;
      res.fold(
        onOk: (result) {
          if (result == null) return;
          setState(() {
            _statusMessage =
                '已新增 ${result.addedCount} 集，自动去重跳过 ${result.skippedDuplicateCount} 集';
            _isError = false;
          });
          widget.onCompleted?.call(result);
        },
        onErr: (err) => setState(() {
          _statusMessage = err.message;
          _isError = true;
        }),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openRemoteSelector(VfsProtocol protocol) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _pickingProtocol = protocol;
      _statusMessage = null;
      _isError = false;
    });
    final label = protocol == VfsProtocol.smb ? 'SMB' : 'WebDAV';
    try {
      final connRes = await ref
          .read(importRemoteActionsProvider)
          .listConnections(protocol: protocol);
      if (!mounted) return;
      connRes.fold(
        onErr: (err) => setState(() {
          _pickingProtocol = null;
          _statusMessage = err.message;
          _isError = true;
        }),
        onOk: (conns) {
          if (conns.isEmpty) {
            setState(() {
              _pickingProtocol = null;
              _statusMessage = '暂无已保存的 $label 连接，请先在「导入」页添加';
              _isError = true;
            });
          } else if (conns.length == 1) {
            setState(() => _activeRemoteConn = conns.first);
          } else {
            setState(() => _remoteChoices = conns);
          }
        },
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _appendRemoteDrafts(List<SeriesEpisodeDraftVm> drafts) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final res =
          await ref.read(importLocalActionsProvider).appendEpisodesToSeries(
                containerId: widget.containerId,
                candidates: drafts,
                deferMetadataProbe: true,
              );
      if (!mounted) return;
      res.fold(
        onOk: (result) {
          setState(() {
            _activeRemoteConn = null;
            _remoteChoices = null;
            _pickingProtocol = null;
            _statusMessage =
                '已新增 ${result.addedCount} 集，自动去重跳过 ${result.skippedDuplicateCount} 集';
            _isError = false;
          });
          widget.onCompleted?.call(result);
        },
        onErr: (err) => setState(() {
          _activeRemoteConn = null;
          _remoteChoices = null;
          _pickingProtocol = null;
          _statusMessage = err.message;
          _isError = true;
        }),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final activeConn = _activeRemoteConn;
    if (activeConn != null) {
      return Dialog(
        backgroundColor: tokens.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.sheetRadius),
          side: tokens.subtleBorderSide,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 540),
          child: RemoteBrowserView(
            connection: activeConn,
            onBack: () => setState(() {
              _activeRemoteConn = null;
              _pickingProtocol = null;
            }),
            onEpisodesPicked: _appendRemoteDrafts,
          ),
        ),
      );
    }

    final choices = _remoteChoices;
    if (choices != null) {
      final label = _pickingProtocol == VfsProtocol.smb ? 'SMB' : 'WebDAV';
      return Dialog(
        backgroundColor: tokens.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.sheetRadius),
          side: tokens.subtleBorderSide,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 420),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    IconButton(
                      onPressed: () => setState(() {
                        _remoteChoices = null;
                        _pickingProtocol = null;
                      }),
                      icon: EchoV6Icon(
                        EchoV6IconKind.back,
                        size: 16,
                        color: tokens.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '选择 $label 连接',
                        style: TextStyle(
                          color: tokens.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.separated(
                    itemCount: choices.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final c = choices[idx];
                      return Material(
                        color: tokens.bgElevated,
                        borderRadius: BorderRadius.circular(tokens.cardRadius),
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(tokens.cardRadius),
                          onTap: () => setState(() {
                            _remoteChoices = null;
                            _activeRemoteConn = c;
                          }),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(tokens.cardRadius),
                              border: Border.fromBorderSide(
                                tokens.subtleBorderSide,
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                EchoV6Icon(
                                  c.protocol == VfsProtocol.smb
                                      ? EchoV6IconKind.server
                                      : EchoV6IconKind.cloud,
                                  size: 18,
                                  color: tokens.accentPrimary,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      Text(
                                        c.name,
                                        style: TextStyle(
                                          color: tokens.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        c.endpointUrl,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: tokens.textSecondary,
                                          fontFamily: tokens.monoFontFamily,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                EchoV6Icon(
                                  EchoV6IconKind.chev,
                                  size: 14,
                                  color: tokens.textTertiary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final field = _V6SheetButtonTheme(tokens: tokens);
    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.sheetRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '+ 添加分集',
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const ValueKey<String>('add_episodes_close_btn'),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: EchoV6Icon(
                      EchoV6IconKind.close,
                      size: 16,
                      color: tokens.textSecondary,
                    ),
                  ),
                ],
              ),
              if (_statusMessage != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _statusMessage!,
                  style: TextStyle(
                    color: _isError ? tokens.danger : tokens.accentAcoustic,
                    fontSize: 13,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton(
                key: const ValueKey<String>('add_episodes_local_btn'),
                style: field.primaryStyle,
                onPressed: _busy ? null : _pickAndAppendLocalFiles,
                child: const Text('本地文件'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey<String>('add_episodes_webdav_btn'),
                style: field.secondaryStyle,
                onPressed: _busy
                    ? null
                    : () => _openRemoteSelector(VfsProtocol.webdav),
                child: const Text('WebDAV'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const ValueKey<String>('add_episodes_smb_btn'),
                style: field.secondaryStyle,
                onPressed: _busy
                    ? null
                    : () => _openRemoteSelector(VfsProtocol.smb),
                child: const Text('SMB'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _V6SheetButtonTheme {
  const _V6SheetButtonTheme({required this.tokens});

  final EchoStyleTokens tokens;

  ButtonStyle get primaryStyle => FilledButton.styleFrom(
        backgroundColor: tokens.accentPrimary,
        foregroundColor: tokens.onAccentPrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.controlRadius),
        ),
      );

  ButtonStyle get secondaryStyle => OutlinedButton.styleFrom(
        foregroundColor: tokens.textPrimary,
        side: tokens.subtleBorderSide,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.controlRadius),
        ),
      );
}
