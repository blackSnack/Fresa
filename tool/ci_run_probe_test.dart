import 'dart:convert';

import 'package:test/test.dart';

import 'ci_run_probe.dart';

/// Replay fixture modeled on blackSnack/Fresa Run 52374926752
/// (hosted macOS runner acquisition cancellation: runner_name == "", steps == []).
Map<String, Object?> _fixtureHostedRunnerAcquireRun() => <String, Object?>{
      'id': 52374926752,
      'name': 'CI',
      'head_branch': 'blackSnack/fresa-131-clip-save-failure',
      'head_sha': '06a10b35ba80bcdbc24350fd0a8395e72fcb8965',
      'event': 'pull_request',
      'status': 'completed',
      'conclusion': 'failure',
      'run_attempt': 1,
      'html_url': 'https://github.com/blackSnack/Fresa/actions/runs/52374926752',
      'created_at': '2026-12-28T20:04:08Z',
      'run_started_at': '2026-12-28T20:04:08Z',
      'updated_at': '2026-12-28T20:36:05Z',
    };

Map<String, Object?> _fixtureHostedRunnerAcquireJobs() => <String, Object?>{
      'total_count': 4,
      'jobs': <Map<String, Object?>>[
        <String, Object?>{
          'id': 162000402432,
          'name': 'verify',
          'status': 'completed',
          'conclusion': 'success',
          'runner_name': 'GitHub Actions 1000007894',
          'labels': <String>['windows-latest'],
          'created_at': '2026-12-28T20:04:08Z',
          'started_at': '2026-12-28T20:04:11Z',
          'completed_at': '2026-12-28T20:21:02Z',
          'steps': <Map<String, Object?>>[
            <String, Object?>{
              'number': 1,
              'name': 'Set up job',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-28T20:04:12Z',
              'completed_at': '2026-12-28T20:04:15Z',
            },
            <String, Object?>{
              'number': 2,
              'name': 'Unit & widget tests',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-28T20:05:00Z',
              'completed_at': '2026-12-28T20:21:00Z',
            },
          ],
        },
        <String, Object?>{
          'id': 162000402929,
          'name': 'verify-backend',
          'status': 'completed',
          'conclusion': 'success',
          'runner_name': 'GitHub Actions 1000007895',
          'labels': <String>['ubuntu-latest'],
          'created_at': '2026-12-28T20:04:08Z',
          'started_at': '2026-12-28T20:04:16Z',
          'completed_at': '2026-12-28T20:04:38Z',
          'steps': <Map<String, Object?>>[
            <String, Object?>{
              'number': 1,
              'name': 'Run gateway tests',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-28T20:04:35Z',
              'completed_at': '2026-12-28T20:04:36Z',
            },
          ],
        },
        <String, Object?>{
          'id': 162010645109,
          'name': 'build-ios',
          'status': 'completed',
          'conclusion': 'cancelled',
          'runner_id': 0,
          'runner_name': '',
          'labels': <String>['macos-15-intel'],
          'created_at': '2026-12-28T20:21:02Z',
          'started_at': '2026-12-28T20:21:02Z',
          'completed_at': '2026-12-28T20:36:04Z',
          'steps': <Map<String, Object?>>[],
        },
        <String, Object?>{
          'id': 162010645148,
          'name': 'build-windows',
          'status': 'completed',
          'conclusion': 'success',
          'runner_name': 'GitHub Actions 1000007896',
          'labels': <String>['windows-latest'],
          'created_at': '2026-12-28T20:21:02Z',
          'started_at': '2026-12-28T20:21:05Z',
          'completed_at': '2026-12-28T20:26:30Z',
          'steps': <Map<String, Object?>>[
            <String, Object?>{
              'number': 1,
              'name': 'Build Windows release',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-28T20:23:15Z',
              'completed_at': '2026-12-28T20:26:19Z',
            },
          ],
        },
      ],
    };

List<Map<String, Object?>> _fixtureHostedRunnerAnnotations() =>
    <Map<String, Object?>>[
      <String, Object?>{
        'path': '.github',
        'start_line': 1,
        'annotation_level': 'failure',
        'title': '',
        'message':
            'The job was not acquired by Runner of type hosted even after multiple attempts',
      },
    ];

