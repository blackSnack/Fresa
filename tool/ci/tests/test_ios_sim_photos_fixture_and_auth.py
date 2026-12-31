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


if __name__ == "__main__":
    unittest.main()
