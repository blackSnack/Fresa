#!/usr/bin/env python3
"""Unit tests (positive & negative) for tool/ci/select_ios_sim.py (Ref #313)."""

from __future__ import annotations

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import select_ios_sim as sel  # noqa: E402


def _dev(udid: str, name: str, state: str = "Shutdown", available: bool = True) -> dict:
    return {
        "udid": udid,
        "name": name,
        "state": state,
        "isAvailable": available,
    }


def _macos15_20261215_payload(booted_262: bool = False, booted_185_16e: bool = False) -> dict:
    return {
        "devices": {
            "com.apple.CoreSimulator.SimRuntime.iOS-18-5": [
                _dev("U-185-PROM", "iPhone 16 Pro Max"),
                _dev("U-185-SE", "iPhone SE (3rd generation)"),
                _dev("U-185-16", "iPhone 16"),
                _dev("U-185-16E", "iPhone 16e", state="Booted" if booted_185_16e else "Shutdown"),
                _dev("U-185-IPAD", "iPad Pro 13-inch (M4)"),
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-18-6": [
                _dev("U-186-16", "iPhone 16"),
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-0": [
                _dev("U-260-16", "iPhone 16"),
            ],
            "com.apple.CoreSimulator.SimRuntime.iOS-26-2": [
                _dev("U-262-16E", "iPhone 16e", state="Booted" if booted_262 else "Shutdown"),
            ],
        }
    }


class TestSelectIosSim(unittest.TestCase):
    def test_prefers_exact_sdk_18_5_over_ios_26_2(self) -> None:
        chosen, logs = sel.select_simulator(_macos15_20261215_payload(), (18, 5))
        assert chosen is not None
        self.assertEqual(chosen["udid"], "U-185-16")
        self.assertEqual(chosen["runtime_version"], "18.5")
        self.assertEqual(chosen["tier"], 3)
        self.assertTrue(any("iOS 18.5" in ln for ln in logs))

    def test_exact_sdk_match_beats_already_booted_wrong_major(self) -> None:
        chosen, _ = sel.select_simulator(
            _macos15_20261215_payload(booted_262=True), (18, 5)
        )
        assert chosen is not None
        self.assertEqual(chosen["udid"], "U-185-16")
        self.assertEqual(chosen["runtime_version"], "18.5")

    def test_prefers_already_booted_device_on_matching_sdk(self) -> None:
        chosen, _ = sel.select_simulator(
            _macos15_20261215_payload(booted_185_16e=True), (18, 5)
        )
        assert chosen is not None
        self.assertEqual(chosen["udid"], "U-185-16E")
        self.assertEqual(chosen["tier"], 4)

    def test_falls_back_to_same_major_before_higher_major(self) -> None:
        payload = {
            "devices": {
                "com.apple.CoreSimulator.SimRuntime.iOS-18-6": [_dev("U-186-16", "iPhone 16")],
                "com.apple.CoreSimulator.SimRuntime.iOS-26-2": [_dev("U-262-16E", "iPhone 16e")],
            }
        }
        chosen, _ = sel.select_simulator(payload, (18, 5))
        assert chosen is not None
        self.assertEqual(chosen["udid"], "U-186-16")
        self.assertEqual(chosen["tier"], 1)

    def test_fallback_without_sdk_major_picks_lowest_runtime_with_warning(self) -> None:
        payload = {
            "devices": {
                "com.apple.CoreSimulator.SimRuntime.iOS-26-0": [_dev("U-260-16", "iPhone 16")],
                "com.apple.CoreSimulator.SimRuntime.iOS-26-2": [_dev("U-262-16E", "iPhone 16e")],
            }
        }
        chosen, logs = sel.select_simulator(payload, (18, 5))
        assert chosen is not None
        self.assertEqual(chosen["udid"], "U-260-16")
        self.assertEqual(chosen["tier"], 0)
        self.assertTrue(any("WARNING:" in ln for ln in logs))

    def test_no_available_iphones_fails_closed(self) -> None:
        payload = {
            "devices": {
                "com.apple.CoreSimulator.SimRuntime.iOS-18-5": [
                    _dev("U-UNAVAIL", "iPhone 16", available=False),
                    _dev("U-IPAD", "iPad Pro 13-inch (M4)", available=True),
                ]
            }
        }
        chosen, logs = sel.select_simulator(payload, (18, 5))
        self.assertIsNone(chosen)
        self.assertTrue(any("ERROR:" in ln for ln in logs))


if __name__ == "__main__":
    unittest.main()
