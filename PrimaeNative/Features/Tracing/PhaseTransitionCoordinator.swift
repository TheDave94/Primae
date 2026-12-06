// PhaseTransitionCoordinator.swift
// PrimaeNative
//
// Owns the post-phase pipeline: `advance()` scores the just-completed
// phase, queues post-freeWrite overlays, advances the controller, and
// either announces the next phase or runs the completion pipeline.
// `recordSessionCompletion()` writes the dashboard rows, then
// `commitCompletion(...)` writes durable progress, streaks, reward
// overlays, cloud sync, difficulty-tier adaptation, and the HUD.
//
// VM strong-owns the coordinator; coordinator weakly references the
// VM. The coordinator is stateless beyond the back-reference.

import Foundation
import QuartzCore

@MainActor
final class PhaseTransitionCoordinator {
    /// Weak back-reference set by `TracingViewModel.init` after
    /// `self.phaseTransitions = pc` — same two-phase pattern as
    /// `playback` and `touchDispatcher`.
    weak var vm: TracingViewModel?

    // MARK: - Public entry (forwarded from VM)

    /// Score the active phase, queue post-freeWrite overlays, advance
    /// the controller, and either announce the next phase or run the
    /// completion pipeline.
    func advance() {
        guard let vm else { return }
        // A completed letter session is never advanced again. The
        // study-mode unload/background path (below) can complete a
        // freeWrite trial while the dispatcher's quiet-window task is
        // still scheduled; without this guard that task would re-run the
        // recognizer and write every phase row a second time.
        guard !vm.phaseController.isLetterSessionComplete else { return }
        let score: CGFloat
        // Four structurally different instruments write into this one
        // `score`, per phase — see PhaseSessionRecord.score and
        // DECISIONS.md D12 (found 2026-09-04) for the full
        // characterization and why LearningPhaseController.overallScore
        // (the average of these) is systematically inflated, not just
        // an average of incomparable quantities.
        switch vm.phaseController.currentPhase {
        case .observe:
            score = 1.0
        case .direct:
            // Genuinely unconditional — no fail path is implemented
            // despite the "pass/fail" framing; wrong-order taps in
            // tapDirectDot() never reach this score.
            score = 1.0
        case .guided:
            score = vm.progress
        case .freeWrite:
            score = scoreFreeWrite()
        }

        let wasInFreeWrite = vm.phaseController.currentPhase == .freeWrite
        let wasInGuided = vm.phaseController.currentPhase == .guided

        if wasInGuided {
            // Capture the guided score before the advance so the Schule
            // world can show a feedback band on the transition.
            vm.freeWriteRecorder.lastGuidedScore = score
        }

        // FreeWrite final phase: defer the celebration / completion
        // until the CoreML recognizer returns — we don't yet know
        // whether the result triggers retry or "Geschafft!".
        if wasInFreeWrite {
            // Latched: the measures above were computed from the buffer as
            // it is now. Mark the production complete BEFORE the recognizer
            // await so no further ink can enter the buffer the later
            // capture reads (review 2026-09-05).
            vm.didCompleteCurrentLetter = true
            vm.runRecognizerForFreeWrite(score: score)
            return
        }

        // Test-only: close the probe's measurement window for the phase
        // that is ENDING, BEFORE the advance, so the window carries the
        // ending phase's name. It used to run first thing in
        // `resetForPhaseTransition`, i.e. AFTER this advance, and so
        // labelled observe's last window "guided" (device run R01,
        // 2026-10-05). A no-op unless the probe was launch-armed.
        vm.audio.emitAudioSignalSummary(label: vm.phaseController.currentPhase.rawName)
        if vm.phaseController.advance(score: score) {
            vm.resetForPhaseTransition()
            if vm.phaseController.currentPhase == .observe {
                vm.startGuideAnimation()
            }
            vm.toast(vm.phaseController.currentPhase.displayName)
            // Verbal phase prompt for non-reading children — in a study
            // session after the outgoing sound's fade (R-029).
            vm.playPhaseEntryPrompt()
        } else {
            // Non-freeWrite final phase (.guidedOnly / .control land
            // here at end-of-guided). No recognizer; celebrate.
            recordSessionCompletion()
        }
    }

    /// Score the freeWrite buffer against the loaded reference. Shared by
    /// `advance()` and the study-mode unload path so one trace is scored
    /// one way, whichever route records it. Sets the recorder's
    /// `lastAssessment` / `lastStrokeProcess` as a side effect.
    /// "pencil" when any sample of the current freeWrite trace carried
    /// force (only a Pencil reports it), "finger" when the trace exists
    /// and none did, nil when there is no trace to judge by.
    private func traceInputDevice() -> String? {
        guard let vm, !vm.freeWriteRecorder.forces.isEmpty else { return nil }
        return vm.freeWriteRecorder.forces.contains { $0 > 0 }
            ? InputPreset.Kind.pencil.rawValue : InputPreset.Kind.finger.rawValue
    }

