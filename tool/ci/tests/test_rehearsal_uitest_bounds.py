#!/usr/bin/env python3
"""Tests for bounded `run_uitest_method` execution in tool/rehearsal/run_rehearsal.sh."""

from __future__ import annotations

import json
import os
import stat
import subprocess
import tempfile
import unittest

_REPO_ROOT = os.path.dirname(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
)
_REHEARSAL_SH = os.path.join(_REPO_ROOT, "tool", "rehearsal", "run_rehearsal.sh")
_HARNESS_SH = os.path.join(_REPO_ROOT, "tool", "ci", "ios_e2e_harness.sh")


def _extract_run_uitest_method() -> str:
    txt = open(_REHEARSAL_SH, encoding="utf-8").read()
    start = txt.index("run_uitest_method() {")
    end = txt.index("\n# 7. Start continuous real screen recording", start)
    return txt[start:end].strip()


def _write_exec(path: str, content: str) -> None:
    with open(path, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(content)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


@unittest.skipUnless(os.name == "posix", "POSIX bash harness test")
class TestRehearsalUitestBounds(unittest.TestCase):
    def test_script_wires_bounded_timeouts_for_all_four_methods(self) -> None:
        txt = open(_REHEARSAL_SH, encoding="utf-8").read()
        self.assertIn('ci_e2e_run_xcodebuild_test "$timeout_sec" 15 "rehearsal_${method}"', txt)
        self.assertIn('run_uitest_method "test01PositiveControlKeyboard" "$attempt_log" 0 240', txt)
        self.assertIn('run_uitest_method "test02SmbModalKeyboardAndSave" "uitest_02_g2_smb_modal.log" 0 300', txt)
        self.assertIn('run_uitest_method "test03BrowseImportAlignSubtitlesPlay" "uitest_03_g3_g5_pre_kill.log" 0 480', txt)
        self.assertIn('run_uitest_method "test04VerifyContinueLearningAfterRestart" "uitest_04_g5_after_restart.log" "$DB_BEFORE_POS_MS" 300', txt)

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
            fake_xb = os.path.join(bin_dir, "fake_xcodebuild.sh")
            _write_exec(
                fake_xb,
                f"""#!/usr/bin/env bash
printf '%s\\n' "$@" > "{args_file}"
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
            rc_txt = open(os.path.join(out_dir, "uitest_04_g5_after_restart_rc.txt"), encoding="utf-8").read().strip()
            self.assertEqual(rc_txt, "124")
            summary = json.load(open(os.path.join(out_dir, "uitest_04_g5_after_restart_timeout_summary.json"), encoding="utf-8"))
            self.assertEqual(summary["status"], "timeout")
            self.assertEqual(summary["exit_code"], 124)
            self.assertFalse(summary["survivors_after_reap"])
            xb_args = open(args_file, encoding="utf-8").read()
            self.assertIn("-collect-test-diagnostics", xb_args)
            self.assertIn("never", xb_args)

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
            rc_txt = open(os.path.join(out_dir, "uitest_02_g2_smb_modal_rc.txt"), encoding="utf-8").read().strip()
            self.assertEqual(rc_txt, "0")
            summary = json.load(open(os.path.join(out_dir, "uitest_02_g2_smb_modal_timeout_summary.json"), encoding="utf-8"))
            self.assertEqual(summary["status"], "ok")
            self.assertEqual(summary["exit_code"], 0)


if __name__ == "__main__":
    unittest.main()
