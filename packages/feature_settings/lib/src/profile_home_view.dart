import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:core_style/core_style.dart';
import 'package:engine_language/engine_language.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'settings_providers.dart';

/// The V6 Profile hub for Tab 5 (`我的`).
class ProfileHomeView extends ConsumerStatefulWidget {
  const ProfileHomeView({
    super.key,
    required this.onOpenSettings,
    this.onOpenTaskCenter,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback? onOpenTaskCenter;

  @override
  ConsumerState<ProfileHomeView> createState() => _ProfileHomeViewState();
}

class _ProfileHomeViewState extends ConsumerState<ProfileHomeView> {
  List<_RelayDevice> _pairedDevices = <_RelayDevice>[
    const _RelayDevice(
      id: 'iphone-16-pro',
      name: 'iPhone 16 Pro',
      lastSeen: '刚刚活跃',
    ),
    const _RelayDevice(
      id: 'ipad-pro',
      name: 'iPad Pro',
      lastSeen: '2 小时前',
    ),
  ];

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
    await showDialog<void>(
      context: context,
      barrierColor: tokens.overlayScrim,
      builder: (_) => _RelayPairingDialog(
        devices: List<_RelayDevice>.of(_pairedDevices),
        onUnpair: (id) {
          if (!mounted) return;
          setState(() {
            _pairedDevices = _pairedDevices
                .where((device) => device.id != id)
                .toList(growable: false);
          });
        },
        onPaired: () {
          if (!mounted) return;
          setState(() {
            if (_pairedDevices.any((device) => device.id == 'this-device')) {
              return;
            }
            _pairedDevices = <_RelayDevice>[
              ..._pairedDevices,
              const _RelayDevice(
                id: 'this-device',
                name: '此设备',
                lastSeen: '刚刚活跃',
              ),
            ];
          });
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    final activeLang = ref.watch(settingsActiveLanguageProvider);
    final activePack = BaseLanguagePacks.requireByCode(activeLang);
    final activeCefr = ref.watch(settingsCefrLevelProvider);
    final installId =
        ref.watch(settingsInstallIdProvider).valueOrNull ?? 'ES-8429-V6A';
    final pairedCount = _pairedDevices.length;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _ProfileCard(
                tokens: tokens,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: tokens.accentPrimary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        'A',
                        style: TextStyle(
                          color: tokens.onAccentPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Alex',
                            style: TextStyle(
                              color: tokens.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${activePack.displayNameZh} · ${activePack.displayLabelForCefr(activeCefr.label)}',
                            style: TextStyle(
                              color: tokens.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _RelayPill(
                      tokens: tokens,
                      pairedCount: pairedCount,
                      onTap: () => _openRelayPairingDialog(context),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _ProfileCard(
                tokens: tokens,
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    _ProfileRow(
                      key: const ValueKey<String>('profile_open_settings_btn'),
                      tokens: tokens,
                      label: '设置',
                      onTap: widget.onOpenSettings,
                      trailing: EchoV6Icon(
                        EchoV6IconKind.chev,
                        size: 14,
                        color: tokens.textTertiary,
                      ),
                    ),
                    if (widget.onOpenTaskCenter != null) ...<Widget>[
                      _ProfileDivider(tokens: tokens),
                      _ProfileRow(
                        key: const ValueKey<String>(
                          'profile_open_task_center_btn',
                        ),
                        tokens: tokens,
                        label: '任务中心',
                        onTap: widget.onOpenTaskCenter,
                        trailing: EchoV6Icon(
                          EchoV6IconKind.chev,
                          size: 14,
                          color: tokens.textTertiary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              _ProfileCard(
                tokens: tokens,
                padding: EdgeInsets.zero,
                child: Column(
                  children: <Widget>[
                    _ProfileRow(
                      tokens: tokens,
                      label: '联系我们',
                      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('support@echospeak.app')),
                      ),
                    ),
                    _ProfileDivider(tokens: tokens),
                    _ProfileRow(
                      tokens: tokens,
                      label: '分享应用',
                      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制分享链接')),
                      ),
                    ),
                    _ProfileDivider(tokens: tokens),
                    _ProfileRow(
                      tokens: tokens,
                      label: '意见与建议',
                      onTap: () => ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已打开意见与建议')),
                      ),
                    ),
                    _ProfileDivider(tokens: tokens),
                    _ProfileRow(
                      key: const ValueKey<String>('profile_app_id_tile'),
                      tokens: tokens,
                      label: '应用标识',
                      trailing: Text(
                        installId,
                        style: TextStyle(
                          color: tokens.textSecondary,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                      onTap: () => _copyInstallId(context, installId),
                    ),
                    _ProfileDivider(tokens: tokens),
                    _ProfileRow(
                      key: const ValueKey<String>('profile_export_logs_btn'),
                      tokens: tokens,
                      label: '发送日志',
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

final class _RelayDevice {
  const _RelayDevice({
    required this.id,
    required this.name,
    required this.lastSeen,
  });

  final String id;
  final String name;
  final String lastSeen;
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.tokens,
    required this.child,
    required this.padding,
  });

  final EchoStyleTokens tokens;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        boxShadow: tokens.cardShadows,
      ),
      child: Material(
        color: tokens.bgSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          side: tokens.subtleBorderSide,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class _RelayPill extends StatelessWidget {
  const _RelayPill({
    required this.tokens,
    required this.pairedCount,
    required this.onTap,
  });

  final EchoStyleTokens tokens;
  final int pairedCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final connected = pairedCount > 0;
    return Material(
      color: tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        key: const ValueKey<String>('profile_relay_tile'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: connected ? tokens.accentAcoustic : tokens.textTertiary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                connected ? '已连接 · $pairedCount 台' : '配对设备',
                style: TextStyle(
                  color: tokens.textPrimary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 4),
              EchoV6Icon(
                EchoV6IconKind.chev,
                size: 13,
                color: tokens.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileRow extends StatelessWidget {
  const _ProfileRow({
    Key? key,
    required this.tokens,
    required this.label,
    this.trailing,
    this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final right = trailing ??
        EchoV6Icon(
          EchoV6IconKind.chev,
          size: 14,
          color: tokens.textTertiary,
        );
    return Material(
      key: _renderKey,
      color: tokens.bgSurface,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: tokens.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              right,
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileDivider extends StatelessWidget {
  const _ProfileDivider({required this.tokens});

  final EchoStyleTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Divider(height: 1, thickness: 1, color: tokens.borderSubtle);
  }
}

class _RelayPairingDialog extends StatefulWidget {
  const _RelayPairingDialog({
    required this.devices,
    required this.onUnpair,
    required this.onPaired,
  });

  final List<_RelayDevice> devices;
  final ValueChanged<String> onUnpair;
  final VoidCallback onPaired;

  @override
  State<_RelayPairingDialog> createState() => _RelayPairingDialogState();
}

class _RelayPairingDialogState extends State<_RelayPairingDialog> {
  final math.Random _random = math.Random();
  final List<TextEditingController> _digitControllers =
      List<TextEditingController>.generate(
    6,
    (_) => TextEditingController(),
  );
  final List<FocusNode> _digitFocusNodes =
      List<FocusNode>.generate(6, (_) => FocusNode());

  late List<_RelayDevice> _devices;
  Timer? _countdownTimer;
  Timer? _connectionTimer;
  int _remainingSeconds = 180;
  String _pairCode = '842916';
  bool _isHost = true;
  bool _joinConnecting = false;
  bool _joinConnected = false;
  bool _reportedPair = false;

  @override
  void initState() {
    super.initState();
    _devices = List<_RelayDevice>.of(widget.devices);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_remainingSeconds <= 1) {
          _remainingSeconds = 180;
          _pairCode = _newPairCode();
        } else {
          _remainingSeconds--;
        }
      });
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _connectionTimer?.cancel();
    for (final controller in _digitControllers) {
      controller.dispose();
    }
    for (final node in _digitFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  String _newPairCode() {
    return (100000 + _random.nextInt(900000)).toString();
  }

  String get _formattedPairCode =>
      '${_pairCode.substring(0, 3)} ${_pairCode.substring(3)}';

  String get _formattedCountdown {
    final minutes = _remainingSeconds ~/ 60;
    final seconds = _remainingSeconds % 60;
    return '$minutes:${seconds.toString().padLeft(2, '0')}';
  }

  void _refreshPairCode() {
    setState(() {
      _pairCode = _newPairCode();
      _remainingSeconds = 180;
    });
  }

  void _unpair(String id) {
    widget.onUnpair(id);
    setState(() {
      _devices = _devices.where((device) => device.id != id).toList();
    });
  }

  void _connect() {
    if (_joinConnecting || _joinConnected) return;
    setState(() => _joinConnecting = true);
    _connectionTimer = Timer(const Duration(milliseconds: 650), () {
      if (!mounted) return;
      setState(() {
        _joinConnecting = false;
        _joinConnected = true;
      });
      if (!_reportedPair) {
        _reportedPair = true;
        widget.onPaired();
      }
    });
  }

  void _disconnect() {
    setState(() {
      _joinConnected = false;
      _reportedPair = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = EchoStyleTokens.of(context);
    return Dialog(
      backgroundColor: tokens.bgCanvas,
      surfaceTintColor: tokens.bgCanvas,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.sheetRadius),
        side: tokens.subtleBorderSide,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 390),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _RelayDialogHeader(tokens: tokens),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: <Widget>[
                    _RelayRoleSwitcher(
                      tokens: tokens,
                      isHost: _isHost,
                      onHost: () => setState(() => _isHost = true),
                      onJoin: () => setState(() => _isHost = false),
                    ),
                    const SizedBox(height: 16),
                    if (_isHost)
                      _buildHost(tokens)
                    else
                      _buildJoin(tokens),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHost(EchoStyleTokens tokens) {
    return Column(
      children: <Widget>[
        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: tokens.bgSurface,
            borderRadius: BorderRadius.circular(tokens.cardRadius),
            border: Border.fromBorderSide(tokens.subtleBorderSide),
            boxShadow: tokens.cardShadows,
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            children: <Widget>[
              Container(
                width: 160,
                height: 160,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: tokens.bgSurface,
                  borderRadius: BorderRadius.circular(tokens.controlRadius),
                  border: Border.fromBorderSide(tokens.subtleBorderSide),
                ),
                child: CustomPaint(
                  painter: _RelayQrPainter(
                    foreground: tokens.textPrimary,
                    background: tokens.bgSurface,
                  ),
                  size: const Size.square(136),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    _formattedPairCode,
                    key: const ValueKey<String>('relay_pair_code'),
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontFamily: 'monospace',
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 4,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: tokens.bgElevated,
                    shape: const CircleBorder(),
                    child: InkWell(
                      key: const ValueKey<String>('relay_refresh_code_btn'),
                      onTap: _refreshPairCode,
                      customBorder: const CircleBorder(),
                      child: Padding(
                        padding: const EdgeInsets.all(7),
                        child: EchoV6Icon(
                          EchoV6IconKind.refresh,
                          size: 14,
                          color: tokens.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '有效期 $_formattedCountdown',
                key: const ValueKey<String>('relay_pair_countdown'),
                style: TextStyle(
                  color: tokens.textTertiary,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _RelayDeviceList(
          tokens: tokens,
          devices: _devices,
          onUnpair: _unpair,
        ),
      ],
    );
  }

  Widget _buildJoin(EchoStyleTokens tokens) {
    if (_joinConnected) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: tokens.bgSurface,
          borderRadius: BorderRadius.circular(tokens.cardRadius),
          border: Border.fromBorderSide(tokens.subtleBorderSide),
          boxShadow: tokens.cardShadows,
        ),
        child: Column(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: tokens.accentPrimarySoft,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: EchoV6Icon(
                EchoV6IconKind.check,
                size: 20,
                color: tokens.accentPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              '已配对',
              key: const ValueKey<String>('relay_join_status'),
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            _RelaySecondaryButton(
              key: const ValueKey<String>('relay_disconnect_btn'),
              tokens: tokens,
              label: '断开配对',
              onTap: _disconnect,
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
        boxShadow: tokens.cardShadows,
      ),
      child: Column(
        children: <Widget>[
          _RelayPrimaryButton(
            key: const ValueKey<String>('relay_pair_scan_btn'),
            tokens: tokens,
            label: '扫码配对',
            onTap: _connect,
          ),
          const SizedBox(height: 12),
          Text(
            '或输入 6 位配对码',
            style: TextStyle(color: tokens.textTertiary, fontSize: 11),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              for (var index = 0; index < _digitControllers.length; index++)
                SizedBox(
                  width: 42,
                  height: 48,
                  child: TextField(
                    key: ValueKey<String>('relay_join_digit_$index'),
                    controller: _digitControllers[index],
                    focusNode: _digitFocusNodes[index],
                    maxLength: 1,
                    textAlign: TextAlign.center,
                    keyboardType: TextInputType.number,
                    style: TextStyle(
                      color: tokens.textPrimary,
                      fontFamily: tokens.monoFontFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                    decoration: InputDecoration(
                      counterText: '',
                      filled: true,
                      fillColor: tokens.bgElevated,
                      contentPadding: EdgeInsets.zero,
                      enabledBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(tokens.controlRadius),
                        borderSide: tokens.subtleBorderSide,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(tokens.controlRadius),
                        borderSide: BorderSide(
                          color: tokens.accentPrimary,
                          width: tokens.borderWidth,
                        ),
                      ),
                    ),
                    onChanged: (value) {
                      if (value.isNotEmpty && index < 5) {
                        _digitFocusNodes[index + 1].requestFocus();
                      }
                      setState(() {});
                    },
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _RelaySecondaryButton(
            key: const ValueKey<String>('relay_join_btn'),
            tokens: tokens,
            label: _joinConnecting ? '正在建立安全连接…' : '连接',
            onTap: _digitControllers.every((c) => c.text.trim().isNotEmpty) &&
                    !_joinConnecting
                ? _connect
                : () {},
          ),
        ],
      ),
    );
  }
}

class _RelayDialogHeader extends StatelessWidget {
  const _RelayDialogHeader({required this.tokens});

  final EchoStyleTokens tokens;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        border: Border(bottom: BorderSide(color: tokens.borderSubtle)),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(tokens.sheetRadius),
          topRight: Radius.circular(tokens.sheetRadius),
        ),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              'Relay 跨端配对',
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Material(
            color: tokens.bgElevated,
            shape: const CircleBorder(),
            child: InkWell(
              key: const ValueKey<String>('relay_close_btn'),
              onTap: () => Navigator.of(context).pop(),
              customBorder: const CircleBorder(),
              child: Padding(
                padding: const EdgeInsets.all(7),
                child: EchoV6Icon(
                  EchoV6IconKind.close,
                  size: 15,
                  color: tokens.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RelayRoleSwitcher extends StatelessWidget {
  const _RelayRoleSwitcher({
    required this.tokens,
    required this.isHost,
    required this.onHost,
    required this.onJoin,
  });

  final EchoStyleTokens tokens;
  final bool isHost;
  final VoidCallback onHost;
  final VoidCallback onJoin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: tokens.bgElevated,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _RelayRoleButton(
              key: const ValueKey<String>('relay_role_host_btn'),
              tokens: tokens,
              label: '添加新设备',
              selected: isHost,
              onTap: onHost,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: _RelayRoleButton(
              key: const ValueKey<String>('relay_role_join_btn'),
              tokens: tokens,
              label: '加入配对',
              selected: !isHost,
              onTap: onJoin,
            ),
          ),
        ],
      ),
    );
  }
}

class _RelayRoleButton extends StatelessWidget {
  const _RelayRoleButton({
    Key? key,
    required this.tokens,
    required this.label,
    required this.selected,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: _renderKey,
      color: selected ? tokens.bgSurface : tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RelayDeviceList extends StatelessWidget {
  const _RelayDeviceList({
    required this.tokens,
    required this.devices,
    required this.onUnpair,
  });

  final EchoStyleTokens tokens;
  final List<_RelayDevice> devices;
  final ValueChanged<String> onUnpair;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: tokens.bgSurface,
        borderRadius: BorderRadius.circular(tokens.cardRadius),
        border: Border.fromBorderSide(tokens.subtleBorderSide),
      ),
      child: devices.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '暂无配对设备',
                style: TextStyle(color: tokens.textTertiary, fontSize: 12),
              ),
            )
          : Column(
              children: <Widget>[
                for (var index = 0; index < devices.length; index++) ...<Widget>[
                  if (index > 0)
                    Divider(height: 1, thickness: 1, color: tokens.borderSubtle),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                devices[index].name,
                                style: TextStyle(
                                  color: tokens.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                devices[index].lastSeen,
                                style: TextStyle(
                                  color: tokens.textTertiary,
                                  fontSize: 10,
                                ),
                              ),
                            ],
                          ),
                        ),
                        GestureDetector(
                          key: ValueKey<String>('relay_device_unlink_$index'),
                          onTap: () => onUnpair(devices[index].id),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Text(
                              '解除配对',
                              style: TextStyle(
                                color: tokens.danger,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _RelayPrimaryButton extends StatelessWidget {
  const _RelayPrimaryButton({
    Key? key,
    required this.tokens,
    required this.label,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: _renderKey,
      color: tokens.accentPrimary,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: SizedBox(
          width: double.infinity,
          height: 42,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: tokens.onAccentPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RelaySecondaryButton extends StatelessWidget {
  const _RelaySecondaryButton({
    Key? key,
    required this.tokens,
    required this.label,
    required this.onTap,
  }) : _renderKey = key;

  final Key? _renderKey;
  final EchoStyleTokens tokens;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: _renderKey,
      color: tokens.bgElevated,
      borderRadius: BorderRadius.circular(tokens.controlRadius),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(tokens.controlRadius),
        child: SizedBox(
          width: double.infinity,
          height: 40,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: tokens.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _RelayQrPainter extends CustomPainter {
  const _RelayQrPainter({
    required this.foreground,
    required this.background,
  });

  final Color foreground;
  final Color background;

  bool _inFinder(int x, int y, int left, int top) {
    if (x < left || x >= left + 7 || y < top || y >= top + 7) {
      return false;
    }
    final localX = x - left;
    final localY = y - top;
    return localX == 0 ||
        localX == 6 ||
        localY == 0 ||
        localY == 6 ||
        (localX >= 2 && localX <= 4 && localY >= 2 && localY <= 4);
  }

  bool _isFinderCell(int x, int y) =>
      (x >= 2 && x < 9 && y >= 2 && y < 9) ||
      (x >= 20 && x < 27 && y >= 2 && y < 9) ||
      (x >= 2 && x < 9 && y >= 20 && y < 27);

  bool _isDark(int x, int y) {
    if (_isFinderCell(x, y)) {
      return _inFinder(x, y, 2, 2) ||
          _inFinder(x, y, 20, 2) ||
          _inFinder(x, y, 2, 20);
    }
    return ((x * 13 + y * 7 + x * y) % 11) < 3;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = math.min(size.width, size.height) / 29;
    final backgroundPaint = Paint()..color = background;
    final foregroundPaint = Paint()..color = foreground;
    canvas.drawRect(Offset.zero & size, backgroundPaint);
    for (var y = 0; y < 29; y++) {
      for (var x = 0; x < 29; x++) {
        if (!_isDark(x, y)) continue;
        canvas.drawRect(
          Rect.fromLTWH(x * cell, y * cell, cell + 0.2, cell + 0.2),
          foregroundPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RelayQrPainter oldDelegate) =>
      oldDelegate.foreground != foreground || oldDelegate.background != background;
}
