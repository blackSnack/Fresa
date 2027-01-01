#!/usr/bin/env python3
"""Minimal standalone real-OS SpringBoard Home -> activate XCUITest harness
for Issue #353 (stdlib-only, pure LF, zero shared-CI edits).

Design:
- Reuses the proven ephemeral `xcodebuild` XCUITest project pattern from
  `tool/ci/ios_sim_photos_fixture_and_auth.py` without modifying `Runner.xcodeproj`,
  `ci.yml`, `release.yml`, or PhotoKit mandatory gates.
- `build-uitest`: builds `Issue353LifecycleUITests.xctest` once via
  `xcodebuild build-for-testing` (bakes exact sync_dir, bundle_id, and
  expected_cycles directly into Swift to avoid env-var forwarding ambiguity).
- `run-uitest`: runs `xcodebuild test-without-building -xctestrun ...` alongside
  the Flutter `integration_test`, executing REAL:
    1. `XCUIDevice.shared.press(.home)` -> verifies `com.apple.springboard`
       enters `.runningForeground`
    2. Holds 2.5s in real background while host captures `simctl io screenshot`
    3. `XCUIApplication(bundleIdentifier: bundle_id).activate()` -> verifies
       app returns `.runningForeground`
    4. Writes `done_fg_<cycle>.json` + final `os_lifecycle_uitest_summary.json`.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import sys
import threading
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence


def render_lifecycle_uitest_swift(
    *,
    bundle_id: str,
    sync_dir: str,
    expected_cycles: int,
    hold_bg_sec: float = 2.5,
) -> str:
    if expected_cycles < 1 or expected_cycles > 10:
        raise ValueError(f"expected_cycles must be in [1, 10], got {expected_cycles}")
    if not sync_dir.strip():
        raise ValueError("sync_dir must be non-empty")
    escaped_bundle = bundle_id.replace("\\", "\\\\").replace('"', '\\"')
    escaped_dir = sync_dir.replace("\\", "\\\\").replace('"', '\\"')
    return f"""import Foundation
import XCTest

final class Issue353LifecycleUITests: XCTestCase {{
  override func setUpWithError() throws {{
    continueAfterFailure = false
  }}

