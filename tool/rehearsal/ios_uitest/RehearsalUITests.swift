import Foundation
import XCTest

/// Real-device-path UI rehearsal for Fresa P0 release chain (R).
///
/// Drives the UNMODIFIED production EchoApp (`app.echospeak.echoApp`) on an
/// iOS Simulator with the hardware keyboard disabled:
///   01 positive control: iOS system Settings + EchoApp library search show the
///      native software keyboard and accept real key taps.
///   02 real SMB connection modal: software keyboard visible -> real key taps
///      type name/url/user/password -> 测试连接 -> 保存连接.
///   03 browse the real SMB2 share -> import folder as series -> open player ->
///      play -> capture pre-align cue shots -> 字幕设置 -> 主轨 -> 自动对齐 ->
///      capture 1-line / 3-line cues after alignment -> save a clip with real
///      software-keyboard input -> cancel path.
///   04 after a real process kill (no data clear): reopen app -> 继续学习 ->
///      read back resumed position -> clip still listed -> flashcard plays.
final class RehearsalUITests: XCTestCase {
    private let echoBundleId = "app.echospeak.echoApp"

    // Transient XCTest hittability-issue interception during bounded key retries
    // and tearDown fallback persistence so step JSON/screenshot are never empty `{}`.
    private var suppressingHittabilityIssue = false
    private var lastSuppressedKeyIssue: String?
    private var activeStepApp: XCUIApplication?
    private var activeStepJsonName: String?
    private var activeStepShotName: String?
    private var activeStepHierarchyName: String?
    private var activeStepResult: [String: Any]?
    private var activeStepJsonWritten = false
    private var activeStepFailureReason: String?

    override func tearDown() {
        suppressingHittabilityIssue = false
        lastSuppressedKeyIssue = nil
        if let jsonName = activeStepJsonName, !activeStepJsonWritten {
            var fallback = activeStepResult ?? [:]
            if fallback["status"] == nil {
                fallback["status"] = "FAIL"
            }
            if fallback["reason"] == nil {
                fallback["reason"] = activeStepFailureReason ?? "unexpected_xctest_abort_before_json_write"
            }
            if let shotName = activeStepShotName {
                saveScreenshot(shotName)
            }
            if let hierName = activeStepHierarchyName, let app = activeStepApp {
                writeText(app.debugDescription, name: hierName)
            }
            writeJSON(fallback, name: jsonName)
            activeStepJsonWritten = true
        }
        activeStepApp = nil
        activeStepJsonName = nil
        activeStepShotName = nil
        activeStepHierarchyName = nil
        activeStepResult = nil
        activeStepJsonWritten = false
        activeStepFailureReason = nil
        super.tearDown()
    }

    override func record(_ issue: XCTIssue) {
        if suppressingHittabilityIssue {
            let desc = issue.compactDescription
            if desc.contains("Activation point invalid") ||
                desc.contains("Failed to determine hittability") ||
                desc.contains("no suggested hit points") {
                lastSuppressedKeyIssue = desc
                return
            }
        }
        activeStepFailureReason = issue.compactDescription
        super.record(issue)
    }

    private func beginStepEvidence(
        app: XCUIApplication,
        jsonName: String,
        shotName: String,
        hierarchyName: String,
        initialResult: [String: Any]
    ) {
        activeStepApp = app
        activeStepJsonName = jsonName
        activeStepShotName = shotName
        activeStepHierarchyName = hierarchyName
        activeStepResult = initialResult
        activeStepJsonWritten = false
        activeStepFailureReason = nil
    }

    private func updateStepEvidence(_ result: [String: Any], app: XCUIApplication? = nil) {
        if let app = app {
            activeStepApp = app
        }
        activeStepResult = result
    }

    private func finalizeStepEvidence(_ result: [String: Any], name: String) {
        activeStepResult = result
        writeJSON(result, name: name)
        activeStepJsonWritten = true
    }

    // MARK: - Output helpers

