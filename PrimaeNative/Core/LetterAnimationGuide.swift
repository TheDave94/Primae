import Foundation
import CoreGraphics

// MARK: - Animation speed

/// The observe dot's pace. Only `.slow` was ever used by the app
/// (`AnimationGuideController.observeUnitsPerSecond`); `.normal` and `.fast`
/// lost their last caller with the playback state machine (COVGAP9).
enum AnimationSpeed: Double, Equatable {
    case slow = 0.4

    var multiplier: Double { rawValue }
}

// MARK: - Animation step

struct AnimationStep: Equatable {
    let strokeIndex: Int
    let checkpointIndex: Int
    let point: CGPoint
    /// Duration in seconds to reach this checkpoint from the previous one.
    let segmentDuration: TimeInterval
}

// MARK: - Guide engine

/// The observe animation's steps (`AnimationGuideController` plays them).
/// A playback state machine (`AnimationPlaybackState`, start / pause /
/// resume / skip / advanceStep / setSpeed / reset) lived here too; nothing
/// in the app called it — the controller only reads `steps` and
/// `duration(for:)` — so it was deleted as dead code with its tests
/// (COVGAP9, 2026-12-14; last present at 205f37e3).
struct LetterAnimationGuide {

    let steps: [AnimationStep]

    /// How long the dot takes to reach `step` from the previous one.
    func duration(for step: AnimationStep) -> TimeInterval {
        step.segmentDuration
    }

    // MARK: - Factory

    /// Build steps from a letter's stroke definition. Per-segment
    /// duration scales with Euclidean distance between consecutive
    /// checkpoints so the dot moves at constant linear speed regardless
    /// of how densely a stroke is sampled.
    /// `unitsPerSecond` is in cell-relative units (1.0 ≈ one cell width).
    static func build(from strokes: LetterStrokes,
                      unitsPerSecond: TimeInterval = 0.9) -> LetterAnimationGuide {
        var allSteps: [AnimationStep] = []
        for (strokeIdx, stroke) in strokes.strokes.enumerated() {
            var prev: CGPoint? = nil
            for (cpIdx, checkpoint) in stroke.checkpoints.enumerated() {
                let pt = CGPoint(x: checkpoint.x, y: checkpoint.y)
                let dt: TimeInterval
                if let p = prev {
                    let dx = pt.x - p.x
                    let dy = pt.y - p.y
                    let dist = (dx * dx + dy * dy).squareRoot()
                    dt = max(1.0 / 240.0, Double(dist) / unitsPerSecond)
                } else {
                    dt = 1.0 / 60.0
                }
                allSteps.append(AnimationStep(
                    strokeIndex: strokeIdx,
                    checkpointIndex: cpIdx,
                    point: pt,
                    segmentDuration: dt
                ))
                prev = pt
            }
        }
        return LetterAnimationGuide(steps: allSteps)
    }
}
