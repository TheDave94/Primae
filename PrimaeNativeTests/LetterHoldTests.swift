// LetterHoldTests.swift
// PrimaeNativeTests
//
// Protocol r40 (David 2026-12-14): after a training letter's free writing
// completes, the finished letter stays on screen for a researcher setting
// (2-5 s, default 2), SILENT and touch-free, then the existing advance runs;
// after the last training letter the hold is followed by the final test's
// pause. Identical in every arm.
//
// HERMETIC and clock-driven: the hold's timer runs on its own seam
// (`letterHoldSleep`), a manual clock the test releases, so "the hold lasts
// the setting" is asserted on the REQUESTED duration and on what follows its
// release, never on wall time. The final test's own timers keep their seam
// (`FinalTestRig.clock`).
//
// The view's `.onChange(of: isPhaseSessionComplete)` is what calls
// `advanceAfterCompletedStudyLetter()` in the app; these tests call it the
// same way after a letter completes.

import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

@MainActor
@Suite(.isolatedDefaults) struct LetterHoldTests {

    /// A study rig whose hold runs on `holdClock` (and whose hold lasts
    /// `holdSeconds`).
    private func rig(arm: PilotAudioCondition = .silent, holdSeconds: Double? = nil,
                     holdClock: FinalTestClock) -> FinalTestRig {
        FinalTestRig(arm: arm) { deps in
            deps.letterHoldSleep = { await holdClock.sleep($0) }
            if let holdSeconds { deps.letterHoldSeconds = holdSeconds }
        }
    }

    /// Finish the training pass of `name` and hand the completion to the
    /// advance, as `SchuleWorldView` does.
    private func complete(_ r: FinalTestRig, _ name: String) async {
        await r.finishTraining(name)
        r.vm.advanceAfterCompletedStudyLetter()
    }

    @Test("a finished training letter is held for the setting, then the next letter loads", arguments: PilotAudioCondition.allCases)
    func holdThenAdvance(arm: PilotAudioCondition) async {
        let holdClock = FinalTestClock()
        let r = rig(arm: arm, holdSeconds: 3.5, holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        let first = r.vm.visibleLetterNames[0]
        await complete(r, first)

        await holdClock.waitForRequests(1)
        #expect(holdClock.requests == [3.5], "the hold asked to sleep \(holdClock.requests), not the setting")
        #expect(r.vm.letterHoldActive, "no hold after a finished training letter")
        #expect(r.vm.currentLetterName == first, "the next letter loaded during the hold")
        #expect(r.vm.isPhaseSessionComplete, "the finished letter is not what is on screen")
        #expect(r.vm.phaseCue == nil, "a turn cue showed during the hold")

        holdClock.release(0)
        await r.waitUntil { !r.vm.letterHoldActive }
        #expect(r.vm.currentLetterName == r.vm.visibleLetterNames[1],
                "after the hold the session is on \(r.vm.currentLetterName), not the next trained letter")
    }

