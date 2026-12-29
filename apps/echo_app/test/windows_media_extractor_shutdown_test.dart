import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String? _locateLibmpv() {
  for (final candidate in <String>[
    'build\\windows\\x64\\runner\\Release\\libmpv-2.dll',
    'build\\windows\\x64\\runner\\Debug\\libmpv-2.dll',
  ]) {
    if (File(candidate).existsSync()) return File(candidate).absolute.path;
  }
  return null;
}

String? _locateVcvars64() {
  if (!Platform.isWindows) return null;
  final pf86 = Platform.environment['ProgramFiles(x86)'] ??
      r'C:\Program Files (x86)';
  final vswhere = File(
    '$pf86\\Microsoft Visual Studio\\Installer\\vswhere.exe',
  );
  if (!vswhere.existsSync()) return null;
  final res = Process.runSync(vswhere.path, <String>[
    '-latest',
    '-products',
    '*',
    '-requires',
    'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
    '-property',
    'installationPath',
  ]);
  if (res.exitCode != 0) return null;
  final installDir = (res.stdout as String).trim();
  if (installDir.isEmpty) return null;
  final vcvars = File('$installDir\\VC\\Auxiliary\\Build\\vcvars64.bat');
  return vcvars.existsSync() ? vcvars.path : null;
}

String? _locatePosixCxx() {
  for (final compiler in <String>['g++', 'clang++']) {
    try {
      final res = Process.runSync(compiler, const <String>['--version']);
      if (res.exitCode == 0) return compiler;
    } catch (_) {}
  }
  return null;
}

Future<void> _deleteTempDirBestEffort(Directory dir) async {
  // Windows Defender / OS loader can briefly hold a handle on freshly exited
  // test .exe binaries (errno 32); retry with short backoff before giving up.
  for (var attempt = 0; attempt < 6; attempt++) {
    if (!dir.existsSync()) return;
    try {
      await dir.delete(recursive: true);
      return;
    } on FileSystemException {
      if (attempt == 5) return;
      await Future<void>.delayed(Duration(milliseconds: 100 * (attempt + 1)));
    }
  }
}

/// Compiles a small C++17 test harness with MSVC on Windows without letting
/// child helper processes (e.g. `vctip.exe`, `mspdbsrv.exe`, or `VsDevCmd.bat`
/// telemetry PowerShell) inherit `Process.run`'s anonymous stdout/stderr pipes
/// and stall EOF past Dart's 30-second test timeout.
Future<({int exitCode, String diagnostics})> _compileWithMsvc({
  required String vcvars64,
  required Directory tempDir,
  required String name,
  required String clArgs,
}) async {
  final compileStdout = File('${tempDir.path}\\${name}_compile.stdout');
  final compileStderr = File('${tempDir.path}\\${name}_compile.stderr');
  final cmdScript = File('${tempDir.path}\\build_$name.cmd');
  await cmdScript.writeAsString(
    '@echo off\r\n'
    'set VSCMD_SKIP_SENDTELEMETRY=1\r\n'
    'call "$vcvars64" >nul 2>&1 <nul\r\n'
    'cl /nologo /std:c++17 /EHsc /Fo:"${tempDir.path}\\\\" $clArgs '
    '>"${compileStdout.path}" 2>"${compileStderr.path}" <nul\r\n'
    'exit /b %ERRORLEVEL%\r\n',
  );
  final compileRes = await Process.run(
    'cmd.exe',
    <String>['/c', cmdScript.path],
    workingDirectory: tempDir.path,
    environment: const <String, String>{'VSCMD_SKIP_SENDTELEMETRY': '1'},
  );
  final stdoutText = compileStdout.existsSync()
      ? await compileStdout.readAsString(encoding: systemEncoding)
      : '';
  final stderrText = compileStderr.existsSync()
      ? await compileStderr.readAsString(encoding: systemEncoding)
      : '';
  final diagnostics = <String>[
    '${compileRes.stdout}',
    '${compileRes.stderr}',
    stdoutText,
    stderrText,
  ].where((s) => s.trim().isNotEmpty).join('\n');
  return (exitCode: compileRes.exitCode, diagnostics: diagnostics);
}

