import 'dart:async';

import 'package:core_style/core_style.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'import_providers.dart';

/// L1 Remote Connection Manager supporting CRUD, encrypted credential storage,
/// inline form validation, and connection diagnostics (`测试连接`).
class RemoteConnectionsView extends ConsumerStatefulWidget {
  const RemoteConnectionsView({
    super.key,
    required this.protocol,
    required this.onBack,
    required this.onSelectConnection,
  });

  final VfsProtocol protocol;
  final VoidCallback onBack;
  final ValueChanged<VfsConnectionConfig> onSelectConnection;

  @override
  ConsumerState<RemoteConnectionsView> createState() =>
      _RemoteConnectionsViewState();
}

class _RemoteConnectionsViewState extends ConsumerState<RemoteConnectionsView> {
  List<VfsConnectionConfig> _connections = const <VfsConnectionConfig>[];
  final Map<String, String> _testStatusByConnId = <String, String>{};
  final Map<String, bool> _testIsErrorByConnId = <String, bool>{};
  bool _loading = true;
  String? _testingId;
  String? _errorMessage;

  String get _protocolLabel => switch (widget.protocol) {
        VfsProtocol.webdav => 'WebDAV',
        VfsProtocol.rss => 'RSS 播客',
        VfsProtocol.smb => 'SMB',
      };

  EchoV6IconKind get _protocolIcon => switch (widget.protocol) {
        VfsProtocol.smb => EchoV6IconKind.server,
        VfsProtocol.webdav => EchoV6IconKind.cloud,
        VfsProtocol.rss => EchoV6IconKind.rss,
      };

  @override
  void initState() {
    super.initState();
    unawaited(_loadConnections());
  }

