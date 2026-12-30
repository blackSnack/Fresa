import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Deterministic 4-value verification verdict for CI runs and jobs.
enum CiProbeVerdict {
  pass('PASS'),
  fail('FAIL'),
  notRun('NOT_RUN'),
  envBlocked('ENV_BLOCKED');

  const CiProbeVerdict(this.label);

  final String label;
}

/// Output format for the probe CLI.
enum CiProbeOutputFormat {
  both,
  markdown,
  json,
}

/// Thrown when a `gh` invocation violates the strict read-only guard.
final class UnsafeGhCommandException implements Exception {
  const UnsafeGhCommandException(this.message, this.args);

  final String message;
  final List<String> args;

  @override
  String toString() => 'UnsafeGhCommandException: $message (args: $args)';
}

/// Thrown when `gh` fails unrecoverably after retries.
final class GhProbeException implements Exception {
  const GhProbeException(this.message, {this.exitCode, this.isTransient = false});

  final String message;
  final int? exitCode;
  final bool isTransient;

  @override
  String toString() =>
      'GhProbeException(${exitCode ?? 'no-exit'}): $message';
}

/// Result of executing a read-only `gh` subprocess.
final class GhCommandResult {
  const GhCommandResult({
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });

  final int exitCode;
  final String stdout;
  final String stderr;
}

/// Injectable runner for `gh` CLI calls so offline tests never touch network.
typedef GhProcessRunner = Future<GhCommandResult> Function(List<String> args);

/// Injectable delay function for retry/wait backoff in tests.
typedef ProbeDelayFn = Future<void> Function(Duration duration);

/// Injectable clock for deterministic tests.
typedef ProbeNowFn = DateTime Function();

/// Strict allowlist + denylist guard ensuring zero write/mutating `gh` calls.
final class ReadOnlyGhCommandGuard {
  const ReadOnlyGhCommandGuard._();

  static const Set<String> _forbiddenTokens = <String>{
    'rerun',
    'cancel',
    'dispatch',
    'workflow',
    'delete',
    'create',
    'edit',
    'close',
    'merge',
    'approve',
    'review',
    'comment',
    'release',
  };

  static const Set<String> _forbiddenWriteFlags = <String>{
    '-f',
    '-F',
    '--field',
    '--raw-field',
    '--input',
  };

  static final List<RegExp> _allowedApiEndpoints = <RegExp>[
    RegExp(r'^repos/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/actions/runs/\d+$'),
    RegExp(
      r'^repos/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/actions/runs/\d+/jobs(\?per_page=\d+(&page=\d+)?)?$',
    ),
    RegExp(
      r'^repos/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/check-runs/\d+/annotations(\?per_page=\d+(&page=\d+)?)?$',
    ),
  ];

  static final RegExp _forbiddenEndpointSegments = RegExp(
    r'/(rerun|rerun-failed-jobs|cancel|force-cancel|dispatches|approve|pending_deployments)(/|$|\?)',
    caseSensitive: false,
  );

  static final RegExp _digitsOnly = RegExp(r'^\d+$');
  static final RegExp _repoPattern =
      RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$');

  /// Validates that [args] represents a strictly read-only `gh` command.
  ///
  /// Throws [UnsafeGhCommandException] if any write subcommand, non-GET HTTP
  /// method, request-body flag, or non-allowlisted endpoint is detected.
  static void validate(List<String> args) {
    if (args.isEmpty) {
      throw UnsafeGhCommandException('Empty gh command is forbidden.', args);
    }

    final first = args.first.toLowerCase();
    if (_forbiddenTokens.contains(first)) {
      throw UnsafeGhCommandException(
        'Forbidden gh subcommand "${args.first}".',
        args,
      );
    }

    if (first == 'api') {
      _validateApiCommand(args);
      return;
    }

    if (first == 'run') {
      _validateRunCommand(args);
      return;
    }

    throw UnsafeGhCommandException(
      'Only read-only "gh api" GET and "gh run view --log-failed" are allowed; '
      'got "${args.first}".',
      args,
    );
  }

  static void _validateApiCommand(List<String> args) {
    String? endpoint;
    var index = 1;
    while (index < args.length) {
      final token = args[index];
      if (token == '-X' || token == '--method') {
        if (index + 1 >= args.length) {
          throw UnsafeGhCommandException(
            'Missing HTTP method after "$token".',
            args,
          );
        }
        final method = args[index + 1].toUpperCase();
        if (method != 'GET') {
          throw UnsafeGhCommandException(
            'Non-GET HTTP method "$method" is forbidden.',
            args,
          );
        }
        index += 2;
        continue;
      }

      if (token.startsWith('--method=')) {
        final method = token.substring('--method='.length).toUpperCase();
        if (method != 'GET') {
          throw UnsafeGhCommandException(
            'Non-GET HTTP method "$method" is forbidden.',
            args,
          );
        }
        index += 1;
        continue;
      }

      if (_forbiddenWriteFlags.contains(token) ||
          token.startsWith('--field=') ||
          token.startsWith('--raw-field=') ||
          token.startsWith('--input=')) {
        throw UnsafeGhCommandException(
          'Write/payload flag "$token" is forbidden for read-only gh api.',
          args,
        );
      }

      if (token == '-H' || token == '--header') {
        if (index + 1 >= args.length) {
          throw UnsafeGhCommandException(
            'Missing header value after "$token".',
            args,
          );
        }
        index += 2;
        continue;
      }

      if (token.startsWith('-')) {
        throw UnsafeGhCommandException(
          'Unsupported gh api flag "$token" in read-only probe.',
          args,
        );
      }

      if (endpoint != null) {
        throw UnsafeGhCommandException(
          'Unexpected extra positional argument "$token" in gh api.',
          args,
        );
      }
      endpoint = token;
      index += 1;
    }

    if (endpoint == null || endpoint.isEmpty) {
      throw UnsafeGhCommandException('Missing endpoint for gh api.', args);
    }

    if (_forbiddenEndpointSegments.hasMatch(endpoint)) {
      throw UnsafeGhCommandException(
        'Mutating API endpoint "$endpoint" is forbidden.',
        args,
      );
    }

    final allowed = _allowedApiEndpoints.any((p) => p.hasMatch(endpoint!));
    if (!allowed) {
      throw UnsafeGhCommandException(
        'Endpoint "$endpoint" is outside the read-only probe allowlist.',
        args,
      );
    }
  }

  static void _validateRunCommand(List<String> args) {
    if (args.length < 3) {
      throw UnsafeGhCommandException(
        'Incomplete "gh run" invocation.',
        args,
      );
    }

    final subcommand = args[1].toLowerCase();
    if (subcommand != 'view') {
      throw UnsafeGhCommandException(
        'Forbidden "gh run $subcommand" subcommand; only "gh run view" is permitted.',
        args,
      );
    }

    final runId = args[2];
    if (!_digitsOnly.hasMatch(runId)) {
      throw UnsafeGhCommandException(
        'Invalid run ID "$runId" in gh run view.',
        args,
      );
    }

    var hasLogFailed = false;
    var index = 3;
    while (index < args.length) {
      final token = args[index];
      if (token == '--repo' || token == '-R') {
        if (index + 1 >= args.length || !_repoPattern.hasMatch(args[index + 1])) {
          throw UnsafeGhCommandException(
            'Invalid or missing repo after "$token".',
            args,
          );
        }
        index += 2;
        continue;
      }
      if (token == '--log-failed') {
        hasLogFailed = true;
        index += 1;
        continue;
      }
      throw UnsafeGhCommandException(
        'Unsupported flag "$token" in read-only gh run view.',
        args,
      );
    }

    if (!hasLogFailed) {
      throw UnsafeGhCommandException(
        'Read-only gh run view must pass "--log-failed".',
        args,
      );
    }
  }
}

