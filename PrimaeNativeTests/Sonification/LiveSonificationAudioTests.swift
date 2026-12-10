// LiveSonificationAudioTests.swift
// PrimaeNativeTests — protocol r17 (2026-11-03)
//
// The main-actor half of the live voice: the r16 `AudioEngine` semantics,
// re-derived (BRIEF-r17 item 6). Each case drives the same entry points the
// view model, the playback controller and the session notifications drive,
// with a fake engine output (AVAudioEngine cannot run on the simulator) and
// the REAL kernel, which is then rendered offline so "sounds" means samples,
// not a flag. Interruption, route change, headphone unplug (r16 B1: the view
// model makes it an interruption; here the engine's own `.oldDeviceUnavailable`
// stop), background/foreground, letter change, arm change.

import Testing
import Foundation
import AVFoundation
@testable import PrimaeNative

@MainActor
final class FakeLiveOutput: LiveSonificationOutput {
    var isRunning = true
    var canStart = true
    var startCalls = 0
    var pan: Float = 0
    /// SDK27: when true, a start is HELD (as `EngineStartGate` holds it for
    /// the asynchronous activation) until `completeStart()`.
    var deferStart = false
    private var waiting: [@MainActor () -> Void] = []
    func startIfNeeded(then: (@MainActor () -> Void)?) {
        if isRunning { then?(); return }
        startCalls += 1
        guard canStart else { return }
        if deferStart { if let then { waiting.append(then) }; return }
        isRunning = true
        then?()
    }
    /// The held start completes: the engine runs, then the continuations, in order.
    func completeStart() {
        isRunning = true
        let w = waiting; waiting = []
        for f in w { f() }
    }
    func setPan(_ pan: Float) { self.pan = pan }
    /// SDK27: the session work the voice hands over (route-change IO buffer); held, not run.
    var sessionWorkCalls = 0
    func performSessionWork(_ work: @escaping @Sendable () -> Void) { sessionWorkCalls += 1 }
}

/// Records every host call the voice makes. A `LiveSonificationHost`, as the production host is: the host role has no
/// load / play / stop / restart / rate member, so the spy cannot record one (AUDIOPATH).
@MainActor
final class HostSpy: LiveSonificationHost {
    var calls: [String] = []
    var initializationError: String? { nil }
    func settleStartup() async { calls.append("settle") }
    func suspendForLifecycle() { calls.append("suspend") }
    func resumeAfterLifecycle() { calls.append("resume") }
    func cancelPendingLifecycleWork() { calls.append("cancelPending") }
    func rebuildAfterMediaReset() { calls.append("mediaReset") }
    func emitAudioSignalSummary(label: String) { calls.append("probe.emit") }
    func startAudioSignalTicker(intervalSeconds: TimeInterval, label: @escaping @MainActor () -> String) { calls.append("probe.start") }
    func stopAudioSignalTicker() { calls.append("probe.stop") }
    var latestAudioSignalSummary: String? { nil }
    var debugAudioStateSummary: String { "" }
}

@Suite("r17 live voice: r16 semantics re-derived", .isolatedDefaults)
@MainActor struct LiveSonificationAudioTests {

    static let sr = LiveSonificationKernel.referenceSampleRate
    typealias Reason = AVAudioSession.RouteChangeReason

    /// Synthetic 200 Hz voiced tone, 1 s.
    static func tone(_ key: String, hz: Double = 200) -> SonificationSource {
        let n = Int(sr)
        let s = (0..<n).map { i -> Float in
            let t = Double(i) / sr
            return Float(0.3 * sin(2 * .pi * hz * t) + 0.1 * sin(4 * .pi * hz * t))
        }
        return SonificationSource(key: key, samples: s, kind: .voicedPhoneme, gain: 1)
    }

    struct Rig {
        let voice: LiveSonificationAudio
        let output: FakeLiveOutput
        let host: HostSpy
        var kernel: LiveSonificationKernel { voice.kernel }

        init(fade: TimeInterval = 0.05) {
            output = FakeLiveOutput()
            host = HostSpy()
            let sources = ["a": LiveSonificationAudioTests.tone("a"), "m": LiveSonificationAudioTests.tone("m", hz: 150)]
            voice = LiveSonificationAudio(host: host, output: output, kernel: LiveSonificationKernel(),
                                          fadeOutSeconds: fade, observeSession: false,
                                          resolve: { name, _ in sources[name] })
        }

