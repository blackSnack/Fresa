import Foundation
import XCTest

/// Real iOS Simulator software-keyboard XCUITest driver for #357.
///
/// Attaches to the ALREADY-RUNNING Flutter telemetry host via `app.activate()`
/// (NEVER `app.launch()`, which would kill and restart the Flutter host).
/// Waits for the atomic ready handshake (`E357_READY_FILE` + matching
/// `E357_NONCE`) before tapping Start and real visible software-keyboard keys
/// (`space` / `Space` / `espacio`, `delete` / `Delete`).
///
/// NEVER calls `setValue(...)` or `typeText(...)`.
/// Records actual wall-clock `dtMs` between XPC keyboard-frame samples (never
/// assuming `usleep` equals the real sampling period).
/// Strictly fail-closed: `status == "PASS"` ONLY when all assertions pass,
/// exact 11 words confirmed with zero drops, zero recorded `XCTIssue`s, and
/// atomic JSON write succeeds.
final class Issue357KeyboardUITests: XCTestCase {
    private let echoBundleId = "app.echospeak.echoApp"
    private var activeFailureReason: String?

    override func record(_ issue: XCTIssue) {
        if activeFailureReason == nil {
            activeFailureReason = issue.compactDescription
        }
        super.record(issue)
    }

    private var outDir: URL {
        let raw = ProcessInfo.processInfo.environment["E357_OUT_DIR"]
            ?? (NSTemporaryDirectory() + "echo_357_uitest_out")
        let url = URL(fileURLWithPath: raw, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private var expectedNonce: String {
        ProcessInfo.processInfo.environment["E357_NONCE"] ?? "local"
    }

    private func writeJSONAtomically(_ object: Any, name: String) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
            let dest = outDir.appendingPathComponent(name)
            let tmp = outDir.appendingPathComponent(name + ".tmp")
            let data = try JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .sortedKeys]
            )
            try data.write(to: tmp, options: .atomic)
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.moveItem(at: tmp, to: dest)
            return true
        } catch {
            XCTFail("Failed to atomically write \(name): \(error.localizedDescription)")
            return false
        }
    }

    private func saveScreenshot(_ name: String) {
        let file = outDir.appendingPathComponent(name)
        let data = XCUIScreen.main.screenshot().pngRepresentation
        if !data.isEmpty {
            try? data.write(to: file)
        }
    }

    private func waitForReadyHandshake(timeoutSec: Double = 60.0) -> Bool {
        guard let readyPath = ProcessInfo.processInfo.environment["E357_READY_FILE"],
              !readyPath.isEmpty else {
            return true
        }
        let deadline = CFAbsoluteTimeGetCurrent() + timeoutSec
        while CFAbsoluteTimeGetCurrent() < deadline {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: readyPath)),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let status = obj["status"] as? String,
               let nonce = obj["nonce"] as? String,
               status == "READY",
               nonce == expectedNonce {
                return true
            }
            usleep(150_000)
        }
        return false
    }

    private func isValidRect(_ r: CGRect) -> Bool {
        guard !r.isNull, !r.isEmpty, !r.isInfinite else { return false }
        return r.origin.x.isFinite && r.origin.y.isFinite &&
            r.size.width.isFinite && r.size.height.isFinite &&
            r.width > 1 && r.height > 1
    }

    private func sampleKeyboardFrame(
        _ app: XCUIApplication,
        phase: String,
        wordIndex: Int,
        startTime: CFAbsoluteTime,
        prevSampleTime: inout CFAbsoluteTime,
        into samples: inout [[String: Any]]
    ) -> CGRect? {
        let now = CFAbsoluteTimeGetCurrent()
        let tMs = Int(((now - startTime) * 1000.0).rounded())
        let dtMs = Int(((now - prevSampleTime) * 1000.0).rounded())
        prevSampleTime = now

        let kb = app.keyboards.firstMatch
        let exists = kb.exists
        var frameDict: [String: Double]? = nil
        var frame: CGRect? = nil
        if exists, let snap = try? kb.snapshot(), isValidRect(snap.frame) {
            frame = snap.frame
            frameDict = [
                "x": Double(snap.frame.origin.x),
                "y": Double(snap.frame.origin.y),
                "w": Double(snap.frame.size.width),
                "h": Double(snap.frame.size.height),
            ]
        }
        samples.append([
            "tMs": tMs,
            "dtMs": dtMs,
            "phase": phase,
            "wordIndex": wordIndex,
            "kbExists": exists,
            "kbFrame": frameDict as Any,
        ])
        return frame
    }

    private func tapVerifiedKey(
        _ app: XCUIApplication,
        labels: [String],
        kinds: [XCUIElement.ElementType] = [.key, .button],
        maxAttempts: Int = 5
    ) -> (ok: Bool, label: String, reason: String) {
        var lastReason = "key_not_found"
        for attempt in 1...maxAttempts {
            let kb = app.keyboards.firstMatch
            guard kb.exists, let kbSnap = try? kb.snapshot(), isValidRect(kbSnap.frame) else {
                lastReason = "keyboard_not_visible"
                if attempt < maxAttempts { usleep(80_000) }
                continue
            }
            for label in labels {
                for kind in kinds {
                    let el = (kind == .key) ? kb.keys[label] : kb.buttons[label]
                    guard el.exists, let snap = try? el.snapshot(), snap.isEnabled else {
                        continue
                    }
                    let f = snap.frame
                    guard isValidRect(f), f.width >= 8, f.height >= 8 else {
                        lastReason = "invalid_key_frame"
                        continue
                    }
                    let appFrame = app.frame
                    let ox = isValidRect(appFrame) ? appFrame.minX : 0
                    let oy = isValidRect(appFrame) ? appFrame.minY : 0
                    app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                        .withOffset(CGVector(dx: f.midX - ox, dy: f.midY - oy))
                        .tap()
                    return (true, label, "ok")
                }
            }
            if attempt < maxAttempts { usleep(80_000) }
        }
        return (false, labels.first ?? "", lastReason)
    }

    private func waitForKeyboardVisible(_ app: XCUIApplication, timeoutSec: Double = 10.0) -> CGRect? {
        let deadline = CFAbsoluteTimeGetCurrent() + timeoutSec
        while CFAbsoluteTimeGetCurrent() < deadline {
            let kb = app.keyboards.firstMatch
            if kb.exists, let snap = try? kb.snapshot(), isValidRect(snap.frame), snap.frame.height >= 100 {
                return snap.frame
            }
            usleep(100_000)
        }
        return nil
    }

    private func dismissQuickPathIntroIfPresent(_ app: XCUIApplication) {
        let intro = app.otherElements["UIContinuousPathIntroductionView"]
        if intro.exists {
            let btn = intro.buttons["Continue"]
            if btn.exists && btn.isHittable {
                btn.tap()
                usleep(400_000)
            }
        }
    }

    private func targetWords() -> [String] {
        let raw = ProcessInfo.processInfo.environment["E357_WORDS"] ?? ""
        let parsed = raw.split(separator: " ").map(String.init)
        if parsed.count >= 12 {
            return parsed
        }
        return [
            "welcome", "everyone", "to", "the", "daily", "english",
            "listening", "practice", "session", "on", "mobile", "phone",
        ]
    }

    func testRealSoftwareKeyboardSpaceContinuity() {
        activeFailureReason = nil
        let start = CFAbsoluteTimeGetCurrent()
        var prevSampleTime = start
        var samples: [[String: Any]] = []
        var stepResults: [[String: Any]] = []
        var minKbHeight: Double = 99999
        var keyboardDropCount = 0
        var allAssertionsPassed = false
        var wrongCharAndBackspaceOk = false

        defer {
            let finalStatus = (allAssertionsPassed && activeFailureReason == nil) ? "PASS" : "FAIL"
            let wrote = writeJSONAtomically([
                "nonce": expectedNonce,
                "status": finalStatus,
                "failureReason": activeFailureReason as Any,
                "allAssertionsPassed": allAssertionsPassed,
                "wrongCharAndBackspaceOk": wrongCharAndBackspaceOk,
                "confirmedWordSteps": stepResults.count,
                "sampleCount": samples.count,
                "minKbHeight": minKbHeight == 99999 ? 0 : minKbHeight,
                "keyboardDropCount": keyboardDropCount,
                "steps": stepResults,
                "samples": samples,
            ], name: "issue357_kb_trace.json")
            if !wrote {
                activeFailureReason = "trace_json_write_failed"
            }
        }

        guard waitForReadyHandshake(timeoutSec: 60.0) else {
            activeFailureReason = "ready_handshake_timeout"
            XCTFail("Timed out waiting for Flutter telemetry host READY handshake (nonce=\(expectedNonce))")
            return
        }

        // Attach to already-running Flutter telemetry host; NEVER app.launch().
        let app = XCUIApplication(bundleIdentifier: echoBundleId)
        app.activate()

        // Wait for Flutter dictation host's "开始" control (rendered as GestureDetector
        // + Text -> StaticText in iOS XCUITest, NOT Button).
        let startPred = NSPredicate(format: "label == %@ OR identifier == %@", "开始", "dictation_start_btn")
        let startDeadline = CFAbsoluteTimeGetCurrent() + 18.0
        var tappedStart = false
        while CFAbsoluteTimeGetCurrent() < startDeadline {
            let st = app.staticTexts.matching(startPred).firstMatch
            if st.exists && st.isHittable {
                st.tap()
                tappedStart = true
                break
            }
            let btn = app.buttons.matching(startPred).firstMatch
            if btn.exists && btn.isHittable {
                btn.tap()
                tappedStart = true
                break
            }
            let anyEl = app.descendants(matching: .any).matching(startPred).firstMatch
            if anyEl.exists && anyEl.isHittable {
                anyEl.tap()
                tappedStart = true
                break
            }
            usleep(250_000)
        }
        if !tappedStart {
            saveScreenshot("00_no_start_btn.png")
            try? app.debugDescription.write(
                to: outDir.appendingPathComponent("00_no_start_hierarchy.txt"),
                atomically: true,
                encoding: .utf8
            )
            activeFailureReason = "start_button_not_found"
            XCTFail("Could not find hittable '开始' control on dictation entry screen")
            return
        }
        usleep(700_000)

        let field = app.textFields.firstMatch
        if field.waitForExistence(timeout: 10.0) && field.isHittable {
            field.tap()
        }

        guard let baseKb = waitForKeyboardVisible(app, timeoutSec: 10.0) else {
            saveScreenshot("00_no_keyboard.png")
            try? app.debugDescription.write(
                to: outDir.appendingPathComponent("00_no_keyboard_hierarchy.txt"),
                atomically: true,
                encoding: .utf8
            )
            activeFailureReason = "keyboard_not_visible"
            XCTFail("Real iOS software keyboard did not become visible")
            return
        }
        dismissQuickPathIntroIfPresent(app)
        saveScreenshot("01_initial_kb.png")

        let baseHeight = Double(baseKb.height)
        let baseY = Double(baseKb.origin.y)
        let words = targetWords()
        let requiredConfirmations = 11

        // Step A: Wrong-char ('z') + real Delete/Backspace correction on word 0.
        let wrongTap = tapVerifiedKey(app, labels: ["z", "Z"], kinds: [.key])
        guard wrongTap.ok else {
            activeFailureReason = "wrong_char_tap_failed:\(wrongTap.reason)"
            XCTFail("Failed to tap wrong char 'z': \(wrongTap.reason)")
            return
        }
        usleep(120_000)
        let delTap = tapVerifiedKey(app, labels: ["delete", "Delete"], kinds: [.key, .button])
        guard delTap.ok else {
            activeFailureReason = "delete_tap_failed:\(delTap.reason)"
            XCTFail("Failed to tap backspace/delete: \(delTap.reason)")
            return
        }
        if let kf = sampleKeyboardFrame(
            app, phase: "after_backspace", wordIndex: 0,
            startTime: start, prevSampleTime: &prevSampleTime, into: &samples
        ) {
            minKbHeight = min(minKbHeight, Double(kf.height))
            wrongCharAndBackspaceOk = Double(kf.height) >= 100.0
        } else {
            keyboardDropCount += 1
        }
        guard wrongCharAndBackspaceOk else {
            activeFailureReason = "keyboard_dropped_after_backspace"
            XCTFail("Keyboard dropped or missing after wrong-char + backspace")
            return
        }

        // Step B: Type 11 words via real letter keys and confirm each with real Space/espacio.
        for i in 0..<requiredConfirmations {
            let word = words[i]
            for ch in word {
                let s = String(ch)
                let letterTap = tapVerifiedKey(app, labels: [s, s.uppercased()], kinds: [.key, .button])
                guard letterTap.ok else {
                    activeFailureReason = "word_\(i)_char_\(s)_failed:\(letterTap.reason)"
                    XCTFail("Word \(i) ('\(word)') char '\(s)' failed: \(letterTap.reason)")
                    return
                }
                usleep(45_000)
            }

            let stepSampleStart = CFAbsoluteTimeGetCurrent()
            let preFrame = sampleKeyboardFrame(
                app, phase: "pre_space", wordIndex: i,
                startTime: start, prevSampleTime: &prevSampleTime, into: &samples
            )
            let spaceTap = tapVerifiedKey(
                app, labels: ["space", "Space", "espacio", "Espacio"], kinds: [.key]
            )
            guard spaceTap.ok else {
                activeFailureReason = "word_\(i)_space_failed:\(spaceTap.reason)"
                XCTFail("Word \(i) ('\(word)') Space tap failed: \(spaceTap.reason)")
                return
            }

            var wordMinH = Double.greatestFiniteMagnitude
            var wordMaxDeltaY = 0.0
            var wordDrops = 0
            let pollsPerWord = 10
            for poll in 0..<pollsPerWord {
                usleep(20_000)
                if let kf = sampleKeyboardFrame(
                    app, phase: "post_space_\(poll)", wordIndex: i,
                    startTime: start, prevSampleTime: &prevSampleTime, into: &samples
                ) {
                    let h = Double(kf.height)
                    let dy = abs(Double(kf.origin.y) - baseY)
                    wordMinH = min(wordMinH, h)
                    wordMaxDeltaY = max(wordMaxDeltaY, dy)
                    minKbHeight = min(minKbHeight, h)
                    if h < 100.0 {
                        wordDrops += 1
                    }
                } else {
                    wordDrops += 1
                }
            }
            let sampleSpanMs = Int(((CFAbsoluteTimeGetCurrent() - stepSampleStart) * 1000.0).rounded())
            keyboardDropCount += wordDrops
            stepResults.append([
                "wordIndex": i,
                "word": word,
                "preSpaceKbH": preFrame.map { Double($0.height) } ?? 0,
                "minKbH": wordMinH == .greatestFiniteMagnitude ? 0 : wordMinH,
                "maxDeltaY": wordMaxDeltaY,
                "drops": wordDrops,
                "samplePolls": pollsPerWord,
                "sampleSpanMs": sampleSpanMs,
            ])

            if i == 5 {
                saveScreenshot("02_mid_words.png")
            }
            XCTAssertEqual(wordDrops, 0, "Keyboard dropped on word \(i) ('\(word)')")
            XCTAssertLessThan(wordMaxDeltaY, 4.0, "Keyboard Y jumped \(wordMaxDeltaY)pt on word \(i) ('\(word)')")
        }

        saveScreenshot("03_final.png")
        let allStepsClean = stepResults.count == requiredConfirmations &&
            keyboardDropCount == 0 &&
            stepResults.allSatisfy { (($0["drops"] as? Int) ?? 1) == 0 && (($0["maxDeltaY"] as? Double) ?? 999) < 4.0 }
        XCTAssertTrue(
            allStepsClean,
            "Keyboard continuity check failed: steps=\(stepResults.count) drops=\(keyboardDropCount) baseHeight=\(baseHeight)"
        )
        if allStepsClean && activeFailureReason == nil {
            allAssertionsPassed = true
        }
    }
}
