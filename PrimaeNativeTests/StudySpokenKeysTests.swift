// StudySpokenKeysTests.swift — A29 (audit PROTOCOL M-2).
// The keys a study child can hear are exactly the recorded set: nothing
// without a take (`.phaseDirect` had none, and D5 cut the phase).
// COVGAP15 deleted every PromptKey without a take (`.phaseDirect`, the
// praise tiers, the paper-transfer phrases), so the enum IS the recorded set.

import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct StudySpokenKeysTests {

    @Test("studySpokenKeys is exactly RecordedPromptSet.requiredKeys")
    func spokenKeysAreTheRecordedSet() {
        #expect(StudyVoiceoverPromptPlayer.studySpokenKeys == Set(RecordedPromptSet.requiredKeys))
    }

    @Test("every PromptKey is a recorded key: no case without a take")
    func everyPromptKeyIsRecorded() {
        #expect(Set(PromptPlayer.PromptKey.allCases) == Set(RecordedPromptSet.requiredKeys),
                "a PromptKey without a recorded take: \(PromptPlayer.PromptKey.allCases)")
    }

    @Test("the direct phase maps to no prompt key; every session phase maps to its take")
    func directPhaseHasNoKey() {
        #expect(ChildSpeechLibrary.phaseEntryPromptKey(.direct) == nil)
        #expect(ChildSpeechLibrary.phaseEntryPromptKey(.observe) == .phaseObserve)
        #expect(ChildSpeechLibrary.phaseEntryPromptKey(.guided) == .phaseGuided)
        #expect(ChildSpeechLibrary.phaseEntryPromptKey(.freeWrite) == .phaseFreeWrite)
    }

    @Test("every spoken key has a bundled recorded take")
    func everySpokenKeyIsBundled() {
        for key in StudyVoiceoverPromptPlayer.studySpokenKeys {
            #expect(PromptPlayer.locate(key) != nil, "\(key) is spoken in a study session but has no bundled take")
        }
    }
}