/// Annotation attached to a GitHub check run / job.
final class CiAnnotation {
  const CiAnnotation({
    required this.level,
    required this.path,
    required this.message,
    this.title = '',
    this.startLine,
  });

  final String level;
  final String path;
  final String title;
  final String message;
  final int? startLine;

  Map<String, Object?> toJson() => <String, Object?>{
        'level': level,
        'path': path,
        'title': title,
        'message': message,
        'start_line': startLine,
      };
}

/// Timing and status report for one step inside a CI job.
final class CiStepReport {
  const CiStepReport({
    required this.number,
    required this.name,
    required this.status,
    required this.conclusion,
    this.startedAt,
    this.completedAt,
    this.durationSeconds,
  });

  final int number;
  final String name;
  final String status;
  final String? conclusion;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final int? durationSeconds;

  Map<String, Object?> toJson() => <String, Object?>{
        'number': number,
        'name': name,
        'status': status,
        'conclusion': conclusion,
        'started_at': startedAt?.toUtc().toIso8601String(),
        'completed_at': completedAt?.toUtc().toIso8601String(),
        'duration_seconds': durationSeconds,
      };
}

/// Trimmed tail log lines for one failing step.
final class CiFailureTail {
  const CiFailureTail({
    required this.jobName,
    required this.stepName,
    required this.totalLines,
    required this.truncatedLines,
    required this.lines,
  });

  final String jobName;
  final String stepName;
  final int totalLines;
  final int truncatedLines;
  final List<String> lines;

  Map<String, Object?> toJson() => <String, Object?>{
        'job_name': jobName,
        'step_name': stepName,
        'total_lines': totalLines,
        'truncated_lines': truncatedLines,
        'lines': lines,
      };
}

/// Timing, classification, annotations, and step breakdown for one CI job.
final class CiJobReport {
  const CiJobReport({
    required this.id,
    required this.name,
    required this.status,
    required this.conclusion,
    required this.verdict,
    required this.verdictReason,
    required this.runnerName,
    required this.labels,
    required this.steps,
    required this.annotations,
    this.htmlUrl,
    this.createdAt,
    this.startedAt,
    this.completedAt,
    this.upstreamWaitSeconds,
    this.queueWaitSeconds,
    this.executionSeconds,
  });

  final int id;
  final String name;
  final String status;
  final String? conclusion;
  final CiProbeVerdict verdict;
  final String verdictReason;
  final String runnerName;
  final List<String> labels;
  final String? htmlUrl;
  final DateTime? createdAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final int? upstreamWaitSeconds;
  final int? queueWaitSeconds;
  final int? executionSeconds;
  final List<CiStepReport> steps;
  final List<CiAnnotation> annotations;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'name': name,
        'status': status,
        'conclusion': conclusion,
        'verdict': verdict.label,
        'verdict_reason': verdictReason,
        'runner_name': runnerName,
        'labels': labels,
        'html_url': htmlUrl,
        'created_at': createdAt?.toUtc().toIso8601String(),
        'started_at': startedAt?.toUtc().toIso8601String(),
        'completed_at': completedAt?.toUtc().toIso8601String(),
        'upstream_wait_seconds': upstreamWaitSeconds,
        'queue_wait_seconds': queueWaitSeconds,
        'execution_seconds': executionSeconds,
        'steps': steps.map((s) => s.toJson()).toList(),
        'annotations': annotations.map((a) => a.toJson()).toList(),
      };
}

/// Complete structured probe report for a single GitHub Actions run.
final class CiRunReport {
  const CiRunReport({
    required this.repo,
    required this.runId,
    required this.workflowName,
    required this.headBranch,
    required this.headSha,
    required this.event,
    required this.status,
    required this.conclusion,
    required this.verdict,
    required this.verdictReason,
    required this.jobs,
    required this.failureTails,
    required this.apiCalls,
    required this.retryCount,
    this.htmlUrl,
    this.runAttempt,
    this.createdAt,
    this.runStartedAt,
    this.updatedAt,
    this.wallClockSeconds,
    this.waitTimedOut = false,
    this.notes = const <String>[],
  });

  final String repo;
  final int runId;
  final String workflowName;
  final String headBranch;
  final String headSha;
  final String event;
  final String status;
  final String? conclusion;
  final CiProbeVerdict verdict;
  final String verdictReason;
  final String? htmlUrl;
  final int? runAttempt;
  final DateTime? createdAt;
  final DateTime? runStartedAt;
  final DateTime? updatedAt;
  final int? wallClockSeconds;
  final List<CiJobReport> jobs;
  final List<CiFailureTail> failureTails;
  final int apiCalls;
  final int retryCount;
  final bool waitTimedOut;
  final List<String> notes;

  Map<String, Object?> toJson() => <String, Object?>{
        'schema_version': 1,
        'read_only': true,
        'repo': repo,
        'run_id': runId,
        'workflow_name': workflowName,
        'head_branch': headBranch,
        'head_sha': headSha,
        'event': event,
        'status': status,
        'conclusion': conclusion,
        'verdict': verdict.label,
        'verdict_reason': verdictReason,
        'html_url': htmlUrl,
        'run_attempt': runAttempt,
        'created_at': createdAt?.toUtc().toIso8601String(),
        'run_started_at': runStartedAt?.toUtc().toIso8601String(),
        'updated_at': updatedAt?.toUtc().toIso8601String(),
        'wall_clock_seconds': wallClockSeconds,
        'wait_timed_out': waitTimedOut,
        'probe_stats': <String, Object?>{
          'api_calls': apiCalls,
          'retry_count': retryCount,
        },
        'jobs': jobs.map((j) => j.toJson()).toList(),
        'failure_tails': failureTails.map((f) => f.toJson()).toList(),
        'notes': notes,
      };
}

/// Configuration for probing a single run.
final class CiProbeOptions {
  const CiProbeOptions({
    required this.runId,
    required this.repo,
    this.format = CiProbeOutputFormat.both,
    this.wait = false,
    this.pollInterval = const Duration(seconds: 30),
    this.maxWait = const Duration(minutes: 30),
    this.tailLines = 100,
    this.maxRetries = 3,
    this.fetchLogs = true,
  });

  final int runId;
  final String repo;
  final CiProbeOutputFormat format;
  final bool wait;
  final Duration pollInterval;
  final Duration maxWait;
  final int tailLines;
  final int maxRetries;
  final bool fetchLogs;
}

