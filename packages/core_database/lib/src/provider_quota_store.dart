import 'dart:convert';

import 'package:core_foundation/core_foundation.dart';

import 'echo_database.dart';

/// Free-tier quota snapshot for a subtitle search provider.
final class ProviderQuotaSnapshot {
  const ProviderQuotaSnapshot({
    required this.hasDailyDownloadLimit,
    required this.dailyLimit,
    required this.remaining,
    required this.resetAtMs,
    required this.rateLimitLabel,
    required this.signupHint,
  });

  final bool hasDailyDownloadLimit;
  final int dailyLimit;
  final int remaining;
  final int resetAtMs;
  final String? rateLimitLabel;
  final String? signupHint;

  /// Formats local reset wall-clock time as `HH:mm`.
  String formatResetTimeLocal() {
    final local = DateTime.fromMillisecondsSinceEpoch(resetAtMs, isUtc: true)
        .toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

/// Static free-tier quota specification per built-in provider type.
final class _QuotaSpec {
  const _QuotaSpec({
    this.dailyDownloadLimit,
    this.rateLimitLabel,
    this.signupHint,
  });

  final int? dailyDownloadLimit;
  final String? rateLimitLabel;
  final String? signupHint;
}

/// Tracks daily free subtitle download quotas with UTC midnight auto-reset
/// (and accepts authoritative server remaining/reset values when returned).
final class ProviderQuotaTracker {
  ProviderQuotaTracker({required this.db});

  final EchoDatabase db;

  static const Map<String, _QuotaSpec> _specs = <String, _QuotaSpec>{
    ProviderTypeIds.subdlOfficial: _QuotaSpec(
      dailyDownloadLimit: 50,
      signupHint: '前往 subdl.com 免费注册获取 API Key（每日 2,000 次搜索 / 50 次下载）',
    ),
    ProviderTypeIds.openSubtitlesOfficial: _QuotaSpec(
      dailyDownloadLimit: 5,
      signupHint: '前往 opensubtitles.com 免费注册获取 API Key（每日 5 次免费下载）',
    ),
    ProviderTypeIds.assrtOfficial: _QuotaSpec(
      rateLimitLabel: '20 次/分钟',
      signupHint: '前往 assrt.net 免费注册获取 Token（限速 20 次/分钟）',
    ),
  };

  static String _keyFor(String instanceId) => 'provider.quota.$instanceId';

  static String? signupHintFor(String typeId) => _specs[typeId]?.signupHint;

  static String unconfiguredHintFor(String typeId) {
    final spec = _specs[typeId];
    if (spec == null) return '需先配置免费 Key';
    if (spec.dailyDownloadLimit != null) {
      return '免费 Key · ${spec.dailyDownloadLimit} 次下载/天';
    }
    if (spec.rateLimitLabel != null) {
      return '免费 Token · ${spec.rateLimitLabel}';
    }
    return '需先配置免费 Key';
  }

  static int _nextUtcMidnightMs(DateTime nowUtc) {
    final nextDay = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
    ).add(const Duration(days: 1));
    return nextDay.millisecondsSinceEpoch;
  }

  /// Loads current quota snapshot for [instance], automatically resetting
  /// when `now >= resetAtMs`.
  Future<ProviderQuotaSnapshot?> loadSnapshot(
    ServiceProviderInstance instance, {
    DateTime? now,
  }) async {
    final spec = _specs[instance.typeId];
    if (spec == null) return null;

    final nowUtc = (now ?? DateTime.now()).toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final defaultResetMs = _nextUtcMidnightMs(nowUtc);

    if (spec.dailyDownloadLimit == null) {
      return ProviderQuotaSnapshot(
        hasDailyDownloadLimit: false,
        dailyLimit: 0,
        remaining: 0,
        resetAtMs: defaultResetMs,
        rateLimitLabel: spec.rateLimitLabel,
        signupHint: spec.signupHint,
      );
    }

    final limit = spec.dailyDownloadLimit!;
    final raw = await db.getSetting(_keyFor(instance.instanceId));
    if (raw != null && raw.isNotEmpty) {
      try {
        final json = jsonDecode(raw) as Map<String, dynamic>;
        final storedReset = (json['resetAtMs'] as num?)?.toInt() ?? 0;
        final storedRemaining = (json['remaining'] as num?)?.toInt() ?? limit;
        if (storedReset > nowMs) {
          return ProviderQuotaSnapshot(
            hasDailyDownloadLimit: true,
            dailyLimit: limit,
            remaining: storedRemaining.clamp(0, limit),
            resetAtMs: storedReset,
            rateLimitLabel: spec.rateLimitLabel,
            signupHint: spec.signupHint,
          );
        }
      } catch (_) {
        // Fall through to reset state on corrupt record.
      }
    }

    return ProviderQuotaSnapshot(
      hasDailyDownloadLimit: true,
      dailyLimit: limit,
      remaining: limit,
      resetAtMs: defaultResetMs,
      rateLimitLabel: spec.rateLimitLabel,
      signupHint: spec.signupHint,
    );
  }

  /// Decrements remaining daily quota after a successful download (or syncs
  /// directly with [serverRemaining] / [serverResetAtMs] when available).
  Future<ProviderQuotaSnapshot?> recordDownload(
    ServiceProviderInstance instance, {
    int? serverRemaining,
    int? serverResetAtMs,
    DateTime? now,
  }) async {
    final spec = _specs[instance.typeId];
    if (spec == null || spec.dailyDownloadLimit == null) return null;

    final nowUtc = (now ?? DateTime.now()).toUtc();
    final nowMs = nowUtc.millisecondsSinceEpoch;
    final current = await loadSnapshot(instance, now: nowUtc);
    final limit = spec.dailyDownloadLimit!;

    final nextRemaining = serverRemaining != null
        ? serverRemaining.clamp(0, limit)
        : ((current?.remaining ?? limit) - 1).clamp(0, limit);
    final nextResetMs =
        (serverResetAtMs != null && serverResetAtMs > nowMs)
            ? serverResetAtMs
            : (current?.resetAtMs ?? _nextUtcMidnightMs(nowUtc));

    await db.setSetting(
      _keyFor(instance.instanceId),
      jsonEncode(<String, Object?>{
        'remaining': nextRemaining,
        'limit': limit,
        'resetAtMs': nextResetMs,
      }),
      updatedAtMs: nowMs,
    );

    return ProviderQuotaSnapshot(
      hasDailyDownloadLimit: true,
      dailyLimit: limit,
      remaining: nextRemaining,
      resetAtMs: nextResetMs,
      rateLimitLabel: spec.rateLimitLabel,
      signupHint: spec.signupHint,
    );
  }
}