    private var outDir: URL {
        let raw = ProcessInfo.processInfo.environment["REHEARSAL_OUT_DIR"]
            ?? (NSTemporaryDirectory() + "echo_rehearsal_out")
        let url = URL(fileURLWithPath: raw, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func env(_ key: String, default fallback: String) -> String {
        if let v = ProcessInfo.processInfo.environment[key], !v.isEmpty {
            return v
        }
        return fallback
    }

    private func envInt(_ key: String, default fallback: Int) -> Int {
        if let v = ProcessInfo.processInfo.environment[key], let n = Int(v) {
            return n
        }
        return fallback
    }

    private func writeJSON(_ dict: [String: Any], name: String) {
        let file = outDir.appendingPathComponent(name)
        guard let data = try? JSONSerialization.data(
            withJSONObject: dict,
            options: [.prettyPrinted, .sortedKeys]
        ) else { return }
        try? data.write(to: file)
    }

    private func writeText(_ text: String, name: String) {
        let file = outDir.appendingPathComponent(name)
        try? text.write(to: file, atomically: true, encoding: .utf8)
    }

    private func saveScreenshot(_ name: String) {
        let file = outDir.appendingPathComponent(name)
        for attempt in 1...2 {
            let data = XCUIScreen.main.screenshot().pngRepresentation
            if !data.isEmpty {
                do {
                    try data.write(to: file)
                    NSLog("[REHEARSAL_SHOT] name=%@ ok=true attempt=%d bytes=%d", name, attempt, data.count)
                    return
                } catch {
                    NSLog("[REHEARSAL_SHOT] name=%@ ok=false attempt=%d write_error=%@", name, attempt, error.localizedDescription)
                }
            } else {
                NSLog("[REHEARSAL_SHOT] name=%@ ok=false attempt=%d bytes=0", name, attempt)
            }
            if attempt < 2 {
                usleep(300_000)
            }
        }
        NSLog("[REHEARSAL_SHOT] name=%@ ok=false exhausted=true", name)
    }

    // MARK: - Element helpers

    private func findExactElement(_ app: XCUIApplication, label exact: String) -> XCUIElement {
        let pred = NSPredicate(format: "label == %@", exact)
        let btn = app.buttons.matching(pred).firstMatch
        if btn.exists { return btn }
        let st = app.staticTexts.matching(pred).firstMatch
        if st.exists { return st }
        return app.descendants(matching: .any).matching(pred).firstMatch
    }

    private func tapExactLabel(_ app: XCUIApplication, _ exact: String, timeout: Double = 3.0) -> Bool {
        let el = findExactElement(app, label: exact)
        if !el.waitForExistence(timeout: timeout) { return false }
        if el.isHittable {
            el.tap()
            return true
        }
        el.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return true
    }

    private func dismissOnboardingIfNeeded(_ app: XCUIApplication) {
        // Wait briefly for the first Flutter frame to paint accessibility nodes.
        usleep(800_000)
        for _ in 0..<5 {
            if app.staticTexts["资料库"].exists && !app.staticTexts["跳过"].exists {
                return
            }
            // Prefer exact "跳过" (rendered as StaticText in Flutter, NOT Button).
            let skip = findExactElement(app, label: "跳过")
            if skip.exists && skip.isHittable {
                skip.tap()
                usleep(900_000)
                continue
            }
            let finish = findExactElement(app, label: "开始使用")
            if finish.exists && finish.isHittable {
                finish.tap()
                usleep(900_000)
                continue
            }
            let next = findExactElement(app, label: "下一步")
            if next.exists && next.isHittable {
                next.tap()
                usleep(600_000)
                continue
            }
            if app.staticTexts["资料库"].exists || findExactElement(app, label: "导入").exists {
                return
            }
            usleep(600_000)
        }
    }

    private func findElement(_ app: XCUIApplication, labelContains text: String) -> XCUIElement {
        let pred = NSPredicate(format: "label CONTAINS[c] %@", text)
        let btn = app.buttons.matching(pred).firstMatch
        if btn.exists { return btn }
        return app.descendants(matching: .any).matching(pred).firstMatch
    }

    private func findTextField(_ app: XCUIApplication, labelContains text: String) -> XCUIElement {
        let pred = NSPredicate(format: "label CONTAINS[c] %@ OR placeholderValue CONTAINS[c] %@", text, text)
        let tf = app.textFields.matching(pred).firstMatch
        if tf.waitForExistence(timeout: 1.5) { return tf }
        let sf = app.secureTextFields.matching(pred).firstMatch
        if sf.exists { return sf }
        return app.descendants(matching: .any).matching(pred).firstMatch
    }

    /// Walks one atomic `XCUIElementSnapshot` tree in depth-first order so
    /// lookups never rely on fragile `allElementsBoundByIndex` proxies that
    /// fail with "No matches found for Element at index N" when UI nodes churn.
    private func collectSnapshotNodes(
        from node: XCUIElementSnapshot,
        matching type: XCUIElement.ElementType,
        into out: inout [XCUIElementSnapshot]
    ) {
        if node.elementType == type {
            out.append(node)
        }
        for child in node.children {
            collectSnapshotNodes(from: child, matching: type, into: &out)
        }
    }

    private func snapshotDescendants(
        _ app: XCUIApplication,
        matching type: XCUIElement.ElementType
    ) -> [XCUIElementSnapshot]? {
        do {
            let root = try app.snapshot()
            var out: [XCUIElementSnapshot] = []
            collectSnapshotNodes(from: root, matching: type, into: &out)
            return out
        } catch {
            return nil
        }
    }

    private func findVisibleText(_ app: XCUIApplication, containingAny terms: [String]) -> String? {
        guard let nodes = snapshotDescendants(app, matching: .staticText) else {
            return nil
        }
        for node in nodes {
            let l = node.label
            if l.isEmpty { continue }
            for t in terms where l.contains(t) {
                return l
            }
        }
        return nil
    }

    /// Taps the first element whose label contains `text`, only if hittable.
    private func tapContaining(_ app: XCUIApplication, _ text: String, timeout: Double = 8.0) -> Bool {
        let el = findElement(app, labelContains: text)
        if !el.waitForExistence(timeout: timeout) { return false }
        if el.exists && el.isHittable {
            el.tap()
            return true
        }
        return false
    }

    // MARK: - Real software keyboard (real key taps only; NEVER setValue/typeText)

    private enum KeyboardElementKind {
        case key
        case button
    }

    private struct KeyTapAttemptResult {
        let ok: Bool
        let keyLabel: String
        let frameDescription: String
        let reason: String
        let attempts: Int
    }

    private struct KeyboardTypingResult {
        let ok: Bool
        let typedCount: Int
        let missingChars: [String]
        let failedKey: String
        let failedKeyFrame: String
        let failedReason: String
        let failedAttempts: Int
    }

    private var cachedAppFrame: CGRect?

    private func isValidRect(_ r: CGRect) -> Bool {
        if r.isNull || r.isEmpty || r.isInfinite { return false }
        guard r.origin.x.isFinite && r.origin.y.isFinite &&
            r.size.width.isFinite && r.size.height.isFinite else {
            return false
        }
        return r.width > 1 && r.height > 1
    }

    private func isValidKeyFrame(_ f: CGRect, inside kbFrame: CGRect, appFrame: CGRect) -> Bool {
        guard isValidRect(f), f.width >= 8, f.height >= 8 else {
            return false
        }
        let center = CGPoint(x: f.midX, y: f.midY)
        if !kbFrame.insetBy(dx: -2, dy: -2).contains(center) {
            return false
        }
        if isValidRect(appFrame) && !appFrame.contains(center) {
            return false
        }
        return true
    }

    /// Re-queries a fresh keyboard element and its real frame on every attempt,
    /// verifies frame validity, short settle stability, enabled state, hittability,
    /// and activation point availability, then taps strictly at that key's own
    /// freshly verified frame center (never a cached frame or blind coordinate).
    private func tapVerifiedKeyboardKey(
        app: XCUIApplication,
        kind: KeyboardElementKind,
        label: String,
        maxAttempts: Int = 6,
        verifyStable: Bool = true
    ) -> KeyTapAttemptResult {
        var lastFrame = "missing"
        var lastReason = "key_not_found"
        for attempt in 1...max(1, maxAttempts) {
            guard app.keyboards.count > 0 else {
                lastFrame = "none"
                lastReason = "keyboard_not_visible"
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }
            // App frame is constant for a test run (portrait, fixed device): query once.
            let appFrame: CGRect
            if let cached = cachedAppFrame {
                appFrame = cached
            } else {
                appFrame = app.frame
                if isValidRect(appFrame) { cachedAppFrame = appFrame }
            }
            let kb = app.keyboards.firstMatch
            guard kb.exists else {
                lastFrame = "none"
                lastReason = "keyboard_not_visible"
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }
            let kbFrame: CGRect
            do {
                kbFrame = try kb.snapshot().frame
            } catch {
                lastFrame = "kb_snapshot_error"
                lastReason = "kb_snapshot_error:\(error.localizedDescription)"
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }
            guard isValidRect(kbFrame) else {
                lastFrame = "\(kbFrame)"
                lastReason = "invalid_keyboard_frame"
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }

            let candidate = (kind == .key) ? kb.keys[label] : kb.buttons[label]
            guard candidate.exists else {
                lastFrame = "missing"
                lastReason = "key_not_found"
                if attempt < maxAttempts { usleep(100_000) }
                continue
            }

            let snap1: XCUIElementSnapshot
            do {
                snap1 = try candidate.snapshot()
            } catch {
                lastFrame = "snapshot_error"
                lastReason = "key_snapshot_error:\(error.localizedDescription)"
                if attempt < maxAttempts { usleep(100_000) }
                continue
            }
            lastFrame = "\(snap1.frame)"
            guard snap1.isEnabled else {
                lastReason = "key_disabled"
                if attempt < maxAttempts { usleep(100_000) }
                continue
            }
            guard isValidKeyFrame(snap1.frame, inside: kbFrame, appFrame: appFrame) else {
                lastReason = "invalid_key_frame"
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }

            let targetElement: XCUIElement
            let verifiedFrame: CGRect
            if verifyStable {
                usleep(60_000)
                // Re-snapshot only the key itself (one AX query). The keyboard frame
                // cannot move during a key settle; the key snapshot throws if the key
                // disappeared, so the extra keyboard exists/snapshot queries were redundant.
                let candidate2 = candidate
                let kbFrame2 = kbFrame
                let snap2: XCUIElementSnapshot
                do {
                    snap2 = try candidate2.snapshot()
                } catch {
                    lastFrame = "snapshot_error_after_settle"
                    lastReason = "key_snapshot_error_after_settle:\(error.localizedDescription)"
                    if attempt < maxAttempts { usleep(100_000) }
                    continue
                }
                lastFrame = "\(snap2.frame)"
                guard isValidRect(kbFrame2) &&
                    snap2.isEnabled &&
                    isValidKeyFrame(snap2.frame, inside: kbFrame2, appFrame: appFrame) else {
                    lastReason = "invalid_key_frame_after_settle"
                    if attempt < maxAttempts { usleep(120_000) }
                    continue
                }
                let moved = abs(snap2.frame.midX - snap1.frame.midX) > 1.0 ||
                    abs(snap2.frame.midY - snap1.frame.midY) > 1.0 ||
                    abs(snap2.frame.width - snap1.frame.width) > 1.0 ||
                    abs(snap2.frame.height - snap1.frame.height) > 1.0
                if moved {
                    lastReason = "key_frame_unstable"
                    if attempt < maxAttempts { usleep(100_000) }
                    continue
                }
                targetElement = candidate2
                verifiedFrame = snap2.frame
            } else {
                targetElement = candidate
                verifiedFrame = snap1.frame
            }

            lastSuppressedKeyIssue = nil
            suppressingHittabilityIssue = true
            let hittable = targetElement.isHittable
            let issueDesc = lastSuppressedKeyIssue
            suppressingHittabilityIssue = false
            lastSuppressedKeyIssue = nil

            if let issueDesc = issueDesc {
                lastReason = "hittability_issue:\(issueDesc)"
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }
            guard hittable else {
                lastReason = "key_not_hittable"
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }

            let originX = isValidRect(appFrame) ? appFrame.minX : 0
            let originY = isValidRect(appFrame) ? appFrame.minY : 0
            let dx = verifiedFrame.midX - originX
            let dy = verifiedFrame.midY - originY
            app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                .withOffset(CGVector(dx: dx, dy: dy))
                .tap()
            return KeyTapAttemptResult(
                ok: true,
                keyLabel: label,
                frameDescription: "\(verifiedFrame)",
                reason: "ok",
                attempts: attempt
            )
        }
        return KeyTapAttemptResult(
            ok: false,
            keyLabel: label,
            frameDescription: lastFrame,
            reason: lastReason,
            attempts: max(1, maxAttempts)
        )
    }

    private func tapVerifiedKeyboardKeyAny(
        app: XCUIApplication,
        labels: [String],
        kinds: [KeyboardElementKind] = [.key, .button],
        maxAttempts: Int = 4,
        verifyStable: Bool = true
    ) -> KeyTapAttemptResult {
        var last = KeyTapAttemptResult(
            ok: false,
            keyLabel: labels.first ?? "",
            frameDescription: "missing",
            reason: "key_not_found",
            attempts: 0
        )
        for attempt in 1...max(1, maxAttempts) {
            let kb = app.keyboards.firstMatch
            if !kb.exists {
                last = KeyTapAttemptResult(
                    ok: false,
                    keyLabel: labels.first ?? "",
                    frameDescription: "none",
                    reason: "keyboard_not_visible",
                    attempts: attempt
                )
                if attempt < maxAttempts { usleep(120_000) }
                continue
            }
            for l in labels {
                for kind in kinds {
                    let el = (kind == .key) ? kb.keys[l] : kb.buttons[l]
                    if el.exists {
                        let r = tapVerifiedKeyboardKey(
                            app: app,
                            kind: kind,
                            label: l,
                            maxAttempts: 1,
                            verifyStable: verifyStable
                        )
                        if r.ok {
                            return KeyTapAttemptResult(
                                ok: true,
                                keyLabel: r.keyLabel,
                                frameDescription: r.frameDescription,
                                reason: "ok",
                                attempts: attempt
                            )
                        }
                        last = KeyTapAttemptResult(
                            ok: false,
                            keyLabel: r.keyLabel,
                            frameDescription: r.frameDescription,
                            reason: r.reason,
                            attempts: attempt
                        )
                    }
                }
            }
            if attempt < maxAttempts { usleep(120_000) }
        }
        return last
    }

    private func tapKeyboardKey(_ app: XCUIApplication, labels: [String]) -> Bool {
        guard app.keyboards.count > 0 else { return false }
        let res = tapVerifiedKeyboardKeyAny(
            app: app,
            labels: labels,
            kinds: [.key, .button],
            maxAttempts: 2,
            verifyStable: false
        )
        if res.ok { usleep(120_000) }
        return res.ok
    }

    private func switchKeyboardToLetters(_ app: XCUIApplication) -> Bool {
        guard app.keyboards.count > 0 else { return false }
        // Accept both lowercase and Shift-ON uppercase letters ('A'/'E' when auto-cap is active).
        let isLettersPage: () -> Bool = {
            let kb = app.keyboards.firstMatch
            guard kb.exists else { return false }
            let hasA = kb.keys["a"].exists || kb.keys["A"].exists
            let hasE = kb.keys["e"].exists || kb.keys["E"].exists
            return hasA && hasE
        }
        if isLettersPage() { return true }
        for _ in 1...3 {
            let res = tapVerifiedKeyboardKeyAny(
                app: app,
                labels: ["letters", "ABC", "abc"],
                kinds: [.key, .button],
                maxAttempts: 2,
                verifyStable: true
            )
            if res.ok {
                usleep(220_000)
                if isLettersPage() { return true }
            }
            if isLettersPage() { return true }
            usleep(180_000)
        }
        return isLettersPage()
    }

    private func switchKeyboardToNumbers(_ app: XCUIApplication) -> Bool {
        guard app.keyboards.count > 0 else { return false }
        let isNumbersPage: () -> Bool = {
            let kb = app.keyboards.firstMatch
            return kb.exists && kb.keys["1"].exists && kb.keys["0"].exists
        }
        if isNumbersPage() { return true }
        for _ in 1...3 {
            // Avoid ambiguous identifier "more" (shared by letters/numbers keys on iOS 26).
            let res = tapVerifiedKeyboardKeyAny(
                app: app,
                labels: ["numbers", "123"],
                kinds: [.key, .button],
                maxAttempts: 2,
                verifyStable: true
            )
            if res.ok {
                usleep(220_000)
                if isNumbersPage() { return true }
            }
            if isNumbersPage() { return true }
            usleep(180_000)
        }
        return isNumbersPage()
    }

    /// Dismisses the iOS 26.2 QuickPath welcome overlay (`UIContinuousPathIntroductionView`)
    /// ONLY when that exact system overlay is actually present and its `Continue` button is hittable.
    /// Never taps an in-app "Continue" button.
    @discardableResult
    private func dismissQuickPathIntroIfPresent(_ app: XCUIApplication) -> Bool {
        let intro = app.otherElements["UIContinuousPathIntroductionView"]
        let introText = app.staticTexts["Speed up your typing by sliding your finger across the letters to compose a word."]
        guard intro.exists || introText.exists else {
            return false
        }
        let btn: XCUIElement
        if intro.exists {
            let scoped = intro.buttons["Continue"]
            btn = scoped.exists ? scoped : intro.descendants(matching: .button).matching(
                NSPredicate(format: "label == %@", "Continue")
            ).firstMatch
        } else {
            btn = app.buttons["Continue"].firstMatch
        }
        guard btn.exists && btn.isHittable else {
            print("[QUICKPATH] overlay_present=true continue_hittable=false")
            return false
        }
        print("[QUICKPATH] overlay_present=true tapping Continue")
        btn.tap()
        usleep(600_000)
        let gone = !intro.exists && !introText.exists
        print("[QUICKPATH] dismissed=\(gone)")
        return gone
    }

    /// Types `text` by tapping REAL iOS software keyboard keys using fresh
    /// per-key element/frame resolution and bounded retries. Fails immediately
    /// on the first unresolvable/unhittable key and reports its frame and reason.
    private func tapKeysViaSoftwareKeyboard(
        app: XCUIApplication,
        text: String,
        clearCount: Int = 0
    ) -> KeyboardTypingResult {
        guard app.keyboards.count > 0 else {
            return KeyboardTypingResult(
                ok: false,
                typedCount: 0,
                missingChars: ["KEYBOARD_NOT_VISIBLE"],
                failedKey: "<keyboard>",
                failedKeyFrame: "none",
                failedReason: "keyboard_not_visible",
                failedAttempts: 1
            )
        }
        _ = dismissQuickPathIntroIfPresent(app)
        var typed = 0
        var missing: [String] = []
        // Layout memo: once the letters page is confirmed we skip the 4-query
        // `switchKeyboardToLetters` probe for each following letter. Any digit/symbol
        // path, or a failed letter tap, resets it so recovery behaviour is unchanged.
        var lettersKnown = false

        if clearCount > 0 {
            for idx in 0..<clearCount {
                let delRes = tapVerifiedKeyboardKeyAny(
                    app: app,
                    labels: ["delete", "Delete"],
                    kinds: [.key, .button],
                    maxAttempts: idx == 0 ? 4 : 2,
                    verifyStable: idx == 0
                )
                if !delRes.ok {
                    break
                }
                usleep(40_000)
            }
        }

        for ch in text {
            let s = String(ch)
            if s == " " {
                let spRes = tapVerifiedKeyboardKeyAny(
                    app: app,
                    labels: ["space", "Space"],
                    kinds: [.key],
                    maxAttempts: 6,
                    verifyStable: true
                )
                if spRes.ok {
                    typed += 1
                    usleep(70_000)
                    continue
                }
                missing.append("<space>")
                return KeyboardTypingResult(
                    ok: false,
                    typedCount: typed,
                    missingChars: missing,
                    failedKey: spRes.keyLabel,
                    failedKeyFrame: spRes.frameDescription,
                    failedReason: spRes.reason,
                    failedAttempts: spRes.attempts
                )
            }

            // 1) Lowercase letters: ensure letters layout first (previous digit/symbol
            // may have left the keyboard on the numbers page), then retry fresh
            // keyboard queries across iOS 26.2 Shift-off transitions (`E` -> `e`).
            if ch.isLowercase {
                if !lettersKnown {
                    if !switchKeyboardToLetters(app) {
                        missing.append(s)
                        return KeyboardTypingResult(
                            ok: false,
                            typedCount: typed,
                            missingChars: missing,
                            failedKey: s,
                            failedKeyFrame: "none",
                            failedReason: "layout_switch_to_letters_failed",
                            failedAttempts: 3
                        )
                    }
                    lettersKnown = true
                }
                var lowerRes = tapVerifiedKeyboardKeyAny(
                    app: app,
                    labels: [s, s.uppercased()],
                    kinds: [.key, .button],
                    maxAttempts: 6,
                    verifyStable: true
                )
                if !lowerRes.ok {
                    lettersKnown = false
                    if switchKeyboardToLetters(app) {
                        lettersKnown = true
                        lowerRes = tapVerifiedKeyboardKeyAny(
                            app: app,
                            labels: [s, s.uppercased()],
                            kinds: [.key, .button],
                            maxAttempts: 6,
                            verifyStable: true
                        )
                    }
                }
                if lowerRes.ok {
                    typed += 1
                    usleep(70_000)
                    continue
                }
                missing.append(s)
                return KeyboardTypingResult(
                    ok: false,
                    typedCount: typed,
                    missingChars: missing,
                    failedKey: s,
                    failedKeyFrame: lowerRes.frameDescription,
                    failedReason: lowerRes.reason,
                    failedAttempts: lowerRes.attempts
                )
            }

            // 2) Uppercase letters: ensure letters layout, tap shift if needed, always re-query fresh key.
            if ch.isUppercase {
                if !switchKeyboardToLetters(app) {
                    missing.append(s)
                    return KeyboardTypingResult(
                        ok: false,
                        typedCount: typed,
                        missingChars: missing,
                        failedKey: s,
                        failedKeyFrame: "none",
                        failedReason: "layout_switch_to_letters_failed",
                        failedAttempts: 3
                    )
                }
                var upperRes = KeyTapAttemptResult(
                    ok: false,
                    keyLabel: s,
                    frameDescription: "missing",
                    reason: "key_not_found",
                    attempts: 0
                )
                let kbNow = app.keyboards.firstMatch
                if kbNow.exists && kbNow.keys[s].exists {
                    upperRes = tapVerifiedKeyboardKey(
                        app: app,
                        kind: .key,
                        label: s,
                        maxAttempts: 6,
                        verifyStable: true
                    )
                } else {
                    let shiftRes = tapVerifiedKeyboardKeyAny(
                        app: app,
                        labels: ["shift"],
                        kinds: [.button, .key],
                        maxAttempts: 4,
                        verifyStable: true
                    )
                    if shiftRes.ok {
                        usleep(160_000)
                    } else {
                        upperRes = shiftRes
                    }
                    if shiftRes.ok {
                        let shiftedUpper = tapVerifiedKeyboardKey(
                            app: app,
                            kind: .key,
                            label: s,
                            maxAttempts: 6,
                            verifyStable: true
                        )
                        if shiftedUpper.ok {
                            upperRes = shiftedUpper
                        } else {
                            let lowerAfter = tapVerifiedKeyboardKey(
                                app: app,
                                kind: .key,
                                label: s.lowercased(),
                                maxAttempts: 3,
                                verifyStable: true
                            )
                            upperRes = lowerAfter.ok ? lowerAfter : shiftedUpper
                        }
                    }
                }
                if upperRes.ok {
                    typed += 1
                    // Give iOS 26.2 auto-unshift animation room before next lowercase key.
                    usleep(120_000)
                    continue
                }
                missing.append(s)
                return KeyboardTypingResult(
                    ok: false,
                    typedCount: typed,
                    missingChars: missing,
                    failedKey: upperRes.keyLabel,
                    failedKeyFrame: upperRes.frameDescription,
                    failedReason: upperRes.reason,
                    failedAttempts: upperRes.attempts
                )
            }

            // 3) Direct match on the current page for digits/symbols.
            lettersKnown = false
            let directRes = tapVerifiedKeyboardKeyAny(
                app: app,
                labels: [s],
                kinds: [.key, .button],
                maxAttempts: 2,
                verifyStable: true
            )
            if directRes.ok {
                typed += 1
                usleep(70_000)
                continue
            }

            // 4) Digits and primary symbols on the numbers page.
            // Stay on the numbers page for consecutive digits/punctuation (e.g. `127.0.0.1/`);
            // branches 1/2 switch back to letters once when the next letter is needed.
            if !switchKeyboardToNumbers(app) {
                missing.append(s)
                return KeyboardTypingResult(
                    ok: false,
                    typedCount: typed,
                    missingChars: missing,
                    failedKey: s,
                    failedKeyFrame: "none",
                    failedReason: "layout_switch_to_numbers_failed",
                    failedAttempts: 3
                )
            }
            let numRes = tapVerifiedKeyboardKeyAny(
                app: app,
                labels: [s],
                kinds: [.key, .button],
                maxAttempts: 4,
                verifyStable: true
            )
            if numRes.ok {
                typed += 1
                usleep(70_000)
                continue
            }

            // 5) Secondary symbols page (#+=).
            let moreRes = tapVerifiedKeyboardKeyAny(
                app: app,
                labels: ["#+=", "symbols"],
                kinds: [.key, .button],
                maxAttempts: 3,
                verifyStable: true
            )
            if moreRes.ok {
                usleep(180_000)
                let symRes = tapVerifiedKeyboardKeyAny(
                    app: app,
                    labels: [s],
                    kinds: [.key, .button],
                    maxAttempts: 4,
                    verifyStable: true
                )
                if symRes.ok {
                    typed += 1
                    usleep(70_000)
                    continue
                }
                missing.append(s)
                return KeyboardTypingResult(
                    ok: false,
                    typedCount: typed,
                    missingChars: missing,
                    failedKey: symRes.keyLabel,
                    failedKeyFrame: symRes.frameDescription,
                    failedReason: symRes.reason,
                    failedAttempts: symRes.attempts
                )
            }

            missing.append(s)
            return KeyboardTypingResult(
                ok: false,
                typedCount: typed,
                missingChars: missing,
                failedKey: s,
                failedKeyFrame: numRes.frameDescription,
                failedReason: numRes.reason,
                failedAttempts: numRes.attempts
            )
        }
        return KeyboardTypingResult(
            ok: missing.isEmpty && typed == text.count,
            typedCount: typed,
            missingChars: missing,
            failedKey: "",
            failedKeyFrame: "",
            failedReason: "",
            failedAttempts: 0
        )
    }

    /// Hides the software keyboard via its return/done key when present.
    private func dismissKeyboard(_ app: XCUIApplication) -> Bool {
        if app.keyboards.count == 0 { return true }
        _ = tapKeyboardKey(app, labels: [
            "done", "Done", "完成", "return", "Return", "确定",
            "go", "Go", "search", "Search", "send", "Send", "换行",
        ])
        usleep(650_000)
        return app.keyboards.count == 0
    }

    // MARK: - Playback time helpers

    private func orderedTimeLabels(_ app: XCUIApplication) -> [String] {
        guard let nodes = snapshotDescendants(app, matching: .staticText) else {
            return []
        }
        let regex = try! NSRegularExpression(pattern: #"\d{1,2}:\d{2}"#)
        var out: [String] = []
        for node in nodes {
            let label = node.label
            let range = NSRange(label.startIndex..., in: label)
            for match in regex.matches(in: label, range: range) {
                if let r = Range(match.range, in: label) {
                    let s = String(label[r])
                    if out.last == nil || out.last! != s {
                        out.append(s)
                    }
                }
            }
        }
        return out
    }

    private func timeStringToSeconds(_ s: String) -> Int? {
        let parts = s.split(separator: ":")
        guard parts.count == 2, let m = Int(parts[0]), let sec = Int(parts[1]) else { return nil }
        return m * 60 + sec
    }

    /// Reads (position, duration) from the ordered time labels. The duration
    /// label is identified by the known episode duration so it can never be
    /// mistaked as position.
    private func readTimes(
        _ app: XCUIApplication,
        expectedDurationSec: Int
    ) -> (pos: Int?, dur: Int?, raw: [String]) {
        let labels = orderedTimeLabels(app)
        let secs = labels.compactMap(timeStringToSeconds)
        if secs.isEmpty { return (nil, nil, labels) }
        if secs.count == 1 { return (secs[0], expectedDurationSec, labels) }
        var durIdx = secs.count - 1
        var i = 0
        while i < secs.count {
            if abs(secs[i] - expectedDurationSec) <= 1 {
                durIdx = i
                break
            }
            i += 1
        }
        var posIdx = 0
        if durIdx == 0 && secs.count > 1 { posIdx = 1 }
        return (secs[posIdx], secs[durIdx], labels)
    }

    private func readPosition(_ app: XCUIApplication, expectedDurationSec: Int) -> Int? {
        return readTimes(app, expectedDurationSec: expectedDurationSec).pos
    }

    /// True when the position label advances over the wait window.
    private func isAdvancing(
        _ app: XCUIApplication,
        expectedDurationSec: Int,
        ticks: Int = 3
    ) -> (advancing: Bool, before: Int?, after: Int?) {
        let a = readPosition(app, expectedDurationSec: expectedDurationSec)
        for _ in 0..<ticks { usleep(500_000) }
        let b = readPosition(app, expectedDurationSec: expectedDurationSec)
        if let a = a, let b = b {
            return (b > a, a, b)
        }
        return (false, a, b)
    }

    private func positionInWindow(
        _ app: XCUIApplication,
        expectedDurationSec: Int,
        first: Int,
        last: Int,
        attempts: Int
    ) -> Bool {
        revealPlayerControls(app)
        for i in 0..<attempts {
            if let p = readPosition(app, expectedDurationSec: expectedDurationSec) {
                if p >= first && p <= last {
                    return true
                }
            } else if i % 5 == 0 {
                revealPlayerControls(app)
            }
            usleep(200_000)
        }
        return false
    }

    /// Single-taps the phone portrait video stage to reveal auto-hidden controls
    /// without toggling playback (double tap toggles playback on non-desktop).
    private func revealPlayerControls(_ app: XCUIApplication) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.19)).tap()
        usleep(300_000)
    }

