// ParticipantErasureUITests.swift
// PrimaeUITests
//
// R-060 on the device (integration INTEG-R34, 2026-11-29): the proctor's
// "Teilnahme widerrufen / Daten löschen" erases an ARCHIVED child and the
// LIVE child through the real Research Dashboard, and the export written
// after the first erasure is shared through the system share sheet.
//
// Three steps, run one at a time with a container pull in between
// (`xcrun devicectl device copy from --domain-type appDataContainer`), so
// the files on the iPad, not only the screen, show what was erased:
//   1. testStep1_EnrolTwoChildren — child 1 traces guided on one letter
//      (a phase row, so the rail seal archives it), then child 2 is enrolled
//      and traces guided too (the live child).
//   2. testStep2_EraseArchivedChildThenExport — erase the archived child,
//      then export CSV and leave the share sheet on screen for a screenshot
//      (its language follows the iPad's system language, see step 2).
//   3. testStep3_EraseLiveChild — erase the live child; nobody is left.
// The steps depend on the device state the previous one left, by design;
// each asserts the state it needs before acting, so a step run out of order
// fails at its precondition instead of passing on nothing.
// Start from a CLEAN install (`xcrun devicectl device uninstall app …
// com.flamingistan.primae.study` before step 1): the withdrawal picker is a
// menu, and with ~20 children left by earlier runs the live child fell
// outside the hittable rows and step 2 failed its precondition (INTEG-R34).
//
// Physical iPad only (not in CI), like the rest of PrimaeUITests.

import XCTest
import Foundation

final class ParticipantErasureUITests: XCTestCase {

    override func setUpWithError() throws { continueAfterFailure = false }

    // MARK: - Step 1

    @MainActor
    func testStep1_EnrolTwoChildren() {
        let app = XCUIApplication.primaeUnderTest()
        app.launchArguments += [
            LetterTracer.launchArgument,
            "-de.flamingistan.primae.audioConditionOverride", "silent",
            "-de.flamingistan.primae.trainedSubsetOverride", "AFILM",
        ]
        app.launch()
        for child in 1...2 {
            XCTAssertTrue(app.enrolNextChildViaRail(), "child \(child) must be enrolled")
            traceGuidedOnce(app, child: child)
        }
        attachScreenshot(app, "step1-two-children-enrolled")
    }

    // MARK: - Step 2