void main() {
  final vcvars64 = _locateVcvars64();
  final posixCxx = _locatePosixCxx();
  final libmpvPath = _locateLibmpv();
  final runnerDir = Directory('windows/runner').absolute;

  test(
    'Windows ExtractionCancellationRegistry cancels anonymous ID-less workers on shutdown while preserving isolated named-ID cancellation',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'echo_win_cancel_registry_',
      );
      addTearDown(() => _deleteTempDirBestEffort(tempDir));

      final harnessCpp = File(
        '${tempDir.path}${Platform.pathSeparator}registry_test.cpp',
      );
      await harnessCpp.writeAsString(r'''
#include <atomic>
#include <chrono>
#include <cstdio>
#include <thread>

#include "media_extractor_core.h"

static int fail(const char* msg) {
  std::fprintf(stderr, "FAIL: %s\n", msg);
  return 1;
}

int main() {
  // 1. Named ID isolation + anonymous ID-less worker shutdown cancellation.
  {
    echo_media::ExtractionCancellationRegistry reg;
    auto anon = reg.Register("");
    auto job1 = reg.Register("job-1");
    auto job2 = reg.Register("job-2");
    if (!anon->load() || !job1->load() || !job2->load()) {
      return fail("fresh flags must start true");
    }

    // Cancelling job-1 must NOT cancel job-2 or anonymous requests.
    reg.Cancel("job-1");
    if (job1->load()) return fail("job-1 must be cancelled");
    if (!job2->load()) return fail("job-2 must remain alive");
    if (!anon->load()) return fail("anonymous request must remain alive");

    // Empty Cancel("") and Finish("") must be no-ops.
    reg.Cancel("");
    reg.Finish("");
    if (!anon->load() || !job2->load()) {
      return fail("empty Cancel/Finish must not affect active flags");
    }

    // Pre-cancelled named ID must immediately register as cancelled.
    reg.Cancel("job-pre");
    auto pre = reg.Register("job-pre");
    if (pre->load()) return fail("pre-cancelled job must start false");

    // Spawn anonymous worker simulating a blocked decode / stalled remote read.
    std::atomic<bool> worker_started{false};
    std::thread anon_worker([&]() {
      worker_started.store(true);
      while (anon->load()) {
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
      }
    });
    while (!worker_started.load()) {
      std::this_thread::sleep_for(std::chrono::milliseconds(2));
    }

    // Shutdown (matching ~MediaExtractorPlugin) must cancel BOTH anonymous and
    // named active workers and allow immediate join.
    const auto t0 = std::chrono::steady_clock::now();
    reg.Shutdown();
    anon_worker.join();
    const auto elapsed_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - t0).count();

    if (anon->load()) return fail("anonymous flag must be false after Shutdown");
    if (job2->load()) return fail("named job-2 must be false after Shutdown");
    if (elapsed_ms > 500) {
      return fail("anonymous worker join took too long after Shutdown");
    }

    // Post-shutdown registrations (anonymous and named) must immediately be false.
    if (reg.Register("")->load()) {
      return fail("post-shutdown anonymous Register must be false");
    }
    if (reg.Register("job-late")->load()) {
      return fail("post-shutdown named Register must be false");
    }
  }
  return 0;
}
''');

      final exePath =
          '${tempDir.path}${Platform.pathSeparator}registry_test${Platform.isWindows ? '.exe' : ''}';

      if (Platform.isWindows && vcvars64 != null) {
        final compile = await _compileWithMsvc(
          vcvars64: vcvars64,
          tempDir: tempDir,
          name: 'registry_test',
          clArgs:
              '/I"${runnerDir.path}" "${harnessCpp.path}" /Fe:"$exePath"',
        );
        expect(
          compile.exitCode,
          0,
          reason: 'MSVC compile failed:\n${compile.diagnostics}',
        );
      } else {
        final compileRes = await Process.run(
          posixCxx!,
          <String>[
            '-std=c++17',
            '-pthread',
            '-I${runnerDir.path}',
            harnessCpp.path,
            '-o',
            exePath,
          ],
          workingDirectory: tempDir.path,
        );
        expect(
          compileRes.exitCode,
          0,
          reason:
              'C++ compile failed:\n${compileRes.stdout}\n${compileRes.stderr}',
        );
      }

      final runRes = await Process.run(exePath, const <String>[]);
      expect(
        runRes.exitCode,
        0,
        reason: 'C++ registry test failed:\n${runRes.stdout}\n${runRes.stderr}',
      );
    },
    timeout: const Timeout(Duration(seconds: 90)),
    skip: (Platform.isWindows && vcvars64 != null) || posixCxx != null
        ? false
        : 'Requires a C++17 compiler (g++/clang++/MSVC)',
  );

  test(
    'Windows ExtractPcm16ViaLibmpv aborts anonymous ID-less stalled remote SMB/HTTP read promptly on Shutdown without waiting for timeout',
    () async {
      final tempDir = await Directory.systemTemp.createTemp(
        'echo_win_stalled_shutdown_',
      );
      addTearDown(() => _deleteTempDirBestEffort(tempDir));

      // Stalled loopback server: accepts TCP connection and sends NO bytes,
      // simulating a hung remote SMB/HTTP stream.
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final acceptedSockets = <Socket>[];
      final connected = Completer<void>();
      server.listen((socket) {
        acceptedSockets.add(socket);
        if (!connected.isCompleted) {
          connected.complete();
        }
        // Intentionally ignore incoming bytes and keep socket open (stalled).
        socket.listen((_) {}, onError: (_) {});
      });
      addTearDown(() async {
        for (final s in acceptedSockets) {
          s.destroy();
        }
        await server.close();
      });

      final stalledUrl =
          'http://127.0.0.1:${server.port}/stalled/Shameless.S01E01.mkv';
      final outPcm = '${tempDir.path}\\stalled.pcm';
      final harnessCpp = File('${tempDir.path}\\stalled_test.cpp');
      await harnessCpp.writeAsString(r'''
#include <chrono>
#include <cstdio>
#include <string>
#include <thread>

#include "media_extractor_core.h"

int main(int argc, char** argv) {
  if (argc < 4) {
    std::fprintf(stderr, "usage: stalled_test <url> <out_pcm> <libmpv_dll>\n");
    return 2;
  }
  echo_media::ExtractionCancellationRegistry reg;
  echo_media::PcmExtractionRequest req;
  req.source_path = argv[1];
  req.output_path = argv[2];
  req.sample_rate_hz = 16000;
  req.libmpv_path = echo_media::Utf8ToWide(argv[3]);

  // Empty extraction_id mimics anonymous MediaKitAudioExtractionAdapter call.
  auto anon_alive = reg.Register("");
  echo_media::PcmExtractionResult res;
  std::thread worker([&]() {
    res = echo_media::ExtractPcm16ViaLibmpv(req, anon_alive);
  });

  // Give libmpv time to connect to the stalled server and block on HTTP read.
  std::this_thread::sleep_for(std::chrono::milliseconds(400));

  const auto t0 = std::chrono::steady_clock::now();
  reg.Shutdown();
  worker.join();
  const auto elapsed_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
      std::chrono::steady_clock::now() - t0).count();

  std::printf("ok=%d code=%s shutdown_join_ms=%lld\n",
              res.ok ? 1 : 0, res.error_code.c_str(),
              static_cast<long long>(elapsed_ms));
  if (res.ok) return 3;
  if (res.error_code != "CANCELLED") return 4;
  if (elapsed_ms > 3000) return 5;
  return 0;
}
''');

      final exePath = '${tempDir.path}\\stalled_test.exe';
      final compile = await _compileWithMsvc(
        vcvars64: vcvars64!,
        tempDir: tempDir,
        name: 'stalled_test',
        clArgs:
            '/DNOMINMAX /I"${runnerDir.path}" "${harnessCpp.path}" '
            '"${runnerDir.path}\\media_extractor_core.cpp" '
            'mfplat.lib mfreadwrite.lib mfuuid.lib ole32.lib '
            '/Fe:"$exePath"',
      );
      expect(
        compile.exitCode,
        0,
        reason: 'MSVC compile failed:\n${compile.diagnostics}',
      );

      final proc = await Process.start(
        exePath,
        <String>[stalledUrl, outPcm, libmpvPath!],
      );
      final stdoutFuture = proc.stdout.transform(const SystemEncoding().decoder).join();
      final stderrFuture = proc.stderr.transform(const SystemEncoding().decoder).join();
      final exitCode = await proc.exitCode.timeout(const Duration(seconds: 10));
      final stdoutText = await stdoutFuture;
      final stderrText = await stderrFuture;

      expect(
        connected.isCompleted,
        isTrue,
        reason: 'libmpv should have connected to the stalled loopback server',
      );
      expect(
        exitCode,
        0,
        reason: 'stalled shutdown test failed: stdout=$stdoutText stderr=$stderrText',
      );
      expect(stdoutText, contains('code=CANCELLED'));
    },
    timeout: const Timeout(Duration(seconds: 90)),
    skip: (Platform.isWindows && vcvars64 != null && libmpvPath != null)
        ? false
        : 'Requires Windows MSVC toolchain and built libmpv-2.dll',
  );
}
