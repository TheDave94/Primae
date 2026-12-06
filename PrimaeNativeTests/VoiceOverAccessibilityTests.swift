import Testing
import Foundation
@testable import PrimaeNative

@MainActor
fileprivate final class LocalMockAudioController: AudioControlling {
    var initializationError: String? { nil }
    var stopCount = 0
    var playCount = 0
    var loadedFiles: [String] = []
    var loadedAutoplay: [Bool] = []
    func loadAudioFile(named: String, autoplay: Bool) {
        loadedFiles.append(named)
        loadedAutoplay.append(autoplay)
        if autoplay { playCount += 1 }
    }
    func play() { playCount += 1 }
    func stop() { stopCount += 1 }
    func restart() {}
    func setAdaptivePlayback(speed: Float, horizontalBias: Float) {}
    func suspendForLifecycle() {}
    func resumeAfterLifecycle() {}
    func cancelPendingLifecycleWork() {}
}

@Suite(.isolatedDefaults) @MainActor struct VoiceOverAccessibilityTests {

    fileprivate let vm: TracingViewModel
    fileprivate let audioController: LocalMockAudioController

    init() {
        audioController = LocalMockAudioController()
        vm = TracingViewModel(.stub.with(audio: audioController))
    }

    @Test func canvasLabel_includesCurrentLetterName() {
        #expect(vm.accessibilityCanvasLabel.contains(vm.currentLetterName))
    }
    @Test func canvasLabel_containsCanvasDescriptor() {
        // Label is German ("Schreibfläche" = "writing surface"); check for that
        // descriptor instead of the previous English "canvas".
        #expect(vm.accessibilityCanvasLabel.localizedCaseInsensitiveContains("schreibfläche"))
    }
    @Test func canvasLabel_updatesWithLetterChange() {
        vm.nextLetter()
        #expect(vm.accessibilityCanvasLabel.localizedCaseInsensitiveContains("schreibfläche"))
        #expect(vm.accessibilityCanvasLabel.contains(vm.currentLetterName))
    }
    @Test func canvasValue_atZeroProgress_returnsNotStarted() {
        vm.progress = 0
        #expect(vm.accessibilityCanvasValue == "Nicht begonnen")
    }
    @Test func canvasValue_atFullProgress_returnsComplete() {
        vm.progress = 1.0
        #expect(vm.accessibilityCanvasValue == "Fertig")
    }
    @Test func canvasValue_atHalfProgress_returnsPercent() {
        vm.progress = 0.5
        #expect(vm.accessibilityCanvasValue == "50 Prozent fertig")
    }
    @Test func canvasValue_atOnePercent() {
        vm.progress = 0.01
        #expect(vm.accessibilityCanvasValue == "1 Prozent fertig")
    }
    @Test func canvasValue_at99Percent() {
        vm.progress = 0.999
        #expect(vm.accessibilityCanvasValue == "99 Prozent fertig")
    }
    @Test func canvasValue_clampsBelowZero() {
        vm.progress = -0.5
        #expect(vm.accessibilityCanvasValue == "Nicht begonnen")
    }
    @Test func canvasValue_clampsAboveOne() {
        vm.progress = 1.5
        #expect(vm.accessibilityCanvasValue == "Fertig")
    }
    /// A study VM (`studyMode` injected through the dependencies, as `StudyCleanConfigTests` builds its own).
    private func studyVM() -> TracingViewModel {
        var deps = TracingDependencies.stub.with(audio: LocalMockAudioController())
        deps.studyMode = true
        return TracingViewModel(deps)
    }
    @Test func canvasValue_studyFreeWrite_isTheSameAtEveryProgress() {
        // R-090: study freeWrite hides the progress bar and pill (`showsProgressFeedback`); VoiceOver must not
        // announce "Fertig" there either, since that would be a performance-contingent signal on the outcome trial.
        let v = studyVM()
        v.phaseController.resume(at: .freeWrite)
        #expect(!v.showsProgressFeedback, "precondition: the progress feedback is hidden on this trial")
        var values = Set<String>()
        for p: CGFloat in [0, 0.01, 0.5, 0.999, 1, 1.5] {
            v.progress = p
            values.insert(v.accessibilityCanvasValue)
        }
        #expect(values.count == 1, "the spoken value varies with progress on a hidden-feedback trial: \(values)")
        #expect(!values.contains("Fertig") && !values.contains("In Arbeit"), "\(values)")
    }
    @Test func canvasValue_studyGuided_keepsTheWordingNotNumbers() {
        let v = studyVM()
        v.phaseController.resume(at: .guided)
        #expect(v.showsProgressFeedback, "precondition: the progress feedback is shown while tracing")
        v.progress = 0.5
        #expect(v.accessibilityCanvasValue == "In Arbeit")
        v.progress = 1
        #expect(v.accessibilityCanvasValue == "Fertig")
    }
    @Test func replayAudio_reloadsCurrentFileWithAutoplay() {
        // replayAudio reloads the current letter's audio with
        // autoplay=true; the old stop()-then-play() path was a no-op
        // because stop() drops the loaded file and play() guards on it.
        audioController.loadedFiles.removeAll()
        audioController.loadedAutoplay.removeAll()
        vm.replayAudio()
        #expect(!audioController.loadedFiles.isEmpty,
                "replayAudio must call loadAudioFile(named:autoplay:)")
        #expect(audioController.loadedAutoplay.last == true,
                "replayAudio must request autoplay so the file actually plays")
    }
    /// A THREE-letter pool, because navigation cannot be observed on a
    /// one-letter one: `nextLetter()` is `visible[(idx + 1) % count]`, so
    /// with a single visible letter it lands back on the same name. The
    /// three tests below used to assert only `!vm.currentLetterName.isEmpty`
    /// — a non-optional `String` — on a fixture that could not move, so
    /// none of them could fail (audit 2026-09-20). Built the same way
    /// `StudyAutoAdvanceTests` builds its own pool.
    private func threeLetterVM() -> TracingViewModel {
        let v = TracingViewModel(.stub.with(audio: LocalMockAudioController()))
        v.letters = ["A", "F", "I"].map { name in
            LetterAsset(id: name, name: name, baseLetter: name, letterCase: .upper,
                        audioFiles: ["\(name).mp3"],
                        strokes: LetterStrokes(letter: name, checkpointRadius: 0.1, strokes: []),
                        phonemeAudioFiles: ["\(name)_phoneme1.mp3"])
        }
        v.loadLetter(name: "A")
        return v
    }

    @Test func nextLetter_movesToAnotherLetter() {
        let v = threeLetterVM()
        let before = v.currentLetterName
        v.nextLetter()
        #expect(v.currentLetterName != before,
                "nextLetter must move off '\(before)', not reload it")
        #expect(v.letters.contains { $0.name == v.currentLetterName },
                "nextLetter must land on a letter in the pool")
    }

    @Test func previousLetter_movesToAnotherLetter() {
        let v = threeLetterVM()
        let before = v.currentLetterName
        v.previousLetter()
        #expect(v.currentLetterName != before,
                "previousLetter must move off '\(before)', not reload it")
        #expect(v.letters.contains { $0.name == v.currentLetterName },
                "previousLetter must land on a letter in the pool")
    }

    @Test func randomLetter_staysInThePoolAndActuallyVaries() {
        let v = threeLetterVM()
        var seen: Set<String> = []
        for _ in 0..<20 { v.randomLetter(); seen.insert(v.currentLetterName) }
        #expect(seen.isSubset(of: Set(v.letters.map(\.name))),
                "randomLetter must never land outside the pool — saw \(seen)")
        #expect(seen.count >= 2,
                "20 draws from a three-letter pool landed on only \(seen); P(all 20 identical) is ~1e-9, so this means it is not random")
    }
    @Test func resetLetter_resetsProgress() {
        vm.progress = 0.75
        vm.resetLetter()
        #expect(abs(vm.progress) < 1e-6)
    }
    @Test func toggleGhost_flipsShowGhost() {
        let initial = vm.showGhost
        vm.toggleGhost()
        #expect(vm.showGhost == !initial)
        vm.toggleGhost()
        #expect(vm.showGhost == initial)
    }
}
