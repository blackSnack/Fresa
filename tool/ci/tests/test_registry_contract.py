#!/usr/bin/env python3
"""Contract tests for zero-YAML-parser test_registry.py + scope_resolver + run_scoped_tests.

Workflow YAML parsing & spoof rejection (comments, echo, disabled jobs/steps,
dispatch-only, paths mismatch, wrong working-dir, build-only) are tested via
real `package:yaml` in `tool/check_workflows_test.dart`.
"""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

CI_DIR = Path(__file__).resolve().parent.parent
REPO_ROOT = CI_DIR.parent.parent
sys.path.insert(0, str(CI_DIR))

import run_scoped_tests as runner  # noqa: E402
import scope_resolver as sr  # noqa: E402
import test_registry as tr  # noqa: E402


def _write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


def _make_minimal_echo_repo(root: Path, registry: dict | None = None) -> None:
    _write(
        root / "pubspec.yaml",
        (
            "name: fresa_ws\n"
            "workspace:\n"
            "  - packages/core_x\n"
            "  - packages/feature_player\n"
            "  - packages/feature_dictation\n"
            "  - apps/echo_app\n"
        ),
    )
    for pkg in ("core_x", "feature_player", "feature_dictation"):
        _write(root / f"packages/{pkg}/pubspec.yaml", f"name: {pkg}\ndependencies:\n")
        _write(root / f"packages/{pkg}/lib/{pkg}.dart", f"class {pkg} {{}}\n")
        _write(root / f"packages/{pkg}/test/{pkg}_test.dart", "void main() {}\n")
    _write(
        root / "apps/echo_app/pubspec.yaml",
        (
            "name: echo_app\n"
            "dependencies:\n"
            "  flutter:\n"
            "    sdk: flutter\n"
            "  core_x:\n"
            "  feature_player:\n"
            "  feature_dictation:\n"
        ),
    )
    _write(
        root / "apps/echo_app/test/composition_root_cold_start_test.dart",
        "void main() {}\n",
    )
    _write(
        root / ".github/workflows/ci.yml",
        "name: CI\non:\n  pull_request:\njobs:\n  verify:\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo ok\n",
    )
    reg = registry or {
        "schema_version": 1,
        "integration_tests": {},
        "tool_python_scripts": {},
    }
    _write(root / tr.REGISTRY_RELPATH, json.dumps(reg, indent=2) + "\n")


