#!/usr/bin/env python3
"""Unit tests & fail-closed negative controls for Issue #353 standalone
SpringBoard XCUITest lifecycle helper:
- official XCTest `app.wait(for:timeout:)` under a unified deadline
- Swift `defer` fail-fast marker + foreground `activate()`
- external host bounded watchdog killing stalled sidecar and writing failure marker
- positive/negative evidence verification (ready, nonce, schema, failure marker,
  stale/lagging request, real background raw 2/3 vs raw 4).
"""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ios_sim_springboard_lifecycle as sb  # noqa: E402


def _seed_valid_evidence(
    sync_dir: Path,
    *,
    nonce: str = "bdf215f-53161028409-a1-ipad",
    schema_version: int = sb.PROTOCOL_SCHEMA_VERSION,
    ready_ms: int = 1700000000000,
    request_offset_ms: int = 1000,
    lag_ms: int = 400,
    app_state_raw: int = 2,
    write_ready: bool = True,
) -> None:
    if write_ready:
        (sync_dir / "uitest_ready.json").write_text(
            json.dumps(
                {
                    "schemaVersion": schema_version,
                    "runNonce": nonce,
                    "bundleId": "app.echospeak.echoApp",
                    "expectedCycles": 2,
                    "readyEpochMs": ready_ms,
                }
            ),
            encoding="utf-8",
        )
    cycles = []
    for c in (1, 2):
        req_ms = ready_ms + request_offset_ms + (c - 1) * 5000
        home_ms = req_ms + lag_ms
        cycles.append(
            {
                "schemaVersion": schema_version,
                "runNonce": nonce,
                "cycle": c,
                "requestedEpochMs": req_ms,
                "homePressedEpochMs": home_ms,
                "bgEnteredEpochMs": home_ms + 250,
                "fgReturnedEpochMs": home_ms + 2900,
                "requestToHomeMs": lag_ms,
                "springboardForeground": True,
                "appStateInBgRaw": app_state_raw,
                "appForeground": True,
            }
        )
    (sync_dir / "os_lifecycle_uitest_summary.json").write_text(
        json.dumps(
            {
                "schemaVersion": schema_version,
                "runNonce": nonce,
                "status": "PASS",
                "readyEpochMs": ready_ms,
                "expectedCycles": 2,
                "completedCycles": 2,
                "realSpringBoardHomePressed": True,
                "cycles": cycles,
            }
        ),
        encoding="utf-8",
    )
    fake_png = b"\x89PNG\r\n\x1a\n" + (b"\x00" * 5000)
    (sync_dir / "os_bg_cycle_1.png").write_bytes(fake_png)
    (sync_dir / "os_bg_cycle_2.png").write_bytes(fake_png)


