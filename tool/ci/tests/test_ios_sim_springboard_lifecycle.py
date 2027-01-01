#!/usr/bin/env python3
"""Unit tests for Issue #353 standalone SpringBoard XCUITest lifecycle helper."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ios_sim_springboard_lifecycle as sb  # noqa: E402


class TestIosSimSpringBoardLifecycle(unittest.TestCase):
    def test_generates_valid_uitest_project_with_real_home_and_activate(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            proj = sb.write_lifecycle_uitest_project(
                root,
                bundle_id="app.echospeak.echoApp",
                sync_dir="/tmp/echo353_os_sync_iphone",
                expected_cycles=4,
                hold_bg_sec=2.5,
            )
            self.assertTrue((proj / "project.pbxproj").is_file())
            self.assertTrue(
                (proj / "xcshareddata/xcschemes/Issue353LifecycleUITests.xcscheme").is_file()
            )
            swift = (root / "Issue353LifecycleUITests/Issue353LifecycleUITests.swift").read_text(
                encoding="utf-8"
            )
            self.assertIn("XCUIDevice.shared.press(.home)", swift)
            self.assertIn('XCUIApplication(bundleIdentifier: "com.apple.springboard")', swift)
            self.assertIn("app.activate()", swift)
            self.assertIn("let expectedCycles = 4", swift)
            self.assertIn('let syncDir = "/tmp/echo353_os_sync_iphone"', swift)

    def test_verify_os_lifecycle_evidence_positive_and_negative_controls(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            sync_dir = Path(td)
            # Negative control 1: missing summary fails closed.
            res_missing = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir, expected_cycles=2, require_host_bg_shots=True
            )
            self.assertFalse(res_missing["verified"])

            # Write valid summary + valid PNGs -> PASS.
            (sync_dir / "os_lifecycle_uitest_summary.json").write_text(
                json.dumps(
                    {
                        "status": "PASS",
                        "expectedCycles": 2,
                        "completedCycles": 2,
                        "realSpringBoardHomePressed": True,
                        "cycles": [
                            {"cycle": 1, "springboardForeground": True, "appForeground": True},
                            {"cycle": 2, "springboardForeground": True, "appForeground": True},
                        ],
                    }
                ),
                encoding="utf-8",
            )
            fake_png = b"\x89PNG\r\n\x1a\n" + (b"\x00" * 5000)
            (sync_dir / "os_bg_cycle_1.png").write_bytes(fake_png)
            (sync_dir / "os_bg_cycle_2.png").write_bytes(fake_png)

            res_ok = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir, expected_cycles=2, require_host_bg_shots=True
            )
            self.assertTrue(res_ok["verified"], msg=str(res_ok))
            self.assertEqual(len(res_ok["host_bg_screenshots"]), 2)

            # Negative control 2: springboardForeground=False fails closed.
            (sync_dir / "os_lifecycle_uitest_summary.json").write_text(
                json.dumps(
                    {
                        "status": "PASS",
                        "expectedCycles": 2,
                        "completedCycles": 2,
                        "realSpringBoardHomePressed": True,
                        "cycles": [
                            {"cycle": 1, "springboardForeground": False, "appForeground": True},
                            {"cycle": 2, "springboardForeground": True, "appForeground": True},
                        ],
                    }
                ),
                encoding="utf-8",
            )
            res_bad_sb = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir, expected_cycles=2, require_host_bg_shots=True
            )
            self.assertFalse(res_bad_sb["verified"])

            # Negative control 3: corrupted/tiny PNG fails closed.
            (sync_dir / "os_bg_cycle_2.png").write_bytes(b"not-a-png")
            res_bad_png = sb.verify_os_lifecycle_evidence(
                sync_dir=sync_dir, expected_cycles=2, require_host_bg_shots=True
            )
            self.assertFalse(res_bad_png["verified"])

    def test_rejects_invalid_cycle_count(self) -> None:
        with self.assertRaises(ValueError):
            sb.render_lifecycle_uitest_swift(
                bundle_id="app.echospeak.echoApp",
                sync_dir="/tmp/x",
                expected_cycles=0,
            )


if __name__ == "__main__":
    unittest.main()
