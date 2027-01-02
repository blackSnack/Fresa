#!/usr/bin/env python3
"""Unit tests & negative controls for tool/ci/e2e_evidence.py (Ref #313)."""

from __future__ import annotations

import json
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import e2e_evidence as ev  # noqa: E402
import ios_sim_bundle as sim_bundle  # noqa: E402
import run_scoped_tests as scoped_runner  # noqa: E402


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


class TestRerunArtifactIdAggregation(unittest.TestCase):
    """Deterministic tests for immutable attempt artifacts & exact artifact-id fan-in."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="echo_art_id_")
        self.root = Path(self._tmp.name)
        self.sha = "63f6d96f6cdf4b643ae43f25685d582769389a54"
        self.tree = "d0ceda0e3946a22f4c716e4c4f74ea211ddc76f5"
        self.run_id = "53057573304"

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _seed_pass_suite(self, root_dir: Path, suite: str) -> None:
        spec = ev.SUITE_SPECS[suite]
        out_dir = root_dir / spec["slot"]
        out_dir.mkdir(parents=True, exist_ok=True)
        _write_file(
            str(out_dir / "evidence_verify.json"),
            json.dumps({"status": "PASS", "errors": [], "marker_checks": {}, "artifact_checks": {}}),
        )
        ev.write_suite_evidence(
            suite=suite,
            out_dir=str(out_dir),
            sha=self.sha,
            tree_sha=self.tree,
            run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            event="push",
            ref="master",
            pr_head_sha="",
            job_status="success",
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
            verify_outcome="success",
            build_sec=120,
            bootstatus_sec=30,
            drive_sec=65,
        )

    def _seed_build_release(self, root_dir: Path, *, job_name: str = "ios-build-release") -> None:
        _write_file(
            str(root_dir / "build_release" / "gate_evidence.json"),
            json.dumps(
                {
                    "job": job_name,
                    "sha": self.sha,
                    "tree_sha": self.tree,
                    "run_id": self.run_id,
                    "status": "PASS",
                    "steps": {"build_ios_release": "success"},
                }
            ),
        )

    def test_partial_rerun_old_failed_preserved_and_reversed_smaller_attempt2_id_passes(self) -> None:
        """Reproduces Run 53057573304: attempt1 B failed with ID 18369920090,
        attempt2 B passed with SMALLER ID 18369308477, while A/build-release/sim-build
        retained attempt1 outputs. Exact ID download succeeds without overwriting attempt1."""
        store = self.root / "artifact_store"

        # Attempt 1 retained passing artifacts
        id_build_rel = "18369100001"
        id_sim_build = "18369100002"
        id_group_a = "18369100003"
        # Attempt 1 FAILED Group B (larger ID) vs Attempt 2 PASS Group B (smaller ID!)
        id_group_b_attempt1_fail = "18369920090"
        id_group_b_attempt2_pass = "18369308477"
        self.assertLess(int(id_group_b_attempt2_pass), int(id_group_b_attempt1_fail))

        self._seed_build_release(store / id_build_rel)
        for s in ("smb_align", "smb_modal_keyboard", "subtitle_layout"):
            self._seed_pass_suite(store / id_group_a, s)

        # Attempt 1 Group B failed artifact (playback_progress FAIL, clip_save absent)
        ev.write_suite_evidence(
            suite="playback_progress",
            out_dir=str(store / id_group_b_attempt1_fail / "playback_progress"),
            sha=self.sha,
            tree_sha=self.tree,
            run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            event="push",
            ref="master",
            pr_head_sha="",
            job_status="failure",
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="failure",
            verify_outcome="skipped",
            build_sec=120,
            bootstatus_sec=30,
            drive_sec=330,
        )

        # Attempt 2 Group B passing artifact (both playback_progress & clip_save PASS)
        for s in ("playback_progress", "clip_save"):
            self._seed_pass_suite(store / id_group_b_attempt2_pass, s)

        needs_rerun = {
            "ios-build-release": {
                "result": "success",
                "outputs": {"evidence_artifact_id": id_build_rel},
            },
            "ios-sim-build": {
                "result": "success",
                "outputs": {"bundle_artifact_id": id_sim_build},
            },
            "ios-e2e-group-a": {
                "result": "success",
                "outputs": {"evidence_artifact_id": id_group_a},
            },
            "ios-e2e-group-b": {
                "result": "success",
                "outputs": {"evidence_artifact_id": id_group_b_attempt2_pass},
            },
        }

        # Simulate exact artifact-ids download into fresh aggregator workspace
        agg_dir = self.root / "agg_attempt2"
        resolved_ids, id_errs = ev.resolve_producer_artifact_ids(
            needs_rerun,
            [
                ("ios-build-release", "evidence_artifact_id"),
                ("ios-sim-build", "bundle_artifact_id"),
                ("ios-e2e-group-a", "evidence_artifact_id"),
                ("ios-e2e-group-b", "evidence_artifact_id"),
            ],
        )
        self.assertEqual(id_errs, [])
        for producer in ("ios-build-release", "ios-e2e-group-a", "ios-e2e-group-b"):
            shutil.copytree(store / resolved_ids[producer], agg_dir, dirs_exist_ok=True)

        summary = ev.aggregate_ios(
            needs_json=json.dumps(needs_rerun),
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            pr_head_sha="",
            base_dir=str(agg_dir),
            group2_file_present=True,
            require_sim_build_job=True,
            require_producer_artifact_ids=True,
            summary_out=str(agg_dir / "ios_gate_summary.json"),
        )
        self.assertEqual(summary["status"], "PASS", summary["failures"])
        self.assertEqual(
            summary["producer_artifact_ids"],
            {
                "ios-build-release": id_build_rel,
                "ios-sim-build": id_sim_build,
                "ios-e2e-group-a": id_group_a,
                "ios-e2e-group-b": id_group_b_attempt2_pass,
            },
        )

        # Attempt 1 failed artifact MUST remain completely untouched/preserved!
        a1_ev = json.loads(
            (store / id_group_b_attempt1_fail / "playback_progress" / "gate_evidence.json").read_text(
                encoding="utf-8"
            )
        )
        self.assertEqual(a1_ev["status"], "FAIL")

        # Contrast: if stale attempt1 artifact 18369920090 were downloaded, gate fails closed.
        stale_dir = self.root / "agg_stale_attempt1"
        shutil.copytree(store / id_build_rel, stale_dir, dirs_exist_ok=True)
        shutil.copytree(store / id_group_a, stale_dir, dirs_exist_ok=True)
        shutil.copytree(store / id_group_b_attempt1_fail, stale_dir, dirs_exist_ok=True)
        stale_summary = ev.aggregate_ios(
            needs_json=json.dumps(needs_rerun),
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            pr_head_sha="",
            base_dir=str(stale_dir),
            group2_file_present=True,
            require_sim_build_job=True,
            require_producer_artifact_ids=True,
            summary_out=str(stale_dir / "ios_gate_summary.json"),
        )
        self.assertEqual(stale_summary["status"], "FAIL")
        self.assertTrue(any("playback_progress" in f for f in stale_summary["failures"]))
        self.assertTrue(any("clip_save" in f for f in stale_summary["failures"]))

    def test_missing_non_numeric_reused_skipped_failed_wrong_sha_run_negative_controls(self) -> None:
        base = self.root / "neg_base"
        self._seed_build_release(base)
        for s in ev.SUITE_SPECS:
            self._seed_pass_suite(base, s)

        def _base_needs() -> dict:
            return {
                "ios-build-release": {"result": "success", "outputs": {"evidence_artifact_id": "101"}},
                "ios-sim-build": {"result": "success", "outputs": {"bundle_artifact_id": "102"}},
                "ios-e2e-group-a": {"result": "success", "outputs": {"evidence_artifact_id": "103"}},
                "ios-e2e-group-b": {"result": "success", "outputs": {"evidence_artifact_id": "104"}},
            }

        # 1. Missing / empty / non-numeric / zero / negative artifact IDs must FAIL closed.
        for bad_val in (None, "", "   ", "not-a-number", "0", "-42", "12.34"):
            n = _base_needs()
            if bad_val is None:
                n["ios-e2e-group-b"].pop("outputs")
            else:
                n["ios-e2e-group-b"]["outputs"]["evidence_artifact_id"] = bad_val
            res = ev.aggregate_ios(
                needs_json=json.dumps(n),
                expected_sha=self.sha,
                expected_tree=self.tree,
                expected_run_id=self.run_id,
                run_url="https://example.invalid",
                pr_head_sha="",
                base_dir=str(base),
                group2_file_present=True,
                require_sim_build_job=True,
                require_producer_artifact_ids=True,
                summary_out=str(self.root / "neg_bad_id.json"),
            )
            self.assertEqual(res["status"], "FAIL", f"bad_val={bad_val!r} should fail")
            self.assertTrue(any("evidence_artifact_id" in f for f in res["failures"]))

        # 2. Reused duplicate artifact ID across two distinct producer jobs must FAIL closed.
        n_dup = _base_needs()
        n_dup["ios-e2e-group-b"]["outputs"]["evidence_artifact_id"] = "103"
        res_dup = ev.aggregate_ios(
            needs_json=json.dumps(n_dup),
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            run_url="https://example.invalid",
            pr_head_sha="",
            base_dir=str(base),
            group2_file_present=True,
            require_sim_build_job=True,
            require_producer_artifact_ids=True,
            summary_out=str(self.root / "neg_dup.json"),
        )
        self.assertEqual(res_dup["status"], "FAIL")
        self.assertTrue(any("reused duplicate artifact_id" in f for f in res_dup["failures"]))

        # 3. Skipped or failed required producer must FAIL closed even with valid files + IDs.
        for bad_state in ("skipped", "failure"):
            n_st = _base_needs()
            n_st["ios-e2e-group-b"]["result"] = bad_state
            res_st = ev.aggregate_ios(
                needs_json=json.dumps(n_st),
                expected_sha=self.sha,
                expected_tree=self.tree,
                expected_run_id=self.run_id,
                run_url="https://example.invalid",
                pr_head_sha="",
                base_dir=str(base),
                group2_file_present=True,
                require_sim_build_job=True,
                require_producer_artifact_ids=True,
                summary_out=str(self.root / f"neg_{bad_state}.json"),
            )
            self.assertEqual(res_st["status"], "FAIL")
            self.assertTrue(any(bad_state in f for f in res_st["failures"]))

        # 4. Wrong SHA or wrong run_id must FAIL closed even with valid numeric artifact IDs.
        res_wrong_sha = ev.aggregate_ios(
            needs_json=json.dumps(_base_needs()),
            expected_sha="0" * 40,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            run_url="https://example.invalid",
            pr_head_sha="",
            base_dir=str(base),
            group2_file_present=True,
            require_sim_build_job=True,
            require_producer_artifact_ids=True,
            summary_out=str(self.root / "neg_wrong_sha.json"),
        )
        self.assertEqual(res_wrong_sha["status"], "FAIL")
        self.assertTrue(any("sha mismatch" in f for f in res_wrong_sha["failures"]))

        res_wrong_run = ev.aggregate_ios(
            needs_json=json.dumps(_base_needs()),
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id="99999999999",
            run_url="https://example.invalid",
            pr_head_sha="",
            base_dir=str(base),
            group2_file_present=True,
            require_sim_build_job=True,
            require_producer_artifact_ids=True,
            summary_out=str(self.root / "neg_wrong_run.json"),
        )
        self.assertEqual(res_wrong_run["status"], "FAIL")
        self.assertTrue(any("run_id mismatch" in f for f in res_wrong_run["failures"]))

    def test_selective_scope_requires_only_active_producer_artifact_ids(self) -> None:
        base = self.root / "scoped"
        self._seed_build_release(base)
        self._seed_pass_suite(base, "smb_align")

        needs_scoped = {
            "ios-build-release": {"result": "success", "outputs": {"evidence_artifact_id": "201"}},
            "ios-sim-build": {"result": "success", "outputs": {"bundle_artifact_id": "202"}},
            "ios-e2e-group-a": {"result": "success", "outputs": {"evidence_artifact_id": "203"}},
            "ios-e2e-group-b": {"result": "skipped", "outputs": {}},
        }
        res_ok = ev.aggregate_ios(
            needs_json=json.dumps(needs_scoped),
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            run_url="https://example.invalid",
            pr_head_sha="",
            base_dir=str(base),
            group2_file_present=True,
            required_suites=["smb_align"],
            require_sim_build_job=True,
            require_producer_artifact_ids=True,
            summary_out=str(self.root / "scoped_ok.json"),
        )
        self.assertEqual(res_ok["status"], "PASS", res_ok["failures"])
        self.assertNotIn("ios-e2e-group-b", res_ok["producer_artifact_ids"])

        # Missing active ios-sim-build bundle_artifact_id MUST still fail closed!
        needs_scoped["ios-sim-build"]["outputs"]["bundle_artifact_id"] = ""
        res_bad = ev.aggregate_ios(
            needs_json=json.dumps(needs_scoped),
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            run_url="https://example.invalid",
            pr_head_sha="",
            base_dir=str(base),
            group2_file_present=True,
            required_suites=["smb_align"],
            require_sim_build_job=True,
            require_producer_artifact_ids=True,
            summary_out=str(self.root / "scoped_bad.json"),
        )
        self.assertEqual(res_bad["status"], "FAIL")
        self.assertTrue(any("bundle_artifact_id" in f for f in res_bad["failures"]))

    def test_windows_gate_and_sim_bundle_artifact_id_controls(self) -> None:
        ev_file = self.root / "win" / "windows_build_evidence.json"
        _write_file(
            str(ev_file),
            json.dumps(
                {
                    "status": "PASS",
                    "sha": self.sha,
                    "tree_sha": self.tree,
                    "run_id": self.run_id,
                }
            ),
        )
        needs_win = {
            "scope": {"result": "success"},
            "verify": {"result": "success"},
            "windows-build-test": {
                "result": "success",
                "outputs": {"evidence_artifact_id": "301"},
            },
        }
        ok_win = sim_bundle.aggregate_windows_gate(
            needs_json=json.dumps(needs_win),
            run_windows=True,
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            evidence_path=ev_file,
            repo_root=self.root,
            require_artifact_id=True,
        )
        self.assertEqual(ok_win["status"], "PASS", ok_win["errors"])
        self.assertEqual(ok_win["producer_artifact_ids"], {"windows-build-test": "301"})

        needs_win["windows-build-test"]["outputs"]["evidence_artifact_id"] = "bad_id"
        bad_win = sim_bundle.aggregate_windows_gate(
            needs_json=json.dumps(needs_win),
            run_windows=True,
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            evidence_path=ev_file,
            repo_root=self.root,
            require_artifact_id=True,
        )
        self.assertEqual(bad_win["status"], "FAIL")
        self.assertTrue(any("evidence_artifact_id" in e for e in bad_win["errors"]))

        # unpack_and_verify_sim_bundle rejects missing/non-numeric artifact_id when required
        app_dir = self.root / "Runner.app"
        _write_file(str(app_dir / "Info.plist"), "<plist/>")
        drv = self.root / "driver_exe"
        _write_file(str(drv), b"x" * 4096)
        bts = self.root / "build_timeout_summary.json"
        _write_file(str(bts), json.dumps({"status": "ok", "exit_code": 0}))
        b_out = self.root / "bundle"
        sim_bundle.pack_sim_bundle(
            app_dir=app_dir,
            driver_exe=drv,
            build_timeout_summary=bts,
            out_dir=b_out,
            sha=self.sha,
            tree_sha=self.tree,
            run_id=self.run_id,
            build_sec=10,
        )
        unp_bad = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=b_out,
            unpack_dir=self.root / "unp_bad",
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            artifact_id="",
            require_artifact_id=True,
        )
        self.assertFalse(unp_bad["verified"])
        self.assertTrue(any("bundle_artifact_id" in e for e in unp_bad["errors"]))

        unp_ok = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=b_out,
            unpack_dir=self.root / "unp_ok",
            expected_sha=self.sha,
            expected_tree=self.tree,
            expected_run_id=self.run_id,
            artifact_id="987654321",
            require_artifact_id=True,
        )
        self.assertTrue(unp_ok["verified"], unp_ok["errors"])

    def test_workflows_use_immutable_attempt_names_exact_artifact_ids_and_no_overwrite(self) -> None:
        repo_root = Path(__file__).resolve().parents[3]
        ci_text = (repo_root / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
        rel_text = (repo_root / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")

        for wf_name, text in (("ci.yml", ci_text), ("release.yml", rel_text)):
            self.assertNotIn(
                "overwrite: true",
                text,
                f"{wf_name} must NEVER overwrite/delete prior attempt artifacts",
            )

        # ci.yml exact artifact-id handoffs + immutable attempt names + preserved package names
        for token in (
            "scope_plan_artifact_id: ${{ steps.upload_scope_plan.outputs.artifact-id }}",
            "name: echo-ci-scope-plan-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "artifact-ids: ${{ needs.scope.outputs.scope_plan_artifact_id }}",
            "name: echo-windows-build-evidence-${{ env.BUILD_SHORT_SHA || github.run_id }}-attempt${{ github.run_attempt }}",
            "artifact-ids: ${{ needs.windows-build-test.outputs.evidence_artifact_id }}",
            "name: echo-ios-gate-build-release-${{ env.SHORT_SHA || github.run_id }}-attempt${{ github.run_attempt }}",
            "name: echo-ios-sim-bundle-${{ env.SHORT_SHA }}-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "artifact-ids: ${{ needs.ios-sim-build.outputs.bundle_artifact_id }}",
            "name: echo-ios-module-${{ matrix.module }}-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "pattern: echo-ios-module-*-${{ github.run_id }}-attempt*",
            "select-latest-module-evidence",
            "--per-module-ios-job ios-e2e-module-test",
            "name: echo-windows-libmpv-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "artifact-ids: ${{ needs.windows-build-test.outputs.libmpv_artifact_id }}",
            "--windows-module-job windows-module-test",
            "artifact-ids: ${{ needs.ios-build-release.outputs.evidence_artifact_id }}",
            "--require-producer-artifact-ids",
            "--require-artifact-id",
            # Preserved external preview/visual artifact names
            "name: echo-speak-dev-windows-x64-${{ env.SHORT_SHA }}",
            "name: echo-speak-dev-ios-unsigned-${{ env.SHORT_SHA }}",
            "name: echo-speak-smb-modal-keyboard-ios-sim-evidence",
        ):
            self.assertIn(token, ci_text, f"ci.yml missing expected token: {token}")

        # ci.yml must NOT contain legacy Group A / Group B job names
        self.assertNotIn("ios-e2e-group-a", ci_text)
        self.assertNotIn("ios-e2e-group-b", ci_text)

        # release.yml exact artifact-id handoffs + immutable attempt names + no blanket download-all
        for token in (
            "report_artifact_id: ${{ steps.upload_release_verify_report.outputs.artifact-id }}",
            "name: release-windows-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "name: release-ios-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "name: release-ios-gate-build-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "name: release-ios-sim-bundle-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "name: release-ios-e2e-group-a-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "name: release-ios-e2e-group-b-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "name: release-ios-e2e-summary-${{ github.run_id }}-attempt${{ github.run_attempt }}",
            "artifact-ids: ${{ needs.package-ios.outputs.evidence_artifact_id }}",
            "artifact-ids: ${{ needs.ios-e2e-group-a.outputs.evidence_artifact_id }}",
            "artifact-ids: ${{ needs.ios-e2e-group-b.outputs.evidence_artifact_id }}",
            "artifact-ids: ${{ needs.package-windows.outputs.artifact_id }}",
            "artifact-ids: ${{ needs.package-ios.outputs.ipa_artifact_id }}",
            "artifact-ids: ${{ needs.verify-ios-e2e.outputs.summary_artifact_id }}",
            "id: download_verify_report",
            "if: ${{ !cancelled() && needs.verify.outputs.report_artifact_id != '' }}",
            "artifact-ids: ${{ needs.verify.outputs.report_artifact_id }}",
            "path: dist/triage_in/verify",
            "id: download_ios_e2e_summary",
            "if: ${{ !cancelled() && needs.verify-ios-e2e.outputs.summary_artifact_id != '' }}",
            "path: dist/triage_in/ios_e2e",
            "DOWNLOAD_VERIFY_OUTCOME: ${{ steps.download_verify_report.outcome }}",
            "DOWNLOAD_IOS_OUTCOME: ${{ steps.download_ios_e2e_summary.outcome }}",
            "--ios-summary dist/triage_in/ios_e2e/ios_gate_summary.json",
            "--unit-report dist/triage_in/verify/scoped_test_report.json",
            '--unit-download-outcome "${DOWNLOAD_VERIFY_OUTCOME}"',
            '--ios-download-outcome "${DOWNLOAD_IOS_OUTCOME}"',
            "--require-producer-artifact-ids",
            "--require-artifact-id",
            # Public GitHub Release asset filenames remain unchanged
            'win_zip="dist/EchoSpeak-${tag}-windows-x64.zip"',
            'ios_ipa="dist/EchoSpeak-${tag}-ios-unsigned.ipa"',
        ):
            self.assertIn(token, rel_text, f"release.yml missing expected token: {token}")

        # Ensure release.yml has ZERO blanket download-artifact@v4 steps without artifact-ids
        rel_lines = rel_text.splitlines()
        for idx, line in enumerate(rel_lines):
            if "uses: actions/download-artifact@v4" in line:
                window = "\n".join(rel_lines[idx : idx + 8])
                self.assertIn(
                    "artifact-ids:",
                    window,
                    f"release.yml line {idx + 1} download-artifact@v4 must bind exact artifact-ids (never blanket download-all)",
                )
                self.assertNotIn(
                    "\n          name:",
                    window,
                    f"release.yml line {idx + 1} download-artifact@v4 must not use mutable name lookup",
                )
                self.assertIn(
                    "merge-multiple: true",
                    window,
                    f"release.yml line {idx + 1} download-artifact@v4 with artifact-ids must set merge-multiple: true",
                )

    def test_release_failure_triage_exact_ids_isolated_dirs_no_stale_ios_misattribution(self) -> None:
        """Real counterexample: attempt1 verify-ios-e2e FAILED (id=19000999),
        attempt2 verify-ios-e2e PASSED (smaller id=19000111), and package-windows
        FAILED on attempt2. Triage downloads ONLY attempt2 exact IDs into isolated
        directories, attributes ONLY package-windows, and preserves attempt1 fail."""
        store = self.root / "triage_store"
        id_ios_attempt1_fail = "19000999"
        id_ios_attempt2_pass = "19000111"
        id_verify_attempt1_pass = "19000050"
        self.assertLess(int(id_ios_attempt2_pass), int(id_ios_attempt1_fail))

        _write_file(
            str(store / id_ios_attempt1_fail / "ios_gate_summary.json"),
            json.dumps(
                {
                    "sha": self.sha,
                    "run_id": self.run_id,
                    "status": "FAIL",
                    "gates": {
                        "playback_progress": {"verified": False, "errors": ["attempt1 timeout"]},
                    },
                }
            ),
        )
        _write_file(
            str(store / id_ios_attempt2_pass / "ios_gate_summary.json"),
            json.dumps(
                {
                    "sha": self.sha,
                    "run_id": self.run_id,
                    "status": "PASS",
                    "gates": {
                        "playback_progress": {"verified": True, "errors": []},
                    },
                }
            ),
        )
        _write_file(
            str(store / id_verify_attempt1_pass / "scoped_test_report.json"),
            json.dumps({"status": "PASS", "failed_modules": []}),
        )

        needs_attempt2 = {
            "verify": {"result": "success", "outputs": {"report_artifact_id": id_verify_attempt1_pass}},
            "verify-backend": {"result": "success"},
            "package-windows": {"result": "failure"},
            "package-ios": {"result": "success"},
            "ios-sim-build": {"result": "success"},
            "ios-e2e-group-a": {"result": "success"},
            "ios-e2e-group-b": {"result": "success"},
            "verify-ios-e2e": {
                "result": "success",
                "outputs": {"summary_artifact_id": id_ios_attempt2_pass},
            },
        }

        # Download ONLY the exact producer artifact-ids into separate dirs (never blanket all!)
        triage_in = self.root / "triage_in"
        verify_dir = triage_in / "verify"
        ios_dir = triage_in / "ios_e2e"
        shutil.copytree(store / needs_attempt2["verify"]["outputs"]["report_artifact_id"], verify_dir)
        shutil.copytree(store / needs_attempt2["verify-ios-e2e"]["outputs"]["summary_artifact_id"], ios_dir)

        triage = scoped_runner.build_release_triage(
            tag="v0.2.9",
            sha=self.sha,
            run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            needs_json=json.dumps(needs_attempt2),
            ios_summary_path=str(ios_dir / "ios_gate_summary.json"),
            unit_report_path=str(verify_dir / "scoped_test_report.json"),
        )
        self.assertEqual(triage["failed_jobs"], ["package-windows"])
        sources = [a["source"] for a in triage["attributions"]]
        self.assertEqual(sources, ["package-windows"])
        self.assertEqual(triage["missing_reports"], [])
        self.assertEqual(triage["report_sources"]["verify"]["artifact_id"], id_verify_attempt1_pass)
        self.assertEqual(triage["report_sources"]["verify-ios-e2e"]["artifact_id"], id_ios_attempt2_pass)
        # Attempt 1 failed summary remains untouched in artifact store
        self.assertEqual(
            json.loads((store / id_ios_attempt1_fail / "ios_gate_summary.json").read_text(encoding="utf-8"))["status"],
            "FAIL",
        )

        # Negative control 1: even if stale attempt1 FAIL summary were manually placed on disk
        # while verify-ios-e2e succeeded on attempt2, triage MUST NOT misattribute to iOS!
        triage_stale_guard = scoped_runner.build_release_triage(
            tag="v0.2.9",
            sha=self.sha,
            run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            needs_json=json.dumps(needs_attempt2),
            ios_summary_path=str(store / id_ios_attempt1_fail / "ios_gate_summary.json"),
            unit_report_path=str(verify_dir / "scoped_test_report.json"),
        )
        self.assertEqual([a["source"] for a in triage_stale_guard["attributions"]], ["package-windows"])

        # Negative control 2: when verify & verify-ios-e2e fail and their report files are missing
        # (e.g. empty artifact-id skipped download), triage explicitly reports missing_reports
        # and still preserves fallback job attributions!
        needs_missing = {
            "verify": {"result": "failure", "outputs": {"report_artifact_id": ""}},
            "verify-ios-e2e": {"result": "failure", "outputs": {"summary_artifact_id": ""}},
        }
        triage_missing = scoped_runner.build_release_triage(
            tag="v0.2.9",
            sha=self.sha,
            run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            needs_json=json.dumps(needs_missing),
            ios_summary_path=str(self.root / "absent" / "ios_gate_summary.json"),
            unit_report_path=str(self.root / "absent" / "scoped_test_report.json"),
        )
        self.assertIn("verify:scoped_test_report.json", triage_missing["missing_reports"])
        self.assertIn("verify-ios-e2e:ios_gate_summary.json", triage_missing["missing_reports"])
        self.assertEqual(triage_missing["report_sources"]["verify"]["status"], "missing")
        self.assertEqual(triage_missing["report_sources"]["verify-ios-e2e"]["status"], "missing")
        self.assertEqual(
            {a["source"] for a in triage_missing["attributions"]},
            {"verify", "verify-ios-e2e"},
        )

        # Negative control 3: wrong SHA / wrong run_id on ios_gate_summary.json is rejected explicitly
        triage_wrong_run = scoped_runner.build_release_triage(
            tag="v0.2.9",
            sha=self.sha,
            run_id="99999999999",
            run_url="https://example.invalid/runs/99999999999",
            needs_json=json.dumps({"verify-ios-e2e": {"result": "failure"}}),
            ios_summary_path=str(store / id_ios_attempt1_fail / "ios_gate_summary.json"),
            unit_report_path=None,
        )
        self.assertEqual(triage_wrong_run["report_sources"]["verify-ios-e2e"]["status"], "mismatched_run_id")
        self.assertIn(
            "verify-ios-e2e:ios_gate_summary.json(mismatched_run_id)",
            triage_wrong_run["missing_reports"],
        )

    def test_release_failure_triage_control_flow_and_continue_on_error_allowlist(self) -> None:
        """Verify diagnostic download failure isolation in release-failure-triage ONLY,
        while publish-release and every mandatory gate job strictly forbid continue-on-error."""
        repo_root = Path(__file__).resolve().parents[3]
        ci_text = (repo_root / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")
        rel_text = (repo_root / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")

        self.assertNotIn(
            "continue-on-error",
            ci_text,
            "ci.yml must never set continue-on-error",
        )

        # Slice release.yml by top-level job under `jobs:`
        job_blocks: dict[str, list[str]] = {}
        in_jobs = False
        current_job: str | None = None
        for line in rel_text.splitlines():
            if line == "jobs:":
                in_jobs = True
                continue
            if not in_jobs:
                continue
            if line and not line.startswith(" ") and not line.startswith("#"):
                break
            if line.startswith("  ") and not line.startswith("   ") and line.rstrip().endswith(":"):
                current_job = line.strip()[:-1]
                job_blocks[current_job] = [line]
            elif current_job is not None:
                job_blocks[current_job].append(line)

        mandatory_jobs = {
            "verify",
            "verify-backend",
            "package-windows",
            "package-ios",
            "ios-sim-build",
            "ios-e2e-group-a",
            "ios-e2e-group-b",
            "verify-ios-e2e",
            "publish-release",
        }
        self.assertTrue(mandatory_jobs.issubset(job_blocks.keys()))
        self.assertIn("release-failure-triage", job_blocks)

        for job_name in mandatory_jobs:
            block_text = "\n".join(job_blocks[job_name])
            self.assertNotIn(
                "continue-on-error",
                block_text,
                f"release.yml mandatory job '{job_name}' must NEVER set continue-on-error",
            )

        # Inside release-failure-triage, continue-on-error is allowed ONLY on the two exact
        # diagnostic download steps, NEVER at job level or on Emit/Upload.
        triage_lines = job_blocks["release-failure-triage"]
        coe_steps: list[str] = []
        current_step_id = "<job-level>"
        for line in triage_lines:
            stripped = line.strip()
            if stripped.startswith("- id:"):
                current_step_id = stripped.split(":", 1)[1].strip()
            elif stripped.startswith("- name:") or stripped.startswith("- uses:"):
                current_step_id = stripped
            elif "continue-on-error" in stripped:
                coe_steps.append(current_step_id)

        self.assertEqual(
            coe_steps,
            ["download_verify_report", "download_ios_e2e_summary"],
            f"continue-on-error in release-failure-triage must be restricted strictly to the two exact download steps; found: {coe_steps}",
        )

        triage_text = "\n".join(triage_lines)
        # Emit must run independently via !cancelled() and read .outcome (not .conclusion)
        self.assertIn("if: ${{ !cancelled() }}", triage_text)
        self.assertIn("steps.download_verify_report.outcome", triage_text)
        self.assertIn("steps.download_ios_e2e_summary.outcome", triage_text)
        self.assertNotIn("steps.download_verify_report.conclusion", triage_text)
        self.assertNotIn("steps.download_ios_e2e_summary.conclusion", triage_text)

    def test_release_failure_triage_download_failure_isolates_sibling_and_ignores_partial_files(
        self,
    ) -> None:
        """When one exact artifact-id download fails (expired/404/network), triage MUST:
        1) NOT parse any partial/corrupt file left in that directory,
        2) Explicitly report the failed artifact_id and download_failure in report_sources + missing_reports,
        3) Still parse the independent sibling producer report cleanly, and
        4) Preserve fallback job attribution and untouched old artifacts."""
        store = self.root / "triage_dl_fail_store"
        id_verify_failed_dl = "19000777"
        id_ios_ok_dl = "19000888"
        id_verify_ok_dl = "19000555"
        id_ios_failed_dl = "19000999"

        # Case A: verify download FAILED (non-empty ID) with a misleading partial file on disk,
        # while sibling verify-ios-e2e download SUCCEEDED with valid clip_save FAIL summary.
        partial_verify_path = store / "case_a" / "verify" / "scoped_test_report.json"
        _write_file(
            str(partial_verify_path),
            json.dumps({"status": "FAIL", "failed_modules": ["bogus_partial_module"]}),
        )
        valid_ios_path = store / "case_a" / "ios_e2e" / "ios_gate_summary.json"
        _write_file(
            str(valid_ios_path),
            json.dumps(
                {
                    "sha": self.sha,
                    "run_id": self.run_id,
                    "status": "FAIL",
                    "gates": {
                        "clip_save": {"verified": False, "errors": ["real clip_save failure"]},
                    },
                }
            ),
        )
        needs_a = {
            "verify": {"result": "failure", "outputs": {"report_artifact_id": id_verify_failed_dl}},
            "verify-ios-e2e": {"result": "failure", "outputs": {"summary_artifact_id": id_ios_ok_dl}},
            "package-windows": {"result": "success"},
        }
        triage_a = scoped_runner.build_release_triage(
            tag="v0.2.9",
            sha=self.sha,
            run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            needs_json=json.dumps(needs_a),
            unit_report_path=str(partial_verify_path),
            ios_summary_path=str(valid_ios_path),
            unit_download_outcome="failure",
            ios_download_outcome="success",
        )
        self.assertEqual(triage_a["report_sources"]["verify"]["status"], "download_failure")
        self.assertEqual(triage_a["report_sources"]["verify"]["download_outcome"], "failure")
        self.assertEqual(triage_a["report_sources"]["verify"]["artifact_id"], id_verify_failed_dl)
        self.assertIn(
            f"verify:scoped_test_report.json(download_failure,artifact_id={id_verify_failed_dl})",
            triage_a["missing_reports"],
        )
        # Misleading partial file MUST NOT be parsed
        failed_items_a = [a["failed_item"] for a in triage_a["attributions"]]
        self.assertNotIn("bogus_partial_module", failed_items_a)
        # Fallback verify attribution + real sibling clip_save attribution both present
        self.assertIn("verify", failed_items_a)
        self.assertIn("clip_save", failed_items_a)
        self.assertEqual(triage_a["report_sources"]["verify-ios-e2e"]["status"], "loaded")

        # Case B (symmetric): verify download SUCCEEDED (packages/feature_player failed),
        # while verify-ios-e2e download FAILED (non-empty ID) with a misleading partial file on disk.
        valid_verify_path = store / "case_b" / "verify" / "scoped_test_report.json"
        _write_file(
            str(valid_verify_path),
            json.dumps({"status": "FAIL", "failed_modules": ["packages/feature_player"]}),
        )
        partial_ios_path = store / "case_b" / "ios_e2e" / "ios_gate_summary.json"
        _write_file(
            str(partial_ios_path),
            json.dumps(
                {
                    "sha": self.sha,
                    "run_id": self.run_id,
                    "status": "FAIL",
                    "gates": {
                        "smb_align": {"verified": False, "errors": ["partial garbage"]},
                    },
                }
            ),
        )
        needs_b = {
            "verify": {"result": "failure", "outputs": {"report_artifact_id": id_verify_ok_dl}},
            "verify-ios-e2e": {"result": "failure", "outputs": {"summary_artifact_id": id_ios_failed_dl}},
        }
        triage_b = scoped_runner.build_release_triage(
            tag="v0.2.9",
            sha=self.sha,
            run_id=self.run_id,
            run_url=f"https://example.invalid/runs/{self.run_id}",
            needs_json=json.dumps(needs_b),
            unit_report_path=str(valid_verify_path),
            ios_summary_path=str(partial_ios_path),
            unit_download_outcome="success",
            ios_download_outcome="failure",
        )
        self.assertEqual(triage_b["report_sources"]["verify"]["status"], "loaded")
        self.assertEqual(triage_b["report_sources"]["verify-ios-e2e"]["status"], "download_failure")
        self.assertEqual(triage_b["report_sources"]["verify-ios-e2e"]["download_outcome"], "failure")
        self.assertEqual(triage_b["report_sources"]["verify-ios-e2e"]["artifact_id"], id_ios_failed_dl)
        self.assertIn(
            f"verify-ios-e2e:ios_gate_summary.json(download_failure,artifact_id={id_ios_failed_dl})",
            triage_b["missing_reports"],
        )
        failed_items_b = [a["failed_item"] for a in triage_b["attributions"]]
        self.assertNotIn("smb_align", failed_items_b)
        self.assertIn("packages/feature_player", failed_items_b)
        self.assertIn("verify-ios-e2e", failed_items_b)

        # Case C: CLI `triage` end-to-end with skipped verify download (stale file ignored) +
        # failed iOS download -> both JSON and GITHUB_STEP_SUMMARY explicitly surface missing IDs.
        out_json = store / "case_c" / "release_failure_triage.json"
        summary_md = store / "case_c" / "step_summary.md"
        needs_c = {
            "verify": {"result": "failure", "outputs": {"report_artifact_id": ""}},
            "verify-ios-e2e": {"result": "failure", "outputs": {"summary_artifact_id": "19000444"}},
        }
        prev_summary_env = os.environ.get("GITHUB_STEP_SUMMARY")
        os.environ["GITHUB_STEP_SUMMARY"] = str(summary_md)
        try:
            rc = scoped_runner.main(
                [
                    "triage",
                    "--tag",
                    "v0.2.9",
                    "--sha",
                    self.sha,
                    "--run-id",
                    self.run_id,
                    "--run-url",
                    f"https://example.invalid/runs/{self.run_id}",
                    "--needs-json",
                    json.dumps(needs_c),
                    "--unit-report",
                    str(partial_verify_path),
                    "--ios-summary",
                    str(partial_ios_path),
                    "--unit-download-outcome",
                    "skipped",
                    "--ios-download-outcome",
                    "failure",
                    "--out-json",
                    str(out_json),
                ]
            )
        finally:
            if prev_summary_env is None:
                os.environ.pop("GITHUB_STEP_SUMMARY", None)
            else:
                os.environ["GITHUB_STEP_SUMMARY"] = prev_summary_env

        self.assertEqual(rc, 0)
        payload_c = json.loads(out_json.read_text(encoding="utf-8"))
        self.assertEqual(payload_c["report_sources"]["verify"]["status"], "unavailable_no_artifact_id")
        self.assertEqual(payload_c["report_sources"]["verify-ios-e2e"]["status"], "download_failure")
        self.assertNotIn("bogus_partial_module", [a["failed_item"] for a in payload_c["attributions"]])
        self.assertNotIn("smb_align", [a["failed_item"] for a in payload_c["attributions"]])
        self.assertIn(
            "verify:scoped_test_report.json(unavailable,artifact_id=none)",
            payload_c["missing_reports"],
        )
        self.assertIn(
            "verify-ios-e2e:ios_gate_summary.json(download_failure,artifact_id=19000444)",
            payload_c["missing_reports"],
        )
        summary_text = summary_md.read_text(encoding="utf-8")
        self.assertIn("19000444", summary_text)
        self.assertIn("download_failure", summary_text)
        self.assertIn("unavailable_no_artifact_id", summary_text)

    def test_per_module_ios_matrix_aggregation_pass_and_fail_closed(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            base = Path(td) / "per_mod_ios"
            sha = "a" * 40
            tree = "b" * 40
            run_id = "555001"
            slot_dir = base / "group1_smb_align"
            slot_dir.mkdir(parents=True)
            (slot_dir / "evidence_verify.json").write_text(
                json.dumps({"status": "PASS", "errors": []}),
                encoding="utf-8",
            )
            ev.write_suite_evidence(
                suite="smb_align",
                out_dir=str(slot_dir),
                sha=sha,
                tree_sha=tree,
                run_id=run_id,
                run_url="https://example.invalid/run/555001",
                event="pull_request",
                ref="feat/test",
                pr_head_sha=sha,
                job_status="success",
                build_outcome="success",
                bootstatus_outcome="success",
                drive_outcome="success",
                verify_outcome="success",
                build_sec=10,
                bootstatus_sec=10,
                drive_sec=10,
                job_name="ios-e2e-module-test",
            )
            needs_ok = json.dumps(
                {
                    "ios-sim-build": {"result": "success", "outputs": {"bundle_artifact_id": "12345"}},
                    "ios-e2e-module-test": {"result": "success"},
                }
            )
            ok_summary = ev.aggregate_ios(
                needs_json=needs_ok,
                expected_sha=sha,
                expected_tree=tree,
                expected_run_id=run_id,
                run_url="https://example.invalid/run/555001",
                pr_head_sha=sha,
                base_dir=str(base),
                group2_file_present=True,
                summary_out=str(base / "ok.json"),
                require_ios_release=False,
                required_suites=["smb_align"],
                require_sim_build_job=True,
                require_producer_artifact_ids=True,
                per_module_ios_job="ios-e2e-module-test",
            )
            self.assertEqual(ok_summary["status"], "PASS", ok_summary["failures"])

            needs_fail = json.dumps(
                {
                    "ios-sim-build": {"result": "success", "outputs": {"bundle_artifact_id": "12345"}},
                    "ios-e2e-module-test": {"result": "failure"},
                }
            )
            fail_summary = ev.aggregate_ios(
                needs_json=needs_fail,
                expected_sha=sha,
                expected_tree=tree,
                expected_run_id=run_id,
                run_url="https://example.invalid/run/555001",
                pr_head_sha=sha,
                base_dir=str(base),
                group2_file_present=True,
                summary_out=str(base / "fail.json"),
                require_ios_release=False,
                required_suites=["smb_align"],
                require_sim_build_job=True,
                require_producer_artifact_ids=True,
                per_module_ios_job="ios-e2e-module-test",
            )
            self.assertEqual(fail_summary["status"], "FAIL")

            wrong_job_summary = ev.aggregate_ios(
                needs_json=needs_ok,
                expected_sha=sha,
                expected_tree=tree,
                expected_run_id=run_id,
                run_url="https://example.invalid/run/555001",
                pr_head_sha=sha,
                base_dir=str(base),
                group2_file_present=True,
                summary_out=str(base / "wrong_job.json"),
                require_ios_release=False,
                required_suites=["smb_align"],
                require_sim_build_job=True,
                require_producer_artifact_ids=True,
                per_module_ios_job="other-job-name",
            )
            self.assertEqual(wrong_job_summary["status"], "FAIL")

    def test_select_latest_module_evidence_partial_rerun_and_negative_controls(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            staging = Path(td) / "staging"
            dest = Path(td) / "dest"
            run_id = "53313907637"
            # Attempt 1 has all 5 suites; playback_progress failed on attempt 1
            for suite, slot in (
                ("smb_align", "group1_smb_align"),
                ("smb_modal_keyboard", "group1_smb_modal_keyboard"),
                ("subtitle_layout", "group2_subtitle_layout"),
                ("clip_save", "group3_clip_save"),
                ("playback_progress", "playback_progress"),
            ):
                d = staging / f"echo-ios-module-{suite}-{run_id}-attempt1" / slot
                d.mkdir(parents=True)
                (d / "gate_evidence.json").write_text(
                    json.dumps({"attempt": 1, "suite": suite}),
                    encoding="utf-8",
                )
            # Attempt 2 re-ran ONLY playback_progress
            d2 = staging / f"echo-ios-module-playback_progress-{run_id}-attempt2" / "playback_progress"
            d2.mkdir(parents=True)
            (d2 / "gate_evidence.json").write_text(
                json.dumps({"attempt": 2, "suite": "playback_progress"}),
                encoding="utf-8",
            )
            # Foreign run_id must be ignored
            df = staging / "echo-ios-module-smb_align-99999999999-attempt9" / "group1_smb_align"
            df.mkdir(parents=True)
            (df / "gate_evidence.json").write_text(
                json.dumps({"attempt": 9, "suite": "smb_align"}),
                encoding="utf-8",
            )

            res = ev.select_latest_module_evidence(
                staging_dir=str(staging),
                dest_dir=str(dest),
                required_suites=[
                    "smb_align",
                    "smb_modal_keyboard",
                    "subtitle_layout",
                    "playback_progress",
                    "clip_save",
                ],
                expected_run_id=run_id,
                max_attempt=2,
            )
            self.assertEqual(res["status"], "PASS", res["errors"])
            self.assertEqual(res["selected"]["playback_progress"]["attempt"], 2)
            self.assertEqual(res["selected"]["smb_align"]["attempt"], 1)
            pb_data = json.loads((dest / "playback_progress" / "gate_evidence.json").read_text(encoding="utf-8"))
            self.assertEqual(pb_data["attempt"], 2)
            smb_data = json.loads((dest / "group1_smb_align" / "gate_evidence.json").read_text(encoding="utf-8"))
            self.assertEqual(smb_data["attempt"], 1)

            # Negative: missing required suite fails closed
            bad = ev.select_latest_module_evidence(
                staging_dir=str(staging),
                dest_dir=str(Path(td) / "dest_bad"),
                required_suites=["smb_align"],
                expected_run_id="11111111111",
                max_attempt=2,
            )
            self.assertEqual(bad["status"], "FAIL")
            self.assertTrue(any("smb_align" in e for e in bad["errors"]))

            # Negative: attempt 2 exists WITHOUT slot dir -> MUST FAIL (no silent fallback to attempt 1 PASS)
            staging_no_slot = Path(td) / "staging_no_slot"
            s1 = staging_no_slot / f"echo-ios-module-playback_progress-{run_id}-attempt1" / "playback_progress"
            s1.mkdir(parents=True)
            (s1 / "gate_evidence.json").write_text(json.dumps({"attempt": 1, "status": "PASS"}), encoding="utf-8")
            (staging_no_slot / f"echo-ios-module-playback_progress-{run_id}-attempt2").mkdir(parents=True)
            bad_no_slot = ev.select_latest_module_evidence(
                staging_dir=str(staging_no_slot),
                dest_dir=str(Path(td) / "dest_no_slot"),
                required_suites=["playback_progress"],
                expected_run_id=run_id,
                max_attempt=2,
            )
            self.assertEqual(bad_no_slot["status"], "FAIL")
            self.assertTrue(any("missing suite slot dir" in e for e in bad_no_slot["errors"]))

            # Negative: attempt 2 slot dir exists WITHOUT gate_evidence.json -> MUST FAIL (no fallback to attempt 1 PASS)
            s2_empty = staging_no_slot / f"echo-ios-module-playback_progress-{run_id}-attempt2" / "playback_progress"
            s2_empty.mkdir(parents=True)
            (s2_empty / "test.log").write_text("partial", encoding="utf-8")
            bad_no_ev = ev.select_latest_module_evidence(
                staging_dir=str(staging_no_slot),
                dest_dir=str(Path(td) / "dest_no_ev"),
                required_suites=["playback_progress"],
                expected_run_id=run_id,
                max_attempt=2,
            )
            self.assertEqual(bad_no_ev["status"], "FAIL")
            self.assertTrue(any("missing gate_evidence.json" in e for e in bad_no_ev["errors"]))


if __name__ == "__main__":
    unittest.main()