    private func scoreFreeWrite() -> CGFloat {
        guard let vm else { return 0 }
        guard let def = vm.strokeTracker.definition else {
            // Do NOT clear the recorder here: both callers capture the
            // trace AFTER scoring, and a wipe turned a real production
            // into a completed, score-0 row with no raw trace
            // (audit 2026-09-04). The capture path clears it.
            return 0
        }
        // Multi-cell (pencil / word): pass each cell's frame so
        // points normalise into cell-local 0–1 space matching the
        // reference, and average the four Schreibmotorik dimensions
        // across cells. Single-cell falls through to the original
        // finger-mode contract. (Study sessions are always single-cell —
        // see `TracingViewModel.reapplyGridPreset`.)
        if vm.grid.cells.count > 1 {
            let cellRefs = vm.grid.cells.compactMap { cell -> (frame: CGRect, reference: LetterStrokes)? in
                guard let ref = cell.tracker.definition else { return nil }
                return (frame: cell.frame, reference: ref)
            }
            if cellRefs.isEmpty {
                return vm.freeWriteRecorder.assess(
                    reference: def, canvasSize: vm.canvasSize,
                    cellFrame: vm.grid.activeCell.frame,
                    now: vm.freeWriteTimestamps.last ?? CACurrentMediaTime()
                ).overallScore
            }
            return vm.freeWriteRecorder.assess(
                cellReferences: cellRefs,
                canvasSize: vm.canvasSize,
                now: vm.freeWriteTimestamps.last ?? CACurrentMediaTime()
            ).overallScore
        }
        // `now` = the last sample, not the moment of scoring: on the
        // unload/background routes that moment is proctor latency, which
        // used to depress rhythmScore (review 2026-09-05).
        return vm.freeWriteRecorder.assess(
            reference: def, canvasSize: vm.canvasSize,
            cellFrame: nil,
            now: vm.freeWriteTimestamps.last ?? CACurrentMediaTime()
        ).overallScore
    }

    // MARK: - Study-mode unload / background safety (2026-09-04)

    /// A finished freeWrite production (ink present, pen up) that has not
    /// been scored yet — the proctor tapped the next arrow inside the
    /// 2.0 s quiet window, or while the recognizer was in flight, or the
    /// app is being backgrounded — used to vanish: `load(letter:)` cleared
    /// the recorder and cancelled the recognizer token, so no score, no
    /// row and no raw trace were ever written. Scores and records it now,
    /// recognition nil. Returns true when it did so. Study mode only.
    /// `finalizedBy` says what closed it — the app's backgrounding or the
    /// proctor's navigation — and is written on its rows (batch D, R-020).
    @discardableResult
    func finalizeFinishedFreeWriteIfPending(finalizedBy: RowFinalization = .navigation) -> Bool {
        guard let vm, vm.studyMode,
              vm.phaseController.currentPhase == .freeWrite,
              !vm.phaseController.isLetterSessionComplete,
              // Same rule as the lift's quiet window (r7): two points
              // spanning at least 2% of the canvas.
              StrokeProcessScorer.isProduction(points: vm.freeWritePoints, canvasSize: vm.canvasSize),
              !vm.touchDispatcher.isSingleTouchInteractionActive else { return false }
        vm.abortInFlightRecognition()
        // Mark complete BEFORE recording so the dispatcher's quiet-window
        // task (if still scheduled) sees `didCompleteCurrentLetter` and
        // stands down; `resetTouchState` cancels it outright.
        vm.didCompleteCurrentLetter = true
        vm.touchDispatcher.resetTouchState()
        completePostFreeWriteRecognition(score: scoreFreeWrite(), result: nil,
                                         finalizedBy: finalizedBy)
        return true
    }

    /// Called by `TracingViewModel.load(letter:)` BEFORE the outgoing
    /// letter's state is reset. First closes the finished-freeWrite window
    /// above; otherwise, if the letter was worked but left mid-phase,
    /// writes ONE row for that phase with `completed: false` and the score
    /// so far (guided: checkpoint coverage; freeWrite: the assessment of
    /// the ink present, with its measures and raw trace). Nothing else —
    /// no progress, streak or completion side effects. This is the only
    /// writer of `completed == false`: the column, and the exported
    /// `phaseCompletionRate_*`, carried a constant `true` before. Study
    /// mode only; an untouched letter records nothing.
    /// The phase of the CURRENT letter that already has its
    /// `completed: false` row, or nil. Cleared by every letter load.
    var abandonmentRecordedPhase: LearningPhase?
    /// The FINISHED phases of the current letter whose `completed: true`
    /// rows the abandonment path already wrote (P-04), so neither a later
    /// abandonment nor the letter's own completion writes them again.
    /// Cleared with `abandonmentRecordedPhase`.
    var abandonmentRecordedFinishedPhases: Set<LearningPhase> = []

