import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import ios_sim_photos_fixture_and_auth as mod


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

    def test_find_prebuilt_auth_uitest_positive_and_fail_closed_negative_controls(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            products = Path(tmp) / "products"
            runner_dir = products / "Debug-iphonesimulator" / "PhotosAuthUITests-Runner.app"
            runner_dir.mkdir(parents=True)
            (runner_dir / "Info.plist").write_text("<plist/>", encoding="utf-8")
            xctestrun = products / "PhotosAuthUITests_iphonesimulator18.5-x86_64.xctestrun"
            xctestrun.write_text("<plist/>", encoding="utf-8")

            found_run, found_runner = mod.find_prebuilt_auth_uitest(products)
            self.assertEqual(found_run, xctestrun)
            self.assertEqual(found_runner, runner_dir)

            # Negative control 1: missing Runner.app fails closed.
            (runner_dir / "Info.plist").unlink()
            with self.assertRaises(FileNotFoundError):
                mod.find_prebuilt_auth_uitest(products)

            # Negative control 2: missing .xctestrun fails closed.
            xctestrun.unlink()
            with self.assertRaises(FileNotFoundError):
                mod.find_prebuilt_auth_uitest(products)

            # Negative control 3: non-existent directory fails closed.
            with self.assertRaises(FileNotFoundError):
                mod.find_prebuilt_auth_uitest(Path(tmp) / "does-not-exist")


if __name__ == "__main__":
    unittest.main()
