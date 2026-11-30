// NOTE: Intentionally uses XCTest — requires real hardware (XCTSkip in setUp), uses expectation/wait. Do not migrate to Swift Testing.
//
// Tests exercise AudioEngine — the live voice's HOST — directly via forged AVAudioSession
// notifications, asserting what the host itself does: whether its AVAudioEngine runs, pauses
// or is rebuilt, and its `#if DEBUG` foreground accessor.
//
// AUDIOPATH (2026-11-30): the r16 player path is deleted from AudioEngine (R-037/087/089/095),
// and with it every test here that drove `loadAudioFile` / `play` / `stop` / `restart` /
// `setAdaptivePlayback`, read the player-state flags, or exercised the time-pitch unit. The host
// behaviour a study session uses (start gate, interruption pause and restart, route-loss cancel,
// lifecycle pause, media-reset rebuild) is pinned below by what the ENGINE does, not by flags.
//
// NOTIFICATION DELIVERY IS ASYNCHRONOUS — READ `postInterruption` BEFORE ADDING A TEST HERE.
// AudioEngine observes via a Swift-concurrency `for await` sequence, which a RunLoop pump does
// NOT service, so `postInterruption`/`postRouteChange` are `async` and MUST be awaited before
// asserting on state they are supposed to change. The note that used to stand here claimed the
// observers were "on .main queue" and that `drainMain()` "is sufficient to flush synchronous
// delivery" — MEASURED WRONG on device 2026-09-20, and the reason several tests in this file
// were reading state from before their own notification landed.

import XCTest
import AVFoundation
@testable import PrimaeNative

final class AudioEngineTests: XCTestCase {

    private var engine: AudioEngine?

    // MARK: - Session setup
    // SDK27 (2026-11-24): no class-level `setCategory` / `setActive(true)` /
    // `setActive(false)` any more. Each was a synchronous session call on the
    // main thread (a runtime "Hang Risk" on iOS 27), and both are now the
    // engine's own job: `AudioEngine.init` configures the category, and every
    // start activates through `startGate`'s asynchronous `activate(options:)`
    // (awaited in `setUp` below).

    // MARK: - Instance setup

    @MainActor override func setUp() async throws {
        // Do NOT call super.setUp(): XCTestCase.setUp() is `async throws` in Swift 6,
        // but calling it via `try await` from @MainActor triggers "sending non-Sendable
        // XCTestCase" and without `try await` triggers "call can throw/is async". The
        // default implementation is a no-op so omitting the super call is safe.
        continueAfterFailure = false
        // Guard: skip on headless CI — AVAudioEngine crashes AudioConverterService in simulator
        #if targetEnvironment(simulator)
        // XCTSkipIf, not a bare throw: code after an unconditional throw is a
        // "will never be executed" warning in every simulator build.
        try XCTSkipIf(true, "AudioEngine tests require real hardware — skipped in simulator")
        #else
        guard AVAudioSession.sharedInstance().isOtherAudioPlaying || !AVAudioSession.sharedInstance().currentRoute.outputs.isEmpty else {
            throw XCTSkip("AVAudioSession has no viable route on this runner")
        }
        #endif
        // setUp is async throws so @MainActor isolation is preserved for this @MainActor class.
        engine = AudioEngine()
        // Ensure AVAudioEngine is in a known running state before any test that checks isRunning.
        // SDK27: init starts it through `startGate` after an ASYNCHRONOUS session activation, so
        // wait for that start here; every test then begins with the engine running, as the
        // synchronous start used to leave it.
        await engine?.startGate.settle()
        engine?.resumeAfterLifecycle()

        // HARDENING (2026-09-21; corrected 2026-10-04 against the device logs).
        //
        // Measured 2026-09-21: this class's interruption-recovery test
        // completes in ~2 s when it passes, but force its assertion to fail
        // with `continueAfterFailure = false` and the whole test host hangs —
        // xcodebuild never returned and had to be killed (rc=137 at a 90 s
        // bound). With `continueAfterFailure = true` set at the start of the
        // test the forced failure was recorded and the test FINISHED
        // (hardening-verify-8, 2026-10-01). Hence `continueAfterFailure = true`
        // at the start of every async interruption test below. This block
        // stays as belt-and-braces: it cancels the pending pause work so no
        // Task is left holding a reference or mid-await when the engine is
        // freed, then lets the main actor run those cancellations.
        addTeardownBlock { @MainActor [weak self] in
            guard let self else { return }
            self.engine?.cancelPendingLifecycleWork()
            self.engine = nil
            try? await Task.sleep(for: .milliseconds(300))
        }
    }

