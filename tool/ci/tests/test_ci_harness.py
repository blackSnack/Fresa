#!/usr/bin/env python3
"""Offline Red-Green unit & integration tests for `tool/ci/` harness scripts.

Requires POSIX (Linux/macOS/WSL) with `bash` and `python3`; requires ZERO macOS
hardware, Xcode, or Simulator installation.
"""

from __future__ import annotations

import errno
import json
import os
import re
import signal
import stat
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from typing import List


CI_DIR = Path(__file__).resolve().parent.parent
RUN_TIMEOUT_SH = CI_DIR / "run_with_timeout.sh"
IOS_HARNESS_SH = CI_DIR / "ios_e2e_harness.sh"
PROC_OPS_PY = CI_DIR / "proc_ops.py"


def _pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    except OSError as exc:
        if exc.errno == errno.ESRCH:
            return False
        return True
    # Check zombie status on Linux/macOS so a reaped-pending zombie isn't misread.
    try:
        out = subprocess.check_output(
            ["ps", "-o", "stat=", "-p", str(pid)],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=3,
        ).strip()
        if not out or out.startswith("Z"):
            return False
    except Exception:
        return False
    return True


def _wait_for_file_int(path: Path, timeout_sec: float = 5.0) -> int:
    deadline = time.monotonic() + timeout_sec
    while time.monotonic() < deadline:
        if path.is_file():
            raw = path.read_text(encoding="utf-8").strip()
            if raw:
                try:
                    return int(raw)
                except ValueError:
                    pass
        time.sleep(0.05)
    raise AssertionError(f"Timed out waiting for integer PID in {path}")


