import Foundation

// MARK: - Export format

enum DashboardExportFormat {
    case csv
    /// Tab-separated variant of `csv`. SPSS / R import TSV without the
    /// escape-quoting confusion CSVs hit on comma-bearing fields.
    case tsv
    case json
}

// MARK: - Typed export errors

enum ExportError: Error, Equatable {
    case encodingFailed(String)
    case writeFailed(String)
}

// MARK: - Multi-participant export source

/// One participant's complete export inputs — the live participant's, or
/// a sealed `ArchivedParticipant`'s, presented identically so the
/// combined-export functions below don't need to know which (2026-09-14).
struct ParticipantExportSource {
    let snapshot: DashboardSnapshot
    let participantId: UUID
    let progress: [String: LetterProgress]
    let rawTraces: [RawTrace]
    let enrolledAt: Date?
}

// MARK: - Exporter

/// Converts a ``DashboardSnapshot`` to shareable file data.
/// No UIKit/SwiftUI dependency — kept in Core so it's testable on Linux CI.
struct ParentDashboardExporter {

    // MARK: CSV / TSV

    /// Produces a UTF-8 CSV with a `# participantId=...` header, one
    /// row per letter, per-session durations, per-phase records, and
    /// aggregate thesis metrics. The participantId header lets A/B
    /// analysis align data across installs.
    static func csvData(from snapshot: DashboardSnapshot,
                         participantId: UUID = ParticipantStore.participantId,
                         progress: [String: LetterProgress] = [:],
                         enrolledAt: Date? = ParticipantStore.enrolledAt) -> Data {
        delimitedData(from: snapshot, participantId: participantId,
                       progress: progress, enrolledAt: enrolledAt, separator: ",")
    }

    /// Tab-separated variant of `csvData`. Same row layout.
    static func tsvData(from snapshot: DashboardSnapshot,
                         participantId: UUID = ParticipantStore.participantId,
                         progress: [String: LetterProgress] = [:],
                         enrolledAt: Date? = ParticipantStore.enrolledAt) -> Data {
        delimitedData(from: snapshot, participantId: participantId,
                       progress: progress, enrolledAt: enrolledAt, separator: "\t")
    }

