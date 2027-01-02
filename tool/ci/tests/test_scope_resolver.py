#!/usr/bin/env python3
"""Unit tests & fail-closed negative controls for scope_resolver, run_scoped_tests, and selective e2e_evidence."""

from __future__ import annotations

import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import e2e_evidence as ev  # noqa: E402
import ios_sim_bundle as sim_bundle  # noqa: E402
import ios_sim_drive as sim_drive  # noqa: E402
import run_scoped_tests as runner  # noqa: E402
import scope_resolver as sr  # noqa: E402

REPO_ROOT = Path(__file__).resolve().parents[3]


def _write(path: Path, text: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")


class TestScopeResolverOnRealRepo(unittest.TestCase):
    """Validates selective routing against the real Fresa monorepo tree (read-only)."""

    def test_docs_only_skips_builds_and_unit_tests(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["docs/agents/ci-gates.md", "README.md"],
        )
        self.assertEqual(plan["mode"], "docs_only")
        self.assertFalse(plan["run_unit_tests"])
        self.assertFalse(plan["run_dart_analyze"])
        self.assertFalse(plan["run_backend"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["run_ios_release"])
        self.assertFalse(plan["run_ios_sim_build"])
        self.assertEqual(plan["group_a_suites"], [])
        self.assertEqual(plan["group_b_suites"], [])

    def test_backend_only_runs_backend_and_skips_flutter_windows_ios(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["apps/echo_backend/src/index.ts"],
        )
        self.assertEqual(plan["mode"], "selective")
        self.assertTrue(plan["run_backend"])
        self.assertFalse(plan["run_dart_analyze"])
        self.assertFalse(plan["run_unit_tests"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["full_ios"])

    def test_single_feature_flashcards_avoids_player_dictation_windows_ios(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/feature_flashcards/lib/src/ui/flashcard_view.dart"],
        )
        self.assertEqual(plan["mode"], "selective")
        self.assertFalse(plan["full_unit"])
        self.assertIn("feature_flashcards", plan["affected_packages"])
        self.assertIn("echo_app", plan["affected_packages"])
        self.assertNotIn("feature_player", plan["affected_packages"])
        self.assertNotIn("feature_dictation", plan["affected_packages"])
        self.assertNotIn("feature_import", plan["affected_packages"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["run_backend"])
        self.assertFalse(plan["full_ios"])
        # echo_app should be sliced to only files importing feature_flashcards + smoke tests
        echo_targets = plan["package_test_targets"]["echo_app"]
        self.assertIsInstance(echo_targets, list)
        self.assertLess(len(echo_targets), 15)
        self.assertIn("apps/echo_app/test/composition_root_cold_start_test.dart", echo_targets)
        self.assertIn("apps/echo_app/test/echo_shell_navigation_test.dart", echo_targets)

    def test_player_leaf_ui_excludes_dictation_flashcards_and_slices_player(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/feature_player/lib/src/ui/fullscreen_player_overlay.dart"],
        )
        self.assertEqual(plan["mode"], "selective")
        self.assertIn("feature_player", plan["affected_packages"])
        self.assertNotIn("feature_dictation", plan["affected_packages"])
        self.assertNotIn("feature_flashcards", plan["affected_packages"])
        self.assertNotIn("feature_settings", plan["affected_packages"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["full_ios"])
        # Leaf UI file in large feature_player should slice below 40 files
        fp_targets = plan["package_test_targets"]["feature_player"]
        self.assertIsInstance(fp_targets, list)
        self.assertGreater(len(fp_targets), 10)
        self.assertLess(len(fp_targets), 35)

    def test_domain_event_bus_auto_propagates_clip_created_to_dictation(self) -> None:
        # clip_use_case.dart publishes ClipCreatedEvent which feature_dictation subscribes to.
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/feature_player/lib/src/application/clip_use_case.dart"],
        )
        self.assertIn("feature_player", plan["affected_packages"])
        self.assertIn("feature_dictation", plan["affected_packages"])
        self.assertTrue(
            any("ClipCreatedEvent->feature_dictation" in t for t in plan["domain_event_triggers"]),
            f"expected dynamic DomainEventBus trigger, got {plan['domain_event_triggers']}",
        )
        self.assertNotIn("feature_flashcards", plan["affected_packages"])

    def test_engine_playback_propagates_only_to_adapter_media_and_feature_player(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/engine_playback/lib/src/playback_engine.dart"],
        )
        self.assertEqual(
            set(plan["affected_packages"]),
            {"engine_playback", "adapter_media", "feature_player", "echo_app"},
        )
        self.assertNotIn("feature_dictation", plan["affected_packages"])
        self.assertNotIn("feature_import", plan["affected_packages"])

    def test_smb_connect_routes_only_to_windows_and_group_a_smb_suites(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["third_party/smb_connect/lib/src/connect/smb_connect.dart"],
        )
        self.assertTrue(plan["run_smb_strict"])
        self.assertTrue(plan["run_windows"])
        self.assertFalse(plan["run_ios_release"])
        self.assertTrue(plan["run_ios_sim_build"])
        self.assertEqual(plan["group_a_suites"], ["smb_align", "smb_modal_keyboard"])
        # Backward-compat alias for legacy PR label e2e:issue296
        alias_plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["README.md"],
            labels=["e2e:issue296"],
        )
        self.assertEqual(alias_plan["group_a_suites"], ["smb_modal_keyboard"])
        self.assertEqual(
            alias_plan["ios_module_matrix"],
            [{"platform": "ios", "module": "smb_modal_keyboard"}],
        )
        self.assertEqual(plan["group_b_suites"], [])
        self.assertIn("adapter_sources", plan["affected_packages"])

    def test_adapter_media_routes_to_windows_and_group_b_only(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/adapter_media/lib/src/media_kit_engine_adapter.dart"],
        )
        self.assertTrue(plan["run_windows"])
        self.assertFalse(plan["run_ios_release"])
        self.assertTrue(plan["run_ios_sim_build"])
        self.assertEqual(plan["group_a_suites"], [])
        self.assertEqual(plan["group_b_suites"], ["playback_progress", "clip_save"])

    def test_shared_core_foundation_escalates_to_full_unit(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/core_foundation/lib/src/result.dart"],
        )
        self.assertTrue(plan["full_unit"])
        self.assertGreaterEqual(len(plan["affected_packages"]), 20)
        self.assertFalse(plan["run_ios_release"])

    def test_ci_yml_self_change_escalates_to_full_fail_closed(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=[".github/workflows/ci.yml"],
        )
        self.assertEqual(plan["mode"], "full")
        self.assertTrue(plan["full_unit"])
        self.assertTrue(plan["run_windows"])
        self.assertTrue(plan["run_backend"])
        self.assertTrue(plan["run_ios_release"])
        self.assertTrue(plan["run_ios_sim_build"])
        self.assertEqual(plan["group_a_suites"], list(sr.ALL_GROUP_A_SUITES))
        self.assertEqual(plan["group_b_suites"], list(sr.ALL_GROUP_B_SUITES))
        self.assertTrue(plan["run_ci_py_tests"])

    def test_release_yml_only_runs_workflow_and_ci_py_tests_not_ios(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=[".github/workflows/release.yml", ".github/release.yml"],
        )
        self.assertEqual(plan["unmapped_paths"], [])
        self.assertTrue(plan["run_arch_guard"])
        self.assertTrue(plan["run_ci_py_tests"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["full_ios"])
        self.assertFalse(plan["full_unit"])

    def test_single_test_file_edit_runs_only_that_test(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/feature_player/test/shadowing_studio_test.dart"],
        )
        self.assertEqual(plan["affected_packages"], ["feature_player"])
        self.assertEqual(
            plan["package_test_targets"]["feature_player"],
            ["packages/feature_player/test/shadowing_studio_test.dart"],
        )
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["full_ios"])

    def test_labels_expand_scope_and_never_shrink(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/feature_flashcards/lib/src/ui/flashcard_view.dart"],
            labels=["e2e:clip_save", "ci:windows"],
        )
        self.assertTrue(plan["run_windows"])
        self.assertTrue(plan["run_ios_sim_build"])
        self.assertEqual(plan["group_a_suites"], [])
        self.assertEqual(plan["group_b_suites"], ["clip_save"])
        self.assertIn("feature_flashcards", plan["affected_packages"])

    def test_dry_run_executor_builds_clean_commands(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=["packages/feature_flashcards/lib/src/ui/flashcard_view.dart"],
        )
        dry = runner.execute_plan(
            REPO_ROOT,
            plan,
            out_dir=Path(tempfile.gettempdir()) / "fresa_dry_unused",
            dry_run=True,
        )
        pkgs = [p["package"] for p in dry["planned_packages"]]
        self.assertEqual(pkgs, ["echo_app", "feature_flashcards"])
        # Adaptive parallelism: 2 flutter packages -> -j 2
        self.assertIn("-j 2", dry["planned_packages"][0]["command"])

    def test_smb_strict_runner_resolves_relative_out_dir_before_chdir(self) -> None:
        # Regression for run 52779399527: relative out_dir broke dart test --file-reporter=json:<rel>.
        rel_out = Path("build") / "_tmp_smb_strict_rel_test"
        abs_out = (REPO_ROOT / rel_out).resolve()
        orig_cwd = os.getcwd()
        try:
            os.chdir(REPO_ROOT)
            res = runner._run_smb_strict_signature_tests(REPO_ROOT, rel_out)
            self.assertEqual(res["status"], "PASS", res.get("output", "")[-500:])
            counts = res.get("strict_counts") or {}
            self.assertGreater(counts.get("passed_count", 0), 0)
            self.assertEqual(counts.get("failed_count"), 0)
            self.assertEqual(counts.get("skipped_count"), 0)
            self.assertTrue((abs_out / "smb_connect_strict_signature_tests.ndjson").is_file())
        finally:
            os.chdir(orig_cwd)
            if abs_out.exists():
                import shutil
                shutil.rmtree(abs_out, ignore_errors=True)


class TestDynamicDiscoveryAndFailClosed(unittest.TestCase):
    """Tests newly added modules in arbitrary directories & fail-closed fallbacks on synthetic repos."""

    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="fresa_scope_syn_")
        self.root = Path(self._tmp.name)
        _write(
            self.root / "pubspec.yaml",
            "name: ws\nworkspace:\n  - packages/core_x\n  - modules/feature_new\n",
        )
        _write(
            self.root / "packages/core_x/pubspec.yaml",
            "name: core_x\ndependencies:\n",
        )
        _write(self.root / "packages/core_x/lib/core_x.dart", "class CoreX {}\n")
        _write(self.root / "packages/core_x/test/core_x_test.dart", "void main() {}\n")

        # Newly added module under a non-standard directory `modules/feature_new`!
        _write(
            self.root / "modules/feature_new/pubspec.yaml",
            "name: feature_new\ndependencies:\n  core_x:\n",
        )
        _write(self.root / "modules/feature_new/lib/feature_new.dart", "class NewMod {}\n")
        _write(self.root / "modules/feature_new/test/feature_new_test.dart", "void main() {}\n")

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_newly_added_module_in_arbitrary_directory_discovered_without_error(self) -> None:
        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=["modules/feature_new/lib/feature_new.dart"],
        )
        self.assertEqual(plan["mode"], "selective")
        self.assertEqual(plan["unmapped_paths"], [])
        self.assertEqual(plan["affected_packages"], ["feature_new"])
        self.assertTrue(plan["run_unit_tests"])

    def test_unmapped_code_file_fails_closed_without_full_fallback(self) -> None:
        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=["brand_new_top_dir/script.py"],
        )
        self.assertEqual(plan["unmapped_paths"], ["brand_new_top_dir/script.py"])
        self.assertTrue(plan["unmapped_error"])
        self.assertEqual(plan["mode"], "unmapped_error")
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_unit_tests"])
        self.assertEqual(plan["module_matrix"], [])
        self.assertEqual(plan["affected_packages"], [])

        # CLI must exit non-zero (1) directly rather than silently running full suite.
        import io as _io
        import contextlib as _ctx

        err_buf = _io.StringIO()
        with _ctx.redirect_stderr(err_buf):
            rc = sr.main(
                [
                    "--repo-root",
                    str(self.root),
                    "--event",
                    "pull_request",
                    "--changed-files",
                    "brand_new_top_dir/script.py",
                ]
            )
        self.assertEqual(rc, 1)
        self.assertIn("brand_new_top_dir/script.py", err_buf.getvalue())
        self.assertIn("will NOT silently fall back", err_buf.getvalue())

    def test_module_matrix_contains_only_affected_modules(self) -> None:
        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=["modules/feature_new/lib/feature_new.dart"],
        )
        self.assertFalse(plan["unmapped_error"])
        mods = [m["module"] for m in plan["module_matrix"]]
        self.assertEqual(mods, ["feature_new"])
        self.assertEqual(plan["module_matrix"][0]["platform"], "dart")
        self.assertEqual(plan["module_matrix"][0]["kind"], "package")
        self.assertNotIn("core_x", mods)

    def test_missing_base_sha_fails_closed_to_full(self) -> None:
        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            base_sha="",
            head_sha="HEAD",
            changed_files=None,
        )
        self.assertEqual(plan["mode"], "full")
        self.assertIn("fallback_missing_pr_base_sha", plan["reason"])
        self.assertTrue(plan["full_unit"])
        self.assertTrue(plan["run_windows"])
        self.assertTrue(plan["run_ios_release"])

    def test_invalid_git_repo_fails_closed_to_full(self) -> None:
        plan = sr.resolve_scope(
            self.root,
            event="push",
            base_sha="a" * 40,
            head_sha="b" * 40,
            changed_files=None,
        )
        self.assertEqual(plan["mode"], "full")
        self.assertIn("fallback_push_git_diff_failed", plan["reason"])

    def test_unregistered_integration_test_and_unmapped_tool_py_fail_closed_like_pr362(
        self,
    ) -> None:
        # Reproduce PR #362 (Run 53200821774) exact file set on disk in a
        # synthetic Echo workspace: unregistered integration_test/*_test.dart +
        # unregistered tool/fixtures/*.py alongside feature_player & feature_dictation.
        # Must HARD-BLOCK via contract_violations instead of pretending full_unit
        # or stock windows-build-test verified the new native integration test.
        _write(
            self.root / "pubspec.yaml",
            (
                "name: ws\nworkspace:\n"
                "  - packages/core_x\n"
                "  - packages/feature_dictation\n"
                "  - packages/feature_player\n"
                "  - apps/echo_app\n"
            ),
        )
        for p in ("core_x", "feature_dictation", "feature_player"):
            _write(self.root / f"packages/{p}/pubspec.yaml", f"name: {p}\ndependencies:\n")
            _write(self.root / f"packages/{p}/lib/{p}.dart", f"class {p} {{}}\n")
            _write(self.root / f"packages/{p}/test/{p}_test.dart", "void main() {}\n")
        _write(
            self.root / "packages/feature_dictation/lib/src/application/dictation_scheduler.dart",
            "class DictationScheduler {}\n",
        )
        _write(
            self.root / "packages/feature_player/lib/src/application/clip_use_case.dart",
            "class ClipUseCase {}\n",
        )
        _write(
            self.root / "apps/echo_app/pubspec.yaml",
            (
                "name: echo_app\ndependencies:\n  flutter:\n    sdk: flutter\n"
                "  core_x:\n  feature_dictation:\n  feature_player:\n"
            ),
        )
        _write(
            self.root / "apps/echo_app/test/composition_root_cold_start_test.dart",
            "void main() {}\n",
        )
        _write(
            self.root / "apps/echo_app/test/issue356_clip_dictation_repro_test.dart",
            "void main() {}\n",
        )
        _write(
            self.root / "apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart",
            "void main() {}\n",
        )
        _write(
            self.root / "tool/fixtures/generate_issue356_marker_mkv.py",
            "print('fixture')\n",
        )
        _write(
            self.root / "tool/ci/test_registry.json",
            json.dumps(
                {"schema_version": 1, "integration_tests": {}, "tool_python_scripts": {}},
                indent=2,
            )
            + "\n",
        )
        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[
                "apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart",
                "apps/echo_app/test/issue356_clip_dictation_repro_test.dart",
                "packages/feature_dictation/lib/src/application/dictation_scheduler.dart",
                "packages/feature_player/lib/src/application/clip_use_case.dart",
                "tool/fixtures/generate_issue356_marker_mkv.py",
            ],
        )
        self.assertIn(
            "apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart",
            plan["unmapped_paths"],
        )
        self.assertIn(
            "tool/fixtures/generate_issue356_marker_mkv.py",
            plan["unmapped_paths"],
        )
        self.assertEqual(
            plan["unregistered_integration_tests"],
            ["apps/echo_app/integration_test/issue356_native_clip_dictation_e2e_test.dart"],
        )
        self.assertEqual(
            plan["unregistered_tool_py_scripts"],
            ["tool/fixtures/generate_issue356_marker_mkv.py"],
        )
        self.assertTrue(plan["run_arch_guard"])
        self.assertTrue(plan["run_registry_gate"])
        self.assertTrue(plan["unmapped_error"])
        self.assertEqual(plan["mode"], "unmapped_error")
        self.assertFalse(plan["run_unit_tests"])
        self.assertEqual(len(plan["contract_violations"]), 2)
        # Do NOT masquerade ordinary unit tests or stock windows-build-test as
        # native verification, and do NOT bloat unrelated macOS iOS E2E suites.
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertEqual(plan["group_a_suites"], [])
        self.assertEqual(plan["group_b_suites"], [])
        self.assertFalse(plan["run_ios_sim_build"])
        self.assertIn("unregistered_integration_test_blocked:", plan["reason"])
        self.assertIn("affected_pkgs:", plan["reason"])

    def test_solo_unregistered_integration_test_hard_blocks_without_fake_unit_escalation(
        self,
    ) -> None:
        _write(
            self.root / "pubspec.yaml",
            "name: ws\nworkspace:\n  - packages/core_x\n  - packages/pkg_a\n  - packages/pkg_b\n  - apps/echo_app\n",
        )
        for p in ("core_x", "pkg_a", "pkg_b"):
            _write(self.root / f"packages/{p}/pubspec.yaml", f"name: {p}\ndependencies:\n")
        _write(
            self.root / "apps/echo_app/pubspec.yaml",
            "name: echo_app\ndependencies:\n  flutter:\n    sdk: flutter\n  core_x:\n  pkg_a:\n  pkg_b:\n",
        )
        _write(
            self.root / "apps/echo_app/integration_test/brand_new_unregistered_e2e_test.dart",
            "void main() {}\n",
        )
        _write(
            self.root / "tool/ci/test_registry.json",
            json.dumps(
                {"schema_version": 1, "integration_tests": {}, "tool_python_scripts": {}},
                indent=2,
            )
            + "\n",
        )
        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[
                "apps/echo_app/integration_test/brand_new_unregistered_e2e_test.dart",
            ],
        )
        self.assertEqual(
            plan["unmapped_paths"],
            ["apps/echo_app/integration_test/brand_new_unregistered_e2e_test.dart"],
        )
        self.assertEqual(
            plan["unregistered_integration_tests"],
            ["apps/echo_app/integration_test/brand_new_unregistered_e2e_test.dart"],
        )
        self.assertTrue(plan["run_arch_guard"])
        self.assertTrue(plan["unmapped_error"])
        self.assertEqual(plan["mode"], "unmapped_error")
        self.assertFalse(plan["run_unit_tests"])
        self.assertTrue(plan["run_registry_gate"])
        self.assertTrue(plan["contract_violations"])
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["run_ios_sim_build"])

    def test_dedicated_workflow_integration_test_must_be_explicitly_registered_and_schedules_verify(
        self,
    ) -> None:
        # Synthetic repo with an app root + explicitly registered dedicated workflow.
        _write(
            self.root / "pubspec.yaml",
            "name: ws\nworkspace:\n  - packages/core_x\n  - packages/pkg_a\n  - packages/pkg_b\n  - apps/demo_app\n",
        )
        for p in ("pkg_a", "pkg_b"):
            _write(self.root / f"packages/{p}/pubspec.yaml", f"name: {p}\ndependencies:\n")
            _write(self.root / f"packages/{p}/lib/{p}.dart", f"class {p} {{}}\n")
            _write(self.root / f"packages/{p}/test/{p}_test.dart", "void main() {}\n")
        _write(
            self.root / "apps/demo_app/pubspec.yaml",
            "name: demo_app\ndependencies:\n  flutter:\n    sdk: flutter\n  core_x:\n  pkg_a:\n  pkg_b:\n",
        )
        _write(
            self.root / "apps/demo_app/test/composition_root_cold_start_test.dart",
            "void main() {}\n",
        )
        _write(
            self.root / "apps/demo_app/integration_test/dedicated_native_e2e_test.dart",
            "void main() {}\n",
        )
        _write(
            self.root / ".github/workflows/dedicated-native-e2e.yml",
            (
                "name: Dedicated\n"
                "on:\n"
                "  pull_request:\n"
                "    paths:\n"
                "      - 'apps/demo_app/integration_test/dedicated_native_e2e_test.dart'\n"
                "jobs:\n"
                "  run:\n"
                "    runs-on: windows-latest\n"
                "    steps:\n"
                "      - working-directory: apps/demo_app\n"
                "        run: flutter test -d windows integration_test/dedicated_native_e2e_test.dart\n"
            ),
        )
        _write(
            self.root / "tool/ci/test_registry.json",
            json.dumps(
                {
                    "schema_version": 1,
                    "integration_tests": {
                        "apps/demo_app/integration_test/dedicated_native_e2e_test.dart": {
                            "kind": "dedicated_workflow",
                            "workflow": ".github/workflows/dedicated-native-e2e.yml",
                            "job": "run",
                            "owner_module": "demo_app",
                        }
                    },
                    "tool_python_scripts": {},
                },
                indent=2,
            )
            + "\n",
        )
        plan = sr.resolve_scope(
            self.root,
            event="pull_request",
            changed_files=[
                "apps/demo_app/integration_test/dedicated_native_e2e_test.dart",
            ],
        )
        self.assertEqual(plan["unmapped_paths"], [])
        self.assertEqual(plan["unregistered_integration_tests"], [])
        self.assertEqual(plan["contract_violations"], [])
        # Always schedules arch_guard (check_workflows.dart) + registry gate in verify!
        self.assertTrue(plan["run_arch_guard"])
        self.assertTrue(plan["run_registry_gate"])
        self.assertTrue(plan["run_unit_tests"])
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertIn(
            "dedicated_workflow_registered:dedicated_native_e2e_test.dart",
            plan["reason"],
        )

    def test_pure_feature_player_and_dictation_stay_fast_selective_without_unregistered_e2e(
        self,
    ) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="pull_request",
            changed_files=[
                "packages/feature_dictation/lib/src/application/dictation_scheduler.dart",
                "packages/feature_player/lib/src/application/clip_use_case.dart",
            ],
        )
        self.assertEqual(plan["mode"], "selective")
        self.assertEqual(plan["unmapped_paths"], [])
        self.assertEqual(plan["unregistered_integration_tests"], [])
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["full_ios"])
        self.assertEqual(
            plan["affected_packages"],
            ["echo_app", "feature_dictation", "feature_player"],
        )