def _write_executable(path: Path, content: str) -> Path:
    path.write_text(content, encoding="utf-8", newline="\n")
    path.chmod(path.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
    return path


class TestSyntaxLineEndingsAndPortability(unittest.TestCase):
    def test_all_ci_files_have_pure_lf_line_endings(self) -> None:
        checked = 0
        for path in sorted(CI_DIR.rglob("*")):
            if not path.is_file() or "__pycache__" in path.parts:
                continue
            data = path.read_bytes()
            self.assertNotIn(
                b"\r",
                data,
                f"CR byte found in {path.relative_to(CI_DIR)} (must be pure LF)",
            )
            checked += 1
        self.assertGreaterEqual(checked, 6)

    def test_all_shell_scripts_pass_bash_syntax_check(self) -> None:
        sh_files = sorted(CI_DIR.glob("*.sh"))
        self.assertGreaterEqual(len(sh_files), 2)
        for sh_file in sh_files:
            # Pipe script bytes over stdin so bash -n works identically across
            # Linux, macOS, Git Bash, and Windows WSL bash.exe without path translation bugs.
            res = subprocess.run(
                ["bash", "-n"],
                input=sh_file.read_bytes(),
                capture_output=True,
                timeout=10,
            )
            self.assertEqual(
                res.returncode,
                0,
                f"bash -n failed for {sh_file.name}: {res.stderr.decode('utf-8', errors='replace')}",
            )

    def test_no_hardcoded_local_machine_paths(self) -> None:
        forbidden = re.compile(r"(?:[A-Za-z]:\\\\|/Users/[A-Za-z0-9_.-]+/)")
        for path in sorted(CI_DIR.rglob("*")):
            if not path.is_file() or "__pycache__" in path.parts:
                continue
            if path == Path(__file__).resolve():
                continue
            text = path.read_text(encoding="utf-8")
            match = forbidden.search(text)
            if match is not None:
                self.fail(
                    f"Hardcoded local path pattern {match.group(0)!r} found in {path.relative_to(CI_DIR)}"
                )


@unittest.skipUnless(os.name == "posix", "POSIX process-group reaping tests require Linux/macOS/WSL")
class TestRunWithTimeout(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="ci_harness_test_")
        self.tmp = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_stubborn_hanging_process_tree_is_reaped_with_zero_survivors(self) -> None:
        """Red/Green: parent + grandchild trap/ignore SIGTERM and sleep forever.

        Wrapper must terminate entire tree within `timeout + grace + 5s`,
        return deterministic exit code 124, remove PID file, and leave 0 survivors.
        """
        parent_pid_file = self.tmp / "parent.pid"
        grandchild_pid_file = self.tmp / "grandchild.pid"
        wrapper_pid_file = self.tmp / "wrapper.pid"
        summary_json = self.tmp / "summary.json"

        stubborn_script = _write_executable(
            self.tmp / "stubborn_tree.sh",
            f"""#!/usr/bin/env bash
set -euo pipefail
trap '' TERM
echo $$ > "{parent_pid_file}"
bash -c 'trap "" TERM; echo $$ > "{grandchild_pid_file}"; while true; do sleep 1; done' &
while true; do sleep 1; done
""",
        )

        timeout_sec = 1.0
        grace_sec = 1.0
        started = time.monotonic()
        res = subprocess.run(
            [
                "bash",
                str(RUN_TIMEOUT_SH),
                "--timeout",
                str(timeout_sec),
                "--grace",
                str(grace_sec),
                "--label",
                "stubborn_tree",
                "--pid-file",
                str(wrapper_pid_file),
                "--summary-json",
                str(summary_json),
                "--",
                str(stubborn_script),
            ],
            capture_output=True,
            text=True,
            timeout=20,
        )
        elapsed = time.monotonic() - started

        self.assertEqual(res.returncode, 124, f"stderr={res.stderr}")
        self.assertLessEqual(
            elapsed,
            timeout_sec + grace_sec + 5.0,
            f"Reaping exceeded bounded window: elapsed={elapsed:.2f}s",
        )
        # Grace window must actually have elapsed before SIGKILL escalation.
        self.assertGreaterEqual(elapsed, timeout_sec + grace_sec - 0.25)

        parent_pid = _wait_for_file_int(parent_pid_file, timeout_sec=1.0)
        grandchild_pid = _wait_for_file_int(grandchild_pid_file, timeout_sec=1.0)
        self.assertFalse(_pid_alive(parent_pid), f"Parent PID {parent_pid} survived!")
        self.assertFalse(
            _pid_alive(grandchild_pid), f"Grandchild PID {grandchild_pid} survived!"
        )
        self.assertFalse(wrapper_pid_file.exists(), "PID file was not removed on timeout")

        summary = json.loads(summary_json.read_text(encoding="utf-8"))
        self.assertEqual(summary["status"], "timeout")
        self.assertEqual(summary["exit_code"], 124)
        self.assertTrue(summary["escalated_sigkill"])
        self.assertFalse(summary["survivors_after_reap"])
        self.assertIn("sending SIGTERM", res.stderr)
        self.assertIn("escalating to SIGKILL", res.stderr)

    def test_fast_failing_child_exits_immediately_and_preserves_artifacts(self) -> None:
        """Red/Green: fast-failing child exits immediately, propagates N != 0, keeps artifacts."""
        out_dir = self.tmp / "out"
        out_dir.mkdir()
        artifact = out_dir / "step_01_evidence.json"
        pid_file = self.tmp / "fast_fail.pid"
        summary_json = self.tmp / "fast_fail_summary.json"

        failing_script = _write_executable(
            self.tmp / "fast_fail.sh",
            f"""#!/usr/bin/env bash
set -euo pipefail
printf '{{"step":"01","status":"FAIL"}}\n' > "{artifact}"
echo "synthetic assertion failed" >&2
exit 42
""",
        )

        started = time.monotonic()
        res = subprocess.run(
            [
                "bash",
                str(RUN_TIMEOUT_SH),
                "--timeout",
                "30",
                "--grace",
                "5",
                "--label",
                "fast_fail",
                "--pid-file",
                str(pid_file),
                "--summary-json",
                str(summary_json),
                "--",
                str(failing_script),
            ],
            capture_output=True,
            text=True,
            timeout=15,
        )
        elapsed = time.monotonic() - started

        self.assertEqual(res.returncode, 42)
        self.assertLess(elapsed, 3.0, f"Fast failure waited unexpectedly: {elapsed:.2f}s")
        self.assertFalse(pid_file.exists(), "PID file not cleaned up after failure")
        self.assertTrue(artifact.is_file(), "Artifact file was not preserved")
        self.assertEqual(json.loads(artifact.read_text(encoding="utf-8"))["step"], "01")
        self.assertIn("synthetic assertion failed", res.stderr)

        summary = json.loads(summary_json.read_text(encoding="utf-8"))
        self.assertEqual(summary["status"], "failed")
        self.assertEqual(summary["exit_code"], 42)

    def test_fast_failing_child_with_leaked_stubborn_grandchild_reaps_grandchild(self) -> None:
        """Fast-failing child that leaks a SIGTERM-ignoring grandchild still reaps it and returns child code."""
        grandchild_pid_file = self.tmp / "leaked_gc.pid"
        artifact = self.tmp / "preserved.txt"

        leaker = _write_executable(
            self.tmp / "leaker.sh",
            f"""#!/usr/bin/env bash
set -euo pipefail
echo "evidence-ok" > "{artifact}"
bash -c 'trap "" TERM; echo $$ > "{grandchild_pid_file}"; while true; do sleep 1; done' &
# Wait briefly so grandchild writes its PID file before parent exits.
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [ -s "{grandchild_pid_file}" ] && break
  sleep 0.05
done
exit 17
""",
        )

        res = subprocess.run(
            [
                "bash",
                str(RUN_TIMEOUT_SH),
                "--timeout",
                "20",
                "--grace",
                "1",
                "--label",
                "leaker",
                "--",
                str(leaker),
            ],
            capture_output=True,
            text=True,
            timeout=15,
        )

        self.assertEqual(res.returncode, 17)
        self.assertEqual(artifact.read_text(encoding="utf-8").strip(), "evidence-ok")
        gc_pid = _wait_for_file_int(grandchild_pid_file, timeout_sec=1.0)
        self.assertFalse(_pid_alive(gc_pid), f"Leaked grandchild PID {gc_pid} survived!")

    def test_happy_path_exits_zero_and_removes_pid_file(self) -> None:
        """Green: passing command exits 0 and leaves no stale PID file."""
        pid_file = self.tmp / "happy.pid"
        summary_json = self.tmp / "happy_summary.json"
        res = subprocess.run(
            [
                "bash",
                str(RUN_TIMEOUT_SH),
                "--timeout",
                "10",
                "--grace",
                "2",
                "--label",
                "happy",
                "--pid-file",
                str(pid_file),
                "--summary-json",
                str(summary_json),
                "--",
                "bash",
                "-c",
                "echo hello-ci-harness",
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(res.returncode, 0, f"stderr={res.stderr}")
        self.assertIn("hello-ci-harness", res.stdout)
        self.assertFalse(pid_file.exists())
        summary = json.loads(summary_json.read_text(encoding="utf-8"))
        self.assertEqual(summary["status"], "ok")
        self.assertEqual(summary["exit_code"], 0)

    def test_wrapper_forwards_sigterm_and_reaps_stubborn_tree(self) -> None:
        """When the wrapper itself receives SIGTERM, it reaps the stubborn child process group."""
        parent_pid_file = self.tmp / "sig_parent.pid"
        grandchild_pid_file = self.tmp / "sig_gc.pid"
        wrapper_pid_file = self.tmp / "sig_wrapper.pid"

        stubborn = _write_executable(
            self.tmp / "sig_stubborn.sh",
            f"""#!/usr/bin/env bash
set -euo pipefail
trap '' TERM
echo $$ > "{parent_pid_file}"
bash -c 'trap "" TERM; echo $$ > "{grandchild_pid_file}"; while true; do sleep 1; done' &
while true; do sleep 1; done
""",
        )

        proc = subprocess.Popen(
            [
                "bash",
                str(RUN_TIMEOUT_SH),
                "--timeout",
                "30",
                "--grace",
                "1",
                "--label",
                "sigterm_forward",
                "--pid-file",
                str(wrapper_pid_file),
                "--",
                str(stubborn),
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        try:
            parent_pid = _wait_for_file_int(parent_pid_file, timeout_sec=5.0)
            gc_pid = _wait_for_file_int(grandchild_pid_file, timeout_sec=5.0)
            proc.send_signal(signal.SIGTERM)
            rc = proc.wait(timeout=10)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait(timeout=5)
            if proc.stdout is not None:
                proc.stdout.close()
            if proc.stderr is not None:
                proc.stderr.close()

        self.assertEqual(rc, 143)
        self.assertFalse(_pid_alive(parent_pid), "Parent survived wrapper SIGTERM")
        self.assertFalse(_pid_alive(gc_pid), "Grandchild survived wrapper SIGTERM")
        self.assertFalse(wrapper_pid_file.exists())


@unittest.skipUnless(os.name == "posix", "POSIX iOS harness tests require Linux/macOS/WSL")
class TestIosE2eHarness(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="ci_ios_harness_test_")
        self.tmp = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_background_server_pidfile_start_and_stop(self) -> None:
        state_dir = self.tmp / "state"
        pid_file = state_dir / "http.pid"
        log_file = state_dir / "http.log"

        res = subprocess.run(
            [
                "bash",
                str(IOS_HARNESS_SH),
                "start-bg",
                "dummy_server",
                str(pid_file),
                str(log_file),
                "--",
                "bash",
                "-c",
                "trap '' TERM; echo server-started; while true; do sleep 1; done",
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(res.returncode, 0, f"stderr={res.stderr}")
        pid = int(res.stdout.strip())
        self.assertTrue(pid_file.is_file())
        self.assertEqual(int(pid_file.read_text(encoding="utf-8").strip()), pid)
        self.assertTrue(_pid_alive(pid))

        stop_res = subprocess.run(
            ["bash", str(IOS_HARNESS_SH), "stop-pidfile", str(pid_file), "1", "TERM"],
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(stop_res.returncode, 0, f"stderr={stop_res.stderr}")
        self.assertFalse(_pid_alive(pid), "Stubborn background server survived stop-pidfile")
        self.assertFalse(pid_file.exists())

    def test_recorder_graceful_sigint_flushes_video_and_stubborn_recorder_escalates_sigkill(
        self,
    ) -> None:
        udid = "TEST-UDID-RECORDER-0001"
        state_dir = self.tmp / "state"
        out_dir = self.tmp / "out"
        state_dir.mkdir()
        out_dir.mkdir()

        # 1) Graceful mock xcrun: traps SIGINT and writes simulated MP4 moov trailer.
        graceful_xcrun = _write_executable(
            self.tmp / "mock_xcrun_graceful.sh",
            """#!/usr/bin/env bash
set -euo pipefail
video_path="${@: -1}"
on_int() {
  printf 'MP4_MOOV_FINALIZED\n' > "$video_path"
  exit 0
}
trap on_int INT
printf 'RECORDING_STARTED\n' > "$video_path"
while true; do sleep 0.2; done
""",
        )
        rec_pid_file = state_dir / "rec_graceful.pid"
        video_path = out_dir / "rehearsal.mp4"
        env = dict(os.environ, CI_XCRUN_BIN=str(graceful_xcrun))

        start_res = subprocess.run(
            [
                "bash",
                str(IOS_HARNESS_SH),
                "start-recorder",
                udid,
                str(video_path),
                str(rec_pid_file),
                str(state_dir / "rec_graceful.log"),
            ],
            env=env,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(start_res.returncode, 0, f"stderr={start_res.stderr}")
        rec_pid = int(start_res.stdout.strip())
        # Wait until mock recorder starts writing.
        deadline = time.monotonic() + 3.0
        while time.monotonic() < deadline and not video_path.exists():
            time.sleep(0.05)

        stop_res = subprocess.run(
            ["bash", str(IOS_HARNESS_SH), "stop-recorder", str(rec_pid_file), "3"],
            env=env,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(stop_res.returncode, 0, f"stderr={stop_res.stderr}")
        self.assertFalse(_pid_alive(rec_pid))
        self.assertFalse(rec_pid_file.exists())
        self.assertEqual(video_path.read_text(encoding="utf-8").strip(), "MP4_MOOV_FINALIZED")

        # 2) Stubborn mock xcrun: ignores SIGINT and SIGTERM -> must escalate to SIGKILL.
        stubborn_xcrun = _write_executable(
            self.tmp / "mock_xcrun_stubborn.sh",
            """#!/usr/bin/env bash
trap '' INT TERM
while true; do sleep 1; done
""",
        )
        rec_pid_file_2 = state_dir / "rec_stubborn.pid"
        env2 = dict(os.environ, CI_XCRUN_BIN=str(stubborn_xcrun))
        start_res2 = subprocess.run(
            [
                "bash",
                str(IOS_HARNESS_SH),
                "start-recorder",
                udid,
                str(out_dir / "stubborn.mp4"),
                str(rec_pid_file_2),
                str(state_dir / "rec_stubborn.log"),
            ],
            env=env2,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(start_res2.returncode, 0, f"stderr={start_res2.stderr}")
        rec_pid_2 = int(start_res2.stdout.strip())
        self.assertTrue(_pid_alive(rec_pid_2))

        started = time.monotonic()
        stop_res2 = subprocess.run(
            ["bash", str(IOS_HARNESS_SH), "stop-recorder", str(rec_pid_file_2), "1"],
            env=env2,
            capture_output=True,
            text=True,
            timeout=15,
        )
        elapsed = time.monotonic() - started
        self.assertEqual(stop_res2.returncode, 0, f"stderr={stop_res2.stderr}")
        self.assertLessEqual(elapsed, 8.0)
        self.assertFalse(_pid_alive(rec_pid_2), "Stubborn recorder survived SIGKILL escalation")
        self.assertFalse(rec_pid_file_2.exists())

    def test_reap_simctl_io_is_strictly_scoped_per_udid(self) -> None:
        """Per-UDID orphan cleanup kills stubborn UDID_A orphan while leaving UDID_B untouched."""
        udid_a = "11111111-AAAA-BBBB-CCCC-000000000001"
        udid_b = "22222222-DDDD-EEEE-FFFF-000000000002"
        fake_simctl = _write_executable(
            self.tmp / "simctl",
            """#!/usr/bin/env bash
trap '' TERM
while true; do sleep 1; done
""",
        )

        proc_a = subprocess.Popen(
            [str(fake_simctl), "io", udid_a, "recordVideo", str(self.tmp / "a.mp4")],
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        proc_b = subprocess.Popen(
            [str(fake_simctl), "io", udid_b, "recordVideo", str(self.tmp / "b.mp4")],
            start_new_session=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            time.sleep(0.2)
            self.assertTrue(_pid_alive(proc_a.pid))
            self.assertTrue(_pid_alive(proc_b.pid))

            reap_a = subprocess.run(
                ["bash", str(IOS_HARNESS_SH), "reap-simctl-io", udid_a, "1"],
                capture_output=True,
                text=True,
                timeout=15,
            )
            self.assertEqual(reap_a.returncode, 0, f"stderr={reap_a.stderr}")
            self.assertIn("reaped=1", reap_a.stdout)

            proc_a.poll()
            self.assertFalse(_pid_alive(proc_a.pid), "UDID_A orphan survived reap")
            self.assertTrue(_pid_alive(proc_b.pid), "UDID_B process was wrongly killed!")
        finally:
            # Clean up UDID_B via reaper as well.
            subprocess.run(
                ["bash", str(IOS_HARNESS_SH), "reap-simctl-io", udid_b, "1"],
                capture_output=True,
                text=True,
                timeout=15,
            )
            for p in (proc_a, proc_b):
                if p.poll() is None:
                    try:
                        os.killpg(p.pid, signal.SIGKILL)
                    except OSError:
                        pass
                    p.wait(timeout=3)
        self.assertFalse(_pid_alive(proc_b.pid))

    def test_xcodebuild_wrapper_injects_bounded_diagnostics_and_enforces_timeout(self) -> None:
        """xcodebuild wrapper injects `-collect-test-diagnostics never`, propagates failures, and reaps hangs."""
        args_file = self.tmp / "xcodebuild_args.txt"
        out_dir = self.tmp / "xb_out"
        out_dir.mkdir()
        step_json = out_dir / "step_01_positive_control.json"
        gc_pid_file = self.tmp / "xb_gc.pid"

        mock_xcodebuild = _write_executable(
            self.tmp / "mock_xcodebuild.sh",
            f"""#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$@" > "{args_file}"
mode="${{MOCK_XB_MODE:-pass}}"
if [ "$mode" = "pass" ]; then
  printf '{{"status":"PASS"}}\n' > "{step_json}"
  exit 0
elif [ "$mode" = "fail" ]; then
  printf '{{"status":"FAIL"}}\n' > "{step_json}"
  exit 65
elif [ "$mode" = "hang" ]; then
  trap '' TERM
  bash -c 'trap "" TERM; echo $$ > "{gc_pid_file}"; while true; do sleep 1; done' &
  while true; do sleep 1; done
fi
""",
        )

        # 1) Pass mode: automatically injects test-without-building & -collect-test-diagnostics never
        env_pass = dict(os.environ, CI_XCODEBUILD_BIN=str(mock_xcodebuild), MOCK_XB_MODE="pass")
        res_pass = subprocess.run(
            [
                "bash",
                str(IOS_HARNESS_SH),
                "xcodebuild-test",
                "10",
                "1",
                "xb_pass",
                "--",
                "-project",
                "RehearsalUITests.xcodeproj",
                "-scheme",
                "RehearsalUITests",
            ],
            env=env_pass,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(res_pass.returncode, 0, f"stderr={res_pass.stderr}")
        recorded: List[str] = args_file.read_text(encoding="utf-8").splitlines()
        self.assertEqual(recorded[0], "test-without-building")
        self.assertIn("-collect-test-diagnostics", recorded)
        diag_idx = recorded.index("-collect-test-diagnostics")
        self.assertEqual(recorded[diag_idx + 1], "never")

        # 2) Explicit caller flag is respected without duplication.
        res_explicit = subprocess.run(
            [
                "bash",
                str(IOS_HARNESS_SH),
                "xcodebuild-test",
                "10",
                "1",
                "xb_explicit",
                "--",
                "test-without-building",
                "-collect-test-diagnostics",
                "on-failure",
                "-scheme",
                "RehearsalUITests",
            ],
            env=env_pass,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(res_explicit.returncode, 0)
        recorded_explicit = args_file.read_text(encoding="utf-8").splitlines()
        self.assertEqual(recorded_explicit.count("test-without-building"), 1)
        self.assertEqual(recorded_explicit.count("-collect-test-diagnostics"), 1)
        self.assertEqual(
            recorded_explicit[recorded_explicit.index("-collect-test-diagnostics") + 1],
            "on-failure",
        )

        # 3) Fast failure propagates exit code 65 immediately & keeps step JSON.
        env_fail = dict(os.environ, CI_XCODEBUILD_BIN=str(mock_xcodebuild), MOCK_XB_MODE="fail")
        res_fail = subprocess.run(
            [
                "bash",
                str(IOS_HARNESS_SH),
                "xcodebuild-test",
                "30",
                "1",
                "xb_fail",
                "--",
                "-scheme",
                "RehearsalUITests",
            ],
            env=env_fail,
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(res_fail.returncode, 65)
        self.assertEqual(json.loads(step_json.read_text(encoding="utf-8"))["status"], "FAIL")

        # 4) Hanging xcodebuild + grandchild is reaped within timeout + grace + 5s.
        env_hang = dict(os.environ, CI_XCODEBUILD_BIN=str(mock_xcodebuild), MOCK_XB_MODE="hang")
        started = time.monotonic()
        res_hang = subprocess.run(
            [
                "bash",
                str(IOS_HARNESS_SH),
                "xcodebuild-test",
                "1",
                "1",
                "xb_hang",
                "--",
                "-scheme",
                "RehearsalUITests",
            ],
            env=env_hang,
            capture_output=True,
            text=True,
            timeout=15,
        )
        elapsed = time.monotonic() - started
        self.assertEqual(res_hang.returncode, 124)
        self.assertLessEqual(elapsed, 7.0)
        gc_pid = _wait_for_file_int(gc_pid_file, timeout_sec=1.0)
        self.assertFalse(_pid_alive(gc_pid), "xcodebuild grandchild survived timeout reap")

    def test_sourced_harness_trap_dumps_bounded_diagnostics_and_cleans_up_on_failure(self) -> None:
        """Sourced harness trap logs [E2E_STAGE] & [E2E_DIAG], kills bg server, preserves artifacts, propagates rc."""
        state_dir = self.tmp / "e2e_state"
        out_dir = self.tmp / "e2e_out"
        server_pid_copy = self.tmp / "server_pid_copy.txt"

        driver = _write_executable(
            self.tmp / "mini_rehearsal.sh",
            f"""#!/usr/bin/env bash
set -euo pipefail
source "{IOS_HARNESS_SH}"
ci_e2e_init "{state_dir}" "{out_dir}" "TEST-UDID-DIAG-9999"
ci_e2e_install_traps

ci_e2e_stage "step_01_http_start" "port=18080"
srv_pid="$(ci_e2e_start_bg "http_srv" "{state_dir}/http.pid" "{state_dir}/http.log" -- \
  bash -c 'echo http-listening; while true; do sleep 1; done')"
echo "$srv_pid" > "{server_pid_copy}"

ci_e2e_stage "step_02_smb_modal" "checking=keyboard"
printf '{{"step":"02","status":"FAIL","reason":"synthetic"}}\n' > "{out_dir}/step_02_g2_smb_modal.json"
exit 23
""",
        )

        res = subprocess.run(
            ["bash", str(driver)],
            capture_output=True,
            text=True,
            timeout=15,
        )
        self.assertEqual(res.returncode, 23, f"stdout={res.stdout}\nstderr={res.stderr}")
        self.assertIn("[E2E_STAGE]", res.stdout)
        self.assertIn("stage=step_02_smb_modal", res.stdout)
        self.assertIn("[E2E_DIAG]", res.stdout)
        self.assertIn("last_stage=step_02_smb_modal", res.stdout)
        self.assertIn("step_02_g2_smb_modal.json", res.stdout)

        srv_pid = _wait_for_file_int(server_pid_copy, timeout_sec=1.0)
        self.assertFalse(_pid_alive(srv_pid), "Background server survived cleanup trap")
        self.assertFalse((state_dir / "http.pid").exists(), "Tracked PID file not removed")
        self.assertTrue((out_dir / "step_02_g2_smb_modal.json").is_file())


if __name__ == "__main__":
    unittest.main(verbosity=2)
