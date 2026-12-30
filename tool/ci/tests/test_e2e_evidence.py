#!/usr/bin/env python3
"""Unit tests & negative controls for tool/ci/e2e_evidence.py (Ref #313)."""

from __future__ import annotations

import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import e2e_evidence as ev  # noqa: E402


def _write_file(path: str, content: bytes | str) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if isinstance(content, bytes):
        with open(path, "wb") as fh:
            fh.write(content)
    else:
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(content)


def _write_ok_timeouts(out_dir: str) -> None:
    for fn in ("build_timeout_summary.json", "timeout_summary.json"):
        _write_file(
            os.path.join(out_dir, fn),
            json.dumps({"status": "ok", "exit_code": 0}),
        )


def _write_ok_driver_stats(out_dir: str, lines: int = 12) -> None:
    _write_file(
        os.path.join(out_dir, "driver_log_stats.json"),
        json.dumps(
            {
                "vm_service_url_present": True,
                "ws_subscribed": True,
                "stdout_lines": lines,
                "stderr_lines": 0,
                "error": None,
            }
        ),
    )


def _subtitle_markers() -> str:
    return "\n".join(
        [
            "ECHO_SIM_REC_START",
            "ECHO_SIM_SEEDED mediaId=1",
            "ECHO_SIM_SHOT: 01_portrait_3line_bilingual.png",
            "ECHO_SIM_BASE_YS: screen=390x844",
            "ECHO_SIM_REC_STOP",
            "ECHO_SIM_LAYOUT_E2E_COMPLETE shots=10",
            "All tests passed.",
        ]
    )


def _populate_subtitle_pass(out_dir: str) -> None:
    _write_ok_timeouts(out_dir)
    _write_ok_driver_stats(out_dir, lines=18)
    _write_file(os.path.join(out_dir, "test.log"), _subtitle_markers())
    _write_file(os.path.join(out_dir, "ios_layout_session.mp4"), b"0" * 2048)
    _write_file(os.path.join(out_dir, "sim_01_portrait_3line_bilingual.png"), b"p" * 512)
    for idx in range(1, 11):
        _write_file(os.path.join(out_dir, f"widget_{idx:02d}.png"), b"w" * 512)


