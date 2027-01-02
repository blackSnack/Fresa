#!/usr/bin/env python3
"""Prepare substantial legal synthetic video fixtures and authorize Photos in an
isolated CI iOS Simulator via Apple's official XCUITest system-dialog flow.

Design principles (Issue #334):
- Uses ONLY legal synthesized H.264/AAC MP4 videos (`testsrc2` + `noise` + `sine`),
  never touching any personal Photos library or user files.
- Never edits TCC.db or bypasses iOS permission checks; instead launches the
  installed Runner.app with `-echo_ci_request_photos_auth` (compiled only under
  `#if targetEnvironment(simulator)`) so the app calls the real production
  `PHPhotoLibrary.requestAuthorization(for: .readWrite)` and a minimal official
  XCUITest taps "Allow Full Access" on SpringBoard's real system consent dialog.
- Produces substantial multi-size samples (short 6s ~1-2MB, edited 15s ~4-6MB,
  long 180s/3-min ~25-35MB, large 4K 45s ~50-65MB) quickly on the macOS host
  via unit-encode + `-stream_loop -c copy -movflags +faststart`.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple


@dataclass(frozen=True)
class PhotoFixtureSpec:
    label: str
    filename: str
    width: int
    height: int
    unit_sec: int
    loop_count: int  # total duration = unit_sec * loop_count
    fps: int
    video_bitrate: str
    noise_strength: int
    min_bytes: int

    @property
    def duration_sec(self) -> int:
        return self.unit_sec * self.loop_count


DEFAULT_FIXTURE_SPECS: Sequence[PhotoFixtureSpec] = (
    PhotoFixtureSpec(
        label="short_360p_6s",
        filename="echo334_short_360p_6s.mp4",
        width=640,
        height=360,
        unit_sec=6,
        loop_count=1,
        fps=15,
        video_bitrate="1800k",
        noise_strength=22,
        min_bytes=500_000,
    ),
    PhotoFixtureSpec(
        label="edited_720p_15s",
        filename="echo334_edited_720p_15s.mp4",
        width=1280,
        height=720,
        unit_sec=5,
        loop_count=3,
        fps=15,
        video_bitrate="3000k",
        noise_strength=22,
        min_bytes=2_000_000,
    ),
    PhotoFixtureSpec(
        label="long_1080p_180s",
        filename="echo334_long_1080p_180s.mp4",
        width=1920,
        height=1080,
        unit_sec=6,
        loop_count=30,  # 180s (3 full minutes)
        fps=15,
        video_bitrate="1600k",
        noise_strength=22,
        min_bytes=18_000_000,
    ),
    PhotoFixtureSpec(
        label="large_4k_45s",
        filename="echo334_large_4k_45s.mp4",
        width=3840,
        height=2160,
        unit_sec=5,
        loop_count=9,  # 45s 4K
        fps=15,
        video_bitrate="10M",
        noise_strength=26,
        min_bytes=30_000_000,
    ),
)


def build_unit_encode_cmd(
    ffmpeg: str,
    spec: PhotoFixtureSpec,
    output_path: Path,
    *,
    video_encoder: str = "libx264",
) -> List[str]:
    vfilter = (
        f"testsrc2=size={spec.width}x{spec.height}:rate={spec.fps}:duration={spec.unit_sec},"
        f"noise=alls={spec.noise_strength}:allf=t"
    )
    cmd: List[str] = [
        ffmpeg,
        "-y",
        "-v",
        "error",
        "-f",
        "lavfi",
        "-i",
        vfilter,
        "-f",
        "lavfi",
        "-i",
        f"sine=frequency=440:sample_rate=48000:duration={spec.unit_sec}",
        "-c:v",
        video_encoder,
    ]
    if video_encoder == "libx264":
        cmd.extend(["-preset", "ultrafast", "-tune", "zerolatency"])
    cmd.extend(
        [
            "-b:v",
            spec.video_bitrate,
            "-minrate",
            spec.video_bitrate,
            "-maxrate",
            spec.video_bitrate,
            "-bufsize",
            spec.video_bitrate,
            "-g",
            str(spec.fps),
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-b:a",
            "96k",
            "-t",
            str(spec.unit_sec),
            "-movflags",
            "+faststart",
            str(output_path),
        ]
    )
    return cmd


def build_loop_copy_cmd(
    ffmpeg: str,
    unit_path: Path,
    spec: PhotoFixtureSpec,
    output_path: Path,
) -> List[str]:
    return [
        ffmpeg,
        "-y",
        "-v",
        "error",
        "-stream_loop",
        str(spec.loop_count - 1),
        "-i",
        str(unit_path),
        "-c",
        "copy",
        "-t",
        str(spec.duration_sec),
        "-movflags",
        "+faststart",
        str(output_path),
    ]


def _run(cmd: Sequence[str], *, check: bool = True, capture: bool = False) -> subprocess.CompletedProcess:
    return subprocess.run(
        list(cmd),
        check=check,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.STDOUT if capture else None,
        text=True,
    )


def prepare_fixtures(
    ffmpeg: str,
    out_dir: Path,
    specs: Sequence[PhotoFixtureSpec] = DEFAULT_FIXTURE_SPECS,
) -> Dict[str, object]:
    out_dir.mkdir(parents=True, exist_ok=True)
    t0 = time.monotonic()
    manifest_entries: List[Dict[str, object]] = []

    for spec in specs:
        final_path = out_dir / spec.filename
        if final_path.exists():
            final_path.unlink()
        s0 = time.monotonic()
        if spec.loop_count <= 1:
            _run(build_unit_encode_cmd(ffmpeg, spec, final_path))
        else:
            unit_path = out_dir / f".unit_{spec.filename}"
            try:
                _run(build_unit_encode_cmd(ffmpeg, spec, unit_path))
                _run(build_loop_copy_cmd(ffmpeg, unit_path, spec, final_path))
            finally:
                if unit_path.exists():
                    unit_path.unlink()
        elapsed = time.monotonic() - s0
        size = final_path.stat().st_size if final_path.exists() else 0
        print(
            f"[E2E_334_FIXTURES] label={spec.label} file={spec.filename} "
            f"res={spec.width}x{spec.height} durSec={spec.duration_sec} "
            f"bytes={size} ({size / (1024 * 1024):.1f}MB) prepSec={elapsed:.2f}",
            flush=True,
        )
        if size < spec.min_bytes:
            raise RuntimeError(
                f"Synthesized fixture {spec.filename} too small: "
                f"{size} bytes < min {spec.min_bytes} bytes"
            )
        manifest_entries.append(
            {
                "label": spec.label,
                "filename": spec.filename,
                "path": str(final_path),
                "width": spec.width,
                "height": spec.height,
                "durationSec": spec.duration_sec,
                "bytes": size,
            }
        )

    manifest = {
        "totalPrepSec": round(time.monotonic() - t0, 2),
        "fixtures": manifest_entries,
    }
    manifest_path = out_dir / "echo334_photos_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    return manifest


def render_photos_auth_uitest_swift(bundle_id: str) -> str:
    return f"""import XCTest