/// Fixture modeled on a fully green run (e.g., Run 52503477774).
Map<String, Object?> _fixturePassRun() => <String, Object?>{
      'id': 52503477774,
      'name': 'CI',
      'head_branch': 'blackSnack/fresa-ci-optimization-20261229',
      'head_sha': '94e2845d21e930947c59cfbff9a068a744f0a66b',
      'event': 'pull_request',
      'status': 'completed',
      'conclusion': 'success',
      'run_attempt': 1,
      'html_url': 'https://github.com/blackSnack/Fresa/actions/runs/52503477774',
      'created_at': '2026-12-29T10:43:00Z',
      'run_started_at': '2026-12-29T10:43:00Z',
      'updated_at': '2026-12-29T11:18:10Z',
    };

Map<String, Object?> _fixturePassJobs() => <String, Object?>{
      'total_count': 2,
      'jobs': <Map<String, Object?>>[
        <String, Object?>{
          'id': 162431417939,
          'name': 'build-windows',
          'status': 'completed',
          'conclusion': 'success',
          'runner_name': 'GitHub Actions 1000007951',
          'labels': <String>['windows-latest'],
          'created_at': '2026-12-29T10:43:45Z',
          'started_at': '2026-12-29T10:43:50Z',
          'completed_at': '2026-12-29T10:48:11Z',
          'steps': <Map<String, Object?>>[
            <String, Object?>{
              'number': 1,
              'name': 'Bootstrap workspace',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-29T10:45:00Z',
              'completed_at': '2026-12-29T10:45:04Z',
            },
            <String, Object?>{
              'number': 2,
              'name': 'Build Windows release',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-29T10:45:04Z',
              'completed_at': '2026-12-29T10:48:02Z',
            },
          ],
        },
        <String, Object?>{
          'id': 162431417971,
          'name': 'build-ios',
          'status': 'completed',
          'conclusion': 'success',
          'runner_name': 'GitHub Actions 1000007950',
          'labels': <String>['macos-15-intel'],
          'created_at': '2026-12-29T10:43:45Z',
          'started_at': '2026-12-29T10:43:50Z',
          'completed_at': '2026-12-29T11:18:09Z',
          'steps': <Map<String, Object?>>[
            <String, Object?>{
              'number': 1,
              'name': 'Build iOS release (no codesign)',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-29T10:46:22Z',
              'completed_at': '2026-12-29T11:06:09Z',
            },
          ],
        },
      ],
    };

/// Fixture modeled on a real product failure run (e.g., Run 52495915651).
Map<String, Object?> _fixtureFailRun() => <String, Object?>{
      'id': 52495915651,
      'name': 'CI',
      'head_branch': 'blackSnack/fresa-131-clip-save-failure',
      'head_sha': '013cf83734549e45d2ee928f940ba29d03ea465f',
      'event': 'pull_request',
      'status': 'completed',
      'conclusion': 'failure',
      'run_attempt': 1,
      'html_url': 'https://github.com/blackSnack/Fresa/actions/runs/52495915651',
      'created_at': '2026-12-29T09:56:54Z',
      'run_started_at': '2026-12-29T09:56:54Z',
      'updated_at': '2026-12-29T11:02:45Z',
    };

Map<String, Object?> _fixtureFailJobs() => <String, Object?>{
      'total_count': 2,
      'jobs': <Map<String, Object?>>[
        <String, Object?>{
          'id': 162405420458,
          'name': 'verify',
          'status': 'completed',
          'conclusion': 'success',
          'runner_name': 'GitHub Actions 1000007944',
          'labels': <String>['windows-latest'],
          'created_at': '2026-12-29T09:56:54Z',
          'started_at': '2026-12-29T09:56:58Z',
          'completed_at': '2026-12-29T10:11:45Z',
          'steps': <Map<String, Object?>>[
            <String, Object?>{
              'number': 1,
              'name': 'Unit & widget tests',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-29T09:58:00Z',
              'completed_at': '2026-12-29T10:11:40Z',
            },
          ],
        },
        <String, Object?>{
          'id': 162413562085,
          'name': 'build-ios',
          'status': 'completed',
          'conclusion': 'failure',
          'runner_name': 'GitHub Actions 1000007947',
          'labels': <String>['macos-15-intel'],
          'created_at': '2026-12-29T10:11:45Z',
          'started_at': '2026-12-29T10:11:48Z',
          'completed_at': '2026-12-29T11:02:44Z',
          'steps': <Map<String, Object?>>[
            <String, Object?>{
              'number': 1,
              'name': 'Build iOS release (no codesign)',
              'status': 'completed',
              'conclusion': 'success',
              'started_at': '2026-12-29T10:14:35Z',
              'completed_at': '2026-12-29T10:29:26Z',
            },
            <String, Object?>{
              'number': 2,
              'name': 'Run iOS Simulator real-runtime',
              'status': 'completed',
              'conclusion': 'failure',
              'started_at': '2026-12-29T10:37:09Z',
              'completed_at': '2026-12-29T11:02:22Z',
            },
          ],
        },
      ],
    };

