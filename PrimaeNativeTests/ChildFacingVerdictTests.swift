// ChildFacingVerdictTests.swift
// PrimaeNativeTests
//
// Coverage for the star TOTAL across letters (audit 2026-09-20), once
// independently computed in `SchuleWorldView.totalStars` and
// `WorldSwitcherRail.starTotal`, each with a comment claiming it agreed
// with the other — extracted to `LetterStars.total(for:)`.
//
// The file once also pinned the freeWrite score→verdict
// (`FreeWriteFeedback`, extracted from `SchuleWorldView.feedbackCard`).
// The card was deleted in INTEG-COVGAP14-16 and the type, with no app
// caller left, in COVGAP17 (last present at b9e2399d).
//
// WHY THE EXTRACTION. The total lived inside `View` bodies (`some View`,
// and `private` besides), which no unit test can reach — the same wall
// that forced `TracingViewModel.CanvasDrawPlan`. Every count below is a
// LITERAL so it can fail: an expectation written as the implementation's
// own expression cannot.

import Testing
import Foundation
@testable import PrimaeNative

// MARK: - The star total

@MainActor
@Suite(.isolatedDefaults) struct StarTotalTests {

    private func progress(_ scores: [String: Double]?) -> LetterProgress {
        LetterProgress(phaseScores: scores)
    }

    @Test("no letters at all is zero, not a crash")
    func emptyIsZero() {
        #expect(LetterStars.total(for: [:]) == 0)
    }

    @Test("a single perfect letter contributes three, not four")
    func perfectSessionLetterContributesThree() {
        // The session runs three phases since the 2026-09-18 cut, so a
        // perfect letter is three stars. `LetterStars.maxStars` (4) is the
        // cross-surface cap over every phase key that has ever existed and
        // is NOT what this total adds up.
        let row = ["observe": 1.0, "guided": 1.0, "freeWrite": 1.0]
        #expect(LetterStars.total(for: ["A": progress(row)]) == 3,
                "a perfect three-phase letter is three stars")
    }

    @Test("a zero-scored session earns its one free phase and no more")
    func zeroSessionEarnsOne() {
        let row = ["observe": 0.0, "guided": 0.0, "freeWrite": 0.0]
        #expect(LetterStars.total(for: ["A": progress(row)]) == 1,
                "observe is a pass/fail completion marker at a 0 threshold; guided and freeWrite are not")
    }

    @Test("the total sums across letters, and a letter with no row adds nothing")
    func sumsAcrossLetters() {
        let perfect = ["observe": 1.0, "guided": 1.0, "freeWrite": 1.0]
        let zero = ["observe": 0.0, "guided": 0.0, "freeWrite": 0.0]
        let total = LetterStars.total(for: [
            "A": progress(perfect),
            "F": progress(perfect),      // 3
            "I": progress(zero),         // 1
            "L": progress(nil),          // 0 — legacy row, no phase scores
            "M": progress([:]),          // 0 — empty row
        ])
        #expect(total == 7, "3 + 3 + 1 + 0 + 0 = 7, got \(total)")
    }

    @Test("the total is exactly the sum of the per-letter stars it delegates to")
    func totalIsTheSumOfItsParts() {
        let rows: [String: [String: Double]] = [
            "A": ["observe": 1.0, "guided": 0.9, "freeWrite": 0.5],
            "F": ["observe": 1.0, "guided": 0.5, "freeWrite": 0.4],
            "I": ["observe": 1.0],
        ]
        let byHand = rows.values.reduce(0) { $0 + LetterStars.stars(for: $1) }
        let viaTotal = LetterStars.total(for: rows.mapValues { progress($0) })
        #expect(viaTotal == byHand,
                "LetterStars.total must be the sum of LetterStars.stars — the property both view badges now share by construction")
        // A: observe 1.0>=0.0, guided 0.9>=0.5, freeWrite 0.5>=0.4  -> 3
        // F: observe 1.0>=0.0, guided 0.5>=0.5, freeWrite 0.4>=0.4  -> 3
        // I: observe 1.0>=0.0                                        -> 1
        #expect(viaTotal == 7, "3 + 3 + 1 = 7, got \(viaTotal)")
    }
}
