// ProtocolMatrixTests.swift
// PrimaeNativeTests
//
// THE PILOT PROTOCOL AS A MATRIX (David, final, 2026-10-04), pinned arm
// by arm and pass by pass in plain Swift — no rendering, no engine:
//
//   P1  silent arm: writing makes NO sound, in any pass.
//   P2  phoneme / spatial: writing makes sound in the PRACTICE writing
//       parts — guided and the session's free-writing (practice from
//       r12; under r1-r11 the trained letters' post-test was that row).
//   P2' (protocol r12, David 2026-10-21, option C "probes silent"): the
//       COLD PROBES — pretest, post-test, delayed — make NO arm sound in
//       either sound arm, so every arm is tested sound-off. Before r12
//       P2 covered the probes too ("no sound-free pass, by design").
//   P3  the SPOKEN content is identical in all three arms (David's rule;
//       "instructions only" was a supervisor paraphrase, withdrawn).
//   P4  the sound arms hear their sound, steady, for the WHOLE observe
//       animation — from the end of the spoken observe instruction: the
//       cue plays first and the sound waits it out (flag 3, 2026-10-04),
//       where both used to fire on the load's tick. OPTION B (supervisor
//       ruling 2026-10-05): the ANIMATION waits too, and starts WITH the
//       sound, in every arm. Before, the animation started at 0.3 s and the
//       sound at 2.0 s, and observe ends after one pass — so every animation
//       ran ~1.7 s with no sound, and a short letter (I on the study iPad)
//       heard only its last ~1 s (device run R01, 2026-10-05). Every earlier
//       P4 test injected a 0.05 s gap, which is why none of them saw it;
//       `shortLetterObserveIsWholeAtTheProductionGap` runs the real timing.
//       2026-10-05 (David's own test, protocol r5): the presentation starts
//       1.0 s after the cue ENDS (the synthesiser's end report; fallback
//       3.0 s after it starts), and the observe sound no longer plays
//       steady — it TRACKS the dot through the pen's own mapping
//       (`ArmCoupling`): rate from the dot's speed, pan from x, pitch from
//       y in the spatial arm only (r26: in both sound arms by default,
//       `PitchCoupling.scope`); a still dot plays at the slowest rate; a
//       stroke-to-stroke jump is not velocity (D9's steady carrier reversed).
//   ENVELOPE (r5): fade-out 0.4 s, stall 0.3 s, a lift holds the sound
//       0.8 s and a re-touch inside the hold keeps it (`SoundEnvelope`).
//
// What is observable here is the DECISION to make sound — the calls the
// view model makes into `AudioControlling` / `PromptPlaying` /
// `SpeechSynthesizing` — not the speaker. The engine itself is measured
// on the device (`AudioSignalProbe`).
//
// WRITTEN TO FAIL FIRST WHERE HEAD (c7eb93ee) WAS WRONG: at HEAD the
// silent arm's prompts were the null player and "Schau genau hin." was
// unreachable in a study build, so `observeCueReachesEveryArm` failed for
// all three arms; only the sound arms spoke "Probier's nochmal", so
// `spokenContentIsIdenticalAcrossArms` failed; and the
// observe sound was never started, so the P4 tests failed for both sound
// arms. NOT RUN FROM THE SEAT THAT WROTE THEM — see the PR description.
//
// Mutation checks (flip, confirm RED, restore — and read the test count
// out of the log, CLAUDE.md "Test Infrastructure" 5):
//   - silentArmMakesNoSoundInAnyWritingPass: in `TracingViewModel.init`,
//     build the gate open — `ArmGatedAudio(engine: deps.audio, arm:
//     deps.audioCondition)` → `arm: .phoneme` (protocol r7; before r7 the
//     flip was `effectiveAudio = deps.audio`). (Deleting only `TouchDispatcher`'s silent-arm return
//     is NOT caught here: `SilentAudio` absorbs it. The two are redundant
//     layers; this pins the outcome.)
//   - coldProbesAreSilentInTheSoundArms (r12): delete the
//     `if vm.currentProbe != nil { … return }` block in
//     `TouchDispatcher.updateAdaptivePlayback` (lane J's mutation.patch):
//     RED, the probe's writing drives the coupling and starts the sound.
//   - soundArmsSoundInEveryPracticePass: re-add the removed gate at the top
//     of `TouchDispatcher.updateAdaptivePlayback`'s sound-arm path:
//     `if vm.studyMode, vm.phaseController.currentPhase == .freeWrite {
//     vm.playback.request(.idle, immediate: true); return }`.
//   - observeSoundStartsAfterTheReload: move `startObservePhaseAudio()`
//     from after the file reload in `load(letter:)` into the observe
//     branch, before it.
//   - observeSoundIsNotCutAtTwoSeconds: in `load(letter:)`'s observe
//     branch, call `armPreTaskDemonstration(for: letter)` unconditionally.
//   - shortLetterObserveIsWholeAtTheProductionGap (Option B, one flip per
//     assertion, all in `TracingViewModel`):
//       · "presentation waits for the cue" — in `load(letter:)`'s observe
//         branch, drop the `if studyMode {` and always run
//         `animation.startAfterDelay(0.3 + presentationSpacing, …)` (the
//         pre-B start): RED, the animation starts at ~0.3 s, before the gap.
//       · "animation and sound start together" / "sound for the whole
//         pass" — in `armObservePresentationAfterCue`, delete
//         `self.startObservePhaseAudio()` and restore the pre-B
//         `armWholeObserveSoundAfterCue` start: RED, the animation runs
//         without the sound.
//       · "stops at observe end" — in `resetForPhaseTransition`, delete
//         `audio.stop()`: RED, the sound outlives observe.
//       · "the silent arm gets the same animation start, no sound" — in
//         `TracingViewModel.init`, build the gate open (`arm: .phoneme`, as
//         above; pre-r7 `effectiveAudio = deps.audio`) (RED, the
//         engine is reached); or make the presentation sound-arm only
//         (`if armStudyObservePresentation && startWholeObserveSound`): RED,
//         the silent arm's animation never starts and observe never ends.
//   - r5 tests (2026-10-05; each flip run against this suite, RED, test
//     count read from the log — "61 tests in 4 suites"):
//       · observeSoundTracksTheDot: `guard false,` at the top of
//         `handleGuideFrame` (no tracking); `.still` velocity 0 → 100 (no
//         slowest-rate hold); ArmCoupling `arm == .spatial` → `!= .silent`
//         (phoneme gets pitch — the phoneme case goes RED). That flip's
//         target is gone: since R18DIM the arm decision is
//         `PitchCoupling.scope.applies(to:)`, which the test itself reads,
//         and at the r26 default the phoneme arm IS pitched; not re-derived.
//       · observeDotJumpIsNotVelocity: AnimationGuideController emits
//         `.move(from: prev, to: step, 1/60 s)` instead of `.jump`.
//       · cueEndStartsThePresentation: `cueUtteranceEnded` matches no text.
//       · fallbackStartsThePresentation: the fallback sleeps the cue-end
//         delay instead of `observeCueFallback`.
//       · staleAndOtherUtterancesAreIgnored: drop `pendingObserveCues == 0`.
//       · liftHoldsTheSound: `endTouch` always takes the immediate-stop branch.
//       · reTouchInsideTheHoldKeepsTheSound: the hold Task is not stored in
//         `pendingTransition` (so a re-touch cannot cancel it).
//       · envelopeValues / controllerSleepsTheEnvelope: stall default 0.12;
//         `fadeOutSeconds` 0.12.
//   - r7 tests (2026-10-13; RED at f3630289 before the fix — every sound
//     arm × pass silent in 15 of 15 samples of stroke 2, the only engine
//     call after the lift a `load`):
//       · reTouchThroughTheTouchPathKeepsTheSound: in
//         `TouchDispatcher.beginTouch`, call `vm.reloadActiveAudioFile()`
//         unconditionally (drop the `state != .active` guard).
//       · letterChangeInsideTheHoldLoadsTheNewFile: make the guard skip the
//         reload always (`if false`): the touch-down after a letter change
//         no longer loads the new letter's file.
//       · silentArmReTouchStaysSilent: in `TracingViewModel.init`,
//         build the gate open (`arm: .phoneme`, as above; pre-r7
//         `effectiveAudio = deps.audio`) (the engine is reached).
//     NOT observable here: that `SoundEnvelope.makeAudioEngine()` applies
//     the fade to the real engine (AudioEngine cannot run on the simulator),
//     and that `UtteranceEventRelay` reports a real synthesiser's end
//     (that one is now `SpeechQueueTests`' device-only probes).
//   - observeCueReachesEveryArm: after P3 the cue reaches the child through
//     `StudyVoiceoverPromptPlayer`, which `TracingViewModel.init` builds from
//     `studyVoiceoverOn` — NOT from `silenceSpeech`. So restoring the old
//     `silenceSpeech` expression does not touch the cue and leaves this test
//     GREEN (it is the flip for `spokenContentIsIdenticalAcrossArms` below).
//     Flips that do reach it: in `init`, make it
//     `studyVoiceoverOn = deps.studyMode && spokenFeedbackInStudy && !armIsSilent`
//     (silent arm RED — it falls back to `NullPromptPlayer`); or drop
//     `|| studyObserveCue` in `load(letter:)` (every arm RED — the stub's
//     onboarding store reports incomplete, as a study build's always does).
//   - spokenContentIsIdenticalAcrossArms: wrap
//     `vm.speech.speak("Probier's nochmal")` in `if !vm.studyMode` (RED: no
//     arm says it), or restore the `silenceSpeech` expression above (RED:
//     the silent arm differs).
//   - voiceoverPassesTheStudySpokenSet: delete the
//     `guard Self.studySpokenKeys.contains(key)` in `StudyVoiceoverPromptPlayer`.
//   - noSoundEffectsInAnyArm / studySessionRequestsNoTickOrChimeInAnyArm (r13):
//     make `StudyVoiceoverPromptPlayer.playStrokeTick` forward to `inner`
//     (see lanes-2026-10-21/L/mutation.patch).

