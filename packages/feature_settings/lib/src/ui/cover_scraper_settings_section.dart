import 'package:core_foundation/core_foundation.dart';
import 'package:core_style/core_style.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../application/settings_provider_catalog_use_case.dart';
import '../application/settings_providers.dart';
import '../application/settings_view_models.dart';

/// Settings subpage body for cover scraping governed exclusively by
/// `service_provider_instances` + global persisted `首选刮削源` priority order
/// (V7 / #120-13 / #149).
class CoverScraperSettingsSection extends ConsumerStatefulWidget {
  const CoverScraperSettingsSection({
    super.key,
    required this.config,
    required this.onConfigChanged,
  });

  final SettingsCoverScraperVm config;
  final ValueChanged<SettingsCoverScraperVm> onConfigChanged;

  @override
  ConsumerState<CoverScraperSettingsSection> createState() =>
      _CoverScraperSettingsSectionState();
}

class _CoverScraperSettingsSectionState
    extends ConsumerState<CoverScraperSettingsSection> {
  List<ServiceProviderInstance> _instances = const <ServiceProviderInstance>[];
  bool _loading = true;
  final Map<String, String> _probeMessages = <String, String>{};
  final Map<String, bool> _probeErrors = <String, bool>{};
  final Set<String> _probingIds = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final catalog = ref.read(settingsProviderCatalogUseCaseProvider);
    final seedRes = await catalog.ensureSeededAndMigrated();
    if (!mounted) return;
    if (seedRes.isErr) {
      setState(() => _loading = false);
      showEchoToast(context, seedRes.errorOrNull!.message, isError: true);
      return;
    }
    final res = await catalog.listByDomain(ServiceDomains.coverScraper);
    if (!mounted) return;
    res.fold(
      onOk: (list) {
        setState(() {
          _instances = list;
          _loading = false;
        });
      },
      onErr: (err) {
        setState(() => _loading = false);
        showEchoToast(context, err.message, isError: true);
      },
    );
  }

  void _notifyChanged() {
    ref.read(settingsServiceProvidersRevisionProvider.notifier).state++;
  }

  bool _requiresSecret(ServiceProviderInstance item) =>
      item.typeId == ProviderTypeIds.tmdbCover;

  bool _isConfigured(ServiceProviderInstance item) =>
      isServiceProviderConfigured(item);

  bool _canProbe(ServiceProviderInstance item) =>
      item.enabled && _isConfigured(item) && !_probingIds.contains(item.instanceId);

  Future<void> _toggleEnabled(ServiceProviderInstance item, bool enabled) async {
    if (enabled && _requiresSecret(item) && !item.hasCredential) {
      showEchoToast(context, '请先配置 Key 后再启用「${item.displayName}」', isError: true);
      return;
    }
    final catalog = ref.read(settingsProviderCatalogUseCaseProvider);
    final res = await catalog.setEnabled(item.instanceId, enabled);
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        _probeMessages.remove(item.instanceId);
        _notifyChanged();
        _load();
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  Future<void> _probeProvider(ServiceProviderInstance item) async {
    if (!item.enabled || !_isConfigured(item)) return;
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

  Future<void> _editSecretKey(ServiceProviderInstance item) async {
    final saved = await showDialog<String>(
      context: context,
      builder: (_) => _CoverProviderKeyDialog(item: item),
    );
    if (saved == null || !mounted) return;
    final catalog = ref.read(settingsProviderCatalogUseCaseProvider);
    // Saving a Key MUST NOT auto-enable; clearing a Key disables required-key providers.
    final nextEnabled = saved == '' && _requiresSecret(item) ? false : item.enabled;
    final res = await catalog.saveInstance(
      item.copyWith(enabled: nextEnabled),
      secretPlaintext: saved,
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        showEchoToast(context, '已保存「${item.displayName}」密钥');
        _notifyChanged();
        _load();
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  Future<void> _reorderEnabled(List<String> orderedEnabledIds) async {
    final catalog = ref.read(settingsProviderCatalogUseCaseProvider);
    final res = await catalog.reorderDomainPriorities(
      ServiceDomains.coverScraper,
      orderedEnabledIds,
    );
    if (!mounted) return;
    res.fold(
      onOk: (_) {
        _notifyChanged();
        _load();
      },
      onErr: (err) => showEchoToast(context, err.message, isError: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final enabledProviders = _instances
        .where((item) => item.enabled)
        .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EchoSectionCard(
          key: const ValueKey<String>('settings_cover_scraper_card'),
          child: Column(
            children: <Widget>[
              SwitchListTile(
                key: const ValueKey<String>(
                  'settings_cover_scraper_enabled_switch',
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                title: Text(
                  '启用封面刮削',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  '在剧集详情页自动匹配或更换封面',
                  style: TextStyle(color: tokens.textSecondary, fontSize: 11.5),
                ),
                value: widget.config.enabled,
                onChanged: (value) => widget.onConfigChanged(
                  widget.config.copyWith(enabled: value),
                ),
              ),
              if (widget.config.enabled) ...<Widget>[
                Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                SwitchListTile(
                  key: const ValueKey<String>(
                    'settings_cover_autoscrape_switch',
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  title: Text(
                    '导入剧集时自动匹配封面',
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    '后台静默获取海报，未命中时回退首帧截屏',
                    style: TextStyle(
                      color: tokens.textSecondary,
                      fontSize: 11.5,
                    ),
                  ),
                  value: widget.config.autoScrapeOnImport,
                  onChanged: (value) => widget.onConfigChanged(
                    widget.config.copyWith(autoScrapeOnImport: value),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 18),
        const EchoSectionHeader(title: '供应商'),
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...<Widget>[
          EchoSectionCard(
            child: Column(
              children: <Widget>[
                for (var i = 0; i < _instances.length; i++) ...<Widget>[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: tokens.borderSubtle,
                    ),
                  _buildProviderRow(tokens, _instances[i]),
                ],
              ],
            ),
          ),
          const SizedBox(height: 18),
          const EchoSectionHeader(title: '首选刮削源'),
          if (enabledProviders.isEmpty)
            EchoSectionCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Text(
                '暂无已启用的刮削源',
                style: TextStyle(color: tokens.textSecondary, fontSize: 12.5),
              ),
            )
          else
            EchoSectionCard(
              child: ReorderableListView.builder(
                key: const ValueKey<String>('settings_cover_preferred_list'),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: enabledProviders.length,
                onReorderItem: (oldIndex, newIndex) {
                  final ids = enabledProviders
                      .map((e) => e.instanceId)
                      .toList(growable: true);
                  final moved = ids.removeAt(oldIndex);
                  ids.insert(newIndex, moved);
                  _reorderEnabled(ids);
                },
                itemBuilder: (context, index) {
                  final item = enabledProviders[index];
                  return _buildPreferredRow(
                    tokens,
                    item,
                    index,
                    enabledProviders,
                  );
                },
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildStatusPill(
    EchoStyleTokens tokens,
    ServiceProviderInstance item,
  ) {
    final configured = _isConfigured(item);
    final label = !configured
        ? (_requiresSecret(item) ? '待配置 Key' : '待配置')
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

  Widget _buildProviderRow(
    EchoStyleTokens tokens,
    ServiceProviderInstance item,
  ) {
    final needsKey = _requiresSecret(item);
    final configured = _isConfigured(item);
    final probing = _probingIds.contains(item.instanceId);
    final probeMsg = _probeMessages[item.instanceId];
    final probeErr = _probeErrors[item.instanceId] == true;
    final canProbe = _canProbe(item);
    final showSwitch = !needsKey || item.hasCredential;

    return Padding(
      key: ValueKey<String>('settings_cover_provider_${item.instanceId}'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Wrap(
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
              ),
              if (showSwitch)
                Switch(
                  key: ValueKey<String>(
                    'settings_cover_switch_${item.instanceId}',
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
                  'settings_cover_test_${item.instanceId}',
                ),
                onPressed: canProbe ? () => _probeProvider(item) : null,
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(probing ? '检测中...' : '测试连通'),
              ),
              if (needsKey || !configured || item.hasCredential)
                OutlinedButton(
                  key: ValueKey<String>(
                    'settings_cover_key_${item.instanceId}',
                  ),
                  onPressed: () => _editSecretKey(item),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(item.hasCredential ? '修改 Key' : '配置 Key'),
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

  Widget _buildPreferredRow(
    EchoStyleTokens tokens,
    ServiceProviderInstance item,
    int index,
    List<ServiceProviderInstance> list,
  ) {
    final isFirst = index == 0;
    final isLast = index == list.length - 1;

    void moveBy(int delta) {
      final ids = list.map((e) => e.instanceId).toList(growable: true);
      final target = index + delta;
      if (target < 0 || target >= ids.length) return;
      final moved = ids.removeAt(index);
      ids.insert(target, moved);
      _reorderEnabled(ids);
    }

    return Container(
      key: ValueKey<String>('settings_cover_preferred_${item.instanceId}'),
      decoration: BoxDecoration(
        border: index > 0
            ? Border(
                top: BorderSide(
                  color: tokens.borderSubtle,
                  width: tokens.borderWidth,
                ),
              )
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: <Widget>[
          ReorderableDragStartListener(
            index: index,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Icon(
                Icons.drag_indicator,
                size: 18,
                color: tokens.textTertiary,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text(
                  item.displayName,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13.5,
                    fontWeight: isFirst ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                if (isFirst)
                  Container(
                    key: ValueKey<String>(
                      'settings_cover_preferred_badge_${item.instanceId}',
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.accentPrimary.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(tokens.pillRadius),
                    ),
                    child: Text(
                      '首选',
                      style: TextStyle(
                        color: tokens.accentPrimary,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          TextButton(
            key: ValueKey<String>(
              'settings_cover_move_up_${item.instanceId}',
            ),
            onPressed: isFirst ? null : () => moveBy(-1),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('上移'),
          ),
          TextButton(
            key: ValueKey<String>(
              'settings_cover_move_down_${item.instanceId}',
            ),
            onPressed: isLast ? null : () => moveBy(1),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('下移'),
          ),
        ],
      ),
    );
  }
}

class _CoverProviderKeyDialog extends StatefulWidget {
  const _CoverProviderKeyDialog({required this.item});

  final ServiceProviderInstance item;

  @override
  State<_CoverProviderKeyDialog> createState() =>
      _CoverProviderKeyDialogState();
}

class _CoverProviderKeyDialogState extends State<_CoverProviderKeyDialog> {
  final TextEditingController _controller = TextEditingController();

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
                title: widget.item.hasCredential
                    ? '修改 ${widget.item.displayName} Key'
                    : '配置 ${widget.item.displayName} Key',
                centered: false,
                onClose: () => Navigator.of(context).pop(),
              ),
              const SizedBox(height: 14),
              TextField(
                key: const ValueKey<String>('settings_cover_key_input'),
                controller: _controller,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'API Key / Read Access Token',
                  hintText: widget.item.hasCredential
                      ? '已加密保存，留空保持不变'
                      : '粘贴密钥（保存后需手动启用）',
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: <Widget>[
                  if (widget.item.hasCredential)
                    TextButton(
                      key: const ValueKey<String>('settings_cover_key_clear'),
                      onPressed: () => Navigator.of(context).pop(''),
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
                    key: const ValueKey<String>('settings_cover_key_save_btn'),
                    onPressed: () {
                      final typed = _controller.text.trim();
                      Navigator.of(context).pop(typed.isEmpty ? null : typed);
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