    @Test("the hold is silent: nothing is played or spoken for it", arguments: PilotAudioCondition.allCases)
    func holdIsSilent(arm: PilotAudioCondition) async {
        let holdClock = FinalTestClock()
        let r = rig(arm: arm, holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        await complete(r, r.vm.visibleLetterNames[0])
        await holdClock.waitForRequests(1)
        let promptsBefore = r.prompts.keys.count
        let playsBefore = r.audio.events.filter { if case .play = $0 { return true } else { return false } }.count
        // Longer than the phase-entry cue's delay (`SoundEnvelope.fadeOutSeconds`), so a cue the finished letter's
        // free-writing scheduled would land inside this window (mutation-checked: without the r40 drop it does).
        try? await Task.sleep(for: .seconds(SoundEnvelope.fadeOutSeconds + 0.2))
        #expect(r.prompts.keys.count == promptsBefore, "a prompt played during the hold: \(r.prompts.keys.dropFirst(promptsBefore))")
        let playsAfter = r.audio.events.filter { if case .play = $0 { return true } else { return false } }.count
        #expect(playsAfter == playsBefore, "the arm's sound played during the hold")
        #expect(!r.vm.isPlaying)
    }

    @Test("the canvas takes no touch during the hold")
    func holdTakesNoTouch() async {
        let holdClock = FinalTestClock()
        let r = rig(holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        await complete(r, r.vm.visibleLetterNames[0])
        await holdClock.waitForRequests(1)
        #expect(r.vm.letterHoldActive)
        let inkBefore = r.vm.debugActivePathCount
        // Read the ink WHILE the pen is down: the lift clears `activePath`, so a count after it cannot fail.
        var t: CFTimeInterval = 5000
        var p = CGPoint(x: 50, y: 200)
        r.vm.beginTouch(at: p, t: t)
        for _ in 0..<15 { t += 0.01; p.x += 10; r.vm.updateTouch(at: p, t: t, canvasSize: r.canvas) }
        #expect(r.vm.debugActivePathCount == inkBefore, "a stroke was drawn on the held letter: \(r.vm.debugActivePathCount) points")
        r.vm.endTouch()
    }

    @Test("the chevron cannot skip the hold")
    func chevronHeldDuringHold() async {
        let holdClock = FinalTestClock()
        let r = rig(holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        let first = r.vm.visibleLetterNames[0]
        await complete(r, first)
        await holdClock.waitForRequests(1)
        r.vm.nextLetter()
        #expect(r.vm.currentLetterName == first, "the chevron moved on during the hold")
        holdClock.release(0)
        await r.waitUntil { !r.vm.letterHoldActive }
        #expect(r.vm.currentLetterName == r.vm.visibleLetterNames[1], "the hold's advance was lost")
    }

    @Test("after the LAST training letter the hold comes first, then the pause; the set is complete at once")
    func lastLetterHoldThenPause() async {
        let holdClock = FinalTestClock()
        let r = rig(holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        let letters = r.vm.visibleLetterNames
        for name in letters.dropLast() {
            await complete(r, name)
            await holdClock.waitForRequests(holdClock.requests.count + 1)
            holdClock.release(holdClock.requests.count - 1)
            await r.waitUntil { !r.vm.letterHoldActive }
        }
        let holdsBefore = holdClock.requests.count
        await complete(r, letters.last!)
        await holdClock.waitForRequests(holdsBefore + 1)
        #expect(r.vm.letterHoldActive, "no hold after the last training letter")
        #expect(r.vm.finalTestStage == .inactive, "the pause began during the hold")
        #expect(r.clock.requests.isEmpty, "the pause's timer started during the hold")
        holdClock.release(holdsBefore)
        await r.waitUntil { r.vm.finalTestStage == .pause }
        #expect(r.vm.finalTestStage == .pause, "the pause did not follow the last letter's hold")
        #expect(!r.vm.letterHoldActive)
    }

    @Test("an interruption keeps what is left of the hold: one advance, after the rest")
    func interruptionKeepsTheRest() async {
        let holdClock = FinalTestClock()
        let r = rig(holdSeconds: 4.0, holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        let first = r.vm.visibleLetterNames[0]
        await complete(r, first)
        await holdClock.waitForRequests(1)
        r.now.seconds += 1.5
        r.vm.appWillResignActive()
        // The cut timer's release must not advance (a late timer).
        holdClock.release(0)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(r.vm.letterHoldActive && r.vm.currentLetterName == first,
                "the hold advanced while the session was suspended")
        r.vm.appDidBecomeActive()
        await holdClock.waitForRequests(2)
        #expect(abs(holdClock.requests[1] - 2.5) < 1e-9, "the resumed hold asked for \(holdClock.requests[1]) s, not the 2.5 s left")
        holdClock.release(1)
        await r.waitUntil { !r.vm.letterHoldActive }
        #expect(r.vm.currentLetterName == r.vm.visibleLetterNames[1])
        // Exactly one advance: no second load past the next letter.
        try? await Task.sleep(for: .milliseconds(60))
        #expect(r.vm.currentLetterName == r.vm.visibleLetterNames[1], "the hold advanced twice")
    }

    @Test("a hold that begins under a cover waits for it to lift")
    func holdBegunUnderCover() async {
        let holdClock = FinalTestClock()
        let r = rig(holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        let first = r.vm.visibleLetterNames[0]
        await r.finishTraining(first)
        r.vm.appWillResignActive()
        r.vm.advanceAfterCompletedStudyLetter()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(holdClock.requests.isEmpty, "the hold's timer ran under the cover")
        r.vm.appDidBecomeActive()
        await holdClock.waitForRequests(1)
        #expect(holdClock.requests == [StudyComparisonSettings.letterHoldSecondsDefault])
        holdClock.release(0)
        await r.waitUntil { !r.vm.letterHoldActive }
        #expect(r.vm.currentLetterName == r.vm.visibleLetterNames[1])
    }

    @Test("a second completion report during the hold does not start a second hold")
    func noDoubleHold() async {
        let holdClock = FinalTestClock()
        let r = rig(holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        await complete(r, r.vm.visibleLetterNames[0])
        await holdClock.waitForRequests(1)
        r.vm.advanceAfterCompletedStudyLetter()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(holdClock.requests.count == 1, "a repeated completion report started another hold")
        holdClock.release(0)
        await r.waitUntil { !r.vm.letterHoldActive }
        try? await Task.sleep(for: .milliseconds(60))
        #expect(r.vm.currentLetterName == r.vm.visibleLetterNames[1], "the session skipped a letter")
    }

    @Test("a letter load (a new child's parked letter, a proctor's load) drops the hold without its advance")
    func loadDropsTheHold() async {
        let holdClock = FinalTestClock()
        let r = rig(holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        let letters = r.vm.visibleLetterNames
        await complete(r, letters[0])
        await holdClock.waitForRequests(1)
        r.vm.loadLetter(name: letters[2])
        #expect(!r.vm.letterHoldActive)
        holdClock.release(0)
        try? await Task.sleep(for: .milliseconds(60))
        #expect(r.vm.currentLetterName == letters[2], "the dropped hold still advanced")
    }

    @Test("a non-default hold is stamped on the configuration; the default stamps nothing")
    func holdIsStamped() {
        var c = StudyComparisonConfiguration.defaults
        #expect(c.nonDefaultStamp == nil)
        c.letterHoldSeconds = 3.0
        #expect(c.nonDefaultStamp == "letterHoldSeconds=3.0")
        let holdClock = FinalTestClock()
        let r = rig(holdSeconds: 4.5, holdClock: holdClock)
        defer { holdClock.close(); r.close() }
        #expect(r.vm.comparisonConfigurationStamp == "letterHoldSeconds=4.5")
    }
}
