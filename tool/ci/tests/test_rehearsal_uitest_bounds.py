#!/usr/bin/env python3
"""Tests for bounded `run_uitest_method` execution and fail-closed aggregation."""

from __future__ import annotations

import json
import os
import re
import stat
import subprocess
import sys
import tempfile
import unittest

_REPO_ROOT = os.path.dirname(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
)
_REHEARSAL_SH = os.path.join(_REPO_ROOT, "tool", "rehearsal", "run_rehearsal.sh")
_HARNESS_SH = os.path.join(_REPO_ROOT, "tool", "ci", "ios_e2e_harness.sh")


def _read_text(path: str) -> str:
    with open(path, encoding="utf-8") as fh:
        return fh.read()


def _extract_run_uitest_method() -> str:
    txt = _read_text(_REHEARSAL_SH)
    start = txt.index("run_uitest_method() {")
    end = txt.index("\n# 7. Start continuous real screen recording", start)
    return txt[start:end].strip()


def _extract_aggregator_py() -> str:
    txt = _read_text(_REHEARSAL_SH)
    marker = "# 12. Compute final structured rehearsal_result.json"
    start = txt.index("<<'PY'", txt.index(marker)) + len("<<'PY'\n")
    end = txt.index("\nPY", start)
    return txt[start:end]


def _write_exec(path: str, content: str) -> None:
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(content)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


def _write_json(path: str, obj: dict) -> None:
    with open(path, "w", encoding="utf-8") as fh:
        json.dump(obj, fh, indent=2)


def _write_passing_fixture(out_dir: str, clip_name: str = "rehearsalclip") -> None:
    _write_json(os.path.join(out_dir, "step_01_positive_control.json"), {
        "status": "PASS",
        "settings_keyboard_visible": True,
        "settings_typed_value": "abc",
        "echo_library_keyboard_visible": True,
        "echo_library_typed_value": "abc",
    })
    _write_json(os.path.join(out_dir, "step_02_g2_smb_modal.json"), {
        "status": "PASS",
        "keyboard_visible_on_name": True,
        "real_key_typing_ok": True,
        "test_connection_ok": True,
        "saved_connection_ok": True,
    })
    _write_json(os.path.join(out_dir, "step_03_g3_g5_pre_kill.json"), {
        "status": "PASS",
        "series_imported": True,
        "auto_align_triggered": True,
        "player_opened": True,
        "bilingual_mode_visible": True,
        "clip_save_attempted": True,
        "clip_save_outcome": "failure",
        "clip_save_retry_outcome": "none",
        "clip_modal_cancelled_after_failure": True,
    })
    _write_json(os.path.join(out_dir, "step_04_g5_after_restart.json"), {
        "status": "PASS",
        "player_reopened": True,
        "resumed_ok": True,
        "resumed_position_sec": 12,
        "clip_in_series_tab_after_restart": True,
        "flashcard_clip_visible": True,
        "flashcard_play_tapped": True,
    })
    _write_json(os.path.join(out_dir, "group2_status.json"), {
        "status": "PASS",
        "prereq_ready": True,
        "evidence_basis": "fixture",
    })
    _write_json(os.path.join(out_dir, "windows_gate_evidence.json"), {
        "status": "PASS",
        "prereq_ready": True,
        "evidence_basis": "fixture",
    })
    _write_json(os.path.join(out_dir, "media_manifest.json"), {
        "ep01_expected_applied_offset_ms": -2400,
    })
    _write_json(os.path.join(out_dir, "db_before_restart.json"), {
        "snapshot": {
            "media_items": [{"id": "m1", "title": "Ep01", "last_position_ms": 12000}],
            "subtitle_bindings": [{"media_id": "m1", "slot": "primary_target", "offset_ms": -2400}],
            "clips": [],
            "flashcards": [],
            "dictation_items": [],
            "asset_blobs": [],
            "asset_files_on_disk": [],
        },
    })
    _write_json(os.path.join(out_dir, "db_after_restart.json"), {"snapshot": {"clips": []}})
    for stem in (
        "uitest_01_positive_control",
        "uitest_02_g2_smb_modal",
        "uitest_03_g3_g5_pre_kill",
        "uitest_04_g5_after_restart",
    ):
        with open(os.path.join(out_dir, f"{stem}_rc.txt"), "w", encoding="utf-8") as fh:
            fh.write("0\n")
        _write_json(os.path.join(out_dir, f"{stem}_timeout_summary.json"), {
            "status": "ok",
            "exit_code": 0,
            "elapsed_sec": 10.0,
            "timeout_sec": 420.0,
        })