  func testDriveRealSpringBoardBackgroundResumeCycles() throws {{
    let bundleId = "{escaped_bundle}"
    let syncDir = "{escaped_dir}"
    let expectedCycles = {expected_cycles}
    let holdBgSec: TimeInterval = {hold_bg_sec:.2f}
    let fm = FileManager.default
    try fm.createDirectory(atPath: syncDir, withIntermediateDirectories: true)

    let app = XCUIApplication(bundleIdentifier: bundleId)
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var records: [[String: Any]] = []

    for cycle in 1...expectedCycles {{
      let reqPath = "\\(syncDir)/request_bg_\\(cycle).json"
      let inBgPath = "\\(syncDir)/in_bg_\\(cycle).json"
      let donePath = "\\(syncDir)/done_fg_\\(cycle).json"

      let deadline = Date().addingTimeInterval(120)
      while !fm.fileExists(atPath: reqPath) && Date() < deadline {{
        RunLoop.current.run(until: Date().addingTimeInterval(0.15))
      }}
      XCTAssertTrue(
        fm.fileExists(atPath: reqPath),
        "[OS_353_UITEST] Timed out waiting for \\(reqPath)"
      )
      print("[OS_353_UITEST] cycle=\\(cycle) received request_bg -> pressing real Home")

      // Real iOS Simulator SpringBoard Home transition.
      XCUIDevice.shared.press(.home)
      let sbForeground = springboard.wait(for: .runningForeground, timeout: 12)
      XCTAssertTrue(
        sbForeground,
        "[OS_353_UITEST] cycle=\\(cycle) SpringBoard did not enter runningForeground"
      )
      let appStateInBg = app.state.rawValue
      let bgPayload = "{{\\"cycle\\":\\(cycle),\\"springboardForeground\\":true,\\"appStateRaw\\":\\(appStateInBg)}}\\n"
      try bgPayload.write(toFile: inBgPath, atomically: true, encoding: .utf8)
      print("[OS_353_UITEST] cycle=\\(cycle) in_background sbForeground=\\(sbForeground) appStateRaw=\\(appStateInBg)")

      Thread.sleep(forTimeInterval: holdBgSec)

      // Real iOS Simulator foreground activation.
      app.activate()
      let appForeground = app.wait(for: .runningForeground, timeout: 15)
      XCTAssertTrue(
        appForeground,
        "[OS_353_UITEST] cycle=\\(cycle) App did not return to runningForeground"
      )
      let fgPayload = "{{\\"cycle\\":\\(cycle),\\"springboardForeground\\":true,\\"appForeground\\":true,\\"appStateInBgRaw\\":\\(appStateInBg)}}\\n"
      try fgPayload.write(toFile: donePath, atomically: true, encoding: .utf8)
      print("[OS_353_UITEST] cycle=\\(cycle) returned_foreground appForeground=\\(appForeground)")
      records.append([
        "cycle": cycle,
        "springboardForeground": sbForeground,
        "appStateInBgRaw": appStateInBg,
        "appForeground": appForeground,
      ])
    }}

    let summary: [String: Any] = [
      "status": "PASS",
      "bundleId": bundleId,
      "expectedCycles": expectedCycles,
      "completedCycles": records.count,
      "realSpringBoardHomePressed": true,
      "cycles": records,
    ]
    let data = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
    let summaryPath = "\\(syncDir)/os_lifecycle_uitest_summary.json"
    try data.write(to: URL(fileURLWithPath: summaryPath), options: .atomic)
    print("[OS_353_UITEST] SUMMARY status=PASS cycles=\\(records.count)")
  }}
}}
"""


def render_lifecycle_uitest_pbxproj() -> str:
    return """// !$*UTF8*$!
{
\tarchiveVersion = 1;
\tclasses = {
\t};
\tobjectVersion = 56;
\tobjects = {

/* Begin PBXBuildFile section */
\t\tBB0000010000000000000001 /* Issue353LifecycleUITests.swift in Sources */ = {isa = PBXBuildFile; fileRef = BB0000020000000000000001 /* Issue353LifecycleUITests.swift */; };
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
\t\tBB0000020000000000000001 /* Issue353LifecycleUITests.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Issue353LifecycleUITests.swift; sourceTree = "<group>"; };
\t\tBB0000030000000000000001 /* Issue353LifecycleUITests.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = Issue353LifecycleUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
\t\tBB0000040000000000000001 /* Frameworks */ = {
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
\t\tBB0000060000000000000001 = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\tBB0000060000000000000002 /* Issue353LifecycleUITests */,
\t\t\t\tBB0000060000000000000003 /* Products */,
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t};
\t\tBB0000060000000000000002 /* Issue353LifecycleUITests */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\tBB0000020000000000000001 /* Issue353LifecycleUITests.swift */,
\t\t\t);
\t\t\tpath = Issue353LifecycleUITests;
\t\t\tsourceTree = "<group>";
\t\t};
\t\tBB0000060000000000000003 /* Products */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\tBB0000030000000000000001 /* Issue353LifecycleUITests.xctest */,
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
\t\tBB0000050000000000000001 /* Issue353LifecycleUITests */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = BB0000090000000000000002 /* Build configuration list for PBXNativeTarget "Issue353LifecycleUITests" */;
\t\t\tbuildPhases = (
\t\t\t\tBB0000070000000000000001 /* Sources */,
\t\t\t\tBB0000040000000000000001 /* Frameworks */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = Issue353LifecycleUITests;
\t\t\tproductName = Issue353LifecycleUITests;
\t\t\tproductReference = BB0000030000000000000001 /* Issue353LifecycleUITests.xctest */;
\t\t\tproductType = "com.apple.product-type.bundle.ui-testing";
\t\t};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\tBB0000080000000000000001 /* Project object */ = {
\t\t\tisa = PBXProject;
\t\t\tattributes = {
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastUpgradeCheck = 1600;
\t\t\t};
\t\t\tbuildConfigurationList = BB0000090000000000000001 /* Build configuration list for PBXProject "Issue353LifecycleHelper" */;
\t\t\tcompatibilityVersion = "Xcode 14.0";
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t);
\t\t\tmainGroup = BB0000060000000000000001;
\t\t\tproductRefGroup = BB0000060000000000000003 /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\tBB0000050000000000000001 /* Issue353LifecycleUITests */,
\t\t\t);
\t\t};
/* End PBXProject section */