    @MainActor
    func testStep2_EraseArchivedChildThenExport() {
        let app = XCUIApplication.primaeUnderTest()
        app.launch()
        openResearchDashboard(app)
        let candidates = withdrawalCandidateLabels(app)
        XCTAssertTrue(candidates.contains { $0.contains("aktuelles Kind") },
                      "a live child must be listed: \(candidates)")
        guard let archived = candidates.first(where: { !$0.contains("aktuelles Kind") }) else {
            return XCTFail("an archived child must be listed: \(candidates)")
        }
        erase(app, candidateLabel: archived, step: "step2-archived")
        XCTAssertFalse(withdrawalCandidateLabels(app).contains(archived),
                       "the erased archived child must no longer be listed")

        // Export what is left and leave the share sheet up for a screenshot.
        // Its language is NOT asserted: the share sheet is a system UI service
        // that follows the iPad's system language. Measured INTEG-R34 on an
        // English-language iPad: it stayed English with developmentRegion de,
        // with CFBundleLocalizations [de], and with a de.lproj in the bundle
        // (R-093). A German sheet needs the iPad set to Deutsch, not app code.
        tap(app, label: "Datenexport")
        tap(app, label: "CSV exportieren")
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "the share sheet must open")
        Thread.sleep(forTimeInterval: 1.5)
        attachScreenshot(app, "step2-export-share-sheet")
    }

    // MARK: - Step 3

    @MainActor
    func testStep3_EraseLiveChild() {
        let app = XCUIApplication.primaeUnderTest()
        app.launch()
        openResearchDashboard(app)
        let candidates = withdrawalCandidateLabels(app)
        XCTAssertEqual(candidates.count, 1, "only the live child must be left: \(candidates)")
        guard let live = candidates.first(where: { $0.contains("aktuelles Kind") }) else {
            return XCTFail("the live child must be listed: \(candidates)")
        }
        erase(app, candidateLabel: live, step: "step3-live")
        XCTAssertTrue(app.descendants(matching: .any)
                        .matching(NSPredicate(format: "label CONTAINS %@", "Es ist jetzt kein Kind eingeschrieben"))
                        .firstMatch.waitForExistence(timeout: 5),
                      "erasing the live child must say nobody is enrolled")
        XCTAssertEqual(withdrawalCandidateLabels(app), [], "nobody must be left to erase")
    }

    // MARK: - Helpers

    @MainActor
    private func traceGuidedOnce(_ app: XCUIApplication, child: Int) {
        var last: TracingHookSnapshot?
        LetterKnowledgeFlow.complete(app, required: false)   // r40: the task comes first
        if let s = LetterTracer.waitForSnapshot(app, timeout: 10, last: &last, where: { _ in true }), s.parked {
            let observe = app.descendants(matching: .any)["Beobachtungsphase"]
            if observe.waitForExistence(timeout: 5) { observe.tap() }
        }
        guard let guided = LetterTracer.waitForSnapshot(app, timeout: 45, last: &last, where: {
            $0.phase == "guided" && !$0.strokes.isEmpty && !$0.blocked
        }) else {
            return XCTFail("child \(child): no letter reached guided: \(last?.summary ?? "no hook")")
        }
        Thread.sleep(forTimeInterval: 1.0)
        LetterTracer.traceLetter(guided, in: app)
        XCTAssertNotNil(LetterTracer.waitForSnapshot(app, timeout: 6, last: &last, where: {
            $0.letter == guided.letter && $0.phase == "freeWrite"
        }), "child \(child): guided must complete (a phase row): \(last?.summary ?? "no hook")")
    }

    @MainActor
    private func openResearchDashboard(_ app: XCUIApplication) {
        let gear = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Eltern-Bereich")).firstMatch
        XCTAssertTrue(gear.waitForExistence(timeout: 15), "the parent-area gear must be reachable")
        gear.press(forDuration: 2.3)
        tap(app, label: "Forschungs-Daten")
    }

    /// The withdrawal picker's child entries (not the "Kind auswählen …" placeholder). Leaves the menu closed.
    @MainActor
    private func withdrawalCandidateLabels(_ app: XCUIApplication) -> [String] {
        let picker = scrollTo(app, app.descendants(matching: .any)["withdrawalPicker"])
        picker.tap()
        Thread.sleep(forTimeInterval: 1.0)
        let items = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "-", " · "))
            .allElementsBoundByIndex
            .filter { $0.isHittable }
            .map(\.label)
        // Close the menu by picking the placeholder (no erasure happens without the confirm).
        let placeholder = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Kind auswählen …")).firstMatch
        if placeholder.exists && placeholder.isHittable { placeholder.tap() } else { app.tap() }
        Thread.sleep(forTimeInterval: 0.5)
        return Array(Set(items)).sorted()
    }

    @MainActor
    private func erase(_ app: XCUIApplication, candidateLabel: String, step: String) {
        let picker = scrollTo(app, app.descendants(matching: .any)["withdrawalPicker"])
        picker.tap()
        let item = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", candidateLabel)).firstMatch
        XCTAssertTrue(item.waitUntilHittable(timeout: 5), "\(step): the child must be in the picker: \(candidateLabel)")
        item.tap()
        let button = app.descendants(matching: .any)["withdrawalButton"]
        XCTAssertTrue(button.waitUntilHittable(timeout: 5), "\(step): the erase button must be enabled")
        attachScreenshot(app, "\(step)-selected")
        button.tap()
        let confirm = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Endgültig löschen")).firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "\(step): erasing must ask for confirmation")
        attachScreenshot(app, "\(step)-confirm")
        confirm.tap()
        let done = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Die Daten des Kindes wurden gelöscht")).firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 10), "\(step): the erasure must report success")
        XCTContext.runActivity(named: "\(step): erased \(candidateLabel) — \(done.label)") { _ in }
        attachScreenshot(app, "\(step)-erased")
    }

    @MainActor
    private func scrollTo(_ app: XCUIApplication, _ element: XCUIElement) -> XCUIElement {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) must exist")
        var swipes = 0
        while !element.isHittable && swipes < 12 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(element.isHittable, "\(element) must be reachable by scrolling")
        return element
    }

    @MainActor
    private func tap(_ app: XCUIApplication, label: String) {
        let e = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssertTrue(e.waitForExistence(timeout: 10), "'\(label)' must exist")
        e.tap()
    }

    @MainActor
    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }
}