    func recordUnloadOfCurrentLetter(touchStillActive: Bool) {
        // After a participant switch nothing of the outgoing child may be
        // recorded under the new id (review 2026-09-05). Their in-flight
        // letter is recorded by this function BEFORE the switch, while the
        // flag is still clear (`recordOutgoingInFlightLetter`, R-015).
        guard let vm, vm.studyMode, !vm.participantIdentityChanged,
              !vm.phaseController.isLetterSessionComplete else { return }
        if !touchStillActive, finalizeFinishedFreeWriteIfPending(finalizedBy: .navigation) { return }

        let phase = vm.phaseController.currentPhase
        // One abandonment row per letter and phase (r15). A participant
        // switch records it before the seal; if the seal then fails,
        // nothing is wiped, and the next load or switch attempt would
        // record the same phase again.
        guard abandonmentRecordedPhase != phase else { return }
        let hasFreeWriteInk = !vm.freeWritePoints.isEmpty
        let hasInput = !vm.phaseController.phaseScores.isEmpty
            || vm.progress > 0
            || hasFreeWriteInk
            || !vm.directTappedDots.isEmpty
        guard hasInput else { return }

        vm.abortInFlightRecognition()
        abandonmentRecordedPhase = phase
        // P-04 (audit 2026-12-06; record-only): the phases this letter
        // already FINISHED are written first, `completed: true`, exactly as
        // `recordSessionCompletion` would have written them — their scores
        // and their delivery (observe's r11 sound telemetry lives only in
        // `phaseDelivery.closed[.observe]` until a row carries it). Until
        // now only the current phase's row was written and the finished
        // phases were dropped with the letter. Closed by navigation, as
        // the current phase's row is (every row of a letter shares what
        // closed it, batch D). Each finished phase is written once per
        // letter (`abandonmentRecordedFinishedPhases`).
        let device = vm.detector.effectiveKind.rawValue
        for finished in LearningPhase.allCases where finished != phase {
            guard let finishedScore = vm.phaseController.phaseScores[finished],
                  !abandonmentRecordedFinishedPhases.contains(finished) else { continue }
            abandonmentRecordedFinishedPhases.insert(finished)
            recordCompletedPhaseRow(finished, score: finishedScore, finalizedBy: .navigation,
                                    measurements: FreeWriteMeasurements(), device: device)
        }
        let score: CGFloat
        switch phase {
        case .guided:           score = vm.progress
        case .freeWrite:        score = hasFreeWriteInk ? scoreFreeWrite() : 0
        case .observe, .direct: score = 0
        }
        let didFreeWrite = phase == .freeWrite && hasFreeWriteInk
        let m = captureFreeWriteMeasurements(didFreeWrite: didFreeWrite)
        vm.dashboardStore.recordPhaseSession(
            letter: vm.currentLetterName,
            phase: phase.rawName,
            completed: false,
            score: Double(score),
            schedulerPriority: vm.lastScheduledLetterPriority,
            condition: vm.thesisCondition,
            audioCondition: vm.audioCondition,
            assessment: m.assessment,
            recognition: m.recognition,   // computed above; was dropped (audit 2026-09-04)
            inputDevice: traceInputDevice() ?? vm.detector.effectiveKind.rawValue,
            rawTraceID: m.traceID,
            // The letters this SESSION trained, not the assignment axis
            // (2026-09-17) — under `allFiveLetters` the two differ, and
            // stamping the assignment made the row claim the child was
            // untrained on two letters the child had practised.
            trainedSubset: vm.effectiveTrainedSubset.rawValue,
            phaseDurationSeconds: m.duration,
            frechetDistance: nil,
            checkpointCoverage: m.coverage,
            spatialDeviation: m.spatialDeviation,
            strokeCount: m.strokeProcess?.strokeCount,
            strokeOrder: m.strokeProcess?.matchedReferenceOrderField,
            reversedStrokeCount: m.strokeProcess?.reversedStrokeCount,
            studyMode: vm.studyMode,
            probe: vm.currentProbe?.rawValue,
            // What this SESSION runs under, captured at the row's
            // construction and carried on the record — never re-read at
            // export time, which would stamp an old session with whatever
            // the device says then. nil for a pilot session (all twelve
            // switches at their defaults), so this column is empty on
            // every pilot row.
            comparisonConfiguration: vm.comparisonConfigurationStamp,
            spatialDeviationRaw: m.spatialDeviationRaw,
            // What the phase delivered and why the row exists (batch D):
            // a letter left mid-phase is closed by navigation.
            context: rowContext(for: phase, finalizedBy: .navigation, measurements: m)
        )
    }

    /// The freeWrite-only measurement fields of one row. Captured in the
    /// order that keeps a crash from leaving a record pointing at a
    /// missing trace (trace first). All nil when `didFreeWrite` is false.
    private struct FreeWriteMeasurements {
        var assessment: WritingAssessment?
        var recognition: RecognitionSample?
        var traceID: UUID?
        var duration: Double?
        var coverage: Double?
        var spatialDeviation: Double?
        var spatialDeviationRaw: Double?
        var strokeProcess: StrokeProcessMeasures?
        /// r25: what the attempt check found for this ink (passive on
        /// every row; gates only a child-finished training attempt).
        var attemptCheck: FreeWriteAttemptCheck.Result?
    }

    /// The row context, with the attempt check attached to a free-writing
    /// row that carries ink (r25).
    private func rowContext(for phase: LearningPhase, finalizedBy: RowFinalization,
                            measurements m: FreeWriteMeasurements) -> PhaseRowContext {
        guard let vm else { return PhaseRowContext(finalizedBy: finalizedBy) }
        var context = vm.phaseRowContext(for: phase, finalizedBy: finalizedBy)
        if phase == .freeWrite {
            context.attemptCheck = m.attemptCheck
            // r27: the shear the primary's fit applied (nil with no measure).
            context.spatialFitShearDegrees = m.strokeProcess.map { Double($0.spatialFitShearDegrees) }
        }
        return context
    }

