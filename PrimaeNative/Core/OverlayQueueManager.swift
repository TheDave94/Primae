// OverlayQueueManager.swift
// PrimaeNative
//
// Serialises canvas overlays so the child never sees stacked
// feedback (a reward badge and the celebration at once). Each overlay runs for its own duration,
// then the queue auto-advances. While the queue is empty, the canvas
// returns to interactive state.
//
// The actual rendering still lives in the existing overlay views —
// this manager only arbitrates visibility and order.

import CoreGraphics
import Foundation

/// One queued canvas overlay. The modal overlay (celebration) uses
/// `defaultDuration == nil` so it waits for an explicit `.dismiss()`.
/// (`enqueueBeforeCelebration`, which slotted a reward badge in before the
/// celebration, was deleted with its last caller, INTEG-COVGAP14-16; last
/// present at `bb6f74fc`.)
/// (`.paperTransfer` sat before celebration until COVGAP15 deleted it, last
/// present at `ab35d20c`; `.kpOverlay` and `.recognitionBadge` led the order
/// until COVGAP16 deleted them, last present at `8e14d425`.)
enum CanvasOverlay: Equatable, Sendable {
    /// Phase- / letter-complete celebration. Modal.
    case celebration(stars: Int)
    /// Newly-unlocked achievement (firstLetter, 7-day streak, …).
    /// Auto-advances after 2.5 s so it doesn't block celebration; the
    /// persistent display lives in FortschritteWorldView.
    case rewardCelebration(RewardEvent)

    /// Default display duration. `nil` means modal — only an explicit
    /// `.dismiss()` advances the queue. (The modal set also held
    /// `.retrievalPrompt` until COVGAP14 deleted it; last present at
    /// `85988e6e`. `isBlocking` was read only by `enqueueBeforeCelebration`
    /// and was deleted with it, INTEG-COVGAP14-16; last present at
    /// `bb6f74fc`.)
    var defaultDuration: TimeInterval? {
        switch self {
        case .celebration:        return nil   // modal: wait for child
        case .rewardCelebration:  return 2.5
        }
    }
}

/// Per-VM overlay scheduler. Observable so SwiftUI views can bind
/// directly to `currentOverlay` and animate on change.
@MainActor
@Observable
final class OverlayQueueManager {

    // MARK: - State

    /// Overlay currently on screen, or nil when the queue is drained
    /// and the canvas is back to interactive.
    private(set) var currentOverlay: CanvasOverlay?

    /// FIFO queue of waiting overlays. Public via `pendingCount` only.
    /// `duration == nil` marks a modal overlay — the timer task does not
    /// fire and only an explicit `.dismiss()` advances the queue.
    private var queue: [(overlay: CanvasOverlay, duration: TimeInterval?)] = []

    /// Task driving the auto-advance timer. Cancelled on dismiss or reset
    /// so a manual dismissal doesn't race with the timeout.
    private var advanceTask: Task<Void, Never>?

    /// Injected sleeper for the timed-overlay auto-advance. Defaults to
    /// `realSleeper` (Task.sleep) in production; tests substitute a
    /// deterministic fake so the queue's timing contract can be exercised
    /// without real wall-clock waits.
    private let sleeper: Sleeper

    init(sleeper: @escaping Sleeper = realSleeper) {
        self.sleeper = sleeper
    }

    // MARK: - Public API

    /// Append `overlay` to the queue. If nothing is showing, display
    /// it immediately; otherwise it waits in FIFO order. Pass
    /// `duration = nil` to use the overlay's default.
    func enqueue(_ overlay: CanvasOverlay, duration: TimeInterval? = nil) {
        let d = duration ?? overlay.defaultDuration
        queue.append((overlay, d))
        if currentOverlay == nil {
            advance()
        }
    }

    /// Dismiss the current overlay early (e.g. child tapped through).
    /// Advances to the next in queue, or idles if the queue is empty.
    func dismiss() {
        advanceTask?.cancel()
        advanceTask = nil
        advance()
    }

    /// Clear the queue and any active overlay. Call on letter change
    /// or phase reset so stale feedback can't bleed across sessions.
    func reset() {
        advanceTask?.cancel()
        advanceTask = nil
        queue.removeAll(keepingCapacity: true)
        currentOverlay = nil
    }

    /// How many overlays are waiting behind the current one.
    var pendingCount: Int { queue.count }

    // MARK: - Internals

    private func advance() {
        if queue.isEmpty {
            currentOverlay = nil
            return
        }
        let next = queue.removeFirst()
        currentOverlay = next.overlay
        advanceTask?.cancel()
        // Modal overlays (`duration == nil`) wait for an explicit
        // `.dismiss()`; timed overlays auto-advance after their window.
        guard let duration = next.duration else {
            advanceTask = nil
            return
        }
        advanceTask = Task { [weak self, sleeper] in
            try? await sleeper(.seconds(duration))
            guard !Task.isCancelled else { return }
            self?.advance()
        }
    }
}