        /// Renders `seconds` and returns the RMS of the last 50 ms (0 = silent).
        func sound(_ seconds: Double = 0.15) -> Double {
            let n = Int(seconds * LiveSonificationAudioTests.sr)
            var y = [Float](repeating: 0, count: n)
            var pos = 0
            y.withUnsafeMutableBufferPointer { b in
                while pos < n { let k = min(256, n - pos); kernel.render(into: b.baseAddress! + pos, frames: k); pos += k }
            }
            return SonificationMetrics.rms(y[(n - Int(0.05 * LiveSonificationAudioTests.sr))...])
        }
    }

    /// Waits out the 50 ms fade, then until the fade's main-actor task has
    /// actually run (on a loaded device the main actor can be busy for
    /// seconds; a fixed sleep raced it — measured on the iPad, 2026-11-03).
    static func waitPastFade(_ r: Rig) async {
        try? await Task.sleep(for: .milliseconds(200))
        for _ in 0..<400 where r.voice.isFadingOut { try? await Task.sleep(for: .milliseconds(25)) }
    }

    @Test("load + play sounds; stop fades, then discards the file: a play without a load is silent (r16)")
    func playStopDiscards() async {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: false)
        #expect(r.sound() == 0, "a load without autoplay must not sound")
        r.voice.play()
        #expect(r.voice.isPlaying)
        #expect(r.sound() > 0.01)
        r.voice.stop()
        #expect(r.voice.isFadingOut, "a stop while sounding must fade (fadeOutSeconds)")
        await Self.waitPastFade(r)
        #expect(r.voice.loadedKey == nil, "the fade's end must discard the loaded file")
        #expect(r.sound() == 0)
        r.voice.play()
        #expect(!r.voice.isPlaying, "play() without a load must be a no-op, as AudioEngine's")
        #expect(r.sound() == 0)
    }

    @Test("autoplay load sounds at once (the observe demonstration path)")
    func autoplay() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        #expect(r.voice.isPlaying)
        #expect(r.sound() > 0.01)
    }

    @Test("a missing file changes nothing")
    func missingFile() {
        let r = Rig()
        r.voice.loadAudioFile(named: "nope", autoplay: true)
        #expect(r.voice.loadedKey == nil)
        #expect(!r.voice.isPlaying)
    }

    @Test("interruption: began keeps the file and the intent; ended + shouldResume resumes")
    func interruptionResumes() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: false)
        r.voice.play()
        _ = r.sound()
        r.voice.handleInterruption(.began)
        #expect(!r.voice.isPlaying)
        #expect(r.voice.loadedKey == "a", "an interruption must not discard the file")
        #expect(r.voice.shouldResumePlayback)
        #expect(r.sound() == 0, "sound during an interruption")
        #expect(!r.host.calls.contains("cancelPending"), "the host's engine pause must stand during an interruption")
        r.voice.handleInterruption(.ended(shouldResume: true))
        #expect(r.voice.isPlaying)
        #expect(r.sound() > 0.01, "no sound after the interruption ended with shouldResume")
    }

    @Test("interruption: ended WITHOUT shouldResume stays silent until the next play")
    func interruptionWithoutResume() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        r.voice.handleInterruption(.began)
        r.voice.handleInterruption(.ended(shouldResume: false))
        #expect(!r.voice.isPlaying)
        #expect(r.sound() == 0)
        r.voice.play()
        #expect(r.sound() > 0.01, "an explicit play after the interruption must sound (R5)")
    }

    @Test("C2: an interruption that begins during a stop fade does not bring the sound back")
    func interruptionDuringFade() async {
        let r = Rig(fade: 0.4)
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        r.voice.stop()
        #expect(r.voice.isFadingOut)
        r.voice.handleInterruption(.began)
        r.voice.handleInterruption(.ended(shouldResume: true))
        #expect(!r.voice.isPlaying, "the faded stop came back after the interruption")
        #expect(r.sound(0.6) == 0)
    }

    @Test("route: a lost output (headphones unplugged) stops the sound")
    func unplugStops() async {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        r.voice.handleRouteChange(reasonRawValue: Reason.oldDeviceUnavailable.rawValue)
        #expect(!r.kernel.gateRequested)
        await Self.waitPastFade(r)
        #expect(!r.voice.isPlaying)
        #expect(r.voice.loadedKey == nil)
        #expect(r.sound() == 0)
    }

    @Test("route: a new device while sounding keeps the sound and does NOT restart it")
    func newDeviceWhileSounding() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        let starts = r.kernel.starts
        r.voice.handleRouteChange(reasonRawValue: Reason.newDeviceAvailable.rawValue)
        #expect(r.sound() > 0.01)
        #expect(r.kernel.starts == starts, "a route change restarted a sounding voice")
    }

    @Test("route: every route change hands the IO buffer to the output's session work (off the main thread), never inline")
    func routeChangeHandsIOBufferToSessionWork() {
        let r = Rig()
        r.voice.handleRouteChange(reasonRawValue: Reason.routeConfigurationChange.rawValue)
        r.voice.handleRouteChange(reasonRawValue: nil)
        #expect(r.output.sessionWorkCalls == 2)
    }

    @Test("R-038: an engine configuration change while sounding restarts the engine it stopped; while idle it starts nothing")
    func configurationChangeRestartsTheStoppedEngine() async throws {
        let center = NotificationCenter()
        let output = FakeLiveOutput()
        let src = Self.tone("a")
        let voice = LiveSonificationAudio(host: HostSpy(), output: output, kernel: LiveSonificationKernel(),
                                          fadeOutSeconds: 0.05, observeSession: true,
                                          notificationCenter: center,
                                          resolve: { name, _ in name == "a" ? src : nil })
        voice.loadAudioFile(named: "a", autoplay: true)
        #expect(voice.isPlaying)
        // AVAudioEngine stops ITSELF on a configuration change, then posts it.
        output.isRunning = false
        let starts = output.startCalls
        center.post(name: .AVAudioEngineConfigurationChange, object: nil)
        for _ in 0..<200 where output.startCalls == starts { try await Task.sleep(for: .milliseconds(10)) }
        #expect(output.startCalls == starts + 1, "a sounding voice's stopped engine was not restarted")
        #expect(output.isRunning)
        #expect(voice.isPlaying)
        #expect(voice.kernel.gateRequested)

        // Idle: the next play starts the engine; the change itself starts nothing.
        output.isRunning = false
        voice.stop()
        #expect(!voice.isPlaying)
        let idleStarts = output.startCalls
        center.post(name: .AVAudioEngineConfigurationChange, object: nil)
        try await Task.sleep(for: .milliseconds(200))
        #expect(output.startCalls == idleStarts, "a configuration change while idle started the engine")
        #expect(!output.isRunning)
    }

    /// The fresh outputs a reset handed the voice, in order.
    final class ReattachLog { var outputs: [FakeLiveOutput] = []; var kernels: [LiveSonificationKernel] = [] }

    @Test("MEDIARESET: a media-services reset rebuilds the host, then re-attaches the voice, and resumes only a sounding voice")
    func mediaServicesResetRebuildsReattachesAndResumes() async throws {
        let center = NotificationCenter()
        let host = HostSpy()
        let log = ReattachLog()
        let src = Self.tone("a")
        let kernel = LiveSonificationKernel()
        let voice = LiveSonificationAudio(host: host, output: FakeLiveOutput(), kernel: kernel,
                                          fadeOutSeconds: 0.05, observeSession: true,
                                          notificationCenter: center,
                                          reattachOutput: { _, k in
                                              host.calls.append("reattach")
                                              log.kernels.append(k)
                                              // The rebuilt engine is not running yet: the voice must start it.
                                              let fresh = FakeLiveOutput()
                                              fresh.isRunning = false
                                              // The start is held, as the start gate holds it for the activation.
                                              fresh.deferStart = true
                                              log.outputs.append(fresh)
                                              return fresh
                                          },
                                          resolve: { name, _ in name == "a" ? src : nil })
        func sounds() -> Double {
            let n = Int(0.15 * Self.sr)
            var y = [Float](repeating: 0, count: n)
            var pos = 0
            y.withUnsafeMutableBufferPointer { b in
                while pos < n { let k = min(256, n - pos); voice.kernel.render(into: b.baseAddress! + pos, frames: k); pos += k }
            }
            return SonificationMetrics.rms(y[(n - Int(0.05 * Self.sr))...])
        }
        voice.loadAudioFile(named: "a", autoplay: true)
        #expect(voice.isPlaying)
        #expect(sounds() > 0.01, "precondition: the voice sounds before the reset")

        // Sounding: host rebuilt FIRST, then the voice re-attached to it, then the new engine started and the voice re-opened.
        center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        for _ in 0..<200 where voice.mediaResets == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(voice.mediaResets == 1, "the reset notification was not handled")
        #expect(host.calls.filter { $0 == "mediaReset" || $0 == "reattach" } == ["mediaReset", "reattach"],
                "the host must be rebuilt before the voice re-attaches: \(host.calls)")
        let fresh = try #require(log.outputs.first, "the voice did not re-attach an output")
        #expect(voice.output === fresh, "the voice still drives the output the reset killed")
        #expect(fresh.startCalls == 1, "a sounding voice must start the rebuilt engine")
        #expect(!voice.isPlaying, "nothing sounds before the rebuilt engine runs")
        // The rebuilt engine renders BEFORE the resume continuation runs (measured on the iPad): that render applies
        // the reset's close as the kernel's 20 ms duck, and the re-open lands inside it.
        let duck = UnsafeMutablePointer<Float>.allocate(capacity: 256)
        defer { duck.deallocate() }
        voice.kernel.render(into: duck, frames: 256)
        fresh.completeStart()
        #expect(fresh.isRunning)
        #expect(voice.isPlaying, "a sounding voice must resume after the reset")
        #expect(voice.kernel.gateRequested)
        #expect(log.kernels.count == 1 && log.kernels[0] === kernel,
                "the SAME kernel must go onto the new graph (its slots and controls survive)")
        #expect(sounds() > 0.01, "the resumed voice renders nothing")

        // Idle: the reset still rebuilds and re-attaches, but opens nothing and starts nothing.
        voice.stop()
        for _ in 0..<400 where voice.isFadingOut || voice.isPlaying { try await Task.sleep(for: .milliseconds(25)) }
        #expect(!voice.isPlaying)
        center.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        for _ in 0..<200 where voice.mediaResets == 1 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(voice.mediaResets == 2)
        #expect(host.calls.filter { $0 == "mediaReset" }.count == 2)
        let idleFresh = try #require(log.outputs.count == 2 ? log.outputs[1] : nil)
        #expect(voice.output === idleFresh)
        #expect(idleFresh.startCalls == 0, "a reset while idle started the engine from the voice")
        #expect(!voice.isPlaying)
        #expect(!voice.kernel.gateRequested)
        #expect(sounds() == 0, "an idle voice sounds after a reset")
    }

    /// R-037/087/089/095. Until AUDIOPATH (2026-11-30) this was a runtime spy check that the voice never called the
    /// host's player path. The player path is DELETED and the host is typed `LiveSonificationHost`, so such a call no
    /// longer compiles; what is left to pin at run time: (1) `AudioEngine` is not an arm sound at all (it does not
    /// conform to `AudioControlling`: re-adding a player path through that protocol turns this RED), and (2) the voice,
    /// driven through every arm-sound entry point, still reaches its host (the spy is wired) and only through the
    /// host role. Mutation: `extension AudioEngine: AudioControlling` with stub player members - RED (iPad, 2026-11-30).
    @Test("R-037/087/089/095: the host has no player path; the voice reaches it only through the host role")
    func hostPlayerPathIsNeverDriven() async {
        let hostType: Any.Type = AudioEngine.self
        #expect(!(hostType is any AudioControlling.Type),
                "AudioEngine conforms to AudioControlling again: the host carries an arm-sound (player) path")
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        r.voice.setAdaptivePlayback(speed: 1.5, horizontalBias: 0.2)
        r.voice.play()
        r.voice.play(fadeInSeconds: 0.1)
        r.voice.restart()
        r.voice.handleRouteChange(reasonRawValue: Reason.newDeviceAvailable.rawValue)
        r.voice.handleInterruption(.began)
        r.voice.handleInterruption(.ended(shouldResume: true))
        r.voice.suspendForLifecycle()
        r.voice.resumeAfterLifecycle()
        r.voice.stop(fadeOutSeconds: 0.05)
        r.voice.loadAudioFile(named: "m", autoplay: false)
        r.voice.play()
        r.voice.stop()
        await Self.waitPastFade(r)
        #expect(r.host.calls.contains("suspend") && r.host.calls.contains("resume"),
                "the spy saw no lifecycle call: the host is not wired (\(r.host.calls))")
        let hostRole: Set<String> = ["settle", "suspend", "resume", "cancelPending", "mediaReset",
                                     "probe.emit", "probe.start", "probe.stop"]
        #expect(r.host.calls.allSatisfy(hostRole.contains), "host calls: \(r.host.calls)")
    }

    @Test("route: a new device while idle starts nothing")
    func newDeviceWhileIdle() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: false)
        r.voice.handleRouteChange(reasonRawValue: Reason.newDeviceAvailable.rawValue)
        #expect(!r.voice.isPlaying)
        #expect(r.sound() == 0)
    }

    @Test("background closes the gate; foreground re-opens it when it was playing")
    func lifecycle() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        r.voice.suspendForLifecycle()
        #expect(!r.voice.isPlaying)
        #expect(r.host.calls.contains("suspend"), "the host must schedule its engine pause")
        #expect(r.sound() == 0)
        r.output.isRunning = false          // the host paused the engine
        r.voice.resumeAfterLifecycle()
        #expect(r.output.startCalls == 1, "the voice must restart the paused engine")
        #expect(r.voice.isPlaying)
        #expect(r.sound() > 0.01)
    }

    @Test("C3: a foreground return with nothing loaded opens nothing and clears the intent")
    func lifecycleWithNothingLoaded() {
        let r = Rig()
        r.voice.suspendForLifecycle()
        r.voice.resumeAfterLifecycle()
        #expect(r.host.calls.contains("resume"))
        #expect(!r.voice.shouldResumePlayback)
        #expect(!r.voice.isPlaying)
        #expect(r.sound() == 0)
    }

    @Test("SDK27: a play while the engine is still starting sounds once it runs; an earlier load does not cancel it")
    func playWhileStartingSoundsOnceRunning() {
        let r = Rig()
        r.output.isRunning = false
        r.output.deferStart = true
        r.voice.loadAudioFile(named: "a", autoplay: false)
        r.voice.play()
        #expect(!r.voice.isPlaying, "nothing can sound before the engine runs")
        #expect(!r.kernel.gateRequested)
        r.output.completeStart()
        #expect(r.voice.isPlaying, "the play that arrived during the start was dropped")
        #expect(r.kernel.gateRequested)
        #expect(r.sound() > 0.01)
    }

    @Test("SDK27: a stop while the engine is still starting wins over the play before it")
    func stopWhileStartingWins() {
        let r = Rig()
        r.output.isRunning = false
        r.output.deferStart = true
        r.voice.loadAudioFile(named: "a", autoplay: true)
        r.voice.stop()
        r.output.completeStart()
        #expect(!r.voice.isPlaying, "a stopped voice sounded once the engine came up")
        #expect(r.sound() == 0)
    }

    @Test("SDK27: a foreground return while the engine is still starting re-opens once it runs")
    func lifecycleResumeWhileStarting() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        r.voice.suspendForLifecycle()
        r.output.isRunning = false
        r.output.deferStart = true
        r.voice.resumeAfterLifecycle()
        #expect(!r.voice.isPlaying)
        r.output.completeStart()
        #expect(r.voice.isPlaying)
        #expect(r.sound() > 0.01)
    }

    @Test("an engine that cannot start opens nothing")
    func engineCannotStart() {
        let r = Rig()
        r.output.isRunning = false
        r.output.canStart = false
        r.voice.loadAudioFile(named: "a", autoplay: true)
        #expect(!r.voice.isPlaying)
        #expect(!r.kernel.gateRequested)
    }

    @Test("letter change: loading another letter's file while sounding ends it (the stop fade); the next play is the new file")
    func letterChange() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        r.voice.loadAudioFile(named: "m", autoplay: false)
        #expect(!r.kernel.gateRequested, "the old letter kept sounding after the new letter's load")
        #expect(r.voice.loadedKey == "m")
        #expect(r.sound() == 0)
        r.voice.play()
        #expect(r.sound() > 0.01)
    }

    /// Renders `seconds` of the voice and returns every sample.
    static func render(_ r: Rig, _ seconds: Double) -> [Float] {
        let n = Int(seconds * sr)
        var y = [Float](repeating: 0, count: n)
        var pos = 0
        y.withUnsafeMutableBufferPointer { b in
            while pos < n { let k = min(256, n - pos); r.kernel.render(into: b.baseAddress! + pos, frames: k); pos += k }
        }
        return y
    }

    /// The letter switch as the view model performs it (`load(letter:)`: the new letter's file without autoplay,
    /// then `playback.request(.idle)`, which reaches `stop()`), while `from` is sounding, with the production stop
    /// fade (0.4 s). Returns the 0.6 s after the switch.
    static func switchWhileSounding(from: String, to: String) -> [Float] {
        let r = Rig(fade: 0.4)
        r.voice.loadAudioFile(named: from, autoplay: true)
        _ = render(r, 0.3)
        r.voice.loadAudioFile(named: to, autoplay: false)
        r.voice.stop()
        return render(r, 0.6)
    }

    static func windowRMS(_ y: [Float], from t0: Double, to t1: Double) -> Double {
        SonificationMetrics.rms(y[Int(t0 * sr)..<Int(t1 * sr)])
    }

    @Test("FOLLOWUP-r31: a letter switch while sounding ends the sound with the stop fade in both arms (phoneme: another slot; spatial: the same slot)")
    func letterSwitchFadesLikeTheSharedSlot() {
        let phoneme = Self.switchWhileSounding(from: "a", to: "m")   // the phoneme arm: each letter its own file and slot
        let spatial = Self.switchWhileSounding(from: "a", to: "a")   // the spatial arm: one shared carrier
        let start = Self.windowRMS(spatial, from: 0, to: 0.02)
        #expect(start > 0.05, "the reference switch must start from a sounding voice")
        // The stop fade is linear over 0.4 s: at 0.15-0.2 s the gain is still about 0.5-0.6.
        let mid = Self.windowRMS(phoneme, from: 0.15, to: 0.2)
        #expect(mid > 0.3 * start, "the phoneme arm's letter switch cut the sound (rms \(mid) at 0.15-0.2 s, start \(start))")
        // The same envelope as the shared slot's, window by window.
        var t = 0.0
        while t < 0.4 {
            let p = Self.windowRMS(phoneme, from: t, to: t + 0.05), s = Self.windowRMS(spatial, from: t, to: t + 0.05)
            #expect(abs(p - s) <= 0.1 * max(s, 1e-3) + 1e-4, "envelope differs at \(t) s: phoneme \(p), spatial \(s)")
            t += 0.05
        }
        #expect(Self.windowRMS(phoneme, from: 0.45, to: 0.6) == 0, "the fade must end in silence")
    }

    @Test("FOLLOWUP-r31: a play right after a switch crosses over to the new file at once (the open outranks the fade)")
    func switchThenPlayStartsTheNewFile() {
        let r = Rig(fade: 0.4)
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = Self.render(r, 0.3)
        r.voice.loadAudioFile(named: "m", autoplay: true)
        #expect(r.voice.isPlaying)
        #expect(r.kernel.requestedSlot != LiveSonificationKernel.noSlot)
        let y = Self.render(r, 0.3)
        // WHICH file sounds: "m" is a 150 Hz tone, "a" 200 Hz (`Rig`). Count rising zero crossings over the last
        // 0.1 s, after the crossover: about 15 for m, about 20 for a.
        let tail = Array(y[Int(0.2 * Self.sr)...])
        #expect(SonificationMetrics.rms(tail[...]) > 0.05, "the new file must sound")
        let rising = (1..<tail.count).filter { tail[$0 - 1] < 0 && tail[$0] >= 0 }.count
        #expect((13...17).contains(rising), "the 150 Hz file must sound, not the 200 Hz one: \(rising) rising crossings in 0.1 s")
    }

    /// R072FIX. Mutation check: move the switch's close back after `source(named:)` / `slot(for:)` in
    /// `loadAudioFile` — RED (the gate is still open while the new file resolves).
    @Test("R072FIX: a switch closes the sounding voice BEFORE the new file is resolved and its renderer built")
    func switchClosesBeforeTheNewFileResolves() {
        var gateOpenAtResolve: [String: Bool] = [:]
        var kernelRef: LiveSonificationKernel?
        let sources = ["a": Self.tone("a"), "m": Self.tone("m", hz: 150)]
        let kernel = LiveSonificationKernel()
        kernelRef = kernel
        let voice = LiveSonificationAudio(host: HostSpy(), output: FakeLiveOutput(), kernel: kernel,
                                          fadeOutSeconds: 0.4, observeSession: false,
                                          sourceKey: { $0 },
                                          resolve: { name, _ in
                                              gateOpenAtResolve[name] = kernelRef?.gateRequested ?? false
                                              return sources[name]
                                          })
        voice.loadAudioFile(named: "a", autoplay: true)
        #expect(kernel.gateRequested, "precondition: a sounds")
        voice.loadAudioFile(named: "m", autoplay: false)
        #expect(gateOpenAtResolve["m"] == false,
                "the old sound was still open while the new file resolved (main-thread work before the fade)")
        #expect(voice.switchFadeRunning, "the switch must end the old sound with the stop fade, not the duck")
    }

    /// The view model's order at a letter switch during the observe sound (R072FIX): `stop()`, then the next
    /// letter's load, then possibly the idle `stop()`. Mutation check: delete the `isFadingOut` line at the top of
    /// `loadAudioFile` — RED for the shared slot (the second stop ducks the fade).
    @Test("R072FIX: stop, then a load (same or another file), then a stop: the standing fade runs out undisturbed",
          arguments: ["a", "m"])
    func stopLoadStopKeepsTheFade(next: String) {
        let r = Rig(fade: 0.4)
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = Self.render(r, 0.3)
        r.voice.stop()
        r.voice.loadAudioFile(named: next, autoplay: false)
        r.voice.stop()
        let y = Self.render(r, 0.6)
        let start = Self.windowRMS(y, from: 0, to: 0.02)
        #expect(start > 0.05, "the switch must start from a sounding voice")
        let mid = Self.windowRMS(y, from: 0.15, to: 0.2)
        #expect(mid > 0.3 * start, "next \(next): the fade was cut (rms \(mid) at 0.15-0.2 s, start \(start))")
        #expect(Self.windowRMS(y, from: 0.45, to: 0.6) == 0, "the fade must end in silence")
    }

    @Test("a reload of the same file does not stop the sound (the r7 lift-hold case)")
    func sameFileReloadKeepsSounding() {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        let starts = r.kernel.starts
        r.voice.loadAudioFile(named: "a", autoplay: false)
        #expect(r.sound() > 0.01)
        #expect(r.kernel.starts == starts)
    }

    @Test("a load during a stop fade keeps the new file: the fade can no longer discard it")
    func loadDuringFadeKeepsFile() async {
        let r = Rig()
        r.voice.loadAudioFile(named: "a", autoplay: true)
        _ = r.sound()
        r.voice.stop()
        r.voice.loadAudioFile(named: "a", autoplay: false)
        await Self.waitPastFade(r)
        #expect(r.voice.loadedKey == "a")
        r.voice.play()
        #expect(r.sound() > 0.01)
    }

    @Test("arm change (ArmGatedAudio.enter): stop, rate 1, pan 0, pitch 0; silent arm reaches nothing")
    func armChange() {
        let r = Rig()
        let gate = ArmGatedAudio(engine: r.voice, arm: .spatial)
        gate.loadAudioFile(named: "a", autoplay: true)
        gate.setAdaptivePlayback(speed: 1.8, horizontalBias: 0.7)
        gate.setSpatialPitch(cents: 900)
        _ = r.sound()
        gate.enter(.silent)
        #expect(!r.kernel.gateRequested)
        #expect(r.kernel.requestedRate == 1)
        #expect(r.kernel.requestedCents == 0)
        #expect(r.output.pan == 0)
        gate.loadAudioFile(named: "a", autoplay: true)
        #expect(r.sound(0.6) == 0, "the silent arm reached the voice")
        gate.enter(.phoneme)
        gate.loadAudioFile(named: "a", autoplay: true)
        #expect(r.sound() > 0.01)
    }

    // P-08 (audit 2026-12-06): `ArmGatedAudio` (every production view model's engine) did not forward the state
    // summary, so the protocol extension's "" answered through it. Read through the existential, as the view model
    // reads it. Mutation check: delete the gate's `debugAudioStateSummary` -> RED.
    @Test("P-08: the arm gate forwards the live engine's state summary; the silent arm's is the silent engine's")
    func gateForwardsStateSummary() {
        let r = Rig()
        let gate = ArmGatedAudio(engine: r.voice, arm: .phoneme)
        let audio: AudioControlling = gate
        gate.loadAudioFile(named: "a", autoplay: true)
        #expect(audio.debugAudioStateSummary == r.voice.debugAudioStateSummary)
        #expect(audio.debugAudioStateSummary.hasSuffix("voice=true loaded=true"),
                "the gate did not forward the voice's state: \"\(audio.debugAudioStateSummary)\"")
        gate.enter(.silent)
        #expect(audio.debugAudioStateSummary == SilentAudio().debugAudioStateSummary)
    }

    @Test("rate, pan and pitch reach the kernel, clamped as AudioEngine clamps")
    func coupling() {
        let r = Rig()
        r.voice.setAdaptivePlayback(speed: 5, horizontalBias: -3)
        #expect(r.kernel.requestedRate == 2)
        #expect(r.output.pan == -1)
        r.voice.setAdaptivePlayback(speed: 0.1, horizontalBias: 0.25)
        #expect(r.kernel.requestedRate == 0.5)
        #expect(r.output.pan == 0.25)
        r.voice.setSpatialPitch(cents: 5000)
        #expect(r.kernel.requestedCents == 1200)
        r.voice.setAdaptivePlayback(speed: .nan, horizontalBias: 0)
        #expect(r.kernel.requestedRate == 0.5, "a non-finite speed must be ignored")
    }
}

