// LiveSonificationHost.swift
// PrimaeNative
//
// What the live voice (`LiveSonificationAudio`) may ask of its host engine
// (`AudioEngine`), and nothing more (AUDIOPATH, 2026-11-30; R-037, R-087,
// R-089, R-095).
//
// Until AUDIOPATH the voice held its host as an `AudioControlling`, the arm
// sound's own protocol, so the r16 player path (`loadAudioFile`, `play`,
// `stop`, `restart`, `setAdaptivePlayback`) was one call away even though no
// study session made that call since r17 (pinned then by a spy,
// `LiveSonificationAudioTests.hostPlayerPathIsNeverDriven`). The player path
// is deleted from `AudioEngine`, and the host is typed by this protocol, so a
// voice that drives a host player no longer compiles.
//
// Not a parallel interface to `AudioControlling`: that is the ARM SOUND's
// interface (what the view model drives); this is the HOST's role (session,
// engine, lifecycle pause, media reset, measurement tap). The voice conforms
// to the first and holds the second. The lifecycle and probe members share
// names with `AudioControlling` because the voice forwards them.
//
// Every member is a requirement with no extension default, so a call through
// the existential always reaches the conformer (the static-dispatch trap
// recorded in AudioControlling.swift cannot occur here).

import Foundation

protocol LiveSonificationHost: AnyObject {
    /// Non-nil when the audio stack failed to come up (the start-up toast).
    var initializationError: String? { get }
    /// Returns once the launch start-up (configuration, activation, first
    /// start) has finished, so `initializationError` is final.
    func settleStartup() async
    /// Background: the host schedules its engine pause.
    func suspendForLifecycle()
    /// Foreground: the host cancels that pause.
    func resumeAfterLifecycle()
    func cancelPendingLifecycleWork()
    /// MEDIARESET: rebuild the engine after a media-services reset.
    func rebuildAfterMediaReset()

    // Test-only measurement hooks (the tap is on the host's main mixer).
    func emitAudioSignalSummary(label: String)
    func startAudioSignalTicker(intervalSeconds: TimeInterval, label: @escaping @MainActor () -> String)
    func stopAudioSignalTicker()
    var latestAudioSignalSummary: String? { get }
    var debugAudioStateSummary: String { get }
}
