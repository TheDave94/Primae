// MediaServicesResetUITests.swift
// PrimaeUITests: MEDIARESET (2026-11-29)
//
// A REAL media-services reset on the physical iPad, for
// `LiveSonificationAudio.handleMediaServicesReset` /
// `AudioEngine.rebuildAfterMediaReset`. The reset is the system's own,
// raised from Settings > Developer > Reset Media Services by XCUITest (no
// human), the same way `SessionInterruptionUITests` raises its real
// interruptions from Voice Memos and Clock. The app runs with `-popCapture`
// (DEBUG only), whose events.tsv logs `session.mediaReset` (the system
// notification), `engine.rebuilt` (the host's new graph), `voice.mediaReset`
// (the voice re-attached) and `tap.moved` (the capture's mixer tap followed
// the new graph), and whose rt.tsv/mixer.wav record what the rebuilt graph
// rendered. After the reset the letter is traced in guided: the voice must
// answer the pen on the rebuilt graph. The capture is pulled afterwards with
// `xcrun devicectl device copy from` and read by hand; this test asserts that
// each step was driven.
//
// Physical iPad only (not in CI), like the rest of PrimaeUITests.

import XCTest

final class MediaServicesResetUITests: XCTestCase {

    override func setUpWithError() throws { continueAfterFailure = true }

    @MainActor func testResetMediaServicesThenTheVoiceAnswersThePen() throws {
        let app = XCUIApplication.primaeUnderTest()
        app.launchArguments += [
            LetterTracer.launchArgument,
            "-popCapture", "-popCaptureTag", "mediareset",
            "-de.flamingistan.primae.audioConditionOverride", "phoneme",
        ]
        app.launch()
        XCTAssertTrue(app.enrolNextChildViaRail(), "the child must be enrolled")
        LetterKnowledgeFlow.complete(app)   // r40: the task comes first
        var last: TracingHookSnapshot?
        XCTAssertNotNil(LetterTracer.waitForSnapshot(app, timeout: 15, last: &last, where: { _ in true }),
                        "the tracing screen never published its geometry")
        let observe = app.descendants(matching: .any)["Beobachtungsphase"]
        if observe.waitForExistence(timeout: 5) { observe.tap() }
        Thread.sleep(forTimeInterval: 3)   // the prompt, then the observe voice

        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.activate()
        XCTAssertTrue(settings.wait(for: .runningForeground, timeout: 10), "Settings did not come up")
        let developer = settings.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Developer'")).firstMatch
        XCTAssertTrue(reveal(developer, in: settings, at: 0.15), "Settings shows no Developer entry")
        developer.tap()
        let reset = settings.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Reset Media Services'")).firstMatch
        let found = reveal(reset, in: settings, at: 0.65)
        attach(settings, as: "settings-developer")
        XCTAssertTrue(found, "Developer shows no Reset Media Services")
        if found {
            reset.tap()
            // iPadOS 27 asks which services to reset (measured 2026-11-29: an action sheet with Reset All Media /
            // Audio / Playback and Export / Capture / Codec Services, and Cancel). The audio server is the one the
            // study engine lives on.
            let audio = settings.descendants(matching: .any)
                .matching(NSPredicate(format: "label == 'Reset Audio Services'")).firstMatch
            XCTAssertTrue(audio.waitForExistence(timeout: 5), "the reset sheet shows no Reset Audio Services")
            attach(settings, as: "settings-reset-sheet")
            if audio.exists { audio.tap() }
        }
        Thread.sleep(forTimeInterval: 4)
        attach(settings, as: "settings-after-reset")

        app.activate()
        Thread.sleep(forTimeInterval: 4)   // the reset notification and the rebuild land here
        attach(app, as: "after-reset")
        if let guided = LetterTracer.waitForSnapshot(app, timeout: 20, last: &last, where: {
            $0.phase == "guided" && !$0.strokes.isEmpty && !$0.blocked
        }) {
            LetterTracer.traceLetter(guided, in: app)
        } else {
            XCTFail("guided never came after the reset: \(last?.summary ?? "no hook")")
        }
        Thread.sleep(forTimeInterval: 3)
        attach(app, as: "after-trace")
    }

    /// Scrolls the pane at `dx` (normalized x) until `element` is hittable; false if it never is.
    @MainActor private func reveal(_ element: XCUIElement, in app: XCUIApplication, at dx: CGFloat) -> Bool {
        for _ in 0..<12 {
            if element.waitForExistence(timeout: 1), element.isHittable { return true }
            app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: 0.35)))
        }
        return element.exists && element.isHittable
    }

    @MainActor private func attach(_ app: XCUIApplication, as name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "\(name)-tree"
        tree.lifetime = .keepAlways
        add(tree)
    }
}
