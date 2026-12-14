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

/// COVGAP10 (2026-12-14): the observe dot's timing, `AnimationStep`.
/// `AnimationGuideControllerTests` derives its nominal cycle FROM the built
/// guide, so a wrong step duration passed there unseen; this pins the
/// durations themselves: constant linear speed, a 1/60 s first step per
/// stroke, and a 1/240 s floor for coincident checkpoints.
@Suite(.isolatedDefaults) @MainActor struct AnimationStepTests {

    static let strokes = LetterStrokes(
        letter: "T", checkpointRadius: 0.05,
        strokes: [
            StrokeDefinition(id: 1, checkpoints: [Checkpoint(x: 0.1, y: 0.1), Checkpoint(x: 0.9, y: 0.1)]),
            StrokeDefinition(id: 2, checkpoints: [Checkpoint(x: 0.5, y: 0.1), Checkpoint(x: 0.5, y: 0.4),
                                                  Checkpoint(x: 0.5, y: 0.4)]),
        ])

    /// Mutation: the segment time not divided by `unitsPerSecond` → RED.
    @Test("steps run stroke by stroke in checkpoint order, each timed by its distance at the given speed")
    func stepsAndDurations() {
        let guide = LetterAnimationGuide.build(from: Self.strokes, unitsPerSecond: 0.4)
        #expect(guide.steps.map(\.strokeIndex) == [0, 0, 1, 1, 1])
        #expect(guide.steps.map(\.checkpointIndex) == [0, 1, 0, 1, 2])
        #expect(guide.steps.map(\.point) == [CGPoint(x: 0.1, y: 0.1), CGPoint(x: 0.9, y: 0.1),
                                             CGPoint(x: 0.5, y: 0.1), CGPoint(x: 0.5, y: 0.4),
                                             CGPoint(x: 0.5, y: 0.4)])
        let d = guide.steps.map { guide.duration(for: $0) }
        #expect(d[0] == 1.0 / 60.0, "a stroke's first step is one frame, not a jump from the last stroke's end")
        #expect(abs(d[1] - 0.8 / 0.4) < 1e-9)
        #expect(d[2] == 1.0 / 60.0)
        #expect(abs(d[3] - 0.3 / 0.4) < 1e-9)
        #expect(d[4] == 1.0 / 240.0, "a repeated checkpoint still takes the minimum step")
    }
}