/* Begin PBXSourcesBuildPhase section */
\t\tBB0000070000000000000001 /* Sources */ = {
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\t\t\t\tBB0000010000000000000001 /* Issue353LifecycleUITests.swift in Sources */,
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
\t\tBB0000100000000000000001 /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 15.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\tBB0000100000000000000002 /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 15.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;
\t\t\t};
\t\t\tname = Release;
\t\t};
\t\tBB0000100000000000000003 /* Debug */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@loader_path/Frameworks",
\t\t\t\t);
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = app.echospeak.Issue353LifecycleUITests;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t\tUSES_XCTRUNNER = YES;
\t\t\t};
\t\t\tname = Debug;
\t\t};
\t\tBB0000100000000000000004 /* Release */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\t\t\t\tCODE_SIGN_STYLE = Automatic;
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (
\t\t\t\t\t"$(inherited)",
\t\t\t\t\t"@executable_path/Frameworks",
\t\t\t\t\t"@loader_path/Frameworks",
\t\t\t\t);
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = app.echospeak.Issue353LifecycleUITests;
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tTARGETED_DEVICE_FAMILY = "1,2";
\t\t\t\tUSES_XCTRUNNER = YES;
\t\t\t};
\t\t\tname = Release;
\t\t};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
\t\tBB0000090000000000000001 /* Build configuration list for PBXProject "Issue353LifecycleHelper" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\tBB0000100000000000000001 /* Debug */,
\t\t\t\tBB0000100000000000000002 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Debug;
\t\t};
\t\tBB0000090000000000000002 /* Build configuration list for PBXNativeTarget "Issue353LifecycleUITests" */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\tBB0000100000000000000003 /* Debug */,
\t\t\t\tBB00001000000000000004 /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Debug;
\t\t};
/* End XCConfigurationList section */
\t};
\trootObject = BB0000080000000000000001 /* Project object */;
}
"""


def render_lifecycle_uitest_xcscheme() -> str:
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
               BlueprintIdentifier = "BB0000050000000000000001"
               BuildableName = "Issue353LifecycleUITests.xctest"
               BlueprintName = "Issue353LifecycleUITests"
               ReferencedContainer = "container:Issue353LifecycleHelper.xcodeproj">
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
               BlueprintIdentifier = "BB0000050000000000000001"
               BuildableName = "Issue353LifecycleUITests.xctest"
               BlueprintName = "Issue353LifecycleUITests"
               ReferencedContainer = "container:Issue353LifecycleHelper.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
</Scheme>
"""


def write_lifecycle_uitest_project(
    root_dir: Path,
    *,
    bundle_id: str,
    sync_dir: str,
    expected_cycles: int,
    hold_bg_sec: float = 2.5,
) -> Path:
    proj_dir = root_dir / "Issue353LifecycleHelper.xcodeproj"
    schemes_dir = proj_dir / "xcshareddata" / "xcschemes"
    src_dir = root_dir / "Issue353LifecycleUITests"
    schemes_dir.mkdir(parents=True, exist_ok=True)
    src_dir.mkdir(parents=True, exist_ok=True)
    (proj_dir / "project.pbxproj").write_text(
        render_lifecycle_uitest_pbxproj(), encoding="utf-8", newline="\n"
    )
    (schemes_dir / "Issue353LifecycleUITests.xcscheme").write_text(
        render_lifecycle_uitest_xcscheme(), encoding="utf-8", newline="\n"
    )
    (src_dir / "Issue353LifecycleUITests.swift").write_text(
        render_lifecycle_uitest_swift(
            bundle_id=bundle_id,
            sync_dir=sync_dir,
            expected_cycles=expected_cycles,
            hold_bg_sec=hold_bg_sec,
        ),
        encoding="utf-8",
        newline="\n",
    )
    return proj_dir