/// Strips ANSI escape sequences and redacts common secret/token formats.
String sanitizeAndRedact(String input) {
  var cleaned = input
      .replaceAll(_ansiOscPattern, '')
      .replaceAll(_ansiCsiPattern, '')
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n');

  for (final rule in _redactionRules) {
    cleaned = cleaned.replaceAllMapped(rule.pattern, rule.replace);
  }
  return cleaned;
}

final RegExp _ansiCsiPattern = RegExp(r'\x1B\[[0-9;?]*[ -/]*[@-~]');
final RegExp _ansiOscPattern = RegExp(r'\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)');

final class _RedactionRule {
  const _RedactionRule(this.pattern, this.replace);

  final RegExp pattern;
  final String Function(Match) replace;
}

final List<_RedactionRule> _redactionRules = <_RedactionRule>[
  _RedactionRule(
    RegExp(r'\bgithub_pat_[A-Za-z0-9_]{20,}\b'),
    (_) => '[REDACTED_GITHUB_TOKEN]',
  ),
  _RedactionRule(
    RegExp(r'\bgh[pousr]_[A-Za-z0-9_]{16,}\b'),
    (_) => '[REDACTED_GITHUB_TOKEN]',
  ),
  _RedactionRule(
    RegExp(r'(Bearer\s+)[A-Za-z0-9._\-+/=]{12,}', caseSensitive: false),
    (m) => '${m.group(1)}[REDACTED]',
  ),
  _RedactionRule(
    RegExp(
      r'(Authorization\s*:\s*)(?!\[REDACTED\])\S+(?:\s+\S+)?',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}[REDACTED]',
  ),
  _RedactionRule(
    RegExp(r'(https?://)[^/\s:@]+:[^/\s@]+@'),
    (m) => '${m.group(1)}[REDACTED]@',
  ),
  _RedactionRule(
    RegExp(
      r'(\b(?:gh_token|github_token|access_token|auth_token|api_key|api-key|client_secret|secret_key|private_key|password|passwd)\b\s*[:=]\s*)([^\s,"' "'" r'&;]+)',
      caseSensitive: false,
    ),
    (m) => '${m.group(1)}[REDACTED]',
  ),
];

/// Parses `gh run view <id> --log-failed` output into per-step trimmed tails.
List<CiFailureTail> parseFailedStepLogs(
  String rawOutput, {
  int maxTailLines = 100,
  int maxLineLength = 500,
}) {
  if (rawOutput.trim().isEmpty) {
    return const <CiFailureTail>[];
  }

  final clampedTail = maxTailLines.clamp(1, 500);
  final sanitized = sanitizeAndRedact(rawOutput);
  final rawLines = sanitized.split('\n');

  final grouped = <(String, String), List<String>>{};
  (String, String)? lastKey;

  for (final rawLine in rawLines) {
    if (rawLine.isEmpty) {
      continue;
    }

    final firstTab = rawLine.indexOf('\t');
    final secondTab =
        firstTab >= 0 ? rawLine.indexOf('\t', firstTab + 1) : -1;

    (String, String) key;
    String content;
    if (firstTab >= 0 && secondTab > firstTab) {
      final job = rawLine.substring(0, firstTab).trim();
      final step = rawLine.substring(firstTab + 1, secondTab).trim();
      content = rawLine.substring(secondTab + 1);
      key = (
        job.isEmpty ? '<unknown-job>' : job,
        step.isEmpty ? '<unknown-step>' : step,
      );
      lastKey = key;
    } else {
      key = lastKey ?? ('<unknown-job>', '<unknown-step>');
      content = rawLine;
    }

    if (content.length > maxLineLength) {
      content = '${content.substring(0, maxLineLength)}... [line trimmed]';
    }

    grouped.putIfAbsent(key, () => <String>[]).add(content);
  }

  final tails = <CiFailureTail>[];
  for (final entry in grouped.entries) {
    final allLines = entry.value;
    final total = allLines.length;
    final start = total > clampedTail ? total - clampedTail : 0;
    tails.add(
      CiFailureTail(
        jobName: entry.key.$1,
        stepName: entry.key.$2,
        totalLines: total,
        truncatedLines: start,
        lines: allLines.sublist(start),
      ),
    );
  }
  return tails;
}

final RegExp _envBlockedAnnotationPattern = RegExp(
  r'not acquired by runner|lost communication with the server|runner has received a shutdown signal|startup_failure',
  caseSensitive: false,
);

/// Classifies a single job into the deterministic 4-value verdict.
(CiProbeVerdict, String) classifyJob({
  required String status,
  required String? conclusion,
  required String runnerName,
  required List<CiStepReport> steps,
  required List<CiAnnotation> annotations,
  String? runConclusion,
  int? queueWaitSeconds,
  bool runCancelledUpstream = false,
}) {
  final normalizedStatus = status.toLowerCase();
  final normalizedConclusion = (conclusion ?? '').toLowerCase();
  final normalizedRunConclusion = (runConclusion ?? '').toLowerCase();
  final hasRunner = runnerName.trim().isNotEmpty;
  final hasSteps = steps.isNotEmpty;
  final hasEnvBlockedAnnotation = annotations.any(
    (a) => _envBlockedAnnotationPattern.hasMatch('${a.title} ${a.message}'),
  );
  final hasFailingStep = steps.any(
    (s) {
      final c = (s.conclusion ?? '').toLowerCase();
      return c == 'failure' || c == 'timed_out';
    },
  );

  if (normalizedStatus != 'completed') {
    return (CiProbeVerdict.notRun, 'job_status_$normalizedStatus');
  }

  if (normalizedConclusion == 'success') {
    return (CiProbeVerdict.pass, 'job_success');
  }

  if (normalizedConclusion == 'startup_failure') {
    return (CiProbeVerdict.envBlocked, 'workflow_startup_failure');
  }

  if (normalizedConclusion == 'cancelled') {
    if (hasEnvBlockedAnnotation) {
      return (CiProbeVerdict.envBlocked, 'hosted_runner_not_acquired');
    }
    if (!hasRunner && !hasSteps) {
      final cancelledBeforeQueued = normalizedRunConclusion == 'cancelled' &&
          (runCancelledUpstream || (queueWaitSeconds != null && queueWaitSeconds == 0));
      if (cancelledBeforeQueued) {
        return (CiProbeVerdict.notRun, 'run_cancelled_before_start');
      }
      return (CiProbeVerdict.envBlocked, 'hosted_runner_not_acquired');
    }
    if (hasFailingStep) {
      return (CiProbeVerdict.fail, 'step_failed_before_cancel');
    }
    return (CiProbeVerdict.notRun, 'job_cancelled');
  }

  if (normalizedConclusion == 'skipped' || normalizedConclusion == 'neutral') {
    return (CiProbeVerdict.notRun, 'job_$normalizedConclusion');
  }

  if (normalizedConclusion == 'failure' ||
      normalizedConclusion == 'timed_out' ||
      normalizedConclusion == 'action_required') {
    if ((!hasRunner && !hasSteps) || hasEnvBlockedAnnotation) {
      return (CiProbeVerdict.envBlocked, 'hosted_runner_not_acquired');
    }
    return (CiProbeVerdict.fail, 'job_$normalizedConclusion');
  }

  return (
    CiProbeVerdict.notRun,
    normalizedConclusion.isEmpty
        ? 'job_conclusion_unknown'
        : 'job_$normalizedConclusion',
  );
}

