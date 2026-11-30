// PlaybackController.swift
// PrimaeNative
//
// Audio-playback state machine, debounced transitions, and play-intent
// wall-time deduplication for rapid tap bursts.
//
// FRAGILE — see docs/LESSONS.md before touching audio:
//   - MainActor-bound; no audio command moves off the main thread.
//   - `request(_:immediate:)` with immediate=true is fully synchronous;
//     the VM's load(letter:) path depends on this sync contract.
//   - Debounce timings are asserted against in TracingViewModelTests.

import Foundation
import QuartzCore

@MainActor
final class PlaybackController {

    // MARK: - Injected

    private let audio: AudioControlling
    /// Invoked when the audible playing state changes. Settable
    /// post-init so the VM can wire `[weak self]` after `self.playback`
    /// is assigned (two-phase init seam).
    var onIsPlayingChanged: (Bool) -> Void
    /// Runs immediately before every `audio.play()`. The VM wires the
    /// arm-file reload here: the arm sound's `stop()` discards its file
    /// (`LiveSonificationAudio.finishStop`; r16: `AudioEngine.stop()`) and
    /// `play()` is a no-op without one, so a play after the idle
    /// transition (a mid-stroke pause) was silent until the next
    /// touch-down (audit 2026-09-06). Load then play in one synchronous
    /// block — `play()` cancels an in-flight fade-out, so the fade cannot
    /// discard the file just loaded.
    var reloadBeforePlay: (@MainActor () -> Void)?

    // MARK: - Tunable timings
    //
    // NOT live-adjustable, and there is no "debug audio panel" — this
    // header said there was until 2026-09-17, and nothing has ever set
    // these after construction (MEASURED: the only references in
    // `PrimaeNative/` are this file's init and its own reads). They are
    // injectable at init, which is how the tests drive them; production
    // always takes the defaults below. Corrected rather than left as a
    // capability a reader would go looking for.

    var activeDebounceSeconds: TimeInterval
    var idleDebounceSeconds: TimeInterval
    /// Coalesces rapid tap bursts into a single audible playback so each
    /// short cycle doesn't fire a fresh audio.play().
    var playIntentDebounceSeconds: CFTimeInterval

    // MARK: - State

    private var machine = PlaybackStateMachine()
    /// In-flight debounced transition. Read-only so tests can await it
    /// instead of sleeping past the debounce.
    private(set) var pendingTransition: Task<Void, Never>?
    /// Target of `pendingTransition`. A repeated debounced request for
    /// the SAME target keeps the running timer instead of restarting it:
    /// `updateAdaptivePlayback` issues `request(.idle, immediate: false)`
    /// on every move sample (8–16 ms apart), so a timer restarted per
    /// sample could only ever fire after the finger STOPPED moving —
    /// continuous off-path movement never went idle and the documented
    /// proximity gate (`isNearStroke`, APP_DOCUMENTATION §7.3) was
    /// activation-only (audit 2026-09-06).
    private var pendingTarget: PlaybackStateMachine.State?
    private var lastPlayIntentWallTime: CFTimeInterval = 0

    // MARK: - Sleep injection

    private let sleep: Sleeper

    // MARK: - Init

    init(audio: AudioControlling,
         activeDebounceSeconds: TimeInterval = 0.03,
         idleDebounceSeconds: TimeInterval = SoundEnvelope.stallSeconds,
         playIntentDebounceSeconds: CFTimeInterval = 0.1,
         sleep: @escaping Sleeper = realSleeper,
         onIsPlayingChanged: @escaping (Bool) -> Void = { _ in }) {
        self.audio = audio
        self.activeDebounceSeconds = activeDebounceSeconds
        self.idleDebounceSeconds = idleDebounceSeconds
        self.playIntentDebounceSeconds = playIntentDebounceSeconds
        self.sleep = sleep
        self.onIsPlayingChanged = onIsPlayingChanged
    }

    // MARK: - Machine access

    var state: PlaybackStateMachine.State { machine.state }

    var appIsForeground: Bool {
        get { machine.appIsForeground }
        set { machine.appIsForeground = newValue }
    }

    var resumeIntent: Bool {
        get { machine.resumeIntent }
        set { machine.resumeIntent = newValue }
    }

    /// Force the pure state machine to `.idle` WITHOUT issuing an
    /// `audio.stop()` — every call site already stopped the engine
    /// itself (directly, or via `apply(.stop)`) immediately before
    /// calling this, as a safety-net reset of the machine's tracked
    /// state. `audioIsRunning` must be reset alongside it: it used to
    /// stay stale-true, so a `.play` request landing inside the
    /// play-intent debounce window shortly after (e.g. re-entering the
    /// canvas right after an out-of-bounds excursion) took the
    /// "coalesce rapid taps" branch, which reports `isPlaying = true`
    /// to the VM but skips BOTH the immediate and the deferred
    /// `audio.play()` — the deferred fallback exists exactly for a
    /// stopped engine, and its own guard (`!audioIsRunning`) refused to
    /// believe the engine was stopped (audit 2026-09-06).
    func forceIdle() {
        machine.forceIdle()
        audioIsRunning = false
    }

    /// Direct synchronous state transition (no debounce). Used by the
    /// app-lifecycle path where semantics require immediate effect.
    @discardableResult
    func transition(to target: PlaybackStateMachine.State) -> PlaybackStateMachine.Command {
        machine.transition(to: target)
    }

    /// Apply a command from `transition(to:)`. Lifts the audio call out so
    /// lifecycle callers can choose when to issue the audio side-effect.
    /// Whether the last command this controller issued to the engine was
    /// a play (true) or a stop (false).
    private var audioIsRunning = false
    /// The next `.stop` this controller issues fades over this long (a raised cosine) instead of the envelope's 0.4 s; consumed by it.
    private var nextStopFadeSeconds: TimeInterval?