    @MainActor override func tearDown() async throws {
        // Cancel any pending debounce work before nil-ing engine to avoid the
        // pause Task firing after tearDown on a deallocated engine.
        engine?.cancelPendingLifecycleWork()
        engine = nil
        // Do NOT call super.tearDown() — same reason as setUp() above.
    }

    // MARK: - The host has no player path (AUDIOPATH)

    @MainActor private func avEngine(_ host: AudioEngine) throws -> AVAudioEngine {
        try XCTUnwrap(Mirror(reflecting: host).children.first { $0.label == "engine" }?.value as? AVAudioEngine,
                      "AudioEngine's stored AVAudioEngine must be reachable")
    }

    /// AUDIOPATH (2026-11-30): the host's graph is the main mixer and the
    /// output, nothing else, until the live voice attaches its source node.
    /// The r16 player -> time-pitch chain (R-037/087/089/095) is gone, at
    /// launch and after a media-services reset. Read off the real
    /// `AVAudioEngine.attachedNodes`, so a node attached by any path (init,
    /// rebuild) is seen. Mutation: attach an `AVAudioPlayerNode` in
    /// `connectMainMixer` - RED.
    @MainActor func testHostGraph_hasNoPlayerOrTimePitch_atLaunchAndAfterReset() throws {
        let host = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        func check(_ when: String) throws {
            let nodes = try avEngine(host).attachedNodes
            XCTAssertFalse(nodes.isEmpty, "precondition: the graph must hold at least the mixer and the output (\(when))")
            let strays = nodes.filter { $0 is AVAudioPlayerNode || $0 is AVAudioUnitTimePitch }
            XCTAssertTrue(strays.isEmpty, "\(when): the host graph still carries the r16 player path: \(strays)")
            let mixer = try avEngine(host).mainMixerNode
            XCTAssertTrue(nodes.contains { $0 === mixer }, "\(when): the main mixer must be in the graph")
        }
        try check("launch")
        host.rebuildAfterMediaReset()
        try check("after a media reset")
    }

    // The tests from here to the matching `#endif` read `debugIsEngineRunning` /
    // `debugAppIsForeground`, which AudioEngine declares only under `#if DEBUG`
    // (R-108: absent from Release-Study, checked by ios-build.yml). Wrapped so the
    // target compiles under Release-Study, as 6473b17e did per method.
    #if DEBUG

    // MARK: - Interruption: .began

