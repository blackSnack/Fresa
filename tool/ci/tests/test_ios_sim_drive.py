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
        pre_installed: bool = True,
        app_size_bytes: Optional[int] = 123 * 1024 * 1024,
    ) -> None:
        self.install_rc = install_rc
        self.launch_scripts = list(launch_scripts or [[]])
        self.early_exit_codes = list(early_exit_codes or [])
        self.log_show_results = list(log_show_results or [])
        self.tcp_results = list(tcp_results or [True])
        self.drive_result = drive_result
        self.reaped_count = reaped_count
        self.crash_reports = list(crash_reports or [])
        self.pre_installed = pre_installed
        self.app_size_bytes = app_size_bytes

        self.launch_cmds: List[List[str]] = []
        self.drive_cmds: List[List[str]] = []
        self.drive_envs: List[Optional[dict[str, str]]] = []
        self.terminated = 0
        self.closed = 0
        self.reaped_calls = 0
        self.log_show_calls = 0

    def is_app_installed(
        self,
        udid: str,
        bundle_id: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 5.0,
    ) -> bool:
        return self.pre_installed

    def get_app_size_bytes(self, app_path: str) -> Optional[int]:
        return self.app_size_bytes

    def reap_stale_log_streams(self, udid: str) -> int:
        self.reaped_calls += 1
        return self.reaped_count

    def terminate_app(
        self,
        udid: str,
        bundle_id: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 5.0,
    ) -> int:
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
        self,
        udid: str,
        app_name: str,
        since_epoch: Optional[float] = None,
        rejected_uris: Optional[set[str]] = None,
        timeout_sec: float = 10.0,
        xcrun_bin: str = "xcrun",
    ) -> Optional[str]:
        self.log_show_calls += 1
        self.last_log_show_since = since_epoch
        self.last_log_show_rejected = set(rejected_uris or set())
        if not self.log_show_results:
            return None
        val = self.log_show_results.pop(0)
        if val and rejected_uris and val in rejected_uris:
            return None
        return val

    def tcp_reachable(self, uri: str, timeout_sec: float = 1.0) -> bool:
        self.tcp_calls = getattr(self, "tcp_calls", 0) + 1
        if len(self.tcp_results) > 1:
            return self.tcp_results.pop(0)
        return self.tcp_results[0] if self.tcp_results else False

    def find_crash_reports(self, app_name: str, since_epoch: float) -> List[str]:
        return list(self.crash_reports)

    def capture_pre_kill_screenshot(
        self,
        udid: str,
        out_path: str,
        xcrun_bin: str = "xcrun",
        timeout_sec: float = 3.0,
    ) -> Optional[str]:
        self.pre_kill_shots = getattr(self, "pre_kill_shots", [])
        self.pre_kill_shots.append(out_path)
        return out_path

    def snapshot_sim_processes(
        self,
        udid: str,
        app_name: str,
        timeout_sec: float = 2.0,
    ) -> List[str]:
        self.pre_kill_ps_calls = getattr(self, "pre_kill_ps_calls", 0) + 1
        return [f"1234 1 1234 S 01:30 xcrun simctl launch --console-pty {udid} app.echospeak.echoApp"]

    def run_flutter_drive(
        self,
        cmd: List[str],
        timeout_sec: float,
        grace_sec: float,
        env: Optional[dict[str, str]] = None,
    ) -> Tuple[int, bool, float]:
        self.drive_cmds.append(cmd)
        self.drive_envs.append(env)
        return self.drive_result