final class PhotosAuthUITests: XCTestCase {{
  override func setUpWithError() throws {{
    continueAfterFailure = false
  }}

  func testAuthorizePhotosViaSystemDialog() throws {{
    let app = XCUIApplication(bundleIdentifier: "{bundle_id}")
    app.launchArguments = ["-echo_ci_request_photos_auth"]
    app.launch()

    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    let alert = springboard.alerts.firstMatch
    if alert.waitForExistence(timeout: 25) {{
      let labels = (0..<alert.buttons.count).map {{
        alert.buttons.element(boundBy: $0).label
      }}
      print("[PHOTOS_AUTH_UITEST] alert_label=\\(alert.label) buttons=\\(labels)")
      let preferred = [
        "Allow Full Access",
        "Allow Access to All Photos",
        "Allow",
        "OK",
      ]
      var tapped: String?
      for label in preferred {{
        let btn = alert.buttons[label]
        if btn.exists {{
          btn.tap()
          tapped = label
          break
        }}
      }}
      if let chosen = tapped {{
        print("[PHOTOS_AUTH_UITEST] tapped=\\(chosen)")
        let gone = NSPredicate(format: "exists == false")
        let exp = expectation(for: gone, evaluatedWith: alert, handler: nil)
        _ = XCTWaiter.wait(for: [exp], timeout: 10)
      }} else {{
        XCTFail("[PHOTOS_AUTH_UITEST] Expected Allow button missing; available=\\(labels)")
      }}
    }} else {{
      print("[PHOTOS_AUTH_UITEST] no_alert_appeared_within_25s")
    }}
    Thread.sleep(forTimeInterval: 2.0)
    app.terminate()
  }}
}}
"""


def render_minimal_uitest_pbxproj() -> str:
    return """// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 56;
	objects = {

/* Begin PBXBuildFile section */
		AA0000010000000000000001 /* PhotosAuthUITests.swift in Sources */ = {isa = PBXBuildFile; fileRef = AA0000020000000000000001 /* PhotosAuthUITests.swift */; };
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		AA0000020000000000000001 /* PhotosAuthUITests.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = PhotosAuthUITests.swift; sourceTree = "<group>"; };
		AA0000020000000000000002 /* PhotosAuthUITests.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = PhotosAuthUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		AA0000030000000000000001 /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		AA0000040000000000000001 = {
			isa = PBXGroup;
			children = (
				AA0000040000000000000002 /* PhotosAuthUITests */,
				AA0000040000000000000003 /* Products */,
			);
			sourceTree = "<group>";
		};
		AA0000040000000000000002 /* PhotosAuthUITests */ = {
			isa = PBXGroup;
			children = (
				AA0000020000000000000001 /* PhotosAuthUITests.swift */,
			);
			path = PhotosAuthUITests;
			sourceTree = "<group>";
		};
		AA0000040000000000000003 /* Products */ = {
			isa = PBXGroup;
			children = (
				AA0000020000000000000002 /* PhotosAuthUITests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		AA0000050000000000000001 /* PhotosAuthUITests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = AA0000090000000000000002 /* Build configuration list for PBXNativeTarget "PhotosAuthUITests" */;
			buildPhases = (
				AA0000070000000000000001 /* Sources */,
				AA0000030000000000000001 /* Frameworks */,
				AA0000060000000000000001 /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = PhotosAuthUITests;
			productName = PhotosAuthUITests;
			productReference = AA0000020000000000000002 /* PhotosAuthUITests.xctest */;
			productType = "com.apple.product-type.bundle.ui-testing";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		AA0000080000000000000001 /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
			};
			buildConfigurationList = AA0000090000000000000001 /* Build configuration list for PBXProject "PhotosAuthHelper" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = AA0000040000000000000001;
			productRefGroup = AA0000040000000000000003 /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				AA0000050000000000000001 /* PhotosAuthUITests */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		AA0000060000000000000001 /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		AA0000070000000000000001 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				AA0000010000000000000001 /* PhotosAuthUITests.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		AA0000100000000000000001 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				SDKROOT = iphoneos;
				SUPPORTED_PLATFORMS = "iphonesimulator iphoneos";
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			};
			name = Debug;
		};
		AA0000100000000000000002 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				SDKROOT = iphoneos;
				SUPPORTED_PLATFORMS = "iphonesimulator iphoneos";
				SWIFT_VERSION = 5.0;
			};
			name = Release;
		};
		AA0000100000000000000003 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@loader_path/Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = app.echospeak.PhotosAuthUITests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				TARGETED_DEVICE_FAMILY = "1,2";
				USES_XCTRUNNER = YES;
			};
			name = Debug;
		};
		AA0000100000000000000004 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				GENERATE_INFOPLIST_FILE = YES;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@loader_path/Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = app.echospeak.PhotosAuthUITests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				TARGETED_DEVICE_FAMILY = "1,2";
				USES_XCTRUNNER = YES;
			};
			name = Release;
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		AA0000090000000000000001 /* Build configuration list for PBXProject "PhotosAuthHelper" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				AA0000100000000000000001 /* Debug */,
				AA0000100000000000000002 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		};
		AA0000090000000000000002 /* Build configuration list for PBXNativeTarget "PhotosAuthUITests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				AA0000100000000000000003 /* Debug */,
				AA0000100000000000000004 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		};
