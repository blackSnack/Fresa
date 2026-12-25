import 'package:core_database/core_database.dart';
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
  Map<String, String> _quotaLabels = const <String, String>{};
  bool _loading = true;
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
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final catalogPort = ref.read(settingsProviderCatalogPortProvider);
    final List<ServiceProviderInstance> items;
    final quotaLabels = <String, String>{};
    if (catalogPort != null) {
      await catalogPort.ensureSeededAndMigrated();
      final res = await catalogPort.listByDomain(widget.domain);
      if (!mounted) return;
      if (res.isErr) {
        setState(() => _loading = false);
        showEchoToast(context, res.errorOrNull!.message, isError: true);
        return;
      }
      items = res.valueOrNull!;
      for (final item in items) {
        final label = await catalogPort.loadQuotaLabel(item);
        if (label != null && label.isNotEmpty) {
          quotaLabels[item.instanceId] = label;
        }
      }
    } else {
      final store = ref.read(settingsServiceProviderStoreProvider);
      await store.ensureSeededAndMigrated();
      final res = await store.listByDomain(widget.domain);
      if (!mounted) return;
      if (res.isErr) {
        setState(() => _loading = false);
        showEchoToast(context, res.errorOrNull!.message, isError: true);
        return;
      }
      items = res.valueOrNull!;
      final tracker = ProviderQuotaTracker(db: store.db);
      for (final item in items) {
        final snap = await tracker.loadSnapshot(item);
        if (snap != null) {
          if (snap.hasDailyDownloadLimit) {
            quotaLabels[item.instanceId] =
                '今日剩余 ${snap.remaining}/${snap.dailyLimit} 次 · ${snap.formatResetTimeLocal()} 重置';
          } else if (snap.rateLimitLabel != null) {
            quotaLabels[item.instanceId] = '已配置 · ${snap.rateLimitLabel}';
          }
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _instances = items;
      _quotaLabels = quotaLabels;
      _loading = false;
    });
  }

  void _notifyChanged() {
    ref.read(settingsServiceProvidersRevisionProvider.notifier).state++;
  }

  Future<void> _toggleEnabled(ServiceProviderInstance item, bool enabled) async {
    final catalogPort = ref.read(settingsProviderCatalogPortProvider);
    final res = catalogPort != null
        ? await catalogPort.setEnabled(item.instanceId, enabled)
        : await ref
            .read(settingsServiceProviderStoreProvider)
            .setEnabled(item.instanceId, enabled);
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        _notifyChanged();
        _load();
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  bool _canProbe(ServiceProviderInstance item) =>
      item.enabled &&
      isServiceProviderConfigured(item) &&
      !_probingIds.contains(item.instanceId);

  Future<void> _probeProvider(ServiceProviderInstance item) async {
    if (!item.enabled || !isServiceProviderConfigured(item)) return;
    final checker = ref.read(settingsProviderHealthCheckerProvider);
    if (checker == null) {
      setState(() {
        _probeMessages[item.instanceId] = '不支持连通检测';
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
    final catalogPort = ref.read(settingsProviderCatalogPortProvider);
    final res = catalogPort != null
        ? await catalogPort.deleteInstance(item.instanceId)
        : await ref
            .read(settingsServiceProviderStoreProvider)
            .deleteInstance(item.instanceId);
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        showEchoToast(context, '已删除「${item.displayName}」');
        _notifyChanged();
        _load();
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  Future<void> _openOfficialKeyDialog(ServiceProviderInstance item) async {
    final saved = await showDialog<_SecretEditResult>(
      context: context,
      builder: (_) => _OfficialSecretDialog(item: item),
    );
    if (saved == null || !mounted) return;
    // Saving a Key MUST NOT auto-enable; clearing a Key disables required-key providers.
    final nextEnabled = saved.secretPlaintext == '' &&
            (item.typeId == ProviderTypeIds.assrtOfficial ||
                item.typeId == ProviderTypeIds.subdlOfficial ||
                item.typeId == ProviderTypeIds.openSubtitlesOfficial)
        ? false
        : item.enabled;
    final updated = item.copyWith(
      syncScope: saved.syncScope,
      enabled: nextEnabled,
    );
    final catalogPort = ref.read(settingsProviderCatalogPortProvider);
    final res = catalogPort != null
        ? await catalogPort.saveInstance(
            updated,
            secretPlaintext: saved.secretPlaintext,
          )
        : await ref.read(settingsServiceProviderStoreProvider).saveInstance(
              updated,
              secretPlaintext: saved.secretPlaintext,
            );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        showEchoToast(context, '已保存「${item.displayName}」');
        _notifyChanged();
        _load();
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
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
            enabled: false,
            priority: 60 + _instances.length,
            config: config,
            syncScope: result.syncScope,
          );

    final catalogPort = ref.read(settingsProviderCatalogPortProvider);
    final res = catalogPort != null
        ? await catalogPort.saveInstance(
            target,
            secretPlaintext: result.secretPlaintext,
          )
        : await ref.read(settingsServiceProviderStoreProvider).saveInstance(
              target,
              secretPlaintext: result.secretPlaintext,
            );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        showEchoToast(
          context,
          existing != null
              ? '已更新「${result.displayName}」'
              : '已添加「${result.displayName}」',
        );
        _notifyChanged();
        _load();
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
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
      children: _isSearchDomain
          ? _buildSubtitleSearchSections(tokens)
          : _buildTranslationSections(tokens),
    );
  }

  List<Widget> _buildSubtitleSearchSections(EchoStyleTokens tokens) {
    final keyless = _instances
        .where((e) => e.typeId == ProviderTypeIds.openSubtitlesPublic)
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
      if (keyless.isNotEmpty) ...<Widget>[
        const EchoSectionHeader(title: '免费公共源'),
        EchoSectionCard(
          child: Column(
            children: <Widget>[
              for (var i = 0; i < keyless.length; i++) ...<Widget>[
                if (i > 0)
                  Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                _buildProviderTile(
                  tokens,
                  keyless[i],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
      ],
      const EchoSectionHeader(title: '官方接口（需免费 Key）'),
      EchoSectionCard(
        child: Column(
          children: <Widget>[
            for (var i = 0; i < official.length; i++) ...<Widget>[
              if (i > 0)
                Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
              _buildProviderTile(
                tokens,
                official[i],
                subtitle: _officialSubtitle(official[i]),
                showSwitch: official[i].hasCredential,
                trailingAction: OutlinedButton(
                  key: ValueKey<String>(
                    'settings_provider_config_${official[i].instanceId}',
                  ),
                  onPressed: () => _openOfficialKeyDialog(official[i]),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                  ),
                  child: Text(official[i].hasCredential ? '修改 Key' : '配置 Key'),
                ),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 18),
      EchoSectionHeader(
        title: '自定义供应商',
        trailing: FilledButton.icon(
          key: const ValueKey<String>('settings_add_custom_sub_provider_btn'),
          onPressed: () => _openCustomProviderDialog(
            typeId: ProviderTypeIds.echoHttpSubtitle,
          ),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          icon: const Icon(Icons.add, size: 15),
          label: const Text('添加'),
        ),
      ),
      if (custom.isEmpty)
        EchoSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Text(
            '暂无自定义供应商',
            style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
          ),
        )
      else
        EchoSectionCard(
          child: Column(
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
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            icon: const Icon(Icons.add, size: 15),
            label: const Text('添加翻译网关'),
          ),
          OutlinedButton.icon(
            key: const ValueKey<String>('settings_add_openai_translate_btn'),
            onPressed: () => _openCustomProviderDialog(
              typeId: ProviderTypeIds.openAiCompatibleTranslate,
            ),
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            icon: const Icon(Icons.add, size: 15),
            label: const Text('添加 AI 翻译'),
          ),
        ],
      ),
      const SizedBox(height: 14),
      if (_instances.isEmpty)
        EchoSectionCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Text(
            '暂无翻译供应商',
            style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
          ),
        )
      else
        EchoSectionCard(
          child: Column(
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

  String _officialSubtitle(ServiceProviderInstance item) {
    if (!item.hasCredential) {
      return ProviderQuotaTracker.unconfiguredHintFor(item.typeId);
    }
    final label = _quotaLabels[item.instanceId];
    if (label != null && label.isNotEmpty) {
      return label;
    }
    return '已配置';
  }

  Widget _buildStatusPill(
    EchoStyleTokens tokens,
    ServiceProviderInstance item,
  ) {
    final configured = isServiceProviderConfigured(item);
    final label = !configured
        ? '待配置'
        : (item.enabled ? '已启用' : '已关闭');
    final fg = item.enabled && configured
        ? tokens.accentAcoustic
        : tokens.textSecondary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.pillRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _buildProviderTile(
    EchoStyleTokens tokens,
    ServiceProviderInstance item, {
    String? subtitle,
    Widget? trailingAction,
    bool showSwitch = true,
  }) {
    final probing = _probingIds.contains(item.instanceId);
    final canProbe = _canProbe(item);
    final probeMsg = _probeMessages[item.instanceId];
    final probeErr = _probeErrors[item.instanceId] == true;
    final hasSubtitle = subtitle != null && subtitle.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          item.displayName,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        _buildStatusPill(tokens, item),
                      ],
                    ),
                    if (hasSubtitle) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: item.hasCredential
                              ? tokens.accentAcoustic
                              : tokens.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showSwitch)
                Switch(
                  key: ValueKey<String>(
                    'settings_provider_switch_${item.instanceId}',
                  ),
                  value: item.enabled,
                  onChanged: (v) => _toggleEnabled(item, v),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              OutlinedButton(
                key: ValueKey<String>(
                  'settings_provider_test_${item.instanceId}',
                ),
                onPressed: canProbe ? () => _probeProvider(item) : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(probing ? '检测中...' : '测试连通'),
              ),
              if (trailingAction != null) trailingAction,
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
    final canProbe = _canProbe(item);
    final probeMsg = _probeMessages[item.instanceId];
    final probeErr = _probeErrors[item.instanceId] == true;
    final metaParts = <String>[
      item.baseUrl,
      if (item.model.isNotEmpty) item.model,
      item.hasCredential ? '已填密钥' : '无鉴权',
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          item.displayName,
                          style: TextStyle(
                            color: tokens.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        _buildStatusPill(tokens, item),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      metaParts.join(' · '),
                      style: TextStyle(
                        color: tokens.textSecondary,
                        fontSize: 11.5,
                      ),
                      maxLines: 1,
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
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: <Widget>[
              OutlinedButton(
                key: ValueKey<String>(
                  'settings_provider_test_${item.instanceId}',
                ),
                onPressed: canProbe ? () => _probeProvider(item) : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(probing ? '检测中...' : '测试连通'),
              ),
              if (!_isSearchDomain)
                OutlinedButton(
                  key: ValueKey<String>(
                    'settings_provider_config_${item.instanceId}',
                  ),
                  onPressed: () => _openOfficialKeyDialog(item),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(item.hasCredential ? '修改 Key' : '配置 Key'),
                ),
              OutlinedButton(
                key: ValueKey<String>(
                  'settings_provider_edit_${item.instanceId}',
                ),
                onPressed: () => _openCustomProviderDialog(
                  typeId: item.typeId,
                  existing: item,
                ),
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('编辑'),
              ),
              TextButton(
                key: ValueKey<String>(
                  'settings_provider_delete_${item.instanceId}',
                ),
                onPressed: () => _deleteInstance(item),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: tokens.danger,
                ),
                child: const Text('删除'),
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
    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: '配置 ${widget.item.displayName}',
                centered: false,
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 14),
              if (ProviderQuotaTracker.signupHintFor(widget.item.typeId)
                  case final hint?) ...<Widget>[
                Text(
                  hint,
                  style: TextStyle(
                    color: tokens.textSecondary,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const ValueKey<String>('settings_official_key_input'),
                controller: _controller,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'API Key / Token',
                  hintText: widget.item.hasCredential ? '已保存，留空保持不变' : '粘贴密钥',
                ),
              ),
              const SizedBox(height: 12),
              EchoSegmentedControl<ProviderSyncScope>(
                label: '多端同步',
                value: _syncScope,
                options: const <EchoSegmentOption<ProviderSyncScope>>[
                  EchoSegmentOption(
                    value: ProviderSyncScope.synced,
                    label: '随账号同步',
                  ),
                  EchoSegmentOption(
                    value: ProviderSyncScope.syncedWithoutSecret,
                    label: '仅同步配置',
                  ),
                  EchoSegmentOption(
                    value: ProviderSyncScope.deviceLocal,
                    label: '仅本机',
                  ),
                ],
                onChanged: (v) => setState(() => _syncScope = v),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  if (widget.item.hasCredential)
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(
                        _SecretEditResult(
                          secretPlaintext: '',
                          syncScope: _syncScope,
                        ),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: tokens.danger,
                      ),
                      child: const Text('清除'),
                    ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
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
              ),
            ],
          ),
        ),
      ),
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
      text: e?.displayName ?? (_isOpenAi ? 'AI 翻译' : '自定义字幕源'),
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
      setState(() => _error = '请输入名称');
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
      setState(() => _error = '请填写模型名称');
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
    return Dialog(
      backgroundColor: tokens.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              EchoModalHeader(
                title: widget.existing != null
                    ? '编辑供应商'
                    : (_isOpenAi ? '添加 AI 翻译' : '添加自定义供应商'),
                centered: false,
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey<String>('settings_custom_provider_name'),
                controller: _nameController,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('settings_custom_provider_url'),
                controller: _urlController,
                decoration: InputDecoration(
                  labelText: '服务地址',
                  hintText: _isOpenAi
                      ? 'https://api.openai.com/v1'
                      : 'https://your-service.example.com',
                ),
              ),
              if (_isOpenAi) ...<Widget>[
                const SizedBox(height: 10),
                TextField(
                  key: const ValueKey<String>('settings_custom_provider_model'),
                  controller: _modelController,
                  decoration: const InputDecoration(
                    labelText: '模型',
                    hintText: 'gpt-4o-mini / deepseek-chat',
                  ),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey<String>('settings_custom_provider_key'),
                controller: _keyController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'API Key（可选）',
                  hintText: widget.existing?.hasCredential == true
                      ? '已保存，留空保持不变'
                      : '留空则无鉴权',
                ),
              ),
              if (widget.existing?.hasCredential == true)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('清除已保存的 Key'),
                  value: _clearExistingKey,
                  onChanged: (v) =>
                      setState(() => _clearExistingKey = v ?? false),
                ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('允许局域网地址'),
                value: _allowPrivate,
                onChanged: (v) => setState(() => _allowPrivate = v),
              ),
              const SizedBox(height: 6),
              EchoSegmentedControl<ProviderSyncScope>(
                label: '多端同步',
                value: _syncScope,
                options: const <EchoSegmentOption<ProviderSyncScope>>[
                  EchoSegmentOption(
                    value: ProviderSyncScope.synced,
                    label: '随账号同步',
                  ),
                  EchoSegmentOption(
                    value: ProviderSyncScope.syncedWithoutSecret,
                    label: '仅同步配置',
                  ),
                  EchoSegmentOption(
                    value: ProviderSyncScope.deviceLocal,
                    label: '仅本机',
                  ),
                ],
                onChanged: (v) => setState(() => _syncScope = v),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: tokens.danger, fontSize: 12),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey<String>('settings_custom_provider_save'),
                    onPressed: _submit,
                    child: const Text('保存'),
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