import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

// MARK: - Recording doubles (file-private, as every suite here keeps its own)

/// This suite's engine double, promoted to `TestFixtures.swift` as
/// `EngineModelAudio` (2026-10-13) so `ArmEngineCarryOverTests` reuses it
/// rather than adding another. Unchanged in behaviour; it gained only
/// the engine state it models (loaded file, rate/pan/pitch, per-play
/// snapshots), which nothing in this file reads.
fileprivate typealias RecordingAudio = EngineModelAudio

@MainActor
fileprivate final class SpySpeech: SpeechSynthesizing {
    private(set) var spoken: [String] = []
    func speak(_ text: String) { spoken.append(text) }
    func stop() {}
    /// The end-of-utterance handler the VM registers; `end` plays the
    /// synthesiser's part (2026-10-05).
    private var endHandler: (@MainActor (String, Bool) -> Void)?
    func setUtteranceEndHandler(_ handler: (@MainActor (String, Bool) -> Void)?) { endHandler = handler }
    func end(_ text: String, cancelled: Bool = false) { endHandler?(text, cancelled) }
}

@MainActor
fileprivate final class SpyPrompts: PromptPlaying {
    private(set) var keys: [PromptPlayer.PromptKey] = []
    private(set) var effects: [String] = []
    func play(_ key: PromptPlayer.PromptKey, fallbackText: String) { keys.append(key) }
    func stop() {}
    func playSuccessChime()  { effects.append("success") }
    func playTapChime()      { effects.append("tap") }
    func playWrongTapChime() { effects.append("wrongTap") }
    func playStrokeTick()    { effects.append("tick") }
}

// MARK: - A short letter for the observe timing (Option B, 2026-10-05)

/// The stub fixture's A (one long stroke) plus a letter I with the REAL
/// Regular I stroke — one straight stroke, 40 checkpoints from (0.710,
/// 0.040) to (0.310, 0.960), radius 0.1 (`Resources/Letters/Regular/I/
/// strokes.json`) — the shortest observe pass of the study letters. With
/// phoneme takes, so a phoneme-arm study load is not refused. Written to
/// its own temporary directory, so the shared fixture is untouched.
fileprivate final class LetterIResourceProvider: LetterResourceProviding {
    private let base = StubResourceProvider()
    var bundle: Bundle { base.bundle }
    var searchBundles: [Bundle] { base.searchBundles }

    private static let dir: URL = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ProtocolMatrixLetterI", isDirectory: true)
        let letterDir = dir.appendingPathComponent("Letters/Regular/I", isDirectory: true)
        try? FileManager.default.createDirectory(at: letterDir, withIntermediateDirectories: true)
        let n = 40
        let checkpoints: [[String: Double]] = (0..<n).map { i in
            let t = Double(i) / Double(n - 1)
            return ["x": 0.710 + (0.310 - 0.710) * t, "y": 0.040 + (0.960 - 0.040) * t]
        }
        let strokes: [String: Any] = [
            "letter": "I", "checkpointRadius": 0.1,
            "strokes": [["id": 1, "checkpoints": checkpoints]],
        ]
        let data = try! JSONSerialization.data(withJSONObject: strokes, options: .prettyPrinted)
        try? data.write(to: letterDir.appendingPathComponent("strokes.json"))
        try? Data().write(to: letterDir.appendingPathComponent("I.mp3"))
        try? Data().write(to: letterDir.appendingPathComponent("I_phoneme1.mp3"))
        // F, the real Regular strokes (three straight strokes, 40 checkpoints
        // each; strokes.json endpoints): the dot JUMPS twice between strokes,
        // which the observe sound must not read as velocity (2026-10-05).
        let fDir = dir.appendingPathComponent("Letters/Regular/F", isDirectory: true)
        try? FileManager.default.createDirectory(at: fDir, withIntermediateDirectories: true)
        func line(_ a: (Double, Double), _ b: (Double, Double)) -> [[String: Double]] {
            (0..<n).map { i in
                let t = Double(i) / Double(n - 1)
                return ["x": a.0 + (b.0 - a.0) * t, "y": a.1 + (b.1 - a.1) * t]
            }
        }
        let fStrokes: [String: Any] = [
            "letter": "F", "checkpointRadius": 0.1,
            "strokes": [["id": 1, "checkpoints": line((0.190, 0.040), (0.078, 0.949))],
                        ["id": 2, "checkpoints": line((0.190, 0.041), (0.940, 0.040))],
                        ["id": 3, "checkpoints": line((0.150, 0.480), (0.780, 0.480))]],
        ]
        let fData = try! JSONSerialization.data(withJSONObject: fStrokes, options: .prettyPrinted)
        try? fData.write(to: fDir.appendingPathComponent("strokes.json"))
        try? Data().write(to: fDir.appendingPathComponent("F.mp3"))
        try? Data().write(to: fDir.appendingPathComponent("F_phoneme1.mp3"))
        return dir
    }()

    func allResourceURLs() -> [URL] {
        let own = FileManager.default.enumerator(at: Self.dir, includingPropertiesForKeys: [.isRegularFileKey],
                                                 options: [.skipsHiddenFiles])?
            .compactMap { $0 as? URL }
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true } ?? []
        return base.allResourceURLs() + own
    }

    func resourceURL(for relativePath: String) -> URL? {
        let url = Self.dir.appendingPathComponent(relativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : base.resourceURL(for: relativePath)
    }
}

// MARK: - The writing passes

/// Every pass in which a study child WRITES. The outcome passes are the
/// cold probes (`StudyProbe`) — from r12 for all five letters; under
/// r1-r11 the trained letters' post-test was the final session
/// free-writing row (`ParentDashboardExporter
/// .derivedTrainedPostTestIndices`), which from r12 is practice.
enum WritingPass: String, CaseIterable, CustomTestStringConvertible {
    case guided, sessionFreeWrite, pretest, posttest, delayed
    var testDescription: String { rawValue }
}

@Suite(.isolatedDefaults) @MainActor struct ProtocolMatrixTests {

    /// Poll floor for waits on a whole observe pass. The pass is a 60 Hz
    /// frame loop on the main actor, one turn per frame; the longest study
    /// letter's pass is under 10 s, so under 600 frames. 3000 polls keep a
    /// starved poll loop going for five times that many turns (audit
    /// 2026-11-10, P-01; `MainActorPollSupport.swift`).
    static let framePassPolls = 3000

    private let canvas = CGSize(width: 400, height: 400)

    /// A study VM, three-phase, the arm under test, spoken feedback ON
    /// (the study default) pinned through the seam. By default the trained
    /// subset excludes A — the fixture's only letter — so A is untrained
    /// and the post-test probe may open it. `trainsA` keeps the fixture's
    /// "AFI", whose launch load of A is PARKED, as on a real study launch.
    /// The production cue timing (`TracingDependencies` defaults) — what the
    /// device runs: start 1.0 s after the cue ENDS, fallback 3.0 s after it
    /// STARTS (2026-10-05).
    private var productionCueEnd: TimeInterval { TracingDependencies.stub.observeCueEndToPresentationSeconds }
    private var productionFallback: TimeInterval { TracingDependencies.stub.observeCueFallbackSeconds }

    private func makeVM(arm: PilotAudioCondition,
                        trainsA: Bool = false,
                        audio: RecordingAudio? = nil,
                        speech: SpySpeech? = nil,
                        prompts: SpyPrompts? = nil,
                        gap: TimeInterval = 0.05,
                        cueEnd: TimeInterval = 0.05,
                        withLetterI: Bool = false,
                        rateCoupling: Bool = true,
                        sleeper: Sleeper? = nil) -> TracingViewModel {
        // Constructed here, not in the default arguments: a
        // default-value expression is type-checked nonisolated in this
        // target, and these doubles' inits are @MainActor-isolated —
        // as default arguments they were the branch's only compile
        // errors. Callers that pass their own instance still get it
        // wired; callers that don't get a fresh one.
        let audio = audio ?? RecordingAudio()
        let speech = speech ?? SpySpeech()
        let prompts = prompts ?? SpyPrompts()
        var deps = TracingDependencies.stub
        deps.studyMode = true
        deps.thesisCondition = .threePhase
        deps.audioCondition = arm
        if !trainsA {
            deps.trainedSubset = TrainedLetterSubset.allSubsets.first { !$0.letters.contains("A") }!
        }
        deps.spokenFeedbackInStudy = true
        deps.rateCoupling = rateCoupling
        // Production: the presentation starts 1.0 s after the observe cue
        // ENDS, or 3.0 s after it starts if no end is reported. Most tests
        // inject small values so they assert the sequencing without waiting
        // it out; the short-letter test runs the production timing, because
        // a small gap is exactly what hid the R01 defect.
        // `gap` is the FALLBACK (no cue-end report arrives from the spy unless
        // a test calls `speech.end`); `cueEnd` the delay after a reported end.
        deps.observeCueFallbackSeconds = gap
        deps.observeCueEndToPresentationSeconds = cueEnd
        if withLetterI {
            deps.repo = LetterRepository(resources: LetterIResourceProvider(), cache: NullLetterCache())
            deps.trainedSubset = TrainedLetterSubset.allSubsets.first {
                !$0.letters.contains("A") && !$0.letters.contains("I")
            }!
        }
        deps.audio = audio
        deps.speech = speech
        deps.makePromptPlayer = { _ in prompts }
        if let sleeper {
            deps.makePlaybackController = { a, cb in PlaybackController(audio: a, sleep: sleeper, onIsPlayingChanged: cb) }
        }
        let vm = TracingViewModel(deps)
        vm.canvasSize = canvas
        audio.phaseAtCall = { [weak vm] in vm?.phaseController.currentPhase }
        return vm
    }