class TestRegistryJsonAndScopeContracts(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="fresa_reg_")
        self.root = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_zero_custom_yaml_parser_in_python_test_registry(self) -> None:
        src = (CI_DIR / "test_registry.py").read_text(encoding="utf-8")
        self.assertNotIn("parse_workflow_yaml", src)
        self.assertNotIn("load_all_workflows", src)
        self.assertNotIn("_collapse_shell_commands", src)
        self.assertNotIn("ParsedWorkflow", src)
        self.assertNotIn("WorkflowStep", src)
        self.assertNotIn("WorkflowJob", src)
        self.assertLess(len(src.splitlines()), 550)

    def test_real_repo_registry_audit_passes_cleanly(self) -> None:
        audit = tr.audit_registry_json_and_python(REPO_ROOT, run_py_compile=True)
        self.assertEqual(audit["status"], "PASS", audit["errors"])
        self.assertEqual(audit["errors"], [])
        self.assertGreaterEqual(len(audit["checked_integration_tests"]), 8)
        self.assertGreaterEqual(len(audit["checked_python_scripts"]), 5)

    def test_frozen_legacy_baselines_stay_compatible_without_blocking(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=[
                "apps/echo_app/integration_test/stage257_followup_qa_test.dart",
                "tool/base_en_lexicon/build_base_en_lexicon.py",
            ],
        )
        self.assertEqual(plan["contract_violations"], [])
        self.assertEqual(plan["unmapped_paths"], [])
        self.assertTrue(plan["run_arch_guard"])
        self.assertTrue(plan["run_registry_gate"])
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["full_ios"])
        self.assertIn("tool/base_en_lexicon/build_base_en_lexicon.py", plan["python_compile_targets"])

    def test_new_file_cannot_abuse_frozen_legacy_kinds(self) -> None:
        reg = {
            "schema_version": 1,
            "integration_tests": {
                "apps/echo_app/integration_test/sneaky_new_e2e_test.dart": {
                    "kind": "legacy_manual_qa",
                    "owner_module": "apps/echo_app",
                }
            },
            "tool_python_scripts": {
                "tool/fixtures/sneaky_script.py": {
                    "kind": "legacy_offline_tool",
                    "owner_module": "feature_player",
                    "compile_check": True,
                }
            },
        }
        _make_minimal_echo_repo(self.root, reg)
        _write(self.root / "apps/echo_app/integration_test/sneaky_new_e2e_test.dart", "void main() {}\n")
        _write(self.root / "tool/fixtures/sneaky_script.py", "print('ok')\n")

        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[
                "apps/echo_app/integration_test/sneaky_new_e2e_test.dart",
                "tool/fixtures/sneaky_script.py",
            ],
        )
        self.assertEqual(len(plan["contract_violations"]), 2)
        self.assertTrue(any("legacy_manual_qa is frozen" in v for v in plan["contract_violations"]))
        self.assertTrue(any("legacy_offline_tool is frozen" in v for v in plan["contract_violations"]))
        rep = runner.execute_plan(self.root, plan, out_dir=self.root / "out")
        self.assertEqual(rep["status"], "FAIL")
        self.assertIn("test_registry_contract", rep["failed_modules"])

    def test_no_auto_discovery_bypass_for_unregistered_files_even_with_workflow(self) -> None:
        _make_minimal_echo_repo(self.root)
        int_rel = "apps/echo_app/integration_test/unreg_e2e_test.dart"
        py_rel = "tool/fixtures/unreg_gen.py"
        _write(self.root / int_rel, "void main() {}\n")
        _write(self.root / py_rel, "print('ok')\n")
        _write(
            self.root / ".github/workflows/unreg.yml",
            (
                "name: Unreg\non:\n  pull_request:\njobs:\n  j:\n"
                "    runs-on: windows-latest\n    steps:\n"
                "      - run: python tool/fixtures/unreg_gen.py\n"
                "      - working-directory: apps/echo_app\n"
                "        run: flutter test -d windows integration_test/unreg_e2e_test.dart\n"
            ),
        )

        plan = sr.resolve_scope(self.root, event="pull_request", changed_files=[int_rel, py_rel])
        self.assertEqual(len(plan["contract_violations"]), 2)
        self.assertTrue(plan["run_arch_guard"])
        self.assertTrue(plan["run_registry_gate"])
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["run_ios_sim_build"])
        rep = runner.execute_plan(self.root, plan, out_dir=self.root / "out")
        self.assertEqual(rep["status"], "FAIL")
        self.assertEqual(rep["failed_modules"], ["test_registry_contract"])

    def test_p2_1_ci_ios_suite_requires_runner_import_and_case_call_and_canonical_runner(self) -> None:
        reg = {
            "schema_version": 1,
            "integration_tests": {
                "apps/echo_app/integration_test/ci_suite_runner_test.dart": {
                    "kind": "ci_ios_unified_runner",
                    "owner_module": "apps/echo_app",
                },
                "apps/echo_app/integration_test/real_clip_e2e_test.dart": {
                    "kind": "ci_ios_suite",
                    "suite": "clip_save",
                    "owner_module": "feature_player",
                },
                "apps/echo_app/integration_test/fake_clip_e2e_test.dart": {
                    "kind": "ci_ios_suite",
                    "suite": "clip_save",
                    "owner_module": "feature_player",
                },
                "apps/echo_app/integration_test/imported_but_uncalled_test.dart": {
                    "kind": "ci_ios_suite",
                    "suite": "clip_save",
                    "owner_module": "feature_player",
                },
                "apps/echo_app/integration_test/fake_runner_test.dart": {
                    "kind": "ci_ios_unified_runner",
                    "owner_module": "apps/echo_app",
                },
            },
            "tool_python_scripts": {},
        }
        _make_minimal_echo_repo(self.root, reg)
        _write(
            self.root / "apps/echo_app/integration_test/ci_suite_runner_test.dart",
            (
                "import 'real_clip_e2e_test.dart' as suite_clip_save;\n"
                "import 'imported_but_uncalled_test.dart' as suite_unused;\n"
                "void main() {\n"
                "  switch ('clip_save') {\n"
                "    case 'clip_save':\n"
                "      suite_clip_save.main();\n"
                "  }\n"
                "}\n"
            ),
        )
        for fn in (
            "real_clip_e2e_test.dart",
            "fake_clip_e2e_test.dart",
            "imported_but_uncalled_test.dart",
            "fake_runner_test.dart",
        ):
            _write(self.root / f"apps/echo_app/integration_test/{fn}", "void main() {}\n")

        # Positive control: real_clip_e2e_test.dart passes and schedules clip_save
        p_ok = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=["apps/echo_app/integration_test/real_clip_e2e_test.dart"],
        )
        self.assertEqual(p_ok["contract_violations"], [], p_ok)
        self.assertEqual(p_ok["group_b_suites"], ["clip_save"])

        # Negative controls: unimported suite, imported-but-uncalled suite, non-canonical unified runner
        for bad_rel, expected_substr in (
            ("apps/echo_app/integration_test/fake_clip_e2e_test.dart", "is not imported"),
            ("apps/echo_app/integration_test/imported_but_uncalled_test.dart", "does not call suite_unused.main()"),
            ("apps/echo_app/integration_test/fake_runner_test.dart", "restricted to canonical"),
        ):
            with self.subTest(bad=bad_rel):
                p_bad = sr.resolve_scope(self.root, event="pull_request", changed_files=[bad_rel])
                self.assertTrue(
                    any(expected_substr in v for v in p_bad["contract_violations"]),
                    p_bad["contract_violations"],
                )
                self.assertEqual(p_bad["group_a_suites"], [])
                self.assertEqual(p_bad["group_b_suites"], [])
                rep = runner.execute_plan(self.root, p_bad, out_dir=self.root / "out_p2_1")
                self.assertEqual(rep["status"], "FAIL")

    def test_p2_2_invoked_by_test_file_schedules_owning_python_or_dart_suite(self) -> None:
        reg = {
            "schema_version": 1,
            "integration_tests": {},
            "tool_python_scripts": {
                "tool/fixtures/gen_ci.py": {
                    "kind": "fixture_generator",
                    "owner_module": "tool/ci",
                    "compile_check": True,
                    "invoked_by": {"test_file": "tool/ci/tests/test_gen_ci.py"},
                },
                "tool/fixtures/gen_f3.py": {
                    "kind": "fixture_generator",
                    "owner_module": "tool/f3_eval",
                    "compile_check": True,
                    "invoked_by": {"test_file": "tool/f3_eval/tests/test_gen_f3.py"},
                },
                "tool/fixtures/gen_dart.py": {
                    "kind": "fixture_generator",
                    "owner_module": "feature_player",
                    "compile_check": True,
                    "invoked_by": {"test_file": "packages/feature_player/test/gen_dart_test.dart"},
                },
                "tool/fixtures/gen_bad.py": {
                    "kind": "fixture_generator",
                    "owner_module": "misc",
                    "compile_check": True,
                    "invoked_by": {"test_file": "tool/misc/stray.py"},
                },
            },
        }
        _make_minimal_echo_repo(self.root, reg)
        _write(self.root / "tool/fixtures/gen_ci.py", "print('ci')\n")
        _write(self.root / "tool/ci/tests/test_gen_ci.py", "import unittest\nSCRIPT = 'gen_ci.py'\n")
        _write(self.root / "tool/fixtures/gen_f3.py", "print('f3')\n")
        _write(self.root / "tool/f3_eval/tests/test_gen_f3.py", "import unittest\nSCRIPT = 'gen_f3.py'\n")
        _write(self.root / "tool/fixtures/gen_dart.py", "print('dart')\n")
        _write(self.root / "packages/feature_player/test/gen_dart_test.dart", "void main() { final s = 'gen_dart.py'; }\n")
        _write(self.root / "tool/fixtures/gen_bad.py", "print('bad')\n")
        _write(self.root / "tool/misc/stray.py", "SCRIPT = 'gen_bad.py'\n")

        # 1. Python tool/ci/tests suite MUST be scheduled
        p_ci = sr.resolve_scope(self.root, event="pull_request", changed_files=["tool/fixtures/gen_ci.py"])
        self.assertEqual(p_ci["contract_violations"], [], p_ci)
        self.assertTrue(p_ci["run_ci_py_tests"])
        self.assertTrue(p_ci["run_arch_guard"])

        # 2. Python tool/f3_eval/tests suite MUST be scheduled
        p_f3 = sr.resolve_scope(self.root, event="pull_request", changed_files=["tool/fixtures/gen_f3.py"])
        self.assertEqual(p_f3["contract_violations"], [], p_f3)
        self.assertTrue(p_f3["run_f3_eval_tests"])

        # 3. Dart package test MUST be scheduled
        p_dart = sr.resolve_scope(self.root, event="pull_request", changed_files=["tool/fixtures/gen_dart.py"])
        self.assertEqual(p_dart["contract_violations"], [], p_dart)
        self.assertIn("feature_player", p_dart["affected_packages"])
        self.assertEqual(
            p_dart["package_test_targets"]["feature_player"],
            ["packages/feature_player/test/gen_dart_test.dart"],
        )

        # 4. Negative control: non-suite test_file fails closed
        p_bad = sr.resolve_scope(self.root, event="pull_request", changed_files=["tool/fixtures/gen_bad.py"])
        self.assertTrue(any("does not belong to an executable" in v for v in p_bad["contract_violations"]))

    def test_p2_3_clean_deletion_passes_while_stale_registry_entry_fails_closed(self) -> None:
        # 1. Clean deletion: script & integration test removed from disk AND removed from registry -> PASS
        _make_minimal_echo_repo(self.root)
        p_clean = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[
                "tool/fixtures/removed_script.py",
                "apps/echo_app/integration_test/removed_e2e_test.dart",
            ],
        )
        self.assertEqual(p_clean["contract_violations"], [], p_clean)
        self.assertEqual(p_clean["unregistered_tool_py_scripts"], [])
        self.assertEqual(p_clean["unregistered_integration_tests"], [])
        self.assertTrue(p_clean["run_arch_guard"])
        self.assertTrue(p_clean["run_registry_gate"])
        self.assertTrue(p_clean["run_unit_tests"])
        rep_clean = runner.execute_plan(self.root, p_clean, out_dir=self.root / "out_clean")
        self.assertEqual(rep_clean["status"], "PASS", rep_clean)

        # 2. Half-deletion: script removed from disk BUT left stale in test_registry.json -> FAIL
        stale_root = self.root / "stale"
        _make_minimal_echo_repo(
            stale_root,
            {
                "schema_version": 1,
                "integration_tests": {},
                "tool_python_scripts": {
                    "tool/fixtures/removed_script.py": {
                        "kind": "fixture_generator",
                        "owner_module": "feature_player",
                        "compile_check": True,
                        "invoked_by": {"workflow": ".github/workflows/ci.yml"},
                    }
                },
            },
        )
        p_stale = sr.resolve_scope(
            stale_root,
            event="pull_request",
            changed_files=["tool/fixtures/removed_script.py"],
        )
        self.assertTrue(p_stale["run_registry_gate"])
        rep_stale = runner.execute_plan(stale_root, p_stale, out_dir=stale_root / "out_stale")
        self.assertEqual(rep_stale["status"], "FAIL")
        self.assertEqual(rep_stale["failed_modules"], ["test_registry_contract"])

    def test_syntax_broken_python_script_rejected_by_real_py_compile(self) -> None:
        script_rel = "tool/fixtures/broken.py"
        reg = {
            "schema_version": 1,
            "integration_tests": {},
            "tool_python_scripts": {
                script_rel: {
                    "kind": "fixture_generator",
                    "owner_module": "feature_player",
                    "compile_check": True,
                    "invoked_by": {"workflow": ".github/workflows/ci.yml"},
                }
            },
        }
        _make_minimal_echo_repo(self.root, reg)
        _write(self.root / script_rel, "def broken(:\n    pass\n")

        plan = sr.resolve_scope(self.root, event="pull_request", changed_files=[script_rel])
        self.assertTrue(any("py_compile failed" in v for v in plan["contract_violations"]))
        rep = runner.execute_plan(self.root, plan, out_dir=self.root / "out_py")
        self.assertEqual(rep["status"], "FAIL")
        self.assertEqual(rep["failed_modules"], ["test_registry_contract"])

    def test_positive_control_scheme_a_issue356_schedules_arch_guard_and_passes_py_compile(self) -> None:
        int_rel = "apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart"
        py_rel = "tool/fixtures/generate_issue356_marker_mkv.py"
        wf_rel = ".github/workflows/issue356-native-clip-dictation-windows.yml"
        reg = {
            "schema_version": 1,
            "integration_tests": {
                int_rel: {
                    "kind": "dedicated_workflow",
                    "workflow": wf_rel,
                    "job": "issue356-windows-native-e2e",
                    "owner_module": "feature_player,feature_dictation",
                }
            },
            "tool_python_scripts": {
                py_rel: {
                    "kind": "fixture_generator",
                    "owner_module": "feature_player,feature_dictation",
                    "compile_check": True,
                    "invoked_by": {
                        "workflow": wf_rel,
                        "job": "issue356-windows-native-e2e",
                    },
                }
            },
        }
        _make_minimal_echo_repo(self.root, reg)
        _write(self.root / int_rel, "void main() {}\n")
        _write(self.root / py_rel, "import sys\nprint('ok')\n")
        _write(
            self.root / wf_rel,
            (
                "name: Issue 356\non:\n  pull_request:\njobs:\n"
                "  issue356-windows-native-e2e:\n    runs-on: windows-latest\n"
                "    steps:\n      - run: python tool/fixtures/generate_issue356_marker_mkv.py\n"
            ),
        )

        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[int_rel, py_rel, wf_rel, tr.REGISTRY_RELPATH],
        )
        self.assertEqual(plan["contract_violations"], [], plan)
        self.assertTrue(plan["run_arch_guard"])
        self.assertTrue(plan["run_registry_gate"])
        self.assertIn(py_rel, plan["python_compile_targets"])
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["run_ios_sim_build"])

        rep = runner.execute_plan(self.root, plan, out_dir=self.root / "out356")
        self.assertEqual(rep["status"], "PASS", rep)


if __name__ == "__main__":
    unittest.main()