    /// The r25 attempt check over the free-writing buffer as it is now.
    /// Nil without ink, without a loaded reference, or on a multi-cell
    /// grid (never a study session: `reapplyGridPreset` keeps those
    /// single-cell).
    ///
    /// Evaluated ONCE per production (T1R, 2026-11-24): a completion asks
    /// twice, `shouldRejectAttempt` and then `captureFreeWriteMeasurements`,
    /// over the same ink, and each evaluation ran on the main actor
    /// (measured on the iPad, Debug-Study: 250-275 ms each, the 553 ms hang
    /// at the bubble pause's start). The result is reused while the inputs
    /// are exactly the same; any change to the ink, the stroke starts, the
    /// reference or the canvas evaluates again.
    func evaluateAttemptCheck() -> FreeWriteAttemptCheck.Result? {
        guard let vm, vm.grid.cells.count <= 1, !vm.freeWriteRecorder.points.isEmpty,
              let reference = vm.strokeTracker.definition else { return nil }
        let key = AttemptCheckInputs(points: vm.freeWriteRecorder.points,
                                     strokeStartIndices: vm.freeWriteRecorder.strokeStartIndices,
                                     reference: reference,
                                     canvasSize: vm.canvasSize)
        if let cached = attemptCheckCache, cached.inputs == key { return cached.result }
        let result = attemptCheckEvaluator(key.points, key.strokeStartIndices, key.reference,
                                           CGRect(origin: .zero, size: key.canvasSize))
        attemptCheckCache = (key, result)
        return result
    }

    /// Start the stroke analysis of the current free-writing production off
    /// the main actor (`StrokeAnalysisMemo`), with exactly the inputs the
    /// assessment (`scoreFreeWrite`, single cell: the canvas frame) and the
    /// attempt check (`evaluateAttemptCheck`) will pass to `analyze`. Called
    /// at every free-writing lift; a later lift supersedes it.
    func prefetchFreeWriteAnalysis() {
        guard let vm, vm.grid.cells.count <= 1, !vm.freeWriteRecorder.points.isEmpty,
              let reference = vm.strokeTracker.definition else { return }
        freeWriteAnalysisPrefetch = StrokeAnalysisMemo.shared.prefetch(
            points: vm.freeWriteRecorder.points,
            strokeStartIndices: vm.freeWriteRecorder.strokeStartIndices,
            reference: reference,
            frame: CGRect(origin: .zero, size: vm.canvasSize))
    }

    /// The latest prefetch, so a test can wait for it.
    private(set) var freeWriteAnalysisPrefetch: Task<StrokeAnalysisMemo.Key, Never>?

    /// The exact inputs of one attempt check: the cache key.
    struct AttemptCheckInputs: Equatable {
        let points: [CGPoint]
        let strokeStartIndices: [Int]
        let reference: LetterStrokes
        let canvasSize: CGSize
    }

    private var attemptCheckCache: (inputs: AttemptCheckInputs, result: FreeWriteAttemptCheck.Result)?

    /// The check itself; a seam so a test can count evaluations.
    var attemptCheckEvaluator: ([CGPoint], [Int], LetterStrokes, CGRect) -> FreeWriteAttemptCheck.Result = {
        FreeWriteAttemptCheck.evaluate(points: $0, strokeStartIndices: $1, reference: $2, frame: $3)
    }

    private func captureFreeWriteMeasurements(didFreeWrite: Bool) -> FreeWriteMeasurements {
        var m = FreeWriteMeasurements()
        guard let vm, didFreeWrite else { return m }
        m.assessment = vm.lastWritingAssessment
        // Attach the latest recognition reading to the freeWrite row so
        // per-session recognition is recoverable from the CSV.
        m.recognition = vm.lastRecognitionResult.map { rr in
            RecognitionSample(
                predictedLetter: rr.predictedLetter,
                confidence: Double(rr.confidence),
                // Was omitted here (2026-09-04): the exported
                // `recognition_confidence_raw` column — the documented
                // way to quantify the calibrator's effect (D11) — had
                // never carried a value on any phase row, while
                // `ProgressStore.recordRecognitionSample` did carry it.
                rawConfidence: rr.rawConfidence.map { Double($0) },
                isCorrect: rr.isCorrect
            )
        }
        // Capture the raw freeWrite trace BEFORE writing the records (so a
        // crash can't leave a record linked to a missing trace) and BEFORE
        // the buffer clears on the next letter load.
        m.traceID = vm.captureFreeWriteTrace()
        // Measured-phase time: first-to-last raw freeWrite sample
        // (CACurrentMediaTime deltas), end-inclusive — see
        // `FreeWritePhaseRecorder.measuredSpanSeconds` for why the span
        // must not end at the final stroke's start.
        m.duration = vm.freeWriteRecorder.measuredSpanSeconds
        // PRIMARY accuracy outcome: order-invariant spatial deviation
        // via stroke correspondence — see StrokeProcessMeasures and
        // PhaseSessionRecord.spatialDeviation.
        m.spatialDeviation = vm.lastFreeWriteSpatialDeviation.map { Double($0) }
        // SECONDARY (r6): the same distance without the bounding-box fit.
        m.spatialDeviationRaw = vm.lastFreeWriteSpatialDeviationRaw.map { Double($0) }
        // SECONDARY: checkpoint coverage of the freeWrite trace.
        // `resetForPhaseTransition` reset the tracker on entry to
        // freeWrite, so this reads the freeWrite pass alone and not the
        // guided pass before it. Saturates at 1.0 — kept for continuity
        // with earlier rounds, not as the primary.
        m.coverage = Double(vm.grid.aggregateProgress)
        // SECONDARY process outcomes (2026-09-03): stroke count/order/
        // direction — see StrokeProcessMeasures.
        m.strokeProcess = vm.lastFreeWriteStrokeProcess
        // r25: the attempt check, from the same buffer, before the next
        // load clears it.
        m.attemptCheck = evaluateAttemptCheck()
        return m
    }

