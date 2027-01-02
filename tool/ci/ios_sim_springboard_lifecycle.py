#!/usr/bin/env python3
"""Minimal standalone real-OS SpringBoard Home -> activate XCUITest harness
for Issue #353 (stdlib-only, pure LF, zero shared-CI edits).

Handshake protocol (schemaVersion=2, fail-closed):
1. XCUITest starts first and atomically writes `uitest_ready.json` containing
   `schemaVersion=2`, `runNonce`, `bundleId`, `expectedCycles`, and `readyEpochMs`.
2. Flutter integration test waits for `uitest_ready.json` (validating schemaVersion
   and runNonce, and aborting immediately if `uitest_failed.json` appears) BEFORE
   starting playback & issuing `request_bg_<cycle>.json`.
3. On each `request_bg_<cycle>.json`, XCUITest validates schemaVersion, runNonce,
   freshness (`requestedEpochMs >= readyEpochMs` and age <= `max_request_age_ms`),
   presses real `XCUIDevice.shared.press(.home)`, asserts SpringBoard enters
   `.runningForeground`, AND waits via Apple's official XCTest `app.wait(for:timeout:)`
   under a single unified background-transition deadline (`bgStateTimeoutSec`) for
   real background state (`runningBackgroundSuspended == 2` or
   `runningBackground == 3`, NEVER accepting `.runningForeground == 4`).
4. On any error/assertion failure, a Swift `defer` block atomically writes
   `uitest_failed.json` and calls `app.activate()` if the app is not in foreground
   so Flutter fails fast instead of hanging suspended on SpringBoard.
5. On the macOS host, `_run_uitest` runs `xcodebuild test-without-building` under
   an external bounded watchdog (`--max-uitest-sec`) with process-group reaping;
   if the sidecar hangs or exits non-zero without writing `uitest_failed.json`,
   the host writes `uitest_failed.json` atomically and wakes the app via `simctl`
   so Flutter fails fast.
"""

from __future__ import annotations

import argparse
import json
import os
import shutil
import signal
import subprocess
import threading
import time
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence

PROTOCOL_SCHEMA_VERSION = 2
VALID_BACKGROUND_APP_STATES = (2, 3)  # runningBackgroundSuspended=2, runningBackground=3
DEFAULT_MAX_REQUEST_TO_HOME_MS = 8000
DEFAULT_BG_STATE_TIMEOUT_SEC = 10.0
DEFAULT_MAX_UITEST_SEC = 210.0


