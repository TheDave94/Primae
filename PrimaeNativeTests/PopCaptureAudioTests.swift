// PopCaptureAudioTests.swift
//
// Without `-popCapture` the capture wrapper is not there: the app drives the voice itself (lane UNTESTED9,
// 2026-12-07). DEBUG-only, like the type.
//
// Mutant this case is written against: `wrap` returns another voice when not armed.

#if DEBUG
import Testing
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct PopCaptureAudioTests {

    @Test("an unarmed process gets its own voice back, unwrapped")
    func unarmedWrapIsTheVoiceItself() {
        #expect(PopCapture.armed == nil, "precondition: the test host is launched without -popCapture")
        let voice = StubAudio()
        #expect(PopCaptureAudio.wrap(voice) === voice)
    }
}
#endif
