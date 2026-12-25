import 'dart:convert';

import 'package:core_database/core_database.dart';
import 'package:core_foundation/core_foundation.dart';
import 'package:engine_library/engine_library.dart';

import 'echo_database_write_ops.dart';

/// Tracks daily free subtitle download quotas with UTC midnight auto-reset
/// (and accepts authoritative server remaining/reset values when returned).
final class ProviderQuotaTracker implements ProviderQuotaPort {
  ProviderQuotaTracker({required this.db});

  final EchoDatabase db;

  static String _keyFor(String instanceId) => 'provider.quota.$instanceId';

  static String? signupHintFor(String typeId) =>
      ProviderQuotaSpecs.signupHintFor(typeId);

  static String unconfiguredHintFor(String typeId) =>
      ProviderQuotaSpecs.unconfiguredHintFor(typeId);

  static int _nextUtcMidnightMs(DateTime nowUtc) {
    final nextDay = DateTime.utc(
      nowUtc.year,
      nowUtc.month,
      nowUtc.day,
    ).add(const Duration(days: 1));
    return nextDay.millisecondsSinceEpoch;
  }

  @override
  Future<Result<ProviderQuotaSnapshot?, EchoError>> loadSnapshot(
    ServiceProviderInstance instance, {
    DateTime? now,
  }) async {
    try {
      final spec = ProviderQuotaSpecs.specFor(instance.typeId);
      if (spec == null) {
        return const Ok<ProviderQuotaSnapshot?, EchoError>(null);
      }

      final nowUtc = (now ?? DateTime.now()).toUtc();
      final nowMs = nowUtc.millisecondsSinceEpoch;
      final defaultResetMs = _nextUtcMidnightMs(nowUtc);

      if (spec.dailyDownloadLimit == null) {
        return Ok<ProviderQuotaSnapshot?, EchoError>(
          ProviderQuotaSnapshot(
            hasDailyDownloadLimit: false,
            dailyLimit: 0,
            remaining: 0,
            resetAtMs: defaultResetMs,
            rateLimitLabel: spec.rateLimitLabel,
            signupHint: spec.signupHint,
          ),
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
            return Ok<ProviderQuotaSnapshot?, EchoError>(
              ProviderQuotaSnapshot(
                hasDailyDownloadLimit: true,
                dailyLimit: limit,
                remaining: storedRemaining.clamp(0, limit),
                resetAtMs: storedReset,
                rateLimitLabel: spec.rateLimitLabel,
                signupHint: spec.signupHint,
              ),
            );
          }
        } catch (_) {
          // Fall through to reset state on corrupt record.
        }
      }

      return Ok<ProviderQuotaSnapshot?, EchoError>(
        ProviderQuotaSnapshot(
          hasDailyDownloadLimit: true,
          dailyLimit: limit,
          remaining: limit,
          resetAtMs: defaultResetMs,
          rateLimitLabel: spec.rateLimitLabel,
          signupHint: spec.signupHint,
        ),
      );
    } catch (e) {
      return Err<ProviderQuotaSnapshot?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '读取供应商额度失败',
          cause: e,
        ),
      );
    }
  }

  @override
  Future<Result<ProviderQuotaSnapshot?, EchoError>> recordDownload(
    ServiceProviderInstance instance, {
    int? serverRemaining,
    int? serverResetAtMs,
    DateTime? now,
  }) async {
    try {
      final spec = ProviderQuotaSpecs.specFor(instance.typeId);
      if (spec == null || spec.dailyDownloadLimit == null) {
        return const Ok<ProviderQuotaSnapshot?, EchoError>(null);
      }

      final nowUtc = (now ?? DateTime.now()).toUtc();
      final nowMs = nowUtc.millisecondsSinceEpoch;
      final currentRes = await loadSnapshot(instance, now: nowUtc);
      final current = currentRes.valueOrNull;
      final limit = spec.dailyDownloadLimit!;

      final nextRemaining = serverRemaining != null
          ? serverRemaining.clamp(0, limit)
          : ((current?.remaining ?? limit) - 1).clamp(0, limit);
      final nextResetMs = (serverResetAtMs != null && serverResetAtMs > nowMs)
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

      return Ok<ProviderQuotaSnapshot?, EchoError>(
        ProviderQuotaSnapshot(
          hasDailyDownloadLimit: true,
          dailyLimit: limit,
          remaining: nextRemaining,
          resetAtMs: nextResetMs,
          rateLimitLabel: spec.rateLimitLabel,
          signupHint: spec.signupHint,
        ),
      );
    } catch (e) {
      return Err<ProviderQuotaSnapshot?, EchoError>(
        EchoError(
          code: EchoErrorCode.storageError,
          message: '更新供应商额度失败',
          cause: e,
        ),
      );
    }
  }
}