    // MARK: - FreeWrite recognizer-gated completion

    /// Called once the recognizer returns. Routes to retry only when
    /// the model is *confident the letter is wrong* (orange tier:
    /// `!isCorrect && confidence > 0.7`); everything else celebrates so
    /// uncertain models can't lock the child out.
    func completePostFreeWriteRecognition(score: CGFloat,
                                          result: RecognitionResult?,
                                          finalizedBy: RowFinalization = .child) {
        guard let vm else { return }
        // One binding decides and carries the value. The previous shape
        // computed a Bool from `if let r = result`, then re-unwrapped
        // `result!` in the branch the Bool guarded — safe, but the flag
        // was the only reason a force-unwrap was needed at all.
        //
        // In a study session the RECOGNIZER never forces a retry: that
        // would manipulate the time-to-complete outcome and vary trial
        // counts between children. The recognition sample is still
        // recorded (passive data). The one retry a study session has is
        // the r25 geometry attempt check below (at most
        // `FreeWriteAttemptCheck.maxRetries`, i.e. 2).
        if let r = result, !vm.studyMode, !r.isCorrect, r.confidence > 0.7 {
            requestFreeWriteRetry(result: r)
        } else if shouldRejectAttempt(finalizedBy: finalizedBy) {
            // r25 (David's ruling 2026-11-15): the study's one retry rule.
            // A non-attempt — scribble, line, shape nowhere near the
            // letter, clearly wrong letter — is recorded as its own row
            // and the child is asked to try again, at most
            // `FreeWriteAttemptCheck.maxRetries` times; the attempt after
            // that is accepted whatever it is, with no failure message.
            // Same rule in every arm; geometry only, so the recognizer
            // (`result`) never decides it.
            recordRejectedAttempt(score: score)
            vm.freeWriteAttempt += 1
            requestFreeWriteRetry(result: nil)
        } else {
            celebrateFreeWrite(score: score, result: result, finalizedBy: finalizedBy)
        }
    }

    /// Whether the r25 attempt check sends this production back. Study
    /// TRAINING passes only, finished by the child (the lift's quiet
    /// window): a cold probe is an outcome measure and is never retried,
    /// and a production the proctor, the backgrounding or the export
    /// closed is not the child's to repeat. Retries are capped.
    private func shouldRejectAttempt(finalizedBy: RowFinalization) -> Bool {
        guard let vm, vm.studyMode, finalizedBy == .child, vm.currentProbe == nil,
              vm.freeWriteAttempt <= FreeWriteAttemptCheck.maxRetries,
              let check = evaluateAttemptCheck() else { return false }
        return !check.passed
    }

    /// The rejected attempt's own row (r25): free writing, `completed:
    /// false`, finalised `.attemptRejected`, with its ink's measures, raw
    /// trace, recognition reading and attempt check. Written BEFORE the
    /// retry clears the buffer, so no attempt's ink is ever lost (audit
    /// 2026-11-15 B, finding 2).
    private func recordRejectedAttempt(score: CGFloat) {
        guard let vm else { return }
        let m = captureFreeWriteMeasurements(didFreeWrite: true)
        vm.dashboardStore.recordPhaseSession(
            letter: vm.currentLetterName,
            phase: LearningPhase.freeWrite.rawName,
            completed: false,
            score: Double(score),
            schedulerPriority: vm.lastScheduledLetterPriority,
            condition: vm.thesisCondition,
            audioCondition: vm.audioCondition,
            assessment: m.assessment,
            recognition: m.recognition,
            inputDevice: traceInputDevice() ?? vm.detector.effectiveKind.rawValue,
            rawTraceID: m.traceID,
            trainedSubset: vm.effectiveTrainedSubset.rawValue,
            phaseDurationSeconds: m.duration,
            frechetDistance: nil,
            checkpointCoverage: m.coverage,
            spatialDeviation: m.spatialDeviation,
            strokeCount: m.strokeProcess?.strokeCount,
            strokeOrder: m.strokeProcess?.matchedReferenceOrderField,
            reversedStrokeCount: m.strokeProcess?.reversedStrokeCount,
            studyMode: vm.studyMode,
            probe: vm.currentProbe?.rawValue,
            comparisonConfiguration: vm.comparisonConfigurationStamp,
            spatialDeviationRaw: m.spatialDeviationRaw,
            context: rowContext(for: .freeWrite, finalizedBy: .attemptRejected, measurements: m)
        )
    }