class TestIosSimSpringBoardLifecycle(unittest.TestCase):
    def test_generates_official_wait_for_and_defer_fail_fast_without_busy_poll(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            proj = sb.write_lifecycle_uitest_project(
                root,
                bundle_id="app.echospeak.echoApp",
                sync_dir="/tmp/echo353_os_sync_ipad",
                run_nonce="abc1234-1-a1-ipad",
                expected_cycles=5,
                hold_bg_sec=2.5,
                bg_state_timeout_sec=8.0,
            )
            self.assertTrue((proj / "project.pbxproj").is_file())
            self.assertTrue(
                (proj / "xcshareddata/xcschemes/Issue353LifecycleUITests.xcscheme").is_file()
            )
            swift = (
                root / "Issue353LifecycleUITests/Issue353LifecycleUITests.swift"
            ).read_text(encoding="utf-8")
            self.assertIn("uitest_ready.json", swift)
            self.assertIn("uitest_failed.json", swift)
            self.assertIn("defer {", swift)
            self.assertIn("emitFailFastAndRecover()", swift)
            self.assertLess(
                swift.index("emitFailFastAndRecover()\n      XCTFail"),
                swift.index("XCTFail(\"[OS_353_UITEST]"),
            )
            self.assertIn("app.wait(for: .runningBackgroundSuspended, timeout:", swift)
            self.assertIn("app.wait(for: .runningBackground, timeout:", swift)
            self.assertIn("let freshApp = XCUIApplication(bundleIdentifier: bundleId)", swift)
            self.assertIn('XCUIApplication(bundleIdentifier: "com.apple.Preferences")', swift)
            self.assertIn('let bgShotPath = "\\(syncDir)/os_bg_cycle_\\(cycle).png"', swift)
            self.assertIn("XCUIScreen.main.screenshot().pngRepresentation", swift)
            self.assertNotIn("while appStateInBg != 2", swift)
            self.assertNotIn("if wakeApp.state != .runningForeground", swift)
            self.assertIn("appStateInBg != 2 && appStateInBg != 3", swift)
            self.assertIn("XCUIDevice.shared.press(.home)", swift)
            self.assertIn(".activate()", swift)

    def test_verify_positive_control_accepts_real_bg_states_2_and_3(self) -> None:
        for state_raw in (2, 3):
            with tempfile.TemporaryDirectory() as td:
                sync_dir = Path(td)
                _seed_valid_evidence(sync_dir, app_state_raw=state_raw)
                res = sb.verify_os_lifecycle_evidence(
                    sync_dir=sync_dir,
                    expected_cycles=2,
                    expected_nonce="bdf215f-53161028409-a1-ipad",
                )
                self.assertTrue(res["verified"], msg=f"state={state_raw}: {res}")
                self.assertEqual(len(res["host_bg_screenshots"]), 2)

    def test_negative_control_missing_ready_marker_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            _seed_valid_evidence(sync_dir, write_ready=False)
            res = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir,
                expected_cycles=2,
                expected_nonce="bdf215f-53161028409-a1-ipad",
            )
            self.assertFalse(res["verified"])
            self.assertTrue(any("uitest_ready.json" in e for e in res["errors"]))

    def test_negative_control_failure_marker_fails_closed_even_if_summary_exists(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            _seed_valid_evidence(sync_dir, app_state_raw=2)
            sb.write_failure_marker_atomically(
                sync_dir=sync_dir,
                run_nonce="bdf215f-53161028409-a1-ipad",
                cycle=5,
                app_state_raw=4,
                reason="cycle=5 app did not enter background state (expected raw 2 or 3, got 4)",
            )
            res = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir,
                expected_cycles=2,
                expected_nonce="bdf215f-53161028409-a1-ipad",
            )
            self.assertFalse(res["verified"])
            self.assertTrue(any("uitest_failed.json" in e for e in res["errors"]))

    def test_negative_control_stale_request_and_excessive_home_lag_fail_closed(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            _seed_valid_evidence(sync_dir, request_offset_ms=-29000, lag_ms=29000)
            res = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir,
                expected_cycles=2,
                expected_nonce="bdf215f-53161028409-a1-ipad",
            )
            self.assertFalse(res["verified"])
            self.assertTrue(any("stale request" in e for e in res["errors"]))
            self.assertTrue(any("requestToHomeMs" in e for e in res["errors"]))

        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            _seed_valid_evidence(sync_dir, request_offset_ms=500, lag_ms=23000)
            res = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir,
                expected_cycles=2,
                expected_nonce="bdf215f-53161028409-a1-ipad",
            )
            self.assertFalse(res["verified"])
            self.assertTrue(any("requestToHomeMs" in e for e in res["errors"]))

    def test_negative_control_wrong_schema_version_or_nonce_fails_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            _seed_valid_evidence(sync_dir, schema_version=1)
            res_ver = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir,
                expected_cycles=2,
                expected_nonce="bdf215f-53161028409-a1-ipad",
            )
            self.assertFalse(res_ver["verified"])
            self.assertTrue(any("schemaVersion" in e for e in res_ver["errors"]))

        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            _seed_valid_evidence(sync_dir, nonce="stale-attempt1-nonce")
            res_nonce = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir,
                expected_cycles=2,
                expected_nonce="bdf215f-53161028409-a1-ipad",
            )
            self.assertFalse(res_nonce["verified"])
            self.assertTrue(any("runNonce" in e for e in res_nonce["errors"]))

    def test_negative_control_app_state_raw_4_running_foreground_fails_closed(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            _seed_valid_evidence(sync_dir, app_state_raw=4)
            res = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir,
                expected_cycles=2,
                expected_nonce="bdf215f-53161028409-a1-ipad",
            )
            self.assertFalse(res["verified"])
            self.assertTrue(any("appStateInBgRaw=4" in e for e in res["errors"]))

    def test_negative_control_external_bounded_watchdog_kills_stalled_sidecar_and_writes_marker(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            woke = []
            res = sb.run_bounded_sidecar_command(
                [sys.executable, "-c", "import time; time.sleep(30)"],
                timeout_sec=0.4,
                grace_sec=0.5,
                sync_dir=sync_dir,
                run_nonce="watchdog-test-nonce",
                on_failure_wake=lambda: woke.append(True),
            )
            self.assertTrue(res["timed_out"])
            self.assertEqual(res["returncode"], 124)
            self.assertLess(res["elapsed_sec"], 5.0)
            self.assertEqual(woke, [True])
            marker_path = sync_dir / "uitest_failed.json"
            self.assertTrue(marker_path.is_file())
            marker = json.loads(marker_path.read_text(encoding="utf-8"))
            self.assertEqual(marker["runNonce"], "watchdog-test-nonce")
            self.assertIn("external_host_watchdog_timeout", marker["reason"])

    def test_rejects_invalid_inputs(self) -> None:
        with self.assertRaises(ValueError):
            sb.render_lifecycle_uitest_swift(
                bundle_id="app.echospeak.echoApp",
                sync_dir="/tmp/x",
                run_nonce="n",
                expected_cycles=0,
            )
        with self.assertRaises(ValueError):
            sb.render_lifecycle_uitest_swift(
                bundle_id="app.echospeak.echoApp",
                sync_dir="/tmp/x",
                run_nonce="n",
                expected_cycles=2,
                bg_state_timeout_sec=25.0,
            )


if __name__ == "__main__":
    unittest.main()
