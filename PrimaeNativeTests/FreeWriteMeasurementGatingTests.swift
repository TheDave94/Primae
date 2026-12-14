// FreeWriteMeasurementGatingTests.swift
// COVGAP4 (2026-12-14): `PhaseTransitionCoordinator`'s private
// `FreeWriteMeasurements`, pinned through what the coordinator records.
//
// On the completion path every field is filled for the freeWrite row and
// kept off the others by `recordCompletedPhaseRow`'s `isFreeWrite` gate:
// `PhaseRecordAttachmentTests` pins that (mutation-checked in this lane).
// The ABANDONMENT path (`recordUnloadOfCurrentLetter`) has no such gate:
// it writes the captured measurements onto the row of whatever phase was
// left, and only `captureFreeWriteMeasurements(didFreeWrite:)`'s guard
// keeps a guided row clean. Nothing pinned that guard: the checkpoint
// coverage of a partly traced guided pass is a non-zero number that would
// land in the guided row's `checkpointCoverage`, a freeWrite-only column.

import Testing
import Foundation
import CoreGraphics
@testable import PrimaeNative

/// Captures the measurement arguments of every phase row.
@MainActor
private final class MeasurementCapturingStore: ParentDashboardStoring {
    struct Row {
        let phase: String
        let completed: Bool
        let assessment: WritingAssessment?
        let recognition: RecognitionSample?
        let rawTraceID: UUID?
        let phaseDurationSeconds: Double?
        let checkpointCoverage: Double?
        let spatialDeviation: Double?
        let spatialDeviationRaw: Double?
        let strokeCount: Int?
        let strokeOrder: String?
        let reversedStrokeCount: Int?
        var populated: [String] {
            var out: [String] = []
            if assessment != nil { out.append("assessment") }
            if recognition != nil { out.append("recognition") }
            if rawTraceID != nil { out.append("rawTraceID") }
            if phaseDurationSeconds != nil { out.append("phaseDurationSeconds") }
            if checkpointCoverage != nil { out.append("checkpointCoverage") }
            if spatialDeviation != nil { out.append("spatialDeviation") }
            if spatialDeviationRaw != nil { out.append("spatialDeviationRaw") }
            if strokeCount != nil { out.append("strokeCount") }
            if strokeOrder != nil { out.append("strokeOrder") }
            if reversedStrokeCount != nil { out.append("reversedStrokeCount") }
            return out
        }
    }
    var snapshot: DashboardSnapshot { DashboardSnapshot() }
    private(set) var rows: [Row] = []
    func recordSession(letter: String, accuracy: Double, durationSeconds: TimeInterval,
                       wallClockSeconds: TimeInterval?, date: Date, condition: ThesisCondition,
                       inputDevice: String?) {}
    func recordPhaseSession(letter: String, phase: String, completed: Bool, score: Double, schedulerPriority: Double, condition: ThesisCondition, audioCondition: PilotAudioCondition, assessment: WritingAssessment?, recognition: RecognitionSample?, inputDevice: String?, rawTraceID: UUID?, trainedSubset: String?, phaseDurationSeconds: Double?, frechetDistance: Double?, checkpointCoverage: Double?, spatialDeviation: Double?, strokeCount: Int?, strokeOrder: String?, reversedStrokeCount: Int?, studyMode: Bool?, probe: String?, comparisonConfiguration: String?) {
        recordPhaseSession(letter: letter, phase: phase, completed: completed, score: score, schedulerPriority: schedulerPriority, condition: condition, audioCondition: audioCondition, assessment: assessment, recognition: recognition, inputDevice: inputDevice, rawTraceID: rawTraceID, trainedSubset: trainedSubset, phaseDurationSeconds: phaseDurationSeconds, frechetDistance: frechetDistance, checkpointCoverage: checkpointCoverage, spatialDeviation: spatialDeviation, strokeCount: strokeCount, strokeOrder: strokeOrder, reversedStrokeCount: reversedStrokeCount, studyMode: studyMode, probe: probe, comparisonConfiguration: comparisonConfiguration, spatialDeviationRaw: nil)
    }
    func recordPhaseSession(letter: String, phase: String, completed: Bool, score: Double, schedulerPriority: Double, condition: ThesisCondition, audioCondition: PilotAudioCondition, assessment: WritingAssessment?, recognition: RecognitionSample?, inputDevice: String?, rawTraceID: UUID?, trainedSubset: String?, phaseDurationSeconds: Double?, frechetDistance: Double?, checkpointCoverage: Double?, spatialDeviation: Double?, strokeCount: Int?, strokeOrder: String?, reversedStrokeCount: Int?, studyMode: Bool?, probe: String?, comparisonConfiguration: String?, spatialDeviationRaw: Double?) {
        rows.append(Row(phase: phase, completed: completed, assessment: assessment, recognition: recognition,
                        rawTraceID: rawTraceID, phaseDurationSeconds: phaseDurationSeconds,
                        checkpointCoverage: checkpointCoverage, spatialDeviation: spatialDeviation,
                        spatialDeviationRaw: spatialDeviationRaw, strokeCount: strokeCount,
                        strokeOrder: strokeOrder, reversedStrokeCount: reversedStrokeCount))
    }
    func reset() {}
}