    private func celebrateFreeWrite(score: CGFloat,
                                    result: RecognitionResult?,
                                    finalizedBy: RowFinalization) {
        guard let vm else { return }
        // Study sessions: no KP reference-line overlay (a learning
        // intervention), no recognition badge, no praise — all arms end
        // freeWrite identically with no post-trial feedback (audit C2).
        if !vm.studyMode {
            vm.overlayQueue.enqueue(.kpOverlay)
            if let r = result, r.confidence >= 0.4 {
                vm.overlayQueue.enqueueBeforeCelebration(.recognitionBadge(r))
            }
            // Schule freeWrite uses a generic "Gut gemacht!" — letter-naming
            // feedback ("Du hast ein K geschrieben!") belongs in Werkstatt
            // where naming what the model saw is the point. Celebration
            // "Super gemacht!" follows from `recordSessionCompletion`.
            vm.speech.speak("Gut gemacht!")
            if vm.enablePaperTransfer {
                vm.overlayQueue.enqueue(.paperTransfer(letter: vm.currentLetterName))
            }
        }
        // Final-phase advance — sets isLetterSessionComplete but
        // leaves currentPhase at .freeWrite; returns false.
        _ = vm.phaseController.advance(score: score)
        recordSessionCompletion(finalizedBy: finalizedBy)
    }

    private func requestFreeWriteRetry(result: RecognitionResult?) {
        guard let vm else { return }
        vm.didCompleteCurrentLetter = false   // a retry re-opens the production
        // Visual badge (casual path only) so the child sees what the model
        // thought; a study session shows no overlay at all (audit C2).
        // No letter-naming verbal mirror in Schule — that belongs in
        // Werkstatt. "Probier's nochmal" below is the audio retry cue.
        if !vm.studyMode, let result, result.confidence >= 0.4 {
            vm.overlayQueue.enqueue(.recognitionBadge(result))
        }
        // Reset freeWrite state so the next stroke starts clean.
        vm.clearRecognitionForRetry()
        vm.touchDispatcher.resetTouchState()
        vm.strokeTracker.reset()
        if vm.letters.indices.contains(vm.letterIndex) {
            vm.reloadStrokeCheckpoints(for: vm.letters[vm.letterIndex])
        }
        // `clearAll` also drops the guided score the Schule world's
        // transition card reads; a retry is still the same letter's
        // free writing, so it is carried over.
        let guidedScore = vm.freeWriteRecorder.lastGuidedScore
        vm.freeWriteRecorder.clearAll()
        vm.freeWriteRecorder.lastGuidedScore = guidedScore
        vm.freeWriteRecorder.startSession()
        vm.activePath.removeAll(keepingCapacity: true)
        vm.toast("Probier's nochmal")
        vm.prompts.play(.retryCue, fallbackText: "Probier's nochmal")
    }

    // MARK: - Final-phase pipeline

    private func recordSessionCompletion(finalizedBy: RowFinalization = .child) {
        guard let vm else { return }
        #if DEBUG
        // Test-only: the XCUI tracer reads a completed letter's scores
        // after the study auto-advance has moved on (no-op unless armed).
        TracingGeometryTestLog.shared.recordCompletion(of: vm)
        #endif
        // Study sessions: no celebration overlay, chime, or phrase —
        // the proctor advances via the nav arrows (audit C1/C2). The
        // chime/prompt calls below are the casual path's per-letter
        // celebration and are skipped under studyMode on purpose. (This
        // used to say `prompts` is NullPromptPlayer there; since P3 a study
        // session's prompts are the real, recorded voiceover.) The study's
        // one celebration is now at the end of the final test (r27).
        if !vm.studyMode {
            vm.overlayQueue.enqueue(.celebration(stars: vm.phaseController.starsEarned))
            // Same chime + "Super gemacht!" regardless of star count so a
            // 1-star child still hears genuine encouragement.
            vm.prompts.playSuccessChime()
            vm.prompts.play(.celebration,
                            fallbackText: ChildSpeechLibrary.celebration)
        } else if vm.currentProbe == nil, vm.isLastLetterOfSet, vm.isFinalPassOfLetter {
            // THE END OF THE CHILD'S TRAINING (protocol r27). The one study
            // celebration, "Super gemacht!", used to play here and finish the
            // set. It moves to the end of the FINAL TEST (`finishFinalTest`):
            // after the last trained letter comes a silent bubble pause, then
            // each trained letter once more from memory, and only then the
            // celebration, the hold ("Nächstes Kind") and the end screen.
            //
            // TRAINING PASSES ONLY (protocol r7, audits C1-tvm-a-01 /
            // C2-tvm-b-01 / B2-01 / H2-01): `currentProbe == nil` keeps a cold
            // probe — and the final-test letters, which are probes — from
            // starting the pause again. Per-LETTER silence stays (C1/C2: a
            // per-letter reward cannot tell a good session from a bad one).
            // Nothing is chimed, drawn or enqueued here any more: the pause is
            // a state transition, the view and the timers belong to the view
            // model (`beginFinalTestPause`).
            vm.beginFinalTestPause()
        }
        let accuracy = Double(vm.phaseController.overallScore)
        let now = CACurrentMediaTime()
        let liveSlice = vm.letterLoadTime.map { now - $0 } ?? 0
        let duration = vm.letterActiveTimeAccumulated + liveSlice
        // Iterate the TYPED scores. `rawName` is applied once, at the
        // single point the string is actually needed (the store's `phase`
        // argument), so every branch below compares LearningPhase values
        // the compiler checks rather than strings it cannot.
        let phaseScores = vm.phaseController.phaseScores
        let didFreeWrite = phaseScores.keys.contains(.freeWrite)
        // Still needed as [String: Double] for `commitCompletion`, whose
        // signature is the persisted `LetterProgress.phaseScores` shape.
        let scores: [String: Double] = Dictionary(
            uniqueKeysWithValues: phaseScores.map { ($0.key.rawName, Double($0.value)) }
        )
        // Capture the input mode so the export can distinguish a finger
        // session's pressureControl == 1.0 (no force data) from a
        // low-variance pencil session.
        let device = vm.detector.effectiveKind.rawValue
        // The freeWrite-only fields, trace captured first; all nil when
        // no freeWrite phase ran. `frechetDistance` is RETIRED
        // (2026-09-04) — always nil, kept as a parameter only for
        // Codable/protocol backward compat.
        let m = captureFreeWriteMeasurements(didFreeWrite: didFreeWrite)
        // Rows in canonical phase order (2026-09-04): iterating the
        // dictionary wrote the four rows of one letter in arbitrary order
        // under near-identical `recordedAt` stamps, so any consumer
        // sorting by time saw a per-letter order that changed run to run.
        for phase in LearningPhase.allCases {
            guard let phaseScore = phaseScores[phase] else { continue }
            // P-04: a finished phase already written when this letter was
            // abandoned (a failed seal leaves the child writing on) is not
            // written a second time.
            guard !abandonmentRecordedFinishedPhases.contains(phase) else { continue }
            recordCompletedPhaseRow(phase, score: phaseScore, finalizedBy: finalizedBy,
                                    measurements: m, device: device)
        }
        commitCompletion(letter: vm.currentLetterName,
                         accuracy: accuracy,
                         duration: duration,
                         phaseScores: scores)
        // The end-of-session screen (2026-11-04) now follows the FINAL TEST
        // (r27): `finishFinalTest` decides it, after the last test letter's
        // row is recorded.
        // Comparison switch only: repeat the SAME letter when the
        // researcher has asked for more than one pass (the supervisor's
        // "Buchstabe dreimal?"). Placed AFTER the recording deliberately —
        // every pass then lands as its own rows, which is what makes the
        // comparison readable at all. At the default of 1 this is one
        // boolean test and nothing else happens.
        vm.repeatCurrentLetterIfConfigured()
    }