def find_xctestrun(derived_data: Path) -> Path:
    products = derived_data / "Build" / "Products"
    matches = sorted(products.glob("*.xctestrun"))
    if not matches:
        raise FileNotFoundError(f"No .xctestrun found under {products}")
    return matches[0]


def verify_os_lifecycle_evidence(
    *,
    sync_dir: Path,
    expected_cycles: int,
    require_host_bg_shots: bool = True,
) -> Dict[str, object]:
    errors: List[str] = []
    summary_path = sync_dir / "os_lifecycle_uitest_summary.json"
    summary: Optional[Dict[str, object]] = None
    if not summary_path.is_file():
        errors.append(f"missing {summary_path}")
    else:
        try:
            summary = json.loads(summary_path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"unreadable {summary_path}: {exc}")

    if isinstance(summary, dict):
        if summary.get("status") != "PASS":
            errors.append(f"uitest status={summary.get('status')!r} != 'PASS'")
        if summary.get("realSpringBoardHomePressed") is not True:
            errors.append("realSpringBoardHomePressed is not true")
        completed = int(summary.get("completedCycles") or 0)
        if completed < expected_cycles:
            errors.append(
                f"completedCycles={completed} < expected={expected_cycles}"
            )
        cycles = summary.get("cycles")
        if not isinstance(cycles, list) or len(cycles) < expected_cycles:
            errors.append("cycles list incomplete")
        else:
            for idx, rec in enumerate(cycles[:expected_cycles], start=1):
                if not isinstance(rec, dict):
                    errors.append(f"cycle {idx} malformed")
                    continue
                if rec.get("springboardForeground") is not True:
                    errors.append(f"cycle {idx} springboardForeground != true")
                if rec.get("appForeground") is not True:
                    errors.append(f"cycle {idx} appForeground != true")

    host_shots: Dict[str, int] = {}
    if require_host_bg_shots:
        for cycle in range(1, expected_cycles + 1):
            shot = sync_dir / f"os_bg_cycle_{cycle}.png"
            if not shot.is_file():
                errors.append(f"missing host SpringBoard screenshot {shot.name}")
                continue
            raw = shot.read_bytes()
            if not raw.startswith(b"\x89PNG\r\n\x1a\n") or len(raw) <= 4096:
                errors.append(f"invalid PNG {shot.name} (bytes={len(raw)})")
                continue
            host_shots[shot.name] = len(raw)

    return {
        "verified": len(errors) == 0,
        "errors": errors,
        "summary": summary,
        "host_bg_screenshots": host_shots,
    }