    /// Shared row builder behind csvData / tsvData. Single
    /// implementation keeps both formats in lock-step on columns.
    /// RFC 4180 quoting for one field of a delimited row: a field that
    /// contains the separator, a double quote, or a line break is wrapped
    /// in double quotes with inner quotes doubled; every other field is
    /// emitted verbatim, so rows without such fields are byte-identical
    /// to before. Needed because `strokeOrder` is comma-joined
    /// (`StrokeProcessMeasures.matchedReferenceOrderField`, e.g. "0,2,1"
    /// for a crossbar-first A): unquoted, a multi-stroke letter's CSV row
    /// split into extra columns and shifted `reversedStrokeCount`,
    /// `studyMode` and `probe` right (audit 2026-09-04, class one).
    /// A field with a COMMA is quoted in every format, tab-separated too
    /// (r27, audit 2026-11-23): `strokeOrder` ("0,1") is the one such value,
    /// and written bare into a TSV a German-locale tool reads it as the
    /// decimal 0,1. Quoting marks it as text for any importer that honours
    /// quotes; a spreadsheet that infers types regardless (Excel does) is a
    /// limit this cannot lift. No other field is touched: a leading "-" or
    /// "=" is not neutralised, because the file does not do that anywhere
    /// and a negative number (`spatialFitShearDegrees`) is data.
    static func delimitedField(_ field: String, separator sep: String) -> String {
        guard field.contains(sep) || field.contains(",") || field.contains("\"")
                || field.contains("\n") || field.contains("\r") else {
            return field
        }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    /// One delimited data row, every field through `delimitedField`
    /// (R-123: the letter, duration and metric blocks used to join raw).
    static func quotedRow(_ fields: [String], _ sep: String) -> String {
        fields.map { delimitedField($0, separator: sep) }.joined(separator: sep)
    }

    /// Columns appended to every phase row after `spatialDeviationRaw`,
    /// in order (R-123: participant and row id).
    /// R-020: why the row was written and what its phase delivered —
    /// counts, the output route at its start and end, the device state at
    /// its start, the voice, the recognizer, and the binary and launch
    /// that wrote it. All empty on a row written before batch D.
    /// Protocol r11 appends the observe-sound columns after the build
    /// columns, newest-last (record-only; see `PhaseDelivery`): filled on
    /// observe rows only, empty on every other row and before r11.
    static let phaseRowAppendedColumns: [String] = [
        "participantId", "rowId", "finalizedBy", "probeAttempt",
        "observeRestarts", "strokesCancelled", "routeChanges", "interruptions",
        "outputRouteAtStart", "outputRouteAtEnd", "outputVolume", "outputLatency",
        "otherAudioPlaying", "secondaryAudioHint", "voiceId", "recognizerAvailable",
        "guidedAccess", "idleTimerDisabled", "lowPowerMode", "thermalState", "batteryLevel",
    ] + buildColumns + observeSoundColumns + ["soundEngine"] + envelopeColumns + attemptColumns + r27Columns + finalTestColumns + recognizerColumns

    /// Protocol r27's columns, newest-last (after the r25 attempt columns):
    /// the shear the primary `spatialDeviation`'s fit applied, in degrees
    /// (`PhaseSessionRecord.spatialFitShearDegrees`; empty on a row with no
    /// measured deviation and before r27), and whether the row's phase
    /// delivered the arm's sound (`armSoundDelivered`).
    static let r27Columns: [String] = ["spatialFitShearDegrees", "armSoundDelivered"]

    /// Whether the phase this row records delivered its arm's sound.
    /// `audioCondition` stays the ASSIGNED arm; this is what the child heard.
    /// false in the silent arm. false on a cold-probe row recorded sound-off:
    /// r1 and r12 onward (r12: every probe sound-off in every arm); a probe
    /// row written under r2-r11 had the arm's sound (DECISIONS r12, "Data").
    /// A probe row with no `protocolRevision` (r1-r3) cannot say which: empty.
    /// True otherwise (observe, guided and free writing keep the arm's sound).
    /// Derived from fields the row already carries, so the JSON consumer can
    /// apply the same rule; `probe` is read AFTER `withDerivedPostTestTags`,
    /// which tags a trained letter's final r1-r11 training free-writing as
    /// "posttest" — a row that had sound, and is reported as such.
    static func armSoundDelivered(_ rec: PhaseSessionRecord) -> Bool? {
        if rec.audioCondition == .silent { return false }
        guard rec.probe != nil else { return true }
        guard let revision = rec.protocolRevision else { return nil }
        return (2...11).contains(revision)
    }

    /// Protocol r25's free-writing attempt-check columns, newest-last
    /// (after the r17 envelope columns): the attempt number within the
    /// pass and what `FreeWriteAttemptCheck` found for the row's ink.
    /// Filled on free-writing rows only; empty on every other row and
    /// before r25.
    static let attemptColumns: [String] = [
        "freeWriteAttempt", "attemptCheckPassed", "attemptCheckScore",
        "attemptCheckLengthRatio", "attemptCheckExtraReversals",
    ]

    /// Protocol r17's per-child envelope timing columns (RULINGS 2026-11-05), after `soundEngine`: the hold and stall in force at the
    /// end of the phase and the stroke gaps measured in it.
    static let envelopeColumns: [String] = ["liftHoldSeconds", "stallSeconds", "strokeGaps", "strokeGapMedianSeconds"]

    /// Protocol r11's observe-sound columns, in order.
    static let observeSoundColumns: [String] = [
        "observeLossesDuringSound", "observeLossesWithoutSound",
        "observeSoundSeconds", "observeSoundDeliveredSeconds",
    ]

    /// Protocol r27's final-test columns, newest-last (after the r25
    /// attempt columns): the glimpse planned and shown, the pause planned,
    /// the latency from the glyph hiding to the first touch, and (lane B2) how
    /// often an interruption cut the glimpse and restarted it. Filled on
    /// final-test rows only; empty on every other row and before r27.
    static let finalTestColumns: [String] = [
        "glimpseSecondsPlanned", "glimpseSecondsShown", "pauseSecondsPlanned",
        "glimpseHiddenToFirstTouchSeconds", "glimpseRestarts",
    ]

    /// Audit R-041's columns, newest-last (after the r27 final-test
    /// columns): the recognizer model ("sha256:" + 16 hex of the compiled
    /// model) and the compute units it ran on. Filled on every row written
    /// once the model loaded; empty before.
    static let recognizerColumns: [String] = ["recognizerModel", "recognizerComputeUnits"]

    /// The values for `phaseRowAppendedColumns`, in the same order.
    static func phaseRowAppendedFields(_ rec: PhaseSessionRecord, participantId: UUID) -> [String] {
        let d = rec.delivery
        let e = d?.atStart
        let int: (Int?) -> String = { $0.map(String.init) ?? "" }
        let bool: (Bool?) -> String = { $0.map(String.init) ?? "" }
        return [
            participantId.uuidString, rec.rowId?.uuidString ?? "", rec.finalizedBy ?? "",
            int(rec.probeAttempt),
            int(d?.observeRestarts), int(d?.strokesCancelled), int(d?.routeChanges), int(d?.interruptions),
            e?.outputRoute ?? "", d?.outputRouteAtEnd ?? "",
            e?.outputVolume.map { ParentDashboardExporter.fmt4($0) } ?? "",
            e?.outputLatency.map { ParentDashboardExporter.fmt6($0) } ?? "",
            bool(e?.otherAudioPlaying), bool(e?.secondaryAudioHint),
            d?.voiceId ?? "", bool(d?.recognizerAvailable),
            bool(e?.guidedAccess), bool(e?.idleTimerDisabled), bool(e?.lowPowerMode),
            e?.thermalState ?? "", e?.batteryLevel.map { ParentDashboardExporter.fmt4($0) } ?? "",
        ] + buildFields(d?.build) + [
            int(d?.observeLossesDuringSound), int(d?.observeLossesWithoutSound),
            d?.observeSoundSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
            d?.observeSoundDeliveredSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
            d?.soundEngine ?? "",
            d?.liftHoldSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
            d?.stallSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
            int(d?.strokeGaps),
            d?.strokeGapMedianSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
            int(rec.freeWriteAttempt), bool(rec.attemptCheckPassed),
            rec.attemptCheckScore.map { ParentDashboardExporter.fmt3($0) } ?? "",
            rec.attemptCheckLengthRatio.map { ParentDashboardExporter.fmt3($0) } ?? "",
            int(rec.attemptCheckExtraReversals),
            rec.spatialFitShearDegrees.map { ParentDashboardExporter.fmt3($0) } ?? "",
            bool(armSoundDelivered(rec)),
            rec.glimpseSecondsPlanned.map { ParentDashboardExporter.fmt3($0) } ?? "",
            rec.glimpseSecondsShown.map { ParentDashboardExporter.fmt3($0) } ?? "",
            rec.pauseSecondsPlanned.map { ParentDashboardExporter.fmt3($0) } ?? "",
            rec.glimpseHiddenToFirstTouchSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
            int(rec.glimpseRestarts),
            d?.recognizerModel ?? "", d?.recognizerComputeUnits ?? "",
        ]
    }

    /// The device state, as the enrolment block names it (R-020, R-018).
    static let environmentColumns: [String] = [
        "outputRoute", "outputVolume", "outputLatency", "otherAudioPlaying", "secondaryAudioHint",
        "guidedAccess", "idleTimerDisabled", "lowPowerMode", "thermalState", "batteryLevel",
    ]

    static func environmentFields(_ e: EnvironmentStamp?) -> [String] {
        let bool: (Bool?) -> String = { $0.map(String.init) ?? "" }
        return [
            e?.outputRoute ?? "",
            e?.outputVolume.map { ParentDashboardExporter.fmt4($0) } ?? "",
            e?.outputLatency.map { ParentDashboardExporter.fmt6($0) } ?? "",
            bool(e?.otherAudioPlaying), bool(e?.secondaryAudioHint),
            bool(e?.guidedAccess), bool(e?.idleTimerDisabled), bool(e?.lowPowerMode),
            e?.thermalState ?? "", e?.batteryLevel.map { ParentDashboardExporter.fmt4($0) } ?? "",
        ]
    }

    /// The binary and launch (R-020).
    static let buildColumns: [String] = [
        "launchId", "previousRunAbnormal", "appVersion", "buildConfiguration",
        "buildUUID", "osVersion", "deviceModel",
    ]

    static func buildFields(_ b: BuildStamp?) -> [String] {
        [b?.launchId ?? "", b?.previousRunAbnormal.map(String.init) ?? "", b?.appVersion ?? "",
         b?.buildConfiguration ?? "", b?.buildUUID ?? "", b?.osVersion ?? "", b?.deviceModel ?? ""]
    }

    /// `timeZone` only labels the `# timezone=` header line; every exported
    /// instant is UTC. It exists so a golden-file test can pin that one
    /// machine-dependent byte (D11 item 4) without mutating the process's
    /// default zone. Production callers take the default, `.current`, so the
    /// output is unchanged.
    private static func delimitedData(
        from snapshot: DashboardSnapshot,
        participantId: UUID,
        progress: [String: LetterProgress],
        enrolledAt: Date?,
        separator sep: String,
        timeZone: TimeZone = .current
    ) -> Data {
        var lines: [String] = []
        lines.append("# participantId=\(participantId.uuidString)")
        // Enrolment timestamp lets consumers reproduce the
        // pre-enrollment filtering rule and audit skipped records.
        if let enrolledAt {
            lines.append("# enrolledAt=\(ParentDashboardExporter.isoTimestamp(enrolledAt))")
        }
        // Timezone label for cross-timezone / DST-aware interpretation.
        lines.append("# timezone=\(timeZone.identifier)")
        // The rows of this block the export did NOT attribute to this child
        // (B3, protocol r16): written before the enrolment, or under
        // another enrolment's id. Always present, 0 when none.
        lines.append("# droppedPreEnrolmentRows=\(droppedRowCount(snapshot, participantId: participantId, enrolledAt: enrolledAt))")
        lines.append("")

        // Letter-aggregate columns:
        //   speedTrend — semicolon-joined per-letter writing-speed
        //                series feeding the automatisation bonus.
        //   freeformCompletionCount — blank-canvas completions tracked
        //                separately from guided mastery.
        // `retrievalAccuracy` REMOVED 2026-12-14 (COVGAP15): its writer
        // (the retrieval prompt) was deleted by COVGAP14, so it was always
        // empty. docs/DECISIONS.md, R-120 follow-up.
        // `averageAccuracy` REMOVED 2026-09-16 (supervisor ruling): it
        // mixed arms (`accuracySamples` carries no condition tag) AND
        // mixed phases (fed by `overallScore`, which under the
        // three-phase flow has a mathematical floor of 1/3 — D12), while
        // being none of the outcomes Ch.6 defines. It could only mislead
        // an exploratory read of the export. See docs/APP_DOCUMENTATION.md
        // export-schema appendix for the removal note.
        lines.append(["letter","sessionCount","trend","recognitionSamples","recognitionAvg","speedTrend","freeformCompletionCount"].joined(separator: sep))
        let sorted = snapshot.letterStats.values.sorted { $0.letter < $1.letter }
        for stat in sorted {
            let tnd = ParentDashboardExporter.fmt6(stat.trend)
            let cnt = stat.accuracySamples.count
            let prog = progress[stat.letter]
            let acc = prog?.recognitionAccuracy ?? []
            let recCount = acc.count
            let recAvg = acc.isEmpty
                ? "" : ParentDashboardExporter.fmt4(acc.reduce(0, +) / Double(acc.count))
            let speedField = (prog?.speedTrend ?? [])
                .map { ParentDashboardExporter.fmt4($0) }
                .joined(separator: ";")
            let freeformField = prog?.freeformCompletionCount.map { String($0) } ?? ""
            lines.append(quotedRow([stat.letter, "\(cnt)", tnd, "\(recCount)", recAvg, speedField, freeformField], sep))
        }
        lines.append("")

        // Full ISO-8601 timestamp alongside day-level dateString lets
        // analysis recover time-of-day signal. wallClockSeconds covers
        // backgrounded intervals so engagement-vs-practice is
        // recoverable. Legacy rows emit empty strings for new columns.
        // `letter` (appended last for legacy column order) ties the
        // duration to the practised letter directly — the pilot's
        // per-letter time-to-complete no longer needs a `recordedAt`
        // join against the per-phase rows. Empty for legacy records.
        // Filtered on enrolment like the phase rows (review 2026-09-05: the
        // D11#1 filter never reached this block); stamped with the arm /
        // study flag / probe so a duration attributes without a join.
        // B3 (r16): membership, not wall clock — see `belongs`.
        let enrolledDurations = snapshot.sessionDurations.filter { rec in
            belongs(enrolmentId: rec.enrolmentId, recordedAt: rec.recordedAt,
                    participantId: participantId, enrolledAt: enrolledAt)
        }
        // R-123 (audit 2026-10-13): `participantId`, `rowId`, and the phase
        // rows' `trainedSubset` / `comparisonConfiguration` /
        // `protocolRevision`, appended in turn — every export re-emits every
        // child, so merged files had no dedupe key and no participant per
        // row; and a duration attributed to a configuration only through a
        // `recordedAt` join. Empty on rows written before them.
        lines.append(["date","recordedAt","durationSeconds","wallClockSeconds","condition","inputDevice","letter","audioCondition","studyMode","probe","participantId","rowId","trainedSubset","comparisonConfiguration","protocolRevision"].joined(separator: sep))
        for rec in enrolledDurations.sorted(by: { $0.dateString < $1.dateString }) {
            let recordedAtField = rec.recordedAt.map { ParentDashboardExporter.isoTimestamp($0) } ?? ""
            let wallField = rec.wallClockSeconds.map { ParentDashboardExporter.fmt3($0) } ?? ""
            let row: [String] = [
                rec.dateString, recordedAtField,
                ParentDashboardExporter.fmt3(rec.durationSeconds),
                wallField, rec.condition.rawValue,
                rec.inputDevice ?? "",
                rec.letter ?? "",
                rec.audioCondition?.rawValue ?? "",
                rec.studyMode.map(String.init) ?? "",
                rec.probe ?? "",
                participantId.uuidString,
                rec.rowId?.uuidString ?? "",
                rec.trainedSubset ?? "",
                rec.comparisonConfiguration ?? "",
                rec.protocolRevision.map(String.init) ?? ""
            ]
            lines.append(quotedRow(row, sep))
        }
        lines.append("")

        // Per-phase rows carry the four Schreibmotorik dimensions
        // (formAccuracy / tempoConsistency / pressureControl /
        // rhythmScore) — non-null only for freeWrite rows. Legacy
        // rows decode the new fields as nil and emit empty strings.
        // `inputDevice` ("finger" / "pencil") distinguishes a true
        // finger session from a low-variance pencil session.
        // `recognition_confidence_raw` is the pre-calibration softmax
        // probability, used to quantify the calibrator's effect.
        // `audioCondition` (pilot audio arm), `trainedSubset` (the
        // letters trained in that row's session — a 3-of-5 value like
        // "AFI" for a pilot run, or "AFILM" for an all-five comparison
        // run, in which case there is no untrained complement to
        // partition against; see `PhaseSessionRecord.trainedSubset`),
        // and `phaseDurationSeconds`
        // (freeWrite measured-phase time: first-to-last raw sample,
        // excluding the trailing 2.0 s quiet-window auto-advance) are
        // appended last, newest-last, so the legacy column order is
        // preserved for existing consumers.
        // `spatialDeviation` is the study's PRIMARY accuracy outcome
        // (2026-09-04: order-invariant via stroke correspondence, raw,
        // unclamped, lower = better — see StrokeProcessMeasures).
        // `frechetDistance` is RETIRED (2026-09-04): the column stays,
        // for CSV-schema stability, but every row now writes it empty —
        // see PhaseSessionRecord.frechetDistance for why (Fréchet itself
        // isn't gone, it moved to the WITHIN-PAIR computation behind
        // `spatialDeviation`; the sequence signal it used to approximate
        // is `strokeOrder`/`reversedStrokeCount` now, directly).
        // `checkpointCoverage` is a SECONDARY outcome (bounded 0–1,
        // saturates at ceiling). All three are freeWrite-only.
        // `spatialDeviation` rides at the very end, after
        // `checkpointCoverage`, for the same newest-last column-order
        // reason the others do — it is the newest field, not because it
        // is least important.
        // `strokeCount`/`strokeOrder`/`reversedStrokeCount` are the
        // process-measure secondaries, appended after spatialDeviation
        // for the same newest-last reason, in that order.
        // Column name, not just doc comment (2026-09-16): the RETIRED
        // field used to export under the bare name "frechetDistance" —
        // the name a cold reader searching for the thesis's primary
        // Fréchet-distance outcome would reach for first — while the
        // live primary outcome exports as "spatialDeviation", which
        // doesn't say "Fréchet" anywhere. That reader gets an always-
        // empty column and no signal they picked the wrong one. See
        // `retiredFrechetColumnName` for why this is fixed by renaming
        // the OUTPUT column only, not the Swift property or its Codable
        // key (`PhaseSessionRecord.frechetDistance` is untouched — this
        // is a header-string change here plus a JSON post-process below,
        // nothing that could affect decoding any file already on disk).
        // `comparisonConfiguration` appended LAST (2026-09-18): the
        // non-default researcher switches this row's session ran under,
        // or EMPTY for a pilot row. Without it a comparison run's rows
        // and a pilot run's rows were the same 27 columns, same order,
        // same names, and could not be told apart once merged across
        // sessions — eleven of the twelve switches left no trace at all
        // (the twelfth, `allFiveLetters`, only indirectly, through
        // `trainedSubset == "AFILM"`). Newest-last for the same reason
        // every other recent column is: existing parsers index the
        // legacy order. The value rides on the record and is never
        // recomputed here — see `PhaseSessionRecord
        // .comparisonConfiguration`.
        // `protocolRevision` appended (2026-10-04; the delivery columns
        // were appended after it in batch D): which
        // child-facing protocol revision wrote the row
        // (`StudyProtocol.revision`), read off the RECORD like the stamp
        // above. Empty for rows written before the field existed
        // (revisions 1–3). See `StudyProtocol` for why the stamp alone
        // could not carry this.
        // `spatialDeviationRaw` appended (2026-10-05, protocol r6; later
        // columns follow it):
        // since r6 `spatialDeviation` is measured after fitting the drawn
        // letter's bounding box onto the reference's; this is the same
        // distance without the fit (what `spatialDeviation` was before r6).
        // R-123 / R-020 / R-032 (audit 2026-10-13): `phaseRowAppendedColumns`
        // — participant, row id, and what the phase delivered — appended
        // after `spatialDeviationRaw`, newest-last like every column before.
        lines.append((["letter","phase","completed","score","schedulerPriority","condition","recordedAt","recognition_predicted","recognition_confidence","recognition_confidence_raw","recognition_correct","formAccuracy","tempoConsistency","pressureControl","rhythmScore","inputDevice","audioCondition","trainedSubset","phaseDurationSeconds",Self.retiredFrechetColumnName,"checkpointCoverage","spatialDeviation","strokeCount","strokeOrder","reversedStrokeCount","studyMode","probe","comparisonConfiguration","protocolRevision","spatialDeviationRaw"]
            + Self.phaseRowAppendedColumns).joined(separator: sep))
        // D11#1: filtered ONCE, here, and every aggregate below —
        // including the arm-split ones — reads `enrolledRecords`, never
        // `snapshot.phaseSessionRecords` directly. The raw-row loop and
        // the arm aggregates used to apply this filter independently;
        // the aggregates' copy was missing, so a pre-enrolment row
        // (proctor test-taps, sandbox activity) was excluded from the
        // per-row export but still counted into the between-arm
        // comparison — the exact attribution this filter exists to
        // prevent.
        let enrolledRecords: [PhaseSessionRecord] = {
            // B3 (r16): membership, not wall clock — see `belongs`.
            let filtered = snapshot.phaseSessionRecords.filter { rec in
                belongs(enrolmentId: rec.enrolmentId, recordedAt: rec.recordedAt,
                        participantId: participantId, enrolledAt: enrolledAt)
            }
            // Tags the derived trained-letter post-test row (see
            // `withDerivedPostTestTags`) so `probe == "posttest"` finds
            // all five study letters' post-test rows in THIS export, not
            // just the two untrained ones the live app tags itself.
            return withDerivedPostTestTags(filtered)
        }()
        // D11#1, second half (2026-09-04): the HEADLINE aggregates
        // further down (`averageForm/Tempo/Pressure/Rhythm`; the other
        // three were removed by audit R-031) are computed properties of the snapshot and ran over
        // every record on disk — the filter above never reached them,
        // even after the ticket was marked closed. One filtered view,
        // built once, so they read exactly the rows the per-row block
        // and the arm aggregates read.
        let enrolledSnapshot = DashboardSnapshot(
            letterStats: snapshot.letterStats,   // aggregates: not filterable by time
            sessionDurations: enrolledDurations,
            phaseSessionRecords: enrolledRecords
        )
        for rec in enrolledRecords {
            let score = ParentDashboardExporter.fmt4(rec.score)
            let prio  = ParentDashboardExporter.fmt4(rec.schedulerPriority)
            let recordedAtField = rec.recordedAt.map { ParentDashboardExporter.isoTimestamp($0) } ?? ""
            let recLabel = rec.recognitionPredicted ?? ""
            let recConf  = rec.recognitionConfidence.map { ParentDashboardExporter.fmt4($0) } ?? ""
            let recConfRaw = rec.recognitionConfidenceRaw.map { ParentDashboardExporter.fmt4($0) } ?? ""
            let recRight = rec.recognitionCorrect.map { String($0) } ?? ""
            let dimForm   = rec.formAccuracy.map     { ParentDashboardExporter.fmt4($0) } ?? ""
            let dimTempo  = rec.tempoConsistency.map { ParentDashboardExporter.fmt4($0) } ?? ""
            let dimPress  = rec.pressureControl.map  { ParentDashboardExporter.fmt4($0) } ?? ""
            let dimRhythm = rec.rhythmScore.map      { ParentDashboardExporter.fmt4($0) } ?? ""
            // Explicitly typed as [String] and split from `.joined` —
            // the combined array-literal-plus-chained-method-call
            // expression stopped type-checking in reasonable time once
            // this grew past ~19 heterogeneous-looking elements (all
            // are String, but the compiler re-derives that per element
            // across the whole chain unless the literal's target type
            // is pinned up front). Found by CI, 2026-09-03.
            let row: [String] = [
                rec.letter, rec.phase, "\(rec.completed)", score, prio,
                rec.condition.rawValue, recordedAtField,
                recLabel, recConf, recConfRaw, recRight,
                dimForm, dimTempo, dimPress, dimRhythm,
                rec.inputDevice ?? "",
                rec.audioCondition.rawValue,
                rec.trainedSubset ?? "",
                rec.phaseDurationSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
                // 6 dp: the distance lives in normalised 0–1 letter
                // space, where meaningful between-child differences show
                // up in the 3rd–4th decimal.
                rec.frechetDistance.map { ParentDashboardExporter.fmt6($0) } ?? "",
                rec.checkpointCoverage.map { ParentDashboardExporter.fmt4($0) } ?? "",
                // Same 6 dp precision as frechetDistance, same space.
                rec.spatialDeviation.map { ParentDashboardExporter.fmt6($0) } ?? "",
                rec.strokeCount.map(String.init) ?? "",
                rec.strokeOrder ?? "",
                rec.reversedStrokeCount.map(String.init) ?? "",
                // Whether the study configuration was on for this row
                // (C3-2, 2026-09-04); empty for legacy rows.
                rec.studyMode.map(String.init) ?? "",
                // Cold-probe kind: pretest / posttest / delayed; empty for
                // a training pass (2026-09-04).
                rec.probe ?? "",
                // The session's comparison stamp, read off the RECORD
                // (2026-09-18). Deliberately not read from
                // `StudyComparisonSettings`: that would stamp every row
                // in the file with the configuration of the device the
                // export ran on, which for a session run yesterday is
                // simply wrong. Empty for a pilot row.
                rec.comparisonConfiguration ?? "",
                // Protocol revision, read off the RECORD (2026-10-04).
                // Empty for a row written before the field existed.
                rec.protocolRevision.map(String.init) ?? "",
                // The unnormalised secondary distance (r6, 2026-10-05),
                // same 6 dp as spatialDeviation. Empty before r6 and for
                // non-freeWrite rows.
                rec.spatialDeviationRaw.map { ParentDashboardExporter.fmt6($0) } ?? ""
            ] + Self.phaseRowAppendedFields(rec, participantId: participantId)
            lines.append(quotedRow(row, sep))
        }
        lines.append("")

        lines.append(["metric","value"].joined(separator: sep))
        // `phaseCompletionRate_*`, `averageFreeWriteScore` and
        // `schedulerEffectivenessProxy` REMOVED (audit R-031): they were
        // pooled over every enrolled row — across protocol revisions,
        // cold-probe rows and comparison-mode rows alike — so the headline
        // number mixed instruments the thesis analyses separately. Every
        // input they read is still a per-row field above; analysis
        // recomputes from the rows. Same pattern as the letter-row
        // `averageAccuracy` removal (2026-09-16).
        // Per-condition aggregates so between-arm comparisons don't
        // have to back out cross-arm contamination. The proxy is
        // meaningful only inside an arm — `.control` uses a different
        // priority scale, so the cross-arm proxy is invalid.
        for arm in ThesisCondition.allCases {
            let armRecords = enrolledRecords.filter { $0.condition == arm }
            let freeWrite = armRecords.filter(\.isScoredFreeWrite).map(\.score)
            if !freeWrite.isEmpty {
                let avg = freeWrite.reduce(0, +) / Double(freeWrite.count)
                lines.append(["averageFreeWriteScore_\(arm.rawValue)", ParentDashboardExporter.fmt4(avg)].joined(separator: sep))
            }
            // Per-arm proxy: same Pearson as the store's
            // `schedulerEffectivenessProxy`, restricted to one condition. Skipped under 2 pairs.
            var pairs: [(priority: Double, delta: Double)] = []
            let lettersInArm = Set(armRecords.map(\.letter))
            for letter in lettersInArm {
                // D11#2: actually sorted, not just named `chrono` — see
                // the identical fix + rationale in
                // `ParentDashboardStore.schedulerEffectivenessProxy`.
                // freeWrite rows only: consecutive rows of ONE pass are
                // observe → direct → guided → freeWrite, three different
                // instruments, so cross-phase deltas are not learning gains
                // (audit 2026-09-04).
                let chrono = armRecords
                    .filter { $0.letter == letter && $0.isScoredFreeWrite }
                    .sorted { ($0.recordedAt ?? .distantPast) < ($1.recordedAt ?? .distantPast) }
                guard chrono.count >= 2 else { continue }
                for i in 0..<(chrono.count - 1) {
                    pairs.append((priority: chrono[i].schedulerPriority,
                                  delta: chrono[i + 1].score - chrono[i].score))
                }
            }
            if pairs.count >= 2 {
                let n = Double(pairs.count)
                let xs = pairs.map(\.priority)
                let ys = pairs.map(\.delta)
                let xMean = xs.reduce(0, +) / n
                let yMean = ys.reduce(0, +) / n
                let num = zip(xs, ys).reduce(0.0) { $0 + ($1.0 - xMean) * ($1.1 - yMean) }
                let xVar = xs.reduce(0.0) { $0 + ($1 - xMean) * ($1 - xMean) }
                let yVar = ys.reduce(0.0) { $0 + ($1 - yMean) * ($1 - yMean) }
                if xVar > 0, yVar > 0 {
                    let r = num / (xVar * yVar).squareRoot()
                    lines.append(["schedulerEffectivenessProxy_\(arm.rawValue)", ParentDashboardExporter.fmt4(r)].joined(separator: sep))
                }
            }
        }
        // Per-letter accuracy aggregates split by thesis arm.
        // `letterStats.accuracySamples` (the source the removed
        // letter-row `averageAccuracy` used) carries no condition tag;
        // `phaseSessionRecords` does, so it gives a clean per-arm
        // letter-level source. Format:
        // `letterByArm,letter,arm,sampleCount,averageScore`.
        lines.append(["letterByArm","letter","arm","sampleCount","averageScore"].joined(separator: sep))
        // freeWrite rows only (audit 2026-09-04, class one): observe/direct
        // rows carry a constant score of 1.0 and guided carries coverage,
        // so averaging every phase floored the per-arm accuracy near 0.5
        // and compared the arms on a completion counter. Same phase
        // filter as `averageFreeWriteScore_<arm>` above.
        let phaseByArm = Dictionary(grouping: enrolledRecords.filter(\.isScoredFreeWrite), by: { $0.condition })
        for arm in ThesisCondition.allCases {
            guard let records = phaseByArm[arm] else { continue }
            let byLetter = Dictionary(grouping: records, by: { $0.letter })
            for (letter, group) in byLetter.sorted(by: { $0.key < $1.key }) {
                let n = group.count
                let avg = group.map(\.score).reduce(0, +) / Double(n)
                lines.append(quotedRow(["letterByArm", letter, arm.rawValue, "\(n)", ParentDashboardExporter.fmt4(avg)], sep))
            }
        }
        // Pilot audio axis — the PRIMARY between-subjects IV (the
        // pedagogical axis above is held constant across pilot arms, D1).
        // Stratified ALONGSIDE the pedagogical axis, not instead of it, so
        // both the pilot's audio contrast and the larger study's
        // pedagogical contrast stay exportable from one file.
        for arm in PilotAudioCondition.allCases {
            let armRecords = enrolledRecords.filter { $0.audioCondition == arm }
            let freeWrite = armRecords.filter(\.isScoredFreeWrite).map(\.score)
            if !freeWrite.isEmpty {
                let avg = freeWrite.reduce(0, +) / Double(freeWrite.count)
                lines.append(["averageFreeWriteScore_audio_\(arm.rawValue)", ParentDashboardExporter.fmt4(avg)].joined(separator: sep))
            }
        }
        // Per-letter accuracy split by audio arm — the audio-axis twin of
        // `letterByArm`. Format:
        // `letterByAudioArm,letter,audioArm,sampleCount,averageScore`.
        lines.append(["letterByAudioArm","letter","audioArm","sampleCount","averageScore"].joined(separator: sep))
        let phaseByAudioArm = Dictionary(grouping: enrolledRecords.filter(\.isScoredFreeWrite), by: { $0.audioCondition })
        for arm in PilotAudioCondition.allCases {
            guard let records = phaseByAudioArm[arm] else { continue }
            let byLetter = Dictionary(grouping: records, by: { $0.letter })
            for (letter, group) in byLetter.sorted(by: { $0.key < $1.key }) {
                let n = group.count
                let avg = group.map(\.score).reduce(0, +) / Double(n)
                lines.append(quotedRow(["letterByAudioArm", letter, arm.rawValue, "\(n)", ParentDashboardExporter.fmt4(avg)], sep))
            }
        }
        // Aggregate Schreibmotorik dimensions across all completed
        // freeWrite sessions. Emitted only when at least one session
        // contributed.
        if let dims = enrolledSnapshot.averageWritingDimensions {
            lines.append(["averageFormAccuracy", ParentDashboardExporter.fmt4(dims.form)].joined(separator: sep))
            lines.append(["averageTempoConsistency", ParentDashboardExporter.fmt4(dims.tempo)].joined(separator: sep))
            lines.append(["averagePressureControl", ParentDashboardExporter.fmt4(dims.pressure)].joined(separator: sep))
            lines.append(["averageRhythmScore", ParentDashboardExporter.fmt4(dims.rhythm)].joined(separator: sep))
        }
        // r40: the letter-knowledge task, last in the child's block, one row
        // per study letter in tile order. Written only when the child did it
        // (or the proctor skipped it); a block without it is unchanged.
        if let task = letterKnowledge(of: snapshot, participantId: participantId) {
            lines.append("")
            lines += letterKnowledgeRows(task, separator: sep)
        }
        return lines.joined(separator: "\n").data(using: .utf8) ?? Data()
    }

    /// The letter-knowledge task of `participantId`'s block (r40), or nil
    /// when the block has none or the record names another child.
    static func letterKnowledge(of snapshot: DashboardSnapshot, participantId: UUID) -> LetterKnowledgeRecord? {
        guard let task = snapshot.letterKnowledge, task.participantId == participantId else { return nil }
        return task
    }

    /// The task's section: its header (`LetterKnowledgeTask.columns`) and
    /// one row per letter, in tile order. `tapped` is true/false; `tapOrder`
    /// and `tapOffsetSeconds` are empty for an untapped tile; `judgement` is
    /// correct / incorrect / noName / notTapped (empty only for a tapped tile
    /// left unjudged when the proctor skipped); `taskEndedAt` is the end or
    /// the skip.
    static func letterKnowledgeRows(_ task: LetterKnowledgeRecord, separator sep: String) -> [String] {
        var lines = [LetterKnowledgeTask.columns.joined(separator: sep)]
        for e in task.entries {
            lines.append(quotedRow([
                "letterKnowledge", e.letter, String(e.tilePosition), String(e.tapped),
                e.tapOrder.map(String.init) ?? "",
                e.tapOffsetSeconds.map { ParentDashboardExporter.fmt3($0) } ?? "",
                e.judgement?.rawValue ?? "",
                ParentDashboardExporter.isoTimestamp(task.startedAt),
                task.endedAt.map { ParentDashboardExporter.isoTimestamp($0) } ?? "",
                String(task.skipped),
                String(task.protocolRevision),
            ], sep))
        }
        return lines
    }

    /// A visually unambiguous separator between one participant's CSV/TSV
    /// block and the next in a combined export — `#`-prefixed so it reads
    /// as a comment line to any consumer that already skips the `#
    /// participantId=...` header lines, rather than as a data row.
    private static let participantBlockSeparator =
        "\n\n# ==================== next participant ====================\n\n"

    /// Every participant's CSV/TSV block, one after another in a single
    /// file (2026-09-14) — the "export once at the end covering everyone"
    /// a multi-child session needs, instead of one export per child.
    /// Reuses `delimitedData` unchanged per participant, so the existing,
    /// already-thesis-documented per-row column schema (EXPORT_SCHEMA
    /// appendix) is byte-identical inside each block; only the
    /// concatenation is new.
    static func combinedDelimitedData(
        participants: [ParticipantExportSource],
        enrolments: [EnrolmentRecord] = [],
        setAside: [ArchiveSetAside] = [],
        withdrawals: WithdrawalCounts = .none,
        separator sep: String,
        timeZone: TimeZone = .current
    ) -> Data {
        let blocks = participants.map { p in
            String(data: delimitedData(from: p.snapshot, participantId: p.participantId,
                                       progress: p.progress, enrolledAt: p.enrolledAt, separator: sep,
                                       timeZone: timeZone),
                   encoding: .utf8) ?? ""
        }
        // B4 (protocol r16): an archive file that could not be loaded is
        // named at the top of the file, one `#` line each, so the child
        // it held — present in the enrolment block, absent as a participant
        // — reads as lost data, not as a dropout. Nothing is written when
        // every archive file loaded, so such an export is unchanged.
        var out = setAside.map { setAsideLine($0) + "\n" }.joined()
        // R-060: children withdrawn and erased on this device, as counts
        // and nothing else, so they read as withdrawals, not as dropouts or
        // lost data; per arm from r38 (R-133). Nothing is written when there
        // were none.
        let withdrawalLines = withdrawalsLines(withdrawals)
        out += withdrawalLines.map { $0 + "\n" }.joined()
        if !setAside.isEmpty || !withdrawalLines.isEmpty { out += "\n" }
        out += blocks.joined(separator: Self.participantBlockSeparator)
        if !enrolments.isEmpty {
            out += Self.enrolmentBlockSeparator + enrolmentBlock(enrolments, separator: sep)
        }
        // A text file ends with a newline (A16, round-1 UI-6): concatenating
        // two exports otherwise glues the last row to the next file's first.
        out += "\n"
        return out.data(using: .utf8) ?? Data()
    }

    /// The withdrawal lines (R-060; per arm from r38, R-133): how many
    /// children were withdrawn and their data erased on this device.
    /// `# withdrawals=<N>` is the total (kept from r34-r37, so a reader of
    /// that line still reads the same number), then
    /// `# withdrawals.phoneme=<n>`, `# withdrawals.spatial=<n>` and
    /// `# withdrawals.silent=<n>`, each written even when 0, and
    /// `# withdrawals.unattributed=<n>` only when non-zero (withdrawals
    /// counted before r38, or whose arm the device could not read). Counts
    /// only — no id, no time, no subset. Empty when there were none.
    static func withdrawalsLines(_ counts: WithdrawalCounts) -> [String] {
        guard counts.total > 0 else { return [] }
        var lines = ["# withdrawals=\(counts.total)"]
        lines += PilotAudioCondition.allCases.map { "# withdrawals.\($0.rawValue)=\(counts.count(for: $0))" }
        if counts.unattributed > 0 { lines.append("# withdrawals.unattributed=\(counts.unattributed)") }
        return lines
    }

    /// `# setAside=<file> participantId=<id>` (B4, r16); the id is empty
    /// when the file name does not start with one.
    static func setAsideLine(_ file: ArchiveSetAside) -> String {
        "# setAside=\(file.fileName) participantId=\(file.participantId?.uuidString ?? "")"
    }

    /// Separator before the enrolment block — `#`-prefixed like the
    /// participant separator, and named differently so a consumer that
    /// splits on "next participant" never mistakes it for one.
    private static let enrolmentBlockSeparator =
        "\n\n# ==================== enrolments (not participants) ====================\n\n"

    /// Every enrolment on the device, one row each, with its own header
    /// (2026-10-04). The LEAST INVASIVE export path for it: appended after
    /// the last participant block, so every participant block stays
    /// byte-identical; it never enters `participants`, so `all<N>` in the
    /// filename and every aggregate are unchanged — a child who enrolled
    /// and did nothing is visible HERE, as an enrolment with no
    /// participant block, and is not counted as a participant. That is
    /// the phantom-participant fix (#21) kept intact. The combined JSON
    /// carries it as one extra LAST element of its top-level array (r27;
    /// see `combinedJSONData`), which leaves that array's shape — a list of
    /// participant objects — as it was.
    static func enrolmentBlock(_ enrolments: [EnrolmentRecord], separator sep: String) -> String {
        // The device state and the build at enrolment (R-020, R-018),
        // appended after the original five columns; empty for an
        // enrolment logged before batch D.
        var lines = [(["enrolment_participantId", "enrolledAt", "audioCondition",
                       "trainedSubset", "protocolRevision", "comparisonConfiguration", "voiceId"]
                      + environmentColumns + buildColumns).joined(separator: sep)]
        for e in enrolments {
            let row = [e.participantId.uuidString,
                       e.enrolledAt.map { ParentDashboardExporter.isoTimestamp($0) } ?? "",
                       e.audioCondition.rawValue,
                       e.trainedSubset,
                       String(e.protocolRevision),
                       e.comparisonConfiguration ?? "",
                       e.voiceId ?? ""]
                + environmentFields(e.environment) + buildFields(e.build)
            lines.append(row.map { delimitedField($0, separator: sep) }.joined(separator: sep))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: JSON

    /// Pretty-printed JSON of the full snapshot plus thesis metrics,
    /// `participantId`, and per-letter progress entries.
    static func jsonData(from snapshot: DashboardSnapshot,
                          participantId: UUID = ParticipantStore.participantId,
                          progress: [String: LetterProgress] = [:],
                          rawTraces: [RawTrace] = [],
                          enrolledAt: Date? = ParticipantStore.enrolledAt) throws(ExportError) -> Data {
        try encodedJSON(snapshotWithMetrics(from: snapshot, participantId: participantId,
                                            progress: progress, rawTraces: rawTraces,
                                            enrolledAt: enrolledAt))
    }

    /// Every participant's JSON export object, as one top-level array
    /// (2026-09-14) — the JSON counterpart of `combinedDelimitedData`.
    ///
    /// The enrolment block and the set-aside archive files, which the
    /// CSV/TSV carry as trailing sections and `# setAside=` lines, ride the
    /// JSON as ONE extra LAST element of the same top-level array (r27,
    /// audit 2026-11-23; the JSON is the only format with raw traces, and
    /// it used to lose a zero-row dropout's arm and subset). The array
    /// stays an array of participant objects, so every consumer that reads
    /// it by index or by `participantId` is unchanged; the extra element has
    /// no `participantId` and carries an `enrolments` array, plus `setAside`
    /// when an archive file could not be loaded. It is written only when
    /// there is something to put in it, as the CSV's block is.
    static func combinedJSONData(participants: [ParticipantExportSource],
                                 enrolments: [EnrolmentRecord] = [],
                                 setAside: [ArchiveSetAside] = [],
                                 withdrawals: WithdrawalCounts = .none) throws(ExportError) -> Data {
        try encodedJSON(combinedJSONExports(participants, enrolments: enrolments, setAside: setAside,
                                            withdrawals: withdrawals))
    }

    /// The combined JSON's top-level array, built on the main actor (the
    /// row filter reads `DashboardSnapshot`'s main-actor members) and not
    /// yet encoded. Encoding it is `encodedJSON`, which runs anywhere.
    fileprivate static func combinedJSONExports(_ participants: [ParticipantExportSource],
                                                enrolments: [EnrolmentRecord],
                                                setAside: [ArchiveSetAside],
                                                withdrawals: WithdrawalCounts) -> [CombinedJSONElement] {
        var elements: [CombinedJSONElement] = participants.map {
            .participant(snapshotWithMetrics(from: $0.snapshot, participantId: $0.participantId,
                                             progress: $0.progress, rawTraces: $0.rawTraces,
                                             enrolledAt: $0.enrolledAt))
        }
        if !enrolments.isEmpty || !setAside.isEmpty || withdrawals.total > 0 {
            elements.append(.enrolmentBlock(EnrolmentBlockJSON(enrolments: enrolments, setAside: setAside,
                                                               withdrawals: withdrawals)))
        }
        return elements
    }

    /// The one JSON encoding of an export value, behind both the per-child
    /// and the combined JSON. `nonisolated` (R-086): at study scale it is
    /// the slow part of the export (40 children: 8.3 s, 173 MB, measured
    /// on the iPad), so `combinedExportForSharingOffMain` runs it off the
    /// main actor. Same encoder settings and the same post-pass on every
    /// path, so the bytes do not depend on where it runs. Internal, not
    /// fileprivate, only so `ExportErrorTests` can hand it a value whose
    /// encoding throws: no export value does (COVGAP9).
    nonisolated static func encodedJSON<T: Encodable>(_ value: T) throws(ExportError) -> Data {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting    = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = Self.isoDateEncodingStrategy
            // A NaN score (R-053) must not fail the whole export.
            encoder.nonConformingFloatEncodingStrategy = StoreCoding.encoder().nonConformingFloatEncodingStrategy
            return renamingRetiredFrechetKey(in: try encoder.encode(value))
        } catch {
            throw ExportError.encodingFailed(error.localizedDescription)
        }
    }

    /// Shared single-participant JSON export builder behind both
    /// `jsonData` and `combinedJSONData`, so the pre-enrolment filtering
    /// rule (Ch.3) lives in exactly one place.
    private static func snapshotWithMetrics(
        from snapshot: DashboardSnapshot,
        participantId: UUID,
        progress: [String: LetterProgress],
        rawTraces: [RawTrace],
        enrolledAt: Date?
    ) -> SnapshotWithMetrics {
        // Same pre-enrolment rule as the CSV (2026-09-04): the JSON
        // archive used to dump every phase row unfiltered and carried
        // no `enrolledAt`, so its consumer could not even reproduce
        // the rule the thesis states the exporter applies (Ch.3).
        // Raw traces follow the SAME rule (2026-09-06): a trace
        // recorded before this enrolment can link to no exported row
        // (those rows are filtered), and after "Teilnehmer
        // wiederherstellen" with a different id — the delayed test on
        // an iPad whose last child was never wiped — it is that other
        // child's ink under this participantId. Same-id restores keep
        // the original `enrolledAt`, so the archive stays complete.
        // B3 (r16): rows by membership (`belongs`); a trace is kept when a
        // kept row links to it, else by the time rule as before.
        var filtered = snapshot
        filtered.phaseSessionRecords = withDerivedPostTestTags(snapshot.phaseSessionRecords.filter { rec in
            belongs(enrolmentId: rec.enrolmentId, recordedAt: rec.recordedAt,
                    participantId: participantId, enrolledAt: enrolledAt)
        })
        filtered.sessionDurations = snapshot.sessionDurations.filter { rec in
            belongs(enrolmentId: rec.enrolmentId, recordedAt: rec.recordedAt,
                    participantId: participantId, enrolledAt: enrolledAt)
        }
        let linkedTraces = Set(filtered.phaseSessionRecords.compactMap(\.rawTraceID))
        let filteredTraces = enrolledAt.map { at in
            rawTraces.filter { linkedTraces.contains($0.id) || $0.recordedAt >= at }
        } ?? rawTraces
        return SnapshotWithMetrics(
            snapshot: filtered,
            participantId: participantId,
            progress: progress,
            rawTraces: filteredTraces,
            enrolledAt: enrolledAt,
            droppedPreEnrolmentRows: droppedRowCount(snapshot, participantId: participantId,
                                                     enrolledAt: enrolledAt)
        )
    }

    /// Whether a row belongs to the export block of `participantId`
    /// (B3, protocol r16). A row stamped with an enrolment id belongs to
    /// that enrolment and no other, whatever the wall clock said when it
    /// was written: a clock corrected backwards after enrolment used to
    /// drop every later row of the child (round-1 DATA-1). A row without
    /// the stamp (written before r16, or while no child was enrolled)
    /// keeps the pre-r16 time rule: kept when the block has no
    /// `enrolledAt`, else only when `recordedAt >= enrolledAt` (a row
    /// lacking `recordedAt` would default to `.threePhase` and inflate
    /// that arm, so it is dropped).
    static func belongs(enrolmentId: UUID?, recordedAt: Date?,
                        participantId: UUID, enrolledAt: Date?) -> Bool {
        if let enrolmentId { return enrolmentId == participantId }
        guard let enrolledAt else { return true }
        guard let recordedAt else { return false }
        return recordedAt >= enrolledAt
    }

    /// Phase and duration rows of `snapshot` that `belongs` excludes from
    /// `participantId`'s block — the `# droppedPreEnrolmentRows=` count.
    static func droppedRowCount(_ snapshot: DashboardSnapshot,
                                participantId: UUID, enrolledAt: Date?) -> Int {
        let phase = snapshot.phaseSessionRecords.filter {
            !belongs(enrolmentId: $0.enrolmentId, recordedAt: $0.recordedAt,
                     participantId: participantId, enrolledAt: enrolledAt)
        }.count
        let durations = snapshot.sessionDurations.filter {
            !belongs(enrolmentId: $0.enrolmentId, recordedAt: $0.recordedAt,
                     participantId: participantId, enrolledAt: enrolledAt)
        }.count
        return phase + durations
    }

    // MARK: Private types

    /// One element of the combined JSON's top-level array: a participant,
    /// or (last, when there is one) the enrolment block.
    fileprivate enum CombinedJSONElement: nonisolated Encodable {
        case participant(SnapshotWithMetrics)
        case enrolmentBlock(EnrolmentBlockJSON)

        nonisolated func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .participant(let p): try c.encode(p)
            case .enrolmentBlock(let b): try c.encode(b)
            }
        }
    }