    private func waitForExactButton(
        _ app: XCUIApplication,
        label: String,
        timeout: Double = 2.0
    ) -> XCUIElement? {
        let pred = NSPredicate(format: "label == %@", label)
        let btn = app.buttons.matching(pred).firstMatch
        if btn.waitForExistence(timeout: timeout) && btn.isHittable {
            return btn
        }
        return nil
    }

    private func pauseIfAdvancing(
        _ app: XCUIApplication,
        expectedDurationSec: Int,
        ticks: Int = 3
    ) -> (paused: Bool, method: String) {
        revealPlayerControls(app)
        guard isAdvancing(app, expectedDurationSec: expectedDurationSec, ticks: ticks).advancing else {
            return (true, "already_paused")
        }
        revealPlayerControls(app)
        guard let pauseBtn = waitForExactButton(app, label: "暂停", timeout: 2.0) else {
            return (false, "pause_button_missing")
        }
        pauseBtn.tap()
        usleep(1_200_000)
        return (true, "pause_button_label")
    }

    private func ensurePlaying(
        _ app: XCUIApplication,
        expectedDurationSec: Int
    ) -> (playing: Bool, method: String, before: Int?, after: Int?) {
        revealPlayerControls(app)
        let initial = isAdvancing(app, expectedDurationSec: expectedDurationSec)
        if initial.advancing {
            return (true, "already_playing", initial.before, initial.after)
        }
        // Phone portrait: reveal controls and tap the verified `播放` button label.
        revealPlayerControls(app)
        guard let playBtn = waitForExactButton(app, label: "播放", timeout: 2.0) else {
            return (false, "play_button_missing", initial.before, initial.after)
        }
        playBtn.tap()
        usleep(2_000_000)
        revealPlayerControls(app)
        let after = isAdvancing(app, expectedDurationSec: expectedDurationSec)
        return (after.advancing, "play_button_label", after.before, after.after)
    }