    /// One `completed: true` row for a finished phase — the shape
    /// `recordSessionCompletion` writes, shared with the abandonment path
    /// (P-04) so a finished phase is recorded one way whichever route
    /// writes it. The freeWrite-only fields are filled only for
    /// `.freeWrite`.
    private func recordCompletedPhaseRow(_ phase: LearningPhase, score phaseScore: CGFloat,
                                         finalizedBy: RowFinalization,
                                         measurements m: FreeWriteMeasurements,
                                         device: String) {
        guard let vm else { return }
        // One typed comparison gates all measurement fields. A
        // wrong phase here is the defect PhaseRecordAttachmentTests
        // exists to catch; a wrong *spelling* is no longer possible.
        let isFreeWrite = phase == .freeWrite
        vm.dashboardStore.recordPhaseSession(
            letter: vm.currentLetterName,
            phase: phase.rawName,
            completed: true,
            score: Double(phaseScore),
            schedulerPriority: vm.lastScheduledLetterPriority,
            condition: vm.thesisCondition,
            audioCondition: vm.audioCondition,
            assessment: isFreeWrite ? m.assessment : nil,
            recognition: isFreeWrite ? m.recognition : nil,
            // The freeWrite row says what wrote THIS trace; the
            // detector's hysteresis can still say "pencil" for a
            // finger-written letter (audit 2026-09-05).
            inputDevice: isFreeWrite ? (traceInputDevice() ?? device) : device,
            rawTraceID: isFreeWrite ? m.traceID : nil,
            // Same correction as the incomplete-row stamp above:
            // this column says which letters the CHILD trained, so it
            // reads the session's trained set, not the assignment
            // axis. Identical value with the comparison switch off.
            trainedSubset: vm.effectiveTrainedSubset.rawValue,
            phaseDurationSeconds: isFreeWrite ? m.duration : nil,
            frechetDistance: nil,
            checkpointCoverage: isFreeWrite ? m.coverage : nil,
            spatialDeviation: isFreeWrite ? m.spatialDeviation : nil,
            strokeCount: isFreeWrite ? m.strokeProcess?.strokeCount : nil,
            strokeOrder: isFreeWrite ? m.strokeProcess?.matchedReferenceOrderField : nil,
            reversedStrokeCount: isFreeWrite ? m.strokeProcess?.reversedStrokeCount : nil,
            studyMode: vm.studyMode,
            probe: vm.currentProbe?.rawValue,
            // Same stamp, same rule as the incomplete-row site above:
            // captured here, from the session, and never at export.
            comparisonConfiguration: vm.comparisonConfigurationStamp,
            spatialDeviationRaw: isFreeWrite ? m.spatialDeviationRaw : nil,
            // Each phase's own delivery; every row of the letter shares
            // what closed it (batch D).
            context: rowContext(for: phase, finalizedBy: finalizedBy, measurements: m)
        )
    }

