import AVFoundation
import Foundation
import OSLog
import Synchronization

/// The live voice's HOST (protocol r17): the audio session, the one
/// `AVAudioEngine` and its main mixer, the output route, the measurement tap,
/// the init error toast, and the engine pause after a background or an
/// interruption. The arm sound itself is `LiveSonificationAudio`, whose source
/// node renders into this engine's main mixer (`attachLiveSonificationNode`).
///
/// AUDIOPATH (2026-11-30, R-037/R-087/R-089/R-095): the r16 player path
/// (`AVAudioPlayerNode` -> `AVAudioUnitTimePitch` -> mixer, `loadAudioFile`,
/// `play`, the `Task.sleep` fade ramps, the main-queue loop re-schedule, the
/// detached session activation per play, `player.volume = loudnessGain`) is
/// DELETED. No study session reached it since r17: the voice drove the host
/// only through the members of `LiveSonificationHost`, and that protocol is
/// now the only way to reach this type, so driving a player path from the
/// voice no longer compiles. What a study session used is unchanged: the
/// start gate, the launch start, the interruption/lifecycle engine pause, the
/// restart of a paused engine on a shouldResume recommendation, the route-loss
/// cancel of a pending pause, the media-reset rebuild and the probe. With no
/// file ever loaded, every player-state flag the old code consulted
/// (`isPlaying`, `shouldResumePlayback`, `currentFile`, `isFadingOut`) was
/// constant; each branch below is the branch those constants selected.
@MainActor
public final class AudioEngine: LiveSonificationHost, CustomStringConvertible {

    // MARK: - Observer store (Mutex-protected for nonisolated deinit access)

    private typealias ObserverTasks = (interruption: Task<Void, Never>, routeChange: Task<Void, Never>)
    // `nonisolated` is load-bearing: the nonisolated deinit needs the store outside the main actor
    // (the default isolation). SDK27 (2026-11-24): plain `nonisolated`, not `nonisolated(unsafe)` —
    // `Mutex` is Sendable, so the compiler proves the access safe and the `(unsafe)` escape was
    // unnecessary (its warning was right, not a false positive). The deinit pattern is unchanged.
    private nonisolated static let observerStore = Mutex<[ObjectIdentifier: ObserverTasks]>([:])

    // MARK: - Private state

    // `var`, not `let` (MEDIARESET, 2026-11-29): after `AVAudioSession
    // .mediaServicesWereResetNotification` every AVAudio object the process
    // held is dead, so `rebuildAfterMediaReset()` replaces it. Every use reads
    // the CURRENT instance (the start gate too); nothing captures one.
    private var engine = AVAudioEngine()
    /// SDK27: the one start path for `engine` (see `EngineStartGate`). The
    /// live voice's source node renders into this engine, so it starts the
    /// engine through this same gate.
    /// MEDIARESET: the gate reads `engine` at each call, so after a media
    /// reset it starts the rebuilt engine, not the dead one.
    private(set) lazy var startGate = EngineStartGate.production(engine: { [weak self] in self?.engine },
                                                                 sessionPreparation: sessionPreparation,
                                                                 sessionWorkRunner: sessionWorkRunner)
    /// Media-services resets this engine was rebuilt after (`rebuildAfterMediaReset`).
    private(set) var mediaResetCount = 0
    /// Session settings applied in the gate's off-main prepare, before the
    /// configuration and every activation (`SoundEnvelope.makeHostEngine`: the
    /// r17 IO buffer). nil: none.
    private let sessionPreparation: (@Sendable () -> Void)?
    /// Where the gate runs its off-main session work (the prepare above, the
    /// route-change IO buffer). Production: `EngineStartGate.detachedSessionWork`.
    /// POOLHOLD: a device test that holds the prepare passes a dedicated thread.
    private let sessionWorkRunner: EngineStartGate.SessionWorkRunner

    private var appIsForeground = true
    private var pendingLifecyclePauseTask: Task<Void, Error>?

