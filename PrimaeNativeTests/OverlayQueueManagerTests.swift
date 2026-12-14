// Coverage for the overlay scheduler that serialises post-freeWrite
// feedback (reward badge, celebration): enqueue order, dismiss, reset and
// the timed auto-advance. (The KP overlay and the recognition badge were
// deleted, COVGAP16; the timed, non-blocking role they played in these
// tests is now played by `.rewardCelebration`. `enqueueBeforeCelebration`
// and its five ordering tests were deleted with its last caller, the
// casual streak block of `commitCompletion`, INTEG-COVGAP14-16.)

import Testing
import Foundation
@testable import PrimaeNative

/// Two distinct timed, non-blocking overlays.
private let firstBadge = CanvasOverlay.rewardCelebration(.firstLetter)
private func badge(_ event: RewardEvent) -> CanvasOverlay { .rewardCelebration(event) }

@Suite(.isolatedDefaults) @MainActor struct OverlayQueueManagerTests {

    // MARK: - Default duration table

    @Test func defaultDuration_perCase() {
        #expect(CanvasOverlay.rewardCelebration(.streakWeek).defaultDuration == 2.5)
        #expect(CanvasOverlay.celebration(stars: 3).defaultDuration == nil)
    }

    // MARK: - Enqueue

    @Test func enqueue_intoEmptyQueue_showsImmediately() {
        let q = OverlayQueueManager()
        q.enqueue(firstBadge)
        #expect(q.currentOverlay == firstBadge)
        #expect(q.pendingCount == 0)
    }

    @Test func enqueue_whileOverlayActive_buffersBehind() {
        let q = OverlayQueueManager()
        q.enqueue(firstBadge)
        q.enqueue(.celebration(stars: 3))
        #expect(q.currentOverlay == firstBadge)
        #expect(q.pendingCount == 1)
    }

    @Test func enqueue_severalIntoEmptyQueue_firstShownRestQueued() {
        let q = OverlayQueueManager()
        q.enqueue(firstBadge)
        q.enqueue(badge(.dailyGoalMet))
        q.enqueue(.celebration(stars: 2))
        #expect(q.currentOverlay == firstBadge)
        #expect(q.pendingCount == 2)
    }

    // MARK: - Dismiss

    @Test func dismiss_advancesToNextQueued() {
        let q = OverlayQueueManager()
        q.enqueue(firstBadge)
        q.enqueue(.celebration(stars: 1))
        q.dismiss()
        #expect(q.currentOverlay == .celebration(stars: 1))
        #expect(q.pendingCount == 0)
    }

    @Test func dismiss_drainsToIdleWhenQueueEmpty() {
        let q = OverlayQueueManager()
        q.enqueue(firstBadge)
        q.dismiss()
        #expect(q.currentOverlay == nil)
        #expect(q.pendingCount == 0)
    }

    @Test func dismiss_whenIdle_isNoOp() {
        let q = OverlayQueueManager()
        q.dismiss()
        #expect(q.currentOverlay == nil)
        #expect(q.pendingCount == 0)
    }

    // MARK: - Reset

    @Test func reset_clearsActiveAndQueued() {
        let q = OverlayQueueManager()
        q.enqueue(firstBadge)
        q.enqueue(badge(.centuryClub))
        q.enqueue(.celebration(stars: 1))
        q.reset()
        #expect(q.currentOverlay == nil)
        #expect(q.pendingCount == 0)
    }

    @Test func reset_whenIdle_isNoOp() {
        let q = OverlayQueueManager()
        q.reset()
        #expect(q.currentOverlay == nil)
        #expect(q.pendingCount == 0)
    }

    // MARK: - Auto-advance after timed overlay

    @Test func timedOverlay_autoAdvances() async {
        // Use the injected Sleeper seam so the test is deterministic —
        // the production wall-clock 0.05s wait + 0.2s assertion poll was
        // flaky on CI runners where Task scheduling overhead pushed the
        // sleep past the poll window. The fake sleeper resolves instantly
        // via Task.yield() so the auto-advance fires before we read the
        // queue state.
        let fakeSleeper: Sleeper = { _ in await Task.yield() }
        let q = OverlayQueueManager(sleeper: fakeSleeper)
        q.enqueue(firstBadge, duration: 0.05)
        q.enqueue(.celebration(stars: 1))
        // Poll to a deadline rather than yielding a FIXED number of times
        // (2026-09-17). A fixed count is a bet on the scheduler, and the
        // advance is a Task spawned on its own (OverlayQueueManager.swift
        // :179) — three yields was already a bump from two, made "for
        // headroom on slow runners". Under Release-Study, the configuration
        // the PILOT ships, that bet lost: this assertion failed after the
        // spawned task had not been scheduled. The manager carries no
        // configuration-dependent code at all (`grep '#if' ` over the file
        // is empty), so the difference is scheduling, not behaviour.
        //
        // Yielding in a loop is not a longer sleep — it is the same wait
        // without the scheduler assumption, and it still fails loudly if
        // the advance never happens.
        var yields = 0
        while q.currentOverlay != .celebration(stars: 1), yields < 1_000 {
            await Task.yield()
            yields += 1
        }
        #expect(q.currentOverlay == .celebration(stars: 1),
                "the timed overlay never auto-advanced: still \(String(describing: q.currentOverlay)) after \(yields) yields")
    }

    @Test func modalOverlay_doesNotAutoAdvance() async {
        // The modal overlay (celebration) carries nil duration
        // and must wait for an explicit dismiss — no timer should fire.
        // No sleeper involvement at all (the queue skips arming the
        // advance Task when duration is nil), so this stays fully
        // synchronous.
        let q = OverlayQueueManager()
        q.enqueue(.celebration(stars: 2))
        q.enqueue(.celebration(stars: 1))
        // A few yields prove the absence of a timer — without an arm,
        // nothing advances regardless of how much we yield.
        for _ in 0..<5 { await Task.yield() }
        #expect(q.currentOverlay == .celebration(stars: 2))
        #expect(q.pendingCount == 1)
    }
}