    /// Put the session in `pass`, ready for the child's pen.
    private func enter(_ pass: WritingPass, _ vm: TracingViewModel) {
        switch pass {
        case .guided:
            vm.loadLetter(name: "A")
            vm.phaseController.resume(at: .guided)
        case .sessionFreeWrite:
            vm.loadLetter(name: "A")
            vm.phaseController.resume(at: .freeWrite)
        case .pretest:  _ = vm.startColdProbe(letter: "A", kind: .pretest)
        case .posttest: _ = vm.startColdProbe(letter: "A", kind: .posttest)
        case .delayed:  _ = vm.startColdProbe(letter: "A", kind: .delayed)
        }
    }

    /// The same pen movement `AudioArmRoutingTests` uses: across the
    /// fixture letter's stroke, in bounds.
    private func write(_ vm: TracingViewModel) {
        var t: CFTimeInterval = 1000
        var p = CGPoint(x: 50, y: 200)
        vm.beginTouch(at: p, t: t)
        for _ in 0..<15 { t += 0.001; p.x += 10; vm.updateTouch(at: p, t: t, canvasSize: canvas) }
    }

    // MARK: - r6 (2026-10-05): free-writing is UNGATED, guided keeps the gate
    //
    // David: the letter's mask must go — "it must be tracked wherever on the
    // screen it is drawn". Letter I (checkpointRadius 0.1, a narrow glyph
    // in the middle of the canvas); the pen writes in the bottom-left
    // corner, far from every checkpoint.

    /// Put the session in `pass` on letter I.
    private func enterOnI(_ pass: WritingPass, _ vm: TracingViewModel) {
        switch pass {
        case .guided:
            vm.loadLetter(name: "I")
            vm.phaseController.resume(at: .guided)
        case .sessionFreeWrite:
            vm.loadLetter(name: "I")
            vm.phaseController.resume(at: .freeWrite)
        case .pretest, .posttest, .delayed:
            let kind: StudyProbe = pass == .pretest ? .pretest : pass == .posttest ? .posttest : .delayed
            let refusal = vm.startColdProbe(letter: "I", kind: kind)
            #expect(refusal == nil, "precondition: the \(pass) probe on I was refused: \(refusal ?? "")")
        }
    }

    /// A stroke in the bottom-left corner, in bounds, moving.
    private func writeFarFromTheLetter(_ vm: TracingViewModel) {
        var t: CFTimeInterval = 3000
        var p = CGPoint(x: 20, y: 370)
        vm.beginTouch(at: p, t: t)
        for _ in 0..<15 { t += 0.01; p.x += 4; vm.updateTouch(at: p, t: t, canvasSize: canvas) }
    }

