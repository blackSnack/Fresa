import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


EVAL_ROOT = Path(__file__).resolve().parents[1]


class TestHarnessCli(unittest.TestCase):
    def test_one_command_harness_outputs_structured_json_report_and_exits_zero(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            out_path = Path(td) / "report.json"
            env_vars = dict(**{"PYTHONPATH": str(EVAL_ROOT)})
            proc = subprocess.run(
                [sys.executable, "-m", "f3_eval.harness", "run", "--output", str(out_path)],
                cwd=str(EVAL_ROOT.parents[1]),
                env={**__import__("os").environ, **env_vars},
                capture_output=True,
                text=True,
                encoding="utf-8",
            )
            self.assertEqual(proc.returncode, 0, f"STDOUT:\n{proc.stdout}\nSTDERR:\n{proc.stderr}")
            self.assertTrue(out_path.exists())
            report = json.loads(out_path.read_text(encoding="utf-8"))
            self.assertTrue(report["overall_passed"], report)
            self.assertIn("environment", report)
            self.assertIn("python_version", report["environment"])
            self.assertTrue(report["environment"]["stdlib_only"])
            self.assertIn("upstream_manifest", report)
            self.assertEqual(report["upstream_manifest"]["source_count"], 4)
            self.assertTrue(report["license_audit"]["passed"])
            self.assertTrue(report["corpus"]["passed"])
            self.assertTrue(report["disjointness"]["passed"])
            self.assertGreaterEqual(report["corpus"]["total_tokens"], 30000)
            self.assertLessEqual(report["corpus"]["total_tokens"], 50000)


if __name__ == "__main__":
    unittest.main()
