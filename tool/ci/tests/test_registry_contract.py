#!/usr/bin/env python3
"""Adversarial & positive contract tests for tool/ci/test_registry.py + scope_resolver + run_scoped_tests."""

from __future__ import annotations

import json
import os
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


class TestRegistryBaselineAndContracts(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="fresa_reg_")
        self.root = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_real_repo_registry_audit_passes_cleanly(self) -> None:
        audit = tr.verify_repo_registry_audit(
            REPO_ROOT,
            python_test_roots=tr._discover_python_test_roots(REPO_ROOT),
            run_py_compile=True,
        )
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

    def test_adversarial_spoofs_all_rejected_and_hard_blocked(self) -> None:
        target = "apps/echo_app/integration_test/spoof_e2e_test.dart"
        spoof_workflows = {
            "yaml_comment": (
                "name: SpoofYamlComment\n"
                "on:\n"
                "  pull_request:\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      # flutter test -d windows integration_test/spoof_e2e_test.dart\n"
                "      - run: echo hello\n"
            ),
            "shell_comment": (
                "name: SpoofShellComment\n"
                "on:\n"
                "  pull_request:\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: |\n"
                "          # flutter test -d windows integration_test/spoof_e2e_test.dart\n"
                "          echo done\n"
            ),
            "echo_command": (
                "name: SpoofEcho\n"
                "on:\n"
                "  pull_request:\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: |\n"
                "          echo \"flutter test -d windows integration_test/spoof_e2e_test.dart\"\n"
                "          printf '%s\\n' 'flutter test integration_test/spoof_e2e_test.dart'\n"
                "          Write-Output \"flutter test integration_test/spoof_e2e_test.dart\"\n"
            ),
            "disabled_job": (
                "name: SpoofDisabledJob\n"
                "on:\n"
                "  pull_request:\n"
                "jobs:\n"
                "  j:\n"
                "    if: false\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: flutter test -d windows integration_test/spoof_e2e_test.dart\n"
            ),
            "disabled_step_expr": (
                "name: SpoofDisabledStep\n"
                "on:\n"
                "  pull_request:\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - if: ${{ false && github.event_name == 'pull_request' }}\n"
                "        working-directory: apps/echo_app\n"
                "        run: flutter test -d windows integration_test/spoof_e2e_test.dart\n"
            ),
            "dispatch_only_untriggered": (
                "name: SpoofDispatchOnly\n"
                "on:\n"
                "  workflow_dispatch:\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: flutter test -d windows integration_test/spoof_e2e_test.dart\n"
            ),
            "pr_paths_mismatch": (
                "name: SpoofPrPathsMismatch\n"
                "on:\n"
                "  pull_request:\n"
                "    paths:\n"
                "      - 'packages/unrelated/**'\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: flutter test -d windows integration_test/spoof_e2e_test.dart\n"
            ),
            "same_basename_wrong_dir": (
                "name: SpoofWrongDir\n"
                "on:\n"
                "  pull_request:\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - working-directory: packages/other_pkg\n"
                "        run: flutter test integration_test/spoof_e2e_test.dart\n"
            ),
            "build_only_no_execution": (
                "name: SpoofBuildOnly\n"
                "on:\n"
                "  pull_request:\n"
                "jobs:\n"
                "  j:\n"
                "    runs-on: macos-15\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: flutter build ios --simulator --target=integration_test/spoof_e2e_test.dart\n"
            ),
        }

        for case_name, wf_yaml in spoof_workflows.items():
            with self.subTest(spoof=case_name):
                case_root = self.root / case_name
                _make_minimal_echo_repo(case_root)
                _write(case_root / target, "void main() {}\n")
                _write(case_root / ".github/workflows/spoof.yml", wf_yaml)

                plan = sr.resolve_scope(case_root, event="pull_request", changed_files=[target])
                self.assertTrue(
                    plan["contract_violations"],
                    f"{case_name} MUST produce contract_violations, got plan={plan}",
                )
                self.assertIn(target, plan["unregistered_integration_tests"])
                self.assertFalse(plan["full_unit"], f"{case_name} must not fake full_unit")
                self.assertFalse(plan["run_windows"], f"{case_name} must not fake stock windows-build-test")
                self.assertFalse(plan["run_ios_sim_build"], f"{case_name} must not bloat macOS iOS suites")

                rep = runner.execute_plan(case_root, plan, out_dir=case_root / "out")
                self.assertEqual(rep["status"], "FAIL", f"{case_name} MUST hard-fail run_scoped_tests")
                self.assertIn("test_registry_contract", rep["failed_modules"])

    def test_python_script_spoofs_and_syntax_error_rejected(self) -> None:
        script_rel = "tool/fixtures/gen_fixture.py"
        # 1. py_compile-only workflow does NOT satisfy executable invocation contract
        case1 = self.root / "py_compile_only"
        reg1 = {
            "schema_version": 1,
            "integration_tests": {},
            "tool_python_scripts": {
                script_rel: {
                    "kind": "fixture_generator",
                    "owner_module": "feature_player",
                    "compile_check": True,
                    "invoked_by": {"workflow": ".github/workflows/gen.yml"},
                }
            },
        }
        _make_minimal_echo_repo(case1, reg1)
        _write(case1 / script_rel, "print('valid')\n")
        _write(
            case1 / ".github/workflows/gen.yml",
            (
                "name: Gen\n"
                "on:\n"
                "  pull_request:\n"
                "    paths:\n"
                "      - 'tool/fixtures/gen_fixture.py'\n"
                "jobs:\n"
                "  g:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - run: python -m py_compile tool/fixtures/gen_fixture.py\n"
            ),
        )
        plan1 = sr.resolve_scope(case1, event="pull_request", changed_files=[script_rel])
        self.assertTrue(plan1["contract_violations"])
        rep1 = runner.execute_plan(case1, plan1, out_dir=case1 / "out")
        self.assertEqual(rep1["status"], "FAIL")

        # 2. Valid executable workflow BUT syntax-broken .py -> MUST fail via real py_compile
        case2 = self.root / "py_syntax_err"
        _make_minimal_echo_repo(case2, reg1)
        _write(case2 / script_rel, "def broken(:\n    pass\n")
        _write(
            case2 / ".github/workflows/gen.yml",
            (
                "name: Gen\n"
                "on:\n"
                "  pull_request:\n"
                "    paths:\n"
                "      - 'tool/fixtures/gen_fixture.py'\n"
                "jobs:\n"
                "  g:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - run: python tool/fixtures/gen_fixture.py --out out.mkv\n"
            ),
        )
        plan2 = sr.resolve_scope(case2, event="pull_request", changed_files=[script_rel])
        self.assertTrue(any("py_compile failed" in v for v in plan2["contract_violations"]))
        rep2 = runner.execute_plan(case2, plan2, out_dir=case2 / "out")
        self.assertEqual(rep2["status"], "FAIL")
        self.assertIn("test_registry_contract", rep2["failed_modules"])

    def test_pr362_exact_unregistered_set_fails_run_scoped_tests_closed(self) -> None:
        _make_minimal_echo_repo(self.root)
        int_rel = "apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart"
        py_rel = "tool/fixtures/generate_issue356_marker_mkv.py"
        _write(self.root / int_rel, "void main() {}\n")
        _write(self.root / py_rel, "print('mkv')\n")

        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[int_rel, py_rel],
        )
        self.assertEqual(len(plan["contract_violations"]), 2)
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["run_ios_sim_build"])

        rep = runner.execute_plan(self.root, plan, out_dir=self.root / "out")
        self.assertEqual(rep["status"], "FAIL")
        self.assertEqual(rep["failed_modules"], ["test_registry_contract"])

    def test_positive_control_issue355_and_issue357_dedicated_workflows_preserved(self) -> None:
        _make_minimal_echo_repo(self.root)
        t353 = "apps/echo_app/integration_test/issue353_fullscreen_lifecycle_e2e_test.dart"
        t357 = "apps/echo_app/integration_test/issue357_ios_keyboard_space_e2e_test.dart"
        py357 = "tool/rehearsal/ios_uitest_issue357/build_issue357_uitest_proj.py"
        _write(self.root / t353, "void main() {}\n")
        _write(self.root / t357, "void main() {}\n")
        _write(self.root / py357, "print('pbxproj')\n")
        _write(
            self.root / ".github/workflows/issue353-fullscreen-lifecycle-ios.yml",
            (
                "name: Issue 353\n"
                "on:\n"
                "  pull_request:\n"
                "    branches:\n"
                "      - master\n"
                "    paths:\n"
                "      - 'apps/echo_app/integration_test/issue353_fullscreen_lifecycle_e2e_test.dart'\n"
                "jobs:\n"
                "  ios-arm64-353:\n"
                "    runs-on: macos-15\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: |\n"
                "          ci_e2e_run_bounded 720 15 build \\\n"
                "            -- flutter build ios --simulator --debug --no-pub \\\n"
                "              --target=integration_test/issue353_fullscreen_lifecycle_e2e_test.dart 2>&1 | tee build.log\n"
                "      - run: |\n"
                "          python3 \"$GITHUB_WORKSPACE/tool/ci/ios_sim_drive.py\" \\\n"
                "            --target integration_test/issue353_fullscreen_lifecycle_e2e_test.dart\n"
            ),
        )
        _write(
            self.root / ".github/workflows/issue357-ios-keyboard-space.yml",
            (
                "name: Issue 357\n"
                "on:\n"
                "  workflow_dispatch:\n"
                "  pull_request:\n"
                "    branches:\n"
                "      - master\n"
                "    paths:\n"
                "      - 'apps/echo_app/integration_test/issue357_ios_keyboard_space_e2e_test.dart'\n"
                "      - 'tool/rehearsal/ios_uitest_issue357/**'\n"
                "jobs:\n"
                "  issue357-ios-keyboard:\n"
                "    runs-on: macos-15\n"
                "    steps:\n"
                "      - working-directory: apps/echo_app\n"
                "        run: |\n"
                "          ci_e2e_run_bounded 720 15 build \\\n"
                "            -- flutter build ios --simulator --debug --no-pub \\\n"
                "              --target=integration_test/issue357_ios_keyboard_space_e2e_test.dart\n"
                "          python3 \"$GITHUB_WORKSPACE/tool/rehearsal/ios_uitest_issue357/build_issue357_uitest_proj.py\" \"$UITEST_DIR\"\n"
                "      - run: |\n"
                "          xcrun simctl launch \"$SIM_UDID\" app.echospeak.echoApp\n"
                "          xcodebuild test-without-building -xctestrun \"$XCTESTRUN\"\n"
            ),
        )

        p353 = sr.resolve_scope(self.root, event="pull_request", changed_files=[t353])
        self.assertEqual(p353["contract_violations"], [], p353)
        self.assertFalse(p353["full_unit"])
        self.assertFalse(p353["run_windows"])
        self.assertFalse(p353["run_ios_sim_build"])

        p357 = sr.resolve_scope(self.root, event="pull_request", changed_files=[t357, py357])
        self.assertEqual(p357["contract_violations"], [], p357)
        self.assertIn(py357, p357["python_compile_targets"])
        self.assertFalse(p357["full_unit"])
        self.assertFalse(p357["run_windows"])
        self.assertFalse(p357["run_ios_sim_build"])

        rep357 = runner.execute_plan(self.root, p357, out_dir=self.root / "out357")
        self.assertEqual(rep357["status"], "PASS", rep357)

    def test_positive_control_scheme_a_issue356_dedicated_windows_contract(self) -> None:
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
                "name: Issue 356 Native Clip Dictation Windows E2E\n"
                "on:\n"
                "  workflow_dispatch:\n"
                "  pull_request:\n"
                "    branches:\n"
                "      - master\n"
                "    paths:\n"
                "      - 'packages/feature_player/**'\n"
                "      - 'packages/feature_dictation/**'\n"
                "      - 'apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart'\n"
                "      - 'tool/fixtures/generate_issue356_marker_mkv.py'\n"
                "      - '.github/workflows/issue356-native-clip-dictation-windows.yml'\n"
                "jobs:\n"
                "  issue356-windows-native-e2e:\n"
                "    runs-on: windows-latest\n"
                "    timeout-minutes: 25\n"
                "    steps:\n"
                "      - name: Generate synthetic marker MKV fixture\n"
                "        run: python tool/fixtures/generate_issue356_marker_mkv.py --out dist/issue356/marker.mkv\n"
                "      - name: Run real native Windows integration E2E\n"
                "        working-directory: apps/echo_app\n"
                "        run: flutter test -d windows integration_test/issue356_native_clip_dictation_e2e_test.dart\n"
            ),
        )

        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[int_rel, py_rel, wf_rel, tr.REGISTRY_RELPATH],
        )
        self.assertEqual(plan["contract_violations"], [], plan)
        self.assertEqual(plan["unmapped_paths"], [])
        self.assertEqual(plan["unregistered_integration_tests"], [])
        self.assertEqual(plan["unregistered_tool_py_scripts"], [])
        self.assertIn(py_rel, plan["python_compile_targets"])
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["run_ios_sim_build"])

        rep = runner.execute_plan(self.root, plan, out_dir=self.root / "out356")
        self.assertEqual(rep["status"], "PASS", rep)


if __name__ == "__main__":
    unittest.main()
