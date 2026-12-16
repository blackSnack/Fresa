import 'dart:async';

import 'package:core_style/core_style.dart';
import 'package:engine_vfs/engine_vfs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'import_providers.dart';

/// L1 Remote Connection Manager supporting CRUD, `libsodium`-ready encrypted
/// credential storage, and connection diagnostics (`测试连接`).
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
      await _loadConnections();
    }
  }

  Future<void> _testConnection(VfsConnectionConfig conn) async {
    if (_testingId != null) return;
    setState(() {
      _testingId = conn.id;
      _testStatusByConnId[conn.id] = '正在连接校验...';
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

  Future<void> _deleteConnection(VfsConnectionConfig conn) async {
    final res = await ref
        .read(remoteConnectionRepositoryProvider)
        .deleteConnection(conn.id);
    if (!mounted) return;
    if (res.isOk) {
      await _loadConnections();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  OutlinedButton.icon(
                    key: const ValueKey<String>('remote_conn_back_btn'),
                    onPressed: widget.onBack,
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('返回'),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '$_protocolLabel 连接管理',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              FilledButton.icon(
                key: const ValueKey<String>('remote_conn_add_btn'),
                onPressed: () => _openConnectionForm(),
                icon: const Icon(Icons.add, size: 18),
                label: Text('添加 $_protocolLabel 连接'),
              ),
            ],
          ),
          if (_errorMessage != null) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _errorMessage!,
              style: TextStyle(color: tokens.danger, fontSize: 13),
            ),
          ],
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _connections.isEmpty
                    ? Center(
                        child: Text(
                          '暂无已保存的 $_protocolLabel 连接，点击右上角添加即可开始浏览。',
                          style: TextStyle(color: tokens.textSecondary),
                        ),
                      )
                    : ListView.separated(
                        itemCount: _connections.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, idx) {
                          final conn = _connections[idx];
                          final testMsg = _testStatusByConnId[conn.id];
                          final testErr =
                              _testIsErrorByConnId[conn.id] ?? false;

                          return Card(
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  Row(
                                    children: <Widget>[
                                      Icon(
                                        Icons.cloud_queue_outlined,
                                        color: tokens.accentPrimary,
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: <Widget>[
                                            Text(
                                              conn.name,
                                              style: TextStyle(
                                                color: tokens.textPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              conn.endpointUrl,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: tokens.textSecondary,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      if (conn.hasCredentials)
                                        Chip(
                                          label: Text(
                                            '已加密凭据',
                                            style: TextStyle(
                                              color: tokens.textSecondary,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (testMsg != null) ...<Widget>[
                                    const SizedBox(height: 8),
                                    Text(
                                      testMsg,
                                      key: ValueKey<String>(
                                        'remote_conn_status_${conn.id}',
                                      ),
                                      style: TextStyle(
                                        color: testErr
                                            ? tokens.danger
                                            : tokens.accentPrimary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.end,
                                    children: <Widget>[
                                      OutlinedButton(
                                        key: ValueKey<String>(
                                          'remote_conn_test_${conn.id}',
                                        ),
                                        onPressed: _testingId == conn.id
                                            ? null
                                            : () => _testConnection(conn),
                                        child: Text(
                                          _testingId == conn.id
                                              ? '测试中...'
                                              : '测试连接',
                                        ),
                                      ),
                                      OutlinedButton(
                                        key: ValueKey<String>(
                                          'remote_conn_edit_${conn.id}',
                                        ),
                                        onPressed: () =>
                                            _openConnectionForm(conn),
                                        child: const Text('编辑'),
                                      ),
                                      TextButton(
                                        key: ValueKey<String>(
                                          'remote_conn_delete_${conn.id}',
                                        ),
                                        onPressed: () =>
                                            _deleteConnection(conn),
                                        style: TextButton.styleFrom(
                                          foregroundColor: tokens.danger,
                                        ),
                                        child: const Text('删除'),
                                      ),
                                      FilledButton.icon(
                                        key: ValueKey<String>(
                                          'remote_conn_open_${conn.id}',
                                        ),
                                        onPressed: () =>
                                            widget.onSelectConnection(conn),
                                        icon: const Icon(
                                          Icons.folder_open_outlined,
                                          size: 16,
                                        ),
                                        label: const Text('浏览目录'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ],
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
  String? _formError;
  bool _saving = false;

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

  Future<void> _save() async {
    if (_saving) return;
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
    final res = await ref.read(remoteConnectionRepositoryProvider).saveConnection(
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

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final isEdit = widget.existing != null;
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                isEdit
                    ? '编辑 ${widget.protocolLabel} 连接'
                    : '添加 ${widget.protocolLabel} 连接',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey<String>('webdav_form_name'),
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText: '连接名称',
                  hintText: _isSmb
                      ? '例如：局域网媒体共享 SMB'
                      : '例如：个人 WebDAV 媒体库',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('webdav_form_url'),
                controller: _urlCtrl,
                decoration: InputDecoration(
                  labelText: _isSmb ? 'SMB 服务器地址' : '服务器地址',
                  hintText: _isSmb
                      ? 'smb://192.168.1.10/media（默认端口 445）'
                      : 'https://dav.example.com/media',
                ),
              ),
              if (_isSmb) ...<Widget>[
                const SizedBox(height: 6),
                SwitchListTile(
                  key: const ValueKey<String>('remote_form_anonymous_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('匿名访问（Guest）'),
                  value: _anonymous,
                  onChanged: (val) => setState(() => _anonymous = val),
                ),
              ],
              if (!(_isSmb && _anonymous)) ...<Widget>[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('webdav_form_user'),
                  controller: _userCtrl,
                  decoration: InputDecoration(
                    labelText: isEdit ? '用户名（留空保留原凭据）' : '用户名（可选）',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('webdav_form_pass'),
                  controller: _passCtrl,
                  obscureText: true,
                  decoration: InputDecoration(
                    labelText: isEdit ? '密码（留空不修改）' : '密码（加密存储）',
                  ),
                ),
              ],
              if (_formError != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _formError!,
                  style: TextStyle(color: tokens.danger, fontSize: 12.5),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey<String>('webdav_form_save_btn'),
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? '保存中...' : '保存连接'),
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