    private let log = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "PrimaeNative",
        category: "AudioEngine"
    )

    /// TEST-ONLY output tap. Armed ONLY when the process was launched with
    /// `-audioSignalProbe` (see `AudioSignalProbe`), so it is inert in the
    /// pilot artefact a child holds. It exists because every other audio
    /// assertion in the suite checks that `play()` was CALLED, which is a
    /// statement about intent rather than about the speaker: a failed
    /// engine start, an unresolved file or a muted route all pass those and
    /// leave the child in silence. This measures the samples.
    private let signalProbe = AudioSignalProbe()
    /// Non-nil when init failed to bring the audio stack up — VM toasts this
    /// at startup so a parent notices something is wrong instead of seeing
    /// the child poke a silent device. Stays nil after a healthy init.
    private(set) var initializationError: String? = nil

    /// SDK27: the launch start-up (configuration, activation, first start)
    /// has finished and `initializationError` is final.
    func settleStartup() async { await startGate.settle() }

    // MARK: - Debug accessors

    #if DEBUG
    var debugIsEngineRunning: Bool { engine.isRunning }
    var debugAppIsForeground: Bool { appIsForeground }
    #endif

    // MARK: - Init / deinit

    // Internal, not public (POOLHOLD): `sessionWorkRunner` is an internal type,
    // and nothing outside this module constructs an AudioEngine.
    init(sessionPreparation: (@Sendable () -> Void)? = nil,
         sessionWorkRunner: @escaping EngineStartGate.SessionWorkRunner = EngineStartGate.detachedSessionWork) {
        self.sessionPreparation = sessionPreparation
        self.sessionWorkRunner = sessionWorkRunner
        connectMainMixer()

        // ARM THE MEASUREMENT TAP HERE, not in `startIfNeeded`.
        //
        // MEASURED 2026-10-16, and it cost a whole diagnosis: `arm(on:)` refuses
        // when `engine.isRunning`, and its only caller was `startIfNeeded`,
        // which itself returns early when the engine is ALREADY running. So any
        // path that started the engine first — a warm-up, a pretest, a resume —
        // left the tap UNINSTALLED, and the probe reported
        // `nonSilent=0 total=0 peak=0.0` over audio the proctor could HEAR.
        // The red `MeasuredAudioUITests` was therefore a false failure caused by
        // its own instrument. Installing at construction is the one point that is
        // always before the first start (`installTap` after a start is the
        // documented crash), so the tap exists for every start path.
        if AudioSignalProbe.isArmedByLaunchArgument {
            signalProbe.arm(on: engine)
        }

        // SDK27 (2026-11-24, seat ruling 1): EVERY start of this engine —
        // this launch start, `startIfNeeded`, and the live voice's
        // `SourceNodeOutput` — goes through `startGate`, which configures the
        // session OFF the main thread and orders the start after iOS 27's
        // asynchronous `activate(options:)` has completed. No session call
        // blocks the main thread, and no synchronous start can overtake the
        // launch activation (measured on the iPad before the gate:
        // `engine.firstStart alreadyRunning=true` in both sound arms). A
        // failed activation is still logged (2026-09-15). A failed
        // configuration or FIRST start still surfaces the init toast; it now
        // lands after `init` returns, and the VM awaits `settleStartup()`
        // before reading it.
        startGate.onPrepareFailure = { [weak self] error in
            guard let self else { return }
            self.initializationError  = "Audio nicht verfügbar"
            self.log.error("AVAudioSession config failed: \(error.localizedDescription)")
        }
        startGate.onStartFailure = { [weak self] _ in
            guard let self else { return }
            if self.startGate.startCount == 0 {
                self.initializationError = "Ton konnte nicht gestartet werden"
            }
        }
        startGate.whenRunning()

        let key = ObjectIdentifier(self)

        // Tasks inherit @MainActor isolation from init context.
        // [weak self] is still correct — these tasks are long-lived observers.
        //
        // SDK27 (2026-11-24): the events come from iOS 27's didBecomeInactive /
        // resumptionRecommendation pair through `AudioSessionInterruption` (the
        // deprecated interruption notification and its InterruptionType /
        // InterruptionOptions payload are no longer read). One observer per
        // name, both ended with this one task (`AudioSessionInterruption.observe`),
        // so the observer store and `deinit` keep their shape; registered here,
        // synchronously.
        let interruptionTask = AudioSessionInterruption.observe(on: .default) { [weak self] event in
                    guard let self else { return false }
                    self.handleInterruption(event)
                    return true
        }

        let routeChangeTask = Task { [weak self] in
            for await notification in NotificationCenter.default.notifications(
                named: AVAudioSession.routeChangeNotification, object: nil
            ) {
                guard let self else { return }
                let reasonValue = (notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? NSNumber)?.uintValue
                self.handleRouteChangeValue(reason: reasonValue)
            }
        }

        Self.observerStore.withLock {
            $0[key] = (interruption: interruptionTask, routeChange: routeChangeTask)
        }
    }

    nonisolated deinit { AudioEngine.removeObservers(for: self) }

    /// Connects the CURRENT engine's main mixer to its output (init, and
    /// `rebuildAfterMediaReset`), so the graph is complete before any start
    /// and before the live voice attaches its node. Reading `mainMixerNode`
    /// is what makes the engine create the mixer and connect it to the output
    /// node; the r16 player and time-pitch unit that used to hang off it are
    /// gone (AUDIOPATH), so nothing else is attached here.
    private func connectMainMixer() {
        _ = engine.mainMixerNode
    }

    /// MEDIARESET (2026-11-29, R-038 media half): after
    /// `AVAudioSession.mediaServicesWereResetNotification` the media server
    /// has restarted and every AVAudio object the process held is invalid:
    /// the engine, its nodes, the taps, the session's configuration. Apple's
    /// guidance is to dispose of them and build new ones. Before this the app
    /// stayed silent until relaunched.
    ///
    /// Builds a fresh engine, re-arms the launch-armed probe tap on the new
    /// mixer (before any start, as `init` does), and runs the launch start-up
    /// again through `startGate`: its prepare re-applies the session
    /// configuration and the IO buffer before the activation, because the
    /// reset discarded both. In the background nothing starts: the next play
    /// starts the engine.
    ///
    /// Called by the live voice (`LiveSonificationAudio.handleMediaServicesReset`),
    /// which observes the notification, rebuilds the host FIRST and then
    /// re-attaches its own source node to the new graph: one observer, one
    /// order. The voice's node is the voice's to re-attach.
    func rebuildAfterMediaReset() {
        cancelPendingLifecycleWork()
        let old = engine
        // The dead graph's tap is forgotten, never removed: `removeTap` on a node the reset killed raises an
        // NSException (MEASURED on the iPad for the capture's own tap, 2026-11-29).
        signalProbe.forgetTap()
        old.stop()
        engine = AVAudioEngine()
        connectMainMixer()
        if AudioSignalProbe.isArmedByLaunchArgument {
            signalProbe.arm(on: engine)
        }
        mediaResetCount += 1
        log.notice("Media services were reset: audio graph rebuilt (\(self.mediaResetCount))")
        #if DEBUG || POPCAP
        PopCapture.armed?.event("engine.rebuilt", "count=\(mediaResetCount) foreground=\(appIsForeground)")
        #endif
        guard appIsForeground else { return }
        startGate.whenRunning()
    }

    /// The session configuration every engine needs: `.playback`, `.default`,
    /// `.interruptSpokenAudioAndMixWithOthers`.
    ///
    /// SDK27 (2026-11-24): set only when the session is not already
    /// configured this way. `setCategory` has no asynchronous form, and on the
    /// main thread WHILE the session is active it is a runtime "Hang Risk"
    /// (measured on the iPad: one per engine constructed into an active
    /// session). At a cold launch the session is inactive and unconfigured,
    /// so this still sets it there; an engine built into an identically
    /// configured session has nothing to change. The options compare EQUAL:
    /// `.interruptSpokenAudioAndMixWithOthers` is itself 0x11, i.e. it
    /// carries the `.mixWithOthers` bit (a first version subtracted
    /// `.mixWithOthers` and so never matched; measured on the iPad, the
    /// warning stayed at one per engine).
    nonisolated static func configureSessionIfNeeded(_ session: AVAudioSession = .sharedInstance()) throws {
        let configured = session.category == .playback && session.mode == .default
            && session.categoryOptions == .interruptSpokenAudioAndMixWithOthers
        guard !configured else { return }
        try session.setCategory(.playback, mode: .default, options: [.interruptSpokenAudioAndMixWithOthers])
    }

    /// Test-only: hand the measured output level for the window just ended
    /// to the log, where an XCUI test on a real device can read it. A
    /// no-op unless the probe was launch-armed, so the pilot artefact
    /// never logs this.
    func emitAudioSignalSummary(label: String) {
        guard AudioSignalProbe.isArmedByLaunchArgument else { return }
        signalProbe.emitSummary(label: label)
        signalProbe.reset()
    }

    /// Timer backing `startAudioSignalTicker`. Main-actor because the
    /// engine is, and because `emitSummary` is.
    private var signalTicker: Timer?

    /// TEST-ONLY: see `AudioControlling.startAudioSignalTicker` for why
    /// this exists. A no-op unless launch-armed, so the pilot artefact
    /// never runs a timer.
    func startAudioSignalTicker(intervalSeconds: TimeInterval,
                               label: @escaping @MainActor () -> String) {
        guard AudioSignalProbe.isArmedByLaunchArgument else { return }
        stopAudioSignalTicker()
        // The label closure is read on EVERY tick, so a window is labelled
        // with the phase that was actually running when it closed.
        let tickerLabel = label
        let timer = Timer(timeInterval: intervalSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.emitAudioSignalSummary(label: tickerLabel())

            }
        }
        // `.common` so the ticker keeps running while the child is
        // dragging: RunLoop.commonModes is what keeps a repeating timer
        // alive during scroll tracking, and this measures audio during
        // exactly that kind of interaction.
        RunLoop.main.add(timer, forMode: .common)
        signalTicker = timer
    }

    /// The latest measured `AUDIO-SIGNAL` line, for the XCUI test to read
    /// off the accessibility tree. See `AudioSignalProbe
    /// .latestSummaryLine` for why that is the channel.
    var latestAudioSignalSummary: String? { signalProbe.latestSummaryLine }

    /// TEST-ONLY: the engine's own state for the accessibility readout. A
    /// session that measured nothing and reported no route event left one
    /// question the probe could not answer — whether the engine could run at
    /// all — so the category and running state ride along with it. (The
    /// voice appends its own playback state; the host plays nothing itself.)
    var debugAudioStateSummary: String {
        let cat = AVAudioSession.sharedInstance().category.rawValue
        return "cat=\(cat) run=\(engine.isRunning)"
    }

    func stopAudioSignalTicker() {
        signalTicker?.invalidate()
        signalTicker = nil
    }

    /// Protocol r17: the live sonification node (`LiveSonificationAudio`)
    /// renders into THIS graph's main mixer, so it shares the session, the
    /// route and the measurement tap. Graph wiring only; called at
    /// construction (`SoundEnvelope.makeAudioEngine`) and, with a fresh node,
    /// after a media-services reset (`rebuildAfterMediaReset`).
    func attachLiveSonificationNode(_ node: AVAudioNode, format: AVAudioFormat) {
        engine.attach(node)
        do { try engine.connectNode(node, to: engine.mainMixerNode, format: format) } catch {
            log.error("Live sonification node connect failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Lifecycle

    /// Background: schedule the engine pause (0.2 s later, cancelled by a
    /// return to the foreground). The voice has already closed its gate.
    func suspendForLifecycle() {
        appIsForeground = false
        pendingSafeEnginePause()
    }

    /// Foreground. Recorded unconditionally (the 2026-09-15 stuck-false
    /// defect), and the suspend's pending engine pause dies (C3, AUDIO-6).
    /// The voice restarts the engine itself when it has something to sound.
    func resumeAfterLifecycle() {
        appIsForeground = true
        cancelPendingLifecycleWork()
    }

    func cancelPendingLifecycleWork() {
        pendingLifecyclePauseTask?.cancel()
        pendingLifecyclePauseTask = nil
    }

    public nonisolated var description: String { "<AudioEngine>" }
}

// MARK: - Private helpers

private extension AudioEngine {

    nonisolated static func removeObservers(for object: AnyObject) {
        let key   = ObjectIdentifier(object)
        let tasks = observerStore.withLock { $0.removeValue(forKey: key) }
        tasks?.interruption.cancel()
        tasks?.routeChange.cancel()
    }

    /// Starts the engine if it is not running (SDK27, seat ruling 1: through
    /// `startGate`, so the start always follows a completed activation).
    func startIfNeeded() {
        startGate.whenRunning()
    }

    /// The host side of an interruption. The voice observes the same pair and
    /// closes or re-opens its own gate (`LiveSonificationAudio.handleInterruption`).
    ///  - `.began`: the engine pauses 0.2 s later.
    ///  - `.ended(shouldResume: true)`: a paused engine is started again
    ///    (through `startGate`), so a voice that resumes finds it running.
    func handleInterruption(_ event: AudioSessionInterruption) {
        switch event {
        case .began:
            pendingSafeEnginePause()
        case .ended(let shouldResume):
            if shouldResume { startIfNeeded() }
        }
    }

    func pendingSafeEnginePause() {
        cancelPendingLifecycleWork()
        pendingLifecyclePauseTask = Task { [weak self] in
            try await Task.sleep(for: .seconds(0.2))
            guard let self, !Task.isCancelled else { return }
            self.engine.pause()
        }
    }

    /// A lost output (headphones unplugged) cancels a pending engine pause;
    /// the voice stops its own sound on the same notification. Every other
    /// reason: nothing (the host has no playback of its own to resume).
    func handleRouteChangeValue(reason reasonValue: UInt?) {
        guard let reasonValue,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue),
              reason == .oldDeviceUnavailable else { return }
        cancelPendingLifecycleWork()
    }
}