    // MARK: - Step 1: software keyboard positive control

    func test01PositiveControlKeyboard() {
        let settingsExpected = "abc"
        let libraryExpected = "ab"
        var result: [String: Any] = [
            "step": "01_positive_control_keyboard",
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "settings_search_found": false,
            "settings_keyboard_visible": false,
            "settings_keyboards_count": 0,
            "settings_real_key_tap_ok": false,
            "settings_expected_value": settingsExpected,
            "settings_typed_value": "",
            "settings_field_value_ok": false,
            "settings_ok": false,
            "echo_library_search_found": false,
            "echo_library_keyboard_visible": false,
            "echo_library_keyboards_count": 0,
            "echo_library_real_key_tap_ok": false,
            "echo_library_expected_value": libraryExpected,
            "echo_library_typed_value": "",
            "echo_library_field_value_ok": false,
            "echo_library_ok": false,
        ]

        // 1a. Native iOS Settings search bar positive control.
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        beginStepEvidence(
            app: settings,
            jsonName: "step_01_positive_control.json",
            shotName: "01_positive_control_failure.png",
            hierarchyName: "g1_positive_control_failure_hierarchy.txt",
            initialResult: result
        )
        settings.launch()
        sleep(2)
        // iOS 26 places the floating Search pill at the bottom; pick the bottom-most
        // hittable SearchField rather than swiping down or hitting the "Search" row.
        func pickActiveSearchField(_ app: XCUIApplication) -> XCUIElement {
            if let nodes = snapshotDescendants(app, matching: .searchField) {
                let valid = nodes.filter { isValidRect($0.frame) && $0.isEnabled }
                if let bottom = valid.max(by: { $0.frame.minY < $1.frame.minY }) {
                    if !bottom.label.isEmpty {
                        let pred = NSPredicate(format: "label == %@", bottom.label)
                        let matched = app.searchFields.matching(pred).firstMatch
                        if matched.exists { return matched }
                    }
                    if !bottom.identifier.isEmpty {
                        let pred = NSPredicate(format: "identifier == %@", bottom.identifier)
                        let matched = app.searchFields.matching(pred).firstMatch
                        if matched.exists { return matched }
                    }
                }
            }
            return app.searchFields.firstMatch
        }
        let searchField = pickActiveSearchField(settings)
        if searchField.waitForExistence(timeout: 4.0) {
            result["settings_search_found"] = true
            result["settings_search_frame"] = "\(searchField.frame)"
            searchField.tap()
            sleep(2)
            var kbCount = settings.keyboards.count
            if kbCount == 0 {
                // Retry once via center coordinate tap for iOS 26 floating pill.
                searchField.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                sleep(2)
                kbCount = settings.keyboards.count
            }
            let kbVisible = kbCount > 0
            result["settings_keyboard_visible"] = kbVisible
            result["settings_keyboards_count"] = kbCount
            saveScreenshot("01_positive_control_settings_kb.png")
            if kbVisible {
                let res = tapKeysViaSoftwareKeyboard(app: settings, text: settingsExpected)
                result["settings_real_key_tap_ok"] = res.ok
                result["settings_typed_count"] = res.typedCount
                result["settings_missing_chars"] = res.missingChars
                if !res.ok {
                    result["settings_failed_key"] = res.failedKey
                    result["settings_failed_key_frame"] = res.failedKeyFrame
                    result["settings_failed_reason"] = res.failedReason
                    result["settings_failed_attempts"] = res.failedAttempts
                }
                usleep(500_000)
                let liveSearch = pickActiveSearchField(settings)
                if liveSearch.exists, let v = liveSearch.value as? String {
                    result["settings_typed_value"] = v
                }
                saveScreenshot("01a_positive_control_settings_typed.png")
                _ = dismissKeyboard(settings)
            }
        } else {
            saveScreenshot("01_positive_control_settings_no_search.png")
        }
        writeText(settings.debugDescription, name: "g1_settings_hierarchy.txt")
        settings.terminate()

        // Always persist partial positive-control results before touching Flutter.
        updateStepEvidence(result)
        writeJSON(result, name: "step_01_positive_control.json")

        // 1b. Non-modal TextField inside EchoApp itself (Library search box).
        let app = XCUIApplication(bundleIdentifier: echoBundleId)
        updateStepEvidence(result, app: app)
        app.launch()
        sleep(3)
        dismissOnboardingIfNeeded(app)
        sleep(2)
        var libSearch = findTextField(app, labelContains: "搜索")
        if !libSearch.exists {
            libSearch = app.textFields.firstMatch
        }
        if libSearch.waitForExistence(timeout: 6.0) {
            result["echo_library_search_found"] = true
            result["echo_library_search_frame"] = "\(libSearch.frame)"
            libSearch.tap()
            sleep(2)
            let libKbCount = app.keyboards.count
            let kbVisible = libKbCount > 0
            result["echo_library_keyboard_visible"] = kbVisible
            result["echo_library_keyboards_count"] = libKbCount
            saveScreenshot("01b_positive_control_library_search_kb.png")
            if kbVisible {
                let res = tapKeysViaSoftwareKeyboard(app: app, text: libraryExpected)
                result["echo_library_real_key_tap_ok"] = res.ok
                result["echo_library_typed_count"] = res.typedCount
                result["echo_library_missing_chars"] = res.missingChars
                if !res.ok {
                    result["echo_library_failed_key"] = res.failedKey
                    result["echo_library_failed_key_frame"] = res.failedKeyFrame
                    result["echo_library_failed_reason"] = res.failedReason
                    result["echo_library_failed_attempts"] = res.failedAttempts
                }
                usleep(500_000)
                // Capture typed screenshot BEFORE inspecting element value to avoid
                // XCTest Automation type mismatch crashes on Flutter TextInputSemanticsObject.
                saveScreenshot("01c_positive_control_library_search_typed.png")
                let matchingTf = app.textFields.matching(
                    NSPredicate(format: "label CONTAINS[c] %@ OR placeholderValue CONTAINS[c] %@", "搜索", "搜索")
                )
                if matchingTf.count > 0, let v = matchingTf.firstMatch.value as? String {
                    result["echo_library_typed_value"] = v
                } else if app.textFields.firstMatch.exists, let v = app.textFields.firstMatch.value as? String {
                    result["echo_library_typed_value"] = v
                } else {
                    result["echo_library_typed_value"] = "<skipped_text_input_semantics_mismatch>"
                }
                _ = dismissKeyboard(app)
            }
        } else {
            saveScreenshot("01b_positive_control_library_no_search.png")
        }
        writeText(app.debugDescription, name: "g1_positive_control_hierarchy.txt")

        // Honest fail-closed positive control: every field expected to receive typed text
        // must have a visible keyboard (count > 0), real key taps ok, and a non-empty,
        // non-placeholder value equal to the typed string.
        let settingsTyped = (result["settings_typed_value"] as? String) ?? ""
        let settingsIsPlaceholder = settingsTyped.isEmpty ||
            settingsTyped.caseInsensitiveCompare("Search") == .orderedSame ||
            settingsTyped == "搜索"
        // Apple Settings SearchField auto-capitalizes the first character ("abc" -> "Abc").
        // Match exact characters case-insensitively while still rejecting placeholder/empty/truncated values.
        let settingsFieldValueOk = !settingsIsPlaceholder &&
            settingsTyped.caseInsensitiveCompare(settingsExpected) == .orderedSame
        let settingsOk = (result["settings_keyboard_visible"] as? Bool == true) &&
            ((result["settings_keyboards_count"] as? Int ?? 0) > 0) &&
            (result["settings_real_key_tap_ok"] as? Bool == true) &&
            settingsFieldValueOk

        let libTyped = (result["echo_library_typed_value"] as? String) ?? ""
        let libIsPlaceholder = libTyped.isEmpty ||
            libTyped == "搜索" ||
            libTyped.caseInsensitiveCompare("Search") == .orderedSame ||
            libTyped.hasPrefix("<skipped_")
        let libFieldValueOk = !libIsPlaceholder && libTyped == libraryExpected
        let libraryOk = (result["echo_library_keyboard_visible"] as? Bool == true) &&
            ((result["echo_library_keyboards_count"] as? Int ?? 0) > 0) &&
            (result["echo_library_real_key_tap_ok"] as? Bool == true) &&
            libFieldValueOk

        result["settings_field_value_ok"] = settingsFieldValueOk
        result["settings_ok"] = settingsOk
        result["echo_library_field_value_ok"] = libFieldValueOk
        result["echo_library_ok"] = libraryOk

        let passed = settingsOk && libraryOk
        result["status"] = passed ? "PASS" : "FAIL"
        if !passed {
            var reasons: [String] = []
            if !settingsOk {
                reasons.append("settings_failed(value=\(settingsTyped))")
            }
            if !libraryOk {
                reasons.append("echo_library_failed(value=\(libTyped))")
            }
            result["reason"] = reasons.joined(separator: ";")
        }
        finalizeStepEvidence(result, name: "step_01_positive_control.json")
    }

    // MARK: - Step 2: real SMB connection modal keyboard & real key typing

