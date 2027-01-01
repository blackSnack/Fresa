import hashlib
import json
import plistlib
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ios_sim_photos_fixture_and_auth as mod


def _write_valid_prebuilt_products(
    products: Path,
    *,
    bundle_id: str = "app.echospeak.echoApp",
    sdk_version: str = "18.5",
    xctestrun_v2: bool = False,
    runner_bundle_id: str = mod.EXPECTED_RUNNER_BUNDLE_ID,
    test_bundle_id: str = mod.EXPECTED_TEST_BUNDLE_ID,
    xctest_sdk_name: str | None = None,
) -> tuple[Path, Path, Path]:
    runner_dir = products / "Debug-iphonesimulator" / "PhotosAuthUITests-Runner.app"
    xctest_dir = runner_dir / "PlugIns" / "PhotosAuthUITests.xctest"
    xctest_dir.mkdir(parents=True, exist_ok=True)

    # Mirrors real Xcode 16.4: XCTRunner template may carry an internal SDK tag,
    # while the compiled PlugIns/PhotosAuthUITests.xctest carries exact SDK & bundle ID.
    (runner_dir / "Info.plist").write_bytes(
        plistlib.dumps(
            {
                "CFBundleIdentifier": runner_bundle_id,
                "CFBundleName": "PhotosAuthUITests-Runner",
                "DTPlatformName": "iphonesimulator",
                "DTSDKName": "iphonesimulator18.4.internal",
            }
        )
    )
    (xctest_dir / "Info.plist").write_bytes(
        plistlib.dumps(
            {
                "CFBundleIdentifier": test_bundle_id,
                "CFBundleName": "PhotosAuthUITests",
                "DTPlatformName": "iphonesimulator",
                "DTSDKName": xctest_sdk_name or f"iphonesimulator{sdk_version}",
            }
        )
    )

    xctestrun = products / f"PhotosAuthUITests_iphonesimulator{sdk_version}-arm64-x86_64.xctestrun"
    target_dict = {
        "BlueprintName": "PhotosAuthUITests",
        "ProductModuleName": "PhotosAuthUITests",
        "TestHostPath": "__TESTROOT__/Debug-iphonesimulator/PhotosAuthUITests-Runner.app",
        "TestBundlePath": "__TESTHOST__/PlugIns/PhotosAuthUITests.xctest",
        "TestHostBundleIdentifier": runner_bundle_id,
    }
    if xctestrun_v2:
        run_plist = {
            "TestConfigurations": [
                {"Name": "Test Scheme Action", "TestTargets": [target_dict]}
            ]
        }
    else:
        run_plist = {"PhotosAuthUITests": target_dict}
    xctestrun.write_bytes(plistlib.dumps(run_plist))

    manifest_path = products / "photos_auth_uitest_manifest.json"
    manifest = {
        "schema_version": 1,
        "bundle_id": bundle_id,
        "test_bundle_id": test_bundle_id,
        "runner_bundle_id": runner_bundle_id,
        "sdk_name": xctest_sdk_name or f"iphonesimulator{sdk_version}",
        "sdk_version": sdk_version,
        "build_sec": 34.05,
        "xctestrun_relpath": xctestrun.relative_to(products).as_posix(),
        "xctestrun_sha256": hashlib.sha256(xctestrun.read_bytes()).hexdigest(),
        "runner_relpath": runner_dir.relative_to(products).as_posix(),
    }
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return xctestrun, runner_dir, manifest_path