class TestE2EEvidence(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="echo_e2e_ev_")
        self.root = self._tmp.name

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_subtitle_layout_positive_pass(self) -> None:
        out_dir = os.path.join(self.root, "group2_subtitle_layout")
        _populate_subtitle_pass(out_dir)
        report = ev.verify_suite(
            suite="subtitle_layout",
            out_dir=out_dir,
            evidence_dir=out_dir,
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(report["status"], "PASS", report["errors"])
        self.assertEqual(report["errors"], [])

    def test_subtitle_layout_rejects_missing_print_markers(self) -> None:
        # Reproduces a35396e Run 52615772087 where flutter drive dropped print()!
        out_dir = os.path.join(self.root, "group2_subtitle_layout")
        _populate_subtitle_pass(out_dir)
        _write_file(
            os.path.join(out_dir, "test.log"),
            "VMServiceFlutterDriver: Connected to Flutter application.\nAll tests passed.\n",
        )
        os.remove(os.path.join(out_dir, "ios_layout_session.mp4"))
        os.remove(os.path.join(out_dir, "sim_01_portrait_3line_bilingual.png"))
        report = ev.verify_suite(
            suite="subtitle_layout",
            out_dir=out_dir,
            evidence_dir=out_dir,
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(report["status"], "FAIL")
        joined = "\n".join(report["errors"])
        self.assertIn("ECHO_SIM_REC_START", joined)
        self.assertIn("ios_layout_session.mp4", joined)
        self.assertIn("sim_*.png", joined)

    def test_rejects_hardcoded_removed_no_duplicate_build(self) -> None:
        out_dir = os.path.join(self.root, "group2_subtitle_layout")
        _populate_subtitle_pass(out_dir)
        report = ev.verify_suite(
            suite="subtitle_layout",
            out_dir=out_dir,
            evidence_dir=out_dir,
            build_outcome="removed_no_duplicate_build",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(report["status"], "FAIL")
        self.assertTrue(any("removed_no_duplicate_build" in e for e in report["errors"]))

    def test_rejects_zero_stdout_driver_stats(self) -> None:
        out_dir = os.path.join(self.root, "group2_subtitle_layout")
        _populate_subtitle_pass(out_dir)
        _write_ok_driver_stats(out_dir, lines=0)
        report = ev.verify_suite(
            suite="subtitle_layout",
            out_dir=out_dir,
            evidence_dir=out_dir,
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(report["status"], "FAIL")
        self.assertTrue(any("zero device stdout lines" in e for e in report["errors"]))

    def test_rejects_unsubscribed_driver_ws(self) -> None:
        out_dir = os.path.join(self.root, "group2_subtitle_layout")
        _populate_subtitle_pass(out_dir)
        _write_file(
            os.path.join(out_dir, "driver_log_stats.json"),
            json.dumps(
                {
                    "vm_service_url_present": True,
                    "ws_subscribed": False,
                    "stdout_lines": 5,
                    "stderr_lines": 0,
                    "error": "ws timeout",
                }
            ),
        )
        report = ev.verify_suite(
            suite="subtitle_layout",
            out_dir=out_dir,
            evidence_dir=out_dir,
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(report["status"], "FAIL")
        self.assertTrue(any("ws_subscribed" in e for e in report["errors"]))

    def test_clip_save_env_blocked_not_pass(self) -> None:
        out_dir = os.path.join(self.root, "group3_clip_save")
        _write_ok_timeouts(out_dir)
        _write_ok_driver_stats(out_dir, lines=5)
        _write_file(
            os.path.join(out_dir, "test.log"),
            "[E131] Step 1: Local\n[E131_REAL_AUDIO_GATE] status=ENV_BLOCKED reason=no_audio_device\n",
        )
        report = ev.verify_suite(
            suite="clip_save",
            out_dir=out_dir,
            evidence_dir=out_dir,
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(report["status"], "ENV_BLOCKED")

    def test_clip_save_late_probe_audio_unavailable_is_env_blocked_not_pass(self) -> None:
        out_dir = os.path.join(self.root, "group3_clip_save")
        _write_ok_timeouts(out_dir)
        _write_ok_driver_stats(out_dir, lines=94)
        _write_file(
            os.path.join(out_dir, "test.log"),
            "[E131] Step 1: Local\n[E131] Step 6: Cold restart\nE131_E2E_EVIDENCE platform=ios\n"
            "[E131_REAL_AUDIO_GATE] probe platform=ios currentAo= audioDevice=auto positionMs=0 "
            "durationMs=2461 error=Could not open/initialize audio device -> no sound.\n",
        )
        report = ev.verify_suite(
            suite="clip_save",
            out_dir=out_dir,
            evidence_dir=out_dir,
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="failure",
        )
        self.assertEqual(report["status"], "ENV_BLOCKED")

    def test_aggregate_ios_pass_and_negative_controls(self) -> None:
        base = os.path.join(self.root, "e2e")
        sha = "a" * 40
        tree = "b" * 40
        run_id = "123456"
        needs_ok = json.dumps(
            {
                "ios-build-release": {"result": "success"},
                "ios-e2e-group-a": {"result": "success"},
                "ios-e2e-group-b": {"result": "success"},
            }
        )

        # Write ios-build-release evidence.
        _write_file(
            os.path.join(base, "build_release", "gate_evidence.json"),
            json.dumps(
                {
                    "job": "ios-build-release",
                    "sha": sha,
                    "tree_sha": tree,
                    "run_id": run_id,
                    "status": "PASS",
                    "steps": {"build_ios_release": "success"},
                }
            ),
        )
        for suite, spec in ev.SUITE_SPECS.items():
            out_dir = os.path.join(base, spec["slot"])
            os.makedirs(out_dir, exist_ok=True)
            _write_file(
                os.path.join(out_dir, "evidence_verify.json"),
                json.dumps({"status": "PASS", "errors": [], "marker_checks": {}, "artifact_checks": {}}),
            )
            ev.write_suite_evidence(
                suite=suite,
                out_dir=out_dir,
                sha=sha,
                tree_sha=tree,
                run_id=run_id,
                run_url="https://example.invalid/run/1",
                event="pull_request",
                ref="feat/test",
                pr_head_sha=sha,
                job_status="success",
                build_outcome="success",
                bootstatus_outcome="success",
                drive_outcome="success",
                verify_outcome="success",
                build_sec=100,
                bootstatus_sec=1,
                drive_sec=120,
            )

        summary_ok = ev.aggregate_ios(
            needs_json=needs_ok,
            expected_sha=sha,
            expected_tree=tree,
            expected_run_id=run_id,
            run_url="https://example.invalid/run/1",
            pr_head_sha=sha,
            base_dir=base,
            group2_file_present=True,
            summary_out=os.path.join(base, "ios_gate_summary.json"),
        )
        self.assertEqual(summary_ok["status"], "PASS", summary_ok["failures"])

        # Negative 1: subtitle_layout NOT_RUN when test file exists must FAIL.
        sub_path = os.path.join(base, "group2_subtitle_layout", "gate_evidence.json")
        with open(sub_path, "r", encoding="utf-8") as fh:
            sub_ev = json.load(fh)
        sub_ev["status"] = "NOT_RUN"
        sub_ev["group2_guard_status"] = "NOT_RUN"
        _write_file(sub_path, json.dumps(sub_ev))
        summary_bad = ev.aggregate_ios(
            needs_json=needs_ok,
            expected_sha=sha,
            expected_tree=tree,
            expected_run_id=run_id,
            run_url="https://example.invalid/run/1",
            pr_head_sha=sha,
            base_dir=base,
            group2_file_present=True,
            summary_out=os.path.join(base, "ios_gate_summary_bad.json"),
        )
        self.assertEqual(summary_bad["status"], "FAIL")

        # Negative 2: SHA mismatch on smb_align must FAIL.
        sub_ev["status"] = "PASS"
        sub_ev["group2_guard_status"] = "EXECUTED"
        _write_file(sub_path, json.dumps(sub_ev))
        smb_path = os.path.join(base, "group1_smb_align", "gate_evidence.json")
        with open(smb_path, "r", encoding="utf-8") as fh:
            smb_ev = json.load(fh)
        smb_ev["sha"] = "c" * 40
        _write_file(smb_path, json.dumps(smb_ev))
        summary_sha = ev.aggregate_ios(
            needs_json=needs_ok,
            expected_sha=sha,
            expected_tree=tree,
            expected_run_id=run_id,
            run_url="https://example.invalid/run/1",
            pr_head_sha=sha,
            base_dir=base,
            group2_file_present=True,
            summary_out=os.path.join(base, "ios_gate_summary_sha.json"),
        )
        self.assertEqual(summary_sha["status"], "FAIL")
        self.assertTrue(any("sha mismatch" in f for f in summary_sha["failures"]))

        # Negative 3: Hardcoded removed_no_duplicate_build in phases must FAIL.
        smb_ev["sha"] = sha
        smb_ev["steps"]["build"] = "removed_no_duplicate_build"
        smb_ev["phases"]["build"] = "removed_no_duplicate_build"
        _write_file(smb_path, json.dumps(smb_ev))
        summary_hc = ev.aggregate_ios(
            needs_json=needs_ok,
            expected_sha=sha,
            expected_tree=tree,
            expected_run_id=run_id,
            run_url="https://example.invalid/run/1",
            pr_head_sha=sha,
            base_dir=base,
            group2_file_present=True,
            summary_out=os.path.join(base, "ios_gate_summary_hc.json"),
        )
        self.assertEqual(summary_hc["status"], "FAIL")
        self.assertTrue(any("removed_no_duplicate_build" in f for f in summary_hc["failures"]))

        # Negative 4: Baseline-absent subtitle_layout allowed ONLY when file absent + marker exists.
        smb_ev["steps"]["build"] = "success"
        smb_ev["phases"]["build"] = "success"
        _write_file(smb_path, json.dumps(smb_ev))
        sub_ev["status"] = "NOT_RUN_BASELINE_ABSENT"
        sub_ev["group2_guard_status"] = "NOT_RUN"
        _write_file(sub_path, json.dumps(sub_ev))
        _write_file(
            os.path.join(base, "group2_subtitle_layout", "GROUP2_NOT_RUN.txt"),
            "status=NOT_RUN\n",
        )
        summary_nr = ev.aggregate_ios(
            needs_json=needs_ok,
            expected_sha=sha,
            expected_tree=tree,
            expected_run_id=run_id,
            run_url="https://example.invalid/run/1",
            pr_head_sha=sha,
            base_dir=base,
            group2_file_present=False,
            summary_out=os.path.join(base, "ios_gate_summary_nr.json"),
        )
        self.assertEqual(summary_nr["status"], "PASS", summary_nr["failures"])


if __name__ == "__main__":
    unittest.main()
