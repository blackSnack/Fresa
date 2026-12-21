import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_providers.dart';

/// Unified CRUD view for modular subtitle search & translation providers.
class SubtitleProvidersSettingsView extends ConsumerStatefulWidget {
  const SubtitleProvidersSettingsView({
    super.key,
    required this.domain,
  });

  final String domain;

  @override
  ConsumerState<SubtitleProvidersSettingsView> createState() =>
      _SubtitleProvidersSettingsViewState();
}

class _SubtitleProvidersSettingsViewState
    extends ConsumerState<SubtitleProvidersSettingsView> {
  List<ServiceProviderInstance> _instances = const <ServiceProviderInstance>[];
  bool _loading = true;
  String? _statusMessage;
  bool _statusIsError = false;
  final Map<String, String> _probeMessages = <String, String>{};
  final Map<String, bool> _probeErrors = <String, bool>{};
  final Set<String> _probingIds = <String>{};

  bool get _isSearchDomain => widget.domain == ServiceDomains.subtitleSearch;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant SubtitleProvidersSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.domain != widget.domain) {
      _probeMessages.clear();
      _probeErrors.clear();
      _statusMessage = null;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final store = ref.read(settingsServiceProviderStoreProvider);
    await store.ensureSeededAndMigrated();
    final res = await store.listByDomain(widget.domain);
    if (!mounted) return;
    res.fold(
      onOk: (items) => setState(() {
        _instances = items;
        _loading = false;
      }),
      onErr: (err) => setState(() {
        _loading = false;
        _statusMessage = err.message;
        _statusIsError = true;
      }),
    );
  }

  void _notifyChanged() {
    ref.read(settingsServiceProvidersRevisionProvider.notifier).state++;
  }

  Future<void> _toggleEnabled(ServiceProviderInstance item, bool enabled) async {
    final store = ref.read(settingsServiceProviderStoreProvider);
    final res = await store.setEnabled(item.instanceId, enabled);
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        _notifyChanged();
        _load();
      },
      onErr: (err) => setState(() {
        _statusMessage = err.message;
        _statusIsError = true;
      }),
    );
  }

  Future<void> _probeProvider(ServiceProviderInstance item) async {
    final checker = ref.read(settingsProviderHealthCheckerProvider);
    if (checker == null) {
      setState(() {
        _probeMessages[item.instanceId] = '当前环境未挂载连通检测器';
        _probeErrors[item.instanceId] = true;
      });
      return;
    }
    setState(() {
      _probingIds.add(item.instanceId);
      _probeMessages.remove(item.instanceId);
    });
    final res = await checker(item);
    if (!mounted) return;
    setState(() {
      _probingIds.remove(item.instanceId);
      res.fold(
        onOk: (_) {
          _probeMessages[item.instanceId] = '连通正常';
          _probeErrors[item.instanceId] = false;
        },
        onErr: (err) {
          _probeMessages[item.instanceId] = err.message;
          _probeErrors[item.instanceId] = true;
        },
      );
    });
  }

  Future<void> _deleteInstance(ServiceProviderInstance item) async {
    final store = ref.read(settingsServiceProviderStoreProvider);
    final res = await store.deleteInstance(item.instanceId);
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        _statusMessage = '已删除「${item.displayName}」';
        _statusIsError = false;
        _notifyChanged();
        _load();
      },
      onErr: (err) => setState(() {
        _statusMessage = err.message;
        _statusIsError = true;
      }),
    );
  }

  Future<void> _openOfficialKeyDialog(ServiceProviderInstance item) async {
    final saved = await showDialog<_SecretEditResult>(
      context: context,
      builder: (_) => _OfficialSecretDialog(item: item),
    );
    if (saved == null || !mounted) return;
    final store = ref.read(settingsServiceProviderStoreProvider);
    final res = await store.saveInstance(
      item.copyWith(
        syncScope: saved.syncScope,
        enabled: saved.secretPlaintext != null &&
                saved.secretPlaintext!.trim().isNotEmpty
            ? true
            : (saved.secretPlaintext == '' ? false : item.enabled),
      ),
      secretPlaintext: saved.secretPlaintext,
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        _statusMessage = '已保存「${item.displayName}」配置（密钥已加密存储）';
        _statusIsError = false;
        _notifyChanged();
        _load();
      },
      onErr: (err) => setState(() {
        _statusMessage = err.message;
        _statusIsError = true;
      }),
    );
  }

  Future<void> _openCustomProviderDialog({
    required String typeId,
    ServiceProviderInstance? existing,
  }) async {
    final result = await showDialog<_CustomProviderFormResult>(
      context: context,
      builder: (_) => _CustomProviderDialog(
        domain: widget.domain,
        typeId: typeId,
        existing: existing,
      ),
    );
    if (result == null || !mounted) return;

    final store = ref.read(settingsServiceProviderStoreProvider);
    final config = <String, Object?>{
      'baseUrl': result.baseUrl,
      if (result.model.isNotEmpty) 'model': result.model,
      if (result.allowPrivateNetwork) 'allowPrivateNetwork': true,
    };

    final target = existing != null
        ? existing.copyWith(
            displayName: result.displayName,
            config: config,
            syncScope: result.syncScope,
          )
        : ServiceProviderInstance(
            instanceId: 'custom_${UuidV7.generate()}',
            domain: widget.domain,
            typeId: typeId,
            displayName: result.displayName,
            enabled: true,
            priority: 60 + _instances.length,
            config: config,
            syncScope: result.syncScope,
          );

    final res = await store.saveInstance(
      target,
      secretPlaintext: result.secretPlaintext,
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        _statusMessage = existing != null
            ? '已更新「${result.displayName}」'
            : '已添加「${result.displayName}」';
        _statusIsError = false;
        _notifyChanged();
        _load();
      },
      onErr: (err) => setState(() {
        _statusMessage = err.message;
        _statusIsError = true;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_statusMessage != null) ...<Widget>[
          Container(
            key: const ValueKey<String>('settings_provider_status_banner'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: tokens.bgSurface,
              borderRadius: BorderRadius.circular(tokens.cardRadius * 0.75),
              border: Border.all(
                color: _statusIsError ? tokens.danger : tokens.accentAcoustic,
                width: tokens.borderWidth,
              ),
            ),
            child: Text(
              _statusMessage!,
              style: TextStyle(
                color: _statusIsError ? tokens.danger : tokens.accentAcoustic,
                fontSize: 12,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_isSearchDomain)
          ..._buildSubtitleSearchSections(tokens)
        else
          ..._buildTranslationSections(tokens),
      ],
    );
  }

  List<Widget> _buildSubtitleSearchSections(EchoStyleTokens tokens) {
    final keyless = _instances
        .where(
          (e) =>
              e.typeId == ProviderTypeIds.wyzieSubs ||
              e.typeId == ProviderTypeIds.openSubtitlesPublic,
        )
        .toList(growable: false);
    final official = _instances
        .where(
          (e) =>
              e.typeId == ProviderTypeIds.assrtOfficial ||
              e.typeId == ProviderTypeIds.subdlOfficial ||
              e.typeId == ProviderTypeIds.openSubtitlesOfficial,
        )
        .toList(growable: false);
    final custom = _instances
        .where((e) => e.typeId == ProviderTypeIds.echoHttpSubtitle)
        .toList(growable: false);

    return <Widget>[
      _sectionHeader(tokens, '免 Key 公共源'),
      _card(
        tokens,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
              child: Text(
                '开启后检索时会将清洗后的片名或 OSDB 文件指纹发送给所选第三方公共源；非影视/播客视频建议使用「AI 生成字幕」。',
                style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
              ),
            ),
            for (final item in keyless) ...<Widget>[
              Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _buildProviderTile(tokens, item, subtitle: _typeHint(item.typeId)),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      _sectionHeader(tokens, '官方免费 API 预设'),
      _card(
        tokens,
        Column(
          children: <Widget>[
            for (var i = 0; i < official.length; i++) ...<Widget>[
              if (i > 0)
                Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _buildProviderTile(
                tokens,
                official[i],
                subtitle: official[i].hasCredential
                    ? '已加密保存 Key · ${_syncScopeLabel(official[i].syncScope)}'
                    : '未配置 Key（${_typeHint(official[i].typeId)}）',
                trailingAction: OutlinedButton(
                  key: ValueKey<String>(
                    'settings_provider_config_${official[i].instanceId}',
                  ),
                  onPressed: () => _openOfficialKeyDialog(official[i]),
                  child: Text(official[i].hasCredential ? '修改 Key' : '配置 Key'),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 16),
      Row(
        children: <Widget>[
          Expanded(child: _sectionHeader(tokens, '自定义供应商（Echo 协议）')),
          FilledButton.icon(
            key: const ValueKey<String>('settings_add_custom_sub_provider_btn'),
            onPressed: () => _openCustomProviderDialog(
              typeId: ProviderTypeIds.echoHttpSubtitle,
            ),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('添加自定义供应商'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (custom.isEmpty)
        _card(
          tokens,
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              '尚未添加自定义供应商。支持填入自部署 Echo 网关地址，不填写 Key 则无鉴权访问。',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            ),
          ),
        )
      else
        _card(
          tokens,
          Column(
            children: <Widget>[
              for (var i = 0; i < custom.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                _buildCustomProviderRow(tokens, custom[i]),
              ],
            ],
          ),
        ),
    ];
  }

  List<Widget> _buildTranslationSections(EchoStyleTokens tokens) {
    return <Widget>[
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          FilledButton.icon(
            key: const ValueKey<String>('settings_add_echo_translate_btn'),
            onPressed: () => _openCustomProviderDialog(
              typeId: ProviderTypeIds.echoHttpTranslate,
            ),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('添加 Echo 翻译网关'),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('settings_add_openai_translate_btn'),
            onPressed: () => _openCustomProviderDialog(
              typeId: ProviderTypeIds.openAiCompatibleTranslate,
            ),
            icon: const Icon(Icons.add, size: 16),
            label: const Text('添加 AI 翻译（OpenAI 兼容）'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      if (_instances.isEmpty)
        _card(
          tokens,
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              '尚未配置翻译供应商。支持自部署 Echo 网关或 OpenAI / DeepSeek / Ollama 兼容接口，本地接口可留空 Key。',
              style: TextStyle(color: tokens.textSecondary, fontSize: 12),
            ),
          ),
        )
      else
        _card(
          tokens,
          Column(
            children: <Widget>[
              for (var i = 0; i < _instances.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                _buildCustomProviderRow(tokens, _instances[i]),
              ],
            ],
          ),
        ),
    ];
  }

  Widget _buildProviderTile(
    EchoStyleTokens tokens,
    ServiceProviderInstance item, {
    required String subtitle,
    Widget? trailingAction,
  }) {
    final probeMsg = _probeMessages[item.instanceId];
    final probeErr = _probeErrors[item.instanceId] == true;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.displayName,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailingAction != null) ...<Widget>[
                trailingAction,
                const SizedBox(width: 8),
              ],
              Switch(
                key: ValueKey<String>(
                  'settings_provider_switch_${item.instanceId}',
                ),
                value: item.enabled,
                onChanged: (v) => _toggleEnabled(item, v),
              ),
            ],
          ),
          if (probeMsg != null) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              probeMsg,
              style: TextStyle(
                color: probeErr ? tokens.danger : tokens.accentAcoustic,
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCustomProviderRow(
    EchoStyleTokens tokens,
    ServiceProviderInstance item,
  ) {
    final probing = _probingIds.contains(item.instanceId);
    final probeMsg = _probeMessages[item.instanceId];
    final probeErr = _probeErrors[item.instanceId] == true;
    final authText = item.hasCredential ? 'Bearer 鉴权' : '无鉴权';
    final modelText = item.model.isNotEmpty ? ' · ${item.model}' : '';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.displayName,
                      style: TextStyle(
                        color: tokens.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${item.baseUrl}$modelText · $authText · ${_syncScopeLabel(item.syncScope)}',
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11.5,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Switch(
                key: ValueKey<String>(
                  'settings_provider_switch_${item.instanceId}',
                ),
                value: item.enabled,
                onChanged: (v) => _toggleEnabled(item, v),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              OutlinedButton(
                key: ValueKey<String>(
                  'settings_provider_test_${item.instanceId}',
                ),
                onPressed: probing ? null : () => _probeProvider(item),
                child: Text(probing ? '检测中...' : '测试连通'),
              ),
              OutlinedButton(
                key: ValueKey<String>(
                  'settings_provider_edit_${item.instanceId}',
                ),
                onPressed: () => _openCustomProviderDialog(
                  typeId: item.typeId,
                  existing: item,
                ),
                child: const Text('编辑'),
              ),
              TextButton(
                key: ValueKey<String>(
                  'settings_provider_delete_${item.instanceId}',
                ),
                onPressed: () => _deleteInstance(item),
                child: Text(
                  '删除',
                  style: TextStyle(color: tokens.danger),
                ),
              ),
            ],
          ),
          if (probeMsg != null) ...<Widget>[
            const SizedBox(height: 4),
            Text(
              probeMsg,
              style: TextStyle(
                color: probeErr ? tokens.danger : tokens.accentAcoustic,
                fontSize: 11.5,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeader(EchoStyleTokens tokens, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: tokens.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _card(EchoStyleTokens tokens, Widget child) {
    return Container(
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.all(
          color: tokens.borderSubtle,
          width: tokens.borderWidth,
        ),
      ),
      child: child,
    );
  }

  String _typeHint(String typeId) {
    return switch (typeId) {
      ProviderTypeIds.wyzieSubs => 'IMDb 自动匹配影视字幕',
      ProviderTypeIds.openSubtitlesPublic => '支持 IMDb 与 OSDB 文件指纹',
      ProviderTypeIds.assrtOfficial => '中文/双语字幕全，需免费 Token',
      ProviderTypeIds.subdlOfficial => '支持 ZIP 自动解压，需免费 Key',
      ProviderTypeIds.openSubtitlesOfficial => '官方 REST API，需 Key',
      _ => typeId,
    };
  }

  String _syncScopeLabel(ProviderSyncScope scope) {
    return switch (scope) {
      ProviderSyncScope.synced => '随 E2EE 同步',
      ProviderSyncScope.syncedWithoutSecret => '仅本机保留密钥',
      ProviderSyncScope.deviceLocal => '仅本机',
    };
  }
}

final class _SecretEditResult {
  const _SecretEditResult({
    required this.secretPlaintext,
    required this.syncScope,
  });

  final String? secretPlaintext;
  final ProviderSyncScope syncScope;
}

class _OfficialSecretDialog extends StatefulWidget {
  const _OfficialSecretDialog({required this.item});

  final ServiceProviderInstance item;

  @override
  State<_OfficialSecretDialog> createState() => _OfficialSecretDialogState();
}

class _OfficialSecretDialogState extends State<_OfficialSecretDialog> {
  final TextEditingController _controller = TextEditingController();
  late ProviderSyncScope _syncScope;

  @override
  void initState() {
    super.initState();
    _syncScope = widget.item.syncScope;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return AlertDialog(
      backgroundColor: tokens.bgSurface,
      title: Text('配置 ${widget.item.displayName}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            key: const ValueKey<String>('settings_official_key_input'),
            controller: _controller,
            obscureText: true,
            decoration: InputDecoration(
              labelText: 'API Key / Token',
              hintText: widget.item.hasCredential ? '已加密保存，留空保持不变' : '粘贴免费申请的 Key',
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<ProviderSyncScope>(
            initialValue: _syncScope,
            decoration: const InputDecoration(labelText: '跨端同步范围'),
            items: const <DropdownMenuItem<ProviderSyncScope>>[
              DropdownMenuItem(
                value: ProviderSyncScope.synced,
                child: Text('随 E2EE 同步（含密钥）'),
              ),
              DropdownMenuItem(
                value: ProviderSyncScope.syncedWithoutSecret,
                child: Text('仅同步配置，密钥留本机'),
              ),
              DropdownMenuItem(
                value: ProviderSyncScope.deviceLocal,
                child: Text('仅本机使用'),
              ),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _syncScope = v);
            },
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        if (widget.item.hasCredential)
          TextButton(
            onPressed: () => Navigator.of(context).pop(
              _SecretEditResult(secretPlaintext: '', syncScope: _syncScope),
            ),
            child: const Text('清除 Key'),
          ),
        FilledButton(
          key: const ValueKey<String>('settings_official_key_save_btn'),
          onPressed: () {
            final typed = _controller.text.trim();
            Navigator.of(context).pop(
              _SecretEditResult(
                secretPlaintext: typed.isEmpty ? null : typed,
                syncScope: _syncScope,
              ),
            );
          },
          child: const Text('保存'),
        ),
      ],
    );
  }
}

final class _CustomProviderFormResult {
  const _CustomProviderFormResult({
    required this.displayName,
    required this.baseUrl,
    required this.model,
    required this.allowPrivateNetwork,
    required this.syncScope,
    required this.secretPlaintext,
  });

  final String displayName;
  final String baseUrl;
  final String model;
  final bool allowPrivateNetwork;
  final ProviderSyncScope syncScope;
  final String? secretPlaintext;
}

class _CustomProviderDialog extends StatefulWidget {
  const _CustomProviderDialog({
    required this.domain,
    required this.typeId,
    this.existing,
  });

  final String domain;
  final String typeId;
  final ServiceProviderInstance? existing;

  @override
  State<_CustomProviderDialog> createState() => _CustomProviderDialogState();
}

class _CustomProviderDialogState extends State<_CustomProviderDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _urlController;
  late final TextEditingController _modelController;
  final TextEditingController _keyController = TextEditingController();
  late bool _allowPrivate;
  late ProviderSyncScope _syncScope;
  bool _clearExistingKey = false;
  String? _error;

  bool get _isOpenAi =>
      widget.typeId == ProviderTypeIds.openAiCompatibleTranslate;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _nameController = TextEditingController(
      text: e?.displayName ?? (_isOpenAi ? 'AI 翻译' : '自建字幕网关'),
    );
    _urlController = TextEditingController(text: e?.baseUrl ?? '');
    _modelController = TextEditingController(
      text: e?.model ?? (_isOpenAi ? 'gpt-4o-mini' : ''),
    );
    _allowPrivate = e?.allowPrivateNetwork ?? false;
    _syncScope = e?.syncScope ?? ProviderSyncScope.synced;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _modelController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _nameController.text.trim();
    final url = _urlController.text.trim().replaceAll(RegExp(r'/+$'), '');
    final model = _modelController.text.trim();
    final uri = Uri.tryParse(url);
    if (name.isEmpty) {
      setState(() => _error = '请输入显示名称');
      return;
    }
    if (uri == null ||
        !uri.hasScheme ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty) {
      setState(() => _error = '请输入有效的 http:// 或 https:// 地址');
      return;
    }
    if (_isOpenAi && model.isEmpty) {
      setState(() => _error = '请填写模型名称（如 gpt-4o-mini / deepseek-chat）');
      return;
    }

    final typedKey = _keyController.text.trim();
    final String? secretPlaintext;
    if (_clearExistingKey) {
      secretPlaintext = '';
    } else if (typedKey.isNotEmpty) {
      secretPlaintext = typedKey;
    } else if (widget.existing == null) {
      secretPlaintext = '';
    } else {
      secretPlaintext = null;
    }

    Navigator.of(context).pop(
      _CustomProviderFormResult(
        displayName: name,
        baseUrl: url,
        model: model,
        allowPrivateNetwork: _allowPrivate,
        syncScope: _syncScope,
        secretPlaintext: secretPlaintext,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return AlertDialog(
      backgroundColor: tokens.bgSurface,
      title: Text(
        widget.existing != null
            ? '编辑供应商'
            : (_isOpenAi ? '添加 AI 翻译供应商' : '添加自定义供应商'),
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextField(
                key: const ValueKey<String>('settings_custom_provider_name'),
                controller: _nameController,
                decoration: const InputDecoration(labelText: '显示名称'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('settings_custom_provider_url'),
                controller: _urlController,
                decoration: InputDecoration(
                  labelText: '服务地址 (Base URL)',
                  hintText: _isOpenAi
                      ? 'https://api.openai.com/v1'
                      : 'https://your-gateway.workers.dev',
                ),
              ),
              if (_isOpenAi) ...<Widget>[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('settings_custom_provider_model'),
                  controller: _modelController,
                  decoration: const InputDecoration(
                    labelText: '模型名称 (Model)',
                    hintText: 'gpt-4o-mini / deepseek-chat / qwen2.5',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('settings_custom_provider_key'),
                controller: _keyController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'API Key（可选，留空则无鉴权）',
                  hintText: widget.existing?.hasCredential == true
                      ? '已加密保存，留空保持不变'
                      : '留空时不发送 Authorization 头',
                ),
              ),
              if (widget.existing?.hasCredential == true)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('清除已保存的 API Key（改为无鉴权）'),
                  value: _clearExistingKey,
                  onChanged: (v) =>
                      setState(() => _clearExistingKey = v ?? false),
                ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('允许局域网 / 本机私网地址'),
                subtitle: Text(
                  '仅对自建内网服务或本地 Ollama 开启',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
                ),
                value: _allowPrivate,
                onChanged: (v) => setState(() => _allowPrivate = v),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<ProviderSyncScope>(
                initialValue: _syncScope,
                decoration: const InputDecoration(labelText: '跨端同步范围'),
                items: const <DropdownMenuItem<ProviderSyncScope>>[
                  DropdownMenuItem(
                    value: ProviderSyncScope.synced,
                    child: Text('随 E2EE 同步（含密钥）'),
                  ),
                  DropdownMenuItem(
                    value: ProviderSyncScope.syncedWithoutSecret,
                    child: Text('仅同步配置，密钥留本机'),
                  ),
                  DropdownMenuItem(
                    value: ProviderSyncScope.deviceLocal,
                    child: Text('仅本机使用'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _syncScope = v);
                },
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: tokens.danger, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey<String>('settings_custom_provider_save'),
          onPressed: _submit,
          child: const Text('保存'),
        ),
      ],
    );
  }
}