/// Classifies an entire workflow run from run metadata and classified jobs.
(CiProbeVerdict, String) classifyRun({
  required String runStatus,
  required String? runConclusion,
  required List<CiJobReport> jobs,
}) {
  final normalizedStatus = runStatus.toLowerCase();
  final normalizedConclusion = (runConclusion ?? '').toLowerCase();

  if (normalizedStatus != 'completed') {
    return (CiProbeVerdict.notRun, 'run_status_$normalizedStatus');
  }

  if (jobs.isEmpty) {
    if (normalizedConclusion == 'success') {
      return (CiProbeVerdict.pass, 'run_success_no_jobs');
    }
    if (normalizedConclusion == 'startup_failure') {
      return (CiProbeVerdict.envBlocked, 'workflow_startup_failure');
    }
    if (normalizedConclusion == 'failure' ||
        normalizedConclusion == 'timed_out' ||
        normalizedConclusion == 'action_required') {
      return (CiProbeVerdict.fail, 'run_$normalizedConclusion');
    }
    return (
      CiProbeVerdict.notRun,
      normalizedConclusion.isEmpty
          ? 'run_no_jobs'
          : 'run_$normalizedConclusion',
    );
  }

  final failedJobs = jobs.where((j) => j.verdict == CiProbeVerdict.fail).toList();
  if (failedJobs.isNotEmpty) {
    return (
      CiProbeVerdict.fail,
      'failing_jobs:${failedJobs.map((j) => j.name).join(',')}',
    );
  }

  final envBlockedJobs =
      jobs.where((j) => j.verdict == CiProbeVerdict.envBlocked).toList();
  if (envBlockedJobs.isNotEmpty) {
    return (
      CiProbeVerdict.envBlocked,
      'env_blocked_jobs:${envBlockedJobs.map((j) => j.name).join(',')}',
    );
  }

  final notRunJobs =
      jobs.where((j) => j.verdict == CiProbeVerdict.notRun).toList();
  final passedJobs =
      jobs.where((j) => j.verdict == CiProbeVerdict.pass).toList();

  if (notRunJobs.isNotEmpty) {
    final onlySkippedOrNeutral = notRunJobs.every((j) {
      final c = (j.conclusion ?? '').toLowerCase();
      return c == 'skipped' || c == 'neutral';
    });
    if (onlySkippedOrNeutral &&
        passedJobs.isNotEmpty &&
        normalizedConclusion == 'success') {
      return (CiProbeVerdict.pass, 'all_executed_jobs_passed');
    }
    return (
      CiProbeVerdict.notRun,
      'not_run_jobs:${notRunJobs.map((j) => j.name).join(',')}',
    );
  }

  if (normalizedConclusion == 'startup_failure') {
    return (CiProbeVerdict.envBlocked, 'workflow_startup_failure');
  }
  if (normalizedConclusion == 'failure' ||
      normalizedConclusion == 'timed_out' ||
      normalizedConclusion == 'action_required') {
    return (CiProbeVerdict.fail, 'run_$normalizedConclusion');
  }
  if (normalizedConclusion == 'cancelled' ||
      normalizedConclusion == 'skipped' ||
      normalizedConclusion == 'neutral') {
    return (CiProbeVerdict.notRun, 'run_$normalizedConclusion');
  }

  return (CiProbeVerdict.pass, 'all_jobs_passed');
}