def _build_uitest(args: argparse.Namespace) -> int:
    out_dir = Path(args.out_dir)
    if out_dir.exists():
        shutil.rmtree(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    proj_path = write_lifecycle_uitest_project(
        out_dir,
        bundle_id=args.bundle_id,
        sync_dir=args.sync_dir,
        expected_cycles=args.expected_cycles,
        hold_bg_sec=args.hold_bg_sec,
    )
    dd_path = out_dir / "DerivedData"
    cmd = [
        "xcodebuild",
        "build-for-testing",
        "-project",
        str(proj_path),
        "-scheme",
        "Issue353LifecycleUITests",
        "-destination",
        "generic/platform=iOS Simulator",
        "-derivedDataPath",
        str(dd_path),
        "CODE_SIGNING_REQUIRED=NO",
    ]
    t0 = time.monotonic()
    res = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    elapsed = time.monotonic() - t0
    print(f"[OS_353_BUILD] rc={res.returncode} sec={elapsed:.2f}", flush=True)
    if res.returncode != 0:
        print("\n".join((res.stdout or "").splitlines()[-60:]), flush=True)
        return res.returncode
    xctestrun = find_xctestrun(dd_path)
    print(f"[OS_353_BUILD] xctestrun={xctestrun}", flush=True)
    return 0


def _capture_host_bg_shots_loop(
    *,
    udid: str,
    sync_dir: Path,
    expected_cycles: int,
    stop_event: threading.Event,
) -> None:
    captured = set()
    while not stop_event.is_set() and len(captured) < expected_cycles:
        for cycle in range(1, expected_cycles + 1):
            if cycle in captured:
                continue
            marker = sync_dir / f"in_bg_{cycle}.json"
            if marker.is_file():
                out_png = sync_dir / f"os_bg_cycle_{cycle}.png"
                subprocess.run(
                    ["xcrun", "simctl", "io", udid, "screenshot", str(out_png)],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    check=False,
                )
                captured.add(cycle)
        stop_event.wait(0.15)


def _run_uitest(args: argparse.Namespace) -> int:
    sync_dir = Path(args.sync_dir)
    if sync_dir.exists():
        shutil.rmtree(sync_dir)
    sync_dir.mkdir(parents=True, exist_ok=True)
    os.chmod(sync_dir, 0o777)

    dd_path = Path(args.built_dir) / "DerivedData"
    xctestrun = find_xctestrun(dd_path)
    stop_event = threading.Event()
    shot_thread = threading.Thread(
        target=_capture_host_bg_shots_loop,
        kwargs={
            "udid": args.udid,
            "sync_dir": sync_dir,
            "expected_cycles": args.expected_cycles,
            "stop_event": stop_event,
        },
        daemon=True,
    )
    shot_thread.start()
    cmd = [
        "xcodebuild",
        "test-without-building",
        "-xctestrun",
        str(xctestrun),
        "-destination",
        f"id={args.udid}",
        "-parallel-testing-enabled",
        "NO",
        "-only-testing:Issue353LifecycleUITests/Issue353LifecycleUITests/testDriveRealSpringBoardBackgroundResumeCycles",
        "-collect-test-diagnostics",
        "never",
    ]
    t0 = time.monotonic()
    try:
        res = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
    finally:
        stop_event.set()
        shot_thread.join(timeout=5.0)

    elapsed = time.monotonic() - t0
    out_text = res.stdout or ""
    if args.log_path:
        Path(args.log_path).write_text(out_text, encoding="utf-8", errors="replace")
    print(f"[OS_353_RUN] rc={res.returncode} sec={elapsed:.2f}", flush=True)
    for line in out_text.splitlines():
        if any(
            tok in line
            for tok in (
                "[OS_353_UITEST]",
                "Test Case",
                "TEST SUCCEEDED",
                "TEST FAILED",
                "Assertion Failure",
            )
        ):
            print(line, flush=True)
    if res.returncode != 0:
        print("\n".join(out_text.splitlines()[-50:]), flush=True)
        return res.returncode

    ver = verify_os_lifecycle_evidence(
        sync_dir=sync_dir,
        expected_cycles=args.expected_cycles,
        require_host_bg_shots=True,
    )
    print(f"[OS_353_VERIFY] {json.dumps(ver, sort_keys=True)}", flush=True)
    return 0 if ver["verified"] else 1


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_build = sub.add_parser("build-uitest")
    p_build.add_argument("--out-dir", required=True)
    p_build.add_argument("--bundle-id", default="app.echospeak.echoApp")
    p_build.add_argument("--sync-dir", required=True)
    p_build.add_argument("--expected-cycles", type=int, default=4)
    p_build.add_argument("--hold-bg-sec", type=float, default=2.5)

    p_run = sub.add_parser("run-uitest")
    p_run.add_argument("--built-dir", required=True)
    p_run.add_argument("--udid", required=True)
    p_run.add_argument("--sync-dir", required=True)
    p_run.add_argument("--expected-cycles", type=int, default=4)
    p_run.add_argument("--log-path", default="")

    args = parser.parse_args(argv)
    if args.cmd == "build-uitest":
        return _build_uitest(args)
    if args.cmd == "run-uitest":
        return _run_uitest(args)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