// POPCAP (2026-11-04): a load must use a renderer pair the launch prewarm
// already built instead of building its own on the main actor.
@Suite("POPCAP: prewarmed renderers are used, not rebuilt on the main actor", .isolatedDefaults)
@MainActor struct PrewarmedRendererTests {

    @Test func loadTakesThePrewarmedPairAndBuildsNothingOnMain() {
        let rig = LiveSonificationAudioTests.Rig()
        let src = LiveSonificationAudioTests.tone("a")
        rig.voice.prewarmed.put(src.key, LiveSonificationAudio.makeRendererPair(src))
        #expect(rig.voice.prewarmed.count == 1)
        rig.voice.loadAudioFile(named: "a", autoplay: true)
        #expect(rig.voice.mainActorBuilds == 0, "the load must take the prewarmed pair")
        #expect(rig.voice.prewarmed.count == 0)
        #expect(rig.sound() > 0.01, "and the taken pair must sound")
    }

    /// FOLLOWUP-r31: a voice whose resolve takes `decodeSeconds` (a decode and resample on the calling thread)
    /// and counts its calls. POOLHOLD (2026-12-10): records how long it slept on the main thread, so a test can pin
    /// that its own instrument did not hold main on a passing run.
    final class SlowResolve: @unchecked Sendable {
        var calls = 0
        var decodeSeconds: Double
        private(set) var mainThreadSleepSeconds: Double = 0
        init(decodeSeconds: Double) { self.decodeSeconds = decodeSeconds }
        func resolve(_ name: String) -> SonificationSource? {
            calls += 1
            if decodeSeconds > 0 {
                if Thread.isMainThread { mainThreadSleepSeconds += decodeSeconds }
                Thread.sleep(forTimeInterval: decodeSeconds)
            }
            return LiveSonificationAudioTests.tone(name)
        }
    }

