#!/usr/bin/env python3
"""Offline Red-Green unit tests for content-addressed iOS CI artifact reuse.

Verifies:
- Deterministic cache keys sensitive to source, Dart entrypoint, transitive test
  imports, dart-defines, lockfiles, SDK/Xcode versions, platform, mode, and arch.
- Fail-closed rejection when a different Dart entrypoint attempts to reuse an
  artifact, or when any byte/file/symlink in a restored bundle is modified.
- Precompiled Dart driver `.dill` validation and kernel magic-byte enforcement.
- XCTest `build-for-testing` -> `test-without-building` `.xctestrun` relocation
  with content-hash verification.
- `ios_sim_drive.py` `--artifact-manifest`, `--sim-env` (`SIMCTL_CHILD_*`), and
  precompiled `.dill` driver integration.
- `e2e_evidence.py` fail-closed `build_cache_verify.json` acceptance/rejection.
"""

from __future__ import annotations

import json
import os
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

CI_DIR = Path(__file__).resolve().parent.parent
if str(CI_DIR) not in sys.path:
    sys.path.insert(0, str(CI_DIR))

import e2e_evidence  # noqa: E402
import ios_artifact_cache  # noqa: E402
import ios_sim_drive  # noqa: E402


FIXED_SDK = {
    "flutter_version": "3.50.3",
    "flutter_engine": "abcdef1234567890",
    "dart_version": "3.11.0+deadbeef",
    "xcode_version": "Xcode 16.4 / Build version 16F6",
    "ios_sdk_version": "18.5",
}


def _write_text(path: Path, text: str) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8", newline="\n")
    return path


def _make_fake_repo(root: Path) -> Path:
    _write_text(root / "pubspec.yaml", "name: echo_speak_workspace\n")
    _write_text(root / "pubspec.lock", "packages:\n  test: 1.0.0\n")
    _write_text(root / "apps/echo_app/pubspec.yaml", "name: echo_app\n")
    _write_text(root / "apps/echo_app/lib/main.dart", "void main() {}\n")
    _write_text(root / "apps/echo_app/ios/Runner/AppDelegate.swift", "// swift\n")
    _write_text(
        root / "apps/echo_app/ios/Runner.xcodeproj/project.pbxproj",
        "// pbxproj\n",
    )
    _write_text(root / "packages/core_foundation/pubspec.yaml", "name: core_foundation\n")
    _write_text(root / "packages/core_foundation/lib/core.dart", "const k = 1;\n")
    _write_text(
        root / "apps/echo_app/integration_test/suite_a_test.dart",
        "void main() { print('A'); }\n",
    )
    _write_text(
        root / "apps/echo_app/integration_test/suite_b_test.dart",
        "void main() { print('B'); }\n",
    )
    _write_text(
        root / "apps/echo_app/integration_test/ci_suite_runner_test.dart",
        "import 'suite_a_test.dart' as a;\nimport 'suite_b_test.dart' as b;\nvoid main() {}\n",
    )
    _write_text(
        root / "apps/echo_app/test_driver/integration_test.dart",
        "void main() {}\n",
    )
    _write_text(
        root / "tool/rehearsal/ios_uitest/RehearsalUITests.swift",
        "final class RehearsalUITests {}\n",
    )
    _write_text(
        root / "tool/rehearsal/ios_uitest/Info.plist",
        "<plist></plist>\n",
    )
    _write_text(root / "docs/unrelated.md", "# Unrelated doc\n")
    return root


def _make_fake_sim_app(app_dir: Path) -> Path:
    _write_text(app_dir / "Info.plist", "<plist>app</plist>\n")
    (app_dir / "Runner").write_bytes(b"\xcf\xfa\xed\xfeFAKE_MACHO_BINARY")
    kb = app_dir / "Frameworks/App.framework/flutter_assets/kernel_blob.bin"
    kb.parent.mkdir(parents=True, exist_ok=True)
    kb.write_bytes(ios_artifact_cache.DART_KERNEL_MAGIC + b"FAKE_KERNEL_PAYLOAD")
    if os.name == "posix":
        link_path = app_dir / "Frameworks/App.framework/CurrentLink"
        os.symlink("flutter_assets", link_path)
    return app_dir


