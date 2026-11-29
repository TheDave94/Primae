import Foundation

@MainActor
protocol AudioControlling: AnyObject {
    func loadAudioFile(named fileName: String, autoplay: Bool)
    func setAdaptivePlayback(speed: Float, horizontalBias: Float)
    /// Height → pitch drive (pen Y → pitch, in cents relative to the
    /// sound's recorded pitch). Called on the per-tick coupling path for
    /// every arm `PitchCoupling.scope` covers: from protocol r26 the
    /// default `.both` means the spatial AND phoneme arms (r17-r25 spatial
    /// only); the silent arm never invokes it. The phoneme demonstration
    /// resets it to 0. Default implementation is a no-op —
    /// only pitch-capable engines opt in (see AudioEngine+SpatialPitch).
    func setSpatialPitch(cents: Float)
    /// R18 slice 4 (distance dimension): the live voice's output level in dB
    /// (<= 0; 0 = r17) and low-pass cutoff in Hz (>= `StrokeTone.bypassHz` =
    /// no filter = r17), both smoothed by the kernel (R20: time constants in seconds, `StageSmoothing`). Written ONLY
    /// when a Klang-Dimensionen switch is on. Requirements here, not
    /// extension-only (the dispatch trap recorded below); no-op defaults.
    func setStrokeLevel(gainDB: Float)
    func setStrokeLowpass(cutoffHz: Float)
    /// R18 slice 5 (direction dimension): true silences the voice (smoothed)
    /// while the gate stays open, so the sound returns when the pen turns
    /// forward again.
    func setStrokeMute(_ muted: Bool)
    /// R18 slice 6: linear output gain from the Pencil's force, 0...1 (1 = unchanged). Declared as a requirement
    /// (see `setSpatialPitch`) so the live voice is reached dynamically; default is a no-op.
    func setPressureGain(_ gain: Float)
    /// R18DIM slice 7: amplitude roughness 0...1 (dysfluency). Requirement + extension no-op default, as `setSpatialPitch`.
    func setRoughness(_ amount: Float)
    /// Slice 8 try-out strengths, captured once by the view model; defaults reproduce the slice-7 render.
    func setRoughnessTuning(depth: Float, frequencyHz: Float)
    func play()
    /// Play with a short linear fade-IN, so a demonstration does not start
    /// at full volume (2026-10-02, proctor's device run: "not stop too
    /// abruptly" — the fade-OUT half already existed as `fadeOutSeconds`,
    /// but `play()` restored `player.volume` to full in one step, so every
    /// sound began with a click).
    ///
    /// Default implementation calls `play()` unchanged, so every stub and
    /// test double keeps its current behaviour without opting in.
    func play(fadeInSeconds: TimeInterval)
    func stop()
    /// ENV3: stop with a SHORT raised-cosine fade (the letter's last stroke reached its end). Default: the ordinary `stop()`.
    func stop(fadeOutSeconds: TimeInterval)
    func restart()
    /// RENDERFREEZE2 (2026-11-28): calls `ready` on the main actor once `fileName` can sound at once: at once when
    /// nothing has to be prepared, else once its renderer is built (the live voice builds it off the main thread).
    /// The study's observe demonstration starts the dot and the sound together only then, so the sound tracks the
    /// dot from its first frame. Declared as a requirement (the dispatch trap below); default: `ready()` at once.
    func whenRendererReady(forFile fileName: String, _ ready: @escaping @MainActor () -> Void)
    /// RENDERFREEZE2: `fileName` is the next one a load will ask for (the session's next letter): the launch
    /// prewarm builds its renderer before the others it has not built yet. Default: nothing to prepare.
    func prioritizeRenderer(forFile fileName: String)
    func suspendForLifecycle()
    func resumeAfterLifecycle()
    func cancelPendingLifecycleWork()
    /// MEDIARESET (2026-11-29): rebuild the audio graph after
    /// `AVAudioSession.mediaServicesWereResetNotification` (every AVAudio
    /// object is dead then). A requirement, not extension-only, for the
    /// dispatch trap recorded below: the live voice calls it on its host
    /// through this existential, and only `AudioEngine` implements it.
    func rebuildAfterMediaReset()

