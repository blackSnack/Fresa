#!/usr/bin/env python3
"""Minimal standalone real-OS SpringBoard Home -> activate XCUITest harness
for Issue #353 (stdlib-only, pure LF, zero shared-CI edits).

Handshake protocol (schemaVersion=2, fail-closed):
1. XCUITest starts first and atomically writes `uitest_ready.json` containing
   `schemaVersion=2`, `runNonce`, `bundleId`, `expectedCycles`, and `readyEpochMs`.
2. Flutter integration test waits for `uitest_ready.json` (validating schemaVersion
   and runNonce) BEFORE starting playback & issuing `request_bg_<cycle>.json`,
   eliminating the 23-29s XCUITest cold-start skew that let the 25s video hit EOF
   before Home was pressed (`d59f459` attempt 2 jobs 164598974252/164598974408).
3. On each `request_bg_<cycle>.json`, XCUITest validates schemaVersion, runNonce,
   freshness (`requestedEpochMs >= readyEpochMs` and age <= `max_request_age_ms`),
   presses real `XCUIDevice.shared.press(.home)`, asserts SpringBoard enters
   `.runningForeground`, AND asserts the target app actually transitions to
   background (`XCUIApplication.State.runningBackground == 3` or
   `.runningBackgroundSuspended == 2`, NEVER `.runningForeground == 4`).
4. Host thread captures real `xcrun simctl io <udid> screenshot` during background.
5. After `hold_bg_sec`, XCUITest calls `app.activate()`, asserts `.runningForeground`,
   and atomically writes `done_fg_<cycle>.json` with exact timestamps.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import subprocess
import threading
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence

PROTOCOL_SCHEMA_VERSION = 2
VALID_BACKGROUND_APP_STATES = (2, 3)  # runningBackgroundSuspended=2, runningBackground=3
DEFAULT_MAX_REQUEST_TO_HOME_MS = 8000


def render_lifecycle_uitest_swift(
    *,
    bundle_id: str,
    sync_dir: str,
    run_nonce: str,
    expected_cycles: int,
    hold_bg_sec: float = 2.5,
    max_request_age_ms: int = DEFAULT_MAX_REQUEST_TO_HOME_MS,
) -> str:
    if expected_cycles < 1 or expected_cycles > 10:
        raise ValueError(f"expected_cycles must be in [1, 10], got {expected_cycles}")
    if not sync_dir.strip():
        raise ValueError("sync_dir must be non-empty")
    if not run_nonce.strip():
        raise ValueError("run_nonce must be non-empty")
    if max_request_age_ms < 500:
        raise ValueError(f"max_request_age_ms too small: {max_request_age_ms}")
    escaped_bundle = bundle_id.replace("\\", "\\\\").replace('"', '\\"')
    escaped_dir = sync_dir.replace("\\", "\\\\").replace('"', '\\"')
    escaped_nonce = run_nonce.replace("\\", "\\\\").replace('"', '\\"')
    return f"""import Foundation
import XCTest

final class Issue353LifecycleUITests: XCTestCase {{
  override func setUpWithError() throws {{
    continueAfterFailure = false
  }}

  private func nowEpochMs() -> Int64 {{
    return Int64((Date().timeIntervalSince1970 * 1000.0).rounded())
  }}

  private func writeJsonAtomically(_ obj: [String: Any], to path: String) throws {{
    let data = try JSONSerialization.data(
      withJSONObject: obj,
      options: [.prettyPrinted, .sortedKeys]
    )
    try data.write(to: URL(fileURLWithPath: path), options: .atomic)
  }}