    /// The JSON twin of the CSV's trailing enrolment block and `# setAside=`
    /// lines. Plain value fields (the records are copied here on the main
    /// actor), so it encodes anywhere.
    fileprivate struct EnrolmentBlockJSON: nonisolated Encodable {
        let enrolments: [EnrolmentJSON]
        /// Omitted when nothing was set aside, like the CSV lines.
        let setAside: [SetAsideJSON]?
        /// The `# withdrawals=` total (R-060); omitted when zero, like the
        /// CSV lines.
        let withdrawals: Int?
        /// The per-arm `# withdrawals.<arm>=` counts (R-133, r38); omitted
        /// when the total is zero.
        let withdrawalsByArm: WithdrawalsByArmJSON?

        init(enrolments: [EnrolmentRecord], setAside: [ArchiveSetAside], withdrawals: WithdrawalCounts) {
            self.enrolments = enrolments.map(EnrolmentJSON.init)
            self.setAside = setAside.isEmpty ? nil : setAside.map(SetAsideJSON.init)
            self.withdrawals = withdrawals.total > 0 ? withdrawals.total : nil
            self.withdrawalsByArm = withdrawals.total > 0 ? WithdrawalsByArmJSON(withdrawals) : nil
        }
    }

    /// `{"phoneme": n, "spatial": n, "silent": n}`, plus `unattributed`
    /// only when non-zero — the CSV's `# withdrawals.<arm>=` lines.
    fileprivate struct WithdrawalsByArmJSON: nonisolated Encodable {
        let phoneme: Int
        let spatial: Int
        let silent: Int
        let unattributed: Int?

        init(_ c: WithdrawalCounts) {
            phoneme = c.phoneme
            spatial = c.spatial
            silent = c.silent
            unattributed = c.unattributed > 0 ? c.unattributed : nil
        }
    }