    @Test("FOLLOWUP-r31: a load takes the source the prewarm decoded; it does not decode again on the main actor")
    func loadTakesThePrewarmedSource() {
        let slow = SlowResolve(decodeSeconds: 0.2)
        let voice = LiveSonificationAudio(host: HostSpy(), output: FakeLiveOutput(), kernel: LiveSonificationKernel(),
                                          fadeOutSeconds: 0.05, observeSession: false,
                                          sourceKey: { $0 },
                                          resolve: { name, _ in slow.resolve(name) })
        let a = LiveSonificationAudioTests.tone("a")
        voice.prewarmed.putSource(a)   // as the launch prewarm publishes both: the source, then its renderer pair
        voice.prewarmed.put(a.key, LiveSonificationAudio.makeRendererPair(a))
        let t0 = DispatchTime.now().uptimeNanoseconds
        voice.loadAudioFile(named: "a", autoplay: false)
        let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
        #expect(slow.calls == 0, "the load decoded the file again")
        #expect(voice.loadedKey == "a")
        #expect(voice.mainActorBuilds == 0)
        #expect(ms < 100, "the load held the main actor \(ms) ms (the resolve alone takes 200 ms)")
        // A source the prewarm did not decode still resolves. The slow decode exists only to make a re-decode of
        // "a" visible above; this resolve runs on the main actor by design, so it is not slowed (POOLHOLD: a passing
        // run of this test holds the main thread for no test-made sleep).
        slow.decodeSeconds = 0
        voice.loadAudioFile(named: "m", autoplay: false)
        #expect(slow.calls == 1)
        #expect(voice.loadedKey == "m")
        #expect(slow.mainThreadSleepSeconds == 0, "the test's own resolve slept \(slow.mainThreadSleepSeconds) s on main")
    }

    @Test("FOLLOWUP-r31: a source decoded at another rate (before a re-rate) is not taken")
    func prewarmedSourceAtAnotherRateIsNotTaken() {
        let slow = SlowResolve(decodeSeconds: 0)
        let voice = LiveSonificationAudio(host: HostSpy(), output: FakeLiveOutput(),
                                          kernel: LiveSonificationKernel(sampleRate: 48_000),
                                          fadeOutSeconds: 0.05, observeSession: false,
                                          sourceKey: { $0 },
                                          resolve: { name, _ in slow.resolve(name) })
        voice.prewarmed.putSource(LiveSonificationAudioTests.tone("a"))   // 44.1 kHz
        voice.loadAudioFile(named: "a", autoplay: false)
        #expect(slow.calls == 1)
    }

    @Test func withoutAPrewarmedPairTheLoadStillWorksAndCountsTheMainBuild() {
        let rig = LiveSonificationAudioTests.Rig()
        rig.voice.loadAudioFile(named: "a", autoplay: true)
        #expect(rig.voice.mainActorBuilds == 1)
        #expect(rig.sound() > 0.01)
    }
}
