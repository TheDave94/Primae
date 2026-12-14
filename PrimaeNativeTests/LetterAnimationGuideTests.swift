import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

// `LetterAnimationGuideTests` (the playback state machine) was deleted with
// the dead code it tested (COVGAP9, 2026-12-14). `duration(for:)` and
// `build` are reached through `AnimationGuideControllerTests`.

@Suite(.isolatedDefaults) @MainActor struct AnimationSpeedTests {
    /// The observe dot's pace is `0.9 * slow.multiplier` units/s, so the
    /// value is part of what a child sees; pin it exactly.
    @Test func slowMultiplierIsZeroPointFour() { #expect(AnimationSpeed.slow.multiplier == 0.4) }
}