    /// One `EnrolmentRecord`, as the CSV block's row: the same fields, the
    /// device state and the build as `{column: value}` objects (the CSV's
    /// own column names; empty when the enrolment predates the stamp).
    fileprivate struct EnrolmentJSON: nonisolated Encodable {
        let participantId: String
        let enrolledAt: Date?
        let audioCondition: String
        let trainedSubset: String
        let protocolRevision: Int
        let comparisonConfiguration: String?
        let voiceId: String?
        let environment: [String: String]
        let build: [String: String]

        init(_ e: EnrolmentRecord) {
            participantId = e.participantId.uuidString
            enrolledAt = e.enrolledAt
            audioCondition = e.audioCondition.rawValue
            trainedSubset = e.trainedSubset
            protocolRevision = e.protocolRevision
            comparisonConfiguration = e.comparisonConfiguration
            voiceId = e.voiceId
            environment = e.environment == nil ? [:]
                : Dictionary(uniqueKeysWithValues: zip(ParentDashboardExporter.environmentColumns,
                                                       ParentDashboardExporter.environmentFields(e.environment)))
            build = e.build == nil ? [:]
                : Dictionary(uniqueKeysWithValues: zip(ParentDashboardExporter.buildColumns,
                                                       ParentDashboardExporter.buildFields(e.build)))
        }
    }