  Future<void> _loadConnections() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    final repo = ref.read(remoteConnectionRepositoryProvider);
    final res = await repo.listConnections(protocol: widget.protocol);
    if (!mounted) return;
    res.fold(
      onOk: (list) => setState(() {
        _connections = list;
        _loading = false;
      }),
      onErr: (err) => setState(() {
        _errorMessage = err.message;
        _loading = false;
      }),
    );
  }

  Future<void> _openConnectionForm([VfsConnectionConfig? existing]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ConnectionFormDialog(
        protocol: widget.protocol,
        protocolLabel: _protocolLabel,
        existing: existing,
      ),
    );
    if (saved == true && mounted) {
      ref.invalidate(remoteConnectionsProvider(widget.protocol));
      await _loadConnections();
      if (!mounted) return;
      showEchoToast(
        context,
        existing == null ? '已添加 $_protocolLabel 连接' : '已更新连接设置',
      );
    }
  }

  Future<void> _testConnection(VfsConnectionConfig conn) async {
    if (_testingId != null) return;
    setState(() {
      _testingId = conn.id;
      _testStatusByConnId[conn.id] = '正在检测...';
      _testIsErrorByConnId[conn.id] = false;
    });

    final repo = ref.read(remoteConnectionRepositoryProvider);
    final credsRes = await repo.loadCredentials(conn.id);
    if (!mounted) return;
    if (credsRes.isErr) {
      setState(() {
        _testingId = null;
        _testStatusByConnId[conn.id] = credsRes.errorOrNull!.message;
        _testIsErrorByConnId[conn.id] = true;
      });
      return;
    }

    final adapter = ref.read(vfsAdapterFactoryProvider)(
      conn,
      credsRes.valueOrNull,
    );
    final res = await adapter.testConnection();
    if (!mounted) return;
    setState(() {
      _testingId = null;
      res.fold(
        onOk: (_) {
          _testStatusByConnId[conn.id] = '连接成功';
          _testIsErrorByConnId[conn.id] = false;
        },
        onErr: (err) {
          _testStatusByConnId[conn.id] = err.message;
          _testIsErrorByConnId[conn.id] = true;
        },
      );
    });
  }

  Future<void> _confirmDeleteConnection(VfsConnectionConfig conn) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final tokens = EchoStyleTokens.of(dialogContext);
        return Dialog(
          backgroundColor: tokens.bgSurface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.sheetRadius),
            side: tokens.subtleBorderSide,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  EchoModalHeader(
                    title: '删除连接',
                    centered: false,
                    onClose: () => Navigator.of(dialogContext).pop(false),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '确定删除全局连接「${conn.name}」吗？此操作会影响所有学习语库中依赖该连接的未下载远程媒体（打开、播放或刷新时将判定为「来源不可用」）；不会删除远程文件、已下载文件或各库学习记录。',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 13,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      EchoPillButton(
                        label: '取消',
                        compact: true,
                        onTap: () => Navigator.of(dialogContext).pop(false),
                      ),
                      const SizedBox(width: 8),
                      EchoPillButton(
                        label: '删除',
                        compact: true,
                        primary: true,
                        destructive: true,
                        onTap: () => Navigator.of(dialogContext).pop(true),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final res = await ref
        .read(remoteConnectionRepositoryProvider)
        .deleteConnection(conn.id);
    if (!mounted) return;
    if (res.isOk) {
      _testStatusByConnId.remove(conn.id);
      _testIsErrorByConnId.remove(conn.id);
      ref.invalidate(remoteConnectionsProvider(widget.protocol));
      await _loadConnections();
      if (!mounted) return;
      showEchoToast(context, '已删除连接「${conn.name}」');
    } else {
      showEchoToast(context, res.errorOrNull!.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          height: 54,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: <Widget>[
                EchoNavButton.back(
                  key: const ValueKey<String>('remote_conn_back_btn'),
                  onPressed: widget.onBack,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '$_protocolLabel 连接管理',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                EchoPillButton(
                  key: const ValueKey<String>('remote_conn_add_btn'),
                  label: '+ 添加连接',
                  primary: true,
                  onTap: () => _openConnectionForm(),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _errorMessage != null
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  _errorMessage!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: tokens.danger,
                                    fontSize: 13,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                EchoPillButton(
                                  label: '重试',
                                  compact: true,
                                  icon: EchoV6IconKind.refresh,
                                  onTap: _loadConnections,
                                ),
                              ],
                            ),
                          )
                        : _connections.isEmpty
                            ? _EmptyConnectionsState(
                                icon: _protocolIcon,
                                protocolLabel: _protocolLabel,
                                onAdd: () => _openConnectionForm(),
                              )
                            : ListView.separated(
                                itemCount: _connections.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, idx) {
                                  final conn = _connections[idx];
                                  final testMsg = _testStatusByConnId[conn.id];
                                  final testErr =
                                      _testIsErrorByConnId[conn.id] ?? false;
                                  final isOnline = testMsg == '连接成功';
                                  final isTesting = _testingId == conn.id;

                                  return EchoSectionCard(
                                    padding: const EdgeInsets.all(14),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: <Widget>[
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Container(
                                              width: 36,
                                              height: 36,
                                              decoration: BoxDecoration(
                                                color: isOnline
                                                    ? tokens.accentAcousticSoft
                                                    : tokens.bgElevated,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                  tokens.controlRadius,
                                                ),
                                              ),
                                              child: Center(
                                                child: EchoV6Icon(
                                                  _protocolIcon,
                                                  size: 17,
                                                  color: isOnline
                                                      ? tokens.accentAcoustic
                                                      : tokens.textSecondary,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: <Widget>[
                                                  Row(
                                                    children: <Widget>[
                                                      Flexible(
                                                        child: Text(
                                                          conn.name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color: tokens
                                                                .textPrimary,
                                                            fontSize: 14.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                      ),
                                                      const SizedBox(width: 8),
                                                      _MetaChip(
                                                        label: conn.hasCredentials
                                                            ? '账号认证'
                                                            : '匿名',
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Text(
                                                    conn.endpointUrl,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color:
                                                          tokens.textSecondary,
                                                      fontFamily:
                                                          tokens.monoFontFamily,
                                                      fontSize: 11.5,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (testMsg != null) ...<Widget>[
                                          const SizedBox(height: 10),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            decoration: BoxDecoration(
                                              color: testErr
                                                  ? tokens.dangerSoft
                                                  : (isOnline
                                                      ? tokens
                                                          .accentAcousticSoft
                                                      : tokens.bgElevated),
                                              borderRadius:
                                                  BorderRadius.circular(
                                                tokens.controlRadius,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: <Widget>[
                                                if (isTesting) ...<Widget>[
                                                  SizedBox(
                                                    width: 11,
                                                    height: 11,
                                                    child:
                                                        CircularProgressIndicator(
                                                      strokeWidth: 1.6,
                                                      color:
                                                          tokens.textSecondary,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                ] else ...<Widget>[
                                                  Container(
                                                    width: 6,
                                                    height: 6,
                                                    decoration: BoxDecoration(
                                                      color: testErr
                                                          ? tokens.danger
                                                          : (isOnline
                                                              ? tokens
                                                                  .accentAcoustic
                                                              : tokens
                                                                  .textTertiary),
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 6),
                                                ],
                                                Flexible(
                                                  child: Text(
                                                    testMsg,
                                                    key: ValueKey<String>(
                                                      'remote_conn_status_${conn.id}',
                                                    ),
                                                    style: TextStyle(
                                                      color: testErr
                                                          ? tokens.danger
                                                          : (isOnline
                                                              ? tokens
                                                                  .accentAcoustic
                                                              : tokens
                                                                  .textSecondary),
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 12),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 8,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: <Widget>[
                                            EchoPillButton(
                                              key: ValueKey<String>(
                                                'remote_conn_open_${conn.id}',
                                              ),
                                              label: '浏览目录',
                                              primary: true,
                                              compact: true,
                                              onTap: () => widget
                                                  .onSelectConnection(conn),
                                            ),
                                            EchoPillButton(
                                              key: ValueKey<String>(
                                                'remote_conn_test_${conn.id}',
                                              ),
                                              label: isTesting
                                                  ? '检测中...'
                                                  : '测试连接',
                                              compact: true,
                                              loading: isTesting,
                                              onTap: isTesting
                                                  ? null
                                                  : () => _testConnection(conn),
                                            ),
                                            EchoPillButton(
                                              key: ValueKey<String>(
                                                'remote_conn_edit_${conn.id}',
                                              ),
                                              label: '编辑',
                                              compact: true,
                                              onTap: () =>
                                                  _openConnectionForm(conn),
                                            ),
                                            EchoPillButton(
                                              key: ValueKey<String>(
                                                'remote_conn_delete_${conn.id}',
                                              ),
                                              label: '删除',
                                              compact: true,
                                              destructive: true,
                                              onTap: () =>
                                                  _confirmDeleteConnection(
                                                conn,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _EmptyConnectionsState extends StatelessWidget {
  const _EmptyConnectionsState({
    required this.icon,
    required this.protocolLabel,
    required this.onAdd,
  });

  final EchoV6IconKind icon;
  final String protocolLabel;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: EchoSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: tokens.bgElevated,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: EchoV6Icon(
                    icon,
                    size: 22,
                    color: tokens.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '暂无 $protocolLabel 连接',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                protocolLabel == 'SMB'
                    ? '添加局域网共享目录地址（smb://主机/共享名）即可浏览并流式精听。'
                    : '添加 $protocolLabel 服务地址后即可远程浏览与导入媒体。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tokens.textSecondary,
                  fontSize: 12.5,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 16),
              EchoPillButton(
                label: '+ 添加连接',
                primary: true,
                onTap: onAdd,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: tokens.textSecondary,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ConnectionFormDialog extends ConsumerStatefulWidget {
  const _ConnectionFormDialog({
    required this.protocol,
    required this.protocolLabel,
    this.existing,
  });

  final VfsProtocol protocol;
  final String protocolLabel;
  final VfsConnectionConfig? existing;

  @override
  ConsumerState<_ConnectionFormDialog> createState() =>
      _ConnectionFormDialogState();
}

class _ConnectionFormDialogState extends ConsumerState<_ConnectionFormDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  bool _anonymous = false;
  bool _obscurePassword = true;
  bool _saving = false;
  bool _testing = false;
  String? _formError;
  String? _testFeedback;
  bool _testIsError = false;

  bool get _isSmb => widget.protocol == VfsProtocol.smb;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _urlCtrl = TextEditingController(
      text: widget.existing?.endpointUrl ?? (_isSmb ? 'smb://' : 'https://'),
    );
    _userCtrl = TextEditingController();
    _passCtrl = TextEditingController();
    if (_isSmb &&
        widget.existing != null &&
        !widget.existing!.hasCredentials) {
      _anonymous = true;
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _testDraft() async {
    if (_testing || _saving) return;
    final rawUrl = _urlCtrl.text.trim();
    final String normalizedUrl;
    if (_isSmb) {
      final res = validateSmbUrl(rawUrl);
      if (res.isErr) {
        setState(() {
          _testFeedback = res.errorOrNull!.message;
          _testIsError = true;
        });
        return;
      }
      normalizedUrl = res.valueOrNull!.canonicalUrl;
    } else {
      final res = validateHttpUrl(rawUrl);
      if (res.isErr) {
        setState(() {
          _testFeedback = res.errorOrNull!.message;
          _testIsError = true;
        });
        return;
      }
      normalizedUrl = res.valueOrNull!.toString();
    }

    setState(() {
      _testing = true;
      _formError = null;
      _testFeedback = '正在测试连接...';
      _testIsError = false;
    });

    final useAnonymous = _isSmb && _anonymous;
    VfsCredentials? creds;
    if (!useAnonymous) {
      if (_userCtrl.text.isNotEmpty || _passCtrl.text.isNotEmpty) {
        creds = VfsCredentials(
          username: _userCtrl.text.trim(),
          password: _passCtrl.text,
        );
      } else if (widget.existing != null && widget.existing!.hasCredentials) {
        final loaded = await ref
            .read(remoteConnectionRepositoryProvider)
            .loadCredentials(widget.existing!.id);
        if (!mounted) return;
        creds = loaded.valueOrNull;
      }
    }

    final draftConfig = VfsConnectionConfig(
      id: widget.existing?.id ?? 'draft-test',
      protocol: widget.protocol,
      name: _nameCtrl.text.trim(),
      endpointUrl: normalizedUrl,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      hasCredentials: creds != null,
    );
    final adapter = ref.read(vfsAdapterFactoryProvider)(draftConfig, creds);
    final res = await adapter.testConnection();
    if (!mounted) return;
    setState(() {
      _testing = false;
      res.fold(
        onOk: (_) {
          _testFeedback = '连接成功';
          _testIsError = false;
        },
        onErr: (err) {
          _testFeedback = err.message;
          _testIsError = true;
        },
      );
    });
  }

  Future<void> _save() async {
    if (_saving || _testing) return;
    setState(() {
      _saving = true;
      _formError = null;
    });
    final useAnonymous = _isSmb && _anonymous;
    final hasAuthInput =
        !useAnonymous && (_userCtrl.text.isNotEmpty || _passCtrl.text.isNotEmpty);
    final creds = hasAuthInput
        ? VfsCredentials(
            username: _userCtrl.text.trim(),
            password: _passCtrl.text,
          )
        : null;
    final res =
        await ref.read(remoteConnectionRepositoryProvider).saveConnection(
              id: widget.existing?.id,
              protocol: widget.protocol,
              name: _nameCtrl.text,
              endpointUrl: _urlCtrl.text,
              credentials: creds,
              clearCredentials: useAnonymous,
            );
    if (!mounted) return;
    res.fold(
      onOk: (_) => Navigator.of(context).pop(true),
      onErr: (err) => setState(() {
        _saving = false;
        _formError = err.message;
      }),
    );
  }

  InputDecoration _fieldDecoration(
    EchoStyleTokens tokens, {
    required String labelText,
    String? hintText,
    Widget? suffixIcon,
  }) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      borderSide: tokens.subtleBorderSide,
    );
    return InputDecoration(
      labelText: labelText,
      hintText: hintText,
      isDense: true,
      filled: true,
      fillColor: tokens.bgElevated,
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: BorderSide(color: tokens.accentPrimary),
      ),
      suffixIcon: suffixIcon,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isEdit = widget.existing != null;
    final busy = _saving || _testing;
    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.sheetRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: isEdit
                    ? '编辑 ${widget.protocolLabel} 连接'
                    : '添加 ${widget.protocolLabel} 连接',
                centered: false,
                onClose: busy ? null : () => Navigator.of(context).pop(false),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey<String>('webdav_form_name'),
                controller: _nameCtrl,
                textInputAction: TextInputAction.next,
                decoration: _fieldDecoration(
                  tokens,
                  labelText: '连接名称',
                  hintText: _isSmb ? '例如：局域网媒体共享 SMB' : '例如：个人 WebDAV 媒体库',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey<String>('webdav_form_url'),
                controller: _urlCtrl,
                textInputAction: TextInputAction.next,
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 13,
                ),
                decoration: _fieldDecoration(
                  tokens,
                  labelText: _isSmb ? 'SMB 服务器地址' : '服务器地址',
                  hintText: _isSmb
                      ? r'smb://192.168.1.10/共享名 或 \\主机\共享名'
                      : 'https://dav.example.com/media',
                ),
              ),
              if (_isSmb) ...<Widget>[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.bgElevated,
                    borderRadius: BorderRadius.circular(tokens.controlRadius),
                    border: Border.fromBorderSide(tokens.subtleBorderSide),
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '匿名访问（Guest / 当前系统凭据）',
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Switch.adaptive(
                        key: const ValueKey<String>(
                          'remote_form_anonymous_switch',
                        ),
                        value: _anonymous,
                        onChanged: busy
                            ? null
                            : (val) => setState(() {
                                  _anonymous = val;
                                  _testFeedback = null;
                                }),
                      ),
                    ],
                  ),
                ),
              ],
              if (!(_isSmb && _anonymous)) ...<Widget>[
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('webdav_form_user'),
                  controller: _userCtrl,
                  textInputAction: TextInputAction.next,
                  decoration: _fieldDecoration(
                    tokens,
                    labelText: isEdit ? '用户名（留空保留原凭据）' : '用户名（可选）',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('webdav_form_pass'),
                  controller: _passCtrl,
                  obscureText: _obscurePassword,
                  decoration: _fieldDecoration(
                    tokens,
                    labelText: isEdit ? '密码（留空不修改）' : '密码（加密存储）',
                    suffixIcon: IconButton(
                      tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                      onPressed: () => setState(
                        () => _obscurePassword = !_obscurePassword,
                      ),
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                        color: tokens.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
              if (_testFeedback != null) ...<Widget>[
                const SizedBox(height: 10),
                Container(
                  key: const ValueKey<String>('remote_form_test_status'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: _testIsError
                        ? tokens.dangerSoft
                        : (_testFeedback == '连接成功'
                            ? tokens.accentAcousticSoft
                            : tokens.bgElevated),
                    borderRadius: BorderRadius.circular(tokens.controlRadius),
                  ),
                  child: Text(
                    _testFeedback!,
                    style: TextStyle(
                      color: _testIsError
                          ? tokens.danger
                          : (_testFeedback == '连接成功'
                              ? tokens.accentAcoustic
                              : tokens.textSecondary),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
              if (_formError != null) ...<Widget>[
                const SizedBox(height: 10),
                Text(
                  _formError!,
                  style: TextStyle(
                    color: tokens.danger,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  EchoPillButton(
                    key: const ValueKey<String>('remote_form_test_btn'),
                    label: _testing ? '测试中...' : '测试连接',
                    compact: true,
                    loading: _testing,
                    onTap: busy ? null : _testDraft,
                  ),
                  EchoPillButton(
                    label: '取消',
                    compact: true,
                    onTap: busy ? null : () => Navigator.of(context).pop(false),
                  ),
                  EchoPillButton(
                    key: const ValueKey<String>('webdav_form_save_btn'),
                    label: _saving ? '保存中...' : '保存连接',
                    primary: true,
                    compact: true,
                    loading: _saving,
                    onTap: busy ? null : _save,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