void main() {
  group('ReadOnlyGhCommandGuard', () {
    test('permits only strict read-only GET API calls and --log-failed view', () {
      expect(
        () => ReadOnlyGhCommandGuard.validate(
          const <String>['api', 'repos/blackSnack/Fresa/actions/runs/52503477774'],
        ),
        returnsNormally,
      );
      expect(
        () => ReadOnlyGhCommandGuard.validate(
          const <String>[
            'api',
            'repos/blackSnack/Fresa/actions/runs/52503477774/jobs?per_page=100&page=1',
          ],
        ),
        returnsNormally,
      );
      expect(
        () => ReadOnlyGhCommandGuard.validate(
          const <String>[
            'api',
            'repos/blackSnack/Fresa/check-runs/162010645109/annotations?per_page=50',
          ],
        ),
        returnsNormally,
      );
      expect(
        () => ReadOnlyGhCommandGuard.validate(
          const <String>[
            'run',
            'view',
            '52495915651',
            '--repo',
            'blackSnack/Fresa',
            '--log-failed',
          ],
        ),
        returnsNormally,
      );
    });

    test('blocks all write/mutating gh subcommands and non-GET API calls', () {
      final forbiddenCommands = <List<String>>[
        const <String>[],
        const <String>['run', 'rerun', '52374926752'],
        const <String>['run', 'rerun', '52374926752', '--failed'],
        const <String>['run', 'cancel', '52374926752'],
        const <String>['run', 'delete', '52374926752'],
        const <String>['run', 'watch', '52374926752'],
        const <String>['workflow', 'run', 'ci.yml'],
        const <String>['api', '-X', 'POST', 'repos/blackSnack/Fresa/actions/runs/52374926752/rerun'],
        const <String>['api', '--method', 'POST', 'repos/blackSnack/Fresa/actions/runs/52374926752/cancel'],
        const <String>['api', '--method=DELETE', 'repos/blackSnack/Fresa/actions/runs/52374926752'],
        const <String>['api', '-f', 'ref=master', 'repos/blackSnack/Fresa/actions/workflows/ci.yml/dispatches'],
        const <String>['api', '--raw-field', 'a=b', 'repos/blackSnack/Fresa/actions/runs/52374926752'],
        const <String>['api', '--input', 'payload.json', 'repos/blackSnack/Fresa/actions/runs/52374926752'],
        const <String>['api', 'repos/blackSnack/Fresa/actions/runs/52374926752/rerun-failed-jobs'],
        const <String>['api', 'repos/blackSnack/Fresa/pulls/305/merge'],
        const <String>['pr', 'merge', '305'],
      ];

      for (final args in forbiddenCommands) {
        expect(
          () => ReadOnlyGhCommandGuard.validate(args),
          throwsA(isA<UnsafeGhCommandException>()),
          reason: 'Command $args must be blocked by ReadOnlyGhCommandGuard',
        );
      }
    });
  });

  group('4-value verdict classifier', () {
    test('classifies fully green run as PASS with accurate timing metrics', () {
      final report = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: _fixturePassRun(),
        jobPayloads: (_fixturePassJobs()['jobs']! as List<Object?>)
            .cast<Map<String, Object?>>(),
      );

      expect(report.verdict, CiProbeVerdict.pass);
      expect(report.verdictReason, 'all_jobs_passed');
      expect(report.runId, 52503477774);
      expect(report.headSha, '94e2845d21e930947c59cfbff9a068a744f0a66b');
      expect(report.event, 'pull_request');
      // 10:43:00Z -> 11:18:09Z = 2109s
      expect(report.wallClockSeconds, 2109);
      expect(report.jobs, hasLength(2));
      expect(report.jobs[0].verdict, CiProbeVerdict.pass);
      expect(report.jobs[0].upstreamWaitSeconds, 45);
      expect(report.jobs[0].queueWaitSeconds, 5);
      expect(report.jobs[0].executionSeconds, 261);
      expect(report.jobs[0].steps[1].durationSeconds, 178);
      expect(report.failureTails, isEmpty);
    });

    test('classifies Run 52374926752 hosted-runner acquire failure as ENV_BLOCKED (not FAIL)', () {
      final report = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: _fixtureHostedRunnerAcquireRun(),
        jobPayloads: (_fixtureHostedRunnerAcquireJobs()['jobs']! as List<Object?>)
            .cast<Map<String, Object?>>(),
        annotationsByJobId: <int, List<Map<String, Object?>>>{
          162010645109: _fixtureHostedRunnerAnnotations(),
        },
      );

      expect(report.verdict, CiProbeVerdict.envBlocked);
      expect(report.verdictReason, 'env_blocked_jobs:build-ios');
      expect(report.conclusion, 'failure');

      final iosJob = report.jobs.firstWhere((j) => j.name == 'build-ios');
      expect(iosJob.verdict, CiProbeVerdict.envBlocked);
      expect(iosJob.verdictReason, 'hosted_runner_not_acquired');
      expect(iosJob.runnerName, isEmpty);
      expect(iosJob.steps, isEmpty);
      // 20:04:08Z -> 20:21:02Z = 1014s upstream wait
      expect(iosJob.upstreamWaitSeconds, 1014);
      // 20:21:02Z -> 20:36:04Z = 902s waiting for hosted runner
      expect(iosJob.queueWaitSeconds, 902);
      expect(iosJob.executionSeconds, 0);
      expect(iosJob.annotations.single.message, contains('not acquired by Runner'));
    });

    test('classifies product step failure as FAIL', () {
      final report = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: _fixtureFailRun(),
        jobPayloads: (_fixtureFailJobs()['jobs']! as List<Object?>)
            .cast<Map<String, Object?>>(),
        rawFailedLogs: 'build-ios\tRun iOS Simulator real-runtime\t##[error]timed out after 25 minutes\n',
      );

      expect(report.verdict, CiProbeVerdict.fail);
      expect(report.verdictReason, 'failing_jobs:build-ios');
      expect(report.jobs[0].verdict, CiProbeVerdict.pass);
      expect(report.jobs[1].verdict, CiProbeVerdict.fail);
      expect(report.failureTails, hasLength(1));
      expect(report.failureTails.single.jobName, 'build-ios');
      expect(report.failureTails.single.stepName, 'Run iOS Simulator real-runtime');
    });

    test('FAIL takes precedence over ENV_BLOCKED when both exist in the same run', () {
      final jobs = <Map<String, Object?>>[
        ...(_fixtureFailJobs()['jobs']! as List<Object?>).cast<Map<String, Object?>>(),
        <String, Object?>{
          'id': 999,
          'name': 'build-macos',
          'status': 'completed',
          'conclusion': 'cancelled',
          'runner_name': '',
          'labels': <String>['macos-15-intel'],
          'created_at': '2026-12-29T10:11:45Z',
          'started_at': '2026-12-29T10:11:45Z',
          'completed_at': '2026-12-29T10:26:45Z',
          'steps': <Map<String, Object?>>[],
        },
      ];

      final report = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: _fixtureFailRun(),
        jobPayloads: jobs,
      );

      expect(report.verdict, CiProbeVerdict.fail);
      expect(report.jobs.last.verdict, CiProbeVerdict.envBlocked);
    });

    test('classifies in-progress, all-skipped, and mid-run cancelled runs as NOT_RUN', () {
      // 1. In-progress run
      final inProgressReport = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: <String, Object?>{
          'id': 1001,
          'name': 'CI',
          'head_branch': 'feat/test',
          'head_sha': 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          'event': 'pull_request',
          'status': 'in_progress',
          'conclusion': null,
          'created_at': '2026-12-29T11:00:00Z',
          'run_started_at': '2026-12-29T11:00:00Z',
          'updated_at': '2026-12-29T11:05:00Z',
        },
        jobPayloads: <Map<String, Object?>>[
          <String, Object?>{
            'id': 2001,
            'name': 'verify',
            'status': 'in_progress',
            'conclusion': null,
            'runner_name': 'GitHub Actions 1',
            'created_at': '2026-12-29T11:00:00Z',
            'started_at': '2026-12-29T11:00:05Z',
            'steps': <Map<String, Object?>>[],
          },
        ],
      );
      expect(inProgressReport.verdict, CiProbeVerdict.notRun);
      expect(inProgressReport.jobs.single.verdict, CiProbeVerdict.notRun);

      // 2. All-skipped run
      final allSkippedReport = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: <String, Object?>{
          'id': 1002,
          'name': 'CI',
          'head_branch': 'docs/only',
          'head_sha': 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
          'event': 'pull_request',
          'status': 'completed',
          'conclusion': 'skipped',
          'created_at': '2026-12-29T11:00:00Z',
          'run_started_at': '2026-12-29T11:00:00Z',
          'updated_at': '2026-12-29T11:00:02Z',
        },
        jobPayloads: <Map<String, Object?>>[
          <String, Object?>{
            'id': 2002,
            'name': 'verify',
            'status': 'completed',
            'conclusion': 'skipped',
            'runner_name': '',
            'created_at': '2026-12-29T11:00:00Z',
            'started_at': '2026-12-29T11:00:00Z',
            'completed_at': '2026-12-29T11:00:01Z',
            'steps': <Map<String, Object?>>[],
          },
        ],
      );
      expect(allSkippedReport.verdict, CiProbeVerdict.notRun);
      expect(allSkippedReport.jobs.single.verdict, CiProbeVerdict.notRun);

      // 3. Concurrency-cancelled run after runner acquired and started executing
      final cancelledReport = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: <String, Object?>{
          'id': 1003,
          'name': 'CI',
          'head_branch': 'feat/superseded',
          'head_sha': 'cccccccccccccccccccccccccccccccccccccccc',
          'event': 'pull_request',
          'status': 'completed',
          'conclusion': 'cancelled',
          'created_at': '2026-12-29T11:00:00Z',
          'run_started_at': '2026-12-29T11:00:00Z',
          'updated_at': '2026-12-29T11:01:00Z',
        },
        jobPayloads: <Map<String, Object?>>[
          <String, Object?>{
            'id': 2003,
            'name': 'verify',
            'status': 'completed',
            'conclusion': 'cancelled',
            'runner_name': 'GitHub Actions 2',
            'created_at': '2026-12-29T11:00:00Z',
            'started_at': '2026-12-29T11:00:03Z',
            'completed_at': '2026-12-29T11:01:00Z',
            'steps': <Map<String, Object?>>[
              <String, Object?>{
                'number': 1,
                'name': 'Run actions/checkout@v4',
                'status': 'completed',
                'conclusion': 'success',
                'started_at': '2026-12-29T11:00:04Z',
                'completed_at': '2026-12-29T11:00:10Z',
              },
              <String, Object?>{
                'number': 2,
                'name': 'Unit & widget tests',
                'status': 'completed',
                'conclusion': 'cancelled',
                'started_at': '2026-12-29T11:00:10Z',
                'completed_at': '2026-12-29T11:01:00Z',
              },
            ],
          },
        ],
      );
      expect(cancelledReport.verdict, CiProbeVerdict.notRun);
      expect(cancelledReport.jobs.single.verdict, CiProbeVerdict.notRun);
      expect(cancelledReport.jobs.single.verdictReason, 'job_cancelled');

      // 4. User/concurrency-cancelled run with downstream dependent jobs that
      //    never queued (modeled on Run 52512304270): must be NOT_RUN, not ENV_BLOCKED.
      final downstreamCancelledReport = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: <String, Object?>{
          'id': 52512304270,
          'name': 'CI',
          'head_branch': 'blackSnack/fresa-131-clip-save-failure',
          'head_sha': '19931d0211b3dab745233aff124c718421ff0bf4',
          'event': 'pull_request',
          'status': 'completed',
          'conclusion': 'cancelled',
          'created_at': '2026-12-29T11:37:08Z',
          'run_started_at': '2026-12-29T11:37:08Z',
          'updated_at': '2026-12-29T11:39:18Z',
        },
        jobPayloads: <Map<String, Object?>>[
          <String, Object?>{
            'id': 3001,
            'name': 'verify',
            'status': 'completed',
            'conclusion': 'cancelled',
            'runner_name': 'GitHub Actions 1000007958',
            'created_at': '2026-12-29T11:37:09Z',
            'started_at': '2026-12-29T11:37:12Z',
            'completed_at': '2026-12-29T11:39:18Z',
            'steps': <Map<String, Object?>>[
              <String, Object?>{
                'number': 1,
                'name': 'Run actions/checkout@v4',
                'status': 'completed',
                'conclusion': 'success',
                'started_at': '2026-12-29T11:37:13Z',
                'completed_at': '2026-12-29T11:37:34Z',
              },
            ],
          },
          <String, Object?>{
            'id': 3002,
            'name': 'build-ios',
            'status': 'completed',
            'conclusion': 'cancelled',
            'runner_name': '',
            'created_at': '2026-12-29T11:39:18Z',
            'started_at': '2026-12-29T11:39:18Z',
            'completed_at': '2026-12-29T11:39:18Z',
            'steps': <Map<String, Object?>>[],
          },
        ],
      );
      expect(downstreamCancelledReport.verdict, CiProbeVerdict.notRun);
      expect(downstreamCancelledReport.jobs[0].verdict, CiProbeVerdict.notRun);
      expect(downstreamCancelledReport.jobs[1].verdict, CiProbeVerdict.notRun);
      expect(
        downstreamCancelledReport.jobs[1].verdictReason,
        'run_cancelled_before_start',
      );
    });

    test('keeps overall PASS when required jobs pass and optional job is skipped', () {
      final report = buildRunReportFromPayloads(
        repo: 'blackSnack/Fresa',
        runPayload: _fixturePassRun(),
        jobPayloads: <Map<String, Object?>>[
          ...(_fixturePassJobs()['jobs']! as List<Object?>).cast<Map<String, Object?>>(),
          <String, Object?>{
            'id': 3001,
            'name': 'optional-release',
            'status': 'completed',
            'conclusion': 'skipped',
            'runner_name': '',
            'created_at': '2026-12-29T11:18:09Z',
            'started_at': '2026-12-29T11:18:09Z',
            'completed_at': '2026-12-29T11:18:09Z',
            'steps': <Map<String, Object?>>[],
          },
        ],
      );

      expect(report.verdict, CiProbeVerdict.pass);
      expect(report.jobs.last.verdict, CiProbeVerdict.notRun);
    });
  });

  group('Error-tail truncation and secret redaction', () {
    test('trims failing step logs to the requested tail line count and strips ANSI', () {
      final buf = StringBuffer();
      for (var i = 1; i <= 240; i++) {
        buf.writeln(
          'build-ios\tRun E2E\t\x1B[31m2026-12-29T10:00:${(i % 60).toString().padLeft(2, '0')}Z line $i\x1B[0m',
        );
      }
      buf.writeln('verify\tAnalyze\tline A');
      buf.writeln('verify\tAnalyze\tline B');

      final tails = parseFailedStepLogs(buf.toString(), maxTailLines: 80);
      expect(tails, hasLength(2));

      final iosTail = tails[0];
      expect(iosTail.jobName, 'build-ios');
      expect(iosTail.stepName, 'Run E2E');
      expect(iosTail.totalLines, 240);
      expect(iosTail.truncatedLines, 160);
      expect(iosTail.lines, hasLength(80));
      expect(iosTail.lines.first, contains('line 161'));
      expect(iosTail.lines.last, contains('line 240'));
      expect(iosTail.lines.any((l) => l.contains('\x1B')), isFalse);

      final verifyTail = tails[1];
      expect(verifyTail.totalLines, 2);
      expect(verifyTail.truncatedLines, 0);
      expect(verifyTail.lines, <String>['line A', 'line B']);
    });

    test('redacts tokens, bearer headers, and credentials from logs and errors', () {
      const leaky = '''
verify\tTests\tAuthorization: Bearer super_secret_token_value_123456
verify\tTests\tGH_TOKEN=ghp_1234567890abcdefghij1234567890abcd
verify\tTests\tpat=github_pat_11ABCDEFGH0123456789_abcdefghijklmnop
verify\tTests\turl=https://user:topsecret@example.com/repo.git
verify\tTests\tapi_key=sk_live_999999999999
''';
      final tails = parseFailedStepLogs(leaky, maxTailLines: 50);
      final joined = tails.single.lines.join('\n');

      expect(joined, isNot(contains('super_secret_token_value_123456')));
      expect(joined, isNot(contains('ghp_1234567890abcdefghij1234567890abcd')));
      expect(joined, isNot(contains('github_pat_11ABCDEFGH0123456789_abcdefghijklmnop')));
      expect(joined, isNot(contains('user:topsecret')));
      expect(joined, isNot(contains('sk_live_999999999999')));
      expect(joined, contains('[REDACTED'));
    });

    test('caps overly long individual log lines', () {
      final huge = 'verify\tTest\t${'X' * 1200}\n';
      final tails = parseFailedStepLogs(huge, maxTailLines: 20, maxLineLength: 100);
      expect(tails.single.lines.single.length, lessThan(130));
      expect(tails.single.lines.single, endsWith('... [line trimmed]'));
    });
  });

  group('End-to-end offline CLI, retries, and zero-write verification', () {
    test('replays Run 52374926752 via CLI with exit 0, JSON+Markdown output, and zero write calls', () async {
      final recordedCommands = <List<String>>[];
      Future<GhCommandResult> fakeGh(List<String> args) async {
        recordedCommands.add(List<String>.of(args));
        if (args.length == 2 &&
            args[0] == 'api' &&
            args[1] == 'repos/blackSnack/Fresa/actions/runs/52374926752') {
          return GhCommandResult(
            exitCode: 0,
            stdout: jsonEncode(_fixtureHostedRunnerAcquireRun()),
            stderr: '',
          );
        }
        if (args.length == 2 &&
            args[0] == 'api' &&
            args[1] ==
                'repos/blackSnack/Fresa/actions/runs/52374926752/jobs?per_page=100&page=1') {
          return GhCommandResult(
            exitCode: 0,
            stdout: jsonEncode(_fixtureHostedRunnerAcquireJobs()),
            stderr: '',
          );
        }
        if (args.length == 2 &&
            args[0] == 'api' &&
            args[1] ==
                'repos/blackSnack/Fresa/check-runs/162010645109/annotations?per_page=50') {
          return GhCommandResult(
            exitCode: 0,
            stdout: jsonEncode(_fixtureHostedRunnerAnnotations()),
            stderr: '',
          );
        }
        return GhCommandResult(
          exitCode: 1,
          stdout: '',
          stderr: 'unexpected gh invocation: $args',
        );
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCiProbeCli(
        const <String>['52374926752', '--repo', 'blackSnack/Fresa'],
        out: out,
        err: err,
        ghRunner: fakeGh,
        delay: (_) async {},
      );

      expect(code, 0, reason: 'stderr: $err');
      expect(err.toString(), isEmpty);
      expect(out.toString(), contains('# CI Run Probe Summary: `ENV_BLOCKED`'));
      expect(out.toString(), contains('hosted_runner_not_acquired'));
      expect(out.toString(), contains('"verdict": "ENV_BLOCKED"'));

      // Verify exactly 3 read-only calls (run + jobs + 1 annotation for cancelled job)
      // and zero write/mutating subcommands.
      expect(recordedCommands, hasLength(3));
      for (final cmd in recordedCommands) {
        expect(() => ReadOnlyGhCommandGuard.validate(cmd), returnsNormally);
        expect(cmd.join(' ').toLowerCase(), isNot(contains('rerun')));
        expect(cmd.join(' ').toLowerCase(), isNot(contains('cancel')));
        expect(cmd.join(' ').toLowerCase(), isNot(contains('dispatch')));
      }
    });

    test('retries transient EOF errors up to maxRetries and succeeds', () async {
      var attempts = 0;
      final delays = <Duration>[];

      Future<GhCommandResult> flakyGh(List<String> args) async {
        if (args[1].endsWith('/runs/52503477774')) {
          attempts += 1;
          if (attempts <= 2) {
            return const GhCommandResult(
              exitCode: 1,
              stdout: '',
              stderr: 'Post/Get error: unexpected EOF',
            );
          }
          return GhCommandResult(
            exitCode: 0,
            stdout: jsonEncode(_fixturePassRun()),
            stderr: '',
          );
        }
        return GhCommandResult(
          exitCode: 0,
          stdout: jsonEncode(_fixturePassJobs()),
          stderr: '',
        );
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCiProbeCli(
        const <String>[
          '52503477774',
          '--repo',
          'blackSnack/Fresa',
          '--format',
          'json',
          '--max-retries',
          '3',
        ],
        out: out,
        err: err,
        ghRunner: flakyGh,
        delay: (d) async => delays.add(d),
      );

      expect(code, 0, reason: 'stderr: $err');
      expect(attempts, 3);
      expect(delays, <Duration>[
        const Duration(seconds: 1),
        const Duration(seconds: 2),
      ]);

      final decoded = jsonDecode(out.toString()) as Map<String, Object?>;
      expect(decoded['verdict'], 'PASS');
      final stats = decoded['probe_stats']! as Map<String, Object?>;
      expect(stats['retry_count'], 2);
    });

    test('does not retry permanent HTTP 404 errors', () async {
      var attempts = 0;
      Future<GhCommandResult> notFoundGh(List<String> args) async {
        attempts += 1;
        return const GhCommandResult(
          exitCode: 1,
          stdout: '',
          stderr: 'gh: Not Found (HTTP 404)',
        );
      }

      final out = StringBuffer();
      final err = StringBuffer();
      final code = await runCiProbeCli(
        const <String>['999999999', '--repo', 'blackSnack/Fresa', '--max-retries', '3'],
        out: out,
        err: err,
        ghRunner: notFoundGh,
        delay: (_) async {},
      );

      expect(code, 1);
      expect(attempts, 1);
      expect(err.toString(), contains('HTTP 404'));
    });

    test('bounded --wait stops on completion and caps wait duration when still running', () async {
      var pollCount = 0;
      var fakeClock = DateTime.utc(2026, 12, 29, 12, 0, 0);

      Future<GhCommandResult> completingGh(List<String> args) async {
        if (args[1].endsWith('/runs/52503477774')) {
          pollCount += 1;
          if (pollCount < 3) {
            return GhCommandResult(
              exitCode: 0,
              stdout: jsonEncode(<String, Object?>{
                ..._fixturePassRun(),
                'status': 'in_progress',
                'conclusion': null,
              }),
              stderr: '',
            );
          }
          return GhCommandResult(
            exitCode: 0,
            stdout: jsonEncode(_fixturePassRun()),
            stderr: '',
          );
        }
        return GhCommandResult(
          exitCode: 0,
          stdout: jsonEncode(_fixturePassJobs()),
          stderr: '',
        );
      }

      final out = StringBuffer();
      final code = await runCiProbeCli(
        const <String>[
          '52503477774',
          '--repo',
          'blackSnack/Fresa',
          '--format',
          'json',
          '--wait',
          '--poll-interval-seconds',
          '10',
          '--max-wait-seconds',
          '60',
        ],
        out: out,
        ghRunner: completingGh,
        now: () => fakeClock,
        delay: (d) async => fakeClock = fakeClock.add(d),
      );

      expect(code, 0);
      expect(pollCount, 3);
      final decoded = jsonDecode(out.toString()) as Map<String, Object?>;
      expect(decoded['verdict'], 'PASS');
      expect(decoded['wait_timed_out'], isFalse);

      // Now test timeout bound
      var timeoutClock = DateTime.utc(2026, 12, 29, 12, 0, 0);
      var timeoutPolls = 0;
      Future<GhCommandResult> neverCompletesGh(List<String> args) async {
        if (args[1].endsWith('/runs/52503477774')) {
          timeoutPolls += 1;
          return GhCommandResult(
            exitCode: 0,
            stdout: jsonEncode(<String, Object?>{
              ..._fixturePassRun(),
              'status': 'in_progress',
              'conclusion': null,
            }),
            stderr: '',
          );
        }
        return GhCommandResult(
          exitCode: 0,
          stdout: jsonEncode(<String, Object?>{'total_count': 0, 'jobs': <Object?>[]}),
          stderr: '',
        );
      }

      final out2 = StringBuffer();
      final code2 = await runCiProbeCli(
        const <String>[
          '52503477774',
          '--repo',
          'blackSnack/Fresa',
          '--format',
          'json',
          '--wait',
          '--poll-interval-seconds',
          '10',
          '--max-wait-seconds',
          '25',
        ],
        out: out2,
        ghRunner: neverCompletesGh,
        now: () => timeoutClock,
        delay: (d) async => timeoutClock = timeoutClock.add(d),
      );

      expect(code2, 0);
      expect(timeoutPolls, 4); // t=0, t=10, t=20, t=25 (stops at deadline)
      final decoded2 = jsonDecode(out2.toString()) as Map<String, Object?>;
      expect(decoded2['verdict'], 'NOT_RUN');
      expect(decoded2['wait_timed_out'], isTrue);
    });

    test('parses GitHub remote URLs and validates CLI arguments cleanly', () {
      expect(
        parseGitHubRepoFromRemoteUrl('https://github.com/blackSnack/Fresa.git'),
        'blackSnack/Fresa',
      );
      expect(
        parseGitHubRepoFromRemoteUrl('git@github.com:blackSnack/Fresa.git'),
        'blackSnack/Fresa',
      );
      expect(
        parseGitHubRepoFromRemoteUrl('https://github.com/blackSnack/Fresa'),
        'blackSnack/Fresa',
      );
      expect(parseGitHubRepoFromRemoteUrl('not-a-url'), isNull);

      expect(parseProbeArgs(const <String>['--help']).showHelp, isTrue);
      expect(parseProbeArgs(const <String>[]).error, isNotNull);
      expect(
        parseProbeArgs(const <String>['abc', '--repo', 'a/b']).error,
        isNotNull,
      );
      expect(
        parseProbeArgs(const <String>['123', '--repo', 'a/b', '--bogus']).error,
        isNotNull,
      );
    });
  });
}
