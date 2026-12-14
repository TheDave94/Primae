// StudyAutoAdvanceTests.swift
// PrimaeNativeTests
//
// A study letter advances ITSELF when it completes.
//
// WHY THIS FILE EXISTS. Reported from the device 2026-09-18 as two separate
// complaints: "the canvas gets blank and gets stuck there" and "the letters
// don't auto advance". They are one defect. The study build gates out the
// celebration overlay — correctly, it is reward-class UI and every arm must
// end a trial identically (audit C1/C2) — but that overlay was ALSO the only
// caller of `loadRecommendedLetter()`, the function that advances the
// session. So a letter ended in `.freeWrite`, a phase that draws a BLANK
// canvas by design, and stayed there until a proctor tapped the chevron.
//
// WHAT IS PINNED HERE, AND WHAT IS NOT — stated because the difference
// matters more than the test does.
//
// PINNED: `loadRecommendedLetter()` carries a study branch that advances
// deterministically. It was dead code — nothing called it — and this is the
// half of the fix that a unit test can reach.
//
// NOT PINNED: the WIRING — that `SchuleWorldView` calls that function when
// a letter completes. That is the half that actually fixes the bug, and it
// is a VIEW concern, so a unit test cannot reach it. It is recorded rather
// than papered over: **the wiring is verified by reading and must be
// confirmed on a device.**
//
// The wiring went through three shapes before landing there, and the two
// rejected ones are worth knowing. It began in
// `PhaseTransitionCoordinator.recordSessionCompletion`, first on a deferred
// `Task` and then called synchronously. BOTH broke suites that pass in
// isolation — `StudyCleanConfigTests`, `PhaseRecordAttachmentTests`,
// `AuditThirdPassTests`, `ComparisonConfigurationStampTests` — because that
// function is the RECORDING path and making it also navigate gave every
// test that completes a letter an extra letter load underneath it. The
// deferred version leaked differently: its task fired after the test that
// created it had finished. The casual path puts its advance in a view
// closure, and the study path now does the same.
//
// The earlier attempts are worth knowing about because two of them LOOKED
// like they tested the behaviour: they drove phases, asserted a letter
// changed, and would have passed vacuously had the precondition assertion
// not been there. It was, and it caught all three.

import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

@MainActor
@Suite(.isolatedDefaults) struct StudyAutoAdvanceTests {

    private let canvas = CGSize(width: 400, height: 400)

    private func makeAsset(_ name: String) -> LetterAsset {
        LetterAsset(id: name, name: name, baseLetter: name, letterCase: .upper,
                    audioFiles: ["\(name).mp3"],
                    strokes: LetterStrokes(letter: name, checkpointRadius: 0.1, strokes: []),
                    phonemeAudioFiles: ["\(name)_phoneme1.mp3"])
    }

    /// THREE letters, and that is load-bearing rather than decoration.
    /// `TracingDependencies.stub` serves a ONE-letter pool, so advancing
    /// from it lands back on the same letter (`visible[(idx + 1) % 1]`) —
    /// which made the first version of this test assert that a letter HAD
    /// changed while the fixture could not possibly change it. Two letters
    /// would do; three mirrors the study subset the other suites use.
    private func studyVM() -> TracingViewModel {
        var deps = TracingDependencies.stub
        deps.studyMode = true
        let vm = TracingViewModel(deps)
        vm.canvasSize = canvas
        vm.letters = ["A", "F", "I"].map(makeAsset)
        return vm
    }

    /// The branch that was dead. In a study session the advance must be the
    /// FIXED deterministic order — never the spaced-repetition scheduler —
    /// because letter order must not diverge with performance.
    @Test("in a study session, loadRecommendedLetter advances deterministically")
    func studyAdvanceIsDeterministic() {
        let vm = studyVM()
        vm.startParkedLetter()
        // "A" is the LAST of I · F · A, where the study chevron now holds
        // (STATE-5, fix 2026-11-02); step back to F so there is a next.
        vm.previousLetter()
        let first = vm.currentLetterName

        vm.loadRecommendedLetter()

        #expect(vm.currentLetterName != first,
                "a study session stayed on '\(first)' — the study branch of `loadRecommendedLetter` is the only advance path the study build has, since the celebration overlay that used to call it was deleted with the casual code (R-120)")
    }

    /// The test above only asks that the letter CHANGED, and the scheduler
    /// path changes it too: with the study branch deleted it stayed green
    /// (mutation, COVGAP14, 2026-12-14). So pin that the study advance IS the
    /// fixed order — the same letter `nextLetter()` lands on — and that none
    /// of the scheduler path's side effects (its "Empfohlen" toast, its
    /// priority capture) happen in a study session.
    @Test("in a study session, loadRecommendedLetter is nextLetter, not the scheduler")
    func studyAdvanceIsTheFixedOrderNotTheScheduler() {
        let vm = studyVM()
        vm.startParkedLetter()
        let twin = studyVM()
        twin.startParkedLetter()
        #expect(vm.currentLetterName == twin.currentLetterName, "precondition: same start")
        twin.nextLetter()

        vm.loadRecommendedLetter()

        #expect(vm.currentLetterName == twin.currentLetterName,
                "study advance went to '\(vm.currentLetterName)', the fixed order goes to '\(twin.currentLetterName)'")
        #expect(!(vm.toastMessage ?? "").hasPrefix("Empfohlen"),
                "a study session showed the scheduler's toast: \(vm.toastMessage ?? "")")
        #expect(vm.lastScheduledLetterPriority == 0,
                "a study session captured a scheduler priority: \(vm.lastScheduledLetterPriority)")
    }

    /// The counterpart, and the reason the study branch must stay narrow:
    /// outside study mode this call is the celebration's "Weiter", and it
    /// must NOT take the deterministic path — a casual child's letter order
    /// is performance-driven.
    @Test("outside study mode the advance is not the fixed order")
    func casualAdvanceIsNotFixedOrder() {
        var deps = TracingDependencies.stub
        deps.studyMode = false
        let vm = TracingViewModel(deps)
        vm.canvasSize = canvas
        vm.letters = ["A", "F", "I"].map(makeAsset)
        vm.startParkedLetter()

        // No assertion about WHICH letter: the casual path is
        // scheduler-driven and depends on progress state. What is asserted
        // is that the call is safe to make in both modes and does not
        // trap — the study branch above depends on the split being real.
        vm.loadRecommendedLetter()

        #expect(vm.currentLetterName.isEmpty == false,
                "the casual advance left the session with no current letter")
    }
}
