#!/usr/bin/env python3
"""Unit tests for tool/ci/ios_sim_drive.py (positive + negative fixtures)."""

from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest
from typing import Any, Callable, List, Optional, Tuple

_CI_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
if _CI_DIR not in sys.path:
    sys.path.insert(0, _CI_DIR)

import ios_sim_drive as drv  # noqa: E402


class _FakeProc:
    def __init__(self, exit_after_polls: Optional[int] = None, exit_code: int = 0) -> None:
        self._polls = 0
        self._exit_after = exit_after_polls
        self._exit_code = exit_code

    def poll(self) -> Optional[int]:
        self._polls += 1
        if self._exit_after is not None and self._polls >= self._exit_after:
            return self._exit_code
        return None


class _FakeSimOps(drv.SimOps):
    def __init__(
        self,
        *,
        install_rc: int = 0,
        launch_scripts: Optional[List[List[str]]] = None,
        early_exit_codes: Optional[List[Optional[int]]] = None,
        log_show_results: Optional[List[Optional[str]]] = None,
        tcp_results: Optional[List[bool]] = None,
        drive_result: Tuple[int, bool, float] = (0, False, 12.3),
        reaped_count: int = 0,
        crash_reports: Optional[List[str]] = None,
    ) -> None:
        self.install_rc = install_rc
        self.launch_scripts = list(launch_scripts or [[]])
        self.early_exit_codes = list(early_exit_codes or [])
        self.log_show_results = list(log_show_results or [])
        self.tcp_results = list(tcp_results or [True])
        self.drive_result = drive_result
        self.reaped_count = reaped_count
        self.crash_reports = list(crash_reports or [])

        self.launch_cmds: List[List[str]] = []
        self.drive_cmds: List[List[str]] = []
        self.terminated = 0
        self.closed = 0
        self.reaped_calls = 0

    def reap_stale_log_streams(self, udid: str) -> int:
        self.reaped_calls += 1
        return self.reaped_count

    def terminate_app(self, udid: str, bundle_id: str, xcrun_bin: str = "xcrun") -> int:
        self.terminated += 1
        return 0

    def install_app(
        self, udid: str, app_path: str, timeout_sec: float, xcrun_bin: str = "xcrun"
    ) -> Tuple[int, float, str]:
        return self.install_rc, 1.25, "" if self.install_rc == 0 else "boom"

    def launch_console_session(
        self, cmd: List[str]
    ) -> Tuple[Any, Callable[[float], List[str]], Callable[[], None]]:
        idx = len(self.launch_cmds)
        self.launch_cmds.append(cmd)
        lines = list(self.launch_scripts[idx]) if idx < len(self.launch_scripts) else []
        exit_code = self.early_exit_codes[idx] if idx < len(self.early_exit_codes) else None
        proc = _FakeProc(exit_after_polls=2 if exit_code is not None else None, exit_code=exit_code or 0)
        consumed = False

        def drain(_timeout: float) -> List[str]:
            nonlocal consumed
            if not consumed:
                consumed = True
                return lines
            return []

        def close_fn() -> None:
            self.closed += 1

        return proc, drain, close_fn

    def query_log_show(
        self, udid: str, app_name: str, timeout_sec: float = 10.0, xcrun_bin: str = "xcrun"
    ) -> Optional[str]:
        if not self.log_show_results:
            return None
        return self.log_show_results.pop(0)

    def tcp_reachable(self, uri: str) -> bool:
        if len(self.tcp_results) > 1:
            return self.tcp_results.pop(0)
        return self.tcp_results[0] if self.tcp_results else False

    def find_crash_reports(self, app_name: str, since_epoch: float) -> List[str]:
        return list(self.crash_reports)

    def run_flutter_drive(
        self, cmd: List[str], timeout_sec: float, grace_sec: float
    ) -> Tuple[int, bool, float]:
        self.drive_cmds.append(cmd)
        return self.drive_result