class TestIosSimDrive(unittest.TestCase):
    def test_parse_and_redact_vm_service_uri(self) -> None:
        line = "flutter: The Dart VM service is listening on http://127.0.0.1:50319/EUBdvQSTd0w=/"
        uri = drv.parse_vm_service_uri(line)
        self.assertEqual(uri, "http://127.0.0.1:50319/EUBdvQSTd0w=/")
        self.assertEqual(drv.redact_vm_service_uri(uri), "http://127.0.0.1:50319/<redacted>/")
        self.assertIsNone(drv.parse_vm_service_uri("nothing here"))

    def test_parse_log_show_json(self) -> None:
        cutoff = 1798599970.0  # 2026-12-30T03:06:10Z
        stale_payload = json.dumps(
            [
                {
                    "timestamp": "2026-12-30 03:06:05.000000+0000",
                    "eventMessage": "The Dart VM service is listening on http://127.0.0.1:51230/oldTok=/",
                },
                {
                    "eventMessage": "The Dart VM service is listening on http://127.0.0.1:51231/noTs=/",
                },
            ]
        )
        self.assertIsNone(
            drv.parse_log_show_vm_service_uri(stale_payload, min_timestamp_epoch=cutoff)
        )
        self.assertIsNone(
            drv.parse_log_show_vm_service_uri(
                "The Dart VM service is listening on http://127.0.0.1:51232/plain=/",
                min_timestamp_epoch=cutoff,
            )
        )
        fresh_payload = json.dumps(
            [
                {
                    "timestamp": "2026-12-30 03:06:05.000000+0000",
                    "eventMessage": "The Dart VM service is listening on http://127.0.0.1:51230/oldTok=/",
                },
                {
                    "timestamp": "2026-12-30 03:06:12.500000+0000",
                    "eventMessage": "The Dart VM service is listening on http://127.0.0.1:51234/abcXYZ=/",
                },
            ]
        )
        self.assertEqual(
            drv.parse_log_show_vm_service_uri(fresh_payload, min_timestamp_epoch=cutoff),
            "http://127.0.0.1:51234/abcXYZ=/",
        )
        self.assertIsNone(
            drv.parse_log_show_vm_service_uri(
                fresh_payload,
                min_timestamp_epoch=cutoff,
                rejected_uris={"http://127.0.0.1:51234/abcXYZ=/"},
            )
        )
        cmd = drv.build_log_show_command("UDID-X", since_epoch=cutoff)
        self.assertIn("--start", cmd)
        self.assertNotIn("--last", cmd)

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
            self.assertEqual(summary["driver_mode"], "direct_dart_driver")
            self.assertEqual(summary["stale_log_streams_reaped"], 1)
            self.assertEqual(len(ops.drive_cmds), 1)
            self.assertEqual(ops.drive_cmds[0][-1], drv.DEFAULT_DRIVER)
            self.assertNotIn("tok123=", " ".join(ops.drive_cmds[0]))
            self.assertNotIn("--use-existing-app", " ".join(ops.drive_cmds[0]))
            self.assertIsNotNone(ops.drive_envs[0])
            self.assertEqual(ops.drive_envs[0]["VM_SERVICE_URL"], "http://127.0.0.1:55501/tok123=/")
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
        self.assertIsNotNone(ops.last_log_show_since)
        self.assertIsNotNone(close_fn)
        close_fn()

    def test_redacts_vm_uri_tokens_in_public_summary_stdout_tail_and_driver_stream(self) -> None:
        secret = "SUPER_SECRET_TOK_99="
        raw_line = f"flutter: The Dart VM service is listening on http://127.0.0.1:55510/{secret}/"
        ws_line = f"Connecting ws://127.0.0.1:55510/{secret}/ws"
        redacted_http = drv.redact_text_vm_service_uris(raw_line)
        redacted_ws = drv.redact_text_vm_service_uris(ws_line)
        self.assertNotIn(secret, redacted_http)
        self.assertIn("http://127.0.0.1:55510/<redacted>/", redacted_http)
        self.assertNotIn(secret, redacted_ws)
        self.assertIn("ws://127.0.0.1:55510/<redacted>/ws", redacted_ws)

        ar = drv.AttemptResult(
            attempt=1,
            status="unreachable_port",
            vm_service_uri=f"http://127.0.0.1:55510/{secret}/",
            stdout_tail=[raw_line, ws_line],
            error=f"failed connecting to http://127.0.0.1:55510/{secret}/",
        )
        pub = json.dumps(ar.to_public_dict())
        self.assertNotIn(secret, pub)
        self.assertIn("<redacted>", pub)

        # Verify real `run_flutter_drive` stdout stream also redacts VM URI tokens.
        import io
        from contextlib import redirect_stdout

        buf = io.StringIO()
        real_ops = drv.SimOps()
        with redirect_stdout(buf):
            rc, timed_out, _sec = real_ops.run_flutter_drive(
                [sys.executable, "-c", f"print({raw_line!r}); print({ws_line!r})"],
                timeout_sec=5.0,
                grace_sec=1.0,
            )
        self.assertEqual(rc, 0)
        self.assertFalse(timed_out)
        self.assertNotIn(secret, buf.getvalue())
        self.assertIn("http://127.0.0.1:55510/<redacted>/", buf.getvalue())

    def test_pre_launch_stale_uri_is_rejected_and_tcp_polls_boundedly(self) -> None:
        stale_uri = "http://127.0.0.1:55520/stalePrevSuite=/"
        fresh_uri = "http://127.0.0.1:55521/freshSuite=/"
        ops = _FakeSimOps(
            launch_scripts=[[f"The Dart VM service is listening on {stale_uri}"]],
            # call 1: pre-launch log_show returns stale_uri -> added to rejected_uris
            # call 2: in-attempt log_show returns fresh_uri -> accepted!
            log_show_results=[stale_uri, fresh_uri],
            # First two TCP probes return False (still binding), 3rd returns True.
            tcp_results=[False, False, True],
            drive_result=(0, False, 4.0),
        )
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-P",
            app_path="Runner.app",
            target="integration_test/playback_progress_e2e_test.dart",
            ops=ops,
        )
        self.assertEqual(rc, 0)
        self.assertEqual(summary["discovery_source"], "log_show")
        self.assertEqual(summary["vm_service_port"], 55521)
        self.assertGreaterEqual(getattr(ops, "tcp_calls", 0), 3)
        self.assertNotIn("freshSuite=", " ".join(ops.drive_cmds[0]))
        self.assertEqual(ops.drive_envs[0]["VM_SERVICE_URL"], fresh_uri)

    def test_max_attempts_hard_capped_at_two(self) -> None:
        ops = _FakeSimOps()
        with self.assertRaises(ValueError):
            drv.execute_ios_sim_drive(
                udid="UDID-CAP",
                app_path="Runner.app",
                target="integration_test/foo.dart",
                max_attempts=3,
                ops=ops,
            )
        with self.assertRaises(ValueError):
            drv.execute_ios_sim_drive(
                udid="UDID-CAP",
                app_path="Runner.app",
                target="integration_test/foo.dart",
                max_attempts=0,
                ops=ops,
            )
        with self.assertRaises(SystemExit) as ctx:
            drv._build_parser().parse_args(
                ["--udid", "U", "--app-path", "A", "--target", "T", "--max-attempts", "3"]
            )
        self.assertNotEqual(ctx.exception.code, 0)

    def test_unreachable_port_retries_once_then_succeeds(self) -> None:
        stale_uri = "http://127.0.0.1:55503/stale=/"
        fresh_uri = "http://127.0.0.1:55504/fresh=/"
        ops = _FakeSimOps(
            launch_scripts=[
                [f"The Dart VM service is listening on {stale_uri}"],
                [f"The Dart VM service is listening on {fresh_uri}"],
            ],
            # Ensure attempt 1 polls past tcp_wait_sec returning False; force test via
            # monkeypatching tcp_wait_sec indirectly using a custom SimOps below.
            drive_result=(0, False, 7.2),
        )
        orig_wait = drv.wait_for_tcp_reachable
        calls = {"n": 0}

        def _fake_wait(_ops: Any, uri: str, **_kw: Any) -> bool:
            calls["n"] += 1
            return uri == fresh_uri

        drv.wait_for_tcp_reachable = _fake_wait
        try:
            rc, summary = drv.execute_ios_sim_drive(
                udid="UDID-3",
                app_path="Runner.app",
                target="integration_test/issue296_ios_modal_keyboard_smb_e2e_test.dart",
                max_attempts=2,
                ops=ops,
            )
        finally:
            drv.wait_for_tcp_reachable = orig_wait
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
        orig_wait = drv.wait_for_tcp_reachable
        drv.wait_for_tcp_reachable = lambda _ops, _uri, **_kw: False
        try:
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
        finally:
            drv.wait_for_tcp_reachable = orig_wait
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
                self,
                cmd: List[str],
                timeout_sec: float,
                grace_sec: float,
                env: Optional[dict[str, str]] = None,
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

    def test_intermediate_summary_flushed_before_slow_cleanup_and_never_ok(self) -> None:
        secret = "DO_NOT_LEAK_CLEANUP="
        observed_during_cleanup: List[dict[str, Any]] = []

        with tempfile.TemporaryDirectory() as tmp:
            summary_path = os.path.join(tmp, "launch_summary.json")

            class _SlowCleanupOps(_FakeSimOps):
                def terminate_app(
                    self,
                    udid: str,
                    bundle_id: str,
                    xcrun_bin: str = "xcrun",
                    timeout_sec: float = 5.0,
                ) -> int:
                    if self.drive_cmds and os.path.isfile(summary_path):
                        with open(summary_path, encoding="utf-8") as fh:
                            observed_during_cleanup.append(json.loads(fh.read()))
                    return 0

            ops = _SlowCleanupOps(
                launch_scripts=[[f"The Dart VM service is listening on http://127.0.0.1:55530/{secret}/"]],
                drive_result=(0, False, 5.5),
            )
            rc, final_summary = drv.execute_ios_sim_drive(
                udid="UDID-SC",
                app_path="Runner.app",
                target="integration_test/playback_progress_e2e_test.dart",
                summary_json_path=summary_path,
                ops=ops,
            )
            self.assertEqual(rc, 0)
            self.assertTrue(observed_during_cleanup, "expected summary flush before cleanup")
            mid = observed_during_cleanup[0]
            self.assertFalse(mid["complete"])
            self.assertNotEqual(mid["status"], "ok")
            self.assertEqual(mid["drive_exit_code"], 0)
            self.assertNotIn(secret, json.dumps(mid))
            self.assertTrue(final_summary["complete"])
            self.assertEqual(final_summary["status"], "ok")

    def test_drive_exception_flushes_failed_summary_and_reraises(self) -> None:
        secret = "EXC_SECRET_TOK="

        class _ExplodingDriveOps(_FakeSimOps):
            def run_flutter_drive(
                self,
                cmd: List[str],
                timeout_sec: float,
                grace_sec: float,
                env: Optional[dict[str, str]] = None,
            ) -> Tuple[int, bool, float]:
                raise RuntimeError(f"boom connecting to http://127.0.0.1:55531/{secret}/")

        ops = _ExplodingDriveOps(
            launch_scripts=[[f"The Dart VM service is listening on http://127.0.0.1:55531/{secret}/"]],
        )
        with tempfile.TemporaryDirectory() as tmp:
            summary_path = os.path.join(tmp, "launch_summary.json")
            with self.assertRaises(RuntimeError):
                drv.execute_ios_sim_drive(
                    udid="UDID-EXC",
                    app_path="Runner.app",
                    target="integration_test/issue296_ios_modal_keyboard_smb_e2e_test.dart",
                    summary_json_path=summary_path,
                    ops=ops,
                )
            with open(summary_path, encoding="utf-8") as fh:
                raw = fh.read()
            self.assertNotIn(secret, raw)
            persisted = json.loads(raw)
            self.assertTrue(persisted["complete"])
            self.assertEqual(persisted["status"], "failed")
            self.assertEqual(ops.closed, 1)

    def test_retry_budget_recomputed_after_retry_cleanup(self) -> None:
        import time as _time

        stale_uri = "http://127.0.0.1:55540/stale=/"

        class _SlowRetryCleanupOps(_FakeSimOps):
            def __init__(self, *args: Any, **kwargs: Any) -> None:
                super().__init__(*args, **kwargs)
                self._term_calls = 0

            def terminate_app(
                self,
                udid: str,
                bundle_id: str,
                xcrun_bin: str = "xcrun",
                timeout_sec: float = 5.0,
            ) -> int:
                self._term_calls += 1
                # On retry cleanup (call after attempt 1 failed), burn 0.6s so remaining
                # non-drive budget drops below retry_min_sec.
                if self._term_calls >= 3:
                    _time.sleep(0.6)
                return 0

        ops = _SlowRetryCleanupOps(
            launch_scripts=[
                [f"The Dart VM service is listening on {stale_uri}"],
                [f"The Dart VM service is listening on http://127.0.0.1:55541/unused=/"],
            ],
        )
        orig_wait = drv.wait_for_tcp_reachable
        drv.wait_for_tcp_reachable = lambda _ops, _uri, **_kw: False
        try:
            with tempfile.TemporaryDirectory() as tmp:
                summary_path = os.path.join(tmp, "launch_summary.json")
                rc, summary = drv.execute_ios_sim_drive(
                    udid="UDID-RC",
                    app_path="Runner.app",
                    target="integration_test/playback_progress_e2e_test.dart",
                    total_budget_sec=106.0,
                    min_drive_budget_sec=90.0,
                    retry_min_sec=15.8,
                    max_attempts=2,
                    summary_json_path=summary_path,
                    ops=ops,
                )
                self.assertEqual(rc, 124)
                self.assertEqual(summary["status"], "timeout")
                self.assertEqual(len(summary["attempts"]), 1)
                self.assertIn(
                    "insufficient_budget_after_retry_cleanup",
                    summary["retry_skipped_reason"] or "",
                )
                with open(summary_path, encoding="utf-8") as fh:
                    persisted = json.loads(fh.read())
                self.assertTrue(persisted["complete"])
                self.assertEqual(persisted["status"], "timeout")
        finally:
            drv.wait_for_tcp_reachable = orig_wait

    def test_fresh_sim_skips_pre_terminate_and_pre_log_show_and_records_app_size(self) -> None:
        ops = _FakeSimOps(
            pre_installed=False,
            app_size_bytes=256 * 1024 * 1024,
            launch_scripts=[["The Dart VM service is listening on http://127.0.0.1:55550/tok=/"]],
            log_show_results=["http://127.0.0.1:55559/shouldNotBeQueriedPreLaunch=/"],
            drive_result=(0, False, 5.0),
        )
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-FRESH",
            app_path="Runner.app",
            target="integration_test/smb_align_and_proxy_e2e_test.dart",
            install_timeout_sec=150.0,
            total_budget_sec=290.0,
            min_drive_budget_sec=90.0,
            ops=ops,
        )
        self.assertEqual(rc, 0)
        self.assertFalse(summary["pre_installed"])
        self.assertEqual(summary["install_app_size_mb"], 256.0)
        self.assertEqual(summary["install_timeout_effective_sec"], 150.0)
        self.assertEqual(ops.log_show_calls, 0)
        # Only post-drive terminate_app ran (no pre-launch terminate on fresh sim).
        self.assertEqual(ops.terminated, 1)

    def test_resolve_dart_bin_prefers_sibling_of_flutter_bin(self) -> None:
        import stat

        with tempfile.TemporaryDirectory() as tmp:
            fake_flutter = os.path.join(tmp, "flutter")
            fake_dart = os.path.join(tmp, "dart")
            for p in (fake_flutter, fake_dart):
                with open(p, "w", encoding="utf-8") as fh:
                    fh.write("#!/bin/sh\nexit 0\n")
                os.chmod(p, os.stat(p).st_mode | stat.S_IXUSR)
            self.assertEqual(drv.resolve_dart_bin(flutter_bin=fake_flutter), fake_dart)
            self.assertEqual(drv.resolve_dart_bin(flutter_bin=fake_flutter, dart_bin="/custom/dart"), "/custom/dart")

    def test_direct_driver_subprocess_exit_zero_fail_and_timeout(self) -> None:
        import stat

        import time as _time
        if os.name != "posix":
            self.skipTest("POSIX process group reaping test")
        secret = "SUBPROC_TOK_77="
        with tempfile.TemporaryDirectory() as tmp:
            def _make_script(name: str, body: str) -> str:
                p = os.path.join(tmp, name)
                with open(p, "w", encoding="utf-8", newline="\n") as fh:
                    fh.write(f"#!/usr/bin/env bash\n{body}\n")
                os.chmod(p, os.stat(p).st_mode | stat.S_IXUSR)
                return p

            ok_dart = _make_script(
                "dart_ok",
                'echo "env_uri=${VM_SERVICE_URL}"; echo "All tests passed."; exit 0',
            )
            fail_dart = _make_script("dart_fail", 'echo "Failure Details: boom"; exit 1')
            hang_dart = _make_script("dart_hang", 'echo "All tests passed."; sleep 30')

            import io
            from contextlib import redirect_stdout

            # Positive control: exits 0 cleanly, VM_SERVICE_URL passed via env and redacted in stdout
            ops_ok = _FakeSimOps(
                launch_scripts=[[f"The Dart VM service is listening on http://127.0.0.1:55561/{secret}/"]],
            )
            ops_ok.run_flutter_drive = drv.SimOps().run_flutter_drive  # type: ignore[method-assign]
            buf = io.StringIO()
            with redirect_stdout(buf):
                rc, summary = drv.execute_ios_sim_drive(
                    udid="UDID-D1",
                    app_path="Runner.app",
                    target="integration_test/playback_progress_e2e_test.dart",
                    dart_bin=ok_dart,
                    ops=ops_ok,
                )
            self.assertEqual(rc, 0)
            self.assertEqual(summary["status"], "ok")
            self.assertTrue(summary["complete"])
            self.assertNotIn(secret, buf.getvalue())
            self.assertIn("http://127.0.0.1:55561/<redacted>/", buf.getvalue())
            self.assertIn("All tests passed.", buf.getvalue())

            # Negative control: driver exit 1 fails closed
            ops_fail = _FakeSimOps(
                launch_scripts=[[f"The Dart VM service is listening on http://127.0.0.1:55562/{secret}/"]],
            )
            ops_fail.run_flutter_drive = drv.SimOps().run_flutter_drive  # type: ignore[method-assign]
            with redirect_stdout(io.StringIO()):
                rc_f, summary_f = drv.execute_ios_sim_drive(
                    udid="UDID-D2",
                    app_path="Runner.app",
                    target="integration_test/playback_progress_e2e_test.dart",
                    dart_bin=fail_dart,
                    ops=ops_fail,
                )
            self.assertEqual(rc_f, 1)
            self.assertEqual(summary_f["status"], "failed")
            self.assertTrue(summary_f["complete"])

            # Negative control: driver hangs after printing pass marker -> timed out 124 (never fake PASS!)
            ops_hang = _FakeSimOps(
                launch_scripts=[[f"The Dart VM service is listening on http://127.0.0.1:55563/{secret}/"]],
            )
            ops_hang.run_flutter_drive = drv.SimOps().run_flutter_drive  # type: ignore[method-assign]
            with redirect_stdout(io.StringIO()):
                rc_h, summary_h = drv.execute_ios_sim_drive(
                    udid="UDID-D3",
                    app_path="Runner.app",
                    target="integration_test/playback_progress_e2e_test.dart",
                    drive_timeout_sec=1.2,
                    grace_sec=0.5,
                    dart_bin=hang_dart,
                    ops=ops_hang,
                )
            self.assertEqual(rc_h, 124)
            self.assertEqual(summary_h["status"], "timeout")
            self.assertTrue(summary_h["drive_timed_out"])
            self.assertTrue(summary_h["complete"])

    def test_discovery_timeout_collects_bounded_pre_kill_diag_and_step1_timings(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            summary_path = os.path.join(tmp, "launch_summary.json")
            ops = _FakeSimOps(
                pre_installed=False,
                launch_scripts=[[]],  # Silent hang: not even PID emitted (mirrors A.1)
            )
            rc, summary = drv.execute_ios_sim_drive(
                udid="UDID-A1",
                app_path="Runner.app",
                target="integration_test/smb_align_and_proxy_e2e_test.dart",
                total_budget_sec=92.0,
                launch_timeout_sec=1.0,
                min_drive_budget_sec=90.0,
                max_attempts=1,
                summary_json_path=summary_path,
                ops=ops,
            )
            self.assertEqual(rc, 124)
            self.assertEqual(summary["status"], "timeout")
            # Separate Step 1 substep timings are recorded (no guessing what took 10.8s).
            self.assertIsNotNone(summary["pre_reap_sec"])
            self.assertIsNotNone(summary["pre_check_installed_sec"])
            self.assertIsNotNone(summary["pre_size_scan_sec"])
            att = summary["attempts"][0]
            self.assertEqual(att["stdout_tail"], [])
            self.assertTrue(att["pre_kill_launch_alive"])
            self.assertEqual(att["pre_kill_screenshot"], os.path.join(tmp, "attempt1_pre_kill.png"))
            self.assertTrue(att["pre_kill_ps"])
            self.assertIsNotNone(att["pre_kill_diag_sec"])
            self.assertEqual(ops.pre_kill_ps_calls, 1)
            # Screenshot & ps collected BEFORE close_fn() / terminate_app().
            self.assertEqual(ops.closed, 1)
            self.assertEqual(ops.terminated, 1)

    def test_skip_install_preserves_full_budget_for_launch_and_drive(self) -> None:
        ops = _FakeSimOps(
            pre_installed=True,
            launch_scripts=[["The Dart VM service is listening on http://127.0.0.1:55571/tok_skip/"]],
        )
        install_calls = 0

        def fail_if_called(*args: Any, **kwargs: Any) -> Tuple[int, float, str]:
            nonlocal install_calls
            install_calls += 1
            return 0, 100.0, ""

        ops.install_app = fail_if_called  # type: ignore[method-assign]
        rc, summary = drv.execute_ios_sim_drive(
            udid="UDID-SKIP",
            app_path="Runner.app",
            target="integration_test/playback_progress_e2e_test.dart",
            total_budget_sec=200.0,
            launch_timeout_sec=60.0,
            min_drive_budget_sec=120.0,
            skip_install=True,
            ops=ops,
        )
        self.assertEqual(rc, 0)
        self.assertEqual(install_calls, 0)
        self.assertTrue(summary["install_skipped"])
        self.assertEqual(summary["install_sec"], 0.0)
        self.assertEqual(summary["install_exit_code"], 0)
        self.assertGreater(summary["drive_timeout_effective_sec"], 190.0)

    def test_attempt_launch_discovers_via_log_stream_and_closes_stream(self) -> None:
        stream_state = {"drained": False, "closed": False}

        class _LogStreamOps(_FakeSimOps):
            def start_log_stream_session(
                self,
                udid: str,
                app_name: str = "Runner",
                xcrun_bin: str = "xcrun",
            ) -> Any:
                def drain_stream() -> List[str]:
                    if not stream_state["drained"]:
                        stream_state["drained"] = True
                        return [
                            "2026-12-30 08:00:01 Runner[123:456] The Dart VM service is listening on http://127.0.0.1:55572/tok_ls/"
                        ]
                    return []

                def close_stream() -> None:
                    stream_state["closed"] = True

                return None, drain_stream, close_stream

        ops = _LogStreamOps(pre_installed=True, launch_scripts=[[]])
        res, close_fn = drv.discover_vm_service_attempt(
            ops=ops,
            udid="UDID-LS",
            bundle_id="app.echospeak.echoApp",
            app_name="Runner",
            attempt=1,
            launch_timeout_sec=5.0,
        )
        self.assertEqual(res.status, "ok")
        self.assertEqual(res.discovery_source, "log_stream")
        self.assertTrue(res.tcp_reachable)
        self.assertTrue(stream_state["closed"])
        if close_fn is not None:
            close_fn()

    def test_start_log_stream_session_real_pipe_uses_select_without_name_error(self) -> None:
        import time as _time
        if os.name != "posix":
            self.skipTest("POSIX real pipe + select test runs on Linux/macOS/WSL")
        with tempfile.TemporaryDirectory() as tmp:
            fake_xcrun = os.path.join(tmp, "fake_xcrun")
            with open(fake_xcrun, "w", encoding="utf-8", newline="\n") as fh:
                fh.write(
                    "#!/usr/bin/env python3\n"
                    "import sys, time\n"
                    "print('2026-12-30 08:00:02 Runner[999:1] The Dart VM service is listening on http://127.0.0.1:55573/tok_pipe/', flush=True)\n"
                    "time.sleep(2.0)\n"
                )
            os.chmod(fake_xcrun, 0o755)
            ops = drv.SimOps()
            session = ops.start_log_stream_session("UDID-PIPE", app_name="Runner", xcrun_bin=fake_xcrun)
            self.assertIsNotNone(session)
            assert session is not None
            _proc, drain_stream, close_stream = session
            try:
                found: Optional[str] = None
                deadline = _time.monotonic() + 3.0
                while _time.monotonic() < deadline and found is None:
                    for line in drain_stream():
                        uri = drv.parse_vm_service_uri(line)
                        if uri:
                            found = uri
                            break
                    _time.sleep(0.05)
                self.assertEqual(found, "http://127.0.0.1:55573/tok_pipe/")
            finally:
                close_stream()


if __name__ == "__main__":
    unittest.main()
