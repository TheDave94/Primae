// AttemptCheckInputsTests.swift
// PrimaeNativeTests
//
// COVGAP6 (2026-12-14). `PhaseTransitionCoordinator.AttemptCheckInputs` is
// the cache key of the r25 attempt check (T1R): `evaluateAttemptCheck`
// answers from the cache while the key is EQUAL, so the key's equality is
// the decision "these two checks are the same check". `FreeWriteAttemptCheckTests`
// reaches it only through new ink (different points). A key that ignored the
// stroke starts, the reference or the canvas would hand one production the
// verdict of another (a different letter, or the same points split into
// different strokes) and nothing would notice. Pinned here field by field.

import Testing
import CoreGraphics
@testable import PrimaeNative

@Suite(.isolatedDefaults) @MainActor struct AttemptCheckInputsTests {
    private typealias Inputs = PhaseTransitionCoordinator.AttemptCheckInputs

    private static func reference(_ letter: String, radius: CGFloat = 0.05) -> LetterStrokes {
        LetterStrokes(letter: letter, checkpointRadius: radius, strokes: [
            StrokeDefinition(id: 1, checkpoints: [Checkpoint(x: 0.2, y: 0.2), Checkpoint(x: 0.2, y: 0.8)])
        ])
    }

    nonisolated private static let points = [CGPoint(x: 10, y: 10), CGPoint(x: 10, y: 50),
                                 CGPoint(x: 30, y: 10), CGPoint(x: 30, y: 50)]

    private static func inputs(points: [CGPoint] = points,
                               starts: [Int] = [0, 2],
                               reference: LetterStrokes? = nil,
                               canvas: CGSize = CGSize(width: 1270, height: 874)) -> Inputs {
        Inputs(points: points, strokeStartIndices: starts, reference: reference ?? Self.reference("I"),
               canvasSize: canvas)
    }

    @Test("the same production twice is the same check (the cache answers it)")
    func identicalInputsAreEqual() {
        #expect(Self.inputs() == Self.inputs())
    }

    @Test("different ink is a different check")
    func pointsDistinguish() {
        #expect(Self.inputs() != Self.inputs(points: Array(Self.points.dropLast())))
    }

    @Test("the same points split into different strokes are a different check")
    func strokeStartsDistinguish() {
        #expect(Self.inputs(starts: [0, 2]) != Self.inputs(starts: [0]))
        #expect(Self.inputs(starts: [0, 2]) != Self.inputs(starts: [0, 1]))
    }

    @Test("the same ink against a different reference is a different check")
    func referenceDistinguishes() {
        #expect(Self.inputs(reference: Self.reference("I")) != Self.inputs(reference: Self.reference("L")))
        #expect(Self.inputs(reference: Self.reference("I", radius: 0.05))
                != Self.inputs(reference: Self.reference("I", radius: 0.06)))
    }

    @Test("the same ink on a resized canvas is a different check")
    func canvasDistinguishes() {
        #expect(Self.inputs(canvas: CGSize(width: 1270, height: 874))
                != Self.inputs(canvas: CGSize(width: 1180, height: 820)))
    }
}