class TestIosSimDrive(unittest.TestCase):
    def test_parse_and_redact_vm_service_uri(self) -> None:
        line = "flutter: The Dart VM service is listening on http://127.0.0.1:50319/EUBdvQSTd0w=/"
        uri = drv.parse_vm_service_uri(line)
        self.assertEqual(uri, "http://127.0.0.1:50319/EUBdvQSTd0w=/")
        self.assertEqual(drv.redact_vm_service_uri(uri), "http://127.0.0.1:50319/<redacted>/")
        self.assertIsNone(drv.parse_vm_service_uri("nothing here"))

    def test_parse_log_show_json(self) -> None:
        payload = json.dumps(
            [
                {"eventMessage": "unrelated"},
                {"eventMessage": "The Dart VM service is listening on http://127.0.0.1:51234/abcXYZ=/"},
            ]
        )
        self.assertEqual(
            drv.parse_log_show_vm_service_uri(payload),
            "http://127.0.0.1:51234/abcXYZ=/",
        )

    def test_matches_stale_sim_log_stream_scoped_to_udid(self) -> None:
        udid = "6F2491C0-1F29-44EB-B203-C9A596B0AEB9"
        self.assertTrue(
            drv.matches_stale_sim_log_stream(
                f"/usr/bin/xcrun simctl spawn {udid} log stream --style json", udid
            )
        )
        self.assertFalse(
            drv.matches_stale_sim_log_stream(
                "/usr/bin/xcrun simctl spawn OTHER-UDID log stream --style json", udid
            )
        )
        self.assertFalse(
            drv.matches_stale_sim_log_stream(
                f"python3 tool/ci/ios_sim_drive.py --udid {udid}", udid
            )
        )

    def test_console_pty_success_and_official_use_existing_app_handoff(self) -> None:
        ops = _FakeSimOps(
            launch_scripts=[["The Dart VM service is listening on http://127.0.0.1:55501/tok123=/"]],
            reaped_count=1,
            drive_result=(0, False, 18.4),
        )
        with tempfile.TemporaryDirectory() as tmp:
            summary_path = os.path.join(tmp, "launch_summary.json")
            rc, summary = drv.execute_ios_sim_drive(
                udid="UDID-1",
                app_path="build/ios/iphonesimulator/Runner.app",
                target="integration_test/playback_progress_e2e_test.dart",
                summary_json_path=summary_path,
                ops=ops,
            )
            self.assertEqual(rc, 0)
            self.assertEqual(summary["status"], "ok")
            self.assertEqual(summary["discovery_source"], "console_pty")
            self.assertEqual(summary["vm_service_port"], 55501)
            self.assertEqual(summary["vm_service_uri_redacted"], "http://127.0.0.1:55501/<redacted>/")
            self.assertEqual(summary["stale_log_streams_reaped"], 1)
            self.assertEqual(len(ops.drive_cmds), 1)
            self.assertIn("--use-existing-app=http://127.0.0.1:55501/tok123=/", ops.drive_cmds[0])
            self.assertNotIn("--disable-service-auth-codes", ops.launch_cmds[0])
            self.assertIn("--console-pty", ops.launch_cmds[0])
            self.assertIn("--start-paused", ops.launch_cmds[0])
            self.assertEqual(ops.closed, 1)
            self.assertTrue(os.path.isfile(summary_path))

    def test_log_show_fallback_when_console_pty_drops_line(self) -> None:
        ops = _FakeSimOps(
            launch_scripts=[["app booted silently without stdout"]],
            log_show_results=["http://127.0.0.1:55502/fallbackTok=/"],
            drive_result=(0, False, 9.0),
        )
        res, close_fn = drv.discover_vm_service_attempt(
            ops=ops,
            attempt=1,
            udid="UDID-2",
            bundle_id=drv.DEFAULT_BUNDLE_ID,
            app_name="Runner",
            launch_timeout_sec=5.0,
            log_show_initial_delay_sec=0.0,
            log_show_interval_sec=0.1,
        )
        self.assertEqual(res.status, "ok")
        self.assertEqual(res.discovery_source, "log_show")
        self.assertIsNotNone(close_fn)
        close_fn()

    def test_unreachable_port_retries_once_then_succeeds(self) -> None:
        ops = _FakeSimOps(
            launch_scripts=[
                ["The Dart VM service is listening on http://127.0.0.1:55503/stale=/"],
                ["The Dart VM service is listening on http://127.0.0.1:55504/fresh=/"],
            ],
            tcp_results=[False, True],
            drive_result=(0, False, 7.2),
        )
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-3",
            app_path="Runner.app",
            target="integration_test/issue296_ios_modal_keyboard_smb_e2e_test.dart",
            max_attempts=2,
            ops=ops,
        )
        self.assertEqual(rc, 0)
        self.assertEqual(len(summary["attempts"]), 2)
        self.assertEqual(summary["attempts"][0]["status"], "unreachable_port")
        self.assertEqual(summary["attempts"][1]["status"], "ok")
        self.assertEqual(summary["vm_service_port"], 55504)
        self.assertEqual(ops.closed, 2)

    def test_early_exit_fails_closed_with_crash_reports(self) -> None:
        ops = _FakeSimOps(
            launch_scripts=[["dyld: symbol not found"], ["dyld: symbol not found"]],
            early_exit_codes=[134, 134],
            crash_reports=["Runner-2026-12-30.ips"],
        )
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-4",
            app_path="Runner.app",
            target="integration_test/playback_progress_e2e_test.dart",
            max_attempts=2,
            ops=ops,
        )
        self.assertEqual(rc, 124)
        self.assertEqual(summary["status"], "failed")
        self.assertEqual(len(ops.drive_cmds), 0)
        self.assertEqual(summary["attempts"][0]["status"], "exited_early")
        self.assertEqual(summary["attempts"][0]["crash_reports"], ["Runner-2026-12-30.ips"])

    def test_install_failure_aborts_before_launch(self) -> None:
        ops = _FakeSimOps(install_rc=2)
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-5",
            app_path="Runner.app",
            target="integration_test/smb_align_and_proxy_e2e_test.dart",
            ops=ops,
        )
        self.assertEqual(rc, 2)
        self.assertEqual(len(ops.launch_cmds), 0)
        self.assertIn("simctl install failed", summary["error"])

    def test_drive_timeout_propagates_124_and_cleans_up(self) -> None:
        ops = _FakeSimOps(
            launch_scripts=[["The Dart VM service is listening on http://127.0.0.1:55505/tok=/"]],
            drive_result=(124, True, 240.0),
        )
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-6",
            app_path="Runner.app",
            target="integration_test/playback_progress_e2e_test.dart",
            ops=ops,
        )
        self.assertEqual(rc, 124)
        self.assertEqual(summary["status"], "timeout")
        self.assertTrue(summary["drive_timed_out"])
        self.assertEqual(ops.closed, 1)

    def test_shared_budget_skips_retry_when_preserving_min_drive_budget(self) -> None:
        ops = _FakeSimOps(
            launch_scripts=[
                ["The Dart VM service is listening on http://127.0.0.1:55506/stale=/"],
                ["The Dart VM service is listening on http://127.0.0.1:55507/unused=/"],
            ],
            tcp_results=[False, True],
        )
        # total=100, min_drive=90 => only 10s available for install+launch; retry_min=15 => retry skipped
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-7",
            app_path="Runner.app",
            target="integration_test/issue296_ios_modal_keyboard_smb_e2e_test.dart",
            total_budget_sec=100.0,
            min_drive_budget_sec=90.0,
            retry_min_sec=15.0,
            max_attempts=2,
            ops=ops,
        )
        self.assertEqual(rc, 124)
        self.assertEqual(summary["status"], "timeout")
        self.assertEqual(len(summary["attempts"]), 1)
        self.assertIsNotNone(summary["retry_skipped_reason"])
        self.assertIn("insufficient_budget_preserving_drive", summary["retry_skipped_reason"])
        self.assertEqual(len(ops.drive_cmds), 0)

    def test_shared_budget_clamps_install_and_drive_timeouts(self) -> None:
        seen_install: List[float] = []
        seen_drive: List[float] = []

        class _RecordingOps(_FakeSimOps):
            def install_app(
                self, udid: str, app_path: str, timeout_sec: float, xcrun_bin: str = "xcrun"
            ) -> Tuple[int, float, str]:
                seen_install.append(timeout_sec)
                return 0, 1.0, ""

            def run_flutter_drive(
                self, cmd: List[str], timeout_sec: float, grace_sec: float
            ) -> Tuple[int, bool, float]:
                seen_drive.append(timeout_sec)
                return 0, False, 2.0

        ops = _RecordingOps(
            launch_scripts=[["The Dart VM service is listening on http://127.0.0.1:55508/ok=/"]],
        )
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-8",
            app_path="Runner.app",
            target="integration_test/smb_align_and_proxy_e2e_test.dart",
            total_budget_sec=150.0,
            install_timeout_sec=120.0,
            launch_timeout_sec=90.0,
            min_drive_budget_sec=110.0,
            drive_timeout_sec=290.0,
            ops=ops,
        )
        self.assertEqual(rc, 0)
        # install capped at total - min_drive = 40s (not 120s)
        self.assertLessEqual(seen_install[0], 40.0)
        self.assertGreater(seen_install[0], 38.0)
        # drive capped at remaining <= 150s (not 290s)
        self.assertLessEqual(seen_drive[0], 150.0)
        self.assertGreater(seen_drive[0], 140.0)
        self.assertIsNotNone(summary["remaining_sec_at_end"])
        self.assertEqual(summary["total_budget_sec"], 150.0)
        self.assertEqual(summary["min_drive_budget_sec"], 110.0)

    def test_insufficient_total_budget_fails_closed_before_install(self) -> None:
        ops = _FakeSimOps()
        with tempfile.TemporaryDirectory() as tmp:
            summary_path = os.path.join(tmp, "launch_summary.json")
            rc, summary = drv.execute_ios_sim_drive(
                udid="UDID-9",
                app_path="Runner.app",
                target="integration_test/playback_progress_e2e_test.dart",
                total_budget_sec=90.0,
                min_drive_budget_sec=90.0,
                summary_json_path=summary_path,
                ops=ops,
            )
            self.assertEqual(rc, 124)
            self.assertEqual(summary["status"], "timeout")
            self.assertIn("insufficient total budget", summary["error"])
            self.assertEqual(len(ops.launch_cmds), 0)
            self.assertTrue(os.path.isfile(summary_path))
            with open(summary_path, encoding="utf-8") as fh:
                persisted = json.loads(fh.read())
            self.assertEqual(persisted["status"], "timeout")


if __name__ == "__main__":
    unittest.main()