    /// The letter's last stroke reached its end: idle at once, with the SHORT letter-end fade (ENV3). Nothing else changes.
    func requestLetterEndIdle() {
        nextStopFadeSeconds = SoundEnvelope.letterEndFadeSeconds
        request(.idle, immediate: true)
        nextStopFadeSeconds = nil
    }

    func apply(_ cmd: PlaybackStateMachine.Command) {
        switch cmd {
        case .play:
            let now = CACurrentMediaTime()
            let sinceLast = now - lastPlayIntentWallTime
            // Coalesce ONLY what is already sounding (2026-09-17).
            //
            // A play intent that arrives while the engine is running is
            // redundant — the sound is already there — so swallowing it
            // costs nothing and is what the window is for.
            //
            // A play intent that arrives while the engine is SILENT is not
            // a burst, it is a stroke beginning: the child lifted the pen
            // and has touched down again. Deferring that one to the end of
            // the window is audible in two ways, both reported from the
            // supervisor's device review:
            //   - it withholds sound for up to `playIntentDebounceSeconds`
            //     at the start of every stroke that follows a lift by less
            //     than that (their "Latenz?"), and
            //   - the deferred play it scheduled only fired if the machine
            //     was STILL active when the window elapsed, so a stroke
            //     that both began and ended inside the window was silent
            //     for its whole duration (their "alle sounds müssen
            //     spielen").
            // The second is a dropped sound, not a late one — which is why
            // this is a defect fix and not a tuning change. A, F and L are
            // the multi-stroke study letters, so this is the ordinary
            // cadence of three of the five.
            if sinceLast < playIntentDebounceSeconds, audioIsRunning {
                onIsPlayingChanged(true)
                return
            }
            lastPlayIntentWallTime = now
            reloadBeforePlay?()
            audio.play()
            audioIsRunning = true
            onIsPlayingChanged(true)
        case .stop:
            if let s = nextStopFadeSeconds { nextStopFadeSeconds = nil; audio.stop(fadeOutSeconds: s) } else { audio.stop() }
            audioIsRunning = false
            onIsPlayingChanged(false)
        case .none:
            break
        }
    }

    /// Request a transition to the target state. With `immediate=true` the
    /// corresponding audio command fires synchronously before return. Without
    /// immediate, the transition is debounced by the active/idle timing.
    func request(_ target: PlaybackStateMachine.State, immediate: Bool) {
        if !immediate, pendingTransition != nil, pendingTarget == target { return }
        pendingTransition?.cancel()
        pendingTransition = nil
        pendingTarget = nil

        let wouldChange: Bool
        if target == .active && (!machine.appIsForeground || !machine.resumeIntent) {
            wouldChange = machine.state != .idle
        } else {
            wouldChange = machine.state != target
        }

        if immediate {
            apply(machine.transition(to: target))
            // Ruling AE-2b (2026-09-06): a pen that STOPS produces no
            // further samples, and only a sample could request idle — so
            // a finger held still on the path kept the loop playing at
            // its last rate until it lifted or crawled. Every active
            // sample now arms a stall timeout of one idle debounce; the
            // next active sample re-arms it, a stationary pen lets it
            // fire, and the sound resumes at the next movement (at the
            // pitch and pan of wherever the pen now is). Both sound arms
            // go through this identically.
            if target == .active, machine.state == .active { armStallIdle() }
            return
        }

        guard wouldChange else { return }

        let delay = target == .active ? activeDebounceSeconds : idleDebounceSeconds
        let sleeper = sleep
        pendingTarget = target
        pendingTransition = Task { [weak self] in
            try? await sleeper(.seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.pendingTransition = nil
            self.pendingTarget = nil
            self.apply(self.machine.transition(to: target))
        }
    }

    /// Debounced idle that fires unless another active sample arrives
    /// within `idleDebounceSeconds` — the movement-contingency of the
    /// coupling (see `request`).
    private func armStallIdle() {
        pendingTransition?.cancel()
        let delay = idleDebounceSeconds
        let sleeper = sleep
        pendingTarget = .idle
        pendingTransition = Task { [weak self] in
            try? await sleeper(.seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.pendingTransition = nil
            self.pendingTarget = nil
            self.apply(self.machine.transition(to: .idle))
        }
    }

    /// A pen LIFT: keep sounding for `hold` seconds, then go idle (the
    /// engine's stop fades out over `SoundEnvelope.fadeOutSeconds`). A
    /// re-touch inside the hold sends an active sample, whose
    /// `request(.active, immediate: true)` cancels this pending idle — so
    /// the sound does not cut between strokes (2026-10-05). Replaces the
    /// immediate idle a lift used to issue while the pen was sounding.
    func requestIdleAfterHold(_ hold: TimeInterval) {
        pendingTransition?.cancel()
        let sleeper = sleep
        pendingTarget = .idle
        pendingTransition = Task { [weak self] in
            try? await sleeper(.seconds(hold))
            guard !Task.isCancelled, let self else { return }
            self.pendingTransition = nil
            self.pendingTarget = nil
            self.apply(self.machine.transition(to: .idle))
        }
    }

    /// Cancel any in-flight debounced transition AND any pending audio
    /// lifecycle work (AVAudioSession deactivation etc.).
    func cancelPending() {
        pendingTransition?.cancel()
        pendingTransition = nil
        pendingTarget = nil
        audio.cancelPendingLifecycleWork()
    }

    /// Reset the play-intent wall clock (used on app-background to avoid
    /// a stale "just played" debouncing a legitimate resume).
    func resetPlayIntentClock() {
        lastPlayIntentWallTime = 0
    }
}