def _run_aggregator(out_dir: str, enforce: str = "1") -> subprocess.CompletedProcess[str]:
    agg_py = _extract_aggregator_py()
    args = [
        sys.executable, "-c", agg_py,
        out_dir, "deadbeef", "cafebabe", "1b7cca23", enforce, "1", "0", "0",
        "{}", "", "rehearsalclip", _REPO_ROOT, "impacket", "1",
    ]
    return subprocess.run(args, capture_output=True, text=True, timeout=15)


class TestRehearsalAggregationFailClosed(unittest.TestCase):
    def test_evidence_driven_budgets_respect_measured_passes_and_step11_cap(self) -> None:
        txt = _read_text(_REHEARSAL_SH)
        self.assertIn('ci_e2e_run_xcodebuild_test "$timeout_sec" 15 "rehearsal_${method}"', txt)
        vals = {}
        for key in (
            "UITEST_TIMEOUT_TEST01",
            "UITEST_TIMEOUT_TEST02",
            "UITEST_TIMEOUT_TEST03",
            "UITEST_TIMEOUT_TEST04",
        ):
            m = re.search(rf"^{key}=(\d+)$", txt, re.MULTILINE)
            self.assertIsNotNone(m, f"missing {key}")
            vals[key] = int(m.group(1))
        # Measured passing durations in old R 52665211296: test01=299.265s, test02=484.554s.
        self.assertGreater(vals["UITEST_TIMEOUT_TEST01"], 299.265 + 60)
        self.assertGreater(vals["UITEST_TIMEOUT_TEST02"], 484.554 + 60)
        self.assertGreaterEqual(vals["UITEST_TIMEOUT_TEST03"], 720)
        # Prevent test04's 38-minute unbounded hang.
        self.assertLessEqual(vals["UITEST_TIMEOUT_TEST04"], 600)
        # Worst-case 4 steps + 1 test01 retry + group2 (900s) + measured pre-steps (528s) + cleanup (225s) = 4473s < 80m (4800s).
        worst_case = sum(vals.values()) + vals["UITEST_TIMEOUT_TEST01"] + 900 + 528 + 225
        self.assertLess(worst_case, 4800)
        self.assertGreaterEqual(4800 - worst_case, 300)
        # ENFORCE=1 must refuse REHEARSAL_GROUP2_SKIP_BUILD=1.
        self.assertIn('REFUSED: REHEARSAL_GROUP2_SKIP_BUILD=1 is forbidden when REHEARSAL_ENFORCE=1', txt)
        # Group 2 uses direct-dart ios_sim_drive.py (never hanging `flutter test -d`).
        self.assertIn("tool/ci/ios_sim_drive.py", txt)
        self.assertNotIn("flutter test -r expanded integration_test/mobile_subtitle_layout_e2e_test.dart", txt)
        self.assertIn("GROUP2_DEVICE_LOG", txt)
        self.assertIn("GROUP2_STATS_JSON", txt)
        # Positive-control retry copies rc/summary/fallback shot to canonical stem.
        self.assertIn('uitest_01_positive_control_rc.txt', txt)
        self.assertIn('uitest_01_positive_control_timeout_summary.json', txt)

    def test_aggregator_negative_control_test04_timeout_and_missing_json_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            _write_passing_fixture(tmp)
            os.unlink(os.path.join(tmp, "step_04_g5_after_restart.json"))
            with open(os.path.join(tmp, "uitest_04_g5_after_restart_rc.txt"), "w", encoding="utf-8") as fh:
                fh.write("124\n")
            _write_json(os.path.join(tmp, "uitest_04_g5_after_restart_timeout_summary.json"), {
                "status": "timeout",
                "exit_code": 124,
                "elapsed_sec": 480.1,
                "timeout_sec": 480.0,
            })
            res = _run_aggregator(tmp, enforce="1")
            self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
            result = json.loads(_read_text(os.path.join(tmp, "rehearsal_result.json")))
            self.assertEqual(result["overall_status"], "FAIL")
            s4_exec = result["uitest_step_execution"]["test04VerifyContinueLearningAfterRestart"]
            self.assertFalse(s4_exec["ok"])
            self.assertEqual(s4_exec["rc_text"], "124")
            self.assertEqual(s4_exec["summary_status"], "timeout")
            self.assertFalse(s4_exec["step_json_exists"])
            self.assertNotEqual(result["coverage"]["progress_persistence_kill_restart_continue"]["status"], "PASS")
            self.assertTrue(any("test04VerifyContinueLearningAfterRestart" in x for x in result["uitest_execution_failures"]))

    def test_aggregator_negative_control_nonzero_rc_downgrades_step_pass_to_fail(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            _write_passing_fixture(tmp)
            # step_02 JSON says PASS, but xcodebuild timed out with rc=124.
            with open(os.path.join(tmp, "uitest_02_g2_smb_modal_rc.txt"), "w", encoding="utf-8") as fh:
                fh.write("124\n")
            _write_json(os.path.join(tmp, "uitest_02_g2_smb_modal_timeout_summary.json"), {
                "status": "timeout",
                "exit_code": 124,
                "elapsed_sec": 660.1,
                "timeout_sec": 660.0,
            })
            res = _run_aggregator(tmp, enforce="1")
            self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
            result = json.loads(_read_text(os.path.join(tmp, "rehearsal_result.json")))
            self.assertEqual(result["overall_status"], "FAIL")
            self.assertEqual(result["coverage"]["ui_real_keyboard_input_smb_modal"]["status"], "FAIL")
            self.assertIn("downgraded from step PASS", result["coverage"]["ui_real_keyboard_input_smb_modal"]["detail"])

    def test_aggregator_negative_control_rc_zero_but_missing_step_json_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            _write_passing_fixture(tmp)
            os.unlink(os.path.join(tmp, "step_04_g5_after_restart.json"))
            res = _run_aggregator(tmp, enforce="1")
            self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
            result = json.loads(_read_text(os.path.join(tmp, "rehearsal_result.json")))
            self.assertEqual(result["overall_status"], "FAIL")
            s4_exec = result["uitest_step_execution"]["test04VerifyContinueLearningAfterRestart"]
            self.assertFalse(s4_exec["ok"])
            self.assertFalse(s4_exec["step_json_exists"])

    def test_aggregator_positive_control_passes_only_when_rc_summary_and_json_pass(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            _write_passing_fixture(tmp)
            # Notice: step_03 clip_save_outcome="failure" sets clip_save_status="FAIL" in fixture;
            # verify overall_status honestly reflects gate statuses and execution failures is empty.
            res = _run_aggregator(tmp, enforce="1")
            self.assertEqual(res.returncode, 1, res.stdout + res.stderr)
            result = json.loads(_read_text(os.path.join(tmp, "rehearsal_result.json")))
            self.assertEqual(result["uitest_execution_failures"], [])
            # Now make step_03 clip save succeed with full DB/CAS evidence so all 13 gates PASS.
            _write_json(os.path.join(tmp, "step_03_g3_g5_pre_kill.json"), {
                "status": "PASS",
                "series_imported": True,
                "auto_align_triggered": True,
                "player_opened": True,
                "bilingual_mode_visible": True,
                "clip_save_attempted": True,
                "clip_save_outcome": "success",
            })
            # Note: clip_failure_cancel_cleanup stays NOT_RUN when save succeeds on a clean tree,
            # so overall_pass stays False unless failure cleanup actually ran; check exec ok=True.
            res2 = _run_aggregator(tmp, enforce="0")
            self.assertEqual(res2.returncode, 0, res2.stdout + res2.stderr)
            result2 = json.loads(_read_text(os.path.join(tmp, "rehearsal_result.json")))
            self.assertEqual(result2["uitest_execution_failures"], [])
            self.assertEqual(result2["coverage"]["clip_failure_cancel_cleanup"]["status"], "NOT_RUN")
            self.assertEqual(result2["overall_status"], "FAIL")

    def test_group2_status_evaluator_positive_and_negative_controls(self) -> None:
        txt = _read_text(_REHEARSAL_SH)
        marker = '"$OUT_DIR/group2_status.json" "$OUT_DIR/group2_guard.json"'
        idx = txt.index(marker)
        start = txt.index("<<'PY'", idx) + len("<<'PY'\n")
        end = txt.index("\nPY", start)
        eval_py = txt[start:end]

        def _run_eval(
            tmp: str,
            build_rc: str,
            rc: str,
            dev_txt: str,
            stats: dict,
            launch: dict,
            log_txt: str = "",
            shots: dict | None = None,
        ) -> dict:
            out_p = os.path.join(tmp, "group2_status.json")
            guard_p = os.path.join(tmp, "group2_guard.json")
            log_p = os.path.join(tmp, "group2.log")
            dev_p = os.path.join(tmp, "group2_device.log")
            stats_p = os.path.join(tmp, "group2_driver_log_stats.json")
            launch_p = os.path.join(tmp, "group2_launch_summary.json")
            shots_d = os.path.join(tmp, "group2_layout_shots")
            if os.path.isdir(shots_d):
                import shutil
                shutil.rmtree(shots_d)
            os.makedirs(shots_d, exist_ok=True)
            if shots is None:
                png_hdr = b"\x89PNG\r\n\x1a\n"
                shots = {
                    "widget_01_portrait_3line_bilingual.png": png_hdr + b"1" * 300,
                    "widget_04_portrait_1line_bilingual.png": png_hdr + b"4" * 300,
                    "widget_09_landscape_fullscreen_visible.png": png_hdr + b"9" * 300,
                    "widget_10_landscape_fullscreen_hidden.png": png_hdr + b"0" * 300,
                }
            for fname, content in shots.items():
                with open(os.path.join(shots_d, fname), "wb") as fh:
                    fh.write(content)
            _write_json(guard_p, {"baseline_has_group2": True, "baseline_ref": "base"})
            _write_json(stats_p, stats)
            _write_json(launch_p, launch)
            with open(log_p, "w", encoding="utf-8") as fh:
                fh.write(log_txt)
            with open(dev_p, "w", encoding="utf-8") as fh:
                fh.write(dev_txt)
            r = subprocess.run(
                [sys.executable, "-c", eval_py, out_p, guard_p, log_p, dev_p, stats_p, launch_p, shots_d, build_rc, rc],
                capture_output=True, text=True, timeout=10,
            )
            self.assertEqual(r.returncode, 0, r.stderr)
            return json.loads(_read_text(out_p))

        good_stats = {"ws_subscribed": True, "error": None, "stdout_lines": 12}
        good_launch = {"status": "ok", "complete": True, "driver_mode": "direct_dart_driver"}
        good_dev = (
            "flutter: ECHO_SIM_REC_START\n"
            "flutter: ECHO_SIM_SEEDED\n"
            "flutter: ECHO_SIM_SHOT: 01_portrait_3line_bilingual.png\n"
            "flutter: ECHO_SIM_BASE_YS\n"
            "flutter: ECHO_SIM_REC_STOP\n"
            "flutter: ECHO_SIM_LAYOUT_E2E_COMPLETE shots=10\n"
            "flutter: 00:08 +1: All tests passed!\n"
        )
        png_hdr = b"\x89PNG\r\n\x1a\n"
        good_shots = {
            "widget_01_portrait_3line_bilingual.png": png_hdr + b"1" * 300,
            "widget_04_portrait_1line_bilingual.png": png_hdr + b"4" * 300,
            "widget_09_landscape_fullscreen_visible.png": png_hdr + b"9" * 300,
            "widget_10_landscape_fullscreen_hidden.png": png_hdr + b"0" * 300,
        }

        with tempfile.TemporaryDirectory() as tmp:
            # Positive control
            ok = _run_eval(tmp, "0", "0", good_dev, good_stats, good_launch, shots=good_shots)
            self.assertEqual(ok["status"], "PASS")
            self.assertEqual(ok["driver_mode"], "direct_dart_driver")
            self.assertTrue(ok["fullscreen_shots_distinct"])
            self.assertEqual(ok["missing_markers"], [])
            self.assertEqual(ok["missing_or_invalid_pngs"], [])
            # Negative control: missing terminal line in device.log (even if test.log had it!)
            bad_dev = _run_eval(tmp, "0", "0", "flutter: 00:01 +0: started\n", good_stats, good_launch, log_txt=good_dev)
            self.assertEqual(bad_dev["status"], "FAIL")
            # Negative control: missing ECHO_SIM_REC_STOP / LAYOUT_E2E_COMPLETE markers
            bad_markers = _run_eval(tmp, "0", "0", "flutter: ECHO_SIM_REC_START\nflutter: 00:08 +1: All tests passed!\n", good_stats, good_launch)
            self.assertEqual(bad_markers["status"], "FAIL")
            self.assertIn("ECHO_SIM_REC_STOP", bad_markers["missing_markers"])
            self.assertIn("ECHO_SIM_LAYOUT_E2E_COMPLETE", bad_markers["missing_markers"])
            # Negative control: missing 1-line bilingual PNG
            miss_1line = dict(good_shots)
            miss_1line.pop("widget_04_portrait_1line_bilingual.png")
            bad_1line = _run_eval(tmp, "0", "0", good_dev, good_stats, good_launch, shots=miss_1line)
            self.assertEqual(bad_1line["status"], "FAIL")
            self.assertIn("widget_04_portrait_1line_bilingual.png:missing", bad_1line["missing_or_invalid_pngs"])
            # Negative control: invalid PNG magic / empty bytes
            corrupt_shots = dict(good_shots)
            corrupt_shots["widget_01_portrait_3line_bilingual.png"] = b"NOTPNG" * 80
            bad_png = _run_eval(tmp, "0", "0", good_dev, good_stats, good_launch, shots=corrupt_shots)
            self.assertEqual(bad_png["status"], "FAIL")
            self.assertIn("widget_01_portrait_3line_bilingual.png:invalid_png_magic", bad_png["missing_or_invalid_pngs"])
            # Negative control: fullscreen visible and hidden byte-identical
            same_fs = dict(good_shots)
            same_fs["widget_10_landscape_fullscreen_hidden.png"] = same_fs["widget_09_landscape_fullscreen_visible.png"]
            bad_fs = _run_eval(tmp, "0", "0", good_dev, good_stats, good_launch, shots=same_fs)
            self.assertEqual(bad_fs["status"], "FAIL")
            self.assertFalse(bad_fs["fullscreen_shots_distinct"])
            # Negative control: driver_log_stats missing/error
            bad_ws = _run_eval(tmp, "0", "0", good_dev, {"ws_subscribed": False, "error": "boom", "stdout_lines": 0}, good_launch)
            self.assertEqual(bad_ws["status"], "FAIL")
            # Negative control: launch_summary incomplete or non-ok
            bad_launch = _run_eval(tmp, "0", "0", good_dev, good_stats, {"status": "timeout", "complete": False})
            self.assertEqual(bad_launch["status"], "FAIL")
            # Negative control: build failure (incl. ENFORCE=1 rejecting SKIP_BUILD=1)
            bad_build = _run_eval(tmp, "1", "1", good_dev, good_stats, good_launch)
            self.assertEqual(bad_build["status"], "FAIL")
            # Negative control: zero tests ran
            bad_zero = _run_eval(tmp, "0", "0", "No tests ran\n" + good_dev, good_stats, good_launch)
            self.assertEqual(bad_zero["status"], "FAIL")


@unittest.skipUnless(os.name == "posix", "POSIX bash harness test")
class TestRehearsalUitestBounds(unittest.TestCase):
    def test_hanging_test04_times_out_124_writes_summary_and_continues(self) -> None:
        func_body = _extract_run_uitest_method()
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = os.path.join(tmp, "bin")
            out_dir = os.path.join(tmp, "out")
            work_dir = os.path.join(tmp, "work")
            state_dir = os.path.join(tmp, "state")
            for d in (bin_dir, out_dir, work_dir, state_dir):
                os.makedirs(d, exist_ok=True)

            args_file = os.path.join(tmp, "xcodebuild_args.txt")
            env_file = os.path.join(tmp, "xcodebuild_env.txt")
            fake_xb = os.path.join(bin_dir, "fake_xcodebuild.sh")
            _write_exec(
                fake_xb,
                f"""#!/usr/bin/env bash
printf '%s\\n' "$@" > "{args_file}"
printf '%s\\n' "${{TEST_RUNNER_REHEARSAL_OUT_DIR:-}}" > "{env_file}"
sleep 30
""",
            )
            fake_xcrun = os.path.join(bin_dir, "fake_xcrun.sh")
            _write_exec(
                fake_xcrun,
                """#!/usr/bin/env bash
if [ "$1" = "simctl" ] && [ "$2" = "io" ] && [ "$4" = "screenshot" ]; then
  printf 'PNGDATA' > "$5"
  exit 0
fi
exit 0
""",
            )
            runner = os.path.join(tmp, "run_test.sh")
            _write_exec(
                runner,
                f"""#!/usr/bin/env bash
set -uo pipefail
CI_XCODEBUILD_BIN="{fake_xb}"
CI_XCRUN_BIN="{fake_xcrun}"
PATH="{bin_dir}:$PATH"
source "{_HARNESS_SH}"
CI_E2E_STATE_DIR="{state_dir}"
CI_E2E_OUT_DIR="{out_dir}"
OUT_DIR="{out_dir}"
WORK_DIR="{work_dir}"
UITEST_DIR="{tmp}"
SIM_UDID="SIM-TEST"
BUNDLE_ID="app.echospeak.echoApp"
SMB_HOST="127.0.0.1"
SMB_SHARE="echo"
SMB_USER="u"
SMB_PASS="p"
CLIP_NAME="c"
EP_DURATION_SEC="40"
ENFORCE="1"
{func_body}
run_uitest_method "test04VerifyContinueLearningAfterRestart" "uitest_04_g5_after_restart.log" 12345 1
echo "CONTINUED_AFTER_TIMEOUT=1"
""",
            )
            res = subprocess.run(["bash", runner], capture_output=True, text=True, timeout=15)
            self.assertEqual(res.returncode, 0, res.stderr)
            self.assertIn("CONTINUED_AFTER_TIMEOUT=1", res.stdout)
            rc_txt = _read_text(os.path.join(out_dir, "uitest_04_g5_after_restart_rc.txt")).strip()
            self.assertEqual(rc_txt, "124")
            summary = json.loads(_read_text(os.path.join(out_dir, "uitest_04_g5_after_restart_timeout_summary.json")))
            self.assertEqual(summary["status"], "timeout")
            self.assertEqual(summary["exit_code"], 124)
            self.assertFalse(summary["survivors_after_reap"])
            xb_args = _read_text(args_file)
            self.assertIn("-collect-test-diagnostics", xb_args)
            self.assertIn("never", xb_args)
            self.assertEqual(_read_text(env_file).strip(), out_dir)

    def test_passing_uitest_records_rc_zero_and_ok_summary(self) -> None:
        func_body = _extract_run_uitest_method()
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = os.path.join(tmp, "bin")
            out_dir = os.path.join(tmp, "out")
            work_dir = os.path.join(tmp, "work")
            state_dir = os.path.join(tmp, "state")
            for d in (bin_dir, out_dir, work_dir, state_dir):
                os.makedirs(d, exist_ok=True)
            fake_xb = os.path.join(bin_dir, "fake_xcodebuild.sh")
            _write_exec(fake_xb, "#!/usr/bin/env bash\necho 'Test Suite passed'\nexit 0\n")
            runner = os.path.join(tmp, "run_ok.sh")
            _write_exec(
                runner,
                f"""#!/usr/bin/env bash
set -uo pipefail
CI_XCODEBUILD_BIN="{fake_xb}"
source "{_HARNESS_SH}"
CI_E2E_STATE_DIR="{state_dir}"
CI_E2E_OUT_DIR="{out_dir}"
OUT_DIR="{out_dir}"
WORK_DIR="{work_dir}"
UITEST_DIR="{tmp}"
SIM_UDID="SIM-TEST"
BUNDLE_ID="app.echospeak.echoApp"
SMB_HOST="127.0.0.1"
SMB_SHARE="echo"
SMB_USER="u"
SMB_PASS="p"
CLIP_NAME="c"
EP_DURATION_SEC="40"
ENFORCE="1"
{func_body}
run_uitest_method "test02SmbModalKeyboardAndSave" "uitest_02_g2_smb_modal.log" 0 10
""",
            )
            res = subprocess.run(["bash", runner], capture_output=True, text=True, timeout=15)
            self.assertEqual(res.returncode, 0, res.stderr)
            rc_txt = _read_text(os.path.join(out_dir, "uitest_02_g2_smb_modal_rc.txt")).strip()
            self.assertEqual(rc_txt, "0")
            summary = json.loads(_read_text(os.path.join(out_dir, "uitest_02_g2_smb_modal_timeout_summary.json")))
            self.assertEqual(summary["status"], "ok")
            self.assertEqual(summary["exit_code"], 0)


if __name__ == "__main__":
    unittest.main()