    func test02SmbModalKeyboardAndSave() {
        let connName = env("REHEARSAL_CONN_NAME", default: "RehearsalSMB")
        let smbUrl = env("REHEARSAL_SMB_URL", default: "smb://127.0.0.1/echo")
        let smbUrlSufffix = env("REHEARSAL_SMB_URL_SUFFIX", default: "127.0.0.1/echo")
        let smbUser = env("REHEARSAL_SMB_USER", default: "echouser")
        let smbPass = env("REHEARSAL_SMB_PASS", default: "echopass")

        let app = XCUIApplication(bundleIdentifier: echoBundleId)
        app.launch()
        sleep(3)
        dismissOnboardingIfNeeded(app)
        sleep(1)

        var result: [String: Any] = [
            "step": "02_g2_smb_modal_keyboard_and_save",
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "smb_url": smbUrl,
            "keyboard_visible_on_name": false,
            "real_key_typing_ok": false,
            "typed_name_ok": false,
            "typed_url_ok": false,
            "typed_user_ok": false,
            "typed_pass_ok": false,
            "test_connection_ok": false,
            "saved_connection_ok": false,
        ]
        beginStepEvidence(
            app: app,
            jsonName: "step_02_g2_smb_modal.json",
            shotName: "03e_smb_modal_key_tap_failed.png",
            hierarchyName: "g2_key_tap_failed_hierarchy.txt",
            initialResult: result
        )

        func failStep02Typing(field: String, res: KeyboardTypingResult) {
            result["status"] = "FAIL"
            result["reason"] = "key_tap_failed:\(field):\(res.failedKey):\(res.failedReason)"
            result["failed_field"] = field
            result["failed_key"] = res.failedKey
            result["failed_key_frame"] = res.failedKeyFrame
            result["failed_key_reason"] = res.failedReason
            result["failed_key_attempts"] = res.failedAttempts
            saveScreenshot("03e_smb_modal_key_tap_failed.png")
            writeText(app.debugDescription, name: "g2_key_tap_failed_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_02_g2_smb_modal.json")
        }

        // Navigate to 导入 -> SMB -> 添加连接
        let importTab = findElement(app, labelContains: "导入")
        if importTab.waitForExistence(timeout: 8.0) && importTab.isHittable {
            importTab.tap()
            sleep(1)
        }
        saveScreenshot("02a_import_tab.png")

        let smbCard = findElement(app, labelContains: "SMB")
        guard smbCard.waitForExistence(timeout: 8.0) else {
            result["status"] = "FAIL"
            result["reason"] = "smb_card_not_found"
            saveScreenshot("02b_smb_card_missing.png")
            writeText(app.debugDescription, name: "g2_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_02_g2_smb_modal.json")
            return
        }
        if smbCard.isHittable { smbCard.tap() }
        sleep(1)

        let addBtn = findElement(app, labelContains: "添加连接")
        guard addBtn.waitForExistence(timeout: 8.0) else {
            result["status"] = "FAIL"
            result["reason"] = "add_connection_button_not_found"
            saveScreenshot("02c_add_connection_missing.png")
            writeText(app.debugDescription, name: "g2_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_02_g2_smb_modal.json")
            return
        }
        if addBtn.isHittable { addBtn.tap() }
        sleep(1)
        saveScreenshot("02_smb_modal_opened.png")

        let nameField = findTextField(app, labelContains: "连接名称")
        guard nameField.waitForExistence(timeout: 8.0) else {
            result["status"] = "FAIL"
            result["reason"] = "name_textfield_not_found"
            saveScreenshot("02d_name_textfield_missing.png")
            writeText(app.debugDescription, name: "g2_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_02_g2_smb_modal.json")
            return
        }
        nameField.tap()
        usleep(400_000)
        saveScreenshot("03a_smb_modal_after_tap_04s.png")
        sleep(3)
        saveScreenshot("03_smb_modal_after_tap_name.png")
        writeText(app.debugDescription, name: "g2_hierarchy.txt")

        let kbCount = app.keyboards.count
        let kbVisible = kbCount > 0
        result["keyboard_visible_on_name"] = kbVisible
        result["keyboards_count"] = kbCount
        updateStepEvidence(result)
        if !kbVisible {
            result["status"] = "FAIL"
            result["reason"] = "software_keyboard_not_visible_on_smb_modal_name_field"
            saveScreenshot("03_smb_modal_no_keyboard.png")
            finalizeStepEvidence(result, name: "step_02_g2_smb_modal.json")
            return
        }

        // Real software-keyboard typing into all 4 fields. Stop and persist
        // evidence immediately if any real key tap fails after bounded retries.
        let rName = tapKeysViaSoftwareKeyboard(app: app, text: connName)
        result["typed_name_ok"] = rName.ok
        result["typed_name_count"] = rName.typedCount
        result["typed_name_missing"] = rName.missingChars
        updateStepEvidence(result)
        if !rName.ok {
            failStep02Typing(field: "name", res: rName)
            return
        }
        usleep(400_000)
        saveScreenshot("03b_smb_modal_after_name.png")

        let urlField = findTextField(app, labelContains: "服务器地址")
        var urlOk = false
        var urlMissing: [String] = ["URL_FIELD_NOT_FOUND"]
        if urlField.waitForExistence(timeout: 4.0) {
            // Tap far right of the field to put the device cursor at the end of
            // the prefilled `smb://`, then append host/path via real keys.
            urlField.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
            usleep(900_000)
            let current = (urlField.value as? String) ?? ""
            result["url_value_after_focus"] = current
            if current == smbUrl {
                urlOk = true
                urlMissing = []
            } else if current.hasPrefix("smb://") {
                let rUrl = tapKeysViaSoftwareKeyboard(app: app, text: smbUrlSufffix)
                urlOk = rUrl.ok
                urlMissing = rUrl.missingChars
                result["url_typed_sufffix_count"] = rUrl.typedCount
                result["typed_url_ok"] = urlOk
                result["typed_url_missing"] = urlMissing
                updateStepEvidence(result)
                if !rUrl.ok {
                    failStep02Typing(field: "url", res: rUrl)
                    return
                }
            } else {
                let rUrl = tapKeysViaSoftwareKeyboard(app: app, text: smbUrl, clearCount: 40)
                urlOk = rUrl.ok
                urlMissing = rUrl.missingChars
                result["url_typed_full_count"] = rUrl.typedCount
                result["typed_url_ok"] = urlOk
                result["typed_url_missing"] = urlMissing
                updateStepEvidence(result)
                if !rUrl.ok {
                    failStep02Typing(field: "url", res: rUrl)
                    return
                }
            }
            result["url_field_value"] = (urlField.value as? String) ?? ""
        }
        result["typed_url_ok"] = urlOk
        result["typed_url_missing"] = urlMissing
        updateStepEvidence(result)

        let userField = findTextField(app, labelContains: "用户名")
        var userOk = false
        var userMissing: [String] = ["USER_FIELD_NOT_FOUND"]
        if userField.waitForExistence(timeout: 4.0) {
            userField.tap()
            usleep(900_000)
            let rUser = tapKeysViaSoftwareKeyboard(app: app, text: smbUser)
            userOk = rUser.ok
            userMissing = rUser.missingChars
            result["typed_user_ok"] = userOk
            result["typed_user_missing"] = userMissing
            updateStepEvidence(result)
            if !rUser.ok {
                failStep02Typing(field: "user", res: rUser)
                return
            }
        }
        result["typed_user_ok"] = userOk
        result["typed_user_missing"] = userMissing
        updateStepEvidence(result)

        let passField = findTextField(app, labelContains: "密码")
        var passOk = false
        var passMissing: [String] = ["PASS_FIELD_NOT_FOUND"]
        if passField.waitForExistence(timeout: 4.0) {
            passField.tap()
            usleep(900_000)
            let rPass = tapKeysViaSoftwareKeyboard(app: app, text: smbPass)
            passOk = rPass.ok
            passMissing = rPass.missingChars
            result["typed_pass_ok"] = passOk
            result["typed_pass_missing"] = passMissing
            updateStepEvidence(result)
            if !rPass.ok {
                failStep02Typing(field: "pass", res: rPass)
                return
            }
        }
        result["typed_pass_ok"] = passOk
        result["typed_pass_missing"] = passMissing
        saveScreenshot("03c_smb_modal_after_all_typing.png")

        let allTyped = rName.ok && urlOk && userOk && passOk
        result["real_key_typing_ok"] = allTyped

        let kbHidden = dismissKeyboard(app)
        result["keyboard_dismissed_ok"] = kbHidden
        usleep(600_000)
        saveScreenshot("03d_smb_modal_keyboard_dismissed.png")

        let testBtn = findElement(app, labelContains: "测试连接")
        if testBtn.waitForExistence(timeout: 4.0) && testBtn.isHittable {
            testBtn.tap()
            let okBadge = findElement(app, labelContains: "连接成功")
            let testOk = okBadge.waitForExistence(timeout: 25.0)
            result["test_connection_ok"] = testOk
            if !testOk {
                result["test_connection_text"] = findVisibleText(
                    app,
                    containingAny: ["失败", "错误", "无法", "拒绝", "超时", "未找到", "异常", "不能为空"]
                ) ?? ""
            }
            saveScreenshot("04_smb_test_result.png")
        } else {
            saveScreenshot("04_smb_test_button_not_hittable.png")
        }

        let saveBtn = findElement(app, labelContains: "保存连接")
        if saveBtn.waitForExistence(timeout: 4.0) && saveBtn.isHittable {
            saveBtn.tap()
            sleep(2)
            let savedConn = findElement(app, labelContains: connName)
            result["saved_connection_ok"] = savedConn.waitForExistence(timeout: 8.0)
            saveScreenshot("04b_smb_saved_list.png")
        } else {
            saveScreenshot("04b_smb_save_button_missing.png")
        }
        writeText(app.debugDescription, name: "g2_hierarchy_end.txt")

        let passed = kbVisible && allTyped &&
            (result["test_connection_ok"] as? Bool == true) &&
            (result["saved_connection_ok"] as? Bool == true)
        result["status"] = passed ? "PASS" : "FAIL"
        if !passed {
            result["reason"] = "real-keyboard SMB connection flow incomplete"
        }
        finalizeStepEvidence(result, name: "step_02_g2_smb_modal.json")
    }

    // MARK: - Step 3: browse real SMB -> import series -> play -> align -> subtitles -> clip save

