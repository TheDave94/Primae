// PencilPreferredActionTests.swift
// PrimaeNativeTests
//
// COVGAP6 (2026-12-14). `PencilReplayGate.Gesture` decides two things:
// whether a gesture replays (`shouldReplay`, pinned by `PencilReplayGateTests`)
// and WHICH of the user's two system settings governs it
// (`preferredAction(for:)`), which no test reached. A double-tap must be
// judged by the double-tap setting and a squeeze by the squeeze setting;
// swapped, switching the squeeze off in Settings would silence the tap.
// The two settings are injected so the mapping is visible whatever this
// device's own settings are.

import Testing
import UIKit
@testable import PrimaeNative

@Suite(.isolatedDefaults) struct PencilPreferredActionTests {

    private static let squeezePhases: [UIPencilInteraction.Phase] =
        [.began, .changed, .ended, .cancelled]

    @Test("a double-tap is governed by the tap setting")
    func tapReadsTheTapSetting() {
        #expect(PencilReplayGate.preferredAction(for: .tap,
                                                 tapAction: .switchEraser,
                                                 squeezeAction: .ignore) == .switchEraser)
        #expect(PencilReplayGate.preferredAction(for: .tap,
                                                 tapAction: .ignore,
                                                 squeezeAction: .switchEraser) == .ignore)
    }

    @Test("a squeeze, in every phase, is governed by the squeeze setting")
    func squeezeReadsTheSqueezeSetting() {
        for phase in Self.squeezePhases {
            #expect(PencilReplayGate.preferredAction(for: .squeeze(phase),
                                                     tapAction: .switchEraser,
                                                     squeezeAction: .ignore) == .ignore, "\(phase)")
            #expect(PencilReplayGate.preferredAction(for: .squeeze(phase),
                                                     tapAction: .ignore,
                                                     squeezeAction: .showColorPalette) == .showColorPalette,
                    "\(phase)")
        }
    }

    @Test("the squeeze switched off in Settings leaves the double-tap replaying, and the reverse")
    func eachGestureIsSwitchedOffAlone() {
        func replays(_ g: PencilReplayGate.Gesture, tap: UIPencilPreferredAction,
                     squeeze: UIPencilPreferredAction) -> Bool {
            PencilReplayGate.shouldReplay(g, preferredAction: PencilReplayGate.preferredAction(
                for: g, tapAction: tap, squeezeAction: squeeze), studyMode: false)
        }
        #expect(replays(.tap, tap: .switchEraser, squeeze: .ignore))
        #expect(!replays(.squeeze(.ended), tap: .switchEraser, squeeze: .ignore))
        #expect(!replays(.tap, tap: .ignore, squeeze: .switchEraser))
        #expect(replays(.squeeze(.ended), tap: .ignore, squeeze: .switchEraser))
    }
}