class TestSelectiveE2EAggregationAndTriage(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="fresa_sel_agg_")
        self.root = Path(self._tmp.name)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def test_selective_single_suite_aggregation_pass_and_missing_sim_build_fails_closed(self) -> None:
        base = self.root / "e2e"
        sha = "c" * 40
        tree = "d" * 40
        run_id = "999001"
        out_dir = base / "group3_clip_save"
        out_dir.mkdir(parents=True, exist_ok=True)
        _write(
            out_dir / "evidence_verify.json",
            json.dumps({"status": "PASS", "errors": [], "marker_checks": {}, "artifact_checks": {}}),
        )
        ev.write_suite_evidence(
            suite="clip_save",
            out_dir=str(out_dir),
            sha=sha,
            tree_sha=tree,
            run_id=run_id,
            run_url="https://example.invalid/run/999001",
            event="pull_request",
            ref="ci/test",
            pr_head_sha=sha,
            job_status="success",
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
            verify_outcome="success",
            build_sec=120,
            bootstatus_sec=10,
            drive_sec=90,
        )

        # Pass when ios-sim-build + ios-e2e-group-b succeeded and only clip_save is required.
        needs_ok = json.dumps(
            {
                "ios-sim-build": {"result": "success"},
                "ios-e2e-group-b": {"result": "success"},
                "ios-e2e-group-a": {"result": "skipped"},
                "ios-build-release": {"result": "skipped"},
            }
        )
        summary_ok = ev.aggregate_ios(
            needs_json=needs_ok,
            expected_sha=sha,
            expected_tree=tree,
            expected_run_id=run_id,
            run_url="https://example.invalid/run/999001",
            pr_head_sha=sha,
            base_dir=str(base),
            group2_file_present=True,
            summary_out=str(base / "ok.json"),
            require_ios_release=False,
            required_suites=["clip_save"],
            require_sim_build_job=True,
        )
        self.assertEqual(summary_ok["status"], "PASS", summary_ok["failures"])
        self.assertEqual(summary_ok["required_gates"], ["clip_save"])

        # Fail-closed when ios-sim-build failed/skipped
        needs_bad = json.dumps(
            {
                "ios-sim-build": {"result": "failure"},
                "ios-e2e-group-b": {"result": "success"},
            }
        )
        summary_bad = ev.aggregate_ios(
            needs_json=needs_bad,
            expected_sha=sha,
            expected_tree=tree,
            expected_run_id=run_id,
            run_url="https://example.invalid/run/999001",
            pr_head_sha=sha,
            base_dir=str(base),
            group2_file_present=True,
            summary_out=str(base / "bad.json"),
            require_ios_release=False,
            required_suites=["clip_save"],
            require_sim_build_job=True,
        )
        self.assertEqual(summary_bad["status"], "FAIL")
        self.assertTrue(any("ios-sim-build" in f for f in summary_bad["failures"]))

    def test_release_triage_maps_failed_suite_and_unit_module(self) -> None:
        ios_sum = self.root / "ios_gate_summary.json"
        _write(
            ios_sum,
            json.dumps(
                {
                    "status": "FAIL",
                    "gates": {
                        "clip_save": {"verified": False, "errors": ["missing marker"]},
                        "smb_align": {"verified": True, "errors": []},
                    },
                }
            ),
        )
        unit_rep = self.root / "scoped_test_report.json"
        _write(unit_rep, json.dumps({"status": "FAIL", "failed_modules": ["feature_player"]}))

        triage = runner.build_release_triage(
            tag="v0.2.8",
            sha="e" * 40,
            run_id="555",
            run_url="https://example.invalid/run/555",
            needs_json=json.dumps({"verify": {"result": "failure"}, "verify-ios-e2e": {"result": "failure"}}),
            ios_summary_path=str(ios_sum),
            unit_report_path=str(unit_rep),
        )
        items = {a["failed_item"]: a for a in triage["attributions"]}
        self.assertIn("feature_player", items)
        self.assertIn("clip_save", items)
        self.assertIn("e2e:clip_save", items["clip_save"]["reverify_hint"])

    def test_ios_sim_drive_parser_accepts_driver_exe(self) -> None:
        args = sim_drive._build_parser().parse_args(
            [
                "--udid",
                "UDID-1",
                "--app-path",
                "Runner.app",
                "--target",
                "integration_test/ci_suite_runner_test.dart",
                "--driver-exe",
                "/tmp/driver_exe",
            ]
        )
        self.assertEqual(args.driver_exe, "/tmp/driver_exe")

    def test_master_push_stays_selective_for_single_module(self) -> None:
        plan = sr.resolve_scope(
            REPO_ROOT,
            event="push",
            changed_files=["packages/feature_dictation/lib/src/ui/dictation_view.dart"],
        )
        self.assertEqual(plan["mode"], "selective")
        self.assertFalse(plan["full_unit"])
        self.assertFalse(plan["run_windows"])
        self.assertFalse(plan["full_ios"])
        self.assertIn("feature_dictation", plan["affected_packages"])
        self.assertNotIn("feature_player", plan["affected_packages"])

    def test_sim_bundle_pack_unpack_and_tamper_detection(self) -> None:
        app_dir = self.root / "src" / "Runner.app"
        _write(app_dir / "Info.plist", "<plist/>")
        _write(app_dir / "Runner", "bin" * 500)
        drv = self.root / "src" / "driver_exe"
        _write(drv, "X" * 2048)
        tsum = self.root / "src" / "build_timeout_summary.json"
        _write(tsum, json.dumps({"status": "ok", "exit_code": 0}))

        bundle_dir = self.root / "bundle"
        manifest = sim_bundle.pack_sim_bundle(
            app_dir=app_dir,
            driver_exe=drv,
            build_timeout_summary=tsum,
            out_dir=bundle_dir,
            sha="a" * 40,
            tree_sha="b" * 40,
            run_id="777",
            build_sec=180,
        )
        self.assertEqual(manifest["build_sec"], 180)

        unpack_ok = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=bundle_dir,
            unpack_dir=self.root / "unpacked",
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="777",
            copy_summary_to=[self.root / "slot1"],
        )
        self.assertTrue(unpack_ok["verified"], unpack_ok["errors"])
        self.assertTrue((self.root / "slot1" / "build_timeout_summary.json").is_file())

        # Negative control: wrong tree_sha fails closed
        unpack_bad_sha = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=bundle_dir,
            unpack_dir=self.root / "unpacked2",
            expected_sha="a" * 40,
            expected_tree="z" * 40,
            expected_run_id="777",
        )
        self.assertFalse(unpack_bad_sha["verified"])

        # Negative control: tampered driver_exe fails closed
        _write(bundle_dir / "driver_exe", "TAMPERED" * 300)
        unpack_tampered = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=bundle_dir,
            unpack_dir=self.root / "unpacked3",
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="777",
        )
        self.assertFalse(unpack_tampered["verified"])
        self.assertTrue(any("driver_exe sha256 mismatch" in e for e in unpack_tampered["errors"]))

    def test_sim_bundle_pack_unpack_with_prebuilt_photos_auth_uitest_and_negative_controls(
        self,
    ) -> None:
        import tarfile as _tarfile

        app_dir = self.root / "src_auth" / "Runner.app"
        _write(app_dir / "Info.plist", "<plist/>")
        drv = self.root / "src_auth" / "driver_exe"
        _write(drv, "D" * 2048)
        tsum = self.root / "src_auth" / "build_timeout_summary.json"
        _write(tsum, json.dumps({"status": "ok", "exit_code": 0}))
        auth_dir = self.root / "src_auth" / "products"
        _write(
            auth_dir / "PhotosAuthUITests_iphonesimulator18.5-x86_64.xctestrun",
            "<plist/>",
        )
        _write(
            auth_dir / "Debug-iphonesimulator" / "PhotosAuthUITests-Runner.app" / "Info.plist",
            "<plist/>",
        )
        _write(
            auth_dir
            / "Debug-iphonesimulator"
            / "PhotosAuthUITests-Runner.app"
            / "PlugIns"
            / "PhotosAuthUITests.xctest"
            / "Info.plist",
            "<plist/>",
        )
        _write(
            auth_dir / "photos_auth_uitest_manifest.json",
            json.dumps({"schema_version": 1, "bundle_id": "app.echospeak.echoApp"}),
        )

        # Positive control: pack + unpack-verify with --require-photos-auth-uitest
        bundle_dir = self.root / "bundle_auth"
        manifest = sim_bundle.pack_sim_bundle(
            app_dir=app_dir,
            driver_exe=drv,
            build_timeout_summary=tsum,
            out_dir=bundle_dir,
            sha="a" * 40,
            tree_sha="b" * 40,
            run_id="888",
            build_sec=195,
            photos_auth_uitest_dir=auth_dir,
        )
        self.assertIn("photos_auth_uitest_tar_sha256", manifest)
        unpack_ok = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=bundle_dir,
            unpack_dir=self.root / "unpacked_auth",
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="888",
            require_photos_auth_uitest=True,
        )
        self.assertTrue(unpack_ok["verified"], unpack_ok["errors"])
        self.assertTrue(
            (Path(unpack_ok["photos_auth_uitest_dir"]) / "PhotosAuthUITests_iphonesimulator18.5-x86_64.xctestrun").is_file()
        )

        # Positive control 2: legitimate Xcode relative framework symlinks stay allowed
        good_sym_tar = self.root / "good_xcode_symlink.tar"
        with _tarfile.open(good_sym_tar, "w") as tf:
            for rel, payload in (
                ("photos_auth_uitest/photos_auth_uitest_manifest.json", b"{}"),
                ("photos_auth_uitest/PhotosAuthUITests_iphonesimulator18.5-x86_64.xctestrun", b"<plist/>"),
                ("photos_auth_uitest/Debug-iphonesimulator/PhotosAuthUITests-Runner.app/Frameworks/Foo.framework/Versions/A/Foo", b"bin"),
            ):
                ti = _tarfile.TarInfo(rel)
                ti.size = len(payload)
                tf.addfile(ti, io.BytesIO(payload))
            sym1 = _tarfile.TarInfo(
                "photos_auth_uitest/Debug-iphonesimulator/PhotosAuthUITests-Runner.app/Frameworks/Foo.framework/Versions/Current"
            )
            sym1.type = _tarfile.SYMTYPE
            sym1.linkname = "A"
            tf.addfile(sym1)
            sym2 = _tarfile.TarInfo(
                "photos_auth_uitest/Debug-iphonesimulator/PhotosAuthUITests-Runner.app/Frameworks/Foo.framework/Foo"
            )
            sym2.type = _tarfile.SYMTYPE
            sym2.linkname = "Versions/Current/Foo"
            tf.addfile(sym2)
        self.assertEqual(
            sim_bundle.validate_tar_archive_members(
                good_sym_tar,
                expected_top_dir="photos_auth_uitest",
                required_relpaths=("photos_auth_uitest/photos_auth_uitest_manifest.json",),
                exact_xctestrun_count=1,
            ),
            [],
        )

        # Negative control 1: tampered photos_auth_uitest.tar fails closed
        (bundle_dir / "photos_auth_uitest.tar").write_bytes(b"corrupt-tar-bytes")
        unpack_bad_tar = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=bundle_dir,
            unpack_dir=self.root / "unpacked_auth_bad",
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="888",
            require_photos_auth_uitest=True,
        )
        self.assertFalse(unpack_bad_tar["verified"])
        self.assertTrue(
            any("photos_auth_uitest.tar sha256 mismatch" in e for e in unpack_bad_tar["errors"])
        )

        # Negative control 2: bundle packed without photos_auth_uitest fails closed when required
        bundle_no_auth = self.root / "bundle_no_auth"
        sim_bundle.pack_sim_bundle(
            app_dir=app_dir,
            driver_exe=drv,
            build_timeout_summary=tsum,
            out_dir=bundle_no_auth,
            sha="a" * 40,
            tree_sha="b" * 40,
            run_id="889",
            build_sec=190,
        )
        unpack_missing_auth = sim_bundle.unpack_and_verify_sim_bundle(
            bundle_dir=bundle_no_auth,
            unpack_dir=self.root / "unpacked_no_auth",
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="889",
            require_photos_auth_uitest=True,
        )
        self.assertFalse(unpack_missing_auth["verified"])
        self.assertTrue(
            any("manifest missing photos_auth_uitest_tar_sha256" in e for e in unpack_missing_auth["errors"])
        )

        # Negative control 3: tar path traversal, unexpected top-level entry, escaping symlink,
        # and ambiguous duplicate .xctestrun MUST fail closed BEFORE extraction.
        bad_cases = [
            ("traversal", [("photos_auth_uitest/../evil.txt", b"x", None)]),
            ("absolute", [("/tmp/evil.txt", b"x", None)]),
            ("unexpected_top", [("other_dir/file.txt", b"x", None)]),
            (
                "escaping_symlink",
                [
                    ("photos_auth_uitest/photos_auth_uitest_manifest.json", b"{}", None),
                    ("photos_auth_uitest/A.xctestrun", b"<plist/>", None),
                    ("photos_auth_uitest/evil_link", b"", "../../../etc/passwd"),
                ],
            ),
            (
                "ambiguous_xctestrun",
                [
                    ("photos_auth_uitest/photos_auth_uitest_manifest.json", b"{}", None),
                    ("photos_auth_uitest/A.xctestrun", b"<plist/>", None),
                    ("photos_auth_uitest/B.xctestrun", b"<plist/>", None),
                ],
            ),
        ]
        for label, entries in bad_cases:
            bad_tar = self.root / f"bad_{label}.tar"
            with _tarfile.open(bad_tar, "w") as tf:
                for name, payload, sym_target in entries:
                    ti = _tarfile.TarInfo(name)
                    if sym_target is not None:
                        ti.type = _tarfile.SYMTYPE
                        ti.linkname = sym_target
                        tf.addfile(ti)
                    else:
                        ti.size = len(payload)
                        tf.addfile(ti, io.BytesIO(payload))
            errs = sim_bundle.validate_tar_archive_members(
                bad_tar,
                expected_top_dir="photos_auth_uitest",
                required_relpaths=("photos_auth_uitest/photos_auth_uitest_manifest.json",),
                exact_xctestrun_count=1,
            )
            self.assertTrue(errs, f"Expected fail-closed tar validation error for {label}")

    def test_ci_and_release_workflows_enforce_prebuilt_photos_auth_contract_parity(
        self,
    ) -> None:
        wf_prebuilt_env = (
            (".github/workflows/ci.yml", '--prebuilt-uitest-dir "$IOS_MOD_PHOTOS_AUTH_UITEST_DIR"'),
            (".github/workflows/release.yml", '--prebuilt-uitest-dir "$GROUP_B_PHOTOS_AUTH_UITEST_DIR"'),
        )
        shared_tokens = (
            "build-auth-uitest",
            "--photos-auth-uitest-dir",
            "--require-photos-auth-uitest",
            "--require-prebuilt-uitest",
        )
        for wf_rel, dir_tok in wf_prebuilt_env:
            text = (REPO_ROOT / wf_rel).read_text(encoding="utf-8")
            for tok in (*shared_tokens, dir_tok):
                self.assertIn(tok, text, f"{wf_rel} missing prebuilt PhotoKit contract token {tok!r}")

    def test_windows_gate_aggregator_selective_and_fail_closed(self) -> None:
        # Selective contract pass
        ok_sel = sim_bundle.aggregate_windows_gate(
            needs_json=json.dumps({"scope": {"result": "success"}, "verify": {"result": "success"}}),
            run_windows=False,
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="100",
            evidence_path=self.root / "unused.json",
            repo_root=REPO_ROOT,
        )
        self.assertEqual(ok_sel["status"], "PASS", ok_sel["errors"])

        # Selective fail-closed when verify failed
        bad_sel = sim_bundle.aggregate_windows_gate(
            needs_json=json.dumps({"scope": {"result": "success"}, "verify": {"result": "failure"}}),
            run_windows=False,
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="100",
            evidence_path=self.root / "unused.json",
            repo_root=REPO_ROOT,
        )
        self.assertEqual(bad_sel["status"], "FAIL")

        # Full Windows mode requires matching sha/tree/run_id evidence
        ev_file = self.root / "win_ev.json"
        _write(
            ev_file,
            json.dumps(
                {
                    "status": "PASS",
                    "sha": "a" * 40,
                    "tree_sha": "b" * 40,
                    "run_id": "100",
                }
            ),
        )
        ok_full = sim_bundle.aggregate_windows_gate(
            needs_json=json.dumps(
                {
                    "scope": {"result": "success"},
                    "verify": {"result": "success"},
                    "windows-build-test": {"result": "success"},
                }
            ),
            run_windows=True,
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="100",
            evidence_path=ev_file,
            repo_root=REPO_ROOT,
        )
        self.assertEqual(ok_full["status"], "PASS", ok_full["errors"])

        bad_full = sim_bundle.aggregate_windows_gate(
            needs_json=json.dumps(
                {
                    "scope": {"result": "success"},
                    "verify": {"result": "success"},
                    "windows-build-test": {"result": "skipped"},
                }
            ),
            run_windows=True,
            expected_sha="a" * 40,
            expected_tree="b" * 40,
            expected_run_id="100",
            evidence_path=ev_file,
            repo_root=REPO_ROOT,
        )
        self.assertEqual(bad_full["status"], "FAIL")


if __name__ == "__main__":
    unittest.main()