/// Builds a [CiRunReport] purely from parsed API JSON payloads and optional
/// raw failed-step logs.
CiRunReport buildRunReportFromPayloads({
  required String repo,
  required Map<String, Object?> runPayload,
  required List<Map<String, Object?>> jobPayloads,
  Map<int, List<Map<String, Object?>>> annotationsByJobId =
      const <int, List<Map<String, Object?>>>{},
  String? rawFailedLogs,
  int tailLines = 100,
  int apiCalls = 0,
  int retryCount = 0,
  bool waitTimedOut = false,
  List<String> notes = const <String>[],
  DateTime? now,
}) {
  final runId = _asInt(runPayload['id']) ?? 0;
  final workflowName = _asString(runPayload['name']) ?? 'unknown';
  final headBranch = _asString(runPayload['head_branch']) ?? '';
  final headSha = _asString(runPayload['head_sha']) ?? '';
  final event = _asString(runPayload['event']) ?? '';
  final runStatus = _asString(runPayload['status']) ?? 'unknown';
  final runConclusion = _asString(runPayload['conclusion']);
  final htmlUrl = _asString(runPayload['html_url']);
  final runAttempt = _asInt(runPayload['run_attempt']);
  final createdAt = _parseDateTime(runPayload['created_at']);
  final runStartedAt = _parseDateTime(runPayload['run_started_at']) ?? createdAt;
  final updatedAt = _parseDateTime(runPayload['updated_at']);

  final jobs = <CiJobReport>[];
  DateTime? latestCompletedAt;

  // Detect whether any job in this run was cancelled after acquiring a runner
  // (e.g., manual cancel or concurrency cancel-in-progress), so downstream
  // dependent jobs that never started are classified as NOT_RUN rather than
  // hosted-runner ENV_BLOCKED.
  final runCancelledUpstream = jobPayloads.any((jobMap) {
    final c = (_asString(jobMap['conclusion']) ?? '').toLowerCase();
    final runner = (_asString(jobMap['runner_name']) ?? '').trim();
    final steps = _asMapList(jobMap['steps']);
    return c == 'cancelled' && (runner.isNotEmpty || steps.isNotEmpty);
  });

  for (final jobMap in jobPayloads) {
    final jobId = _asInt(jobMap['id']) ?? 0;
    final jobName = _asString(jobMap['name']) ?? 'job-$jobId';
    final jobStatus = _asString(jobMap['status']) ?? 'unknown';
    final jobConclusion = _asString(jobMap['conclusion']);
    final runnerName = _asString(jobMap['runner_name']) ?? '';
    final jobHtmlUrl = _asString(jobMap['html_url']);
    final jobCreatedAt = _parseDateTime(jobMap['created_at']);
    final jobStartedAt = _parseDateTime(jobMap['started_at']);
    final jobCompletedAt = _parseDateTime(jobMap['completed_at']);
    final labels = _asStringList(jobMap['labels']);

    if (jobCompletedAt != null &&
        (latestCompletedAt == null || jobCompletedAt.isAfter(latestCompletedAt))) {
      latestCompletedAt = jobCompletedAt;
    }

    final rawSteps = _asMapList(jobMap['steps']);
    final steps = <CiStepReport>[];
    for (final stepMap in rawSteps) {
      final stepStartedAt = _parseDateTime(stepMap['started_at']);
      final stepCompletedAt = _parseDateTime(stepMap['completed_at']);
      steps.add(
        CiStepReport(
          number: _asInt(stepMap['number']) ?? 0,
          name: _asString(stepMap['name']) ?? '',
          status: _asString(stepMap['status']) ?? 'unknown',
          conclusion: _asString(stepMap['conclusion']),
          startedAt: stepStartedAt,
          completedAt: stepCompletedAt,
          durationSeconds: _diffSeconds(stepStartedAt, stepCompletedAt),
        ),
      );
    }

    final rawAnnotations = annotationsByJobId[jobId] ?? const <Map<String, Object?>>[];
    final annotations = rawAnnotations
        .map(
          (a) => CiAnnotation(
            level: _asString(a['annotation_level']) ?? 'notice',
            path: _asString(a['path']) ?? '',
            title: sanitizeAndRedact(_asString(a['title']) ?? ''),
            message: sanitizeAndRedact(_asString(a['message']) ?? ''),
            startLine: _asInt(a['start_line']),
          ),
        )
        .toList();

    final runnerNeverStarted =
        runnerName.trim().isEmpty && steps.isEmpty;
    final upstreamWaitSeconds = _diffSeconds(runStartedAt, jobCreatedAt);
    final int? queueWaitSeconds;
    final int? executionSeconds;

    if (runnerNeverStarted && jobCreatedAt != null && jobCompletedAt != null) {
      queueWaitSeconds = _diffSeconds(jobCreatedAt, jobCompletedAt);
      executionSeconds = 0;
    } else if (runnerNeverStarted && jobStatus.toLowerCase() != 'completed') {
      queueWaitSeconds = _diffSeconds(jobCreatedAt, now ?? updatedAt);
      executionSeconds = 0;
    } else {
      queueWaitSeconds = _diffSeconds(jobCreatedAt, jobStartedAt);
      executionSeconds = _diffSeconds(jobStartedAt, jobCompletedAt);
    }

    final (jobVerdict, jobReason) = classifyJob(
      status: jobStatus,
      conclusion: jobConclusion,
      runnerName: runnerName,
      steps: steps,
      annotations: annotations,
      runConclusion: runConclusion,
      queueWaitSeconds: queueWaitSeconds,
      runCancelledUpstream: runCancelledUpstream,
    );

    jobs.add(
      CiJobReport(
        id: jobId,
        name: jobName,
        status: jobStatus,
        conclusion: jobConclusion,
        verdict: jobVerdict,
        verdictReason: jobReason,
        runnerName: runnerName,
        labels: labels,
        htmlUrl: jobHtmlUrl,
        createdAt: jobCreatedAt,
        startedAt: jobStartedAt,
        completedAt: jobCompletedAt,
        upstreamWaitSeconds: upstreamWaitSeconds,
        queueWaitSeconds: queueWaitSeconds,
        executionSeconds: executionSeconds,
        steps: steps,
        annotations: annotations,
      ),
    );
  }

  final (runVerdict, runReason) = classifyRun(
    runStatus: runStatus,
    runConclusion: runConclusion,
    jobs: jobs,
  );

  final DateTime? wallEnd;
  if (runStatus.toLowerCase() == 'completed') {
    wallEnd = latestCompletedAt ?? updatedAt;
  } else {
    wallEnd = updatedAt ?? now;
  }
  final wallClockSeconds = _diffSeconds(runStartedAt, wallEnd);

  final failureTails = rawFailedLogs != null
      ? parseFailedStepLogs(rawFailedLogs, maxTailLines: tailLines)
      : const <CiFailureTail>[];

  return CiRunReport(
    repo: repo,
    runId: runId,
    workflowName: workflowName,
    headBranch: headBranch,
    headSha: headSha,
    event: event,
    status: runStatus,
    conclusion: runConclusion,
    verdict: runVerdict,
    verdictReason: runReason,
    htmlUrl: htmlUrl,
    runAttempt: runAttempt,
    createdAt: createdAt,
    runStartedAt: runStartedAt,
    updatedAt: updatedAt,
    wallClockSeconds: wallClockSeconds,
    jobs: jobs,
    failureTails: failureTails,
    apiCalls: apiCalls,
    retryCount: retryCount,
    waitTimedOut: waitTimedOut,
    notes: notes,
  );
}

/// Strictly read-only `gh` client with bounded transient-EOF retry.
final class GhReadOnlyClient {
  GhReadOnlyClient({
    GhProcessRunner? runner,
    ProbeDelayFn? delay,
    this.maxRetries = 3,
  })  : _runner = runner ?? _defaultGhRunner,
        _delay = delay ?? Future<void>.delayed;

  final GhProcessRunner _runner;
  final ProbeDelayFn _delay;
  final int maxRetries;

  int _apiCalls = 0;
  int _retryCount = 0;

  int get apiCalls => _apiCalls;
  int get retryCount => _retryCount;

  static Future<GhCommandResult> _defaultGhRunner(List<String> args) async {
    final result = await Process.run(
      'gh',
      args,
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    return GhCommandResult(
      exitCode: result.exitCode,
      stdout: result.stdout is String ? result.stdout as String : '${result.stdout}',
      stderr: result.stderr is String ? result.stderr as String : '${result.stderr}',
    );
  }

  /// Executes a validated read-only `gh` command with bounded transient retries.
  Future<GhCommandResult> runReadOnly(List<String> args) async {
    ReadOnlyGhCommandGuard.validate(args);

    final totalAttempts = maxRetries + 1;
    GhProbeException? lastError;

    for (var attempt = 0; attempt < totalAttempts; attempt++) {
      _apiCalls += 1;
      late final GhCommandResult result;
      try {
        result = await _runner(args);
      } on ProcessException catch (e) {
        final msg = sanitizeAndRedact(e.message);
        final transient = _isTransientErrorText(msg);
        lastError = GhProbeException(msg, isTransient: transient);
        if (!transient || attempt + 1 >= totalAttempts) {
          throw lastError;
        }
        _retryCount += 1;
        await _delay(Duration(seconds: 1 << attempt));
        continue;
      }

      if (result.exitCode == 0) {
        return result;
      }

      final combinedError = sanitizeAndRedact(
        result.stderr.trim().isNotEmpty ? result.stderr.trim() : result.stdout.trim(),
      );
      final transient = _isTransientErrorText(combinedError);
      lastError = GhProbeException(
        combinedError.isEmpty
            ? 'gh exited with status ${result.exitCode}'
            : combinedError,
        exitCode: result.exitCode,
        isTransient: transient,
      );

      if (!transient || attempt + 1 >= totalAttempts) {
        throw lastError;
      }

      _retryCount += 1;
      await _delay(Duration(seconds: 1 << attempt));
    }

    throw lastError ?? const GhProbeException('Unknown gh invocation failure');
  }

  Future<Object?> getJson(String endpoint) async {
    final result = await runReadOnly(<String>['api', endpoint]);
    try {
      return jsonDecode(result.stdout);
    } on FormatException catch (e) {
      throw GhProbeException(
        'Invalid JSON from gh api "$endpoint": ${e.message}',
      );
    }
  }

  static bool _isTransientErrorText(String message) {
    final lower = message.toLowerCase();
    const transientMarkers = <String>[
      'unexpected eof',
      'eof',
      'connection reset',
      'connection refused',
      'broken pipe',
      'tls handshake timeout',
      'i/o timeout',
      'timed out',
      'http 502',
      'http 503',
      'http 504',
      'http 500',
      'http 429',
      'bad gateway',
      'service unavailable',
      'gateway timeout',
      'stream error',
      'internal_error',
    ];
    for (final marker in transientMarkers) {
      if (lower.contains(marker)) {
        return true;
      }
    }
    return false;
  }
}

/// Orchestrates a single read-only probe of a GitHub Actions run.
final class CiRunProbe {
  CiRunProbe({
    required this.client,
    ProbeDelayFn? delay,
    ProbeNowFn? now,
  })  : _delay = delay ?? Future<void>.delayed,
        _now = now ?? DateTime.now;