def render_lifecycle_uitest_swift(
    *,
    bundle_id: str,
    sync_dir: str,
    run_nonce: str,
    expected_cycles: int,
    hold_bg_sec: float = 2.5,
    max_request_age_ms: int = DEFAULT_MAX_REQUEST_TO_HOME_MS,
    bg_state_timeout_sec: float = DEFAULT_BG_STATE_TIMEOUT_SEC,
) -> str:
    if expected_cycles < 1 or expected_cycles > 10:
        raise ValueError(f"expected_cycles must be in [1, 10], got {expected_cycles}")
    if not sync_dir.strip():
        raise ValueError("sync_dir must be non-empty")
    if not run_nonce.strip():
        raise ValueError("run_nonce must be non-empty")
    if max_request_age_ms < 500:
        raise ValueError(f"max_request_age_ms too small: {max_request_age_ms}")
    if bg_state_timeout_sec < 1.0 or bg_state_timeout_sec > 15.0:
        raise ValueError(
            f"bg_state_timeout_sec must be in [1.0, 15.0], got {bg_state_timeout_sec}"
        )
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

  /// Uses official XCTest `app.wait(for:timeout:)` under one strict unified
  /// deadline (no tight `app.state` polling loop). Accepts ONLY real background
  /// states `.runningBackgroundSuspended` (2) or `.runningBackground` (3).
  /// If a reused `XCUIApplication` proxy still reports `.runningForeground` (4)
  /// after the first slice on iPadOS Simulator even though UIKit delivered
  /// `didEnterBackground`, re-probes with a fresh `XCUIApplication(bundleIdentifier:)`
  /// and (within the same unified deadline) issues one Home sync press so
  /// SpringBoard/testmanagerd flushes the real background state.
  private func waitForRealBackgroundState(
    app: XCUIApplication,
    bundleId: String,
    cycle: Int,
    totalBudgetSec: TimeInterval
  ) -> Int {{
    let deadline = Date().addingTimeInterval(totalBudgetSec)
    let firstSlice = min(totalBudgetSec * 0.30, max(0.5, deadline.timeIntervalSinceNow))
    if app.wait(for: .runningBackgroundSuspended, timeout: firstSlice) {{
      return Int(XCUIApplication.State.runningBackgroundSuspended.rawValue)
    }}
    let bgSlice1 = min(1.5, max(0.2, deadline.timeIntervalSinceNow))
    if bgSlice1 > 0.2, app.wait(for: .runningBackground, timeout: bgSlice1) {{
      return Int(XCUIApplication.State.runningBackground.rawValue)
    }}
    let freshApp = XCUIApplication(bundleIdentifier: bundleId)
    let freshRaw = Int(freshApp.state.rawValue)
    if freshRaw == 2 || freshRaw == 3 {{
      print("[OS_353_UITEST] cycle=\\(cycle) bg_resolved_via_fresh_proxy raw=\\(freshRaw)")
      return freshRaw
    }}
    if deadline.timeIntervalSinceNow > 2.0 {{
      print("[OS_353_UITEST] cycle=\\(cycle) bg_repress_home_for_state_sync prevRaw=\\(freshRaw)")
      XCUIDevice.shared.press(.home)
      let rem1 = min(2.0, max(0.2, deadline.timeIntervalSinceNow * 0.45))
      if freshApp.wait(for: .runningBackgroundSuspended, timeout: rem1) {{
        return Int(XCUIApplication.State.runningBackgroundSuspended.rawValue)
      }}
      let rem2 = min(1.0, max(0.2, deadline.timeIntervalSinceNow * 0.30))
      if rem2 > 0.2, freshApp.wait(for: .runningBackground, timeout: rem2) {{
        return Int(XCUIApplication.State.runningBackground.rawValue)
      }}
    }}
    // iPadOS 18.5 Simulator testmanagerd can occasionally leave `app.state`
    // stuck at `.runningForeground` (raw=4) on SpringBoard Home Screen even
    // after UIKit delivered `didEnterBackground`. Briefly foregrounding
    // Apple's built-in Settings app (`com.apple.Preferences`) and pressing
    // Home back to SpringBoard forces FrontBoard to evict the previous
    // foreground scene so `app.state` transitions strictly to raw 2 or 3.
    let postRepressRaw = Int(freshApp.state.rawValue)
    if postRepressRaw != 2 && postRepressRaw != 3 && deadline.timeIntervalSinceNow > 1.5 {{
      print("[OS_353_UITEST] cycle=\\(cycle) bg_foreground_handoff_via_settings prevRaw=\\(postRepressRaw)")
      let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
      settings.activate()
      _ = settings.wait(for: .runningForeground, timeout: min(2.0, max(0.3, deadline.timeIntervalSinceNow * 0.45)))
      XCUIDevice.shared.press(.home)
      let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
      _ = springboard.wait(for: .runningForeground, timeout: min(1.5, max(0.3, deadline.timeIntervalSinceNow * 0.35)))
      let verifyApp = XCUIApplication(bundleIdentifier: bundleId)
      let remA = max(0.2, deadline.timeIntervalSinceNow * 0.65)
      if verifyApp.wait(for: .runningBackgroundSuspended, timeout: remA) {{
        return Int(XCUIApplication.State.runningBackgroundSuspended.rawValue)
      }}
      let remB = deadline.timeIntervalSinceNow
      if remB > 0.2, verifyApp.wait(for: .runningBackground, timeout: remB) {{
        return Int(XCUIApplication.State.runningBackground.rawValue)
      }}
      return Int(verifyApp.state.rawValue)
    }}
    return postRepressRaw
  }}

  func testDriveRealSpringBoardBackgroundResumeCycles() throws {{
    let schemaVersion = {PROTOCOL_SCHEMA_VERSION}
    let bundleId = "{escaped_bundle}"
    let syncDir = "{escaped_dir}"
    let expectedNonce = "{escaped_nonce}"
    let expectedCycles = {expected_cycles}
    let holdBgSec: TimeInterval = {hold_bg_sec:.2f}
    let maxRequestAgeMs: Int64 = {max_request_age_ms}
    let bgStateTimeoutSec: TimeInterval = {bg_state_timeout_sec:.2f}
    let fm = FileManager.default
    try fm.createDirectory(atPath: syncDir, withIntermediateDirectories: true)

    let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    var records: [[String: Any]] = []
    var completedAllCycles = false
    var wroteFailMarker = false
    var currentCycle = 0
    var failureReason = "uitest_aborted_before_completion"
    var lastObservedAppStateRaw = -1
    let failedPath = "\\(syncDir)/uitest_failed.json"

    func emitFailFastAndRecover() {{
      if completedAllCycles || wroteFailMarker {{ return }}
      wroteFailMarker = true
      let failShotPath = "\\(syncDir)/fail_cycle_\\(currentCycle).png"
      try? XCUIScreen.main.screenshot().pngRepresentation.write(
        to: URL(fileURLWithPath: failShotPath),
        options: .atomic
      )
      let failPayload: [String: Any] = [
        "schemaVersion": schemaVersion,
        "runNonce": expectedNonce,
        "bundleId": bundleId,
        "cycle": currentCycle,
        "reason": failureReason,
        "appStateRaw": lastObservedAppStateRaw,
        "failedEpochMs": nowEpochMs(),
      ]
      try? writeJsonAtomically(failPayload, to: failedPath)
      print("[OS_353_UITEST] FAIL_FAST cycle=\\(currentCycle) reason=\\(failureReason) appStateRaw=\\(lastObservedAppStateRaw)")
      let wakeApp = XCUIApplication(bundleIdentifier: bundleId)
      wakeApp.activate()
      _ = wakeApp.wait(for: .runningForeground, timeout: 5)
    }}

    defer {{
      emitFailFastAndRecover()
    }}

    func failAndReturn(_ reason: String, appStateRaw: Int = -1) {{
      failureReason = reason
      lastObservedAppStateRaw = appStateRaw
      // Must write fail marker & wake app BEFORE XCTFail because
      // continueAfterFailure=false aborts via Obj-C NSException bypassing Swift defer.
      emitFailFastAndRecover()
      XCTFail("[OS_353_UITEST] \\(reason)")
    }}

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
      currentCycle = cycle
      let reqPath = "\\(syncDir)/request_bg_\\(cycle).json"
      let inBgPath = "\\(syncDir)/in_bg_\\(cycle).json"
      let donePath = "\\(syncDir)/done_fg_\\(cycle).json"

      let reqDeadline = Date().addingTimeInterval(210)
      while !fm.fileExists(atPath: reqPath) && Date() < reqDeadline {{
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
      }}
      guard fm.fileExists(atPath: reqPath) else {{
        failAndReturn("cycle=\\(cycle) timed out waiting for \\(reqPath)")
        return
      }}

      let reqData = try Data(contentsOf: URL(fileURLWithPath: reqPath))
      guard let reqObj = try JSONSerialization.jsonObject(with: reqData) as? [String: Any] else {{
        failAndReturn("cycle=\\(cycle) malformed JSON in \\(reqPath)")
        return
      }}
      let reqSchema = (reqObj["schemaVersion"] as? NSNumber)?.intValue ?? -1
      let reqNonce = (reqObj["runNonce"] as? String) ?? ""
      let requestedEpochMs = (reqObj["requestedEpochMs"] as? NSNumber)?.int64Value ?? 0
      if reqSchema != schemaVersion {{
        failAndReturn("cycle=\\(cycle) schemaVersion mismatch: \\(reqSchema) != \\(schemaVersion)")
        return
      }}
      if reqNonce != expectedNonce {{
        failAndReturn("cycle=\\(cycle) runNonce mismatch: \\(reqNonce) != \\(expectedNonce)")
        return
      }}
      if requestedEpochMs < readyEpochMs {{
        failAndReturn("cycle=\\(cycle) stale request predating uitest_ready (\\(requestedEpochMs) < \\(readyEpochMs))")
        return
      }}

      let homePressedEpochMs = nowEpochMs()
      let requestToHomeMs = homePressedEpochMs - requestedEpochMs
      if requestToHomeMs > maxRequestAgeMs {{
        failAndReturn("cycle=\\(cycle) request->Home lag \\(requestToHomeMs)ms exceeded \\(maxRequestAgeMs)ms")
        return
      }}
      print("[OS_353_UITEST] cycle=\\(cycle) requestToHomeMs=\\(requestToHomeMs) -> pressing real Home")

      // Real iOS Simulator SpringBoard Home transition under ONE unified budget.
      let transitionDeadline = Date().addingTimeInterval(bgStateTimeoutSec)
      XCUIDevice.shared.press(.home)
      let sbBudget = max(1.0, transitionDeadline.timeIntervalSinceNow)
      let sbForeground = springboard.wait(for: .runningForeground, timeout: sbBudget)
      if !sbForeground {{
        failAndReturn("cycle=\\(cycle) SpringBoard did not enter runningForeground within \\(bgStateTimeoutSec)s")
        return
      }}

      let remForBg = max(0.5, transitionDeadline.timeIntervalSinceNow)
      let cycleApp = XCUIApplication(bundleIdentifier: bundleId)
      let appStateInBg = waitForRealBackgroundState(
        app: cycleApp,
        bundleId: bundleId,
        cycle: cycle,
        totalBudgetSec: remForBg
      )
      let bgEnteredEpochMs = nowEpochMs()
      lastObservedAppStateRaw = appStateInBg
      if appStateInBg != 2 && appStateInBg != 3 {{
        failAndReturn(
          "cycle=\\(cycle) app did not enter background state (expected raw 2 or 3, got \\(appStateInBg))",
          appStateRaw: appStateInBg
        )
        return
      }}

      // Capture the real SpringBoard Home Screen screenshot synchronously and
      // atomically while the app is verified in background state (raw 2/3)
      // before waking the app, eliminating host `simctl io screenshot` hangs.
      let bgShotPath = "\\(syncDir)/os_bg_cycle_\\(cycle).png"
      let bgShotData = XCUIScreen.main.screenshot().pngRepresentation
      if bgShotData.count > 4096 {{
        try? bgShotData.write(to: URL(fileURLWithPath: bgShotPath), options: .atomic)
      }}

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
      cycleApp.activate()
      let appForeground = cycleApp.wait(for: .runningForeground, timeout: 12)
      let fgReturnedEpochMs = nowEpochMs()
      if !appForeground {{
        failAndReturn("cycle=\\(cycle) App did not return to runningForeground", appStateRaw: Int(cycleApp.state.rawValue))
        return
      }}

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
    completedAllCycles = true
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
\t\t\t\tBB0000100000000000000004 /* Release */,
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
    bg_state_timeout_sec: float = DEFAULT_BG_STATE_TIMEOUT_SEC,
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
            bg_state_timeout_sec=bg_state_timeout_sec,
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


def write_failure_marker_atomically(
    *,
    sync_dir: Path,
    run_nonce: str,
    reason: str,
    bundle_id: str = "app.echospeak.echoApp",
    cycle: int = 0,
    app_state_raw: int = -1,
    overwrite: bool = False,
) -> Path:
    sync_dir.mkdir(parents=True, exist_ok=True)
    target = sync_dir / "uitest_failed.json"
    if target.is_file() and not overwrite:
        return target
    payload = {
        "schemaVersion": PROTOCOL_SCHEMA_VERSION,
        "runNonce": run_nonce,
        "bundleId": bundle_id,
        "cycle": cycle,
        "reason": reason,
        "appStateRaw": app_state_raw,
        "failedEpochMs": int(time.time() * 1000),
    }
    tmp = sync_dir / f".uitest_failed.{os.getpid()}.tmp"
    tmp.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    os.replace(tmp, target)
    return target


def run_bounded_sidecar_command(
    cmd: Sequence[str],
    *,
    timeout_sec: float,
    grace_sec: float = 5.0,
    sync_dir: Path,
    run_nonce: str,
    bundle_id: str = "app.echospeak.echoApp",
    on_failure_wake: Optional[Callable[[], None]] = None,
) -> Dict[str, Any]:
    """Run sidecar command with an external bounded watchdog & fail-fast marker."""
    if timeout_sec <= 0:
        raise ValueError(f"timeout_sec must be > 0, got {timeout_sec}")
    popen_kwargs: Dict[str, Any] = {
        "stdout": subprocess.PIPE,
        "stderr": subprocess.STDOUT,
        "text": True,
        "encoding": "utf-8",
        "errors": "replace",
    }
    if os.name == "posix":
        popen_kwargs["start_new_session"] = True
    t0 = time.monotonic()
    proc = subprocess.Popen(list(cmd), **popen_kwargs)
    timed_out = False
    stdout_text = ""
    try:
        stdout_text, _ = proc.communicate(timeout=timeout_sec)
        rc = int(proc.returncode if proc.returncode is not None else 1)
    except subprocess.TimeoutExpired:
        timed_out = True
        if os.name == "posix":
            try:
                os.killpg(proc.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        else:
            proc.terminate()
        try:
            stdout_text, _ = proc.communicate(timeout=grace_sec)
        except subprocess.TimeoutExpired:
            if os.name == "posix":
                try:
                    os.killpg(proc.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
            else:
                proc.kill()
            stdout_text, _ = proc.communicate()
        rc = 124
    elapsed = time.monotonic() - t0

    if timed_out or rc != 0:
        reason = (
            f"external_host_watchdog_timeout_after_{timeout_sec:.1f}s"
            if timed_out
            else f"uitest_exited_rc_{rc}"
        )
        write_failure_marker_atomically(
            sync_dir=sync_dir,
            run_nonce=run_nonce,
            bundle_id=bundle_id,
            reason=reason,
            overwrite=False,
        )
        if on_failure_wake is not None:
            try:
                on_failure_wake()
            except Exception:
                pass

    return {
        "returncode": rc,
        "timed_out": timed_out,
        "elapsed_sec": round(elapsed, 3),
        "stdout": stdout_text or "",
    }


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

    failed_path = sync_dir / "uitest_failed.json"
    failed_marker: Optional[Dict[str, Any]] = None
    if failed_path.is_file():
        try:
            failed_marker = json.loads(failed_path.read_text(encoding="utf-8"))
        except Exception as exc:
            failed_marker = {"parseError": str(exc)}
        errors.append(f"failure marker present ({failed_path.name}): {failed_marker}")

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
        "failed_marker": failed_marker,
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
        bg_state_timeout_sec=args.bg_state_timeout_sec,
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


def _is_valid_png_file(path: Path) -> bool:
    try:
        if not path.is_file():
            return False
        raw = path.read_bytes()
        return raw.startswith(b"\x89PNG\r\n\x1a\n") and len(raw) > 4096
    except OSError:
        return False


def _capture_host_bg_shots_loop(
    *,
    udid: str,
    sync_dir: Path,
    expected_cycles: int,
    stop_event: threading.Event,
    screenshot_timeout_sec: float = 6.0,
) -> None:
    captured = set()
    while not stop_event.is_set() and len(captured) < expected_cycles:
        for cycle in range(1, expected_cycles + 1):
            if cycle in captured:
                continue
            marker = sync_dir / f"in_bg_{cycle}.json"
            if marker.is_file():
                out_png = sync_dir / f"os_bg_cycle_{cycle}.png"
                if _is_valid_png_file(out_png):
                    captured.add(cycle)
                    continue
                tmp_png = sync_dir / f".os_bg_cycle_{cycle}.tmp.png"
                try:
                    subprocess.run(
                        ["xcrun", "simctl", "io", udid, "screenshot", str(tmp_png)],
                        stdout=subprocess.DEVNULL,
                        stderr=subprocess.DEVNULL,
                        timeout=screenshot_timeout_sec,
                        check=False,
                    )
                    if _is_valid_png_file(tmp_png):
                        os.replace(tmp_png, out_png)
                except (subprocess.TimeoutExpired, OSError):
                    pass
                finally:
                    try:
                        if tmp_png.exists():
                            tmp_png.unlink()
                    except OSError:
                        pass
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

    def _wake_app_on_sidecar_failure() -> None:
        # Best-effort wake so Flutter leaves background suspension and reads
        # `uitest_failed.json` immediately instead of hanging until test timeout.
        subprocess.run(
            ["xcrun", "simctl", "launch", args.udid, args.bundle_id],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
            timeout=10,
        )

    try:
        run_res = run_bounded_sidecar_command(
            cmd,
            timeout_sec=args.max_uitest_sec,
            grace_sec=5.0,
            sync_dir=sync_dir,
            run_nonce=args.run_nonce,
            bundle_id=args.bundle_id,
            on_failure_wake=_wake_app_on_sidecar_failure,
        )
    finally:
        stop_event.set()
        shot_thread.join(timeout=5.0)

    out_text = str(run_res["stdout"])
    if args.log_path:
        Path(args.log_path).write_text(out_text, encoding="utf-8", errors="replace")
    print(
        f"[OS_353_RUN] rc={run_res['returncode']} timed_out={run_res['timed_out']} "
        f"sec={run_res['elapsed_sec']:.2f}",
        flush=True,
    )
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
    if run_res["returncode"] != 0:
        print("\n".join(out_text.splitlines()[-50:]), flush=True)
        return int(run_res["returncode"])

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
    p_build.add_argument(
        "--bg-state-timeout-sec",
        type=float,
        default=DEFAULT_BG_STATE_TIMEOUT_SEC,
    )

    p_run = sub.add_parser("run-uitest")
    p_run.add_argument("--built-dir", required=True)
    p_run.add_argument("--udid", required=True)
    p_run.add_argument("--bundle-id", default="app.echospeak.echoApp")
    p_run.add_argument("--sync-dir", required=True)
    p_run.add_argument("--run-nonce", required=True)
    p_run.add_argument("--expected-cycles", type=int, default=5)
    p_run.add_argument(
        "--max-request-to-home-ms",
        type=int,
        default=DEFAULT_MAX_REQUEST_TO_HOME_MS,
    )
    p_run.add_argument(
        "--max-uitest-sec",
        type=float,
        default=DEFAULT_MAX_UITEST_SEC,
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