@Suite(.isolatedDefaults) @MainActor struct FreeWriteMeasurementGatingTests {

    private func studyDeps(store: MeasurementCapturingStore) -> TracingDependencies {
        var deps = TracingDependencies.stub
        deps.studyMode = true
        // No recorded voice-over: with it, the session start depends on the
        // bundled prompt set verifying (`RecordedPromptSet.verify`), and a
        // change there would refuse the session and void this test's
        // precondition (seen in this lane's mutation run C).
        deps.spokenFeedbackInStudy = false
        deps.speech = CueSpeechSpy()
        let prompts = PromptSpy()
        deps.makePromptPlayer = { _ in prompts }
        deps.dashboardStore = store
        return deps
    }

    /// Mutation: in `captureFreeWriteMeasurements`, drop `didFreeWrite` from
    /// the guard → the guided pass's coverage lands in the abandoned guided
    /// row's `checkpointCoverage` → RED.
    @Test("a letter left in guided writes its row with no freeWrite measurement, though coverage was reached")
    func abandonedGuidedRowCarriesNoFreeWriteMeasurements() throws {
        let store = MeasurementCapturingStore()
        let vm = TracingViewModel(studyDeps(store: store))
        let canvas = CGSize(width: 400, height: 400)
        vm.canvasSize = canvas
        vm.phaseController.resume(at: .guided)
        let cps = Array((vm.strokeTracker.definition?.strokes.flatMap(\.checkpoints) ?? []).prefix(5))
        try #require(!cps.isEmpty, "fixture letter has no checkpoints")
        let px: (Checkpoint) -> CGPoint = { CGPoint(x: $0.x * canvas.width, y: $0.y * canvas.height) }
        var t: CFTimeInterval = 1000
        vm.beginTouch(at: px(cps[0]), t: t)
        for cp in cps { t += 0.01; vm.updateTouch(at: px(cp), t: t, canvasSize: canvas) }
        vm.endTouch()
        // Not vacuous: there IS a coverage that a missing gate would record.
        try #require(vm.grid.aggregateProgress > 0, "precondition: the guided pass reached some coverage")
        try #require(vm.freeWritePoints.isEmpty, "precondition: no freeWrite ink")

        vm.loadLetter(name: vm.currentLetterName)

        try #require(store.rows.count == 1, "one row for the abandoned phase: \(store.rows.map(\.phase))")
        let row = store.rows[0]
        #expect(row.phase == LearningPhase.guided.rawName)
        #expect(!row.completed)
        #expect(row.checkpointCoverage == nil, "a guided row carries the freeWrite coverage column: \(row.checkpointCoverage as Any)")
        #expect(row.populated.isEmpty, "freeWrite-only fields on an abandoned guided row: \(row.populated)")
    }
}