class TestIosSimPhotosFixtureAndAuth(unittest.TestCase):
    def test_default_specs_cover_substantial_short_edited_long_and_4k(self) -> None:
        by_label = {s.label: s for s in mod.DEFAULT_FIXTURE_SPECS}
        self.assertIn("short_360p_6s", by_label)
        self.assertIn("edited_720p_15s", by_label)
        self.assertIn("long_1080p_180s", by_label)
        self.assertIn("large_4k_45s", by_label)
        self.assertEqual(by_label["long_1080p_180s"].duration_sec, 180)
        self.assertGreaterEqual(by_label["long_1080p_180s"].min_bytes, 18_000_000)
        self.assertEqual(by_label["large_4k_45s"].duration_sec, 45)
        self.assertGreaterEqual(by_label["large_4k_45s"].min_bytes, 30_000_000)

    def test_ffmpeg_command_builders_use_noise_and_faststart(self) -> None:
        spec = mod.DEFAULT_FIXTURE_SPECS[3]  # large_4k_45s
        unit_cmd = mod.build_unit_encode_cmd(
            "/usr/bin/ffmpeg", spec, Path("/tmp/unit.mp4")
        )
        self.assertIn("testsrc2=size=3840x2160:rate=15:duration=5,noise=alls=26:allf=t", unit_cmd)
        self.assertIn("+faststart", unit_cmd)
        loop_cmd = mod.build_loop_copy_cmd(
            "/usr/bin/ffmpeg", Path("/tmp/unit.mp4"), spec, Path("/tmp/out.mp4")
        )
        self.assertIn("-stream_loop", loop_cmd)
        self.assertIn("8", loop_cmd)
        self.assertIn("copy", loop_cmd)

    def test_write_uitest_project_emits_valid_pbxproj_scheme_and_swift(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            proj = mod.write_uitest_project(root, "app.echospeak.echoApp")
            pbx = (proj / "project.pbxproj").read_text(encoding="utf-8")
            scheme = (
                proj / "xcshareddata" / "xcschemes" / "PhotosAuthUITests.xcscheme"
            ).read_text(encoding="utf-8")
            swift = (root / "PhotosAuthUITests" / "PhotosAuthUITests.swift").read_text(
                encoding="utf-8"
            )
            self.assertIn("com.apple.product-type.bundle.ui-testing", pbx)
            self.assertIn("USES_XCTRUNNER = YES;", pbx)
            self.assertIn("GENERATE_INFOPLIST_FILE = YES;", pbx)
            self.assertNotIn("TEST_HOST", pbx)
            self.assertNotIn("TEST_TARGET_NAME", pbx)
            self.assertIn("PhotosAuthUITests.xctest", scheme)
            self.assertIn('XCUIApplication(bundleIdentifier: "app.echospeak.echoApp")', swift)
            self.assertIn("-echo_ci_request_photos_auth", swift)
            self.assertIn("Allow Full Access", swift)

    def test_build_for_testing_and_test_without_building_commands_preserve_real_dialog(
        self,
    ) -> None:
        build_cmd = mod.build_auth_uitest_build_cmd(
            Path("/tmp/PhotosAuthHelper.xcodeproj"),
            Path("/tmp/DerivedData"),
        )
        self.assertEqual(build_cmd[:2], ["xcodebuild", "build-for-testing"])
        self.assertIn("generic/platform=iOS Simulator", build_cmd)
        self.assertIn("PhotosAuthUITests", build_cmd)

        run_cmd = mod.build_auth_uitest_run_cmd(
            udid="SIM-UDID-1",
            xctestrun_path=Path("/tmp/products/PhotosAuthUITests_iphonesimulator18.5-x86_64.xctestrun"),
        )
        self.assertEqual(run_cmd[:2], ["xcodebuild", "test-without-building"])
        self.assertIn("-xctestrun", run_cmd)
        self.assertIn("id=SIM-UDID-1", run_cmd)
        self.assertIn(
            "-only-testing:PhotosAuthUITests/PhotosAuthUITests/testAuthorizePhotosViaSystemDialog",
            run_cmd,
        )

    def test_find_prebuilt_auth_uitest_positive_v1_and_v2_plists(self) -> None:
        for v2 in (False, True):
            with tempfile.TemporaryDirectory() as tmp:
                products = Path(tmp) / "products"
                xctestrun, runner_dir, _ = _write_valid_prebuilt_products(
                    products, xctestrun_v2=v2
                )
                found_run, found_runner, manifest = mod.find_prebuilt_auth_uitest(
                    products,
                    expected_bundle_id="app.echospeak.echoApp",
                    expected_sdk_version="18.5",
                    require_manifest=True,
                )
                self.assertEqual(found_run, xctestrun)
                self.assertEqual(found_runner, runner_dir)
                self.assertIsNotNone(manifest)
                self.assertEqual(manifest["bundle_id"], "app.echospeak.echoApp")

    def test_find_prebuilt_auth_uitest_fail_closed_negative_controls(self) -> None:
        # 1. Non-existent directory fails closed
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(FileNotFoundError):
                mod.find_prebuilt_auth_uitest(Path(tmp) / "does-not-exist")

        # 2. Missing manifest fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            _, _, manifest_path = _write_valid_prebuilt_products(products)
            manifest_path.unlink()
            with self.assertRaises(FileNotFoundError):
                mod.find_prebuilt_auth_uitest(products, require_manifest=True)

        # 3. Manifest bundle_id mismatch fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            _write_valid_prebuilt_products(products, bundle_id="com.other.app")
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(
                    products, expected_bundle_id="app.echospeak.echoApp"
                )

        # 4. SDK mismatch fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            _write_valid_prebuilt_products(products, sdk_version="18.4")
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(products, expected_sdk_version="18.5")

        # 5. Non-simulator (device iphoneos) SDK fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            _write_valid_prebuilt_products(products, xctest_sdk_name="iphoneos18.5")
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(products)

        # 6. Wrong PlugIns/PhotosAuthUITests.xctest CFBundleIdentifier fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            _write_valid_prebuilt_products(products, test_bundle_id="com.evil.UITests")
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(products)

        # 7. Tampered .xctestrun sha256 fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            xctestrun, _, _ = _write_valid_prebuilt_products(products)
            data = plistlib.loads(xctestrun.read_bytes())
            data["ExtraTamper"] = "1"
            xctestrun.write_bytes(plistlib.dumps(data))
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(products)

        # 8. Manifest path traversal (../) fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            _, _, manifest_path = _write_valid_prebuilt_products(products)
            m = json.loads(manifest_path.read_text(encoding="utf-8"))
            m["xctestrun_relpath"] = "../escape.xctestrun"
            manifest_path.write_text(json.dumps(m), encoding="utf-8")
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(products)

        # 9. Ambiguous duplicate .xctestrun fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            xctestrun, _, _ = _write_valid_prebuilt_products(products)
            (products / "Duplicate.xctestrun").write_bytes(xctestrun.read_bytes())
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(products)

        # 10. Unexpected extra .app bundle fails closed
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            _write_valid_prebuilt_products(products)
            extra = products / "Debug-iphonesimulator" / "Evil.app"
            extra.mkdir(parents=True)
            (extra / "Info.plist").write_text("<plist/>", encoding="utf-8")
            with self.assertRaises(ValueError):
                mod.find_prebuilt_auth_uitest(products)

    def test_seed_and_authorize_blocks_silent_cold_compile_fallback(self) -> None:
        # Empty --prebuilt-uitest-dir "" MUST fail closed without running xcodebuild/simctl.
        with mock.patch.object(mod, "_run") as run_mock:
            rc = mod.main(
                [
                    "seed-and-authorize",
                    "--udid",
                    "SIM-1",
                    "--fixtures-dir",
                    "/tmp/fixtures",
                    "--prebuilt-uitest-dir",
                    "",
                    "--require-prebuilt-uitest",
                ]
            )
            self.assertEqual(rc, 1)
            run_mock.assert_not_called()

        # --require-prebuilt-uitest without --prebuilt-uitest-dir MUST fail closed.
        with mock.patch.object(mod, "_run") as run_mock:
            rc = mod.main(
                [
                    "seed-and-authorize",
                    "--udid",
                    "SIM-1",
                    "--fixtures-dir",
                    "/tmp/fixtures",
                    "--require-prebuilt-uitest",
                ]
            )
            self.assertEqual(rc, 1)
            run_mock.assert_not_called()

        # Invalid/missing prebuilt dir MUST fail closed before calling simctl/xcodebuild.
        with tempfile.TemporaryDirectory() as tmp:
            with mock.patch.object(mod, "_run") as run_mock:
                rc = mod.seed_and_authorize(
                    udid="SIM-1",
                    bundle_id="app.echospeak.echoApp",
                    fixtures_dir=Path(tmp),
                    prebuilt_uitest_dir=Path(tmp) / "missing_prebuilt",
                    require_prebuilt_uitest=True,
                )
                self.assertEqual(rc, 1)
                # Only optional sdk version probe may run; no simctl or xcodebuild calls.
                for call in run_mock.call_args_list:
                    cmd = call.args[0]
                    self.assertNotIn("xcodebuild", cmd)
                    self.assertNotIn("simctl", cmd)


if __name__ == "__main__":
    unittest.main()
