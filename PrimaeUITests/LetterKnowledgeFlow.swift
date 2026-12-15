// LetterKnowledgeFlow.swift
// PrimaeUITests
//
// Protocol r40: the letter-knowledge task comes before anything else for a
// newly enrolled child (David 2026-12-14: "the 5 study letters and I will
// judge if they said the right letter name. Also this comes before anything
// else"). Every suite that enrols a child goes through it here, the way the
// proctor does: the child taps tiles, the proctor marks each tapped tile
// (bottom right), then holds the end control (top right).

import XCTest

enum LetterKnowledgeFlow {

    /// What the scripted child taps, and the proctor's mark for each.
    static let script: [(letter: String, mark: String)] = [
        ("A", "letterKnowledgeMarkCorrect"),
        ("M", "letterKnowledgeMarkNoName"),
    ]

    /// Performs the task. With `required`, its absence is a failure (a newly
    /// enrolled child must see it before anything else); without, a screen
    /// that never shows it is left alone (a relaunch, an exempt child).
    /// Returns false after a failure is recorded.
    @MainActor @discardableResult
    static func complete(_ app: XCUIApplication, required: Bool = true,
                         file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let task = app.descendants(matching: .any)["letterKnowledgeTask"]
        guard task.waitForExistence(timeout: required ? 10 : 4) else {
            if required {
                XCTFail("the letter-knowledge task did not come first after enrolment", file: file, line: line)
                return false
            }
            return true
        }
        // The canvas must not be reachable while the task is due.
        XCTAssertFalse(app.descendants(matching: .any)["Beobachtungsphase"].exists,
                       "the observe area is reachable while the letter-knowledge task is due", file: file, line: line)
        for (letter, mark) in script {
            let tile = app.descendants(matching: .any)["letterKnowledgeTile-\(letter)"]
            guard tile.waitForExistence(timeout: 5) else {
                XCTFail("no tile for \(letter)", file: file, line: line); return false
            }
            tile.tap()
            let button = app.descendants(matching: .any)[mark]
            guard button.waitForExistence(timeout: 5) else {
                XCTFail("the proctor mark \(mark) did not appear after tapping \(letter)", file: file, line: line); return false
            }
            button.tap()
        }
        let end = app.descendants(matching: .any)["letterKnowledgeEnd"]
        guard end.waitForExistence(timeout: 5) else {
            XCTFail("the end control did not appear once every tapped tile was marked", file: file, line: line); return false
        }
        end.press(forDuration: 1.2)
        guard task.waitForNonExistence(timeout: 8) else {
            XCTFail("the task did not end on the end control's long press", file: file, line: line); return false
        }
        return true
    }
}