    // r12: the cold probes left this matrix — they are silent
    // (`coldProbesAreSilentInTheSoundArms`), so "anywhere" is moot there.
    @Test("r6: in the session's free-writing the sound arms sound ANYWHERE on the canvas",
          arguments: [WritingPass.sessionFreeWrite],
                     [PilotAudioCondition.phoneme, .spatial])
    func freeWritingSoundsAnywhere(pass: WritingPass, arm: PilotAudioCondition) {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio, withLetterI: true)
        enterOnI(pass, vm)
        #expect(vm.learningPhase == .freeWrite, "precondition: \(pass) runs in free-writing (\(vm.learningPhase))")
        let playsBefore = audio.playCount
        writeFarFromTheLetter(vm)
        #expect(!vm.strokeTracker.isNearStroke, "precondition: the pen is off the letter")
        #expect(audio.playCount > playsBefore && audio.isPlaying,
                "\(arm), \(pass): the pen far from the letter was silent — the free-writing mask is back. Events: \(audio.events.suffix(6))")
    }

    @Test("r6: guided KEEPS the on-letter gate — the same off-letter stroke is silent",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func guidedStaysGated(arm: PilotAudioCondition) {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio, withLetterI: true)
        enterOnI(.guided, vm)
        #expect(vm.learningPhase == .guided, "precondition: guided (\(vm.learningPhase))")
        let playsBefore = audio.playCount
        writeFarFromTheLetter(vm)
        #expect(!vm.strokeTracker.isNearStroke, "precondition: the pen is off the letter")
        #expect(audio.playCount == playsBefore,
                "\(arm): guided sounded off the letter: \(audio.events.suffix(6))")
    }

    // MARK: - P1 / P2: sound while writing

    @Test("P1: the silent arm's writing makes no sound in any pass",
          arguments: WritingPass.allCases)
    func silentArmMakesNoSoundInAnyWritingPass(pass: WritingPass) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: .silent, audio: audio)
        enter(pass, vm)
        write(vm)
        await vm.awaitPlaybackDebounce()
        // The engine itself, driven directly, must absorb every call — the
        // behaviour the old `vm.audio is SilentAudio` type check stood for
        // (since r7 `vm.audio` is the arm gate, whatever the arm).
        vm.audio.loadAudioFile(named: "probe.wav", autoplay: true)
        vm.audio.play()
        vm.audio.setSpatialPitch(cents: 600)
        #expect(vm.engineFollowsArm, "the silent arm's engine gate is open")
        #expect(!audio.anyActivity,
                "silent arm, \(pass): the injected engine was reached — \(audio.events)")
    }

    @Test("P2: the sound arms' writing makes sound in every PRACTICE pass — guided and the session's free-writing",
          arguments: [PilotAudioCondition.phoneme, .spatial], [WritingPass.guided, .sessionFreeWrite])
    func soundArmsSoundInEveryPracticePass(arm: PilotAudioCondition, pass: WritingPass) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio)
        enter(pass, vm)
        #expect(vm.currentProbe == nil, "precondition: \(pass) is a training pass, not a probe")
        if pass == .sessionFreeWrite {
            // Guards the r12 gate against over-reach: the session's own
            // free-writing is the same phase as a probe and must keep
            // the arm's sound.
            #expect(vm.learningPhase == .freeWrite, "precondition: session free-writing (\(vm.learningPhase))")
        }
        // Counted from HERE. The observe sound's delayed start never
        // fires in the session passes — `resume(at:)` leaves observe
        // before the cue gap is out, and the start's phase guard stands
        // it down — and the probe passes never armed one, so for every
        // pass the counts below start from the writing alone.
        let playsBefore = audio.playCount
        let couplingBefore = audio.setAdaptiveCalls.count
        write(vm)
        await vm.awaitPlaybackDebounce()
        #expect(audio.setAdaptiveCalls.count > couplingBefore,
                "\(arm), \(pass): the trace coupling never ran")
        #expect(audio.playCount > playsBefore,
                "\(arm), \(pass): writing did not start the arm's sound — a sound-free writing pass")
    }

    @Test("P2' (r12): a TRAINED letter's cold post-test is silent in the sound arms too",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func trainedLetterPostTestIsSilent(arm: PilotAudioCondition) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, trainsA: true, audio: audio)
        let refusal = vm.startColdProbe(letter: "A", kind: .posttest)
        #expect(refusal == nil, "precondition: r12 accepts a trained letter's post-test, got: \(refusal ?? "nil")")
        #expect(vm.effectiveTrainedSubset.letters.contains("A"), "precondition: A is trained")
        #expect(vm.currentProbe == .posttest && vm.learningPhase == .freeWrite)
        let playsBefore = audio.playCount
        let couplingBefore = audio.setAdaptiveCalls.count
        write(vm)
        await vm.awaitPlaybackDebounce()
        #expect(audio.setAdaptiveCalls.count == couplingBefore && audio.playCount == playsBefore && !audio.isPlaying,
                "\(arm): the trained letter's post-test sounded — events \(audio.events.suffix(6))")
    }

    @Test("P2' (r12): a cold probe in a sound arm requests NO arm sound and drives no coupling while the child writes",
          arguments: [PilotAudioCondition.phoneme, .spatial], [WritingPass.pretest, .posttest, .delayed])
    func coldProbesAreSilentInTheSoundArms(arm: PilotAudioCondition, pass: WritingPass) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio)
        enter(pass, vm)
        #expect(vm.currentProbe != nil, "precondition: the \(pass) probe was refused")
        #expect(vm.learningPhase == .freeWrite, "precondition: a cold probe lands in free-writing")
        #expect(vm.engineFollowsArm, "precondition: the engine follows the \(arm) arm — the silence is the probe gate, not a closed arm gate")
        let playsBefore = audio.playCount
        let couplingBefore = audio.setAdaptiveCalls.count
        let pitchesBefore = audio.spatialPitches.count
        write(vm)
        await vm.awaitPlaybackDebounce()
        #expect(audio.setAdaptiveCalls.count == couplingBefore,
                "\(arm), \(pass): the probe's writing drove the trace coupling")
        #expect(audio.spatialPitches.count == pitchesBefore,
                "\(arm), \(pass): the probe's writing drove the spatial pitch")
        #expect(audio.playCount == playsBefore && !audio.isPlaying,
                "\(arm), \(pass): the probe's writing started the arm's sound — events \(audio.events.suffix(6))")
    }

    // MARK: - P4: the whole observe animation

    @Test("P4: the observe presentation — animation and sound — starts after the cue gap and the load's reload, and is playing",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func observeSoundStartsAfterTheReload(arm: PilotAudioCondition) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio)
        vm.loadLetter(name: "A")
        #expect(vm.learningPhase == .observe, "precondition: a fresh load lands in observe")
        // Flag 3 / Option B: neither the sound nor the animation starts on
        // the load's tick — the observe instruction speaks first.
        #expect(audio.playCount == 0,
                "\(arm): the observe sound started with the cue instead of after it. Events: \(audio.events)")
        #expect(vm.animation.armedStrokes == nil,
                "\(arm): the observe animation started with the cue instead of after it")
        // Polled, not a fixed sleep: under the full suite the main actor is
        // contended and a 200 ms window was not always enough for the
        // (0.05 s) start to run. `armedStrokes` is set synchronously by
        // `AnimationGuideController.start`, in the same turn as the play.
        // `pollMainActor` counts polls as well as seconds: a bare 300 s
        // deadline failed here on CI (2026-11-08) with the start still queued.
        await pollMainActor(deadline: 300) { audio.isPlaying }
        #expect(vm.animation.armedStrokes != nil,
                "\(arm): the observe animation did not start after the cue gap")
        #expect(audio.isPlaying,
                "\(arm): observe is silent after the load — started before the reload, it was stopped by it. Events: \(audio.events)")
        guard case .play(let fade)? = audio.events.last else {
            Issue.record("\(arm): the last engine call of the load must be the observe play, got \(audio.events)")
            return
        }
        #expect(fade > 0, "the observe sound must fade in, not click on")
    }

    @Test("P4: the observe sound is not cut — not at the old 2 s demonstration window, not before observe ends",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func observeSoundIsNotCutAtTwoSeconds(arm: PilotAudioCondition) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio)
        vm.loadLetter(name: "A")
        // Past the old 2 s window, then on until observe ends by itself
        // (one animation pass, `armObserveAutoAdvance`). The deadline is
        // generous on purpose: the pass is a 60 Hz frame loop on the main
        // actor, which the parallel full suite slows many times over.
        try? await Task.sleep(for: .seconds(PreTaskDemonstration.duration + 0.3))
        await pollMainActor(deadline: 300, every: .milliseconds(50), minimumPolls: Self.framePassPolls) {
            vm.learningPhase != .observe
        }
        #expect(vm.learningPhase != .observe, "\(arm): observe never ended — the animation never completed its pass")
        // A stop that ENDS observe (the phase advancing) is recorded with
        // the next phase current; only a stop inside observe cuts it short.
        #expect(audio.stopsDuringObserve == 0,
                "\(arm): something stopped the sound while observe was still running. Events: \(audio.events)")
    }

    /// P4 at the PRODUCTION cue timing (2026-10-05: 1.0 s after the cue
    /// ENDS, fallback 3.0 s after it starts) for the shortest study letter.
    /// The spy synthesiser reports the cue's end right after the load, as a
    /// real one would after speaking it. Polls every 20 ms on the main
    /// actor, so it can never see the two halves of one synchronous start
    /// apart — "together" is exactly that.
    @Test("P4: a short letter at the production cue timing — cue first, then animation and sound together 1.0 s after the cue ends, sound for the whole pass, stopped when observe ends; the silent arm gets the same start and no sound",
          arguments: [PilotAudioCondition.phoneme, .spatial, .silent])
    func shortLetterObserveIsWholeAtTheProductionGap(arm: PilotAudioCondition) async {
        let audio = RecordingAudio()
        let prompts = SpyPrompts()
        let speech = SpySpeech()
        let cueEnd = productionCueEnd
        let fallback = productionFallback
        #expect(cueEnd == 1.0 && fallback == 3.0, "precondition: production cue timing is 1.0 s after the end / 3.0 s fallback")
        let vm = makeVM(arm: arm, audio: audio, speech: speech, prompts: prompts,
                        gap: fallback, cueEnd: cueEnd, withLetterI: true)
        let cuesBefore = prompts.keys.count
        vm.loadLetter(name: "I")
        #expect(vm.currentLetterName == "I" && vm.learningPhase == .observe,
                "precondition: letter I loaded into observe (\(vm.currentLetterName), \(vm.learningPhase))")
        // Cue first: spoken on the load, with nothing presented yet.
        #expect(prompts.keys.count == cuesBefore + 1 && prompts.keys.last == .phaseObserve,
                "\(arm): the observe instruction was not spoken on the load: \(prompts.keys)")
        #expect(vm.animation.armedStrokes == nil && audio.playCount == 0,
                "\(arm): the presentation started with the cue, not after it")

        // The synthesiser reports the cue's end. Done synchronously, right
        // here: a poll loop on a contended main actor can wake only after
        // the 3.0 s fallback has already fired (measured: a 51 s stall in
        // the parallel suite), which would test the fallback, not the end.
        let clock = ContinuousClock()
        let loaded = clock.now
        // Every load in this VM has spoken one cue; end them all, the last
        // being this load's.
        for _ in 0..<prompts.keys.filter({ $0 == .phaseObserve }).count {
            speech.end(ChildSpeechLibrary.phaseEntry(.observe))
        }
        let cueEndedAt: Duration? = clock.now - loaded
        var animationStart: Duration?
        var animationWithoutSound = 0
        var soundWithoutAnimation = 0
        // "Animating" = armed by `AnimationGuideController.start`, set in the
        // same turn as the observe play and cleared by `stop()` when observe
        // completes. Generous deadline: a contended main actor runs the
        // 60 Hz pass far slower than a device. The sample count is a second
        // bound (see `pollMainActor`): starved, the deadline alone can pass
        // while the pass's frames are still queued.
        var samples = 0
        while vm.learningPhase == .observe
                && (clock.now - loaded < .seconds(600) || samples < Self.framePassPolls) {
            samples += 1
            let animating = vm.animation.armedStrokes != nil
            if animating && animationStart == nil { animationStart = clock.now - loaded }
            if arm != .silent {
                if animating && !audio.isPlaying { animationWithoutSound += 1 }
                // Only before the animation started: after its pass the
                // controller pauses 0.5 s before observe ends, and the sound
                // rightly plays on until then.
                if audio.isPlaying && animationStart == nil { soundWithoutAnimation += 1 }
            }
            try? await Task.sleep(for: .milliseconds(20))
        }

        #expect(vm.learningPhase != .observe, "\(arm): observe never ended")
        guard let start = animationStart, let ended = cueEndedAt else {
            Issue.record("\(arm): the observe animation never started (cue ended: \(String(describing: cueEndedAt)))")
            return
        }
        // 1.0 s after the cue ENDED — never earlier. No upper bound (a
        // contended main actor delays a Task's wake-up; that is scheduling).
        #expect(start >= ended + .seconds(cueEnd - 0.05),
                "\(arm): the animation started at \(start), less than \(cueEnd) s after the cue ended at \(ended)")
        if arm == .silent {
            #expect(!audio.anyActivity, "silent arm: the engine was reached — \(audio.events)")
        } else {
            #expect(animationWithoutSound == 0,
                    "\(arm): the animation ran without the arm's sound in \(animationWithoutSound) polls. Events: \(audio.events)")
            #expect(soundWithoutAnimation == 0,
                    "\(arm): the sound started before the animation, in \(soundWithoutAnimation) polls")
            #expect(audio.playCount == 1, "\(arm): exactly one observe start expected, got \(audio.events)")
            #expect(audio.stopsDuringObserve == 0, "\(arm): the sound was stopped inside observe: \(audio.events)")
            #expect(!audio.isPlaying, "\(arm): observe ended but the sound kept playing: \(audio.events)")
        }
    }

    // MARK: - P4: the observe sound TRACKS the dot (David, 2026-10-05; D9 steady carrier reversed)

    /// Run one observe pass of `letter` and return the engine calls made
    /// during it, from the presentation's start.
    private func observePass(arm: PilotAudioCondition, letter: String, audio: RecordingAudio) async -> TracingViewModel {
        let vm = makeVM(arm: arm, audio: audio, withLetterI: true)
        vm.loadLetter(name: letter)
        await pollMainActor(deadline: 600, every: .milliseconds(50), minimumPolls: Self.framePassPolls) {
            vm.learningPhase != .observe
        }
        return vm
    }

    /// The pen's speed for the dot's nominal motion: the guide moves at
    /// `observeUnitsPerSecond` cell units/s; the test cell is the 400 pt canvas.
    private var dotSpeed: Float {
        TouchDispatcher.mapVelocityToSpeed(CGFloat(AnimationGuideController.observeUnitsPerSecond) * canvas.width)
    }

    /// The still dot's rate: the map's floor (0.8 under M3, R17D; 0.5 before).
    private var slowest: Float { TouchDispatcher.mapVelocityToSpeed(0) }

    @Test("P4: the observe sound tracks the dot — starts still at the slowest rate at the dot's first point, rate follows the dot's speed, pan follows x; pitch follows y in every arm the pitch switch drives (r26 default: both sound arms)",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func observeSoundTracksTheDot(arm: PilotAudioCondition) async {
        let audio = RecordingAudio()
        let vm = await observePass(arm: arm, letter: "I", audio: audio)
        #expect(vm.learningPhase != .observe, "precondition: observe ended")
        let calls = audio.setAdaptiveCalls
        #expect(calls.count > 20, "\(arm): the observe sound was not tracked frame by frame: \(calls.count) calls")
        // Starts still at the dot's first point, slowest rate: the start
        // call and the start hold's still frame agree on the point.
        if calls.count > 1 {
            #expect(calls[0].speed == slowest && calls[1].speed == slowest && abs(calls[0].bias - calls[1].bias) < 0.001,
                    "\(arm): the observe sound did not start still at the dot's first point: \(calls.prefix(2))")
        }
        // While moving: the pen's mapping of the dot's speed.
        let moving = calls.filter { $0.speed > slowest }
        #expect(!moving.isEmpty && moving.allSatisfy { abs($0.speed - dotSpeed) < 0.02 },
                "\(arm): the moving dot's rate is not the pen mapping of its speed (\(dotSpeed)): \(moving.map(\.speed).prefix(8))")
        // Pan follows x: I's stroke runs right to left, so the pan only
        // moves left, start to end. (`panningEnabled` is the comparison
        // setting the VM captured; off, the pan is centred throughout.)
        let biases = calls.map(\.bias)
        if vm.panningEnabled {
            #expect(zip(biases, biases.dropFirst()).allSatisfy { $1 <= $0 + 0.001 } && (biases.first ?? 0) > (biases.last ?? 0) + 0.01,
                    "\(arm): pan did not follow the dot's x: \(biases.first ?? 0) … \(biases.last ?? 0)")
        } else {
            #expect(biases.allSatisfy { $0 == 0 }, "\(arm): panning is off but the pan moved")
        }
        if vm.pitchCoupling.scope.applies(to: arm) {
            // Pitch follows y: I runs top to bottom, so the pitch only falls.
            let p = audio.spatialPitches
            #expect(p.count > 20 && zip(p, p.dropFirst()).allSatisfy { $1 <= $0 + 0.001 } && (p.first ?? 0) > (p.last ?? 0) + 100,
                    "\(arm): the pitch did not follow the dot's y: \(p.first ?? 0) … \(p.last ?? 0) over \(p.count)")
        } else {
            #expect(audio.spatialPitches.isEmpty, "\(arm): the observe sound got a pitch drive the switch does not ask for: \(audio.spatialPitches.prefix(4))")
        }
    }

    /// r18 slice 1: with "Tempo folgt dem Stift" off the observe dot's sound
    /// plays at rate 1.0 in both arms, still dot and moving dot alike.
    @Test("r18: rate coupling off - the observe sound stays at rate 1.0 in both arms",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func observeRateIsOneWhenRateCouplingIsOff(arm: PilotAudioCondition) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio, withLetterI: true, rateCoupling: false)
        vm.loadLetter(name: "I")
        await pollMainActor(deadline: 600, every: .milliseconds(50), minimumPolls: Self.framePassPolls) {
            vm.learningPhase != .observe
        }
        #expect(vm.learningPhase != .observe, "precondition: observe ended")
        let speeds = audio.setAdaptiveCalls.map(\.speed)
        #expect(speeds.count > 20, "\(arm): the observe sound was not tracked frame by frame: \(speeds.count) calls")
        #expect(speeds.allSatisfy { $0 == 1.0 },
                "\(arm): rate coupling is off but the observe rate moved: \(Set(speeds).sorted())")
    }

    @Test("P4: a stroke-to-stroke jump of the dot is not velocity — the rate never spikes on F's two jumps")
    func observeDotJumpIsNotVelocity() async {
        let audio = RecordingAudio()
        let vm = await observePass(arm: .phoneme, letter: "F", audio: audio)
        #expect(vm.learningPhase != .observe, "precondition: observe ended")
        let speeds = audio.setAdaptiveCalls.map(\.speed)
        #expect(speeds.contains { abs($0 - dotSpeed) < 0.02 }, "precondition: the dot was tracked while moving")
        #expect((speeds.max() ?? 0) < dotSpeed + 0.02,
                "a jump entered the velocity: max rate \(speeds.max() ?? 0) > the dot's \(dotSpeed)")
        // The dwell after each jump is still: slowest rate again.
        #expect(speeds.filter { $0 == slowest }.count >= 3, "the still dot did not play at the slowest rate")
    }

    // MARK: - P4: the presentation waits for the cue to END (2026-10-05)

    /// Cues spoken so far in this VM (each load in observe speaks one).
    private func cuesSpoken(_ prompts: SpyPrompts) -> Int { prompts.keys.filter { $0 == .phaseObserve }.count }

    @Test("P4 timing: the cue's end starts the presentation 1.0 s (here: 0.2 s) later, long before the fallback",
          arguments: [PilotAudioCondition.phoneme, .spatial, .silent])
    func cueEndStartsThePresentation(arm: PilotAudioCondition) async {
        let prompts = SpyPrompts(); let speech = SpySpeech()
        let vm = makeVM(arm: arm, speech: speech, prompts: prompts, gap: 3600, cueEnd: 0.2, withLetterI: true)
        vm.loadLetter(name: "I")
        let clock = ContinuousClock()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(vm.animation.armedStrokes == nil, "\(arm): started before the cue ended")
        for _ in 0..<cuesSpoken(prompts) { speech.end(ChildSpeechLibrary.phaseEntry(.observe)) }
        let ended = clock.now
        await pollMainActor(deadline: 600, every: .milliseconds(10)) { vm.animation.armedStrokes != nil }
        #expect(vm.animation.armedStrokes != nil, "\(arm): the cue's end did not start the presentation (fallback is 3600 s)")
        #expect(clock.now - ended >= .milliseconds(150), "\(arm): started too soon after the cue's end")
    }

    @Test("P4 timing: with no end report, the fallback starts the presentation",
          arguments: [PilotAudioCondition.phoneme, .spatial, .silent])
    func fallbackStartsThePresentation(arm: PilotAudioCondition) async {
        let prompts = SpyPrompts(); let speech = SpySpeech()
        let vm = makeVM(arm: arm, speech: speech, prompts: prompts, gap: 0.3, cueEnd: 3600, withLetterI: true)
        let clock = ContinuousClock()
        let loaded = clock.now
        vm.loadLetter(name: "I")
        await pollMainActor(deadline: 600, every: .milliseconds(10)) { vm.animation.armedStrokes != nil }
        #expect(vm.animation.armedStrokes != nil, "\(arm): the fallback never started the presentation")
        #expect(clock.now - loaded >= .milliseconds(250), "\(arm): started before the fallback")
    }

    @Test("P4 timing: a canvas layout while the presentation is PENDING cannot start the animator early")
    func layoutWhilePendingDoesNotArmTheAnimator() async {
        // WHY THIS EXISTS (L-A, 2026-10-18). Branch commit 91c13640 guarded two
        // sites on `pendingObservePresentation == nil` against the animation
        // running ahead of its sound, and #61's final commit dropped it. The
        // guard is only live if the animator can be ARMED while a presentation
        // is pending. The only site that could do so without the sound is the
        // `canvasSize` re-arm, and it requires `animation.armedStrokes != nil`;
        // a study load never arms the animator (the presentation does, when it
        // fires). So the premise is: layout while pending leaves the animator
        // idle and observe open. This pins that premise — if it ever fails,
        // 91c13640's guard becomes needed again.
        let prompts = SpyPrompts(); let speech = SpySpeech()
        let vm = makeVM(arm: .phoneme, speech: speech, prompts: prompts,
                        gap: 3600, cueEnd: 3600, withLetterI: true)
        vm.loadLetter(name: "I")
        try? await Task.sleep(for: .milliseconds(100))
        #expect(vm.debugObservePresentationPending, "precondition: the presentation is pending")

        vm.canvasSize = CGSize(width: 1366, height: 1024)   // a real layout arrives
        try? await Task.sleep(for: .milliseconds(500))      // past the re-arm's 0.3 s delay

        #expect(vm.animation.armedStrokes == nil,
                "layout armed the animator while the presentation was pending — it can finish before its sound")
        #expect(vm.debugObservePresentationPending)
        #expect(vm.phaseController.currentPhase == .observe)
    }

    @Test("P4 timing: an older load's cue ending, and any other utterance, start nothing; this load's cue end does")
    func staleAndOtherUtterancesAreIgnored() async {
        let prompts = SpyPrompts(); let speech = SpySpeech()
        let vm = makeVM(arm: .phoneme, speech: speech, prompts: prompts, gap: 3600, cueEnd: 0.05, withLetterI: true)
        vm.loadLetter(name: "F")
        vm.loadLetter(name: "I")      // a newer load: F's cue is now stale
        let spoken = cuesSpoken(prompts)
        #expect(spoken >= 2, "precondition: both loads spoke a cue (\(spoken))")
        speech.end("Jetzt du.")                                   // another utterance
        for _ in 0..<(spoken - 1) { speech.end(ChildSpeechLibrary.phaseEntry(.observe)) }  // older cues
        try? await Task.sleep(for: .milliseconds(500))
        #expect(vm.animation.armedStrokes == nil, "a stale cue end or another utterance started the presentation")
        speech.end(ChildSpeechLibrary.phaseEntry(.observe))       // this load's cue
        await pollMainActor(deadline: 600, every: .milliseconds(10)) { vm.animation.armedStrokes != nil }
        #expect(vm.animation.armedStrokes != nil, "this load's cue end did not start the presentation")
        #expect(vm.currentLetterName == "I")
    }

    // MARK: - The sound envelope (2026-10-05): fade 0.4 s, stall 0.3 s, lift hold 0.8 s
    //
    // No wall-clock polling: in the parallel suite the main actor was
    // measured starved for ~160 s, so a poll can wake after its deadline
    // with the timer it is waiting for still queued. These tests await the
    // controller's own pending task, or drive it with an injected sleeper.

    @Test("envelope: the values are one named block, and the playback controller's stall default is it")
    func envelopeValues() {
        #expect(SoundEnvelope.fadeOutSeconds == 0.4 && SoundEnvelope.stallSeconds == 0.3
                && SoundEnvelope.liftHoldSeconds == 0.8)
        #expect(PlaybackController(audio: RecordingAudio()).idleDebounceSeconds == SoundEnvelope.stallSeconds)
    }

    @Test("envelope: a lift keeps the sound through the hold, then stops it",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func liftHoldsTheSound(arm: PilotAudioCondition) async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio)
        enter(.guided, vm)
        write(vm)
        #expect(audio.isPlaying, "precondition: the pen is sounding")
        let stopsBefore = audio.events.filter { $0 == .stop }.count
        let clock = ContinuousClock()
        let lifted = clock.now
        vm.endTouch()
        #expect(audio.isPlaying && audio.events.filter { $0 == .stop }.count == stopsBefore,
                "\(arm): the lift stopped the sound at once")
        guard let hold = vm.playback.pendingTransition else {
            Issue.record("\(arm): the lift armed no hold"); return
        }
        await hold.value
        #expect(audio.events.filter { $0 == .stop }.count > stopsBefore, "\(arm): the hold ended without a stop")
        #expect(clock.now - lifted >= .milliseconds(790), "\(arm): stopped before the 0.8 s hold elapsed")
    }

    @Test("envelope: a pen held still keeps sounding through the 0.3 s stall, then goes quiet")
    func stallIsThreeTenths() async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: .phoneme, audio: audio)
        enter(.guided, vm)
        let clock = ContinuousClock()
        write(vm)
        let stilled = clock.now
        let stopsBefore = audio.events.filter { $0 == .stop }.count
        guard let stall = vm.playback.pendingTransition else {
            Issue.record("the moving pen armed no stall timeout"); return
        }
        await stall.value
        #expect(audio.events.filter { $0 == .stop }.count > stopsBefore, "the still pen never went quiet")
        #expect(clock.now - stilled >= .milliseconds(290), "the still pen went quiet before 0.3 s")
    }

    /// A thread-safe log for the injected sleeper (it runs off the main actor).
    nonisolated private final class SleepLog: @unchecked Sendable {
        private let lock = NSLock()
        private var _calls: [Duration] = []
        private var _holdsReturned = 0
        func record(_ d: Duration) { lock.lock(); _calls.append(d); lock.unlock() }
        func holdReturned() { lock.lock(); _holdsReturned += 1; lock.unlock() }
        var calls: [Duration] { lock.lock(); defer { lock.unlock() }; return _calls }
        var holdsReturned: Int { lock.lock(); defer { lock.unlock() }; return _holdsReturned }
    }

    @Test("envelope: a re-touch inside the lift hold cancels its stop — the sound does not cut between strokes")
    func reTouchInsideTheHoldKeepsTheSound() async {
        let audio = RecordingAudio()
        let log = SleepLog()
        let hold = Duration.seconds(SoundEnvelope.liftHoldSeconds)
        // The hold's sleep returns at once (so an UNcancelled hold stops the
        // sound immediately); every other sleep (the re-touch's stall) never
        // ends, so nothing else can stop it.
        let c = PlaybackController(audio: audio, playIntentDebounceSeconds: 0, sleep: { d in
            log.record(d)
            if d == hold { log.holdReturned(); return }
            try await Task.sleep(for: .seconds(3600))
        })
        c.appIsForeground = true
        c.resumeIntent = true
        c.request(.active, immediate: true)                  // stroke 1 sounds
        #expect(audio.playCount == 1, "precondition: the pen sounds")
        c.requestIdleAfterHold(SoundEnvelope.liftHoldSeconds) // lift
        c.request(.active, immediate: true)                  // re-touch inside the hold
        await pollMainActor(deadline: 600, every: .milliseconds(10)) { log.holdsReturned != 0 }
        // The sleeper runs off the main actor; the rest of the hold's body
        // (the cancellation check, the stop) is queued back onto it. One
        // more main-actor sleep lets that queued job run first.
        try? await Task.sleep(for: .milliseconds(200))
        #expect(log.holdsReturned == 1, "precondition: the hold's timer ran")
        #expect(!audio.events.contains(.stop), "the hold stopped the sound under the next stroke: \(audio.events)")
        #expect(audio.isPlaying)
    }

    // MARK: - r7 (2026-10-13): the re-touch inside the hold, through the REAL touch path
    //
    // `reTouchInsideTheHoldKeepsTheSound` above drives the controller
    // directly, so it never saw what `beginTouch` does before the first move:
    // it reloaded the arm file, and the r16 `AudioEngine.loadAudioFile` opened
    // with `player.stop()` — a hard stop, no fade. The machine stayed `.active`,
    // so the first move's `request(.active)` was a no-op transition and
    // `play()` was never called: the whole next stroke was silent until the
    // pen paused 0.3 s or lifted for longer than the hold (r5–r6). This
    // file's `RecordingAudio` models the load-stops-playback faithfully
    // (`isPlaying = autoplay`), and every test below goes through
    // `beginTouch` → `updateTouch` → `endTouch` → `beginTouch` → `updateTouch`.

    /// Stroke 1, lift, and a touch-down 0.2 s later — well inside the 0.8 s
    /// hold. Synchronous on purpose: the hold's timer cannot fire before the
    /// test yields the main actor, so "inside the hold" is exact. Returns the
    /// pen's position and time at the second touch-down.
    private func liftAndReTouchInsideTheHold(_ vm: TracingViewModel)
        -> (p: CGPoint, t: CFTimeInterval) {
        var t: CFTimeInterval = 1000
        var p = CGPoint(x: 50, y: 200)
        vm.beginTouch(at: p, t: t)
        for _ in 0..<15 { t += 0.001; p.x += 10; vm.updateTouch(at: p, t: t, canvasSize: canvas) }
        vm.endTouch()
        t += 0.2
        p = CGPoint(x: 100, y: 200)
        vm.beginTouch(at: p, t: t)
        return (p, t)
    }

    @Test("r7: a re-touch inside the lift hold keeps the sound through the real touch path — no stop, no reload, sounding from the touch-down through the whole next stroke",
          arguments: [PilotAudioCondition.phoneme, .spatial],
                     // Practice passes only: from r12 a cold probe sounds
                     // nothing, so it has no sound to keep
                     // (`coldProbesAreSilentInTheSoundArms`).
                     [WritingPass.guided, .sessionFreeWrite])
    func reTouchThroughTheTouchPathKeepsTheSound(arm: PilotAudioCondition, pass: WritingPass) {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio)
        enter(pass, vm)
        // Stroke 1, then the lift — checked before the re-touch.
        var t: CFTimeInterval = 1000
        var p = CGPoint(x: 50, y: 200)
        vm.beginTouch(at: p, t: t)
        for _ in 0..<15 { t += 0.001; p.x += 10; vm.updateTouch(at: p, t: t, canvasSize: canvas) }
        #expect(audio.isPlaying, "precondition: \(arm), \(pass): stroke 1 sounds. Events: \(audio.events.suffix(6))")
        vm.endTouch()
        #expect(audio.isPlaying && vm.playback.pendingTransition != nil,
                "precondition: \(arm), \(pass): the lift armed the hold and kept the sound")
        let atLift = audio.events.count
        // Re-touch 0.2 s later, inside the 0.8 s hold.
        t += 0.2
        p = CGPoint(x: 100, y: 200)
        vm.beginTouch(at: p, t: t)
        let soundingAtTouchDown = audio.isPlaying
        var silentSamples = 0
        var offLetterSamples = 0
        for _ in 0..<15 {
            t += 0.001; p.x += 10
            vm.updateTouch(at: p, t: t, canvasSize: canvas)
            if !audio.isPlaying { silentSamples += 1 }
            if !vm.strokeTracker.isNearStroke { offLetterSamples += 1 }
        }
        if pass == .guided {
            #expect(offLetterSamples == 0, "precondition: guided stroke 2 stays on the letter (\(offLetterSamples) off)")
        }
        let sinceLift = Array(audio.events.dropFirst(atLift))
        #expect(soundingAtTouchDown,
                "\(arm), \(pass): the touch-down inside the hold stopped the held sound. Since the lift: \(sinceLift)")
        #expect(silentSamples == 0,
                "\(arm), \(pass): stroke 2 was silent in \(silentSamples) of 15 samples. Since the lift: \(sinceLift)")
        #expect(!sinceLift.contains(.stop),
                "\(arm), \(pass): the sound was stopped between the strokes: \(sinceLift)")
        // A load WAS a hard stop in the r16 engine (`player.stop()`, no
        // fade), even when a play followed it at once; the live voice still
        // ends a different sound on a load — so the held sound must not be
        // reloaded at all, not just replayed after the reload.
        #expect(!sinceLift.contains { if case .load = $0 { return true } else { return false } },
                "\(arm), \(pass): the held sound was reloaded (a hard stop on the device): \(sinceLift)")
    }

    @Test("r7: a letter change inside the lift hold still loads the NEW letter's file at the next touch-down, and it sounds",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func letterChangeInsideTheHoldLoadsTheNewFile(arm: PilotAudioCondition) {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio, withLetterI: true)
        enter(.sessionFreeWrite, vm)
        write(vm)
        #expect(audio.isPlaying, "precondition: stroke 1 on A sounds")
        vm.endTouch()
        #expect(vm.playback.pendingTransition != nil, "precondition: the lift armed the hold")
        // The letter changes while the hold is still pending.
        vm.loadLetter(name: "I")
        vm.phaseController.resume(at: .freeWrite)
        #expect(vm.currentLetterName == "I" && vm.learningPhase == .freeWrite,
                "precondition: I in free-writing (\(vm.currentLetterName), \(vm.learningPhase))")
        let files = vm.activeAudioFiles(for: vm.letters[vm.letterIndex])
        guard files.indices.contains(vm.audioIndex) else {
            Issue.record("precondition: I has an arm file (\(files))"); return
        }
        let expected = files[vm.audioIndex]
        let beforeTouch = audio.events.count
        var t: CFTimeInterval = 5000
        var p = CGPoint(x: 20, y: 370)
        vm.beginTouch(at: p, t: t)
        #expect(Array(audio.events.dropFirst(beforeTouch)) == [.load(expected)],
                "\(arm): the touch-down after a letter change did not load I's file \(expected): \(audio.events.dropFirst(beforeTouch))")
        for _ in 0..<15 { t += 0.01; p.x += 4; vm.updateTouch(at: p, t: t, canvasSize: canvas) }
        #expect(audio.isPlaying, "\(arm): the new letter's stroke is silent: \(audio.events.suffix(6))")
        let lastLoad = audio.events.last { if case .load = $0 { return true } else { return false } }
        #expect(lastLoad == .load(expected), "\(arm): the sounding file is not I's: \(audio.events.suffix(6))")
    }

    @Test("r7: the silent arm's re-touch inside the window reaches nothing",
          arguments: [WritingPass.guided, .sessionFreeWrite, .posttest])
    func silentArmReTouchStaysSilent(pass: WritingPass) {
        let audio = RecordingAudio()
        let vm = makeVM(arm: .silent, audio: audio)
        enter(pass, vm)
        var (p, t) = liftAndReTouchInsideTheHold(vm)
        for _ in 0..<15 { t += 0.001; p.x += 10; vm.updateTouch(at: p, t: t, canvasSize: canvas) }
        vm.endTouch()
        #expect(vm.playback.state == .idle, "silent arm: the playback machine went active")
        #expect(!audio.anyActivity, "silent arm, \(pass): the injected engine was reached — \(audio.events)")
    }

    @Test("envelope: the controller times the stall and the hold with the envelope's values")
    func controllerSleepsTheEnvelope() async {
        let audio = RecordingAudio()
        let log = SleepLog()
        let c = PlaybackController(audio: audio, playIntentDebounceSeconds: 0, sleep: { d in log.record(d) })
        c.appIsForeground = true
        c.resumeIntent = true
        c.request(.active, immediate: true)
        await c.pendingTransition?.value                     // the stall
        c.request(.active, immediate: true)
        c.requestIdleAfterHold(SoundEnvelope.liftHoldSeconds)
        await c.pendingTransition?.value                     // the hold
        #expect(log.calls.contains(.seconds(SoundEnvelope.stallSeconds)),
                "the stall did not sleep 0.3 s: \(log.calls)")
        #expect(log.calls.contains(.seconds(SoundEnvelope.liftHoldSeconds)),
                "the lift hold did not sleep 0.8 s: \(log.calls)")
        #expect(audio.events.filter { $0 == .stop }.count == 2, "stall and hold each stop: \(audio.events)")
    }

    // MARK: - ENV3 (2026-11-05): the child's own hold; the letter's last stroke fades at once

    /// One stroke of 15 moves (the `write` pen) starting at `t`; returns the time of its last sample.
    private func strokeAt(_ vm: TracingViewModel, _ t0: CFTimeInterval) -> CFTimeInterval {
        var t = t0
        var p = CGPoint(x: 50, y: 200)
        vm.beginTouch(at: p, t: t)
        for _ in 0..<15 { t += 0.001; p.x += 10; vm.updateTouch(at: p, t: t, canvasSize: canvas) }
        return t
    }

    @Test("ENV3: the lift hold is the child's own — the first lift sleeps the seed 0.8 s, then the hold follows the child's gaps",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func theLiftHoldIsTheChildsOwn(arm: PilotAudioCondition) async {
        let log = SleepLog()
        let vm = makeVM(arm: arm, sleeper: { d in log.record(d) })
        enter(.guided, vm)
        var t: CFTimeInterval = 1000
        var holds: [Double] = []
        for _ in 0..<6 {
            t = strokeAt(vm, t)
            let before = log.calls.count
            vm.endTouch()
            await vm.playback.pendingTransition?.value      // the hold's sleeper runs inside the controller's task
            let slept = log.calls.dropFirst(before).compactMap { d -> Double? in
                let c = d.components; return Double(c.seconds) + Double(c.attoseconds) / 1e18
            }
            holds.append(slept.max() ?? -1)   // the hold is the longest sleep (a cancelled stall task may log after it)
            t += 1.2                        // a slow child: 1.2 s between lift and next touch
        }
        #expect(abs(holds[0] - 0.8) < 1e-6, "the first lift is the seed: \(holds)")
        // holds[5] is not asserted: by then the fixture letter's stroke can be the letter's last, which arms no hold (it fades).
        #expect(holds[4] > 2.0,
                "the hold never followed the child's 1.2 s gaps: \(holds)")
        #expect(holds[4] > holds[0] + 1.0, "\(holds)")
        #expect(vm.strokeTempo.measured == 5, "gaps measured: \(vm.strokeTempo.measured)")
        #expect(vm.playback.idleDebounceSeconds > SoundEnvelope.stallSeconds, "the stall did not scale with the tempo")
    }

    @Test("ENV3: a new child starts again from the seed")
    func aNewChildStartsFromTheSeed() {
        let vm = makeVM(arm: .phoneme)
        enter(.guided, vm)
        var t: CFTimeInterval = 1000
        for _ in 0..<6 { t = strokeAt(vm, t); vm.endTouch(); t += 1.2 }
        #expect(vm.strokeTempo.holdSeconds > 1.5)
        _ = vm.resetForNewParticipant()
        #expect(vm.strokeTempo == StrokeTempo(), "the outgoing child's tempo survived the enrolment")
        #expect(vm.playback.idleDebounceSeconds == SoundEnvelope.stallSeconds)
    }

    @Test("ENV3: cold probes neither feed nor read the tempo")
    func probesDoNotFeedTheTempo() {
        let vm = makeVM(arm: .phoneme)
        enter(.pretest, vm)
        var t: CFTimeInterval = 1000
        for _ in 0..<4 { t = strokeAt(vm, t); vm.endTouch(); t += 1.2 }
        #expect(vm.strokeTempo.measured == 0, "a probe stroke gap was measured")
    }

    /// Traces every checkpoint of every stroke of the loaded letter, lifting between strokes; returns after the last stroke's
    /// final sample WITHOUT lifting. `onStrokeEnd` runs after each stroke's lift except the last.
    private func traceWholeLetter(_ vm: TracingViewModel, from t0: CFTimeInterval, onStrokeEnd: () -> Void = {}) -> CFTimeInterval {
        var t = t0
        let frame = vm.grid.activeCell.frame
        guard let def = vm.strokeTracker.definition else { return t }
        for (i, stroke) in def.strokes.enumerated() {
            let pts = stroke.checkpoints.map { CGPoint(x: frame.minX + $0.x * frame.width, y: frame.minY + $0.y * frame.height) }
            vm.beginTouch(at: pts[0], t: t)
            for q in pts.dropFirst() {
                t += 0.02
                vm.updateTouch(at: q, t: t, canvasSize: canvas)
            }
            if i < def.strokes.count - 1 { vm.endTouch(); onStrokeEnd(); t += 0.3 }
        }
        return t
    }

    @Test("ENV3: free-writing — the sound fades when the letter's last stroke reaches its end, stays off, and the lift arms no hold",
          arguments: [PilotAudioCondition.phoneme, .spatial])
    func theLastStrokeEndsTheSoundAtOnce(arm: PilotAudioCondition) {
        let audio = RecordingAudio()
        let vm = makeVM(arm: arm, audio: audio, withLetterI: true)
        vm.loadLetter(name: "F")                        // three strokes (the fixture's A has one)
        vm.phaseController.resume(at: .freeWrite)
        var holdsBetweenStrokes = 0
        let t = traceWholeLetter(vm, from: 1000) { if vm.playback.pendingTransition != nil { holdsBetweenStrokes += 1 } }
        #expect(vm.strokeTracker.isComplete, "precondition: the trace completed the letter")
        #expect(holdsBetweenStrokes == 2, "precondition: each lift between strokes armed the hold (pending idle): \(holdsBetweenStrokes)")
        #expect(!audio.isPlaying, "the last stroke reached its end and the sound still plays: \(audio.events.suffix(6))")
        #expect(vm.touchDispatcher.letterEndLatched)
        // ENV3 (David: "fade immediately on end point of letters"): the letter-end stop is the SHORT fade, not the envelope's 0.4 s.
        // Mutation: `requestLetterEndIdle` calling `request(.idle, immediate: true)` without the fade - RED.
        #expect(audio.letterEndStopFades == [SoundEnvelope.letterEndFadeSeconds],
                "the letter's end did not stop with the short fade: \(audio.letterEndStopFades) events \(audio.events.suffix(8))")
        #expect(SoundEnvelope.letterEndFadeSeconds <= 0.08 && SoundEnvelope.letterEndFadeSeconds < SoundEnvelope.fadeOutSeconds / 4)
        var p = CGPoint(x: 10, y: 10)
        for _ in 0..<5 { p.x += 5; vm.updateTouch(at: p, t: t + 0.05, canvasSize: canvas) }
        #expect(!audio.isPlaying, "the sound came back after the letter ended")
        vm.endTouch()
        #expect(vm.playback.pendingTransition == nil, "the lift after the last stroke armed a hold")
    }

    /// The device probe (`AudioSignalProbe`) closes a measurement window at
    /// every phase transition. That window must carry the name of the phase
    /// that is ENDING: it used to be emitted after the advance and so named
    /// the NEXT phase, which put observe's last window — with the observe
    /// sound in it — under "guided" (device run R01, 2026-10-05).
    /// Mutation: move the emit in `PhaseTransitionCoordinator.advance` back
    /// below `vm.phaseController.advance(score:)` — RED, the label is "guided".
    @Test("probe: the closing window at a phase transition carries the ENDING phase's name")
    func probeClosingWindowNamesTheEndingPhase() {
        let audio = RecordingAudio()
        let vm = makeVM(arm: .phoneme, audio: audio)
        vm.loadLetter(name: "A")
        #expect(vm.learningPhase == .observe, "precondition: a fresh load lands in observe")
        let before = audio.summaryLabels.count
        vm.completeObservePhase()
        #expect(vm.learningPhase == .guided, "precondition: observe advanced to guided")
        #expect(Array(audio.summaryLabels.dropFirst(before)) == ["observe"],
                "the window closed at the observe→guided transition must be labelled observe: \(audio.summaryLabels)")
    }

    @Test("P1: the silent arm's observe phase makes no sound")
    func silentArmObserveIsSilent() async {
        let audio = RecordingAudio()
        let vm = makeVM(arm: .silent, audio: audio)
        vm.loadLetter(name: "A")
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!audio.anyActivity, "silent arm, observe: \(audio.events)")
    }

    // MARK: - P3: the voiceover

    @Test("P3: every arm hears the observe instruction when a letter is loaded",
          arguments: [PilotAudioCondition.silent, .phoneme, .spatial])
    func observeCueReachesEveryArm(arm: PilotAudioCondition) {
        let prompts = SpyPrompts()
        let vm = makeVM(arm: arm, trainsA: true, prompts: prompts)
        #expect(vm.launchParked, "precondition: a study launch parks its first letter")
        #expect(prompts.keys.isEmpty, "the parked launch load must not speak — no child is enrolled yet")
        vm.loadLetter(name: "A")
        #expect(prompts.keys == [.phaseObserve],
                "\(arm): the observe instruction did not reach the child: \(prompts.keys)")
        // Option B: the instruction comes FIRST, in every arm — when it is
        // spoken, the observe animation has not started yet.
        #expect(vm.animation.armedStrokes == nil,
                "\(arm): the observe animation started with the instruction, not after it")
        #expect(vm.prompts is StudyVoiceoverPromptPlayer,
                "\(arm): the study session is not running the study voiceover")
    }

    /// David's rule: whatever a study child HEARS SPOKEN is the same in
    /// every arm. The same drive — a letter load, then a guided stroke
    /// that leaves the canvas ("Probier's nochmal") — must produce the
    /// same spoken sequence in all three arms, and it must not be empty.
    @Test("P3: the spoken content is identical across the three arms")
    func spokenContentIsIdenticalAcrossArms() {
        func spokenSequence(_ arm: PilotAudioCondition) -> (prompts: [PromptPlayer.PromptKey], speech: [String]) {
            let speech = SpySpeech()
            let prompts = SpyPrompts()
            let vm = makeVM(arm: arm, speech: speech, prompts: prompts)
            vm.loadLetter(name: "A")
            vm.phaseController.resume(at: .guided)
            // In bounds, then out: the "Probier's nochmal" edge.
            vm.beginTouch(at: CGPoint(x: 50, y: 200), t: 1000)
            vm.updateTouch(at: CGPoint(x: 60, y: 200), t: 1000.01, canvasSize: canvas)
            vm.updateTouch(at: CGPoint(x: canvas.width + 40, y: 200), t: 1000.02, canvasSize: canvas)
            return (prompts.keys, speech.spoken)
        }
        let silent = spokenSequence(.silent)
        let phoneme = spokenSequence(.phoneme)
        let spatial = spokenSequence(.spatial)
        #expect(silent.prompts == phoneme.prompts && phoneme.prompts == spatial.prompts,
                "spoken prompts differ by arm — silent \(silent.prompts), phoneme \(phoneme.prompts), spatial \(spatial.prompts)")
        #expect(silent.speech == phoneme.speech && phoneme.speech == spatial.speech,
                "spoken lines differ by arm — silent \(silent.speech), phoneme \(phoneme.speech), spatial \(spatial.speech)")
        // Positive controls: identical-because-empty would prove nothing.
        #expect(phoneme.prompts.contains(.phaseObserve), "the drive spoke no prompt: \(phoneme.prompts)")
        #expect(phoneme.prompts.contains(.retryCue), "the drive played no retry cue: \(phoneme.prompts)")
        #expect(phoneme.speech.isEmpty, "a study child heard a live line: \(phoneme.speech)")
    }

    @Test("P3: the voiceover passes the study's spoken phrases, and no score-dependent praise")
    func voiceoverPassesTheStudySpokenSet() {
        let inner = SpyPrompts()
        let voiceover = StudyVoiceoverPromptPlayer(inner: inner)
        for key in PromptPlayer.PromptKey.allCases { voiceover.play(key, fallbackText: "") }
        #expect(inner.keys == [.phaseObserve, .phaseGuided, .phaseFreeWrite, .celebration, .retryCue, .finalIntro, .finalGlimpse],
                "the praise tiers, paper and retrieval phrases must stay unreachable: \(inner.keys)")
    }

    @Test("r13: the voiceover plays no sound effect, in any arm")
    func noSoundEffectsInAnyArm() {
        let inner = SpyPrompts()
        let voiceover = StudyVoiceoverPromptPlayer(inner: inner)
        voiceover.playStrokeTick(); voiceover.playSuccessChime()
        voiceover.playTapChime(); voiceover.playWrongTapChime()
        #expect(inner.effects.isEmpty, "the voiceover forwarded \(inner.effects)")
        // Positive control: the same wrapper still passes speech.
        voiceover.play(.celebration, fallbackText: "")
        #expect(inner.keys == [.celebration])
    }

    /// A study session, guided: the pen traces the whole of letter I, so a
    /// stroke COMPLETES (`TouchDispatcher.fireMovementHaptics` asks for the
    /// tick). No arm may request one. (r13, David 2026-10-21.) The pen
    /// follows the tracker's OWN checkpoints, mapped cell-fraction -> canvas
    /// exactly as `TracingGeometryTestHookView.snapshot` does (the inverse of
    /// `TouchDispatcher`'s `normalized`), so the trace cannot miss the letter.
    @Test("r13: completing a guided stroke requests no tick in any arm",
          arguments: [PilotAudioCondition.silent, .phoneme, .spatial])
    func studySessionRequestsNoTickOrChimeInAnyArm(arm: PilotAudioCondition) {
        let prompts = SpyPrompts()
        let vm = makeVM(arm: arm, prompts: prompts, withLetterI: true)
        enterOnI(.guided, vm)
        #expect(vm.learningPhase == .guided, "precondition: guided")
        #expect(vm.feedbackIntensity > 0, "precondition: the tick is gated on feedback intensity")
        #expect(vm.prompts is StudyVoiceoverPromptPlayer, "\(arm): not the study voiceover")
        let checkpoints = vm.strokeTracker.definition?.strokes.first?.checkpoints ?? []
        #expect(!checkpoints.isEmpty, "precondition: letter I has checkpoints")
        let cell = vm.grid.activeCell.frame
        let frame = (cell.width > 0 && cell.height > 0) ? cell : CGRect(origin: .zero, size: canvas)
        func point(_ cp: Checkpoint) -> CGPoint {
            CGPoint(x: frame.minX + cp.x * frame.width, y: frame.minY + cp.y * frame.height)
        }
        // Count completions at the tracker's own callback, chained so the
        // app's wiring (if any) still runs: the tick is requested in the same
        // update that completes a stroke (`fireMovementHaptics`).
        var completions = 0
        let prior = vm.strokeTracker.onStrokeCompleted
        vm.strokeTracker.onStrokeCompleted = { idx in completions += 1; prior?(idx) }
        var t: CFTimeInterval = 5000
        guard let first = checkpoints.first else { return }
        vm.beginTouch(at: point(first), t: t)
        for cp in checkpoints.dropFirst() {
            t += 0.02
            vm.updateTouch(at: point(cp), t: t, canvasSize: canvas)
        }
        // The tracker consumes ONE checkpoint per update, and the first
        // sample (the touch-down) consumes none, so the trace ends one
        // checkpoint short (measured: nextCheckpoint 39 of 40). A few more
        // samples on the last checkpoint, nudged by half a point so they are
        // movement, finish the stroke.
        if let last = checkpoints.last {
            for i in 0..<4 {
                t += 0.02
                let p = point(last)
                vm.updateTouch(at: CGPoint(x: p.x + (i % 2 == 0 ? 0.5 : -0.5), y: p.y), t: t, canvasSize: canvas)
            }
        }
        #expect(completions >= 1,
                "\(arm): precondition — the trace did not complete the stroke, so no tick was ever due")
        #expect(prompts.effects.isEmpty, "\(arm): a study session requested \(prompts.effects)")
    }

    @Test("an arm reached mid-session keeps the voiceover, and no arm has an effect")
    func armChangeKeepsVoiceover() {
        let prompts = SpyPrompts()
        let vm = makeVM(arm: .phoneme, prompts: prompts)
        let voiceover = vm.prompts
        vm.applyArm(.silent)
        #expect((vm.prompts as AnyObject) === (voiceover as AnyObject),
                "the silent arm lost the voiceover on an arm change")
        vm.prompts.playStrokeTick()
        #expect(prompts.effects.isEmpty, "the silent arm reached mid-session heard a tick")
        vm.applyArm(.spatial)
        vm.prompts.playStrokeTick()
        #expect(prompts.effects.isEmpty, "r13: the spatial arm reached mid-session heard \(prompts.effects)")
    }
}