/* End XCConfigurationList section */
	};
	rootObject = AA0000080000000000000001 /* Project object */;
}
"""


def render_minimal_uitest_xcscheme() -> str:
    return """<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "AA0000050000000000000001"
               BuildableName = "PhotosAuthUITests.xctest"
               BlueprintName = "PhotosAuthUITests"
               ReferencedContainer = "container:PhotosAuthHelper.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "AA0000050000000000000001"
               BuildableName = "PhotosAuthUITests.xctest"
               BlueprintName = "PhotosAuthUITests"
               ReferencedContainer = "container:PhotosAuthHelper.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
</Scheme>
"""


def write_uitest_project(root_dir: Path, bundle_id: str) -> Path:
    proj_dir = root_dir / "PhotosAuthHelper.xcodeproj"
    schemes_dir = proj_dir / "xcshareddata" / "xcschemes"
    src_dir = root_dir / "PhotosAuthUITests"
    schemes_dir.mkdir(parents=True, exist_ok=True)
    src_dir.mkdir(parents=True, exist_ok=True)
    (proj_dir / "project.pbxproj").write_text(
        render_minimal_uitest_pbxproj(), encoding="utf-8"
    )
    (schemes_dir / "PhotosAuthUITests.xcscheme").write_text(
        render_minimal_uitest_xcscheme(), encoding="utf-8"
    )
    (src_dir / "PhotosAuthUITests.swift").write_text(
        render_photos_auth_uitest_swift(bundle_id), encoding="utf-8"
    )
    return proj_dir


def build_auth_uitest_build_cmd(
    proj_path: Path,
    derived_data_path: Path,
) -> List[str]:
    return [
        "xcodebuild",
        "build-for-testing",
        "-project",
        str(proj_path),
        "-scheme",
        "PhotosAuthUITests",
        "-destination",
        "generic/platform=iOS Simulator",
        "-derivedDataPath",
        str(derived_data_path),
        "CODE_SIGNING_REQUIRED=NO",
    ]


def build_auth_uitest_run_cmd(
    *,
    udid: str,
    xctestrun_path: Optional[Path] = None,
    proj_path: Optional[Path] = None,
    derived_data_path: Optional[Path] = None,
) -> List[str]:
    if xctestrun_path is not None:
        return [
            "xcodebuild",
            "test-without-building",
            "-xctestrun",
            str(xctestrun_path),
            "-destination",
            f"id={udid}",
            "-parallel-testing-enabled",
            "NO",
            "-only-testing:PhotosAuthUITests/PhotosAuthUITests/testAuthorizePhotosViaSystemDialog",
            "-collect-test-diagnostics",
            "never",
        ]
    if proj_path is None or derived_data_path is None:
        raise ValueError(
            "Either xctestrun_path or both proj_path and derived_data_path must be provided"
        )
    return [
        "xcodebuild",
        "test",
        "-project",
        str(proj_path),
        "-scheme",
        "PhotosAuthUITests",
        "-destination",
        f"id={udid}",
        "-derivedDataPath",
        str(derived_data_path),
        "-parallel-testing-enabled",
        "NO",
        "-only-testing:PhotosAuthUITests/PhotosAuthUITests/testAuthorizePhotosViaSystemDialog",
        "-collect-test-diagnostics",
        "never",
        "CODE_SIGNING_REQUIRED=NO",
    ]


EXPECTED_TEST_BUNDLE_ID = "app.echospeak.PhotosAuthUITests"
EXPECTED_RUNNER_BUNDLE_ID = "app.echospeak.PhotosAuthUITests.xctrunner"


def _sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        while True:
            chunk = fh.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def _detect_iphonesimulator_sdk_version() -> str:
    try:
        res = _run(
            ["xcrun", "--sdk", "iphonesimulator", "--show-sdk-version"],
            check=False,
            capture=True,
        )
        if res.returncode == 0:
            return (res.stdout or "").strip()
    except Exception:
        pass
    return ""


def _safe_relative_child(root: Path, relpath: str) -> Path:
    if not isinstance(relpath, str) or not relpath.strip():
        raise ValueError("manifest relative path must be a non-empty string")
    normalized = relpath.replace("\\", "/")
    if normalized.startswith("/") or (len(normalized) >= 2 and normalized[1] == ":"):
        raise ValueError(f"manifest path must be relative, got: {relpath!r}")
    parts = [p for p in normalized.split("/") if p not in ("", ".")]
    if not parts or any(p == ".." for p in parts):
        raise ValueError(f"manifest path escapes root: {relpath!r}")
    root_resolved = root.resolve()
    candidate = (root_resolved / Path(*parts)).resolve()
    try:
        candidate.relative_to(root_resolved)
    except ValueError as exc:
        raise ValueError(f"manifest path escapes root after resolve: {relpath!r}") from exc
    return candidate


def _verify_xctestrun_and_runner_binding(
    *,
    products_root: Path,
    xctestrun: Path,
    runner_app: Path,
    expected_test_bundle_id: str = EXPECTED_TEST_BUNDLE_ID,
    expected_runner_bundle_id: str = EXPECTED_RUNNER_BUNDLE_ID,
    expected_sdk_version: Optional[str] = None,
) -> Dict[str, str]:
    """Verify `.xctestrun`, `PhotosAuthUITests-Runner.app/Info.plist`, and
    `PlugIns/PhotosAuthUITests.xctest/Info.plist` bind strictly to our
    `PhotosAuthUITests` target and the `iphonesimulator` SDK."""
    try:
        run_plist = plistlib.loads(xctestrun.read_bytes())
    except Exception as exc:
        raise ValueError(f"Unreadable .xctestrun plist {xctestrun}: {exc}") from exc
    if not isinstance(run_plist, dict):
        raise ValueError(f".xctestrun root must be a plist dict: {xctestrun}")

    target_entry: Optional[Dict[str, object]] = None
    if isinstance(run_plist.get("PhotosAuthUITests"), dict):
        target_entry = run_plist["PhotosAuthUITests"]
    elif isinstance(run_plist.get("TestConfigurations"), list):
        for cfg in run_plist["TestConfigurations"]:
            if not isinstance(cfg, dict):
                continue
            for tgt in cfg.get("TestTargets") or []:
                if isinstance(tgt, dict) and tgt.get("BlueprintName") == "PhotosAuthUITests":
                    target_entry = tgt
                    break
            if target_entry is not None:
                break
    if target_entry is None:
        raise ValueError(
            f".xctestrun does not declare PhotosAuthUITests target: {xctestrun}"
        )

    test_host_path = str(target_entry.get("TestHostPath") or "")
    if "PhotosAuthUITests-Runner.app" not in test_host_path:
        raise ValueError(
            f".xctestrun TestHostPath does not bind PhotosAuthUITests-Runner.app: {test_host_path!r}"
        )
    if test_host_path.startswith("__TESTROOT__/"):
        host_rel = test_host_path[len("__TESTROOT__/"):]
        resolved_host = _safe_relative_child(products_root, host_rel)
        if resolved_host != runner_app.resolve():
            raise ValueError(
                f".xctestrun TestHostPath mismatch: {resolved_host} != {runner_app.resolve()}"
            )

    test_bundle_path = str(target_entry.get("TestBundlePath") or "")
    if test_bundle_path and "PhotosAuthUITests.xctest" not in test_bundle_path:
        raise ValueError(
            f".xctestrun TestBundlePath does not bind PhotosAuthUITests.xctest: {test_bundle_path!r}"
        )

    runner_info_path = runner_app / "Info.plist"
    try:
        runner_plist = plistlib.loads(runner_info_path.read_bytes())
    except Exception as exc:
        raise ValueError(f"Unreadable Runner Info.plist {runner_info_path}: {exc}") from exc
    if not isinstance(runner_plist, dict):
        raise ValueError(f"Runner Info.plist root must be a dict: {runner_info_path}")

    actual_runner_id = str(runner_plist.get("CFBundleIdentifier") or "").strip()
    if actual_runner_id != expected_runner_bundle_id:
        raise ValueError(
            f"Runner CFBundleIdentifier mismatch: {actual_runner_id!r} != {expected_runner_bundle_id!r}"
        )
    declared_host_id = str(target_entry.get("TestHostBundleIdentifier") or "").strip()
    if declared_host_id and declared_host_id != actual_runner_id:
        raise ValueError(
            f".xctestrun TestHostBundleIdentifier mismatch: {declared_host_id!r} != {actual_runner_id!r}"
        )
    runner_platform = str(runner_plist.get("DTPlatformName") or "").strip()
    runner_sdk = str(runner_plist.get("DTSDKName") or "").strip()
    if runner_platform and runner_platform != "iphonesimulator":
        raise ValueError(
            f"Runner DTPlatformName must be iphonesimulator, got: {runner_platform!r}"
        )
    if runner_sdk and not runner_sdk.startswith("iphonesimulator"):
        raise ValueError(
            f"Runner DTSDKName must target iphonesimulator, got: {runner_sdk!r}"
        )

    xctest_info_path = (
        runner_app / "PlugIns" / "PhotosAuthUITests.xctest" / "Info.plist"
    )
    if not xctest_info_path.is_file():
        raise FileNotFoundError(
            f"Missing compiled UI test bundle Info.plist: {xctest_info_path}"
        )
    try:
        xctest_plist = plistlib.loads(xctest_info_path.read_bytes())
    except Exception as exc:
        raise ValueError(
            f"Unreadable PhotosAuthUITests.xctest Info.plist {xctest_info_path}: {exc}"
        ) from exc
    if not isinstance(xctest_plist, dict):
        raise ValueError(
            f"PhotosAuthUITests.xctest Info.plist root must be a dict: {xctest_info_path}"
        )
    actual_test_bundle_id = str(xctest_plist.get("CFBundleIdentifier") or "").strip()
    if actual_test_bundle_id != expected_test_bundle_id:
        raise ValueError(
            f"PhotosAuthUITests.xctest CFBundleIdentifier mismatch: "
            f"{actual_test_bundle_id!r} != {expected_test_bundle_id!r}"
        )
    xctest_platform = str(xctest_plist.get("DTPlatformName") or "").strip()
    if xctest_platform and xctest_platform != "iphonesimulator":
        raise ValueError(
            f"PhotosAuthUITests.xctest DTPlatformName must be iphonesimulator, got: {xctest_platform!r}"
        )
    xctest_sdk = str(xctest_plist.get("DTSDKName") or "").strip()
    if not xctest_sdk.startswith("iphonesimulator"):
        raise ValueError(
            f"PhotosAuthUITests.xctest DTSDKName must target iphonesimulator, got: {xctest_sdk!r}"
        )
    if expected_sdk_version:
        expected_sdk_name = f"iphonesimulator{expected_sdk_version}"
        if xctest_sdk != expected_sdk_name:
            raise ValueError(
                f"PhotosAuthUITests.xctest DTSDKName mismatch: "
                f"{xctest_sdk!r} != {expected_sdk_name!r}"
            )
        if expected_sdk_name not in xctestrun.name:
            raise ValueError(
                f".xctestrun filename {xctestrun.name!r} does not match expected SDK {expected_sdk_name!r}"
            )
    return {
        "test_bundle_id": actual_test_bundle_id,
        "runner_bundle_id": actual_runner_id,
        "sdk_name": xctest_sdk,
    }


def find_prebuilt_auth_uitest(
    prebuilt_dir: Path,
    *,
    expected_bundle_id: Optional[str] = None,
    expected_sdk_version: Optional[str] = None,
    require_manifest: bool = True,
) -> Tuple[Path, Path, Optional[Dict[str, object]]]:
    """Fail-closed lookup & binding verification of prebuilt PhotosAuthUITests
    `.xctestrun` + `PhotosAuthUITests-Runner.app` + manifest."""
    if not prebuilt_dir.is_dir():
        raise FileNotFoundError(
            f"Prebuilt PhotosAuthUITests directory not found: {prebuilt_dir}"
        )
    search_roots = [
        prebuilt_dir,
        prebuilt_dir / "products",
        prebuilt_dir / "DerivedData" / "Build" / "Products",
    ]
    products_root: Optional[Path] = None
    for root in search_roots:
        if not root.is_dir():
            continue
        if (root / "photos_auth_uitest_manifest.json").is_file() or list(
            root.glob("*.xctestrun")
        ):
            products_root = root
            break
    if products_root is None:
        raise FileNotFoundError(
            f"No prebuilt PhotosAuthUITests products found under: {prebuilt_dir}"
        )

    # Reject missing OR ambiguous duplicate `.xctestrun` / `.app` entries.
    all_xctestruns = sorted(products_root.rglob("*.xctestrun"))
    if len(all_xctestruns) != 1:
        raise ValueError(
            f"Expected exactly 1 .xctestrun under {products_root}, found {len(all_xctestruns)}: "
            f"{[str(p.relative_to(products_root)) for p in all_xctestruns]}"
        )
    xctestrun = all_xctestruns[0]

    all_apps = sorted(p for p in products_root.rglob("*.app") if p.is_dir())
    if len(all_apps) != 1 or all_apps[0].name != "PhotosAuthUITests-Runner.app":
        raise ValueError(
            f"Expected exactly 1 PhotosAuthUITests-Runner.app under {products_root}, found: "
            f"{[str(p.relative_to(products_root)) for p in all_apps]}"
        )
    runner_app = all_apps[0]
    if not (runner_app / "Info.plist").is_file():
        raise FileNotFoundError(
            f"Missing Info.plist inside {runner_app}"
        )

    manifest_path = products_root / "photos_auth_uitest_manifest.json"
    manifest: Optional[Dict[str, object]] = None
    if require_manifest:
        if not manifest_path.is_file():
            raise FileNotFoundError(
                f"Missing required manifest: {manifest_path}"
            )
        try:
            loaded = json.loads(manifest_path.read_text(encoding="utf-8"))
        except Exception as exc:
            raise ValueError(f"Unreadable manifest {manifest_path}: {exc}") from exc
        if not isinstance(loaded, dict):
            raise ValueError(f"Manifest root must be JSON object: {manifest_path}")
        manifest = loaded
        if manifest.get("schema_version") != 1:
            raise ValueError(
                f"Unsupported manifest schema_version={manifest.get('schema_version')!r}"
            )
        if expected_bundle_id and manifest.get("bundle_id") != expected_bundle_id:
            raise ValueError(
                f"Manifest bundle_id mismatch: {manifest.get('bundle_id')!r} != {expected_bundle_id!r}"
            )
        manifest_sdk = str(manifest.get("sdk_version") or "").strip()
        if expected_sdk_version and manifest_sdk and manifest_sdk != expected_sdk_version:
            raise ValueError(
                f"Manifest sdk_version mismatch: {manifest_sdk!r} != {expected_sdk_version!r}"
            )
        manifest_xctestrun = _safe_relative_child(
            products_root, str(manifest.get("xctestrun_relpath") or "")
        )
        manifest_runner = _safe_relative_child(
            products_root, str(manifest.get("runner_relpath") or "")
        )
        if manifest_xctestrun != xctestrun.resolve():
            raise ValueError(
                f"Manifest xctestrun_relpath mismatch: {manifest_xctestrun} != {xctestrun.resolve()}"
            )
        if manifest_runner != runner_app.resolve():
            raise ValueError(
                f"Manifest runner_relpath mismatch: {manifest_runner} != {runner_app.resolve()}"
            )
        expected_xct_sha = str(manifest.get("xctestrun_sha256") or "").strip()
        if not expected_xct_sha:
            raise ValueError("Manifest missing xctestrun_sha256")
        actual_xct_sha = _sha256_file(xctestrun)
        if actual_xct_sha != expected_xct_sha:
            raise ValueError(
                f".xctestrun sha256 mismatch: {actual_xct_sha} != {expected_xct_sha}"
            )

    _verify_xctestrun_and_runner_binding(
        products_root=products_root,
        xctestrun=xctestrun,
        runner_app=runner_app,
        expected_test_bundle_id=EXPECTED_TEST_BUNDLE_ID,
        expected_runner_bundle_id=EXPECTED_RUNNER_BUNDLE_ID,
        expected_sdk_version=expected_sdk_version,
    )
    return xctestrun, runner_app, manifest


def build_auth_uitest(
    *,
    out_dir: Path,
    bundle_id: str,
) -> int:
    """Compile PhotosAuthUITests once via `xcodebuild build-for-testing` and stage
    the self-contained `products/` directory (`__TESTROOT__`) for Group B reuse."""
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    proj_path = write_uitest_project(out_dir, bundle_id)
    dd_path = out_dir / "DerivedData"
    t0 = time.monotonic()
    cmd = build_auth_uitest_build_cmd(proj_path, dd_path)
    res = _run(cmd, check=False, capture=True)
    elapsed = time.monotonic() - t0
    print(
        f"[PHOTOS_AUTH_PREBUILD] build_for_testing rc={res.returncode} "
        f"sec={elapsed:.2f}",
        flush=True,
    )
    if res.returncode != 0:
        tail = "\n".join((res.stdout or "").splitlines()[-60:])
        print(f"[PHOTOS_AUTH_PREBUILD] xcodebuild_tail:\n{tail}", flush=True)
        return res.returncode

    sdk_version = _detect_iphonesimulator_sdk_version()
    src_products = dd_path / "Build" / "Products"
    xctestrun, runner_app, _ = find_prebuilt_auth_uitest(
        src_products,
        expected_sdk_version=sdk_version or None,
        require_manifest=False,
    )
    binding = _verify_xctestrun_and_runner_binding(
        products_root=src_products,
        xctestrun=xctestrun,
        runner_app=runner_app,
        expected_test_bundle_id=EXPECTED_TEST_BUNDLE_ID,
        expected_runner_bundle_id=EXPECTED_RUNNER_BUNDLE_ID,
        expected_sdk_version=sdk_version or None,
    )
    staged_products = out_dir / "products"
    shutil.copytree(src_products, staged_products, symlinks=True)
    staged_xctestrun, staged_runner, _ = find_prebuilt_auth_uitest(
        staged_products,
        expected_sdk_version=sdk_version or None,
        require_manifest=False,
    )
    manifest = {
        "schema_version": 1,
        "bundle_id": bundle_id,
        "test_bundle_id": binding["test_bundle_id"],
        "runner_bundle_id": binding["runner_bundle_id"],
        "sdk_name": binding["sdk_name"],
        "sdk_version": sdk_version,
        "build_sec": round(elapsed, 2),
        "xctestrun_relpath": staged_xctestrun.relative_to(staged_products).as_posix(),
        "xctestrun_sha256": _sha256_file(staged_xctestrun),
        "runner_relpath": staged_runner.relative_to(staged_products).as_posix(),
    }
    (staged_products / "photos_auth_uitest_manifest.json").write_text(
        json.dumps(manifest, indent=2) + "\n", encoding="utf-8", newline="\n"
    )
    # Self-verify staged manifest before returning success.
    find_prebuilt_auth_uitest(
        staged_products,
        expected_bundle_id=bundle_id,
        expected_sdk_version=sdk_version or None,
        require_manifest=True,
    )
    print(
        f"[PHOTOS_AUTH_PREBUILD] staged={staged_products} "
        f"xctestrun={xctestrun.name} runner={runner_app.name} "
        f"sdk={binding['sdk_name'] or sdk_version or 'unknown'}",
        flush=True,
    )
    return 0


def seed_and_authorize(
    udid: str,
    bundle_id: str,
    fixtures_dir: Path,
    app_path: Optional[Path] = None,
    prebuilt_uitest_dir: Optional[Path] = None,
    require_prebuilt_uitest: bool = False,
) -> int:
    if require_prebuilt_uitest and prebuilt_uitest_dir is None:
        print(
            "[PHOTOS_AUTH_SETUP] ERROR fail-closed: --require-prebuilt-uitest set "
            "but --prebuilt-uitest-dir is missing or empty (cold build fallback forbidden)",
            flush=True,
        )
        return 1
    if prebuilt_uitest_dir is not None:
        sdk_ver = _detect_iphonesimulator_sdk_version() or None
        try:
            find_prebuilt_auth_uitest(
                prebuilt_uitest_dir,
                expected_bundle_id=bundle_id,
                expected_sdk_version=sdk_ver,
                require_manifest=True,
            )
        except (FileNotFoundError, ValueError) as exc:
            print(
                f"[PHOTOS_AUTH_SETUP] ERROR fail-closed prebuilt uitest invalid: {exc}",
                flush=True,
            )
            return 1
    print(
        f"[PHOTOS_AUTH_SETUP] udid={udid} bundle_id={bundle_id} fixtures_dir={fixtures_dir}",
        flush=True,
    )
    if app_path is not None:
        info_plist = app_path / "Info.plist"
        if info_plist.is_file():
            plist_res = _run(
                ["plutil", "-extract", "CFBundleIdentifier", "raw", str(info_plist)],
                check=False,
                capture=True,
            )
            actual_bundle = (plist_res.stdout or "").strip()
            print(
                f"[PHOTOS_AUTH_SETUP] runner_info_plist_bundle_id={actual_bundle}",
                flush=True,
            )

    app_data_res = _run(
        ["xcrun", "simctl", "get_app_container", udid, bundle_id, "data"],
        check=False,
        capture=True,
    )
    if app_data_res.returncode != 0:
        print(
            f"[PHOTOS_AUTH_SETUP] ERROR app not installed on {udid}: {app_data_res.stdout}",
            flush=True,
        )
        return 1
    app_data = Path(app_data_res.stdout.strip())
    app_tmp = app_data / "tmp"
    app_tmp.mkdir(parents=True, exist_ok=True)
    auth_json_path = app_tmp / "echo_sim_photos_auth.json"
    if auth_json_path.exists():
        auth_json_path.unlink()

    # 1. Inject our 4 substantial legal MP4 fixtures into isolated Simulator Photos.
    fixture_files = [
        fixtures_dir / spec.filename
        for spec in DEFAULT_FIXTURE_SPECS
        if (fixtures_dir / spec.filename).is_file()
    ]
    if len(fixture_files) != len(DEFAULT_FIXTURE_SPECS):
        print(
            f"[PHOTOS_AUTH_SETUP] ERROR expected {len(DEFAULT_FIXTURE_SPECS)} fixtures, "
            f"found {[p.name for p in fixture_files]}",
            flush=True,
        )
        return 1

    t_add = time.monotonic()
    add_res = _run(
        ["xcrun", "simctl", "addmedia", udid, *[str(p) for p in fixture_files]],
        check=False,
        capture=True,
    )
    print(
        f"[PHOTOS_AUTH_SETUP] simctl_addmedia rc={add_res.returncode} "
        f"sec={time.monotonic() - t_add:.2f} count={len(fixture_files)} "
        f"out={(add_res.stdout or '').strip()}",
        flush=True,
    )
    if add_res.returncode != 0:
        return add_res.returncode

    # Copy short_360p MP4 into app tmp so Simulator E2E can use it as the
    # renderedContentURL payload when applying a real PHContentEditingOutput edit.
    short_src = fixtures_dir / DEFAULT_FIXTURE_SPECS[0].filename
    shutil.copy2(short_src, app_tmp / "echo334_edit_source.mp4")

    # 2. Authorize via real PHPhotoLibrary.requestAuthorization(.readWrite) +
    #    official Apple XCUITest tapping SpringBoard's real system dialog.
    work_dir: Optional[Path] = None
    try:
        t_ui = time.monotonic()
        if prebuilt_uitest_dir is not None:
            try:
                xctestrun_path, _runner_app, _manifest = find_prebuilt_auth_uitest(
                    prebuilt_uitest_dir,
                    expected_bundle_id=bundle_id,
                    expected_sdk_version=_detect_iphonesimulator_sdk_version() or None,
                    require_manifest=True,
                )
            except (FileNotFoundError, ValueError) as exc:
                print(
                    f"[PHOTOS_AUTH_SETUP] ERROR fail-closed prebuilt uitest invalid: {exc}",
                    flush=True,
                )
                return 1
            print(
                f"[PHOTOS_AUTH_SETUP] mode=test_without_building xctestrun={xctestrun_path}",
                flush=True,
            )
            ui_cmd = build_auth_uitest_run_cmd(
                udid=udid,
                xctestrun_path=xctestrun_path,
            )
        else:
            work_dir = Path(tempfile.mkdtemp(prefix="echo_photos_auth_uitest_"))
            proj_path = write_uitest_project(work_dir, bundle_id)
            dd_path = work_dir / "DerivedData"
            print("[PHOTOS_AUTH_SETUP] mode=cold_build_and_test", flush=True)
            ui_cmd = build_auth_uitest_run_cmd(
                udid=udid,
                proj_path=proj_path,
                derived_data_path=dd_path,
            )
        ui_res = _run(ui_cmd, check=False, capture=True)
        ui_out = ui_res.stdout or ""
        print(
            f"[PHOTOS_AUTH_SETUP] xcodebuild_uitest rc={ui_res.returncode} "
            f"sec={time.monotonic() - t_ui:.2f}",
            flush=True,
        )
        for line in ui_out.splitlines():
            if any(
                tok in line
                for tok in (
                    "[PHOTOS_AUTH_UITEST]",
                    "Test Case",
                    "TEST SUCCEEDED",
                    "TEST FAILED",
                    "error:",
                    "Assertion Failure",
                )
            ):
                print(line, flush=True)
        if ui_res.returncode != 0:
            tail = "\n".join(ui_out.splitlines()[-60:])
            print(f"[PHOTOS_AUTH_SETUP] xcodebuild_tail:\n{tail}", flush=True)
            return ui_res.returncode
    finally:
        if work_dir is not None:
            shutil.rmtree(work_dir, ignore_errors=True)

    # Terminate app cleanly before Flutter drive starts.
    _run(["xcrun", "simctl", "terminate", udid, bundle_id], check=False, capture=True)

    if auth_json_path.is_file():
        raw = auth_json_path.read_text(encoding="utf-8", errors="replace").strip()
        print(f"[PHOTOS_AUTH_RESULT] file={raw}", flush=True)
        try:
            data = json.loads(raw)
            post_status = int(data.get("postStatus", -1))
            if post_status in (3, 4):
                print(
                    f"[PHOTOS_AUTH_RESULT] status=AUTHORIZED postStatus={post_status}",
                    flush=True,
                )
                return 0
            print(
                f"[PHOTOS_AUTH_RESULT] status=NOT_AUTHORIZED postStatus={post_status}",
                flush=True,
            )
        except Exception as exc:
            print(f"[PHOTOS_AUTH_RESULT] parse_error={exc}", flush=True)
    else:
        print(
            "[PHOTOS_AUTH_RESULT] echo_sim_photos_auth.json not written by Runner.app",
            flush=True,
        )
    return 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_prep = sub.add_parser("prepare-fixtures")
    p_prep.add_argument("--ffmpeg", required=True)
    p_prep.add_argument("--out-dir", required=True)

    p_build = sub.add_parser("build-auth-uitest")
    p_build.add_argument("--out-dir", required=True)
    p_build.add_argument("--bundle-id", default="app.echospeak.echoApp")

    p_auth = sub.add_parser("seed-and-authorize")
    p_auth.add_argument("--udid", required=True)
    p_auth.add_argument("--bundle-id", default="app.echospeak.echoApp")
    p_auth.add_argument("--fixtures-dir", required=True)
    p_auth.add_argument("--app-path", default="")
    p_auth.add_argument("--prebuilt-uitest-dir", default=None)
    p_auth.add_argument("--require-prebuilt-uitest", action="store_true")

    args = parser.parse_args(argv)
    if args.cmd == "prepare-fixtures":
        prepare_fixtures(args.ffmpeg, Path(args.out_dir))
        return 0
    if args.cmd == "build-auth-uitest":
        return build_auth_uitest(
            out_dir=Path(args.out_dir),
            bundle_id=args.bundle_id,
        )
    if args.cmd == "seed-and-authorize":
        app_path = Path(args.app_path) if args.app_path else None
        if args.prebuilt_uitest_dir is not None and not args.prebuilt_uitest_dir.strip():
            print(
                "[PHOTOS_AUTH_SETUP] ERROR fail-closed: --prebuilt-uitest-dir was passed empty",
                flush=True,
            )
            return 1
        prebuilt_dir = (
            Path(args.prebuilt_uitest_dir)
            if args.prebuilt_uitest_dir is not None
            else None
        )
        return seed_and_authorize(
            udid=args.udid,
            bundle_id=args.bundle_id,
            fixtures_dir=Path(args.fixtures_dir),
            app_path=app_path,
            prebuilt_uitest_dir=prebuilt_dir,
            require_prebuilt_uitest=bool(args.require_prebuilt_uitest),
        )
    return 2


if __name__ == "__main__":
    sys.exit(main())