  final GhReadOnlyClient client;
  final ProbeDelayFn _delay;
  final ProbeNowFn _now;

  Future<CiRunReport> probe(CiProbeOptions options) async {
    final notes = <String>[];
    final deadline = _now().toUtc().add(options.maxWait);
    var waitTimedOut = false;

    late Map<String, Object?> runPayload;
    while (true) {
      final rawRun = await client.getJson(
        'repos/${options.repo}/actions/runs/${options.runId}',
      );
      if (rawRun is! Map<Object?, Object?>) {
        throw const GhProbeException('Expected JSON object for workflow run.');
      }
      runPayload = _toStringKeyMap(rawRun);

      final runStatus = (_asString(runPayload['status']) ?? '').toLowerCase();
      if (!options.wait || runStatus == 'completed') {
        break;
      }

      final current = _now().toUtc();
      if (!current.isBefore(deadline)) {
        waitTimedOut = true;
        notes.add(
          'Bounded --wait reached maxWait (${options.maxWait.inSeconds}s) '
          'while run remained "$runStatus".',
        );
        break;
      }

      final remaining = deadline.difference(current);
      final sleepFor =
          remaining < options.pollInterval ? remaining : options.pollInterval;
      await _delay(sleepFor);
    }

    final jobPayloads = await _fetchAllJobs(options.repo, options.runId);

    // Fetch check-run annotations only for jobs that are not clean success/skipped.
    final annotationsByJobId = <int, List<Map<String, Object?>>>{};
    for (final job in jobPayloads) {
      final jobId = _asInt(job['id']);
      if (jobId == null || jobId <= 0) {
        continue;
      }
      final status = (_asString(job['status']) ?? '').toLowerCase();
      final conclusion = (_asString(job['conclusion']) ?? '').toLowerCase();
      final needsAnnotations = status == 'completed' &&
          conclusion != 'success' &&
          conclusion != 'skipped';
      if (!needsAnnotations) {
        continue;
      }
      try {
        final rawAnnotations = await client.getJson(
          'repos/${options.repo}/check-runs/$jobId/annotations?per_page=50',
        );
        if (rawAnnotations is List<Object?>) {
          annotationsByJobId[jobId] = rawAnnotations
              .whereType<Map<Object?, Object?>>()
              .map(_toStringKeyMap)
              .toList();
        }
      } on GhProbeException catch (e) {
        notes.add(
          'Annotations unavailable for job $jobId: ${sanitizeAndRedact(e.message)}',
        );
      }
    }

    // Fetch failed-step logs only if at least one job has a real failure/timeout.
    String? rawFailedLogs;
    final hasExecutedFailure = jobPayloads.any((job) {
      final conclusion = (_asString(job['conclusion']) ?? '').toLowerCase();
      final steps = _asMapList(job['steps']);
      if (conclusion == 'failure' || conclusion == 'timed_out') {
        return steps.isNotEmpty;
      }
      return steps.any((s) {
        final sc = (_asString(s['conclusion']) ?? '').toLowerCase();
        return sc == 'failure' || sc == 'timed_out';
      });
    });

    if (options.fetchLogs && hasExecutedFailure) {
      try {
        final logResult = await client.runReadOnly(<String>[
          'run',
          'view',
          '${options.runId}',
          '--repo',
          options.repo,
          '--log-failed',
        ]);
        rawFailedLogs = logResult.stdout;
      } on GhProbeException catch (e) {
        notes.add(
          'Failed-step logs unavailable: ${sanitizeAndRedact(e.message)}',
        );
      }
    }

    return buildRunReportFromPayloads(
      repo: options.repo,
      runPayload: runPayload,
      jobPayloads: jobPayloads,
      annotationsByJobId: annotationsByJobId,
      rawFailedLogs: rawFailedLogs,
      tailLines: options.tailLines,
      apiCalls: client.apiCalls,
      retryCount: client.retryCount,
      waitTimedOut: waitTimedOut,
      notes: notes,
      now: _now().toUtc(),
    );
  }