    /// The `# setAside=<file> participantId=<id>` line, as an object.
    fileprivate struct SetAsideJSON: nonisolated Encodable {
        let fileName: String
        let participantId: String?

        init(_ a: ArchiveSetAside) {
            fileName = a.fileName
            participantId = a.participantId?.uuidString
        }
    }

    // `nonisolated Encodable` (R-086): encoded off the main actor by
    // `encodedJSON`; the init still runs on the main actor.
    fileprivate struct SnapshotWithMetrics: nonisolated Encodable {
        let participantId: String
        /// Enrolment instant the row filter was applied against; nil when
        /// the install was never enrolled (then nothing was filtered).
        let enrolledAt: Date?
        let letterStats: [String: LetterAccuracyStat]
        let sessionDurations: [SessionDurationRecord]
        let phaseSessionRecords: [PhaseSessionRecord]
        let letterProgress: [String: LetterProgress]
        /// Lossless per-trial raw freeWrite traces, linked to their
        /// records by `PhaseSessionRecord.rawTraceID`. The JSON archive is
        /// the ONLY export that carries them (the CSV stays derived-only).
        let rawTraces: [RawTrace]
        let thesisMetrics: ThesisMetrics
        /// Rows not attributed to this child (B3, r16) — the CSV's
        /// `# droppedPreEnrolmentRows=` line.
        let droppedPreEnrolmentRows: Int
        /// The letter-knowledge task (r40); absent when the child has none.
        let letterKnowledge: LetterKnowledgeRecord?

        init(snapshot: DashboardSnapshot,
             participantId: UUID,
             progress: [String: LetterProgress],
             rawTraces: [RawTrace],
             enrolledAt: Date?,
             droppedPreEnrolmentRows: Int) {
            self.participantId = participantId.uuidString
            self.enrolledAt = enrolledAt
            self.droppedPreEnrolmentRows = droppedPreEnrolmentRows
            letterKnowledge = ParentDashboardExporter.letterKnowledge(of: snapshot, participantId: participantId)
            letterStats = snapshot.letterStats
            sessionDurations = snapshot.sessionDurations
            phaseSessionRecords = snapshot.phaseSessionRecords
            letterProgress = progress
            self.rawTraces = rawTraces
            let dims = snapshot.averageWritingDimensions
            thesisMetrics = ThesisMetrics(
                averageFormAccuracy: dims?.form,
                averageTempoConsistency: dims?.tempo,
                averagePressureControl: dims?.pressure,
                averageRhythmScore: dims?.rhythm
            )
        }

        /// `phaseCompletionRates`, `averageFreeWriteScore` and
        /// `schedulerEffectivenessProxy` REMOVED (audit R-031) — pooled
        /// over protocol revisions, probe and comparison rows; see the CSV
        /// metric block. `phaseSessionRecords` carries every input.
        struct ThesisMetrics: nonisolated Encodable {
            /// Schreibmotorik dimensions averaged across all completed
            /// freeWrite sessions. nil when no freeWrite data exists yet.
            let averageFormAccuracy: Double?
            let averageTempoConsistency: Double?
            let averagePressureControl: Double?
            let averageRhythmScore: Double?

            private enum CodingKeys: String, CodingKey {
                case averageFormAccuracy, averageTempoConsistency, averagePressureControl, averageRhythmScore
            }

            nonisolated func encode(to encoder: Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encodeIfPresent(averageFormAccuracy, forKey: .averageFormAccuracy)
                try c.encodeIfPresent(averageTempoConsistency, forKey: .averageTempoConsistency)
                try c.encodeIfPresent(averagePressureControl, forKey: .averagePressureControl)
                try c.encodeIfPresent(averageRhythmScore, forKey: .averageRhythmScore)
            }
        }
    }