    @MainActor func testInterruptionBegan_pausesTheEngineAfterTheDebounce() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        XCTAssertTrue(engine.debugIsEngineRunning, "precondition: the launch start ran")
        await postInterruption(type: .began)   // waits 0.4 s, past the 0.2 s pause
        XCTAssertFalse(engine.debugIsEngineRunning, "a system interruption must pause the host's engine")
    }

    @MainActor func testInterruptionBegan_isIdempotent() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postInterruption(type: .began)
        await postInterruption(type: .began)
        XCTAssertFalse(engine.debugIsEngineRunning, "a second .began must leave the engine paused")
        XCTAssertTrue(engine.debugAppIsForeground, "an interruption is not a background")
    }

    // MARK: - Interruption: .ended

    @MainActor func testInterruptionEnded_shouldResumeFalse_leavesTheEnginePaused() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postInterruption(type: .began)
        XCTAssertFalse(engine.debugIsEngineRunning, "precondition: the engine paused")
        await postInterruption(type: .ended, shouldResume: false)
        await engine.startGate.settle()
        XCTAssertFalse(engine.debugIsEngineRunning, "a shouldNotResume recommendation must not restart the engine")
    }

    /// The host half of the 2026-09-15 contract: a shouldResume recommendation
    /// restarts the PAUSED engine (through `startGate`, after an activation),
    /// so a voice that re-opens finds it running. Re-read half a second later:
    /// a restart followed by a stray pending pause would read running first
    /// and paused after. Mutation: drop `startIfNeeded()` from `.ended` - RED.
    @MainActor func testInterruptionEnded_shouldResumeTrue_restartsThePausedEngine() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        let startsBefore = engine.startGate.startCount
        await postInterruption(type: .began)
        XCTAssertFalse(engine.debugIsEngineRunning, "precondition: the engine must actually be paused")

        await postInterruption(type: .ended, shouldResume: true)
        // SDK27: the restart follows an asynchronous activation (`startGate`).
        await engine.startGate.settle()
        XCTAssertTrue(engine.debugIsEngineRunning, "ending the interruption must restart the paused engine")
        XCTAssertEqual(engine.startGate.startCount, startsBefore + 1, "one restart, through the gate")

        let settle = expectation(description: "past pendingSafeEnginePause's 0.2 s")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { settle.fulfill() }
        await fulfillment(of: [settle], timeout: 2.0)
        XCTAssertTrue(engine.debugIsEngineRunning, "the engine must STILL be running half a second later")
    }

    @MainActor func testInterruptionEnded_withoutPrecedingBegan_isHarmless() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        let startsBefore = engine.startGate.startCount
        await postInterruption(type: .ended, shouldResume: true)
        await engine.startGate.settle()
        XCTAssertTrue(engine.debugIsEngineRunning)
        XCTAssertEqual(engine.startGate.startCount, startsBefore, "a running engine is not started again")
    }

    @MainActor func testInterruptionEnded_missingOptionKey_defaultsToNoResume() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postInterruption(type: .began)
        XCTAssertFalse(engine.debugIsEngineRunning, "precondition: the engine paused")
        // SDK27: a resumption recommendation with NO context object — the
        // iOS 27 counterpart of the old `.ended` without an options key.
        XCTAssertTrue(ForgedSessionNotifications.post(ForgedSessionNotifications.resumption(nil)))
        // The observer is a `for await` sequence: a run-loop pump cannot
        // deliver it (see `postInterruption`), so await it.
        await awaitObserverDelivery()
        await engine.startGate.settle()
        XCTAssertFalse(engine.debugIsEngineRunning, "a missing option key must default to no resume")
    }

    // MARK: - Route Change

    /// A lost output cancels a pending engine pause (r16 `stop()` ->
    /// `finishStop()` -> `cancelPendingLifecycleWork()`, kept as it was).
    /// Driven inside the 0.2 s debounce of a pause scheduled synchronously by
    /// `suspendForLifecycle` (so the order of the two is fixed): without the
    /// cancel the engine pauses. Mutation: drop the cancel - RED.
    @MainActor func testRouteChange_oldDeviceUnavailable_cancelsAPendingPause() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        engine.suspendForLifecycle()
        await postRouteChange(reason: .oldDeviceUnavailable)   // waits 0.4 s, past the 0.2 s pause
        XCTAssertTrue(engine.debugIsEngineRunning, "a route loss must cancel the pending engine pause")
        engine.resumeAfterLifecycle()
    }

    @MainActor func testRouteChange_oldDeviceUnavailable_isIdempotent() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postRouteChange(reason: .oldDeviceUnavailable)
        await postRouteChange(reason: .oldDeviceUnavailable)
        XCTAssertTrue(engine.debugIsEngineRunning)
    }

    @MainActor func testRouteChange_newDeviceAvailable_doesNotCrash() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postRouteChange(reason: .newDeviceAvailable)
        XCTAssertTrue(engine.debugIsEngineRunning)
    }

    @MainActor func testRouteChange_categoryChange_doesNotCrash() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postRouteChange(reason: .categoryChange)
        XCTAssertTrue(engine.debugIsEngineRunning)
    }

    @MainActor func testRouteChange_wakeFromSleep_doesNotCrash() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postRouteChange(reason: .wakeFromSleep)
        XCTAssertTrue(engine.debugIsEngineRunning)
    }

    @MainActor func testRouteChange_malformedUserInfo_isHarmless() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        // Missing reason key — the guard in handleRouteChangeValue must absorb this silently
        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: [:]
        )
        await awaitObserverDelivery()
        XCTAssertTrue(engine.debugIsEngineRunning, "a malformed route change must not disturb the engine")
    }

    // MARK: - Lifecycle

    @MainActor func testSuspendForLifecycle_clearsForeground() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        engine.suspendForLifecycle()
        XCTAssertFalse(engine.debugAppIsForeground)
    }

    @MainActor func testSuspendForLifecycle_isIdempotent() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        engine.suspendForLifecycle()
        engine.suspendForLifecycle()
        XCTAssertFalse(engine.debugAppIsForeground)
    }

    /// 2026-09-15: the foreground flag is recorded unconditionally on resume
    /// (it once stayed stuck false after a blip with nothing loaded).
    @MainActor func testResumeAfterLifecycle_setsAppIsForeground() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        engine.suspendForLifecycle()
        engine.resumeAfterLifecycle()
        XCTAssertTrue(engine.debugAppIsForeground)
    }

    @MainActor func testCancelPendingLifecycleWork_isIdempotent() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        engine.suspendForLifecycle()
        engine.cancelPendingLifecycleWork()
        engine.cancelPendingLifecycleWork()
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertTrue(engine.debugIsEngineRunning, "a cancelled pause must not fire")
    }

    // MARK: - pendingSafeEnginePause debounce
    //
    // These tests use a strong local reference (not [weak self]) to prevent tearDown
    // from nil-ing `engine` before the async closure asserts, which would cause
    // vacuous passes via nil-coalescing.

    @MainActor func testPendingSafeEnginePause_firesAfterDelay() async throws {
        let localEngine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        localEngine.suspendForLifecycle()

        let exp = expectation(description: "AVAudioEngine pauses after 0.2s debounce")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            XCTAssertFalse(localEngine.debugIsEngineRunning,
                           "AVAudioEngine must be paused after pendingSafeEnginePause fires")
            exp.fulfill()
        }
        await fulfillment(of: [exp], timeout: 1.0)
    }

    /// Pins FIXPLAN C3 (audit AUDIO-6): `resumeAfterLifecycle()` cancels the
    /// suspend's pending pause, so a background blip does not pause the
    /// engine 0.2 s later.
    @MainActor func testPendingSafeEnginePause_cancelledByResume() async throws {
        let localEngine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        localEngine.suspendForLifecycle()
        // Immediately resume — the pending pause must be cancelled before it fires
        localEngine.resumeAfterLifecycle()

        let exp = expectation(description: "AVAudioEngine stays running when pause was cancelled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            XCTAssertTrue(localEngine.debugIsEngineRunning,
                          "AVAudioEngine must not be paused when resume cancelled the pending pause")
            exp.fulfill()
        }
        await fulfillment(of: [exp], timeout: 1.5)
    }

    // MARK: - SDK27: every engine start follows the asynchronous activation (seat ruling 1)
    //
    // Measured on the iPad before `EngineStartGate`: at a cold launch the
    // first sound reached a SYNCHRONOUS `setActive(true)` + `engine.start()`
    // before init's asynchronous activation had returned (capture
    // `engine.firstStart alreadyRunning=true`, both sound arms), and that
    // main-thread activation was Xcode's "UI unresponsiveness" issue. These
    // two drive a fresh engine (cold) and a fresh live voice on the real
    // graph: the start must NOT have happened synchronously, and the sound
    // must still come once the gate has activated and started — one
    // activation, one start, however many requests joined it.

    @MainActor func testColdEngine_startsOnlyAfterActivation() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let cold = AudioEngine()
        XCTAssertFalse(cold.debugIsEngineRunning,
                       "the engine started synchronously, ahead of the asynchronous activation (the SDK27 race)")
        XCTAssertTrue(cold.startGate.isStarting, "init's start must be an activation in flight")
        await cold.startGate.settle()
        XCTAssertTrue(cold.debugIsEngineRunning, "the gate must start the engine after the activation")
        XCTAssertEqual(cold.startGate.activationCount, 1)
        XCTAssertEqual(cold.startGate.startCount, 1)
        XCTAssertNil(cold.initializationError)
    }

    @MainActor func testColdLiveVoice_loadAutoplay_startsOnlyAfterActivation_thenSounds() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let host = AudioEngine()
        let voice = LiveSonificationAudio.production(host: host, fadeOutSeconds: SoundEnvelope.fadeOutSeconds)
        voice.loadAudioFile(named: SpatialSonification.carrierToneFile, autoplay: true)
        XCTAssertFalse(host.debugIsEngineRunning,
                       "the live voice started the shared engine synchronously, ahead of the activation (the SDK27 race)")
        XCTAssertFalse(voice.isPlaying, "the voice cannot sound before the engine runs")
        await host.startGate.settle()
        XCTAssertTrue(host.debugIsEngineRunning)
        // RENDERFREEZE (2026-11-28): the carrier's renderer is built off the main thread (0.63 s on the iPad when
        // the launch prewarm has not built it), so the autoplay sounds once the engine runs AND the renderer is
        // registered. Bounded at 60 s (Debug-Study, -Onone).
        for _ in 0..<1200 where !voice.awaitingRenderers.isEmpty { try? await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(voice.awaitingRenderers.isEmpty, "the carrier's renderer was never registered")
        XCTAssertTrue(voice.isPlaying, "the autoplay load must sound once the engine runs and the renderer is ready")
        XCTAssertEqual(host.startGate.activationCount, 1, "the host's launch start and the voice's must share ONE activation")
        XCTAssertEqual(host.startGate.startCount, 1)
        voice.stop()
    }

    // MARK: - Interleaved / overlap scenarios

    @MainActor func testInterruptionDuringBackground_stateIsConsistent() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        engine.suspendForLifecycle()
        await postInterruption(type: .began)
        XCTAssertFalse(engine.debugAppIsForeground)
        XCTAssertFalse(engine.debugIsEngineRunning)
        await postInterruption(type: .ended, shouldResume: true)
        engine.resumeAfterLifecycle()
        await engine.startGate.settle()
        XCTAssertTrue(engine.debugAppIsForeground)
        XCTAssertTrue(engine.debugIsEngineRunning)
    }

    @MainActor func testRouteChangeDuringInterruption_doesNotCorruptState() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        await postInterruption(type: .began)
        await postRouteChange(reason: .oldDeviceUnavailable)
        XCTAssertFalse(engine.debugIsEngineRunning, "a route loss after the pause has fired does not restart the engine")
        await postInterruption(type: .ended, shouldResume: true)
        await engine.startGate.settle()
        XCTAssertTrue(engine.debugIsEngineRunning)
    }

    @MainActor func testRapidSuspendResumeCycle_completesWithinTimeout() async throws {
        let engine = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        // Wrap in expectation with explicit timeout so a deadlock surfaces as a fast failure
        // rather than hanging the CI job indefinitely.
        let exp = expectation(description: "20 rapid suspend/resume cycles complete without deadlock")
        DispatchQueue.main.async {
            for _ in 0..<20 {
                engine.suspendForLifecycle()
                engine.resumeAfterLifecycle()
            }
            XCTAssertTrue(engine.debugAppIsForeground)
            exp.fulfill()
        }
        await fulfillment(of: [exp], timeout: 2.0)
    }
    #endif // DEBUG

    // MARK: - deinit: observer removal and retain cycle

    @MainActor func testDeinit_removesObserversAndDoesNotCrash() async {
        // autoreleasepool forces immediate ARC release — without it the test runner's own
        // pool may keep localEngine alive past XCTAssertNil, giving a false failure.
        weak var weakRef: AudioEngine?
        autoreleasepool {
            let localEngine = AudioEngine()
            weakRef = localEngine
            // localEngine goes out of scope and is released here
        }
        XCTAssertNil(weakRef,
                     "AudioEngine must deallocate — retain cycle in observer closure suspected if this fails")
        // Post notifications after deinit — must not crash (observers must have been removed)
        await postInterruption(type: .began)
        await postRouteChange(reason: .oldDeviceUnavailable)
        // Reaching here = no EXC_BAD_ACCESS from dangling observer
    }

    // MARK: - MEDIARESET: rebuild after AVAudioSession.mediaServicesWereResetNotification (2026-11-29)
    //
    // After a media-services reset every AVAudio object is dead; up to now the
    // study audio stayed silent until relaunch. The engine is reached through
    // `Mirror` (as AudioEngineRenderPinTests does), so these compile in
    // Release-Study too and AudioEngine.swift carries no test hook.

    @MainActor func testRebuildAfterMediaReset_replacesTheEngineAndStartsTheNewOne() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let host = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        let old = try avEngine(host)
        XCTAssertTrue(old.isRunning, "precondition: the launch start ran")
        let startsBefore = host.startGate.startCount

        host.rebuildAfterMediaReset()

        let new = try avEngine(host)
        XCTAssertFalse(new === old, "the reset must replace the dead AVAudioEngine")
        XCTAssertFalse(old.isRunning, "the dead engine must be stopped")
        await host.startGate.settle()
        XCTAssertTrue(new.isRunning, "the launch start-up must run again on the rebuilt engine")
        XCTAssertEqual(host.startGate.startCount, startsBefore + 1, "the gate must start the NEW engine once")
        XCTAssertEqual(host.mediaResetCount, 1)
        XCTAssertNil(host.initializationError)
        XCTAssertEqual(AVAudioSession.sharedInstance().category, .playback, "the session configuration must be re-applied")
    }

    /// In the background a reset rebuilds but starts nothing: the next sound starts the engine.
    @MainActor func testRebuildAfterMediaReset_inTheBackground_startsNothing() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let host = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        host.suspendForLifecycle()
        let startsBefore = host.startGate.startCount
        host.rebuildAfterMediaReset()
        await host.startGate.settle()
        XCTAssertFalse(try avEngine(host).isRunning, "a background reset must not start the rebuilt engine")
        XCTAssertEqual(host.startGate.startCount, startsBefore)
        host.resumeAfterLifecycle()
    }

    /// LOOPLEAK (2026-11-29): the engine a media reset replaced is deallocated
    /// (the r16 player half of this test went with the player path).
    @MainActor func testRebuildAfterMediaReset_releasesTheReplacedEngine() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let host = try XCTUnwrap(self.engine, "AudioEngine must be initialized")
        weak var oldEngine: AVAudioEngine?
        do { oldEngine = try avEngine(host) }
        XCTAssertNotNil(oldEngine, "precondition: the weak reference observes the live engine")

        host.rebuildAfterMediaReset()
        await host.startGate.settle()
        for _ in 0..<100 where oldEngine != nil { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertNil(oldEngine, "the replaced AVAudioEngine is still alive after the media reset")
    }

    /// Driven by a forged `mediaServicesWereResetNotification` on a private
    /// center (only this voice hears it): the production voice rebuilds its
    /// host, re-attaches a fresh source node to the NEW engine and, because it
    /// was sounding, sounds again.
    @MainActor func testLiveVoice_mediaResetNotification_reattachesToTheNewEngineAndResumes() async throws {
        continueAfterFailure = true   // see the HARDENING note in setUp
        let center = NotificationCenter()
        let host = AudioEngine()
        let voice = LiveSonificationAudio.production(host: host, fadeOutSeconds: SoundEnvelope.fadeOutSeconds,
                                                     notificationCenter: center)
        defer { voice.stop() }
        voice.loadAudioFile(named: SpatialSonification.carrierToneFile, autoplay: true)
        await host.startGate.settle()
        for _ in 0..<1200 where !voice.awaitingRenderers.isEmpty || !voice.isPlaying { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertTrue(voice.isPlaying, "precondition: the voice sounds")
        let old = try avEngine(host)
        let oldNode = try XCTUnwrap((voice.output as? SourceNodeOutput)?.node)
        XCTAssertTrue(oldNode.engine === old)

        center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        for _ in 0..<200 where voice.mediaResets == 0 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(voice.mediaResets, 1, "the forged reset was not handled")
        XCTAssertEqual(host.mediaResetCount, 1, "the voice must rebuild its host")
        let new = try avEngine(host)
        XCTAssertFalse(new === old)
        let node = try XCTUnwrap((voice.output as? SourceNodeOutput)?.node)
        XCTAssertFalse(node === oldNode, "the voice must attach a FRESH source node")
        XCTAssertTrue(node.engine === new, "the voice's node must hang off the rebuilt engine")
        await host.startGate.settle()
        for _ in 0..<200 where !voice.isPlaying { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(new.isRunning, "the rebuilt engine must run")
        XCTAssertTrue(voice.isPlaying, "a sounding voice must resume after the reset")
        XCTAssertTrue(voice.kernel.gateRequested)
    }

    // MARK: - Helpers

    /// How long to let the engine's asynchronous observers run before a test
    /// reads state a posted notification is supposed to have changed.
    /// Measured sufficient 2026-09-20 (the diagnostic read the PROCESSED
    /// `.ended` state after this wait, and stale state before it). Also past
    /// the 0.2 s engine pause a `.began` schedules.
    private static let observerSettleSeconds: Double = 0.4

    /// Post an AVAudioSession interruption notification with forged userInfo,
    /// and WAIT until `AudioEngine` has actually processed it.
    ///
    /// **WHY THIS IS `async` — AND WHY YOU MUST `await` IT.**
    ///
    /// `AudioEngine` does NOT observe these notifications through an
    /// observer registered on the main run loop. It observes them through a
    /// Swift-concurrency sequence (`AudioSessionInterruption.observe`), and
    /// **`RunLoop.main.run(until:)` does not service that sequence.** Pumping
    /// the run loop cannot deliver it. Measured on hardware 2026-09-20: every
    /// test that posted a notification here and then asserted on the result
    /// without awaiting was reading state from BEFORE the notification landed.
    ///
    /// **THIS IS THE STANDARD PATTERN FOR THIS FILE: post, `await`
    /// delivery, then assert.**
    ///
    /// SDK27 (2026-11-24): posts iOS 27's pair with genuine context objects
    /// (`ForgedSessionNotifications`) — `.began` is a system deactivation,
    /// `.ended` a resumption recommendation — since `AudioEngine` no longer
    /// reads the deprecated interruption notification.
    enum InterruptionPhase { case began, ended }
    @MainActor private func postInterruption(type: InterruptionPhase,
                                  shouldResume: Bool = false) async {
        let posted = ForgedSessionNotifications.post(
            ForgedSessionNotifications.interruption(began: type == .began, shouldResume: shouldResume))
        XCTAssertTrue(posted, "could not build the iOS 27 session context for the forged notification")
        await awaitObserverDelivery()
    }

    /// Post an AVAudioSession route change notification with forged userInfo.
    /// Same `async` contract and the same reason as `postInterruption` — the
    /// route-change observer is also a `for await` sequence.
    @MainActor private func postRouteChange(reason: AVAudioSession.RouteChangeReason) async {
        let userInfo: [AnyHashable: Any] = [
            AVAudioSessionRouteChangeReasonKey: reason.rawValue
        ]
        NotificationCenter.default.post(
            name: AVAudioSession.routeChangeNotification,
            object: nil,
            userInfo: userInfo
        )
        await awaitObserverDelivery()
    }

    /// Suspend until the engine's async observers have had a chance to run.
    /// See `postInterruption` for why a RunLoop pump cannot substitute.
    @MainActor private func awaitObserverDelivery() async {
        let delivered = expectation(description: "async observers processed the notification")
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.observerSettleSeconds) {
            delivered.fulfill()
        }
        await fulfillment(of: [delivered], timeout: 2.0)
    }
}
