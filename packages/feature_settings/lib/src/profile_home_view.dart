import 'dart:io';

import 'package:core_style/core_style.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_providers.dart';

/// Tab 5 Profile hub (`我的`) featuring account/stage banner, minimalist
/// Orca-style `Relay 跨端配对`, `设置 >`, and diagnostics (`应用标识` + `发送日志`).
class ProfileHomeView extends ConsumerWidget {
  const ProfileHomeView({
    super.key,
    required this.onOpenSettings,
  });

  final VoidCallback onOpenSettings;

  Future<void> _copyInstallId(BuildContext context, String installId) async {
    await Clipboard.setData(ClipboardData(text: installId));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制应用标识：$installId')),
    );
  }

  Future<void> _exportLogs(BuildContext context, WidgetRef ref) async {
    final root = ref.read(settingsStorageRootProvider);
    final logger = ref.read(settingsLoggerProvider);
    final destDir = root != null
        ? Directory('${root.path}/exported_logs')
        : Directory('${logger.logDirectory.parent.path}/exported_logs');

    await logger.info('Diagnostics export triggered from Profile');
    final res = await logger.exportSanitizedArchive(destDir);
    if (!context.mounted) return;
    res.fold(
      onOk: (outPath) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导出脱敏诊断日志：$outPath')),
      ),
      onErr: (err) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      ),
    );
  }

  Future<void> _openRelayPairingDialog(BuildContext context) async {
    final tokens = EchoStyleTokens.of(context);
    const pairedDeviceCount = 1;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Relay 跨端配对'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 136,
                height: 136,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.bgElevated,
                  borderRadius: BorderRadius.circular(tokens.cardRadius),
                  border: Border.all(
                    color: tokens.borderSubtle,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Container(
                  decoration: BoxDecoration(
                    color: tokens.bgSurface,
                    borderRadius: BorderRadius.circular(tokens.buttonRadius),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.qr_code_2,
                    size: 76,
                    color: tokens.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '482 916',
                key: const ValueKey<String>('relay_pair_code'),
                style: TextStyle(
                  fontFamily: tokens.monoFontFamily,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 6,
                  color: tokens.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '临时配对码 · 178 秒后自动刷新',
                key: const ValueKey<String>('relay_pair_countdown'),
                textAlign: TextAlign.center,
                style: TextStyle(color: tokens.textSecondary, fontSize: 12),
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  FilledButton.icon(
                    key: const ValueKey<String>('relay_pair_scan_btn'),
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请将另一台设备的二维码置于取景框内')),
                    ),
                    icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    label: const Text('📷 扫码配对'),
                  ),
                  OutlinedButton.icon(
                    key: const ValueKey<String>('relay_pair_code_btn'),
                    onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('请输入 6 位配对码')),
                    ),
                    icon: const Icon(Icons.keyboard_outlined, size: 18),
                    label: const Text('⌨️ 输入 6 位配对码'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '已配对设备 · $pairedDeviceCount 台',
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: tokens.bgElevated,
                  borderRadius: BorderRadius.circular(tokens.buttonRadius),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.phone_iphone, color: tokens.accentPrimary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'iPhone 16 Pro · 刚刚 · 端到端加密已同步',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    TextButton(
                      key: const ValueKey<String>('relay_device_unlink_0'),
                      onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已解除配对')),
                      ),
                      child: const Text('解除'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = EchoStyleTokens.of(context);
    final flags = ref.watch(settingsFeatureFlagsProvider);
    final installId = ref.watch(settingsInstallIdProvider).valueOrNull ?? '...';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '我的',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: <Widget>[
                      CircleAvatar(
                        radius: 26,
                        backgroundColor: tokens.accentPrimarySoft,
                        child: Icon(
                          Icons.graphic_eq,
                          color: tokens.accentPrimary,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Echo Speak 学习空间',
                              style: TextStyle(
                                color: tokens.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              flags.paywallEnabled
                                  ? '专业同步订阅已启用'
                                  : '本地优先模式 · 全功能精听闭环已解锁',
                              style: TextStyle(
                                color: tokens.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  key: const ValueKey<String>('profile_relay_tile'),
                  leading: Icon(Icons.devices, color: tokens.accentPrimary),
                  title: const Text('Relay 跨端配对'),
                  subtitle: Text(
                    flags.cloudRelayEnabled
                        ? '已配对 1 台设备 · 可继续同步学习进度'
                        : '已配对 1 台设备 · 扫码或输入 6 位配对码',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                  ),
                  trailing: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text('配对设备'),
                      Icon(Icons.chevron_right),
                    ],
                  ),
                  onTap: () => _openRelayPairingDialog(context),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  key: const ValueKey<String>('profile_open_settings_btn'),
                  leading: Icon(Icons.settings_outlined, color: tokens.accentPrimary),
                  title: const Text('设置'),
                  subtitle: Text(
                    '语种与 CEFR 等级、外观、听写牌组与缓存清理',
                    style: TextStyle(color: tokens.textSecondary, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: onOpenSettings,
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: <Widget>[
                    ListTile(
                      leading: const Icon(Icons.mail_outline),
                      title: const Text('联系我们'),
                      subtitle: const Text('support@echospeak.local'),
                      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('联系方式：support@echospeak.local')),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.share_outlined),
                      title: const Text('分享应用'),
                      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Echo Speak · 本地优先沉浸式精听应用')),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.feedback_outlined),
                      title: const Text('意见与建议'),
                      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('欢迎通过 GitHub Issues 提交建议')),
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      key: const ValueKey<String>('profile_app_id_tile'),
                      leading: const Icon(Icons.fingerprint),
                      title: const Text('应用标识'),
                      subtitle: Text(
                        installId,
                        style: TextStyle(
                          fontFamily: tokens.monoFontFamily,
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      trailing: const Icon(Icons.copy, size: 18),
                      onTap: () => _copyInstallId(context, installId),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      key: const ValueKey<String>('profile_export_logs_btn'),
                      leading: Icon(
                        Icons.description_outlined,
                        color: tokens.accentPrimary,
                      ),
                      title: const Text('发送日志'),
                      subtitle: Text(
                        '自动脱敏凭据后导出本地诊断包 (.log.gz)',
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      trailing: const Icon(Icons.download_outlined),
                      onTap: () => _exportLogs(context, ref),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