    /// Shared completion side-effects: durable progress + streak +
    /// dashboard row, cloud sync, difficulty-tier adaptation, HUD.
    /// Single funnel for both the per-letter stroke-completion path and
    /// the multi-phase session completion path.
    func commitCompletion(letter: String,
                          accuracy: Double,
                          duration: TimeInterval,
                          phaseScores: [String: Double]? = nil) {
        guard let vm else { return }
        // Word sequences fan out per-cell for progress + streak (each
        // letter counts toward its own mastery), but use the word title
        // for the dashboard/adaptation row so analytics can distinguish
        // word sessions from single-letter sessions.
        let lettersToRecord: [String]
        let dashboardLabel: String
        let isWordSequence: Bool
        if case .word(let word) = vm.grid.sequence.kind {
            lettersToRecord = vm.grid.cells.map(\.item.letter)
            dashboardLabel = word
            isWordSequence = true
        } else {
            lettersToRecord = [letter]
            dashboardLabel = letter
            isWordSequence = false
        }

        let speed: Double? = vm.checkpointsPerSecond > 0 ? Double(vm.checkpointsPerSecond) : nil
        // Recognition lands async; pass whatever's latched so sessions
        // finishing after the recognizer returns still populate the
        // dashboard's confidence series.
        let rr = vm.lastRecognitionResult
        // The freeWrite phase's own geometric form accuracy (nil when no
        // freeWrite ran this session — `.control`/`.guidedOnly` land
        // here too) — the correct instrument for
        // `formAccuracyHistory`/the calibrator's practised-letter boost.
        // NOT the same value as `rr.confidence` (see recordCompletion's
        // doc comment for the 2026-09-04 fix this replaces).
        let formAccuracy = vm.lastWritingAssessment.map { Double($0.formAccuracy) }
        // R-030: a cold probe is a measurement, not practice; it must not
        // feed the child's learning progress. Probe-stamped research rows
        // and session records are written elsewhere and are unaffected.
        if vm.currentProbe == nil {
            for l in lettersToRecord {
                vm.progressStore.recordCompletion(for: l, accuracy: accuracy,
                                                  phaseScores: phaseScores, speed: speed,
                                                  recognitionResult: rr, formAccuracy: formAccuracy)
            }
            // Variant tracking is single-letter only.
            if !isWordSequence, vm.showingVariant, vm.letters.indices.contains(vm.letterIndex),
               let variantID = vm.letters[vm.letterIndex].variants?.first {
                vm.progressStore.recordVariantUsed(for: letter, variantID: variantID)
            }
        }
        // The store isn't @Observable; this mirror is the SwiftUI bridge.
        vm.refreshProgressMirror()
        // Study sessions: no streak accrual, no badge unlock overlays —
        // reward systems are off so all arms are identical (audit C2).
        if !vm.studyMode {
            let newRewards = vm.streakStore.recordSession(
                date: Date(),
                lettersCompleted: lettersToRecord,
                accuracy: accuracy,
                dailyGoalReached: vm.completionsToday >= vm.dailyGoal   // progress was committed above
            )
            // Slot freshly-unlocked badges ahead of the celebration the
            // child is already expecting.
            for event in newRewards {
                vm.overlayQueue.enqueueBeforeCelebration(.rewardCelebration(event))
            }
        }
        // `wallClock` includes backgrounded time; `duration` excludes it.
        let wallClock = vm.letterLoadedDate.map { Date().timeIntervalSince($0) }
        let device = vm.detector.effectiveKind.rawValue
        vm.dashboardStore.recordSession(letter: dashboardLabel, accuracy: accuracy,
                                        durationSeconds: duration,
                                        wallClockSeconds: wallClock,
                                        date: Date(),
                                        condition: vm.thesisCondition,
                                        inputDevice: device,
                                        audioCondition: vm.audioCondition,
                                        studyMode: vm.studyMode,
                                        probe: vm.currentProbe?.rawValue,
                                        // The phase rows' stamps (R-123).
                                        trainedSubset: vm.effectiveTrainedSubset.rawValue,
                                        comparisonConfiguration: vm.comparisonConfigurationStamp)

        // Difficulty-tier adaptation — gated on studyMode, same shape as
        // the errorless-learning ramp (`load(letter:)`) and the
        // reward/streak block just above: "guided difficulty is held
        // constant" is the stated study design intent. Flagged
        // 2026-09-04 (DECISIONS.md D12) because this block itself ran
        // unconditionally with no LOCAL guard — but it never actually
        // drifted: `TracingViewModel.init` already substitutes
        // `FixedAdaptationPolicy(currentTier: .standard)` for
        // `vm.adaptationPolicy` whenever `studyMode` is true (or
        // condition is `.control`), and `FixedAdaptationPolicy.record`
        // is a no-op with a constant `currentTier` — so `record()` did
        // nothing and the two reassignments below were re-writing the
        // same `.standard` value every time. Confirmed by
        // `StudyCleanConfigTests.studyMode_fixesDifficulty`
        // (`vm.adaptationPolicy is FixedAdaptationPolicy`, already
        // green). This gate is therefore a no-op in the current build,
        // added for local self-evidence — the invariant no longer
        // depends on a reader also knowing the DI substitution in
        // `TracingViewModel.init` — and as a guard against a future
        // change to that substitution silently reintroducing real
        // drift.
        if !vm.studyMode {
            let adaptSample = AdaptationSample(letter: dashboardLabel,
                                               accuracy: CGFloat(accuracy),
                                               completionTime: duration)
            vm.adaptationPolicy.record(adaptSample)
            vm.currentDifficultyTier         = vm.adaptationPolicy.currentTier
            vm.strokeTracker.radiusMultiplier = vm.currentDifficultyTier.radiusMultiplier
        }

        vm.showCompletionHUD()
    }
}
