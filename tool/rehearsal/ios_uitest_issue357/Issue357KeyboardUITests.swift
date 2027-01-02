import Foundation
import XCTest

/// Real iOS Simulator software-keyboard XCUITest driver for #357.
///
/// Dual-sentence continuity suite (covers P2 review r5119370524):
///   - Sentence 1 (`ios-kb-s1`, 12 words):
///       wrong char 'z' + delete, then ALL 12 words including the final word
///       'phone' across the 720ms `_scheduleAdvance` hold into Sentence 2.
///   - Sentence 2 (`ios-kb-s2`, 4 words):
///       types ALL 4 words including final word 'today' with real Space taps.
///   - Final Summary:
///       verifies the real keyboard dismisses normally once the session ends.
///
/// NEVER calls `setValue(...)`, `typeText(...)`, or `app.launch()`.
/// Strictly fail-closed on every assertion and atomic JSON write.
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
        sentenceIndex: Int,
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
            "sentenceIndex": sentenceIndex,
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

    private func waitForKeyboardVisible(_ app: XCUIApplication, timeoutSec: Double = 12.0) -> CGRect? {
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

    private func waitForKeyboardHidden(_ app: XCUIApplication, timeoutSec: Double = 8.0) -> Bool {
        let deadline = CFAbsoluteTimeGetCurrent() + timeoutSec
        while CFAbsoluteTimeGetCurrent() < deadline {
            let kb = app.keyboards.firstMatch
            if !kb.exists {
                return true
            }
            if let snap = try? kb.snapshot(), !isValidRect(snap.frame) || snap.frame.height < 50 {
                return true
            }
            usleep(150_000)
        }
        return false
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

    private func typeAndConfirmWord(
        app: XCUIApplication,
        sentenceIndex: Int,
        wordIndex: Int,
        word: String,
        baseY: Double,
        startTime: CFAbsoluteTime,
        prevSampleTime: inout CFAbsoluteTime,
        pollsAfterSpace: Int,
        expectStayVisible: Bool,
        samples: inout [[String: Any]],
        stepResults: inout [[String: Any]],
        minKbHeight: inout Double,
        keyboardDropCount: inout Int
    ) -> Bool {
        for ch in word {
            let s = String(ch)
            let letterTap = tapVerifiedKey(app, labels: [s, s.uppercased()], kinds: [.key, .button])
            guard letterTap.ok else {
                activeFailureReason = "s\(sentenceIndex)_w\(wordIndex)_char_\(s)_failed:\(letterTap.reason)"
                XCTFail("s\(sentenceIndex) w\(wordIndex) ('\(word)') char '\(s)' failed: \(letterTap.reason)")
                return false
            }
            usleep(45_000)
        }

        let stepSampleStart = CFAbsoluteTimeGetCurrent()
        let preFrame = sampleKeyboardFrame(
            app, phase: "pre_space", sentenceIndex: sentenceIndex, wordIndex: wordIndex,
            startTime: startTime, prevSampleTime: &prevSampleTime, into: &samples
        )
        let spaceTap = tapVerifiedKey(
            app, labels: ["space", "Space", "espacio", "Espacio"], kinds: [.key]
        )
        guard spaceTap.ok else {
            activeFailureReason = "s\(sentenceIndex)_w\(wordIndex)_space_failed:\(spaceTap.reason)"
            XCTFail("s\(sentenceIndex) w\(wordIndex) ('\(word)') Space tap failed: \(spaceTap.reason)")
            return false
        }

        var wordMinH = Double.greatestFiniteMagnitude
        var wordMaxDeltaY = 0.0
        var wordDrops = 0
        if expectStayVisible {
            for poll in 0..<pollsAfterSpace {
                usleep(25_000)
                if let kf = sampleKeyboardFrame(
                    app, phase: "post_space_\(poll)", sentenceIndex: sentenceIndex, wordIndex: wordIndex,
                    startTime: startTime, prevSampleTime: &prevSampleTime, into: &samples
                ) {
                    let h = Double(kf.height)
                    let dy = abs(Double(kf.origin.y) - baseY)
                    wordMinH = min(wordMinH, h)
                    wordMaxDeltaY = max(wordMaxDeltaY, dy)
                    minKbHeight = min(minKbHeight, h)
                    if h < 100.0 { wordDrops += 1 }
                } else {
                    wordDrops += 1
                }
            }
            keyboardDropCount += wordDrops
        }
        let sampleSpanMs = Int(((CFAbsoluteTimeGetCurrent() - stepSampleStart) * 1000.0).rounded())
        stepResults.append([
            "sentenceIndex": sentenceIndex,
            "wordIndex": wordIndex,
            "word": word,
            "preSpaceKbH": preFrame.map { Double($0.height) } ?? 0,
            "minKbH": wordMinH == .greatestFiniteMagnitude ? 0 : wordMinH,
            "maxDeltaY": wordMaxDeltaY,
            "drops": wordDrops,
            "samplePolls": expectStayVisible ? pollsAfterSpace : 0,
            "sampleSpanMs": sampleSpanMs,
        ])
        if expectStayVisible {
            XCTAssertEqual(wordDrops, 0, "Keyboard dropped on s\(sentenceIndex) w\(wordIndex) ('\(word)')")
            XCTAssertLessThan(wordMaxDeltaY, 4.0, "Keyboard Y jumped \(wordMaxDeltaY)pt on s\(sentenceIndex) w\(wordIndex)")
        }
        return true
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
        var crossSentenceHoldOk = false
        var finalSummaryKeyboardHidden = false

        let s1Words = [
            "welcome", "everyone", "to", "the", "daily", "english",
            "listening", "practice", "session", "on", "mobile", "phone",
        ]
        let s2Words = ["good", "morning", "everyone", "today"]

        defer {
            let finalStatus = (allAssertionsPassed && activeFailureReason == nil) ? "PASS" : "FAIL"
            _ = writeJSONAtomically([
                "nonce": expectedNonce,
                "status": finalStatus,
                "failureReason": activeFailureReason as Any,
                "allAssertionsPassed": allAssertionsPassed,
                "wrongCharAndBackspaceOk": wrongCharAndBackspaceOk,
                "crossSentenceHoldOk": crossSentenceHoldOk,
                "finalSummaryKeyboardHidden": finalSummaryKeyboardHidden,
                "confirmedWordSteps": stepResults.count,
                "sampleCount": samples.count,
                "minKbHeight": minKbHeight == 99999 ? 0 : minKbHeight,
                "keyboardDropCount": keyboardDropCount,
                "steps": stepResults,
                "samples": samples,
            ], name: "issue357_kb_trace.json")
        }

        guard waitForReadyHandshake(timeoutSec: 60.0) else {
            activeFailureReason = "ready_handshake_timeout"
            XCTFail("Timed out waiting for READY handshake (nonce=\(expectedNonce))")
            return
        }

        let app = XCUIApplication(bundleIdentifier: echoBundleId)
        app.activate()

        let startPred = NSPredicate(format: "label == %@ OR identifier == %@", "开始", "dictation_start_btn")
        let startDeadline = CFAbsoluteTimeGetCurrent() + 10.0
        var tappedStart = false
        while CFAbsoluteTimeGetCurrent() < startDeadline {
            let st = app.staticTexts.matching(startPred).firstMatch
            if st.exists && st.isHittable {
                st.tap(); tappedStart = true; break
            }
            let btn = app.buttons.matching(startPred).firstMatch
            if btn.exists && btn.isHittable {
                btn.tap(); tappedStart = true; break
            }
            usleep(250_000)
        }
        if !tappedStart {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.53)).tap()
        }
        usleep(900_000)

        guard let baseKb = waitForKeyboardVisible(app, timeoutSec: 12.0) else {
            saveScreenshot("00_no_keyboard.png")
            activeFailureReason = "keyboard_not_visible"
            XCTFail("Real iOS software keyboard did not become visible")
            return
        }
        dismissQuickPathIntroIfPresent(app)
        saveScreenshot("01_initial_kb.png")
        let baseY = Double(baseKb.origin.y)

        // Step A: Wrong-char ('z') + real Delete/Backspace correction on s0 w0.
        guard tapVerifiedKey(app, labels: ["z", "Z"], kinds: [.key]).ok else {
            activeFailureReason = "wrong_char_tap_failed"
            XCTFail("Failed to tap wrong char 'z'")
            return
        }
        usleep(120_000)
        guard tapVerifiedKey(app, labels: ["delete", "Delete"], kinds: [.key, .button]).ok else {
            activeFailureReason = "delete_tap_failed"
            XCTFail("Failed to tap delete")
            return
        }
        if let kf = sampleKeyboardFrame(
            app, phase: "after_backspace", sentenceIndex: 0, wordIndex: 0,
            startTime: start, prevSampleTime: &prevSampleTime, into: &samples
        ) {
            minKbHeight = min(minKbHeight, Double(kf.height))
            wrongCharAndBackspaceOk = Double(kf.height) >= 100.0
        } else {
            keyboardDropCount += 1
        }
        guard wrongCharAndBackspaceOk else {
            activeFailureReason = "keyboard_dropped_after_backspace"
            XCTFail("Keyboard dropped after backspace")
            return
        }

        // Step B: Sentence 1 — ALL 12 words, with extended polling across the
        // 720ms `_scheduleAdvance` hold after final word 'phone' (index 11).
        for i in 0..<s1Words.count {
            let isFinalS1 = (i == s1Words.count - 1)
            let ok = typeAndConfirmWord(
                app: app,
                sentenceIndex: 0,
                wordIndex: i,
                word: s1Words[i],
                baseY: baseY,
                startTime: start,
                prevSampleTime: &prevSampleTime,
                pollsAfterSpace: isFinalS1 ? 24 : 8,
                expectStayVisible: true,
                samples: &samples,
                stepResults: &stepResults,
                minKbHeight: &minKbHeight,
                keyboardDropCount: &keyboardDropCount
            )
            if !ok { return }
            if i == 5 { saveScreenshot("02_mid_words.png") }
        }
        saveScreenshot("03_after_s1_transition.png")
        crossSentenceHoldOk = (keyboardDropCount == 0)

        // Step C: Sentence 2 — words 0..2 MUST keep keyboard steady; final word 3
        // ('today') ends the session and keyboard MUST dismiss naturally.
        for i in 0..<s2Words.count {
            let isFinalS2 = (i == s2Words.count - 1)
            let ok = typeAndConfirmWord(
                app: app,
                sentenceIndex: 1,
                wordIndex: i,
                word: s2Words[i],
                baseY: baseY,
                startTime: start,
                prevSampleTime: &prevSampleTime,
                pollsAfterSpace: isFinalS2 ? 0 : 8,
                expectStayVisible: !isFinalS2,
                samples: &samples,
                stepResults: &stepResults,
                minKbHeight: &minKbHeight,
                keyboardDropCount: &keyboardDropCount
            )
            if !ok { return }
        }

        finalSummaryKeyboardHidden = waitForKeyboardHidden(app, timeoutSec: 8.0)
        saveScreenshot("04_summary_dismissed.png")
        XCTAssertTrue(finalSummaryKeyboardHidden, "Keyboard stayed open after final sentence summary")

        let expectedSteps = s1Words.count + s2Words.count
        let allStepsClean = stepResults.count == expectedSteps &&
            keyboardDropCount == 0 &&
            crossSentenceHoldOk &&
            finalSummaryKeyboardHidden
        XCTAssertTrue(allStepsClean, "Dual-sentence keyboard continuity failed: steps=\(stepResults.count) drops=\(keyboardDropCount)")
        if allStepsClean && activeFailureReason == nil {
            allAssertionsPassed = true
        }
    }
}