    // MARK: - Test-only measurement hooks
    //
    // DECLARED AS REQUIREMENTS HERE, NOT EXTENSION-ONLY, and that is
    // load-bearing rather than stylistic. MEASURED 2026-10-02: declared
    // only in the extension below, a probe call on an
    // `AudioControlling`-typed value was statically dispatched to the
    // no-op default, so `AudioEngine`'s real implementation was NEVER
    // reached. The probe compiled, `strings` found it in the shipped
    // framework, and it still wrote nothing on any device run. A silent
    // default then reads as "the code is fine, the audio is quiet" -
    // exactly the conclusion this instrument exists to disprove.
    //
    // Same trap `setSpatialPitch`'s comment below already records; these
    // four repeated it. An extension member is dispatched statically, so a
    // conformer's own implementation is invisible through the existential.
    //
    // Defaults stay in the extension so no test double has to change.
    func emitAudioSignalSummary(label: String)
    /// `label` is a CLOSURE so the phase is read on every tick, not frozen
    /// at the moment the ticker starts.
    ///
    /// MEASURED (2026-10-02): passing a `String` froze the label, so after a
    /// phase transition every window still reported the FIRST phase. A
    /// freeWrite window was logged as `observe`, which made a per-phase
    /// assertion impossible and would have mislabelled the export. The
    /// phase changes underneath a running ticker — that is the whole
    /// reason the ticker exists.
    func startAudioSignalTicker(intervalSeconds: TimeInterval, label: @escaping @MainActor () -> String)
    func stopAudioSignalTicker()
    /// Latest measured `AUDIO-SIGNAL` line; nil before the first window.
    var latestAudioSignalSummary: String? { get }

    /// Non-nil when audio failed to initialise; the VM surfaces this as
    /// a startup toast so silent failure is visible. No protocol default
    /// is provided so conformers must spell out their state explicitly.
    var initializationError: String? { get }

    /// SDK27 (2026-11-24): returns once the start-up begun at construction
    /// (session configuration, asynchronous activation, first engine start)
    /// has finished, so `initializationError` is final. Before SDK27 the
    /// launch start was synchronous and the error was set when `init`
    /// returned; now a failed configuration or first start lands later, and
    /// the VM awaits this before it reads the error for the start-up toast.
    func settleStartup() async

    /// TEST-ONLY: the engine's own state, for the accessibility readout —
    /// session category, whether the engine is running, playback state and
    /// whether a file is loaded. Exists because a silent session had NO
    /// route event and NO measurement: the question was whether the engine
    /// could run at all, which only the engine can answer.
    var debugAudioStateSummary: String { get }
}

extension AudioControlling {
    /// No start-up to wait for (test doubles, `SilentAudio`).
    func settleStartup() async {}

    /// No graph to rebuild (test doubles, `SilentAudio`, the live voice itself).
    func rebuildAfterMediaReset() {}

    /// No-op default so non-pitch conformers (test doubles, previews)
    /// satisfy the requirement without change. Declared as a protocol
    /// REQUIREMENT above (not extension-only) so conformers that do
    /// implement it — AudioEngine — are reached via dynamic dispatch.
    func setSpatialPitch(cents: Float) {}
    func setStrokeLevel(gainDB: Float) {}
    func setStrokeLowpass(cutoffHz: Float) {}
    func setStrokeMute(_ muted: Bool) {}

    /// No-op default (R18 slice 6): only the live voice scales its output.
    func setPressureGain(_ gain: Float) {}

    /// R18DIM slice 7: only the live voice renders roughness.
    func setRoughness(_ amount: Float) {}
    func setRoughnessTuning(depth: Float, frequencyHz: Float) {}

    /// Default fade-IN: just play. Every conformer except AudioEngine
    /// (the only one with a volume ramp to drive) gets this, so adding the
    /// fade did not force a change on a single test double.
    func play(fadeInSeconds: TimeInterval) { play() }

    /// Default letter-end stop: the ordinary stop (only the live voice implements the short fade).
    func stop(fadeOutSeconds: TimeInterval) { stop() }

    /// Nothing to prepare (test doubles, `SilentAudio`, the r16 engine): ready at once.
    func whenRendererReady(forFile fileName: String, _ ready: @escaping @MainActor () -> Void) { ready() }
    func prioritizeRenderer(forFile fileName: String) {}

    /// TEST-ONLY: report measured output level for the window just ended,
    /// tagged with `label` (the phase). Default no-op so nothing but the
    /// real engine carries it. This exists because "was there sound" must
    /// be answered by SAMPLES, not by whether `play()` was called.
    func emitAudioSignalSummary(label: String) {}

    /// TEST-ONLY: start emitting a measured summary every `intervalSeconds`
    /// until told to stop.
    ///
    /// Added after MEASURED silence on the device: the transition-only
    /// emission never fired during a 16-second observe phase, because a
    /// phase that does not END has no boundary to report at. The proctor's
    /// complaint was about audio DURING a phase, so the instrument has to
    /// report during one. A ticker also yields a time series rather than
    /// one number per boundary, which is what makes "it went quiet halfway
    /// through" visible.
    ///
    /// `label` is a plain String rather than an autoclosure: it is captured
    /// by the timer, and a non-escaping autoclosure cannot cross into it.
    ///
    /// Extension default: a no-op, so no test double is forced to change.
    func startAudioSignalTicker(intervalSeconds: TimeInterval,
                                label: @escaping @MainActor () -> String) {}
    func stopAudioSignalTicker() {}

    /// Default: nothing to say. Only the real engine reports state.
    var debugAudioStateSummary: String { "" }

    /// Latest measured `AUDIO-SIGNAL` line; nil before the first window.
    var latestAudioSignalSummary: String? { nil }
}