    // MARK: File URL helpers

    /// Writes export data to a temp file and returns its URL for share-sheet use.
    static func exportFileURL(
        from snapshot: DashboardSnapshot,
        format: DashboardExportFormat,
        tempDirectory: URL = FileManager.default.temporaryDirectory,
        progress: [String: LetterProgress] = [:],
        rawTraces: [RawTrace] = []
    ) throws(ExportError) -> URL {
        let data: Data
        let filename: String
        // Date + time + participant prefix: several children on one iPad
        // on one pilot day used to produce identically named files that
        // overwrote each other in the temp dir and in any save folder
        // (audit 2026-09-04).
        let tag = "\(Self.dateTag())_\(Self.timeTag())_\(ParticipantStore.participantId.uuidString.prefix(8))"
        switch format {
        case .csv:
            // CSV stays derived-scalars only — raw traces are too large
            // and the wrong shape for a flat row; they ride the JSON.
            data     = csvData(from: snapshot, progress: progress)
            filename = "primae_progress_\(tag).csv"
        case .tsv:
            data     = tsvData(from: snapshot, progress: progress)
            filename = "primae_progress_\(tag).tsv"
        case .json:
            data     = try jsonData(from: snapshot, progress: progress, rawTraces: rawTraces)
            filename = "primae_progress_\(tag).json"
        }
        let url = tempDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw ExportError.writeFailed(error.localizedDescription)
        }
        return url
    }

    /// Writes a COMBINED export — every participant recorded on this
    /// device, current plus archived — to one temp file (2026-09-14).
    /// The proctor-facing "export once at the end" action; see
    /// `TracingViewModel.allParticipantExportSources`.
    /// How many CHILDREN the sources hold. Not `participants.count`: since
    /// the archive became append-only (R-047) a restored child exports as
    /// two blocks — training seal and delayed seal — under one
    /// participantId, and counting blocks counted that child twice (review
    /// 2026-10-14, item 2). Shared with the export screen's count so the
    /// two cannot disagree.
    static func distinctParticipantCount(_ participants: [ParticipantExportSource]) -> Int {
        Set(participants.map(\.participantId)).count
    }

    static func combinedExportFileURL(
        participants: [ParticipantExportSource],
        enrolments: [EnrolmentRecord] = [],
        setAside: [ArchiveSetAside] = [],
        withdrawals: WithdrawalCounts = .none,
        format: DashboardExportFormat,
        tempDirectory: URL = FileManager.default.temporaryDirectory
    ) throws(ExportError) -> URL {
        try writePrepared(prepareCombinedExport(participants: participants, enrolments: enrolments,
                                                setAside: setAside, withdrawals: withdrawals, format: format),
                          to: tempDirectory)
    }

    /// The proctor's export action (R-062): the combined export in tmp/ for
    /// the share sheet, which deletes it when it finishes, PLUS the same
    /// bytes retained under `Exports/` for devicectl retrieval
    /// (`ExportFileRetention`). A failed retained copy is logged, not
    /// thrown: the export itself succeeded, the stores it was built from
    /// are intact, and blocking the share sheet would lose the one copy
    /// the proctor can take away now.
    static func combinedExportForSharing(
        participants: [ParticipantExportSource],
        enrolments: [EnrolmentRecord] = [],
        setAside: [ArchiveSetAside] = [],
        withdrawals: WithdrawalCounts = .none,
        format: DashboardExportFormat,
        locations: ExportFileRetention.Locations = .live
    ) throws(ExportError) -> URL {
        let url = try combinedExportFileURL(participants: participants, enrolments: enrolments,
                                            setAside: setAside, withdrawals: withdrawals, format: format,
                                            tempDirectory: locations.temporaryDirectory)
        retainCopy(of: url, in: locations.retainDirectory)
        return url
    }

    /// `combinedExportForSharing` with the slow half off the main actor
    /// (R-086). What the export holds — which children, the filename, the
    /// CSV/TSV text, the JSON value — is decided here on the main actor,
    /// at the moment of the call, exactly as the synchronous path decides
    /// it; only the JSON encoding, the tmp/ write and the retained copy
    /// run in a detached task. The bytes are the synchronous path's.
    /// Measured at 40 children on the iPad, the JSON encode alone held the
    /// main actor for 8.3 s; the CSV/TSV text (0.2 s) is still built here.
    static func combinedExportForSharingOffMain(
        participants: [ParticipantExportSource],
        enrolments: [EnrolmentRecord] = [],
        setAside: [ArchiveSetAside] = [],
        withdrawals: WithdrawalCounts = .none,
        format: DashboardExportFormat,
        locations: ExportFileRetention.Locations = .live
    ) async throws(ExportError) -> URL {
        let prepared = prepareCombinedExport(participants: participants, enrolments: enrolments,
                                             setAside: setAside, withdrawals: withdrawals, format: format)
        let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, ExportError> in
            do throws(ExportError) {
                let url = try writePrepared(prepared, to: locations.temporaryDirectory)
                retainCopy(of: url, in: locations.retainDirectory)
                return .success(url)
            } catch {
                return .failure(error)
            }
        }.value
        return try result.get()
    }

    /// A combined export whose content is fixed but not yet encoded or
    /// written (R-086). Built on the main actor by `prepareCombinedExport`;
    /// `Sendable`, so the encode and write can run anywhere.
    nonisolated struct PreparedCombinedExport: Sendable {
        /// `primae_progress_ALL_<date>_<time>_all<N>.<ext>`.
        let filename: String
        fileprivate let body: Body

        fileprivate enum Body: Sendable {
            /// CSV/TSV: the finished bytes.
            case delimited(Data)
            /// JSON: the value `encodedJSON` turns into bytes.
            case json([CombinedJSONElement])
        }
    }

    /// Everything about a combined export that reads app state: the
    /// filename tag, the participant count, the CSV/TSV text, the JSON
    /// value. Main actor.
    static func prepareCombinedExport(
        participants: [ParticipantExportSource],
        enrolments: [EnrolmentRecord] = [],
        setAside: [ArchiveSetAside] = [],
        withdrawals: WithdrawalCounts = .none,
        format: DashboardExportFormat
    ) -> PreparedCombinedExport {
        // Distinct participants, never the enrolments: N is the children
        // with data (see `enrolmentBlock`), and a restored child's two
        // blocks are one child (`distinctParticipantCount`).
        let tag = "\(Self.dateTag())_\(Self.timeTag())_all\(distinctParticipantCount(participants))"
        switch format {
        case .csv:
            return PreparedCombinedExport(
                filename: "primae_progress_ALL_\(tag).csv",
                body: .delimited(combinedDelimitedData(participants: participants, enrolments: enrolments,
                                                       setAside: setAside, withdrawals: withdrawals,
                                                       separator: ",")))
        case .tsv:
            return PreparedCombinedExport(
                filename: "primae_progress_ALL_\(tag).tsv",
                body: .delimited(combinedDelimitedData(participants: participants, enrolments: enrolments,
                                                       setAside: setAside, withdrawals: withdrawals,
                                                       separator: "\t")))
        case .json:
            return PreparedCombinedExport(
                filename: "primae_progress_ALL_\(tag).json",
                body: .json(combinedJSONExports(participants, enrolments: enrolments, setAside: setAside,
                                                withdrawals: withdrawals)))
        }
    }

    /// The bytes of a prepared export. `nonisolated` (R-086).
    nonisolated static func encodedBytes(_ prepared: PreparedCombinedExport) throws(ExportError) -> Data {
        switch prepared.body {
        case .delimited(let data): return data
        case .json(let exports):   return try encodedJSON(exports)
        }
    }

    /// Encodes `prepared` and writes it to `tempDirectory` under its
    /// filename. `nonisolated` (R-086).
    nonisolated static func writePrepared(_ prepared: PreparedCombinedExport,
                                          to tempDirectory: URL) throws(ExportError) -> URL {
        let data = try encodedBytes(prepared)
        let url = tempDirectory.appendingPathComponent(prepared.filename)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            throw ExportError.writeFailed(error.localizedDescription)
        }
        return url
    }

    /// The retained copy (R-062); a failure is logged, not thrown (see
    /// `combinedExportForSharing`). `nonisolated` (R-086).
    nonisolated static func retainCopy(of url: URL, in directory: URL) {
        do {
            try ExportFileRetention.retain(url, in: directory)
        } catch {
            storePersistenceLogger.fault(
                "Export retained copy failed (\((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)); the shared file is the only copy of this export.")
        }
    }

    // MARK: Private

    /// Every exported timestamp, ISO 8601 UTC WITH fractional seconds
    /// (`2026-10-26T07:33:20.200Z`): second resolution collapsed rows
    /// recorded within one second into a tie (A16, round-1 DATA-4).
    /// `nonisolated`: a pure function, and `isoDateEncodingStrategy`'s
    /// closure calls it from wherever the encoder runs.
    nonisolated static func isoTimestamp(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    /// Fixed-point formatting that spells NaN `NaN`, as the store file does,
    /// instead of C's `nan` (A16, round-1 DATA-5). All other values are
    /// byte-identical to `String(format: "%.<n>f", v)`.
    static func fmt3(_ v: Double) -> String { v.isNaN ? "NaN" : String(format: "%.3f", v) }
    static func fmt4(_ v: Double) -> String { v.isNaN ? "NaN" : String(format: "%.4f", v) }
    static func fmt6(_ v: Double) -> String { v.isNaN ? "NaN" : String(format: "%.6f", v) }

    /// JSON date strategy matching `isoTimestamp`.
    nonisolated static let isoDateEncodingStrategy: JSONEncoder.DateEncodingStrategy = .custom { date, encoder in
        var c = encoder.singleValueContainer()
        try c.encode(ParentDashboardExporter.isoTimestamp(date))
    }

    /// The `HHmmss` part of an export name, in the device's time zone.
    static func timeTag(_ date: Date = Date(), deviceCalendar: Calendar = .current) -> String {
        let c = nameCalendar(deviceCalendar).dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d%02d%02d", c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    /// The `yyyy-MM-dd` part of an export name: always a Gregorian date in
    /// the device's time zone. Read through the device's own calendar, a
    /// Japanese or Buddhist setting named the file `0008-…` or `2569-…`
    /// (review of R-062). Under a Gregorian device calendar the result is
    /// unchanged.
    static func dateTag(_ date: Date = Date(), deviceCalendar: Calendar = .current) -> String {
        let c = nameCalendar(deviceCalendar).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Gregorian + POSIX, keeping only the device's time zone. Shared with
    /// `ParentDashboardStore`'s `date` column key (A14), so both name the
    /// same instant with the same Gregorian day.
    static func nameCalendar(_ deviceCalendar: Calendar) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = deviceCalendar.timeZone
        return calendar
    }

    // MARK: Export-time-only corrections (2026-09-16)
    //
    // Two fixes, both applied to COPIES built for export, never to
    // anything persisted: PhaseSessionRecord's own Codable keys and
    // on-disk format are untouched by either, so nothing already on a
    // device is affected by landing this mid-pilot.

    /// The CSV/TSV header name for the retired whole-path Fréchet field.
    /// Not "frechetDistance" (2026-09-16) — that name is what a reader
    /// hunting for the thesis's primary Fréchet-distance outcome reaches
    /// for first, and this column is always empty; the real primary
    /// outcome exports as "spatialDeviation". Kept in the same column
    /// position for the schema-stability reason the field is kept at
    /// all (`PhaseSessionRecord.frechetDistance`'s own doc comment).
    nonisolated static let retiredFrechetColumnName = "frechetDistance_RETIRED_alwaysEmpty"

    /// Rewrites the JSON output's `frechetDistance` key to
    /// `retiredFrechetColumnName`, wherever it appears in the
    /// `phaseSessionRecords` array of an already-encoded export. Runs
    /// AFTER `JSONEncoder` — not a change to `PhaseSessionRecord`'s own
    /// Codable — specifically so nothing about how the struct decodes
    /// (including any file already on a device from earlier today) can
    /// be affected by this. A pure `Data` -> `Data` transform; falls
    /// back to the untouched input on any parse failure rather than
    /// producing empty or malformed output.
    nonisolated private static func renamingRetiredFrechetKey(in data: Data) -> Data {
        guard let root = try? JSONSerialization.jsonObject(with: data) else { return data }
        func rewrite(_ value: Any) -> Any {
            if let dict = value as? [String: Any] {
                var out: [String: Any] = [:]
                for (key, v) in dict {
                    let newKey = key == "frechetDistance" ? retiredFrechetColumnName : key
                    out[newKey] = rewrite(v)
                }
                return out
            }
            if let array = value as? [Any] { return array.map(rewrite) }
            return value
        }
        let rewritten = rewrite(root)
        guard JSONSerialization.isValidJSONObject(rewritten),
              let out = try? JSONSerialization.data(
                withJSONObject: rewritten, options: [.prettyPrinted, .sortedKeys])
        else { return data }
        return out
    }

    /// Indices in `records` that are the derived post-test measurement
    /// for a TRAINED letter — the freeWrite phase of that letter's final
    /// training pass (thesis Ch.6, content/06-evaluation.typ §"Outcome
    /// measures"). `StudyProbe.posttest.permits` deliberately refuses a
    /// trained letter at record time (`StudyProbe.swift`'s own header:
    /// "The trained letters' post-test is the freeWrite phase of their
    /// final training pass... so this kind refuses a trained letter"),
    /// so nothing in the live app ever tags this row — leaving the
    /// export schema silent on which trained-letter row IS the
    /// post-test measurement, discoverable only by timestamp ordering.
    /// `records` must be chronological (both callers filter from the
    /// append-ordered on-disk array without re-sorting) — "last" here
    /// means latest in that order, which `enumerated()` preserves.
    ///
    /// Reads the `trainedSubset` column, which is the SESSION's trained
    /// set (`TracingViewModel.effectiveTrainedSubset`), not the
    /// participant's assignment. Under the `allFiveLetters` comparison
    /// switch that column is "AFILM" — the all-five case of
    /// `TrainedLetterSubset` — so this derivation tags all five letters'
    /// final training pass, which is correct there: with no untrained
    /// letter, every letter's post-test IS its own last training
    /// freeWrite. `TrainedLetterSubset.init?(rawValue:)` accepts that
    /// value for this reason; a nil here would have dropped the tag from
    /// every letter of an all-five run.
    ///
    /// REVISION-GATED since protocol r12 (David 2026-10-21, "Cold probe for
    /// all"; supervisor ruling on its export). The description above is
    /// the r1-r11 design and still applies to rows RECORDED under r1-r11:
    /// pilot data exists under it, so those rows keep the derived tag.
    /// From r12 `StudyProbe.posttest` accepts every study letter, so a
    /// trained letter's post-test is its own LIVE cold "posttest" row and
    /// its final training freeWrite is practice — no derived tag. The gate
    /// reads the row's own `protocolRevision`, applied to the letter's
    /// FINAL training freeWrite: if that row is r12+, nothing is tagged
    /// (an earlier r11 row is not promoted to "final"). A row with NO
    /// revision (written before the field existed, r1-r3) keeps the old
    /// behaviour: it can only be pre-r12.
    static let derivedPostTestLastRevision = 11

    private static func derivedTrainedPostTestIndices(in records: [PhaseSessionRecord]) -> Set<Int> {
        var lastIndexPerLetter: [String: Int] = [:]
        for (i, rec) in records.enumerated() {
            guard rec.phase == LearningPhase.freeWrite.rawName,
                  rec.completed,
                  rec.probe == nil,   // not already a pretest/delayed cold probe
                  let subsetRaw = rec.trainedSubset,
                  let subset = TrainedLetterSubset(rawValue: subsetRaw),
                  subset.letters.contains(rec.letter)
            else { continue }
            lastIndexPerLetter[rec.letter] = i
        }
        return Set(lastIndexPerLetter.values.filter {
            (records[$0].protocolRevision ?? 0) <= derivedPostTestLastRevision
        })
    }

    /// Applies `derivedTrainedPostTestIndices`, returning export-only
    /// copies with `probe` set to `StudyProbe.posttest.rawValue` where
    /// derived — so `probe == "posttest"` finds all five study letters'
    /// post-test rows (r1-r11: two tagged live, three tagged here; from
    /// r12 all five are tagged live and none here), not just the two
    /// untrained ones. Mutates copies only: `records` was already
    /// read from disk/memory before this runs, and nothing here writes
    /// back to any store.
    private static func withDerivedPostTestTags(_ records: [PhaseSessionRecord]) -> [PhaseSessionRecord] {
        let derived = derivedTrainedPostTestIndices(in: records)
        guard !derived.isEmpty else { return records }
        return records.enumerated().map { i, rec in
            guard derived.contains(i) else { return rec }
            var tagged = rec
            tagged.probe = StudyProbe.posttest.rawValue
            return tagged
        }
    }
}