    func test03BrowseImportAlignSubtitlesPlay() {
        let clipName = env("REHEARSAL_CLIP_NAME", default: "rehearsalclip")
        let expectedDurationSec = envInt("REHEARSAL_EP_DURATION_SEC", default: 40)

        let app = XCUIApplication(bundleIdentifier: echoBundleId)
        app.launch()
        sleep(3)
        dismissOnboardingIfNeeded(app)
        sleep(1)

        var result: [String: Any] = [
            "step": "03_g3_g4_g5_browse_import_align_play_clip",
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "smb_browsed": false,
            "series_imported": false,
            "player_opened": false,
            "play_started": false,
            "play_start_method": "",
            "auto_align_button_found": false,
            "auto_align_triggered": false,
            "auto_align_done": false,
            "auto_align_toast": "",
            "bilingual_mode_visible": false,
            "clipper_toggle_found": false,
            "clip_save_modal_found": false,
            "clip_modal_keyboard_visible": false,
            "clip_name_typed_ok": false,
            "clip_name_field_value": "",
            "clip_save_attempted": false,
            "clip_save_outcome": "NOT_RUN",
            "clip_save_error": "",
            "clip_save_retry_outcome": "NOT_RUN",
            "clip_cancel_modal_ok": false,
            "returned_to_list": false,
        ]
        beginStepEvidence(
            app: app,
            jsonName: "step_03_g3_g5_pre_kill.json",
            shotName: "10d_g3_failure.png",
            hierarchyName: "g3_failure_hierarchy.txt",
            initialResult: result
        )

        // Import -> SMB -> 浏览目录 -> Series -> RehearsalShow -> 导入为剧集
        let importTab = findElement(app, labelContains: "导入")
        if importTab.waitForExistence(timeout: 8.0) && importTab.isHittable {
            importTab.tap()
            sleep(1)
        }
        let smbCard = findElement(app, labelContains: "SMB")
        if smbCard.waitForExistence(timeout: 8.0) && smbCard.isHittable {
            smbCard.tap()
            sleep(1)
        }
        saveScreenshot("05a_smb_conn_list.png")

        let browseBtn = findElement(app, labelContains: "浏览目录")
        guard browseBtn.waitForExistence(timeout: 8.0) else {
            result["status"] = "FAIL"
            result["reason"] = "browse_directory_button_not_found"
            saveScreenshot("05a_browse_button_missing.png")
            writeText(app.debugDescription, name: "g3_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        if browseBtn.isHittable { browseBtn.tap() }
        sleep(3)
        saveScreenshot("05b_smb_root_dir.png")

        let seriesFolder = findElement(app, labelContains: "Series")
        guard seriesFolder.waitForExistence(timeout: 15.0) else {
            result["status"] = "FAIL"
            result["reason"] = "series_folder_not_found_over_real_smb"
            if let errText = findVisibleText(app, containingAny: ["失败", "错误", "超时", "拒绝", "无法"]) {
                result["smb_error_text"] = errText
            }
            saveScreenshot("05b_smb_root_dir_failed.png")
            writeText(app.debugDescription, name: "g3_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        result["smb_browsed"] = true
        updateStepEvidence(result)
        if seriesFolder.isHittable { seriesFolder.tap() }
        sleep(2)

        let showFolder = findElement(app, labelContains: "RehearsalShow")
        guard showFolder.waitForExistence(timeout: 12.0) else {
            result["status"] = "FAIL"
            result["reason"] = "rehearsal_show_folder_not_found"
            saveScreenshot("05b_rehearsal_show_missing.png")
            writeText(app.debugDescription, name: "g3_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        if showFolder.isHittable { showFolder.tap() }
        sleep(2)
        saveScreenshot("05c_smb_show_dir.png")

        // Bounded wait (30s <= 60s cap) for Ep01.mkv to finish loading over real SMB2
        // before tapping 导入为剧集; otherwise mark NOT_RUN truthfully.
        let ep1InShow = findElement(app, labelContains: "Ep01.mkv")
        guard ep1InShow.waitForExistence(timeout: 30.0) else {
            result["status"] = "NOT_RUN"
            result["reason"] = "smb_show_dir_ep01_load_timeout_30s"
            saveScreenshot("05c_smb_show_dir_timeout.png")
            writeText(app.debugDescription, name: "g3_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        saveScreenshot("05c_smb_show_dir_loaded.png")

        let importFolderBtn = findElement(app, labelContains: "导入为剧集")
        guard importFolderBtn.waitForExistence(timeout: 10.0) else {
            result["status"] = "FAIL"
            result["reason"] = "import_folder_as_series_btn_not_found"
            saveScreenshot("05c_import_folder_btn_missing.png")
            writeText(app.debugDescription, name: "g3_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        if importFolderBtn.isHittable { importFolderBtn.tap() }
        sleep(3)
        saveScreenshot("05d_series_confirm.png")

        // Bounded ~30s wait requiring BOTH:
        //  (1) real `完成导入` Button exists AND is hittable, and
        //  (2) both episodes (Ep01 and Ep02) show `主字幕已匹配`.
        let confirmStart = Date()
        let confirmDeadline = confirmStart.addingTimeInterval(30.0)
        let confirmBtnPred = NSPredicate(format: "label CONTAINS[c] %@", "完成导入")
        let ep1MatchedPred = NSPredicate(
            format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@",
            "Ep01",
            "主字幕已匹配"
        )
        let ep2MatchedPred = NSPredicate(
            format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@",
            "Ep02",
            "主字幕已匹配"
        )
        var confirmBtnExists = false
        var confirmBtnHittable = false
        var ep1Matched = false
        var ep2Matched = false
        var confirmBtn = app.buttons.matching(confirmBtnPred).firstMatch
        while Date() < confirmDeadline {
            confirmBtn = app.buttons.matching(confirmBtnPred).firstMatch
            confirmBtnExists = confirmBtn.exists
            confirmBtnHittable = confirmBtnExists && confirmBtn.isHittable
            ep1Matched = app.descendants(matching: .any).matching(ep1MatchedPred).firstMatch.exists
            ep2Matched = app.descendants(matching: .any).matching(ep2MatchedPred).firstMatch.exists
            if confirmBtnExists && confirmBtnHittable && ep1Matched && ep2Matched {
                break
            }
            usleep(500_000)
        }
        let confirmElapsed = Date().timeIntervalSince(confirmStart)
        result["confirm_btn_exists"] = confirmBtnExists
        result["confirm_btn_hittable"] = confirmBtnHittable
        result["confirm_ep1_matched"] = ep1Matched
        result["confirm_ep2_matched"] = ep2Matched
        result["confirm_wait_elapsed_sec"] = (confirmElapsed * 100).rounded() / 100
        saveScreenshot("05d_series_confirm.png")
        guard confirmBtnExists && confirmBtnHittable && ep1Matched && ep2Matched else {
            result["status"] = "FAIL"
            if !(confirmBtnExists && confirmBtnHittable) {
                result["reason"] = "confirm_import_series_btn_not_ready_30s"
            } else {
                result["reason"] = "confirm_import_episodes_not_both_matched_30s"
            }
            saveScreenshot("05d_series_confirm_timeout.png")
            writeText(app.debugDescription, name: "g3_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        confirmBtn.tap()
        sleep(5)
        result["series_imported"] = true
        updateStepEvidence(result)
        saveScreenshot("05e_after_confirm_import.png")

        // Switch to 资料库 -> open RehearsalShow -> Ep01 -> 继续学习
        let libTab = findElement(app, labelContains: "资料库")
        if libTab.waitForExistence(timeout: 8.0) && libTab.isHittable {
            libTab.tap()
            sleep(2)
        }
        saveScreenshot("05f_library_after_import.png")

        let showCard = findElement(app, labelContains: "RehearsalShow")
        guard showCard.waitForExistence(timeout: 12.0) else {
            result["status"] = "FAIL"
            result["reason"] = "series_card_not_in_library"
            saveScreenshot("05f_series_card_missing.png")
            writeText(app.debugDescription, name: "g3_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        if showCard.isHittable { showCard.tap() }
        sleep(2)
        saveScreenshot("05g_series_detail.png")

        let ep1Row = findElement(app, labelContains: "Ep01")
        if ep1Row.waitForExistence(timeout: 8.0) && ep1Row.isHittable {
            ep1Row.tap()
            sleep(2)
        }
        _ = tapContaining(app, "继续学习", timeout: 8.0)
        sleep(4)
        guard findElement(app, labelContains: "字幕设置").waitForExistence(timeout: 12.0) else {
            result["status"] = "FAIL"
            result["reason"] = "player_not_opened"
            saveScreenshot("06_player_missing.png")
            writeText(app.debugDescription, name: "g3_player_missing_hierarchy.txt")
            finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
            return
        }
        result["player_opened"] = true
        updateStepEvidence(result)
        sleep(2)
        saveScreenshot("06_player_opened_before_align.png")

        // Ensure real playback (player opens paused on 继续学习: autoPlayOnOpen is false).
        let playRes = ensurePlaying(app, expectedDurationSec: expectedDurationSec)
        result["play_started"] = playRes.playing
        result["play_start_method"] = playRes.method
        result["play_position_before"] = playRes.before ?? -1
        result["play_position_after"] = playRes.after ?? -1

        if playRes.playing {
            // Pre-align (SRTs injected +2400 ms late): 1-line cue at 4.4-7.2 s,
            // 3-line cue at 15.9-19.2 s.
            if positionInWindow(app, expectedDurationSec: expectedDurationSec, first: 4, last: 7, attempts: 100) {
                result["pre_align_1line_captured"] = true
                saveScreenshot("08a_pre_align_1line.png")
            }
            if positionInWindow(app, expectedDurationSec: expectedDurationSec, first: 16, last: 19, attempts: 140) {
                result["pre_align_3line_captured"] = true
                saveScreenshot("09a_pre_align_3line.png")
            }
            // Pause before opening the subtitle sheet so position stays stable.
            let pauseRes = pauseIfAdvancing(app, expectedDurationSec: expectedDurationSec)
            result["paused_before_align_method"] = pauseRes.method
            revealPlayerControls(app)
            result["paused_before_align"] = !isAdvancing(
                app, expectedDurationSec: expectedDurationSec, ticks: 2
            ).advancing
        }

        // 字幕设置 -> 主轨 -> 自动对齐 (sheet opens on the overview rows).
        let subMgrBtn = findElement(app, labelContains: "字幕设置")
        if subMgrBtn.waitForExistence(timeout: 8.0) && subMgrBtn.isHittable {
            subMgrBtn.tap()
            sleep(2)
            saveScreenshot("06b_subtitle_manager_sheet.png")
            let primaryRow = findElement(app, labelContains: "主轨")
            if primaryRow.waitForExistence(timeout: 6.0) && primaryRow.isHittable {
                primaryRow.tap()
                sleep(2)
                saveScreenshot("06c_subtitle_primary_detail.png")
            }
            let alignBtn = findElement(app, labelContains: "自动对齐")
            if alignBtn.waitForExistence(timeout: 6.0) {
                result["auto_align_button_found"] = true
                result["auto_align_button_enabled"] = alignBtn.isEnabled
                if alignBtn.isHittable {
                    alignBtn.tap()
                    result["auto_align_triggered"] = true
                    // Poll for real libmpv PCM16 + Silero VAD + FFT alignment:
                    // aligning button `取消自动对齐` may appear, then the toast.
                    var sawAligning = false
                    var done = false
                    var waited = 0
                    for _ in 0..<225 {
                        let aligning = findElement(app, labelContains: "取消自动对齐").exists
                        if aligning { sawAligning = true }
                        if let t = findVisibleText(
                            app,
                            containingAny: [
                                "已自动对齐", "自动对齐失败", "不足以自动对齐",
                                "不支持自动对齐", "已取消自动对齐",
                            ]
                        ) {
                            result["auto_align_toast"] = t
                            done = true
                            break
                        }
                        if sawAligning && !aligning {
                            done = true
                            break
                        }
                        waited += 400
                        usleep(400_000)
                    }
                    result["auto_align_saw_aligning"] = sawAligning
                    result["auto_align_done"] = done
                    result["auto_align_wait_ms"] = waited
                    usleep(1_500_000)
                    saveScreenshot("07_after_auto_align.png")
                    if let t = findVisibleText(
                        app,
                        containingAny: [
                            "已自动对齐", "自动对齐失败", "不足以自动对齐", "不支持自动对齐",
                        ]
                    ) {
                        result["auto_align_toast"] = t
                    }
                }
            } else {
                result["auto_align_button_found"] = false
            }
            writeText(app.debugDescription, name: "g3_subtitle_sheet_hierarchy.txt")
            // Dismiss the subtitle sheet: Flutter Tooltip+Semantics renders `关闭\n关闭`
            // (and an auto-align toast may simultaneously render `关闭提示\n关闭` at y < 150).
            var sheetCloseTapped = false
            if let buttons = snapshotDescendants(app, matching: .button) {
                let appFrame = app.frame
                for node in buttons {
                    let lbl = node.label.trimmingCharacters(in: .whitespacesAndNewlines)
                    let isClose = lbl == "关闭" || lbl == "关闭\n关闭"
                    let f = node.frame
                    if isClose && !lbl.contains("关闭提示") && isValidRect(f) && f.minY > 150 {
                        let originX = isValidRect(appFrame) ? appFrame.minX : 0
                        let originY = isValidRect(appFrame) ? appFrame.minY : 0
                        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                            .withOffset(CGVector(dx: f.midX - originX, dy: f.midY - originY))
                            .tap()
                        sheetCloseTapped = true
                        break
                    }
                }
            }
            if !sheetCloseTapped, let closeBtn = waitForExactButton(app, label: "关闭", timeout: 2.0) {
                closeBtn.tap()
                sheetCloseTapped = true
            }
            if !sheetCloseTapped {
                // Fallback: tap the `纱罩` scrim above the sheet.
                let scrim = findElement(app, labelContains: "纱罩")
                if scrim.exists && isValidRect(scrim.frame) {
                    let sf = scrim.frame
                    let appFrame = app.frame
                    let originX = isValidRect(appFrame) ? appFrame.minX : 0
                    let originY = isValidRect(appFrame) ? appFrame.minY : 0
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                        .withOffset(CGVector(dx: sf.midX - originX, dy: sf.midY - originY))
                        .tap()
                    sheetCloseTapped = true
                }
            }
            result["subtitle_sheet_close_tapped"] = sheetCloseTapped
            var sheetDismissed = false
            for _ in 0..<10 {
                if !findElement(app, labelContains: "自动对齐").exists &&
                    !findElement(app, labelContains: "主轨字幕").exists {
                    sheetDismissed = true
                    break
                }
                usleep(300_000)
            }
            result["subtitle_sheet_dismissed"] = sheetDismissed
            if sheetDismissed {
                // Wait briefly for the player controls / `字幕流` pill to become hittable again.
                _ = findElement(app, labelContains: "字幕流").waitForExistence(timeout: 4.0)
            }
        }

        let modeText = findElement(app, labelContains: "双语")
        result["bilingual_mode_visible"] = modeText.exists
        if let texts = snapshotDescendants(app, matching: .staticText) {
            let cefrSet: Set<String> = ["A1", "A2", "B1", "B2", "C1", "C2"]
            let foundCefr = texts.compactMap { node -> String? in
                let t = node.label.trimmingCharacters(in: .whitespacesAndNewlines)
                return cefrSet.contains(t) ? t : nil
            }
            result["cefr_badges_visible"] = Array(Set(foundCefr)).sorted()
            result["cefr_badge_visible"] = !foundCefr.isEmpty
            result["cefr_ax_note"] = foundCefr.isEmpty
                ? "XCUITest staticText sees no standalone CEFR badge labels (RichText WidgetSpan); verify visually in 08_player_after_align.png, 08_subtitle_1line.png, 09_subtitle_3line.png."
                : "Detected standalone CEFR labels in AX tree."
        }
        saveScreenshot("08_player_after_align.png")

        // Post-align captures: jump to cues through the real 字幕流 modal.
        // The sheet opens scrolled near the current playback position (often the
        // bottom after auto-align/play), so perform bounded real drags upward
        // (and downward as fallback) to find earlier/later cues without blind taps.
        func jumpToCueAndShoot(_ cueText: String, _ shotName: String) -> Bool {
            let pill = findElement(app, labelContains: "字幕流")
            if pill.waitForExistence(timeout: 5.0) && pill.isHittable {
                pill.tap()
                sleep(2)
                let sheetHeader = findElement(app, labelContains: "同步字幕流")
                _ = sheetHeader.waitForExistence(timeout: 3.0)

                func findHittableRow() -> XCUIElement? {
                    let candidate = findElement(app, labelContains: cueText)
                    if candidate.exists && candidate.isHittable {
                        return candidate
                    }
                    return nil
                }

                // Drag inside the lower-half sheet scroll area (content drags down to reveal earlier cues).
                let scrollStartUp = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
                let scrollEndUp = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
                let scrollStartDown = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88))
                let scrollEndDown = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))

                var scrollAttempts = 0
                var foundRow = findHittableRow()
                if foundRow == nil {
                    // First wait briefly for sheet animation to settle.
                    if findElement(app, labelContains: cueText).waitForExistence(timeout: 2.0) {
                        foundRow = findHittableRow()
                    }
                }
                while foundRow == nil && scrollAttempts < 5 {
                    scrollAttempts += 1
                    scrollStartUp.press(forDuration: 0.05, thenDragTo: scrollEndUp)
                    usleep(600_000)
                    foundRow = findHittableRow()
                }
                var downAttempts = 0
                while foundRow == nil && downAttempts < 3 {
                    downAttempts += 1
                    scrollStartDown.press(forDuration: 0.05, thenDragTo: scrollEndDown)
                    usleep(600_000)
                    foundRow = findHittableRow()
                }

                if let row = foundRow {
                    row.tap()
                    sleep(2)
                    saveScreenshot(shotName)
                    result["\(shotName)_scroll_up_attempts"] = scrollAttempts
                    result["\(shotName)_scroll_down_attempts"] = downAttempts
                    return true
                }
                result["\(shotName)_scroll_up_attempts"] = scrollAttempts
                result["\(shotName)_scroll_down_attempts"] = downAttempts
                saveScreenshot(shotName + ".missing_row.png")
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
                sleep(1)
                return false
            } else {
                saveScreenshot(shotName + ".missing_pill.png")
                return false
            }
        }
        result["subtitle_1line_captured"] = jumpToCueAndShoot("Welcome back to this extraordinary", "08_subtitle_1line.png")
        result["subtitle_3line_captured"] = jumpToCueAndShoot("Every sentence locks cleanly", "09_subtitle_3line.png")

        // Pause playback after cue jumps so position is stable for the clip.
        let postCuePause = pauseIfAdvancing(app, expectedDurationSec: expectedDurationSec, ticks: 2)
        result["paused_after_cue_jumps_method"] = postCuePause.method
        revealPlayerControls(app)
        let preClipTimes = readTimes(app, expectedDurationSec: expectedDurationSec)
        result["visible_time_before_clip"] = preClipTimes.pos ?? -1
        result["visible_duration_before_clip"] = preClipTimes.dur ?? -1
        saveScreenshot("10_player_before_clip.png")

        // ---- Owner addendum: clip save via real UI + real software keyboard ----
        let clipperToggle = findElement(app, labelContains: "打开切片器")
        if clipperToggle.waitForExistence(timeout: 6.0) && clipperToggle.isHittable {
            result["clipper_toggle_found"] = true
            clipperToggle.tap()
            sleep(2)
            saveScreenshot("14_clipper_panel.png")
            let openSaveBtn = findElement(app, labelContains: "保存切片")
            if openSaveBtn.waitForExistence(timeout: 6.0) && openSaveBtn.isHittable {
                openSaveBtn.tap()
                sleep(3)
                saveScreenshot("15_clip_save_modal.png")
                let clipNameField = findTextField(app, labelContains: "片段名称")
                if clipNameField.waitForExistence(timeout: 6.0) {
                    result["clip_save_modal_found"] = true
                    let modalKb = app.keyboards.count > 0
                    result["clip_modal_keyboard_visible"] = modalKb
                    if modalKb {
                        // Clear the prefilled default title with real delete taps.
                        let deleteKey = app.keyboards.firstMatch.keys["delete"].exists
                            ? app.keyboards.firstMatch.keys["delete"]
                            : app.keyboards.firstMatch.keys["Delete"]
                        if deleteKey.exists && deleteKey.isHittable {
                            for _ in 0..<70 {
                                deleteKey.tap()
                                usleep(35_000)
                            }
                        }
                        let afterClear = (clipNameField.value as? String) ?? ""
                        result["clip_name_after_clear"] = afterClear
                        let typed = tapKeysViaSoftwareKeyboard(app: app, text: clipName)
                        result["clip_name_typed_ok"] = typed.ok
                        result["clip_name_missing"] = typed.missingChars
                        if !typed.ok {
                            result["clip_name_failed_key"] = typed.failedKey
                            result["clip_name_failed_key_frame"] = typed.failedKeyFrame
                            result["clip_name_failed_reason"] = typed.failedReason
                            result["clip_name_failed_attempts"] = typed.failedAttempts
                        }
                        usleep(500_000)
                        result["clip_name_field_value"] = (clipNameField.value as? String) ?? ""
                        saveScreenshot("15b_clip_modal_typed.png")
                        _ = dismissKeyboard(app)
                        usleep(700_000)
                        saveScreenshot("15c_clip_modal_keyboard_dismissed.png")

                        result["clip_save_attempted"] = true
                        let saveTapped = tapExactLabel(app, "保存", timeout: 4.0)
                            || tapContaining(app, "保存", timeout: 2.0)
                        result["clip_save_tapped"] = saveTapped
                        var outcome = "timeout"
                        var errText = ""
                        var waitedMs = 0
                        for _ in 0..<200 {
                            let toast = findElement(app, labelContains: "已保存切片")
                            if toast.exists && toast.label.contains(clipName) {
                                outcome = "success"
                                result["clip_save_toast"] = toast.label
                                break
                            }
                            let saving = findElement(app, labelContains: "保存中").exists
                            let modalOpen = clipNameField.exists
                            if !saving && !modalOpen {
                                outcome = "success"
                                break
                            }
                            if !saving && modalOpen {
                                if let e = findVisibleText(
                                    app,
                                    containingAny: [
                                        "保存切片失败", "保存切片超时", "重试",
                                        "切片名称不能为空", "结束时间必须大于开始时间",
                                    ]
                                ) {
                                    outcome = "failure"
                                    errText = e
                                    break
                                }
                                if let e2 = findVisibleText(app, containingAny: ["失败", "超时"]) {
                                    outcome = "failure"
                                    errText = e2
                                    break
                                }
                            }
                            waitedMs += 350
                            usleep(350_000)
                        }
                        result["clip_save_outcome"] = outcome
                        result["clip_save_error"] = errText
                        result["clip_save_wait_ms"] = waitedMs
                        saveScreenshot("16_clip_after_save.png")

                        if outcome == "failure" {
                            // Recovery path: retry once from the still-open modal.
                            if clipNameField.exists && tapExactLabel(app, "保存", timeout: 3.0) {
                                var retryOutcome = "timeout"
                                for _ in 0..<130 {
                                    let toast = findElement(app, labelContains: "已保存切片")
                                    if toast.exists && toast.label.contains(clipName) {
                                        retryOutcome = "success"
                                        break
                                    }
                                    let saving = findElement(app, labelContains: "保存中").exists
                                    let modalOpen = clipNameField.exists
                                    if !saving && !modalOpen {
                                        retryOutcome = "success"
                                        break
                                    }
                                    if !saving && modalOpen {
                                        if findVisibleText(
                                            app,
                                            containingAny: [
                                                "保存切片失败", "保存切片超时", "重试", "失败", "超时",
                                            ]
                                        ) != nil {
                                            retryOutcome = "failure"
                                            break
                                        }
                                    }
                                    usleep(350_000)
                                }
                                result["clip_save_retry_outcome"] = retryOutcome
                                saveScreenshot("16b_clip_after_retry.png")
                            }
                            // Cancel/collapse the still-open modal (cleanup path).
                            if tapExactLabel(app, "取消", timeout: 3.0) {
                                sleep(1)
                                result["clip_modal_cancelled_after_failure"] = !clipNameField.exists
                            }
                        } else if outcome == "success" {
                            // Cancel-path check: reopen the save modal and cancel.
                            sleep(2)
                            let toggleAgain = findElement(app, labelContains: "打开切片器")
                            if toggleAgain.waitForExistence(timeout: 3.0) && toggleAgain.isHittable {
                                toggleAgain.tap()
                                sleep(2)
                            }
                            if tapContaining(app, "保存切片", timeout: 5.0) {
                                sleep(2)
                                let modalField2 = findTextField(app, labelContains: "片段名称")
                                if modalField2.waitForExistence(timeout: 4.0) {
                                    _ = dismissKeyboard(app)
                                    usleep(400_000)
                                    if tapExactLabel(app, "取消", timeout: 3.0) {
                                        usleep(900_000)
                                        result["clip_cancel_modal_ok"] = !modalField2.exists
                                        saveScreenshot("17_clip_cancel_closed.png")
                                    }
                                }
                            }
                        }
                    } else {
                        result["clip_modal_no_keyboard"] = true
                        _ = tapExactLabel(app, "取消", timeout: 2.0)
                    }
                }
            }
            // Collapse the clipper panel if it is still open.
            let stillOpen = findElement(app, labelContains: "保存切片")
            if stillOpen.exists {
                _ = tapExactLabel(app, "取消", timeout: 2.0)
                usleep(700_000)
            }
        }
        saveScreenshot("10b_after_clip_panel_closed.png")

        // Position before leaving the player.
        revealPlayerControls(app)
        let beforeBack = readTimes(app, expectedDurationSec: expectedDurationSec)
        result["visible_time_before_back"] = beforeBack.pos ?? -1
        result["visible_duration_before_back"] = beforeBack.dur ?? -1
        writeText(app.debugDescription, name: "g3_player_hierarchy.txt")

        // Return to list (triggers progress flush).
        let backBtn = findElement(app, labelContains: "返回")
        var backTapped = false
        if backBtn.exists && backBtn.isHittable {
            backBtn.tap()
            backTapped = true
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.08)).tap()
        }
        sleep(2)
        result["back_tapped"] = backTapped
        result["returned_to_list"] = !findElement(app, labelContains: "字幕设置").exists
        saveScreenshot("10c_after_back_to_list.png")

        result["status"] = (result["smb_browsed"] as? Bool == true) &&
            (result["series_imported"] as? Bool == true) &&
            (result["player_opened"] as? Bool == true)
            ? "PASS"
            : "FAIL"
        finalizeStepEvidence(result, name: "step_03_g3_g5_pre_kill.json")
    }

    // MARK: - Step 4: after real kill -> restart -> 继续学习 + clip persistence + flashcard

    func test04VerifyContinueLearningAfterRestart() {
        let expectedDurationSec = envInt("REHEARSAL_EP_DURATION_SEC", default: 40)
        let expectedPosMs = envInt("REHEARSAL_EXPECTED_POS_MS", default: 0)
        let clipName = env("REHEARSAL_CLIP_NAME", default: "rehearsalclip")
        let expectedSec = Double(expectedPosMs) / 1000.0

        let app = XCUIApplication(bundleIdentifier: echoBundleId)
        app.launch()
        // Wait for Flutter's first real frame before capturing the post-restart library shot.
        _ = findElement(app, labelContains: "资料库").waitForExistence(timeout: 15.0)
        sleep(2)
        saveScreenshot("11_after_restart_library.png")

        var result: [String: Any] = [
            "step": "04_g5_after_restart_continue_learning",
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "series_present_after_restart": false,
            "continue_learning_tapped": false,
            "player_reopened": false,
            "expected_pos_ms": expectedPosMs,
            "clip_tab_checked": false,
            "clip_in_series_tab_after_restart": false,
            "flashcard_clip_checked": false,
            "flashcard_clip_visible": false,
            "flashcard_play_tapped": false,
        ]

        let showCard = findElement(app, labelContains: "RehearsalShow")
        guard showCard.waitForExistence(timeout: 12.0) else {
            result["status"] = "FAIL"
            result["reason"] = "series_missing_after_restart"
            writeText(app.debugDescription, name: "g5_after_restart_hierarchy.txt")
            writeJSON(result, name: "step_04_g5_after_restart.json")
            return
        }
        result["series_present_after_restart"] = true
        if showCard.isHittable { showCard.tap() }
        sleep(2)
        saveScreenshot("12_after_restart_series_detail.png")

        // Series detail -> 继续学习 (may route via MediaDetailView first).
        let cta1 = findElement(app, labelContains: "继续学习")
        if cta1.waitForExistence(timeout: 8.0) && cta1.isHittable {
            cta1.tap()
            result["continue_learning_tapped"] = true
            sleep(2)
        }
        let cta2 = findElement(app, labelContains: "继续学习")
        if cta2.waitForExistence(timeout: 3.0) && cta2.isHittable {
            result["routed_via_media_detail_before_player"] = true
            saveScreenshot("12b_after_restart_media_detail.png")
            cta2.tap()
            sleep(4)
        } else {
            result["routed_via_media_detail_before_player"] = false
            sleep(2)
        }

        let reopened = findElement(app, labelContains: "字幕设置").waitForExistence(timeout: 10.0)
        result["player_reopened"] = reopened
        if reopened {
            sleep(4)
            revealPlayerControls(app)
            let t1 = readTimes(app, expectedDurationSec: expectedDurationSec)
            result["visible_times_after_restart"] = t1.raw
            result["resumed_position_sec"] = t1.pos ?? -1
            result["visible_duration_after_restart"] = t1.dur ?? -1
            saveScreenshot("13_after_restart_resumed_player.png")
            if expectedPosMs < 3000 {
                result["resumed_ok"] = false
                result["resumed_reason"] = "no_nonzero_saved_position_in_db"
            } else if let pos = t1.pos {
                let delta = Double(pos) - expectedSec
                result["resumed_delta_sec"] = delta
                result["resumed_ok"] = delta >= -4.0 && delta <= 12.0
            } else {
                result["resumed_ok"] = false
                result["resumed_reason"] = "no_visible_time_label"
            }
            writeText(app.debugDescription, name: "g5_after_restart_player_hierarchy.txt")
            _ = tapContaining(app, "返回", timeout: 5.0)
            sleep(2)
        }

        // Clip still present in series detail "切片 (n)" tab after restart.
        // Returning from player may land on MediaDetailView (still inside SeriesDetail stack);
        // pop until `切片 (` is directly visible, otherwise re-open RehearsalShow from 资料库.
        if !findElement(app, labelContains: "切片 (").waitForExistence(timeout: 2.0) {
            let backBtn2 = findElement(app, labelContains: "返回")
            if backBtn2.exists && backBtn2.isHittable {
                backBtn2.tap()
                sleep(2)
            }
        }
        if !findElement(app, labelContains: "切片 (").exists {
            let libTab = findElement(app, labelContains: "资料库")
            if libTab.exists && libTab.isHittable {
                libTab.tap()
                sleep(2)
            }
            let showCard2 = findElement(app, labelContains: "RehearsalShow")
            if showCard2.waitForExistence(timeout: 8.0) && showCard2.isHittable {
                showCard2.tap()
                sleep(2)
            }
        }
        if findElement(app, labelContains: "切片 (").waitForExistence(timeout: 6.0) {
            result["clip_tab_checked"] = true
            if tapContaining(app, "切片 (", timeout: 6.0) {
                sleep(2)
                let clipRow = findElement(app, labelContains: clipName)
                result["clip_in_series_tab_after_restart"] = clipRow.waitForExistence(timeout: 6.0)
                saveScreenshot("18_clip_tab_after_restart.png")
            }
        }

        // Flashcard category 片段 holds the clip card:
        // Front face displays `连续片段 · 点击翻转看全文` + 60x60 icon-only play control (`Other` in XCTest);
        // Back face (after flip) reveals `clipName` (`rehearsalclip`).
        let fcTab = findElement(app, labelContains: "闪卡")
        if fcTab.waitForExistence(timeout: 8.0) && fcTab.isHittable {
            fcTab.tap()
            sleep(2)
        }
        saveScreenshot("19_flashcards_open.png")
        result["flashcard_clip_flipped"] = false
        if tapContaining(app, "片段", timeout: 6.0) {
            sleep(2)
            result["flashcard_clip_checked"] = true
            saveScreenshot("19a_flashcard_clip_card.png")
            let frontMarker = findElement(app, labelContains: "连续片段")
            let cardFrontVisible = frontMarker.waitForExistence(timeout: 8.0)
            result["flashcard_clip_front_visible"] = cardFrontVisible
            if cardFrontVisible {
                // Locate the 60pt circular icon-only play button across BOTH `.button` and `.other`
                // (verified as `Other {{165.0, 223.0}, {60.0, 60.0}}` in g5_after_restart_hierarchy.txt).
                var tappedPlay = false
                let appFrame = app.frame
                for (kindName, elemType) in [("button", XCUIElement.ElementType.button), ("other", XCUIElement.ElementType.other)] {
                    if tappedPlay { break }
                    guard let nodes = snapshotDescendants(app, matching: elemType) else { continue }
                    for node in nodes {
                        let f = node.frame
                        if isValidRect(f) && node.isEnabled &&
                            f.width >= 48 && f.width <= 74 && f.height >= 48 && f.height <= 74 &&
                            f.minY > 120 && f.maxY < 430 {
                            writeText("kind=\(kindName) label=\(node.label) frame=\(f)", name: "debug_flashcard_play_frame.txt")
                            result["flashcard_play_element_type"] = kindName
                            result["flashcard_play_frame"] = "\(f)"
                            if !node.label.isEmpty && elemType == .button {
                                let matched = app.buttons.matching(NSPredicate(format: "label == %@", node.label)).firstMatch
                                if matched.exists && matched.isHittable {
                                    matched.tap()
                                    tappedPlay = true
                                    break
                                }
                            }
                            let originX = isValidRect(appFrame) ? appFrame.minX : 0
                            let originY = isValidRect(appFrame) ? appFrame.minY : 0
                            app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                                .withOffset(CGVector(dx: f.midX - originX, dy: f.midY - originY))
                                .tap()
                            tappedPlay = true
                            break
                        }
                    }
                }
                result["flashcard_play_tapped"] = tappedPlay
                if tappedPlay {
                    usleep(250_000)
                    saveScreenshot("19b_flashcard_during_play.png")
                    usleep(700_000)
                    saveScreenshot("19c_flashcard_after_play.png")
                }

                // Flip card to verify actual clip title (`clipName`) on the back face.
                let flipTarget = findElement(app, labelContains: "点击翻转看全文")
                let flipElem = flipTarget.exists ? flipTarget : frontMarker
                if flipElem.exists && isValidRect(flipElem.frame) {
                    let ff = flipElem.frame
                    let originX = isValidRect(appFrame) ? appFrame.minX : 0
                    let originY = isValidRect(appFrame) ? appFrame.minY : 0
                    // Tap lower third of the card (below the 60pt play button) to trigger flip.
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                        .withOffset(CGVector(dx: ff.midX - originX, dy: min(ff.maxY - 24, ff.midY + 80) - originY))
                        .tap()
                    sleep(1)
                    let flippedTitle = findElement(app, labelContains: clipName)
                    let foundAfterFlip = flippedTitle.waitForExistence(timeout: 6.0)
                    result["flashcard_clip_flipped"] = true
                    result["flashcard_clip_visible"] = foundAfterFlip
                    saveScreenshot("19d_flashcard_flipped.png")
                }
            } else {
                // Fallback in case the card started already flipped.
                result["flashcard_clip_visible"] = findElement(app, labelContains: clipName).exists
            }
        }

        result["status"] = (reopened &&
            (result["resumed_ok"] as? Bool == true) &&
            (result["clip_in_series_tab_after_restart"] as? Bool == true) &&
            (result["flashcard_clip_visible"] as? Bool == true) &&
            (result["flashcard_play_tapped"] as? Bool == true))
            ? "PASS"
            : "FAIL"
        writeText(app.debugDescription, name: "g5_after_restart_hierarchy.txt")
        writeJSON(result, name: "step_04_g5_after_restart.json")
    }
}