class TestIosArtifactCache(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="ios_artifact_cache_test_")
        self.tmp = Path(self._tmp.name)
        self.repo = _make_fake_repo(self.tmp / "repo")

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def _fp(self, **overrides: Any) -> Dict[str, Any]:
        kwargs: Dict[str, Any] = {
            "repo_root": self.repo,
            "artifact_kind": "sim-app",
            "target": "integration_test/suite_a_test.dart",
            "platform": "iphonesimulator",
            "build_mode": "debug",
            "arch": "x86_64",
            "dart_defines": ["ECHO_TEST_MKV_URL=http://127.0.0.1:18765/active_test.mkv"],
            "sdk_overrides": dict(FIXED_SDK),
        }
        kwargs.update(overrides)
        return ios_artifact_cache.compute_fingerprint(**kwargs)

    def test_cache_key_is_deterministic_and_ignores_unrelated_files(self) -> None:
        fp1 = self._fp()
        fp2 = self._fp()
        self.assertEqual(fp1["cache_key"], fp2["cache_key"])

        # Order of dart-defines must not change key.
        fp_d1 = self._fp(dart_defines=["A=1", "B=2"])
        fp_d2 = self._fp(dart_defines=["B=2", "A=1"])
        self.assertEqual(fp_d1["cache_key"], fp_d2["cache_key"])

        # Editing an unrelated doc or a non-imported test file must not bust key.
        _write_text(self.repo / "docs/unrelated.md", "# Changed doc\n")
        _write_text(
            self.repo / "apps/echo_app/integration_test/suite_b_test.dart",
            "void main() { print('B_CHANGED'); }\n",
        )
        # Flutter pub get generated files in ios/ must not shift key between clean
        # checkout (warm cache hit without pub get) and post-pub-get checkout.
        _write_text(
            self.repo / "apps/echo_app/ios/Runner/GeneratedPluginRegistrant.h",
            "// generated\n",
        )
        _write_text(
            self.repo / "apps/echo_app/ios/Runner/GeneratedPluginRegistrant.m",
            "// generated\n",
        )
        _write_text(
            self.repo / "apps/echo_app/ios/Flutter/Generated.xcconfig",
            "FLUTTER_ROOT=/tmp/flutter\n",
        )
        fp3 = self._fp()
        self.assertEqual(fp1["cache_key"], fp3["cache_key"])

    def test_cache_key_changes_for_every_build_input_dimension(self) -> None:
        base = self._fp()

        # 1. Different Dart entrypoint MUST produce a different key.
        diff_target = self._fp(target="integration_test/suite_b_test.dart")
        self.assertNotEqual(base["cache_key"], diff_target["cache_key"])

        # 2. Different dart-define value.
        diff_define = self._fp(
            dart_defines=["ECHO_TEST_MKV_URL=http://127.0.0.1:19999/other.mkv"]
        )
        self.assertNotEqual(base["cache_key"], diff_define["cache_key"])

        # 3. Different arch / platform / build_mode.
        self.assertNotEqual(base["cache_key"], self._fp(arch="arm64")["cache_key"])
        self.assertNotEqual(
            base["cache_key"], self._fp(platform="iphoneos")["cache_key"]
        )
        self.assertNotEqual(
            base["cache_key"], self._fp(build_mode="release")["cache_key"]
        )

        # 4. Different SDK version / Xcode / Flutter version.
        sdk2 = dict(FIXED_SDK, ios_sdk_version="18.6")
        self.assertNotEqual(
            base["cache_key"], self._fp(sdk_overrides=sdk2)["cache_key"]
        )
        sdk3 = dict(FIXED_SDK, flutter_version="3.51.0")
        self.assertNotEqual(
            base["cache_key"], self._fp(sdk_overrides=sdk3)["cache_key"]
        )

        # 5. Editing product source or lockfile busts key.
        _write_text(self.repo / "packages/core_foundation/lib/core.dart", "const k = 2;\n")
        self.assertNotEqual(base["cache_key"], self._fp()["cache_key"])

        base_after_src = self._fp()
        _write_text(self.repo / "pubspec.lock", "packages:\n  test: 2.0.0\n")
        self.assertNotEqual(base_after_src["cache_key"], self._fp()["cache_key"])

    def test_unified_runner_hashes_transitive_imported_suites(self) -> None:
        fp1 = self._fp(target="integration_test/ci_suite_runner_test.dart")
        _write_text(
            self.repo / "apps/echo_app/integration_test/suite_b_test.dart",
            "void main() { print('B_UPDATED'); }\n",
        )
        fp2 = self._fp(target="integration_test/ci_suite_runner_test.dart")
        self.assertNotEqual(
            fp1["cache_key"],
            fp2["cache_key"],
            "Unified runner key must change when any imported suite changes",
        )

    def test_manifest_verify_passes_and_fails_closed_on_mismatch_or_tamper(self) -> None:
        app_dir = _make_fake_sim_app(self.tmp / "Runner.app")
        manifest_path = self.tmp / "Runner.app.manifest.json"
        fp_a = self._fp(target="integration_test/suite_a_test.dart")

        ios_artifact_cache.write_manifest(
            fingerprint=fp_a,
            artifact_path=app_dir,
            manifest_out=manifest_path,
        )

        # Happy path verification.
        ok = ios_artifact_cache.verify_manifest(
            manifest_path=manifest_path,
            artifact_path=app_dir,
            expected_fingerprint=fp_a,
            expected_artifact_kind="sim-app",
            expected_target="integration_test/suite_a_test.dart",
        )
        self.assertTrue(ok["verified"], ok)
        self.assertEqual(ok["status"], "verified")

        # RED: Different Dart entrypoint MUST be rejected fail-closed!
        fp_b = self._fp(target="integration_test/suite_b_test.dart")
        wrong_entry = ios_artifact_cache.verify_manifest(
            manifest_path=manifest_path,
            artifact_path=app_dir,
            expected_fingerprint=fp_b,
            expected_artifact_kind="sim-app",
            expected_target="integration_test/suite_b_test.dart",
        )
        self.assertFalse(wrong_entry["verified"])
        self.assertTrue(
            any("target_mismatch" in e for e in wrong_entry["errors"]),
            wrong_entry["errors"],
        )

        # RED: Tampering a single byte in kernel_blob.bin MUST fail verification!
        kb = app_dir / "Frameworks/App.framework/flutter_assets/kernel_blob.bin"
        orig_kb = kb.read_bytes()
        kb.write_bytes(orig_kb + b"X")
        tampered = ios_artifact_cache.verify_manifest(
            manifest_path=manifest_path,
            artifact_path=app_dir,
            expected_fingerprint=fp_a,
            expected_artifact_kind="sim-app",
            expected_target="integration_test/suite_a_test.dart",
        )
        self.assertFalse(tampered["verified"])
        self.assertTrue(
            any("content_hash_mismatch" in e for e in tampered["errors"]),
            tampered["errors"],
        )
        kb.write_bytes(orig_kb)

        # RED: Injecting an unexpected file MUST fail verification!
        extra = app_dir / "injected.txt"
        extra.write_text("rogue", encoding="utf-8")
        extra_rep = ios_artifact_cache.verify_manifest(
            manifest_path=manifest_path,
            artifact_path=app_dir,
            expected_fingerprint=fp_a,
        )
        self.assertFalse(extra_rep["verified"])
        self.assertTrue(
            any("extra file" in e for e in extra_rep["errors"]),
            extra_rep["errors"],
        )
        extra.unlink()

    def test_prebuild_fingerprint_json_survives_in_place_pod_install_mutations(self) -> None:
        """Simulates `flutter build ios` mutating project.pbxproj & creating Podfile.lock."""
        app_dir = _make_fake_sim_app(self.tmp / "Runner_pod.app")
        fp_json = self.tmp / "prebuild_fp.json"
        manifest_path = self.tmp / "Runner_pod.manifest.json"

        # Step 1: Compute pre-build fingerprint on clean checkout.
        rc = ios_artifact_cache.main(
            [
                "compute-key",
                "--repo-root",
                str(self.repo),
                "--artifact-kind",
                "sim-app",
                "--target",
                "integration_test/ci_suite_runner_test.dart",
                "--platform",
                "iphonesimulator",
                "--build-mode",
                "debug",
                "--arch",
                "x86_64",
                "--flutter-version",
                FIXED_SDK["flutter_version"],
                "--flutter-engine",
                FIXED_SDK["flutter_engine"],
                "--dart-version",
                FIXED_SDK["dart_version"],
                "--xcode-version",
                FIXED_SDK["xcode_version"],
                "--ios-sdk-version",
                FIXED_SDK["ios_sdk_version"],
                "--out-json",
                str(fp_json),
            ]
        )
        self.assertEqual(rc, 0)
        pre_fp = json.loads(fp_json.read_text(encoding="utf-8"))

        # Step 2: Simulate CocoaPods mutating project.pbxproj & creating Podfile.lock.
        _write_text(
            self.repo / "apps/echo_app/ios/Runner.xcodeproj/project.pbxproj",
            "// mutated by pod install\n",
        )
        _write_text(self.repo / "apps/echo_app/ios/Podfile.lock", "PODS: []\n")

        # Step 3: write-manifest with --fingerprint-json preserves clean pre-build cache_key.
        rc2 = ios_artifact_cache.main(
            [
                "write-manifest",
                "--repo-root",
                str(self.repo),
                "--artifact-kind",
                "sim-app",
                "--target",
                "integration_test/ci_suite_runner_test.dart",
                "--platform",
                "iphonesimulator",
                "--build-mode",
                "debug",
                "--fingerprint-json",
                str(fp_json),
                "--artifact-path",
                str(app_dir),
                "--manifest-out",
                str(manifest_path),
            ]
        )
        self.assertEqual(rc2, 0)
        written = json.loads(manifest_path.read_text(encoding="utf-8"))
        self.assertEqual(written["cache_key"], pre_fp["cache_key"])

        # Step 4: Restore on clean second runner (without pod mutations) verifies 100%.
        _write_text(
            self.repo / "apps/echo_app/ios/Runner.xcodeproj/project.pbxproj",
            "// pbxproj\n",
        )
        (self.repo / "apps/echo_app/ios/Podfile.lock").unlink()
        rep = ios_artifact_cache.verify_manifest(
            manifest_path=manifest_path,
            artifact_path=app_dir,
            expected_fingerprint=self._fp(
                target="integration_test/ci_suite_runner_test.dart",
                dart_defines=[],
            ),
            expected_artifact_kind="sim-app",
            expected_target="integration_test/ci_suite_runner_test.dart",
            expected_cache_key=pre_fp["cache_key"],
        )
        self.assertTrue(rep["verified"], rep)

    def test_dart_driver_dill_magic_bytes_enforced(self) -> None:
        fp = ios_artifact_cache.compute_fingerprint(
            repo_root=self.repo,
            artifact_kind="dart-driver",
            target="test_driver/integration_test.dart",
            platform="host-dart",
            build_mode="kernel",
            arch="x86_64",
            sdk_overrides=dict(FIXED_SDK),
        )
        bad_dill = self.tmp / "bad.dill"
        bad_dill.write_bytes(b"NOT_A_DART_KERNEL_FILE")
        with self.assertRaises(ValueError):
            ios_artifact_cache.write_manifest(
                fingerprint=fp,
                artifact_path=bad_dill,
                manifest_out=self.tmp / "bad.manifest.json",
            )

        good_dill = self.tmp / "driver.dill"
        good_dill.write_bytes(ios_artifact_cache.DART_KERNEL_MAGIC + b"\x00" * 2048)
        mpath = self.tmp / "driver.manifest.json"
        ios_artifact_cache.write_manifest(
            fingerprint=fp,
            artifact_path=good_dill,
            manifest_out=mpath,
        )
        rep = ios_artifact_cache.verify_manifest(
            manifest_path=mpath,
            artifact_path=good_dill,
            expected_fingerprint=fp,
            expected_artifact_kind="dart-driver",
            expected_target="test_driver/integration_test.dart",
        )
        self.assertTrue(rep["verified"], rep)

        # Standalone AOT executable mode (`dart compile exe`) + pinned Flutter SDK parity.
        fp_exe_cold = ios_artifact_cache.compute_fingerprint(
            repo_root=self.repo,
            artifact_kind="dart-driver",
            target="test_driver/integration_test.dart",
            platform="host-dart",
            build_mode="exe",
            arch="x86_64",
            sdk_overrides={"flutter_version": "3.50.3"},
            pinned_flutter_sdk=True,
        )
        fp_exe_warm = ios_artifact_cache.compute_fingerprint(
            repo_root=self.repo,
            artifact_kind="dart-driver",
            target="test_driver/integration_test.dart",
            platform="host-dart",
            build_mode="exe",
            arch="x86_64",
            sdk_overrides={"flutter_version": "3.50.3"},
            pinned_flutter_sdk=True,
            flutter_bin="nonexistent-flutter-bin",
            dart_bin="nonexistent-dart-bin",
        )
        self.assertEqual(fp_exe_cold["cache_key"], fp_exe_warm["cache_key"])

        bad_exe = self.tmp / "bad_driver_exe"
        bad_exe.write_bytes(b"PLAIN_TEXT_NOT_EXE")
        with self.assertRaises(ValueError):
            ios_artifact_cache.write_manifest(
                fingerprint=fp_exe_cold,
                artifact_path=bad_exe,
                manifest_out=self.tmp / "bad_exe.manifest.json",
            )

        good_exe = self.tmp / "driver_exe"
        good_exe.write_bytes(b"\xcf\xfa\xed\xfe" + b"\x00" * 2048)
        exe_manifest = self.tmp / "driver_exe.manifest.json"
        ios_artifact_cache.write_manifest(
            fingerprint=fp_exe_cold,
            artifact_path=good_exe,
            manifest_out=exe_manifest,
        )
        rep_exe = ios_artifact_cache.verify_manifest(
            manifest_path=exe_manifest,
            artifact_path=good_exe,
            expected_fingerprint=fp_exe_warm,
            expected_artifact_kind="dart-driver",
            expected_target="test_driver/integration_test.dart",
        )
        self.assertTrue(rep_exe["verified"], rep_exe)
        self.assertEqual(
            ios_sim_drive.build_direct_driver_command(str(good_exe), dart_bin="dart"),
            [str(good_exe)],
        )

    def test_xctest_products_manifest_and_relocation_for_test_without_building(self) -> None:
        fp = ios_artifact_cache.compute_fingerprint(
            repo_root=self.repo,
            artifact_kind="xctest-products",
            target="tool/rehearsal/ios_uitest",
            platform="iphonesimulator",
            build_mode="testing",
            arch="x86_64",
            sdk_overrides=dict(FIXED_SDK),
        )
        orig_products = self.tmp / "runner_a/uitest_dd/Build/Products"
        orig_products.mkdir(parents=True)
        (orig_products / "Debug-iphonesimulator").mkdir()
        (orig_products / "Debug-iphonesimulator/RehearsalUITests-Runner.app").mkdir()
        _write_text(
            orig_products / "Debug-iphonesimulator/RehearsalUITests-Runner.app/Info.plist",
            "<plist/>",
        )
        xctestrun = orig_products / "RehearsalUITests_iphonesimulator18.5-x86_64.xctestrun"
        plist_payload = {
            "RehearsalUITests": {
                "TestHostPath": str(
                    orig_products / "Debug-iphonesimulator/RehearsalUITests-Runner.app"
                ),
                "TestingEnvironmentVariables": {
                    "DYLD_FRAMEWORK_PATH": str(orig_products / "Debug-iphonesimulator"),
                },
            }
        }
        with xctestrun.open("wb") as fh:
            plistlib.dump(plist_payload, fh, fmt=plistlib.FMT_XML)

        mpath = self.tmp / "xctest.manifest.json"
        ios_artifact_cache.write_manifest(
            fingerprint=fp,
            artifact_path=orig_products,
            manifest_out=mpath,
        )

        # Simulate restoring to a DIFFERENT runner directory path.
        restored_products = self.tmp / "runner_b/cached_dd/Build/Products"
        import shutil

        shutil.copytree(orig_products, restored_products)
        relocated_out = self.tmp / "runner_b/relocated.xctestrun"

        info = ios_artifact_cache.prepare_xctestrun(
            manifest_path=mpath,
            products_dir=restored_products,
            out_xctestrun=relocated_out,
            expected_fingerprint=fp,
        )
        self.assertEqual(info["status"], "ready")
        self.assertIn("test-without-building", info["recommended_flags"])
        self.assertIn("-collect-test-diagnostics", info["recommended_flags"])
        self.assertIn("never", info["recommended_flags"])

        with relocated_out.open("rb") as fh:
            relocated_plist = plistlib.load(fh)
        host_path = relocated_plist["RehearsalUITests"]["TestHostPath"]
        self.assertIn(str(restored_products.resolve()), host_path)
        self.assertNotIn("runner_a", host_path)

        # RED: Modifying RehearsalUITests.swift invalidates expected fingerprint -> refuse reuse.
        _write_text(
            self.repo / "tool/rehearsal/ios_uitest/RehearsalUITests.swift",
            "final class RehearsalUITests { func modified() {} }\n",
        )
        fp_changed = ios_artifact_cache.compute_fingerprint(
            repo_root=self.repo,
            artifact_kind="xctest-products",
            target="tool/rehearsal/ios_uitest",
            platform="iphonesimulator",
            build_mode="testing",
            arch="x86_64",
            sdk_overrides=dict(FIXED_SDK),
        )
        with self.assertRaises(ValueError):
            ios_artifact_cache.prepare_xctestrun(
                manifest_path=mpath,
                products_dir=restored_products,
                out_xctestrun=self.tmp / "runner_b/should_fail.xctestrun",
                expected_fingerprint=fp_changed,
            )

    def test_ios_sim_drive_enforces_manifest_and_forwards_sim_env_and_dill(self) -> None:
        app_dir = _make_fake_sim_app(self.tmp / "Runner.app")
        manifest_path = self.tmp / "Runner.app.manifest.json"
        fp = self._fp(target="integration_test/ci_suite_runner_test.dart")
        ios_artifact_cache.write_manifest(
            fingerprint=fp,
            artifact_path=app_dir,
            manifest_out=manifest_path,
        )

        class _FakeProc:
            def poll(self) -> Optional[int]:
                return None

        class _FakeOps(ios_sim_drive.SimOps):
            def __init__(self, data_dir: Path) -> None:
                self.data_dir = data_dir
                self.launch_envs: List[Optional[Dict[str, str]]] = []
                self.drive_cmds: List[List[str]] = []
                self.install_called = False
                self.seen_selector_during_launch: Optional[str] = None

            def reap_stale_log_streams(self, udid: str) -> int:
                return 0

            def is_app_installed(self, udid: str, bundle_id: str, **kw: Any) -> bool:
                return True

            def get_app_data_container(
                self, udid: str, bundle_id: str, **kw: Any
            ) -> Optional[str]:
                self.data_dir.mkdir(parents=True, exist_ok=True)
                return str(self.data_dir)

            def terminate_app(self, udid: str, bundle_id: str, **kw: Any) -> int:
                return 0

            def query_log_show(self, *a: Any, **kw: Any) -> Optional[str]:
                return None

            def install_app(self, *a: Any, **kw: Any) -> Tuple[int, float, str]:
                self.install_called = True
                return 0, 0.1, ""

            def start_log_stream_session(self, *a: Any, **kw: Any) -> None:
                return None

            def launch_console_session(
                self, cmd: List[str], env: Optional[Dict[str, str]] = None
            ) -> Tuple[Any, Callable[[float], List[str]], Callable[[], None]]:
                self.launch_envs.append(env)
                sel_file = self.data_dir / "tmp" / "echo_ci_suite.txt"
                if sel_file.is_file():
                    self.seen_selector_during_launch = sel_file.read_text(encoding="utf-8").strip()
                emitted = False

                def _drain(_t: float) -> List[str]:
                    nonlocal emitted
                    if not emitted:
                        emitted = True
                        return [
                            "The Dart VM service is listening on http://127.0.0.1:54321/tok123/"
                        ]
                    return []

                return _FakeProc(), _drain, (lambda: None)

            def tcp_reachable(self, uri: str, timeout_sec: float = 1.0) -> bool:
                return True

            def run_flutter_drive(
                self, cmd: List[str], timeout_sec: float, grace_sec: float, env: Optional[Dict[str, str]] = None
            ) -> Tuple[int, bool, float]:
                self.drive_cmds.append(cmd)
                return 0, False, 0.5

        # RED: Mismatched target MUST abort with exit code 2 before install/launch.
        ops_bad = _FakeOps(self.tmp / "sim_data_bad")
        rc_bad, sum_bad = ios_sim_drive.execute_ios_sim_drive(
            udid="SIM-1",
            app_path=str(app_dir),
            target="integration_test/suite_a_test.dart",
            driver="driver.dill",
            skip_install=False,
            artifact_manifest=str(manifest_path),
            ops=ops_bad,
        )
        self.assertEqual(rc_bad, 2)
        self.assertFalse(ops_bad.install_called)
        self.assertEqual(ops_bad.launch_envs, [])
        self.assertFalse(sum_bad["artifact_verified"])

        # GREEN: Matching target passes manifest, writes sandbox selector file, injects env, runs .dill, cleans up selector.
        ops_ok = _FakeOps(self.tmp / "sim_data_ok")
        rc_ok, sum_ok = ios_sim_drive.execute_ios_sim_drive(
            udid="SIM-1",
            app_path=str(app_dir),
            target="integration_test/ci_suite_runner_test.dart",
            driver="/tmp/cached_driver.dill",
            skip_install=True,
            sim_env={"ECHO_CI_SUITE": "playback_progress"},
            artifact_manifest=str(manifest_path),
            expected_cache_key=fp["cache_key"],
            ops=ops_ok,
        )
        self.assertEqual(rc_ok, 0, sum_ok)
        self.assertTrue(sum_ok["artifact_verified"])
        self.assertEqual(sum_ok["driver_mode"], "precompiled_dart_kernel")
        self.assertEqual(sum_ok["selected_suite"], "playback_progress")
        self.assertEqual(ops_ok.seen_selector_during_launch, "playback_progress")
        # Selector files must be cleaned up after the run so stale selectors cannot leak.
        self.assertFalse((ops_ok.data_dir / "tmp" / "echo_ci_suite.txt").exists())
        self.assertFalse((ops_ok.data_dir / "Documents" / "echo_ci_suite.txt").exists())
        self.assertEqual(len(ops_ok.launch_envs), 1)
        self.assertEqual(
            ops_ok.launch_envs[0]["SIMCTL_CHILD_ECHO_CI_SUITE"],  # type: ignore[index]
            "playback_progress",
        )
        self.assertTrue(ops_ok.drive_cmds[0][-1].endswith("cached_driver.dill"))

    def test_e2e_evidence_accepts_verified_cache_reuse_and_rejects_unverified(self) -> None:
        out_dir = self.tmp / "e2e_out"
        out_dir.mkdir()
        _write_text(
            out_dir / "test.log",
            "media_kit: NativeReferenceHolder\n[IOS-E2E-ALIGN] offsetMs=-2400\n",
        )
        _write_text(out_dir / "device.log", "[CI_SUITE_SELECTOR] selected=smb_align\n")
        _write_text(
            out_dir / "driver_log_stats.json",
            json.dumps({"ws_subscribed": True, "stdout_lines": 12}),
        )
        _write_text(
            out_dir / "timeout_summary.json",
            json.dumps({"status": "ok", "exit_code": 0}),
        )

        # RED: Neither build_timeout_summary.json nor build_cache_verify.json -> FAIL.
        rep_missing = e2e_evidence.verify_suite(
            suite="smb_align",
            out_dir=str(out_dir),
            evidence_dir=str(out_dir),
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(rep_missing["status"], "FAIL")

        # RED: Unverified build_cache_verify.json -> FAIL.
        _write_text(
            out_dir / "build_cache_verify.json",
            json.dumps({"status": "failed", "verified": False, "errors": ["tampered"]}),
        )
        rep_bad = e2e_evidence.verify_suite(
            suite="smb_align",
            out_dir=str(out_dir),
            evidence_dir=str(out_dir),
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(rep_bad["status"], "FAIL")

        # GREEN: Verified build_cache_verify.json -> PASS with build_reuse metadata.
        _write_text(
            out_dir / "build_cache_verify.json",
            json.dumps(
                {
                    "status": "verified",
                    "verified": True,
                    "cache_hit": True,
                    "cache_key": "sim-app-v1-x86_64-0123456789abcdef01234567",
                    "bundle_sha256": "deadbeef" * 8,
                    "target": "integration_test/ci_suite_runner_test.dart",
                    "errors": [],
                }
            ),
        )
        rep_ok = e2e_evidence.verify_suite(
            suite="smb_align",
            out_dir=str(out_dir),
            evidence_dir=str(out_dir),
            build_outcome="success",
            bootstatus_outcome="success",
            drive_outcome="success",
        )
        self.assertEqual(rep_ok["status"], "PASS", rep_ok)
        self.assertTrue(rep_ok["build_reuse"]["cache_hit"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