  Future<List<Map<String, Object?>>> _fetchAllJobs(
    String repo,
    int runId,
  ) async {
    const perPage = 100;
    const maxPages = 10;
    final allJobs = <Map<String, Object?>>[];

    for (var page = 1; page <= maxPages; page++) {
      final raw = await client.getJson(
        'repos/$repo/actions/runs/$runId/jobs?per_page=$perPage&page=$page',
      );
      if (raw is! Map<Object?, Object?>) {
        throw const GhProbeException('Expected JSON object for run jobs.');
      }
      final map = _toStringKeyMap(raw);
      final totalCount = _asInt(map['total_count']) ?? 0;
      final pageJobs = _asMapList(map['jobs']);
      allJobs.addAll(pageJobs);

      if (pageJobs.length < perPage ||
          (totalCount > 0 && allJobs.length >= totalCount)) {
        break;
      }
    }
    return allJobs;
  }
}

/// Formats a compact human-readable Markdown summary card.
String formatMarkdownSummary(CiRunReport report) {
  final buf = StringBuffer();
  final shortSha =
      report.headSha.length > 12 ? report.headSha.substring(0, 12) : report.headSha;

  buf.writeln('# CI Run Probe Summary: `${report.verdict.label}`');
  buf.writeln();
  buf.writeln('- **Run**: `${report.runId}` (${report.workflowName}, attempt ${report.runAttempt ?? 1})');
  buf.writeln('- **Repo**: `${report.repo}`');
  buf.writeln('- **Verdict**: `${report.verdict.label}` (`${report.verdictReason}`)');
  buf.writeln('- **GitHub Status / Conclusion**: `${report.status}` / `${report.conclusion ?? 'none'}`');
  buf.writeln('- **Branch / Head SHA**: `${report.headBranch}` / `$shortSha` (`${report.headSha}`)');
  buf.writeln('- **Event**: `${report.event}`');
  buf.writeln('- **Total Wall-Clock**: `${formatDurationSeconds(report.wallClockSeconds)}`');
  if (report.htmlUrl != null && report.htmlUrl!.isNotEmpty) {
    buf.writeln('- **URL**: ${report.htmlUrl}');
  }
  buf.writeln('- **Probe Mode**: read-only (`${report.apiCalls}` calls, `${report.retryCount}` retries)');

  buf.writeln();
  buf.writeln('## Jobs');
  if (report.jobs.isEmpty) {
    buf.writeln('_No jobs reported._');
  } else {
    buf.writeln('| Job | Verdict | GH Status/Conclusion | Runner | Upstream Wait | Queue Wait | Exec | Steps |');
    buf.writeln('| --- | --- | --- | --- | ---: | ---: | ---: | ---: |');
    for (final job in report.jobs) {
      final runner =
          job.runnerName.trim().isEmpty ? '(none)' : job.runnerName;
      buf.writeln(
        '| ${_mdEscape(job.name)} '
        '| `${job.verdict.label}` '
        '| `${job.status}/${job.conclusion ?? 'none'}` '
        '| ${_mdEscape(runner)} '
        '| ${formatDurationSeconds(job.upstreamWaitSeconds)} '
        '| ${formatDurationSeconds(job.queueWaitSeconds)} '
        '| ${formatDurationSeconds(job.executionSeconds)} '
        '| ${job.steps.length} |',
      );
    }
  }

  for (final job in report.jobs) {
    buf.writeln();
    buf.writeln('### Job: ${_mdEscape(job.name)} (`${job.verdict.label}` — `${job.verdictReason}`)');
    if (job.annotations.isNotEmpty) {
      buf.writeln('**Annotations:**');
      for (final a in job.annotations) {
        final loc = a.startLine != null ? '${a.path}:${a.startLine}' : a.path;
        final titlePart = a.title.isNotEmpty ? '${a.title}: ' : '';
        buf.writeln('- `[${a.level}]` `$loc` $titlePart${a.message}');
      }
    }

    if (job.steps.isEmpty) {
      buf.writeln('_No steps executed (0 steps)._');
    } else {
      buf.writeln('| # | Step | Status | Conclusion | Duration |');
      buf.writeln('| ---: | --- | --- | --- | ---: |');
      for (final step in job.steps) {
        buf.writeln(
          '| ${step.number} '
          '| ${_mdEscape(step.name)} '
          '| `${step.status}` '
          '| `${step.conclusion ?? 'none'}` '
          '| ${formatDurationSeconds(step.durationSeconds)} |',
        );
      }
    }
  }

  if (report.failureTails.isNotEmpty) {
    buf.writeln();
    buf.writeln('## Failing Step Error Tails');
    for (final tail in report.failureTails) {
      buf.writeln();
      buf.writeln(
        '### ${_mdEscape(tail.jobName)} / ${_mdEscape(tail.stepName)} '
        '(last ${tail.lines.length} of ${tail.totalLines} lines, ${tail.truncatedLines} trimmed)',
      );
      buf.writeln('```text');
      for (final line in tail.lines) {
        buf.writeln(line);
      }
      buf.writeln('```');
    }
  }

  if (report.notes.isNotEmpty) {
    buf.writeln();
    buf.writeln('## Notes');
    for (final note in report.notes) {
      buf.writeln('- $note');
    }
  }

  return buf.toString().trimRight();
}

/// Formats seconds into a compact human-readable duration (e.g., `15m 02s`).
String formatDurationSeconds(int? seconds) {
  if (seconds == null) {
    return 'n/a';
  }
  if (seconds < 0) {
    return '0s';
  }
  final hours = seconds ~/ 3600;
  final minutes = (seconds % 3600) ~/ 60;
  final secs = seconds % 60;
  if (hours > 0) {
    return '${hours}h ${minutes.toString().padLeft(2, '0')}m ${secs.toString().padLeft(2, '0')}s';
  }
  if (minutes > 0) {
    return '${minutes}m ${secs.toString().padLeft(2, '0')}s';
  }
  return '${secs}s';
}

/// Extracts `owner/repo` from a GitHub HTTPS or SSH remote URL.
String? parseGitHubRepoFromRemoteUrl(String remoteUrl) {
  final trimmed = remoteUrl.trim();
  final match = RegExp(
    r'(?:github\.com[:/])([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+?)(?:\.git)?$',
  ).firstMatch(trimmed);
  return match?.group(1);
}

Future<String?> detectRepoFromGitOrigin() async {
  try {
    final result = await Process.run(
      'git',
      const <String>['remote', 'get-url', 'origin'],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    if (result.exitCode != 0) {
      return null;
    }
    return parseGitHubRepoFromRemoteUrl('${result.stdout}');
  } on ProcessException {
    return null;
  }
}

/// Parsed CLI options or help/error outcome.
final class CliParseResult {
  const CliParseResult({
    this.options,
    this.showHelp = false,
    this.error,
  });

  final CiProbeOptions? options;
  final bool showHelp;
  final String? error;
}

const String ciProbeUsage = '''
Usage: dart run tool/ci_run_probe.dart <run_id> [options]

Strictly read-only single-run GitHub Actions terminal-evidence probe.
Never triggers, cancels, or reruns any workflow.

Options:
  --run-id <id>                Workflow run ID (alternative to positional <run_id>)
  --repo <owner/repo>          GitHub repository (default: inferred from git origin)
  --format <both|markdown|json>
                               Output format (default: both)
  --wait                       Bounded read-only wait until run completes
  --poll-interval-seconds <n>  Wait poll interval in seconds (default: 30, min: 5)
  --max-wait-seconds <n>       Maximum wait time in seconds (default: 1800, max: 7200)
  --tail-lines <n>             Max error tail lines per failing step (default: 100)
  --max-retries <n>            Transient-EOF retry limit (default: 3, max: 5)
  --no-logs                    Skip fetching failed-step logs
  -h, --help                   Show this help message
''';

/// Parses CLI arguments cleanly without shell-quoting hazards.
CliParseResult parseProbeArgs(
  List<String> args, {
  String? defaultRepo,
}) {
  if (args.isEmpty) {
    return const CliParseResult(error: 'Missing required <run_id>.');
  }

  int? runId;
  String? repo = defaultRepo;
  var format = CiProbeOutputFormat.both;
  var wait = false;
  var pollIntervalSeconds = 30;
  var maxWaitSeconds = 1800;
  var tailLines = 100;
  var maxRetries = 3;
  var fetchLogs = true;

  var i = 0;
  while (i < args.length) {
    final arg = args[i];
    if (arg == '-h' || arg == '--help') {
      return const CliParseResult(showHelp: true);
    }
    if (arg == '--wait') {
      wait = true;
      i += 1;
      continue;
    }
    if (arg == '--no-logs') {
      fetchLogs = false;
      i += 1;
      continue;
    }
    if (arg == '--run-id') {
      if (i + 1 >= args.length) {
        return const CliParseResult(error: 'Missing value for --run-id.');
      }
      final parsed = int.tryParse(args[i + 1]);
      if (parsed == null || parsed <= 0) {
        return CliParseResult(error: 'Invalid --run-id: "${args[i + 1]}".');
      }
      runId = parsed;
      i += 2;
      continue;
    }
    if (arg == '--repo' || arg == '-R') {
      if (i + 1 >= args.length) {
        return CliParseResult(error: 'Missing value for $arg.');
      }
      repo = args[i + 1].trim();
      i += 2;
      continue;
    }
    if (arg == '--format') {
      if (i + 1 >= args.length) {
        return const CliParseResult(error: 'Missing value for --format.');
      }
      switch (args[i + 1].toLowerCase()) {
        case 'both':
          format = CiProbeOutputFormat.both;
        case 'markdown':
        case 'md':
          format = CiProbeOutputFormat.markdown;
        case 'json':
          format = CiProbeOutputFormat.json;
        default:
          return CliParseResult(
            error: 'Invalid --format "${args[i + 1]}" (expected both|markdown|json).',
          );
      }
      i += 2;
      continue;
    }
    if (arg == '--poll-interval-seconds') {
      if (i + 1 >= args.length) {
        return const CliParseResult(
          error: 'Missing value for --poll-interval-seconds.',
        );
      }
      final parsed = int.tryParse(args[i + 1]);
      if (parsed == null || parsed < 5 || parsed > 600) {
        return CliParseResult(
          error: 'Invalid --poll-interval-seconds "${args[i + 1]}" (5..600).',
        );
      }
      pollIntervalSeconds = parsed;
      i += 2;
      continue;
    }
    if (arg == '--max-wait-seconds') {
      if (i + 1 >= args.length) {
        return const CliParseResult(
          error: 'Missing value for --max-wait-seconds.',
        );
      }
      final parsed = int.tryParse(args[i + 1]);
      if (parsed == null || parsed < 1 || parsed > 7200) {
        return CliParseResult(
          error: 'Invalid --max-wait-seconds "${args[i + 1]}" (1..7200).',
        );
      }
      maxWaitSeconds = parsed;
      i += 2;
      continue;
    }
    if (arg == '--tail-lines') {
      if (i + 1 >= args.length) {
        return const CliParseResult(error: 'Missing value for --tail-lines.');
      }
      final parsed = int.tryParse(args[i + 1]);
      if (parsed == null || parsed < 1 || parsed > 500) {
        return CliParseResult(
          error: 'Invalid --tail-lines "${args[i + 1]}" (1..500).',
        );
      }
      tailLines = parsed;
      i += 2;
      continue;
    }
    if (arg == '--max-retries') {
      if (i + 1 >= args.length) {
        return const CliParseResult(error: 'Missing value for --max-retries.');
      }
      final parsed = int.tryParse(args[i + 1]);
      if (parsed == null || parsed < 0 || parsed > 5) {
        return CliParseResult(
          error: 'Invalid --max-retries "${args[i + 1]}" (0..5).',
        );
      }
      maxRetries = parsed;
      i += 2;
      continue;
    }
    if (arg.startsWith('-')) {
      return CliParseResult(error: 'Unknown option "$arg".');
    }

    if (runId != null) {
      return CliParseResult(error: 'Unexpected extra positional argument "$arg".');
    }
    final parsed = int.tryParse(arg);
    if (parsed == null || parsed <= 0) {
      return CliParseResult(error: 'Invalid run_id "$arg" (expected positive integer).');
    }
    runId = parsed;
    i += 1;
  }

  if (runId == null) {
    return const CliParseResult(error: 'Missing required <run_id>.');
  }
  if (repo == null ||
      !RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(repo)) {
    return const CliParseResult(
      error: 'Repository could not be inferred; pass --repo <owner/repo>.',
    );
  }

  return CliParseResult(
    options: CiProbeOptions(
      runId: runId,
      repo: repo,
      format: format,
      wait: wait,
      pollInterval: Duration(seconds: pollIntervalSeconds),
      maxWait: Duration(seconds: maxWaitSeconds),
      tailLines: tailLines,
      maxRetries: maxRetries,
      fetchLogs: fetchLogs,
    ),
  );
}

/// Runs the probe CLI with injectable sinks and process runner for tests.
Future<int> runCiProbeCli(
  List<String> args, {
  StringSink? out,
  StringSink? err,
  GhProcessRunner? ghRunner,
  ProbeDelayFn? delay,
  ProbeNowFn? now,
  String? defaultRepo,
}) async {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;

  final needsRepoLookup = !args.contains('--repo') &&
      !args.contains('-R') &&
      !args.contains('--help') &&
      !args.contains('-h') &&
      defaultRepo == null;
  final inferredRepo = needsRepoLookup ? await detectRepoFromGitOrigin() : defaultRepo;

  final parsed = parseProbeArgs(args, defaultRepo: inferredRepo);
  if (parsed.showHelp) {
    stdoutSink.writeln(ciProbeUsage.trimRight());
    return 0;
  }
  if (parsed.error != null || parsed.options == null) {
    stderrSink.writeln('Error: ${parsed.error}');
    stderrSink.writeln(ciProbeUsage.trimRight());
    return 2;
  }

  final options = parsed.options!;
  final client = GhReadOnlyClient(
    runner: ghRunner,
    delay: delay,
    maxRetries: options.maxRetries,
  );
  final probe = CiRunProbe(
    client: client,
    delay: delay,
    now: now,
  );

  try {
    final report = await probe.probe(options);
    const jsonEncoder = JsonEncoder.withIndent('  ');
    final jsonText = jsonEncoder.convert(report.toJson());

    switch (options.format) {
      case CiProbeOutputFormat.json:
        stdoutSink.writeln(jsonText);
      case CiProbeOutputFormat.markdown:
        stdoutSink.writeln(formatMarkdownSummary(report));
      case CiProbeOutputFormat.both:
        stdoutSink.writeln(formatMarkdownSummary(report));
        stdoutSink.writeln();
        stdoutSink.writeln('## Structured JSON');
        stdoutSink.writeln('```json');
        stdoutSink.writeln(jsonText);
        stdoutSink.writeln('```');
    }
    return 0;
  } on UnsafeGhCommandException catch (e) {
    stderrSink.writeln('Blocked unsafe gh command: ${sanitizeAndRedact(e.toString())}');
    return 1;
  } on GhProbeException catch (e) {
    stderrSink.writeln('Probe failed: ${sanitizeAndRedact(e.toString())}');
    return 1;
  }
}

String _mdEscape(String value) => value.replaceAll('|', r'\|').replaceAll('\n', ' ');

Map<String, Object?> _toStringKeyMap(Map<Object?, Object?> raw) {
  final result = <String, Object?>{};
  for (final entry in raw.entries) {
    result['${entry.key}'] = entry.value;
  }
  return result;
}

List<Map<String, Object?>> _asMapList(Object? value) {
  if (value is! List<Object?>) {
    return const <Map<String, Object?>>[];
  }
  return value.whereType<Map<Object?, Object?>>().map(_toStringKeyMap).toList();
}

List<String> _asStringList(Object? value) {
  if (value is! List<Object?>) {
    return const <String>[];
  }
  return value.whereType<String>().toList();
}

String? _asString(Object? value) => value is String ? value : null;

int? _asInt(Object? value) {
  if (value is int) {
    return value;
  }
  if (value is num) {
    return value.toInt();
  }
  if (value is String) {
    return int.tryParse(value);
  }
  return null;
}

DateTime? _parseDateTime(Object? value) {
  if (value is! String || value.trim().isEmpty) {
    return null;
  }
  return DateTime.tryParse(value)?.toUtc();
}

int? _diffSeconds(DateTime? start, DateTime? end) {
  if (start == null || end == null) {
    return null;
  }
  final diff = end.difference(start).inSeconds;
  return diff < 0 ? 0 : diff;
}

Future<void> main(List<String> args) async {
  exitCode = await runCiProbeCli(args);
}