  func testDriveRealSpringBoardBackgroundResumeCycles() throws {{
    let schemaVersion = {PROTOCOL_SCHEMA_VERSION}
    let bundleId = "{escaped_bundle}"
    let syncDir = "{escaped_dir}"
    let expectedNonce = "{escaped_nonce}"
    let expectedCycles = {expected_cycles}
    let holdBgSec: TimeInterval = {hold_bg_sec:.2f}
    let maxRequestAgeMs: Int64 = {max_request_age_ms}
    let fm = FileManager.default
    try fm.createDirectory(atPath: syncDir, withIntermediateDirectories: true)

    let app = XCUIApplication(bundleIdentifier: bundleId)
    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var records: [[String: Any]] = []

    // Atomic readiness handshake so Flutter never starts playback or writes
    // request_bg_1 before XCUITest is actively polling.
    let readyEpochMs = nowEpochMs()
    let readyPath = "\\(syncDir)/uitest_ready.json"
    try writeJsonAtomically([
      "schemaVersion": schemaVersion,
      "runNonce": expectedNonce,
      "bundleId": bundleId,
      "expectedCycles": expectedCycles,
      "readyEpochMs": readyEpochMs,
    ], to: readyPath)
    print("[OS_353_UITEST] READY schema=\\(schemaVersion) nonce=\\(expectedNonce) readyEpochMs=\\(readyEpochMs)")

    for cycle in 1...expectedCycles {{
      let reqPath = "\\(syncDir)/request_bg_\\(cycle).json"
      let inBgPath = "\\(syncDir)/in_bg_\\(cycle).json"
      let donePath = "\\(syncDir)/done_fg_\\(cycle).json"

      let deadline = Date().addingTimeInterval(120)
      while !fm.fileExists(atPath: reqPath) && Date() < deadline {{
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }}
      XCTAssertTrue(
        fm.fileExists(atPath: reqPath),
        "[OS_353_UITEST] Timed out waiting for \\(reqPath)"
      )

      let reqData = try Data(contentsOf: URL(fileURLWithPath: reqPath))
      guard let reqObj = try JSONSerialization.jsonObject(with: reqData) as? [String: Any] else {{
        XCTFail("[OS_353_UITEST] cycle=\\(cycle) malformed JSON in \\(reqPath)")
        return
      }}
      let reqSchema = (reqObj["schemaVersion"] as? NSNumber)?.intValue ?? -1
      let reqNonce = (reqObj["runNonce"] as? String) ?? ""
      let requestedEpochMs = (reqObj["requestedEpochMs"] as? NSNumber)?.int64Value ?? 0
      XCTAssertEqual(
        reqSchema,
        schemaVersion,
        "[OS_353_UITEST] cycle=\\(cycle) schemaVersion mismatch: \\(reqSchema) != \\(schemaVersion)"
      )
      XCTAssertEqual(
        reqNonce,
        expectedNonce,
        "[OS_353_UITEST] cycle=\\(cycle) runNonce mismatch: \\(reqNonce) != \\(expectedNonce)"
      )
      XCTAssertGreaterThanOrEqual(
        requestedEpochMs,
        readyEpochMs,
        "[OS_353_UITEST] cycle=\\(cycle) stale request predating uitest_ready (\\(requestedEpochMs) < \\(readyEpochMs))"
      )

      let homePressedEpochMs = nowEpochMs()
      let requestToHomeMs = homePressedEpochMs - requestedEpochMs
      XCTAssertLessThanOrEqual(
        requestToHomeMs,
        maxRequestAgeMs,
        "[OS_353_UITEST] cycle=\\(cycle) request->Home lag \\(requestToHomeMs)ms exceeded \\(maxRequestAgeMs)ms"
      )
      print("[OS_353_UITEST] cycle=\\(cycle) requestToHomeMs=\\(requestToHomeMs) -> pressing real Home")

      // Real iOS Simulator SpringBoard Home transition.
      XCUIDevice.shared.press(.home)
      let sbForeground = springboard.wait(for: .runningForeground, timeout: 12)
      XCTAssertTrue(
        sbForeground,
        "[OS_353_UITEST] cycle=\\(cycle) SpringBoard did not enter runningForeground"
      )

      // Strictly require the target app to leave runningForeground (4) and enter
      // real background state: runningBackground (3) or runningBackgroundSuspended (2).
      let bgDeadline = Date().addingTimeInterval(8.0)
      var appStateInBg = app.state.rawValue
      while appStateInBg != 2 && appStateInBg != 3 && Date() < bgDeadline {{
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        appStateInBg = app.state.rawValue
      }}
      let bgEnteredEpochMs = nowEpochMs()
      XCTAssertTrue(
        appStateInBg == 2 || appStateInBg == 3,
        "[OS_353_UITEST] cycle=\\(cycle) app did not enter background state (expected raw 2 or 3, got \\(appStateInBg))"
      )

      try writeJsonAtomically([
        "schemaVersion": schemaVersion,
        "runNonce": expectedNonce,
        "cycle": cycle,
        "springboardForeground": true,
        "appStateInBgRaw": appStateInBg,
        "homePressedEpochMs": homePressedEpochMs,
        "bgEnteredEpochMs": bgEnteredEpochMs,
      ], to: inBgPath)
      print("[OS_353_UITEST] cycle=\\(cycle) in_background sbForeground=true appStateInBgRaw=\\(appStateInBg)")

      Thread.sleep(forTimeInterval: holdBgSec)

      // Real iOS Simulator foreground activation.
      app.activate()
      let appForeground = app.wait(for: .runningForeground, timeout: 15)
      let fgReturnedEpochMs = nowEpochMs()
      XCTAssertTrue(
        appForeground,
        "[OS_353_UITEST] cycle=\\(cycle) App did not return to runningForeground"
      )

      let cycleRec: [String: Any] = [
        "schemaVersion": schemaVersion,
        "runNonce": expectedNonce,
        "cycle": cycle,
        "requestedEpochMs": requestedEpochMs,
        "homePressedEpochMs": homePressedEpochMs,
        "bgEnteredEpochMs": bgEnteredEpochMs,
        "fgReturnedEpochMs": fgReturnedEpochMs,
        "requestToHomeMs": requestToHomeMs,
        "springboardForeground": sbForeground,
        "appStateInBgRaw": appStateInBg,
        "appForeground": appForeground,
      ]
      try writeJsonAtomically(cycleRec, to: donePath)
      print("[OS_353_UITEST] cycle=\\(cycle) returned_foreground appForeground=true requestToHomeMs=\\(requestToHomeMs)")
      records.append(cycleRec)
    }}

    try writeJsonAtomically([
      "schemaVersion": schemaVersion,
      "runNonce": expectedNonce,
      "status": "PASS",
      "bundleId": bundleId,
      "readyEpochMs": readyEpochMs,
      "expectedCycles": expectedCycles,
      "completedCycles": records.count,
      "realSpringBoardHomePressed": true,
      "cycles": records,
    ], to: "\\(syncDir)/os_lifecycle_uitest_summary.json")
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
    run_nonce: str,
    expected_cycles: int,
    hold_bg_sec: float = 2.5,
    max_request_age_ms: int = DEFAULT_MAX_REQUEST_TO_HOME_MS,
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
            run_nonce=run_nonce,
            expected_cycles=expected_cycles,
            hold_bg_sec=hold_bg_sec,
            max_request_age_ms=max_request_age_ms,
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
    expected_nonce: str,
    expected_schema_version: int = PROTOCOL_SCHEMA_VERSION,
    max_request_to_home_ms: int = DEFAULT_MAX_REQUEST_TO_HOME_MS,
    require_host_bg_shots: bool = True,
) -> Dict[str, Any]:
    errors: List[str] = []
    if not expected_nonce.strip():
        errors.append("expected_nonce must be non-empty")

    ready_path = sync_dir / "uitest_ready.json"
    ready: Optional[Dict[str, Any]] = None
    ready_epoch_ms = 0
    if not ready_path.is_file():
        errors.append(f"missing atomic readiness marker {ready_path.name}")
    else:
        try:
            ready = json.loads(ready_path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"unreadable {ready_path.name}: {exc}")
    if isinstance(ready, dict):
        if ready.get("schemaVersion") != expected_schema_version:
            errors.append(
                f"uitest_ready schemaVersion={ready.get('schemaVersion')!r} != {expected_schema_version}"
            )
        if ready.get("runNonce") != expected_nonce:
            errors.append(
                f"uitest_ready runNonce={ready.get('runNonce')!r} != {expected_nonce!r}"
            )
        ready_epoch_ms = int(ready.get("readyEpochMs") or 0)
        if ready_epoch_ms <= 0:
            errors.append(f"uitest_ready invalid readyEpochMs={ready_epoch_ms}")

    summary_path = sync_dir / "os_lifecycle_uitest_summary.json"
    summary: Optional[Dict[str, Any]] = None
    if not summary_path.is_file():
        errors.append(f"missing {summary_path.name}")
    else:
        try:
            summary = json.loads(summary_path.read_text(encoding="utf-8"))
        except Exception as exc:
            errors.append(f"unreadable {summary_path.name}: {exc}")

    if isinstance(summary, dict):
        if summary.get("schemaVersion") != expected_schema_version:
            errors.append(
                f"summary schemaVersion={summary.get('schemaVersion')!r} != {expected_schema_version}"
            )
        if summary.get("runNonce") != expected_nonce:
            errors.append(
                f"summary runNonce={summary.get('runNonce')!r} != {expected_nonce!r}"
            )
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
                if rec.get("schemaVersion") != expected_schema_version:
                    errors.append(f"cycle {idx} wrong schemaVersion={rec.get('schemaVersion')!r}")
                if rec.get("runNonce") != expected_nonce:
                    errors.append(f"cycle {idx} wrong runNonce={rec.get('runNonce')!r}")
                if rec.get("springboardForeground") is not True:
                    errors.append(f"cycle {idx} springboardForeground != true")
                if rec.get("appForeground") is not True:
                    errors.append(f"cycle {idx} appForeground != true")
                raw_bg = rec.get("appStateInBgRaw")
                if raw_bg not in VALID_BACKGROUND_APP_STATES:
                    errors.append(
                        f"cycle {idx} appStateInBgRaw={raw_bg!r} not in real background states {VALID_BACKGROUND_APP_STATES}"
                    )
                req_ms = int(rec.get("requestedEpochMs") or 0)
                home_ms = int(rec.get("homePressedEpochMs") or 0)
                lag_ms = int(rec.get("requestToHomeMs") if rec.get("requestToHomeMs") is not None else -1)
                if ready_epoch_ms > 0 and req_ms < ready_epoch_ms:
                    errors.append(
                        f"cycle {idx} stale request predates ready ({req_ms} < {ready_epoch_ms})"
                    )
                if home_ms < req_ms or lag_ms < 0 or lag_ms > max_request_to_home_ms:
                    errors.append(
                        f"cycle {idx} invalid requestToHomeMs={lag_ms} (budget={max_request_to_home_ms}ms)"
                    )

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
        "ready": ready,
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
        run_nonce=args.run_nonce,
        expected_cycles=args.expected_cycles,
        hold_bg_sec=args.hold_bg_sec,
        max_request_age_ms=args.max_request_to_home_ms,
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
        expected_nonce=args.run_nonce,
        max_request_to_home_ms=args.max_request_to_home_ms,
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
    p_build.add_argument("--run-nonce", required=True)
    p_build.add_argument("--expected-cycles", type=int, default=5)
    p_build.add_argument("--hold-bg-sec", type=float, default=2.5)
    p_build.add_argument(
        "--max-request-to-home-ms",
        type=int,
        default=DEFAULT_MAX_REQUEST_TO_HOME_MS,
    )

    p_run = sub.add_parser("run-uitest")
    p_run.add_argument("--built-dir", required=True)
    p_run.add_argument("--udid", required=True)
    p_run.add_argument("--sync-dir", required=True)
    p_run.add_argument("--run-nonce", required=True)
    p_run.add_argument("--expected-cycles", type=int, default=5)
    p_run.add_argument(
        "--max-request-to-home-ms",
        type=int,
        default=DEFAULT_MAX_REQUEST_TO_HOME_MS,
    )
    p_run.add_argument("--log-path", default="")

    args = parser.parse_args(argv)
    if args.cmd == "build-uitest":
        return _build_uitest(args)
    if args.cmd == "run-uitest":
        return _run_uitest(args)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
