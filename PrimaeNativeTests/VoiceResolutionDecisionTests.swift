// VoiceResolutionDecisionTests.swift
// PrimaeNativeTests
//
// COVGAP5 (2026-12-14). `VoicePinTests` pins the R-021 voice choice where an
// enhanced German voice exists, the pin, and the two fault cases. Two
// decisions were left without a test that can fail:
//
// - `GermanVoiceChooser.resolve` with German voices but NONE enhanced: the
//   first German voice in the system's order, newly pinned. Dropping the
//   `?? german.first` fallback turned that device into `.noGermanVoice`
//   with every existing test still green.
// - `UserDefaultsSpeechVoicePin`: the production pin. Its key is a
//   persistence contract — renaming it forgets the pin on update, and the
//   next launch silently pins afresh (`newlyPinned`), which is exactly the
//   unrecorded voice change R-021 exists to stop. Every existing test uses
//   `InMemorySpeechVoicePin`.
//
// The pin is exercised on the test's own `.isolatedDefaults` domain
// (`TestDefaults.current`), never the shared one.

import Testing
import Foundation
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct VoiceResolutionDecisionTests {

    private let germanNoEnhanced = [
        VoiceCandidate(identifier: "en.enhanced", name: "Ava", language: "en-US", quality: 2),
        VoiceCandidate(identifier: "de.default.first", name: "Helena", language: "de-DE", quality: 1),
        VoiceCandidate(identifier: "de.premium", name: "Martin", language: "de-DE", quality: 3),
        VoiceCandidate(identifier: "de.default.second", name: "Anna", language: "de-AT", quality: 1),
    ]

    @Test("no enhanced German voice: the first German voice is chosen and pinned, not a fault")
    func firstGermanVoiceWhenNoneIsEnhanced() {
        #expect(GermanVoiceChooser.resolve(germanNoEnhanced, pinned: nil)
                == .voice(germanNoEnhanced[1], newlyPinned: true))
    }

    @Test("an enhanced voice in another language never counts as the German choice")
    func enhancedNonGermanIsIgnored() {
        let onlyForeignEnhanced = [germanNoEnhanced[0], germanNoEnhanced[3]]
        #expect(GermanVoiceChooser.resolve(onlyForeignEnhanced, pinned: nil)
                == .voice(germanNoEnhanced[3], newlyPinned: true))
    }

    @Test("a resolved voice carries no fault text; the two faults carry distinct text")
    func faultTextPerCase() {
        #expect(GermanVoiceChooser.faultText(.voice(germanNoEnhanced[1], newlyPinned: true)) == nil)
        #expect(GermanVoiceChooser.faultText(.voice(germanNoEnhanced[1], newlyPinned: false)) == nil)
        let missing = GermanVoiceChooser.faultText(.pinnedVoiceMissing("de.gone"))
        let none = GermanVoiceChooser.faultText(.noGermanVoice)
        #expect(missing?.contains("de.gone") == true)
        #expect(none != nil)
        #expect(none != missing)
    }

    // MARK: UserDefaultsSpeechVoicePin

    @Test("a pin written through one instance is read by the next (survives a relaunch)")
    func pinPersistsAcrossInstances() {
        let defaults = TestDefaults.current
        #expect(UserDefaultsSpeechVoicePin(defaults: defaults).pinnedIdentifier == nil)
        UserDefaultsSpeechVoicePin(defaults: defaults).pinnedIdentifier = "de.default.first"
        #expect(UserDefaultsSpeechVoicePin(defaults: defaults).pinnedIdentifier == "de.default.first")
        #expect(defaults.string(forKey: "de.flamingistan.primae.pinnedSpeechVoice") == "de.default.first")
    }

    @Test("clearing the pin (repin) removes it, so the next resolution pins afresh")
    func clearingThePinRemovesIt() {
        let defaults = TestDefaults.current
        let pin = UserDefaultsSpeechVoicePin(defaults: defaults)
        pin.pinnedIdentifier = "de.gone"
        pin.pinnedIdentifier = nil
        #expect(UserDefaultsSpeechVoicePin(defaults: defaults).pinnedIdentifier == nil)
        #expect(GermanVoiceChooser.resolve(germanNoEnhanced,
                                           pinned: UserDefaultsSpeechVoicePin(defaults: defaults).pinnedIdentifier)
                == .voice(germanNoEnhanced[1], newlyPinned: true))
    }

    @Test("a stored pin is honoured by the chooser, never replaced")
    func storedPinIsHonoured() {
        let defaults = TestDefaults.current
        UserDefaultsSpeechVoicePin(defaults: defaults).pinnedIdentifier = "de.default.second"
        let stored = UserDefaultsSpeechVoicePin(defaults: defaults).pinnedIdentifier
        #expect(GermanVoiceChooser.resolve(germanNoEnhanced, pinned: stored)
                == .voice(germanNoEnhanced[3], newlyPinned: false))
    }
}
